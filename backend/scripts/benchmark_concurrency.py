#!/usr/bin/env python3
"""Closed-loop capacity sample against an owned disposable database and service.

Build the current JAR first. Never targets the regular service or its database.
Reports contain timings and status codes, never credentials or response bodies.
"""
import argparse
import concurrent.futures
import datetime as dt
import http.client
import json
import math
import os
from pathlib import Path
import platform
import threading
import time
import uuid

from fixed_model_fixture import Fixture, PASSWORD


def run_sample(fixture, tokens, workload, concurrency, seconds, day):
    barrier = threading.Barrier(concurrency + 1)
    deadline = [0.0]

    def worker(index):
        connection = http.client.HTTPConnection('127.0.0.1', fixture.port, timeout=20)
        headers = {'Authorization': 'Bearer ' + tokens[index % len(tokens)],
                   'Content-Type': 'application/json'}
        results = []
        barrier.wait()
        count = 0
        try:
            while time.perf_counter() < deadline[0]:
                write = workload == 'write' or (workload == 'mixed' and (count + index) % 5 == 0)
                request_headers = dict(headers)
                request_headers['Authorization'] = 'Bearer ' + tokens[(count + index) % len(tokens)]
                if write:
                    request_headers['Idempotency-Key'] = 'bench-' + uuid.uuid4().hex
                start = time.perf_counter()
                try:
                    connection.request('POST' if write else 'GET',
                                       '/api/v1/daily-items' if write else '/api/v1/tasks?limit=20',
                                       json.dumps({'date': day, 'body': 'Capacity sample'}) if write else None,
                                       request_headers)
                    response = connection.getresponse()
                    response.read()
                    status = str(response.status)
                except (OSError, http.client.HTTPException) as error:
                    status = type(error).__name__
                    connection.close()
                results.append(((time.perf_counter() - start) * 1000, status))
                count += 1
        finally:
            connection.close()
        return results

    with concurrent.futures.ThreadPoolExecutor(max_workers=concurrency) as pool:
        pending = [pool.submit(worker, i) for i in range(concurrency)]
        started = time.perf_counter()
        deadline[0] = started + seconds
        barrier.wait()
        results = [result for future in pending for result in future.result()]
        elapsed = time.perf_counter() - started
    timings = sorted(row[0] for row in results)
    statuses = {}
    for _, status in results:
        statuses[status] = statuses.get(status, 0) + 1
    success = sum(count for status, count in statuses.items() if status.startswith('2'))

    def percentile(value):
        return round(timings[max(0, math.ceil(len(timings) * value) - 1)], 2) if timings else None

    return {'workload': workload, 'concurrency': concurrency, 'requests': len(results),
            'elapsed_seconds': round(elapsed, 3), 'successful_rps': round(success / elapsed, 2),
            'p50_ms': percentile(.5), 'p95_ms': percentile(.95), 'p99_ms': percentile(.99),
            'max_ms': round(max(timings), 2) if timings else None, 'statuses': statuses}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--seconds', type=float, default=5)
    parser.add_argument('--tasks', type=int, default=120)
    parser.add_argument('--concurrency', type=int, nargs='+', default=[1, 8, 32, 64])
    parser.add_argument('--port', type=int, default=18217)
    parser.add_argument('--output', type=Path, default=Path('output/concurrency-2026-12-17.json'))
    args = parser.parse_args()
    if args.seconds <= 0 or args.tasks < 1 or any(c < 1 for c in args.concurrency):
        parser.error('seconds, tasks and concurrency must be positive')
    # External notification channels stay off in the disposable fixture.
    os.environ['PANDORA_HR_CONTRACT_SMS_ENABLED'] = 'false'
    os.environ['PANDORA_FEISHU_ENABLED'] = 'false'
    fixture = Fixture(port=args.port, worker=True)
    fixture.log_path = args.output.with_suffix('.service.log').resolve()
    report = {'at': dt.datetime.now(dt.timezone(dt.timedelta(hours=8))).isoformat(),
              'machine': platform.machine(), 'platform': platform.platform(), 'cpu_count': os.cpu_count(),
              'method': 'closed-loop, persistent HTTP/1.1, local client and DB, one company, worker enabled',
              'pool_size': 8, 'task_count': args.tasks, 'seconds_per_sample': args.seconds,
              'samples': []}
    args.output.parent.mkdir(parents=True, exist_ok=True)
    with fixture as f:
        people = [key for key in f.identities if key != 'admin' and not key.startswith('other-')]
        tokens = []
        for person in people:
            status, session = f.login(person)
            assert status == 200, ('login failed', status)
            tokens.append(session['token'])
        report['employee_count'] = len(people)
        day = (dt.datetime.now(dt.timezone(dt.timedelta(hours=8))).date() + dt.timedelta(days=7)).isoformat()
        for index in range(args.tasks):
            status, _ = f.call('POST', '/tasks', {'title': 'Capacity task ' + str(index), 'description': 'Capacity fixture',
                'allDay': True, 'startDate': day, 'dueDate': day, 'priority': 'medium',
                'assigneeIds': [f.identities[people[index % len(people)]]['id']]},
                token=tokens[0], key='seed-' + uuid.uuid4().hex)
            assert status in (200, 201), ('task seed failed', status)
        for i in range(40):
            status, _ = f.call('GET', '/tasks?limit=20', token=tokens[i % len(tokens)])
            assert status == 200, ('warm-up failed', status)
        for workload in ('read', 'write', 'mixed'):
            for concurrency in args.concurrency:
                sample = run_sample(f, tokens, workload, concurrency, args.seconds, day)
                report['samples'].append(sample)
                args.output.write_text(json.dumps(report, ensure_ascii=False, indent=2) + '\n')
                print(json.dumps(sample), flush=True)
        # Exercise actual overlapping requests, not mocked transaction semantics.
        body = {'date': day, 'body': 'Concurrent replay'}
        key = 'race-' + uuid.uuid4().hex
        with concurrent.futures.ThreadPoolExecutor(max_workers=8) as pool:
            replayed = list(pool.map(lambda _: f.call('POST', '/daily-items', body,
                token=tokens[0], key=key), range(8)))
        assert all(status == 200 for status, _ in replayed), 'concurrent replay failed'
        ids = {result['id'] for _, result in replayed}
        assert len(ids) == 1, 'concurrent replay created multiple items'
        item_id = ids.pop()
        with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
            changed = list(pool.map(lambda i: f.call('PATCH', '/daily-items/' + item_id,
                {'body': 'Competing update ' + str(i)}, token=tokens[0],
                key='edit-' + uuid.uuid4().hex, version=1), range(2)))
        assert sorted(status for status, _ in changed) == [200, 412], 'stale update was not rejected'
        report['race_checks'] = {'same_key_8_requests_one_id': True,
                                 'competing_version_statuses': sorted(status for status, _ in changed)}
        # Verify removal with a valid HR session, keeping SMS available.
        founder = f.identities['founder']
        f.db.server_side("INSERT INTO hr_access_grants(organization_id,employee_id,granted_by) VALUES("
                         "'fixture-company','" + founder['id'] + "','fixture-company-admin')")
        status, session = f.call('POST', '/auth/sessions', {'accountType': 'employee',
            'phone': founder['identifier'], 'password': PASSWORD, 'purpose': 'hr'})
        assert status == 200, ('HR login failed', status)
        token = session['token']
        checks = {}
        for method, path in [('GET', '/hr/contracts/feishu'), ('POST', '/hr/contracts/feishu/preview'),
                             ('POST', '/hr/contracts/feishu/scan'),
                             ('PUT', '/hr/contracts/feishu/bindings/unused'),
                             ('DELETE', '/hr/contracts/feishu/bindings/unused'), ('GET', '/hr/contracts/sms')]:
            status, _ = f.call(method, path, {} if method in ('POST', 'PUT') else None, token=token)
            checks[method + ' ' + path] = status
            assert status == (200 if path.endswith('/sms') else 404), (path, status)
        report['removal_checks'] = checks
    report['fixture_cleaned'] = True
    args.output.write_text(json.dumps(report, ensure_ascii=False, indent=2) + '\n')


if __name__ == '__main__':
    main()
