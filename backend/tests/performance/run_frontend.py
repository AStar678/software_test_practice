#!/usr/bin/env python3
"""Real headless-browser pressure tests against a disposable local application."""
import argparse
import asyncio
import csv
import datetime as dt
import hashlib
import importlib.metadata
import json
import math
import os
from pathlib import Path
import platform
import subprocess
import sys
import time
import uuid

import psutil
from playwright.async_api import async_playwright

ROOT=Path(__file__).resolve().parents[3]
sys.path.insert(0,str(ROOT/'backend/scripts'))
from fixed_model_fixture import Fixture
from run_week13 import seed, aggregate

EDGE='/Applications/Microsoft Edge.app/Contents/MacOS/Microsoft Edge'
READY='window.__front && __front.readyMs!==null'
IDLE='window.Pandora && Pandora.ready && Pandora.idle()'


def percentile(values,p):
    return sorted(values)[max(0,math.ceil(len(values)*p)-1)] if values else None


class Run:
    def __init__(self,f,args,people,admin,today):
        self.f,self.args,self.people,self.admin,self.today=f,args,people,admin,today
        self.out=args.output;self.base=f'http://127.0.0.1:{f.port}'
        self.observer=(Path(__file__).parent/'frontend_observers.js').read_text()
        self.samples=[];self.pages=[];self.checks=[];self.errors=[];self.snapshots=[]

    def save(self):
        result={'started':self.started,'platform':platform.platform(),'cpu_logical':os.cpu_count(),
                'ram_gb':round(psutil.virtual_memory().total/1073741824,2),
                'browser':self.version,'playwright':importlib.metadata.version('playwright'),
                'jar_sha256':hashlib.sha256((ROOT/'backend/target/pandora-backend-0.1.0.jar').read_bytes()).hexdigest(),
                'data':self.data,'samples':self.samples,'page_metrics':self.pages,'memory':self.snapshots,
                'checks':self.checks,'browser_errors':self.errors,'pilot':self.args.pilot}
        (self.out/'summary.json').write_text(json.dumps(result,ensure_ascii=False,indent=2)+'\n')

    def check(self,name,condition,details=None):
        self.checks.append({'name':name,'pass':bool(condition),'details':details})
        print(('PASS ' if condition else 'FAIL ')+name,flush=True)
        if not condition:raise AssertionError(name)

    async def new_page(self,role='employee',throttle=1):
        context=await self.browser.new_context(viewport={'width':1440 if role=='admin' else 390,
            'height':900 if role=='admin' else 844},device_scale_factor=1,is_mobile=role!='admin',has_touch=role!='admin')
        token=self.admin if role=='admin' else self.people[0]['token']
        key='pandora.admin.token' if role=='admin' else 'pandora.backend.session'
        storage='localStorage' if role=='admin' else 'sessionStorage'
        await context.add_init_script(f"if(location.origin==={json.dumps(self.base)}){storage}.setItem({json.dumps(key)},{json.dumps(token)});")
        await context.add_init_script(self.observer)
        page=await context.new_page()
        page.on('pageerror',lambda err:self.errors.append({'role':role,'kind':'javascript','message':str(err)}))
        page.on('console',lambda msg:self.errors.append({'role':role,'kind':'console','message':msg.text}) if msg.type=='error' else None)
        cdp=await context.new_cdp_session(page)
        await cdp.send('Performance.enable')
        await cdp.send('Emulation.setCPUThrottlingRate',{'rate':throttle})
        await page.goto(self.base+('/admin.html' if role=='admin' else '/'),wait_until='networkidle',timeout=45000)
        await page.wait_for_function(READY,timeout=45000)
        return context,page,cdp

    async def measure(self,page,scenario,action,callback):
        started_epoch_ms=int(time.time()*1000)
        start=await page.evaluate('performance.now()')
        before=await page.evaluate('__front.snapshot()')
        try:
            await callback()
            await page.evaluate('new Promise(r=>requestAnimationFrame(()=>requestAnimationFrame(r)))')
            end=await page.evaluate('performance.now()')
            after=await page.evaluate('__front.snapshot()')
            self.samples.append({'scenario':scenario,'action':action,'elapsed_ms':round(end-start,2),'success':True,
                'started_epoch_ms':started_epoch_ms,'finished_epoch_ms':int(time.time()*1000),
                'long_tasks':after['long_task_count']-before['long_task_count'],
                'long_task_ms':round(after['long_task_total_ms']-before['long_task_total_ms'],2),
                'dom_nodes':after['dom_nodes']})
        except Exception as error:
            self.samples.append({'scenario':scenario,'action':action,'success':False,'started_epoch_ms':started_epoch_ms,'error':str(error)[:500]})
            self.save();raise
        if psutil.virtual_memory().available<1024*1048576:raise RuntimeError('Local available-memory guard')

    async def memory(self,page,cdp,name):
        await cdp.send('HeapProfiler.collectGarbage')
        await page.wait_for_timeout(150)
        metrics={m['name']:m['value'] for m in (await cdp.send('Performance.getMetrics'))['metrics']}
        self.snapshots.append({'name':name,**{k:metrics.get(k) for k in ['JSHeapUsedSize','Nodes','Documents','JSEventListeners']},
                               'attached_dom_nodes':await page.locator('*').count()})

    async def daily_open(self,page):
        await page.locator('#tabbar [data-page="map"]').click()
        await page.wait_for_function(IDLE)
        await page.locator(f'[data-daily-date="{self.today}"]').scroll_into_view_if_needed()
        await page.locator(f'[data-daily-date="{self.today}"]').click()
        await page.wait_for_function("document.getElementById('sheetTitle').textContent.includes('每日事项') && !document.getElementById('overlay').hidden && Pandora.idle()")
        await page.locator('#sheetBody .daily-row').first.wait_for()

    async def close(self,page):
        await page.locator('#sheetClose').click()
        await page.wait_for_function("document.getElementById('overlay').hidden")

    async def cycle(self,page,scenario,index):
        await self.measure(page,scenario,'open_daily_list',lambda:self.daily_open(page))
        await self.close(page)
        async def company():
            await page.locator('#tabbar [data-page="view"]').click()
            await page.wait_for_function("document.getElementById('page-view').classList.contains('is-active') && Pandora.idle()")
        await self.measure(page,scenario,'company_tab',company)
        async def home():
            await page.locator('#tabbar [data-page="map"]').click()
            await page.wait_for_function("document.getElementById('page-map').classList.contains('is-active') && Pandora.idle()")
        await self.measure(page,scenario,'home_tab',home)

    async def admin_search(self,page,scenario,query,expected):
        async def action():
            async with page.expect_response(lambda r:r.url.endswith('/api/v1/admin/employees/search')
                                             and r.request.method=='POST',timeout=30000):
                await page.locator('#employeeQuery').fill(query)
            await page.wait_for_function('(total)=>state.employeeTotal===total',arg=expected,timeout=30000)
            assert await page.locator('#employeeRows tr').count()==max(1,expected)
        await self.measure(page,scenario,'employee_search' if query else 'employee_clear',action)

    async def cold(self,role,repeats):
        for i in range(repeats):
            context,page,cdp=await self.new_page(role)
            metrics=await page.evaluate('__front.snapshot()')
            self.pages.append({'scenario':'cold','role':role,'iteration':i,**metrics})
            if i==0:
                await page.screenshot(path=str(self.out/f'{role}-initial.png'))
                controls=await page.locator('button').evaluate_all('(els)=>els.filter(e=>e.getClientRects().length).map(e=>({id:e.id,text:e.textContent.trim().slice(0,30),action:e.dataset.action,page:e.dataset.page,tab:e.dataset.tab})).slice(0,70)')
                (self.out/f'{role}-controls.json').write_text(json.dumps(controls,ensure_ascii=False,indent=2))
            self.check(f'{role} cold navigation {i+1}',metrics['ready_ms'] is not None)
            await context.close()

    async def backend_pressure(self,page,users):
        name=f'api_pressure_{users}';stage=self.out/name;stage.mkdir()
        day=(dt.date.fromisoformat(self.today)+dt.timedelta(days=7)).isoformat()
        cmd=[str(self.args.jmeter.resolve()),'-n','-t',str(Path(__file__).parent/'week13.jmx'),
             '-q',str(self.out/'jmeter-save.properties'),'-l',str(stage/'results.jtl'),'-j',str(stage/'jmeter.log'),
             f'-Jusers={users}','-Jduration=45','-Jramp=5','-Jthink=0','-Jmode=mixed',f'-Jday={day}',
             f'-Jtoday={self.today}',f'-Jport={self.f.port}','-JusersCsv='+str(self.out/'private-users.csv')]
        (stage/'command.json').write_text(json.dumps(cmd,indent=2)+'\n')
        env=dict(os.environ);env.pop('JAVA_TOOL_OPTIONS',None)
        env['JAVA_HOME']='/Library/Java/JavaVirtualMachines/jdk-21.jdk/Contents/Home'
        env['HEAP']='-Xms256m -Xmx768m -XX:MaxMetaspaceSize=256m'
        with (stage/'console.log').open('w') as log:
            proc=await asyncio.create_subprocess_exec(*cmd,env=env,stdout=log,stderr=log)
            try:
                # Wait until the load generator has produced samples, then allow ramp-up.
                deadline=time.monotonic()+30
                while time.monotonic()<deadline:
                    if (stage/'results.jtl').exists() and (stage/'results.jtl').stat().st_size>500:break
                    await asyncio.sleep(.2)
                await asyncio.sleep(5)
                for i in range(8):await self.cycle(page,name,i)
                await asyncio.wait_for(proc.wait(),80)
                assert proc.returncode==0
            finally:
                if proc.returncode is None:proc.terminate();await proc.wait()
        with (stage/'results.jtl').open() as h:rows=list(csv.DictReader(h))
        measured=aggregate(rows)
        (stage/'summary.json').write_text(json.dumps(measured,indent=2)+'\n')
        self.pages.append({'scenario':name,'role':'employee',**(await page.evaluate('__front.snapshot()'))})
        self.check(f'{users} API virtual users complete',bool(rows),{'requests':measured['requests'],'errors':measured['errors']})
        self.save()

    async def execute(self):
        self.started=dt.datetime.now(dt.timezone(dt.timedelta(hours=8))).isoformat()
        self.data={'employees':self.f.db.scalar("SELECT COUNT(*) FROM users WHERE organization_id='fixture-company'"),
                   'tasks':self.f.db.scalar('SELECT COUNT(*) FROM tasks'),
                   'daily_items_for_actor':self.f.db.scalar("SELECT COUNT(*) FROM daily_items WHERE owner_id='"+self.people[0]['id']+"'"),
                   'daily_items_on_test_day':self.f.db.scalar("SELECT COUNT(*) FROM daily_items WHERE owner_id='"+self.people[0]['id']+"' AND start_date<='"+self.today+"' AND end_date>='"+self.today+"'")}
        async with async_playwright() as p:
            self.browser=await p.chromium.launch(executable_path=EDGE,headless=True,args=[
                '--disable-background-timer-throttling','--disable-renderer-backgrounding',
                '--disable-backgrounding-occluded-windows'])
            self.version=self.browser.version
            try:
                await self.cold('employee',1 if self.args.pilot else 5)
                await self.cold('admin',1 if self.args.pilot else 5)
                context,page,cdp=await self.new_page()
                await self.measure(page,'large_list','open_daily_list',lambda:self.daily_open(page))
                while await page.locator('[data-action="daily-more"]').count():
                    before=await page.locator('#sheetBody .daily-row').count()
                    async def more():
                        await page.locator('[data-action="daily-more"]').click()
                        await page.wait_for_function('(before)=>document.querySelectorAll("#sheetBody .daily-row").length>before && Pandora.idle()',arg=before)
                    await self.measure(page,'large_list','append_page',more)
                rendered=await page.locator('#sheetBody .daily-row').count()
                self.check('all seeded daily items are reachable through real paging',rendered==self.data['daily_items_on_test_day'],{'rendered':rendered})
                await page.screenshot(path=str(self.out/'employee-large-list.png'))
                await self.close(page)
                await self.cycle(page,'warmup',0)
                await self.memory(page,cdp,'employee_before_cycles')
                for i in range(2 if self.args.pilot else 50):await self.cycle(page,'repeated_navigation',i)
                await self.memory(page,cdp,'employee_after_cycles')
                await cdp.send('Emulation.setCPUThrottlingRate',{'rate':4})
                for i in range(1 if self.args.pilot else 10):await self.cycle(page,'cpu_4x',i)
                await cdp.send('Emulation.setCPUThrottlingRate',{'rate':1})
                self.pages.append({'scenario':'employee_session','role':'employee',**(await page.evaluate('__front.snapshot()'))})
                admin_context,admin_page,admin_cdp=await self.new_page('admin')
                await self.memory(admin_page,admin_cdp,'admin_before_cycles')
                for i in range(2 if self.args.pilot else 20):
                    await self.admin_search(admin_page,'admin_search','no-such-frontend-employee',0)
                    await self.admin_search(admin_page,'admin_search','',self.data['employees'])
                await self.memory(admin_page,admin_cdp,'admin_after_cycles')
                self.pages.append({'scenario':'admin_session','role':'admin',**(await admin_page.evaluate('__front.snapshot()'))})
                await admin_page.screenshot(path=str(self.out/'admin-after-search.png'))
                await admin_context.close()
                if not self.args.pilot:
                    for users in [32,128]:await self.backend_pressure(page,users)
                    for count in [4,8]:
                        contexts=await asyncio.gather(*(self.new_page() for _ in range(count)))
                        try:
                            for i in range(5):
                                await asyncio.gather(*(self.cycle(tab,f'browser_contexts_{count}',i) for _,tab,_ in contexts))
                            for _,tab,_ in contexts:
                                self.pages.append({'scenario':f'browser_contexts_{count}','role':'employee',**(await tab.evaluate('__front.snapshot()'))})
                        finally:
                            for ctx,_,_ in contexts:await ctx.close()
                await context.close()
                self.check('no browser JavaScript or console errors',not self.errors,self.errors)
                self.save()
            finally:
                await self.browser.close()


