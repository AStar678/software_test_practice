#!/usr/bin/env python3
"""Exercise actor-level write locks, authority fencing and cross-assignee FK races."""
import concurrent.futures
import datetime as dt
import json
from pathlib import Path
import selectors
import subprocess
import time
import uuid

from fixed_model_fixture import Fixture, quote
from migration_precheck import DEFAULT_OPTION_FILE

OUT=Path(__file__).resolve().parents[2]/'output/week13-optimization'


class LockSession:
    def __init__(self,database):
        self.process=subprocess.Popen(['mysql','--defaults-file='+str(DEFAULT_OPTION_FILE),'-h','127.0.0.1',
            '-P','13306','--batch','--raw','--skip-column-names','--unbuffered','--database='+database],
            stdin=subprocess.PIPE,stdout=subprocess.PIPE,stderr=subprocess.PIPE,text=True,bufsize=1)

    def send(self,sql):
        marker='marker_'+uuid.uuid4().hex
        self.process.stdin.write(sql+";SELECT '"+marker+"';\n");self.process.stdin.flush()
        while True:
            with selectors.DefaultSelector() as selector:
                selector.register(self.process.stdout,selectors.EVENT_READ)
                if not selector.select(5):raise RuntimeError('Timed out waiting for test SQL lock session')
            line=self.process.stdout.readline().strip()
            if line==marker:return
            if self.process.poll() is not None:raise RuntimeError('Test SQL session exited')

    def close(self):
        if self.process.poll() is None:
            self.process.stdin.write('ROLLBACK;\n');self.process.stdin.close()
            try:self.process.wait(timeout=3)
            except subprocess.TimeoutExpired:self.process.kill();self.process.wait()


