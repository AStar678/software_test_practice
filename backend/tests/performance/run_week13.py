#!/usr/bin/env python3
"""JMeter load/stress/soak tests on an owned disposable local database.

Run with the Python environment containing psutil. JMeter 5.6.3 is external;
pass --jmeter to its bin/jmeter. No credentials or response bodies are exported.
"""
from __future__ import annotations

import argparse
import concurrent.futures
import csv
import datetime as dt
import hashlib
import json
import math
import os
from pathlib import Path
import platform
import secrets
import signal
import subprocess
import sys
import threading
import time
import uuid

import psutil

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / 'backend/scripts'))
from fixed_model_fixture import Fixture, PASSWORD, quote
from migration_precheck import DEFAULT_OPTION_FILE

STAGES = [
    ('pilot', 'mixed', 1, 8, 0),
    ('idle_1', 'mixed', 1, 35, 0),
    ('load_8', 'mixed', 8, 45, 0),
    ('load_32', 'mixed', 32, 45, 0),
    ('stress_64', 'mixed', 64, 45, 0),
    ('stress_128', 'mixed', 128, 45, 0),
    ('stress_256', 'mixed', 256, 45, 0),
    ('soak_8', 'mixed', 8, 180, 200),
    ('recovery_1', 'mixed', 1, 30, 0),
    ('login_1', 'login', 1, 20, 0),
    ('login_8', 'login', 8, 30, 0),
    ('login_16', 'login', 16, 30, 0),
]


def percentile(values, p):
    values = sorted(values)
    return round(values[max(0, math.ceil(len(values) * p) - 1)], 3) if values else None


def aggregate(rows):
    elapsed = [int(r['elapsed']) for r in rows]
    failures = [r for r in rows if r['success'] != 'true']
    first = min(int(r['timeStamp']) for r in rows)
    last = max(int(r['timeStamp']) + int(r['elapsed']) for r in rows)
    seconds = (last - first) / 1000
    codes = {}
    for r in rows:
        if r['success'] != 'true':
            key = r['responseCode'] + ':' + r.get('failureMessage', '')
            codes[key] = codes.get(key, 0) + 1
    return {'requests': len(rows), 'errors': len(failures), 'error_percent': round(100 * len(failures) / len(rows), 3),
            'seconds': round(seconds, 3), 'rps': round(len(rows) / seconds, 3),
            'successful_rps': round((len(rows) - len(failures)) / seconds, 3),
            'mean_ms': round(sum(elapsed) / len(elapsed), 3), 'p50_ms': percentile(elapsed, .5),
            'p90_ms': percentile(elapsed, .9), 'p95_ms': percentile(elapsed, .95),
            'p99_ms': percentile(elapsed, .99), 'max_ms': max(elapsed), 'failure_codes': codes}