def main():
    parser=argparse.ArgumentParser();parser.add_argument('--output',type=Path,required=True)
    parser.add_argument('--pilot',action='store_true')
    parser.add_argument('--jmeter',type=Path,default=ROOT/'output/week13-performance/tools/apache-jmeter-5.6.3/bin/jmeter')
    args=parser.parse_args();args.output=args.output.resolve();args.output.mkdir(parents=True,exist_ok=True)
    assert not (args.output/'summary.json').exists(),'Use a new output directory'
    os.environ.update(PANDORA_HOLIDAY_BACKGROUND_ENABLED='false',PANDORA_HR_CONTRACT_SMS_ENABLED='false')
    previous=os.environ.get('JAVA_TOOL_OPTIONS');os.environ['JAVA_TOOL_OPTIONS']='-Xms256m -Xmx768m'
    f=Fixture(port=18240,worker=True);f.log_path=args.output/'application.log'
    private=args.output/'private-users.csv'
    try:
        with f:
            if previous is None:os.environ.pop('JAVA_TOOL_OPTIONS',None)
            else:os.environ['JAVA_TOOL_OPTIONS']=previous
            today=f.call('GET','/home',token=f.login('founder')[1]['token'])[1]['businessDate']
            day=(dt.date.fromisoformat(today)+dt.timedelta(days=7)).isoformat()
            if args.pilot:
                people=[dict(f.identities['founder'],token=f.login('founder')[1]['token'])]
            else:people=seed(f,256,1200,private,day,today)
            admin=f.login('admin')[1]['token']
            for i in range(3 if args.pilot else 500):
                body={'startDate':today,'endDate':str(dt.date.fromisoformat(today)+dt.timedelta(days=6 if i%5==0 else 0)),
                      'body':'前端压力测试事项 '+str(i)+' '+('合成内容用于测试列表布局与分页。'*10)}
                status,_=f.call('POST','/daily-items',body,token=people[0]['token'],key='front-'+uuid.uuid4().hex)
                assert status==200
            (args.output/'jmeter-save.properties').write_text((ROOT/'output/week13-performance/formal-run/jmeter-save.properties').read_text())
            run=Run(f,args,people,admin,today)
            try:asyncio.run(run.execute())
            finally:
                if hasattr(run,'version'):run.save()
        summary=json.loads((args.output/'summary.json').read_text());summary['fixture_cleaned']=True
        (args.output/'summary.json').write_text(json.dumps(summary,ensure_ascii=False,indent=2)+'\n')
    finally:
        private.unlink(missing_ok=True)
        if previous is None:os.environ.pop('JAVA_TOOL_OPTIONS',None)
        else:os.environ['JAVA_TOOL_OPTIONS']=previous
    print('COMPLETE',args.output,flush=True)


if __name__=='__main__':main()