def main():
    OUT.mkdir(parents=True,exist_ok=True);report={'checks':[]}
    def check(name,condition,evidence=None):
        report['checks'].append({'name':name,'pass':bool(condition),'evidence':evidence})
        print(('PASS ' if condition else 'FAIL ')+name,flush=True)
        assert condition,name
    fixture=Fixture(port=18233);fixture.log_path=OUT/'independent-writes-service.log'
    try:
        with fixture as f:
            names=['alpha-one-employee','alpha-two-employee'];tokens=[f.login(name)[1]['token'] for name in names]
            ids=[f.identities[name]['id'] for name in names]
            today=f.call('GET','/home',token=tokens[0])[1]['businessDate'];day=str(dt.date.fromisoformat(today)+dt.timedelta(days=2))
            f.call('POST','/daily-items',{'date':day,'body':'Guard seed'},token=tokens[0],key='seed-'+uuid.uuid4().hex)
            check('recipientless daily events retain history without entering delivery queue',
                f.db.scalar("SELECT COUNT(*) FROM domain_events WHERE event_type='daily_item.created' AND status='delivered' AND delivered_at IS NOT NULL AND JSON_LENGTH(recipients_json)=0")==1
                and f.db.scalar("SELECT COUNT(*) FROM domain_events WHERE event_type='daily_item.created' AND status='pending'")==0)
            lock=LockSession(f.database)
            try:
                lock.send('START TRANSACTION;SELECT id INTO @locked_org FROM organizations WHERE id=\'fixture-company\' FOR SHARE;'
                    +'SELECT actor_id INTO @locked_actor FROM actor_write_guards WHERE organization_id=\'fixture-company\' AND actor_id='+quote(ids[0])+' FOR UPDATE')
                with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
                    first=pool.submit(f.call,'POST','/daily-items',{'date':day,'body':'Waiting actor'},tokens[0],'same-'+uuid.uuid4().hex)
                    try:
                        second=pool.submit(f.call,'POST','/daily-items',{'date':day,'body':'Independent actor'},tokens[1],'other-'+uuid.uuid4().hex)
                        status,_=second.result(timeout=3)
                        check('another actor commits while one actor guard is held',status==200)
                        check('the guarded actor waits before writing',not first.done())
                    finally:lock.send('COMMIT')
                    check('guarded actor commits after release',first.result(timeout=5)[0]==200)
            finally:lock.close()

            # Acquire the company authority fence first, then wait until HTTP is requesting S.
            count=f.db.scalar('SELECT COUNT(*) FROM daily_items');lock=LockSession(f.database)
            try:
                lock.send("START TRANSACTION;SELECT id INTO @locked_org FROM organizations WHERE id='fixture-company' FOR UPDATE")
                with concurrent.futures.ThreadPoolExecutor(max_workers=1) as pool:
                    pending=pool.submit(f.call,'POST','/daily-items',{'date':day,'body':'Stale authority'},tokens[0],'stale-'+uuid.uuid4().hex)
                    try:
                        found=False;deadline=time.monotonic()+3
                        while time.monotonic()<deadline:
                            sql="SELECT COUNT(*) FROM performance_schema.data_lock_waits w JOIN performance_schema.data_locks l "\
                                "ON l.ENGINE_LOCK_ID=w.REQUESTING_ENGINE_LOCK_ID WHERE l.OBJECT_SCHEMA="+quote(f.database)+" AND l.OBJECT_NAME='organizations'"
                            if f.admin.scalar(sql)>0:found=True;break
                            time.sleep(.03)
                        check('independent write waits on exclusive company authority fence',found)
                        lock.send("UPDATE organizations SET authz_version=authz_version+1 WHERE id='fixture-company';COMMIT")
                    finally:lock.send('COMMIT')
                    status,result=pending.result(timeout=5)
                    check('authority changes while waiting reject the captured actor',status==409 and result.get('code')=='AUTHORIZATION_CHANGED',{'status':status,'code':result.get('code')})
                check('stale authority writes no daily item',f.db.scalar('SELECT COUNT(*) FROM daily_items')==count)
            finally:lock.close()

            key='replay-'+uuid.uuid4().hex;body={'date':day,'body':'Replay'}
            with concurrent.futures.ThreadPoolExecutor(max_workers=16) as pool:
                values=list(pool.map(lambda _:f.call('POST','/daily-items',body,tokens[0],key),range(16)))
            check('16 same-actor retries commit one private item',all(s==200 for s,_ in values) and len({v['id'] for _,v in values})==1)
            item=values[0][1]['id']
            with concurrent.futures.ThreadPoolExecutor(max_workers=8) as pool:
                values=list(pool.map(lambda i:f.call('PATCH','/daily-items/'+item,{'body':'Edit '+str(i)},tokens[0],uuid.uuid4().hex,1),range(8)))
            check('same-version edits retain one winner',sorted(s for s,_ in values)==[200]+[412]*7)

            def create(index,key=None):
                actor=index%2
                return f.call('POST','/tasks',{'title':'Cross assignment '+str(index),'description':'FK lock race',
                    'allDay':True,'startDate':day,'dueDate':day,'priority':'medium','assigneeIds':[ids[1-actor]]},
                    token=tokens[actor],key=key or uuid.uuid4().hex)
            with concurrent.futures.ThreadPoolExecutor(max_workers=16) as pool:
                values=list(pool.map(create,range(16)))
            check('cross-actor reciprocal assignments do not deadlock',all(s==201 for s,_ in values),{'statuses':[s for s,_ in values]})
            key='task-replay-'+uuid.uuid4().hex
            with concurrent.futures.ThreadPoolExecutor(max_workers=8) as pool:
                values=list(pool.map(lambda _:create(0,key),range(8)))
            check('task creation retries return one server-generated task',all(s==201 for s,_ in values) and len({v['taskId'] for _,v in values})==1)
            report['result']='PASS'
    finally:
        (OUT/'independent-writes-regression.json').write_text(json.dumps(report,ensure_ascii=False,indent=2)+'\n')


if __name__=='__main__':main()