def monitor_resources(stop, filename, app_pid, mysql_pid, jmeter):
    app, mysql = psutil.Process(app_pid), psutil.Process(mysql_pid)
    app.cpu_percent(); mysql.cpu_percent(); psutil.cpu_percent()
    before_disk, before_net = psutil.disk_io_counters(), psutil.net_io_counters()
    before_time = time.monotonic()
    fields = ['timestamp', 'app_cpu_core_percent', 'app_rss_mb', 'mysql_cpu_core_percent', 'mysql_rss_mb',
              'jmeter_cpu_core_percent', 'jmeter_rss_mb', 'system_cpu_percent', 'system_memory_percent',
              'available_mb', 'host_disk_read_bps', 'host_disk_write_bps', 'host_net_rx_bps', 'host_net_tx_bps']
    generator = None
    generator_processes = {}
    with filename.open('w') as handle:
        out = csv.DictWriter(handle, fields); out.writeheader()
        while not stop.wait(1):
            try:
                if generator is None:
                    generator = psutil.Process(jmeter.pid); generator.cpu_percent()
                for process in [generator] + generator.children(recursive=True):
                    if process.pid not in generator_processes:
                        process.cpu_percent()
                        generator_processes[process.pid] = process
                generator_cpu = generator_rss = 0
                for process in list(generator_processes.values()):
                    try:
                        generator_cpu += process.cpu_percent()
                        generator_rss += process.memory_info().rss
                    except psutil.NoSuchProcess:
                        generator_processes.pop(process.pid, None)
                disk, net, memory = psutil.disk_io_counters(), psutil.net_io_counters(), psutil.virtual_memory()
                now = time.monotonic(); span = now - before_time
                row = dict(timestamp=int(time.time()*1000), app_cpu_core_percent=app.cpu_percent(),
                           app_rss_mb=round(app.memory_info().rss/1048576, 2),
                           mysql_cpu_core_percent=mysql.cpu_percent(), mysql_rss_mb=round(mysql.memory_info().rss/1048576, 2),
                           jmeter_cpu_core_percent=generator_cpu, jmeter_rss_mb=round(generator_rss/1048576, 2),
                           system_cpu_percent=psutil.cpu_percent(), system_memory_percent=memory.percent,
                           available_mb=round(memory.available/1048576, 2),
                           host_disk_read_bps=round((disk.read_bytes-before_disk.read_bytes)/span),
                           host_disk_write_bps=round((disk.write_bytes-before_disk.write_bytes)/span),
                           host_net_rx_bps=round((net.bytes_recv-before_net.bytes_recv)/span),
                           host_net_tx_bps=round((net.bytes_sent-before_net.bytes_sent)/span))
                out.writerow(row); handle.flush()
                before_disk, before_net, before_time = disk, net, now
                if row['available_mb'] < 768 or row['app_rss_mb'] > 2048:
                    (filename.parent/'resource-stop.txt').write_text('Local resource guard: available RAM <768 MB or app RSS >2 GB')
                    os.killpg(jmeter.pid, signal.SIGTERM)
                    break
            except psutil.NoSuchProcess:
                break


def seed(f, count, tasks, users_csv, day, today):
    people = [v.copy() for k, v in f.identities.items() if k != 'admin' and not k.startswith('other-')]
    template = f.identities['alpha-one-employee']['id']
    statements = []
    for index in range(count - len(people)):
        employee = str(uuid.uuid4()); phone = str(13910000000 + index)
        people.append({'id': employee, 'identifier': phone})
        statements += [
            "INSERT INTO principals(id,organization_id,account_type) VALUES(" + quote(employee) + ",'fixture-company','employee')",
            "INSERT INTO users(id,organization_id,password_hash,display_name,phone,login_phone) SELECT "
            + quote(employee) + ",organization_id,password_hash," + quote('Load employee '+str(index)) + ','
            + quote(phone) + ',' + quote(phone) + ' FROM users WHERE id=' + quote(template),
            "INSERT INTO employee_placements(organization_id,employee_id,placement_type,department_id,team_id,position_id) "
            + 'SELECT organization_id,' + quote(employee) + ",'employee',department_id,team_id,position_id FROM employee_placements WHERE employee_id=" + quote(template)]
        if len(statements) >= 90:
            f.db.server_side(';'.join(statements)); statements.clear()
    if statements: f.db.server_side(';'.join(statements))
    for start in range(0, len(people), 40):
        statements = []
        for person in people[start:start+40]:
            person['token'] = secrets.token_urlsafe(32)
            statements.append('INSERT INTO auth_sessions(id,organization_id,user_id,token_hash,expires_at,purpose) VALUES('
                + ','.join(map(quote, (str(uuid.uuid4()), 'fixture-company', person['id'],
                    hashlib.sha256(person['token'].encode()).hexdigest()))) + ",UTC_TIMESTAMP()+INTERVAL 1 DAY,'app')")
        f.db.server_side(';'.join(statements))
    first_tasks = {}
    for index in range(tasks):
        person = people[index % len(people)]
        status, result = f.call('POST', '/tasks', {'title': 'Week13 baseline '+str(index),
            'description': 'Disposable baseline task', 'allDay': True, 'startDate': day, 'dueDate': day,
            'priority': 'medium', 'assigneeIds': [person['id']]}, token=people[0]['token'], key='seed-'+uuid.uuid4().hex)
        assert status in (200,201), ('seed task', status)
        first_tasks.setdefault(person['id'], result['taskId'])
        if (index+1) % 200 == 0: print('Seeded tasks:', index+1, flush=True)
    # Seed representative lists via the same validated write APIs.
    for person in people:
        for path, body in [('/daily-items', {'date':day,'body':'Baseline private item'}),
                           ('/work-logs', {'businessDate':today,'body':'Baseline work log'})]:
            status, _ = f.call('POST', path, body, token=person['token'], key='seed-'+uuid.uuid4().hex)
            assert status in (200,201), ('seed list', path, status)
    admin_status, admin = f.login('admin'); assert admin_status == 200
    for _ in range(80):
        if f.db.scalar("SELECT COUNT(*) FROM domain_events WHERE status='pending'") == 0: break
        status, _ = f.call('POST','/admin/worker/run-once',{},token=admin['token']); assert status == 200
    assert f.db.scalar("SELECT COUNT(*) FROM domain_events WHERE status='pending'") == 0
    with users_csv.open('w') as handle:
        os.chmod(users_csv,0o600)
        out = csv.writer(handle);out.writerow(['token','employeeId','taskId','phone','password'])
        for person in people:
            out.writerow([person['token'],person['id'],first_tasks[person['id']],person['identifier'],PASSWORD])
    return people


