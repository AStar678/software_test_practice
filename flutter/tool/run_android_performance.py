#!/usr/bin/env python3
"""Run the isolated Android profile APK on one explicitly selected USB device."""
import argparse
import csv
import datetime as dt
import hashlib
import http.client
from http.server import BaseHTTPRequestHandler,ThreadingHTTPServer
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import threading
import time
import uuid

ROOT=Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT/'backend/scripts'))
sys.path.insert(0,str(ROOT/'backend/tests/performance'))
from fixed_model_fixture import Fixture
from run_week13 import seed

PACKAGE='cn.pandora.employee.flutter.performance'
FLUTTER='/Users/aoxiang/flutter-sdk/bin/flutter'
ADB='/Users/aoxiang/android-sdk-real/platform-tools/adb'


def main():
    parser=argparse.ArgumentParser();parser.add_argument('--device',required=True)
    parser.add_argument('--output',type=Path,required=True);args=parser.parse_args()
    out=args.output.resolve();out.mkdir(parents=True,exist_ok=True)
    assert not (out/'device-performance.json').exists(),'Use a fresh output directory'
    apk=ROOT/'output/flutter-performance/pandora-performance-profile.apk'
    assert apk.exists(),'First build the isolated profile APK'
    def adb(*values,**kwargs):
        return subprocess.run([ADB,'-s',args.device,*values],check=True,capture_output=True,**kwargs)
    assert adb('get-state',text=True).stdout.strip()=='device'
    packages=adb('shell','pm','list','packages',PACKAGE,text=True).stdout.splitlines()
    assert 'package:'+PACKAGE not in packages,'Existing test package must not be overwritten'
    props={key:adb('shell','getprop',key,text=True).stdout.strip() for key in
           ['ro.product.manufacturer','ro.product.model','ro.build.version.release','ro.build.version.sdk','ro.product.cpu.abilist']}
    assert 'arm64-v8a' in props['ro.product.cpu.abilist'],'This cached build targets ARM64'
    props['device_id_sha256']=hashlib.sha256(args.device.encode()).hexdigest()
    props['apk_sha256']=hashlib.sha256(apk.read_bytes()).hexdigest()
    (out/'device.json').write_text(json.dumps(props,ensure_ascii=False,indent=2)+'\n')
    installed=False;stage={'name':'setup'};events=[]
    class Handler(BaseHTTPRequestHandler):
        def do_POST(self):
            if self.path!='/stage':self.send_error(404);return
            if self.headers.get('Transfer-Encoding','').lower()=='chunked':
                chunks=[];size=0
                while True:
                    length=int(self.rfile.readline().split(b';',1)[0].strip(),16)
                    if length==0:
                        while self.rfile.readline().strip():pass
                        break
                    size+=length
                    if size>8192:self.send_error(413);return
                    chunks.append(self.rfile.read(length));assert self.rfile.read(2)==b'\r\n'
                raw=b''.join(chunks)
            else:raw=self.rfile.read(int(self.headers.get('Content-Length','0')))
            body=json.loads(raw)
            stage['name']=body['stage'];events.append({'timestamp':int(time.time()*1000),'stage':stage['name']})
            (out/'stages.json').write_text(json.dumps(events,indent=2)+'\n')
            # dumpsys meminfo may request GC. Collect before the scenario starts,
            # while the device is awaiting this response, never during frame sampling.
            if installed:
                info=adb('shell','dumpsys','meminfo',PACKAGE,text=True).stdout
                with (out/'memory.jsonl').open('a') as handle:
                    handle.write(json.dumps({'timestamp':int(time.time()*1000),
                        'stage':stage['name'],'raw_meminfo':info},ensure_ascii=False)+'\n')
            self.send_response(200);self.end_headers();self.wfile.write(b'{}')
        def log_message(self,*args):pass
    server=ThreadingHTTPServer(('127.0.0.1',18242),Handler)
    threading.Thread(target=server.serve_forever,daemon=True).start()
    connection=http.client.HTTPConnection('127.0.0.1',18242,timeout=5)
    connection.request('POST','/stage',iter([b'{"stage":"protocol_preflight"}']),
                       headers={'Content-Type':'application/json'},encode_chunked=True)
    response=connection.getresponse();assert response.status==200;response.read();connection.close()
    private=out/'private-users.csv'
    os.environ.update(PANDORA_HOLIDAY_BACKGROUND_ENABLED='false',PANDORA_HR_CONTRACT_SMS_ENABLED='false')
    previous=os.environ.get('JAVA_TOOL_OPTIONS');os.environ['JAVA_TOOL_OPTIONS']='-Xms256m -Xmx768m'
    f=Fixture(port=18241,worker=True);f.log_path=out/'application.log'
    try:
        with f:
            if previous is None:os.environ.pop('JAVA_TOOL_OPTIONS',None)
            else:os.environ['JAVA_TOOL_OPTIONS']=previous
            today=f.call('GET','/home',token=f.login('founder')[1]['token'])[1]['businessDate']
            future=str(dt.date.fromisoformat(today)+dt.timedelta(days=7))
            people=seed(f,256,1200,private,future,today);token=people[0]['token']
            assert people[0]['id']==f.identities['founder']['id']
            for i in range(500):
                end=str(dt.date.fromisoformat(today)+dt.timedelta(days=6 if i%5==0 else 0))
                status,_=f.call('POST','/daily-items',{'startDate':today,'endDate':end,
                    'body':'安卓性能事项 '+str(i)+' '+('合成数据用于列表排版和滚动测试。'*10)},token=token,key='android-'+uuid.uuid4().hex)
                assert status==200
            for i in range(500):
                day=str(dt.date.fromisoformat(today)+dt.timedelta(days=1+i%6))
                status,_=f.call('POST','/tasks',{'title':'安卓日历密集任务 '+str(i),'description':'Isolated performance fixture',
                    'allDay':True,'startDate':day,'dueDate':day,'priority':'medium','assigneeIds':[people[0]['id']]},
                    token=token,key='android-task-'+uuid.uuid4().hex)
                assert status==201
            admin=f.login('admin')[1]['token']
            for _ in range(100):
                if f.db.scalar("SELECT COUNT(*) FROM domain_events WHERE status='pending'")==0:break
                assert f.call('POST','/admin/worker/run-once',{},token=admin)[0]==200
            assert f.db.scalar("SELECT COUNT(*) FROM domain_events WHERE status='pending'")==0
            # Keep native push enabled without replaying hundreds of fixture notifications onto a phone.
            f.db.server_side("UPDATE notifications SET read_at=UTC_TIMESTAMP() WHERE recipient_id='"+people[0]['id']+"'")
            (out/'fixture.json').write_text(json.dumps({'employees':256,'initial_tasks':1200,'additional_self_assigned_tasks':500,
                'daily_items_on_test_day':500,'business_date':today,'worker':True,'db_pool':8},indent=2)+'\n')
            adb('install','-t',str(apk));installed=True
            for port in [18241,18242]:adb('reverse',f'tcp:{port}',f'tcp:{port}')
            if int(props['ro.build.version.sdk'])>=33:adb('shell','pm','grant',PACKAGE,'android.permission.POST_NOTIFICATIONS')
            env=dict(os.environ,PUB_CACHE=str(Path.home()/'.pub-cache'),PUB_HOSTED_URL='https://pub.dev',
                     PANDORA_ANDROID_PERF_OUTPUT=str(out),FLUTTER_TEST_OUTPUTS_DIR=str(out),
                     ANDROID_HOME='/Users/aoxiang/android-sdk-real',ANDROID_SDK_ROOT='/Users/aoxiang/android-sdk-real',
                     JAVA_HOME='/Library/Java/JavaVirtualMachines/jdk-21.jdk/Contents/Home')
            with (out/'driver.log').open('w') as log:
                proc=subprocess.Popen([FLUTTER,'--no-version-check','--suppress-analytics','drive','--profile','--no-pub','--no-dds',
                    '-d',args.device,'--use-application-binary='+str(apk),
                    '--driver=test_driver/android_performance_driver.dart','--target=integration_test/android_performance_test.dart'],
                    cwd=ROOT/'output/flutter-performance/profile-project',env=env,stdout=subprocess.PIPE,
                    stderr=subprocess.STDOUT,text=True,start_new_session=True)
                def read_output():
                    app_pid=None
                    for line in proc.stdout:
                        match=re.match(r'[VDIWEF]/\S+\s*\(\s*(\d+)\):',line)
                        if match:
                            if 'Android profile large-data rendering and navigation' in line:app_pid=match[1]
                            if app_pid is None or match[1]!=app_pid:continue
                        line=line.replace(args.device,'<device-id>')
                        line=re.sub(r'(?:https?|ws)://(?:127\.0\.0\.1|localhost|\[::1\]):\d+/[^\s]+','<local-vm-service>',line)
                        log.write(line);log.flush()
                reader=threading.Thread(target=read_output,daemon=True);reader.start()
                try:proc.wait(timeout=480)
                except subprocess.TimeoutExpired:
                    import signal
                    os.killpg(proc.pid,signal.SIGTERM);proc.wait(timeout=15);raise
                finally:reader.join(timeout=5)
            (out/'stages.json').write_text(json.dumps(events,indent=2)+'\n')
            if proc.returncode!=0:raise RuntimeError('Android integration test failed; inspect driver.log')
            report=json.loads((out/'device-performance.json').read_text())
            assert report['device']['profile_mode'] is True
            # Performance evidence comes from the app's own timings and PSS.
            # Do not capture a phone-wide screenshot after Flutter exits the app.
        (out/'cleanup.json').write_text(json.dumps({'fixture_cleaned':True,'test_package_removed':False},indent=2)+'\n')
    finally:
        server.shutdown();server.server_close();private.unlink(missing_ok=True)
        for port in [18241,18242]:
            subprocess.run([ADB,'-s',args.device,'reverse','--remove',f'tcp:{port}'],capture_output=True)
        if installed:
            adb('shell','am','force-stop',PACKAGE)
            remaining=adb('shell','pm','list','packages',PACKAGE,text=True).stdout.splitlines()
            if 'package:'+PACKAGE in remaining:adb('uninstall',PACKAGE)
            p=out/'cleanup.json'
            if p.exists():
                data=json.loads(p.read_text());data['test_package_removed']=True;p.write_text(json.dumps(data,indent=2)+'\n')
        if previous is None:os.environ.pop('JAVA_TOOL_OPTIONS',None)
        else:os.environ['JAVA_TOOL_OPTIONS']=previous
    print('COMPLETE',out,flush=True)


if __name__=='__main__':main()