def race_checks(f, token, day):
    key='race-'+uuid.uuid4().hex; body={'date':day,'body':'Concurrent repeat'}
    with concurrent.futures.ThreadPoolExecutor(max_workers=16) as pool:
        results=list(pool.map(lambda _: f.call('POST','/daily-items',body,token=token,key=key),range(16)))
    assert all(status==200 for status,_ in results)
    ids={value['id'] for _,value in results};assert len(ids)==1
    item=ids.pop()
    with concurrent.futures.ThreadPoolExecutor(max_workers=8) as pool:
        edits=list(pool.map(lambda index:f.call('PATCH','/daily-items/'+item,{'body':'Concurrent '+str(index)},
            token=token,key='edit-'+uuid.uuid4().hex,version=1),range(8)))
    codes=sorted(status for status,_ in edits);assert codes==[200]+[412]*7
    return {'same_key_requests':16,'distinct_created_ids':1,'competing_version_statuses':codes}


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--jmeter',type=Path,required=True)
    parser.add_argument('--output',type=Path,default=ROOT/'output/week13-performance/run')
    parser.add_argument('--users',type=int,default=256)
    parser.add_argument('--tasks',type=int,default=1200)
    parser.add_argument('--only',nargs='*')
    args=parser.parse_args(); args.output=args.output.resolve();args.output.mkdir(parents=True,exist_ok=True)
    if args.users<256 or args.tasks<args.users:parser.error('Use >=256 fixture identities and at least one task per identity')
    if (args.output/'summary.json').exists():parser.error('Use a fresh output directory to preserve evidence')
    directory=Path(__file__).resolve().parent
    java=Path('/Library/Java/JavaVirtualMachines/jdk-21.jdk/Contents/Home/bin/java')
    javac=java.with_name('javac');jcmd=java.with_name('jcmd')
    subprocess.run([str(javac),'-d',str(args.output),str(directory/'Week13Monitor.java')],check=True)
    csvfile=args.output/'private-users.csv';snapshot=args.output/'private-baseline.sql'
    props=args.output/'jmeter-save.properties'
    props.write_text('\n'.join(['jmeter.save.saveservice.output_format=csv','jmeter.save.saveservice.print_field_names=true',
        'jmeter.save.saveservice.timestamp_format=ms','jmeter.save.saveservice.assertion_results_failure_message=true',
        'jmeter.save.saveservice.response_data=false','jmeter.save.saveservice.response_data.on_error=false',
        'jmeter.save.saveservice.samplerData=false','jmeter.save.saveservice.requestHeaders=false',
        'jmeter.save.saveservice.responseHeaders=false','jmeter.save.saveservice.url=false',
        'jmeter.reportgenerator.apdex_satisfied_threshold=1000','jmeter.reportgenerator.apdex_tolerated_threshold=3000'])+'\n')
    report={'started':dt.datetime.now(dt.timezone(dt.timedelta(hours=8))).isoformat(),
        'tool':'Apache JMeter 5.6.3','platform':platform.platform(),'cpu_logical':os.cpu_count(),
        'ram_gb':round(psutil.virtual_memory().total/1073741824,2),'users':args.users,'baseline_tasks':args.tasks,
        'source_pdf':'Week13 性能测试.pdf, page 28; metrics pages 7,12–17',
        'working_criterion':{'p95_ms':1000,'max_error_percent':1,'source':'Locally selected evaluation criterion; not a customer or course numeric requirement'},
        'configuration':{'app_heap':'-Xms256m -Xmx768m','db_pool':8,'worker':True,'http_timeout_ms':10000,
            'mixed_ratio':'40% task list, 10% task detail, 10% work logs, 10% notifications, 10% daily list, 10% daily create, 10% task create',
            'reset':'Restore an identical private snapshot and restart the fixture before each measured stage'},
        'jar_sha256':hashlib.sha256((ROOT/'backend/target/pandora-backend-0.1.0.jar').read_bytes()).hexdigest(),
        'stages':[]}
    def save(): (args.output/'summary.json').write_text(json.dumps(report,ensure_ascii=False,indent=2)+'\n')
    save()
    now=dt.datetime.now(dt.timezone(dt.timedelta(hours=8)));today=now.date().isoformat();day=(now.date()+dt.timedelta(days=7)).isoformat()
    old_options=os.environ.get('JAVA_TOOL_OPTIONS')
    os.environ['JAVA_TOOL_OPTIONS']='-Xms256m -Xmx768m -Djava.rmi.server.hostname=127.0.0.1 -Dcom.sun.management.jmxremote.port=18991 -Dcom.sun.management.jmxremote.rmi.port=18991 -Dcom.sun.management.jmxremote.host=127.0.0.1 -Dcom.sun.management.jmxremote.authenticate=false -Dcom.sun.management.jmxremote.ssl=false'
    os.environ['SPRING_DATASOURCE_HIKARI_REGISTER_MBEANS']='true'
    os.environ['PANDORA_HOLIDAY_BACKGROUND_ENABLED']='false'
    os.environ['PANDORA_HR_CONTRACT_SMS_ENABLED']='false'
    f=Fixture(port=18228,worker=True);f.log_path=args.output/'application.log'
    try:
        with f:
            if old_options is None:os.environ.pop('JAVA_TOOL_OPTIONS',None)
            else:os.environ['JAVA_TOOL_OPTIONS']=old_options
            print('Preparing 256 independent identities and baseline data',flush=True)
            people=seed(f,args.users,args.tasks,csvfile,day,today)
            report['mysql_version']=f.db.rows('SELECT VERSION()')[0][0]
            report['race_checks']=race_checks(f,people[0]['token'],day)
            mysqldump=['mysqldump','--defaults-file='+str(DEFAULT_OPTION_FILE),'-h','127.0.0.1','-P','13306',
                '--single-transaction','--set-gtid-purged=OFF','--no-tablespaces','--skip-comments',f.database]
            with snapshot.open('w') as handle:
                os.chmod(snapshot,0o600);subprocess.run(mysqldump,stdout=handle,check=True,stderr=subprocess.PIPE)
            mysql_pid=int(subprocess.check_output(['lsof','-tiTCP:13306','-sTCP:LISTEN'],text=True).strip().splitlines()[0])
            for name,mode,users,duration,think in STAGES:
                if args.only and name not in args.only:continue
                print('START',name,'users=',users,'duration=',duration,flush=True)
                f.process.terminate();f.process.wait(timeout=20)
                f.db.import_sql(snapshot,f.database);f.restart()
                # Same read warm-up after every restored baseline.
                for index in range(30):
                    code,_=f.call('GET','/tasks?limit=20',token=people[index%len(people)]['token']);assert code==200
                stage=args.output/name;stage.mkdir()
                if name=='soak_8':
                    subprocess.run([str(jcmd),str(f.process.pid),'GC.run'],stdout=(stage/'gc-before.txt').open('w'),check=True)
                jmxlog=(stage/'jmx-monitor.log').open('w')
                jmx=subprocess.Popen([str(java),'-cp',str(args.output),'Week13Monitor','18991',str(stage/'jmx.csv')],stdout=jmxlog,stderr=jmxlog)
                env=dict(os.environ);env.pop('JAVA_TOOL_OPTIONS',None);env.pop('JDK_JAVA_OPTIONS',None)
                env.update(JAVA_HOME=str(java.parents[1]),HEAP='-Xms256m -Xmx768m -XX:MaxMetaspaceSize=256m')
                cmd=[str(args.jmeter.resolve()),'-n','-t',str(directory/'week13.jmx'),'-q',str(props),
                    '-l',str(stage/'results.jtl'),'-j',str(stage/'jmeter.log'),'-e','-o',str(stage/'dashboard'),
                    '-Jusers='+str(users),'-Jduration='+str(duration),'-Jramp='+str(min(5,duration//4)),
                    '-Jthink='+str(think),'-Jmode='+mode,'-Jday='+day,'-Jtoday='+today,'-Jport=18228','-JusersCsv='+str(csvfile)]
                (stage/'command.json').write_text(json.dumps(cmd,indent=2)+'\n')
                console=(stage/'console.log').open('w')
                proc=subprocess.Popen(cmd,env=env,stdout=console,stderr=subprocess.STDOUT,start_new_session=True)
                stop=threading.Event();thread=threading.Thread(target=monitor_resources,args=(stop,stage/'resources.csv',f.process.pid,mysql_pid,proc),daemon=True);thread.start()
                try: proc.wait(timeout=duration+90)
                except subprocess.TimeoutExpired:os.killpg(proc.pid,signal.SIGKILL);proc.wait();raise
                finally:
                    if proc.poll() is None:os.killpg(proc.pid,signal.SIGTERM);proc.wait(timeout=15)
                    stop.set();thread.join(timeout=5);jmx.terminate();jmx.wait(timeout=10);jmxlog.close();console.close()
                assert proc.returncode==0,('JMeter failed',name,proc.returncode)
                assert not (stage/'resource-stop.txt').exists(),('resource guard',name)
                rows=list(csv.DictReader((stage/'results.jtl').open()))
                assert rows,('No samples',name)
                summary=aggregate(rows);summary.update(name=name,mode=mode,users=users,duration=duration,think_ms=think)
                summary['endpoints']={label:aggregate([row for row in rows if row['label']==label]) for label in sorted({row['label'] for row in rows})}
                summary['working_criterion_pass']=summary['p95_ms']<=1000 and summary['error_percent']<=1
                summary['task_count_after']=f.db.scalar('SELECT COUNT(*) FROM tasks')
                jmxrows=list(csv.DictReader((stage/'jmx.csv').open()))
                assert jmxrows and max(int(row['db_total']) for row in jmxrows)==8,('JMX pool collection failed',name)
                summary['db_pending_max']=max(int(row['db_pending']) for row in jmxrows)
                summary['db_active_max']=max(int(row['db_active']) for row in jmxrows)
                if name=='soak_8':
                    subprocess.run([str(jcmd),str(f.process.pid),'GC.run'],stdout=(stage/'gc-after.txt').open('w'),check=True)
                    heap=subprocess.check_output([str(jcmd),str(f.process.pid),'GC.heap_info'],text=True)
                    (stage/'heap-after.txt').write_text(heap)
                if name=='pilot':
                    assert summary['errors']==0,('Pilot business assertion failed; inspect JTL',summary['failure_codes'])
                report['stages'].append(summary);save()
                print('DONE',name,json.dumps({k:summary[k] for k in ['requests','error_percent','rps','p95_ms','db_pending_max']}),flush=True)
            report['final_race_checks']=race_checks(f,people[0]['token'],day);save()
        report['fixture_cleaned']=True
    finally:
        csvfile.unlink(missing_ok=True);snapshot.unlink(missing_ok=True)
        report['private_fixture_files_removed']=not csvfile.exists() and not snapshot.exists();save()
        if old_options is None:os.environ.pop('JAVA_TOOL_OPTIONS',None)
        else:os.environ['JAVA_TOOL_OPTIONS']=old_options
    print('COMPLETE',args.output,flush=True)


if __name__=='__main__':main()
