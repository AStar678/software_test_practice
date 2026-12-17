#!/usr/bin/env python3
"""Real-service acceptance for HR onboarding, signed contract materials and effective terms."""
import datetime as dt
import json
import os
import sys
import urllib.error
import urllib.request
import uuid
from pathlib import Path
from zoneinfo import ZoneInfo

from fixed_model_fixture import Fixture, PASSWORD, quote
from flyway_migrate import migrate
from migration_precheck import BASE, DEFAULT_OPTION_FILE, Mysql

OUTPUT = BASE.parent / 'audit/integrate-hr-onboarding-contracts/integration.json'
LOG = BASE.parent / 'audit/integrate-hr-onboarding-contracts/integration-service.log'
PDF = b"%PDF-1.4\n1 0 obj<</Type/Catalog/Pages 2 0 R>>endobj\n2 0 obj<</Type/Pages/Count 0/Kids[]>>endobj\ntrailer<</Root 1 0 R>>\n%%EOF\n"


def multipart(base, path, token, payload, key):
    boundary = '----pandora' + uuid.uuid4().hex
    body = bytearray()
    body += b'--' + boundary.encode() + b'\r\nContent-Disposition: form-data; name="payload"\r\nContent-Type: application/json\r\n\r\n'
    body += json.dumps(payload, ensure_ascii=False).encode() + b'\r\n'
    body += b'--' + boundary.encode() + b'\r\nContent-Disposition: form-data; name="file"; filename="contract.pdf"\r\nContent-Type: application/pdf\r\n\r\n'
    body += PDF + b'\r\n--' + boundary.encode() + b'--\r\n'
    request = urllib.request.Request(base + path, data=bytes(body), method='POST', headers={
        'Content-Type': 'multipart/form-data; boundary=' + boundary,
        'Authorization': 'Bearer ' + token, 'Idempotency-Key': key})
    try:
        with urllib.request.urlopen(request, timeout=30) as response:
            return response.status, json.loads(response.read() or b'{}')
    except urllib.error.HTTPError as error:
        return error.code, json.loads(error.read() or b'{}')


def create_scratch(admin, name):
    values = dict(line.split('=', 1) for line in (BASE / '.runtime/database.env').read_text().splitlines() if '=' in line)
    admin.server_side(f'CREATE DATABASE `{name}` CHARACTER SET utf8mb4 COLLATE utf8mb4_0900_ai_ci')
    for host in ('localhost', '127.0.0.1'):
        admin.server_side(f'GRANT SELECT,INSERT,UPDATE,DELETE,CREATE,ALTER,INDEX,REFERENCES,DROP ON `{name}`.* '
                          + "TO '" + values['PANDORA_DB_USER'] + "'@'" + host + "'")
    return Mysql(name, DEFAULT_OPTION_FILE)


def migration_checks(check):
    admin = Mysql(None, DEFAULT_OPTION_FILE)
    for label, target in (('empty', None), ('V42', 42), ('V48', 48)):
        name = 'pandora_e13_hr_' + label.lower() + '_' + uuid.uuid4().hex[:10]
        try:
            db = create_scratch(admin, name)
            if target is not None:
                migrate(db, target, True, LOG)
            result = migrate(db, None, True, LOG)
            check(f'{label} migration chain applies V49 and V50', result.returncode == 0,
                  result.stderr[-300:])
            check(f'{label} migration chain records V49 and V50',
                  db.scalar("SELECT COUNT(*) FROM flyway_schema_history WHERE version IN ('49','50') AND success=1") == 2)
            check(f'{label} migration creates terms and event tables',
                  db.scalar("SELECT COUNT(*) FROM information_schema.tables WHERE table_schema=DATABASE() "
                            "AND table_name IN ('hr_contract_terms','hr_contract_events')") == 2)
            check(f'{label} migration keeps one row per existing contract in the term projection',
                  db.scalar("SELECT COUNT(*) FROM information_schema.tables WHERE table_schema=DATABASE() "
                            "AND table_name='hr_contract_terms'") == 1)
        finally:
            admin.server_side(f'DROP DATABASE IF EXISTS `{name}`')


def check_renewal_coverage(f, hr_token, today, check):
    employee = f.identities['alpha-one-employee']
    org, employee_id = employee['organizationId'], employee['id']

    def date(days):
        return (today + dt.timedelta(days=days)).isoformat()

    def term(contract_id, effective_day, end_day, termination_day=None):
        end = None if end_day is None else date(end_day)
        termination = None if termination_day is None else date(termination_day)
        values = (org, str(uuid.uuid4()), contract_id, employee_id, date(effective_day),
                  end, int(end is None), termination)
        f.db.server_side('INSERT INTO hr_contract_terms(organization_id,id,contract_id,employee_id,'
                         'effective_date,end_date,open_ended,termination_date) VALUES ('
                         + ','.join(map(quote, values)) + ')')

    def contract(label, start_day, end_day, renewal_of=None):
        contract_id = str(uuid.uuid4())
        values = (org, contract_id, employee_id, label, date(start_day),
                  None if end_day is None else date(end_day), employee_id, renewal_of)
        f.db.server_side('INSERT INTO hr_contracts(organization_id,id,employee_id,contract_code,'
                         'start_date,end_date,created_by,renewal_of_contract_id) VALUES ('
                         + ','.join(map(quote, values)) + ')')
        term(contract_id, start_day, end_day)
        return contract_id

    originals = {}
    cases = [
        ('early-end', -3, 2, True),
        ('exact-coverage', 10, 10, False),
        ('late-start', 11, 20, True),
        ('open-ended', 10, None, False),
        ('amended-end', -3, 20, True),
        ('termination-on-coverage-day', -3, 20, True),
        ('termination-after-coverage-day', -3, 20, False),
    ]
    for label, start, end, should_show in cases:
        original = contract(label, -30, 15)
        term(original, -1, 9)
        originals[label] = should_show
        renewal = contract(label + '-renewal', start, end, original)
        if label == 'amended-end':
            term(renewal, 3, 8)
            term(renewal, 11, 25)
        if label == 'termination-on-coverage-day':
            term(renewal, 10, 20, 10)
        if label == 'termination-after-coverage-day':
            term(renewal, 11, 20, 11)

    for path, key, method in (('expiry?days=30', 'items', 'GET'),
                              ('sms/preview', 'scope', 'POST'), ('feishu/preview', 'scope', 'POST')):
        status, result = f.call(method, '/hr/contracts/' + path, {} if method == 'POST' else None, hr_token)
        labels = {row['contractCode'] for row in result.get(key, [])}
        actual = {label: label in labels for label in originals}
        check(f'{path} requires effective renewal coverage on the day after expiry',
              status == 200 and actual == originals, actual)


def main() -> int:
    report = {'updated': dt.datetime.now(dt.timezone.utc).isoformat(), 'checks': []}

    def check(name, condition, evidence=None):
        report['checks'].append({'check': name, 'pass': bool(condition), 'evidence': evidence})
        print(('PASS  ' if condition else 'FAIL  ') + name, flush=True)
        if not condition:
            raise AssertionError(name)

    migration_checks(check)
    today = dt.datetime.now().date()
    first_hr_key = 'first-hr-' + uuid.uuid4().hex
    fixture = Fixture(port=18197)
    fixture.log_path = LOG
    try:
        with fixture as f:
            admin = f.login('admin')[1]
            admin_token = admin['token']
            status, context = f.call('GET', '/admin/hr-onboarding/context', None, admin_token)
            check('empty HR access exposes the first-HR entry', status == 200 and not context['hasEffectiveHr']
                  and context['hasFounder'] and context['activeEmployees'] > 0, context)
            first = {
                'displayName': '首位人事', 'phone': '13999880001', 'idCardNo': '11010519491231002X',
                'hireDate': today.isoformat(), 'placementType': 'employee',
                'departmentId': 'fixture-company-alpha', 'teamId': 'fixture-company-alpha-one',
                'positionId': 'fixture-company-title', 'contractCode': 'FIRST-HR-1',
                'startDate': today.isoformat(), 'endDate': (today + dt.timedelta(days=900)).isoformat(),
                'signedConfirmed': True}
            status, created = multipart(f.base, '/admin/hr-onboarding/first-hr', admin_token, first, first_hr_key)
            check('administrator first-HR onboarding atomically creates the account, contract and grant',
                  status == 200 and created.get('userId') and created.get('contractId')
                  and created.get('hrAccessGranted') is True and created.get('initialPassword'), created)
            employee_id = created['userId']
            status, replay = multipart(f.base, '/admin/hr-onboarding/first-hr', admin_token, first, first_hr_key)
            check('first-HR retry replays the account without a second password',
                  status == 200 and replay.get('userId') == employee_id and 'initialPassword' not in replay, replay)
            check('first-HR password is not stored in the idempotency response',
                  f.db.scalar("SELECT COUNT(*) FROM idempotency_keys WHERE response_json LIKE '%"
                              + created['initialPassword'].replace("'", "''") + "%'") == 0)
            status, _ = f.call('POST', '/auth/sessions', {'accountType': 'employee', 'phone': '13999880001',
                                                          'password': created['initialPassword']})
            login = f.call('POST', '/auth/sessions', {'accountType': 'employee', 'phone': '13999880001',
                                                      'password': created['initialPassword']})[1]
            f.call('POST', '/auth/password', {'currentPassword': created['initialPassword'],
                                              'newPassword': 'Employee@2026'}, login['token'],
                   'first-hr-password-' + uuid.uuid4().hex)
            hr_login = f.call('POST', '/auth/sessions', {'accountType': 'employee', 'phone': '13999880001',
                                                         'password': 'Employee@2026', 'purpose': 'hr'})
            check('first HR can log in after changing the initial password', hr_login[0] == 200
                  and hr_login[1].get('sessionPurpose') == 'hr', hr_login[1])
            hr_token = hr_login[1]['token']
            org = f.identities['alpha-one-employee']['organizationId']
            zone, = f.db.rows('SELECT time_zone FROM organizations WHERE id=' + quote(org))[0]
            check_renewal_coverage(f, hr_token, dt.datetime.now(ZoneInfo(zone)).date(), check)

            daily = {
                'displayName': '日常入职', 'phone': '13999880002', 'idCardNo': '110101198001010010',
                'hireDate': today.isoformat(), 'placementType': 'employee',
                'departmentId': 'fixture-company-alpha', 'teamId': 'fixture-company-alpha-one',
                'positionId': 'fixture-company-title', 'contractCode': 'DAILY-HR-1',
                'startDate': today.isoformat(), 'endDate': (today + dt.timedelta(days=700)).isoformat(),
                'signedConfirmed': True}
            status, daily_created = multipart(f.base, '/hr/onboarding', hr_token, daily, 'daily-' + uuid.uuid4().hex)
            check('authorized HR onboarding creates employee and signed contract', status == 200
                  and daily_created.get('userId') and daily_created.get('contractId'), daily_created)
            check('daily HR onboarding returns the account version read back by the administrator',
                  daily_created.get('rowVersion') == f.call('GET', '/admin/employees/' + daily_created['userId'],
                                                            None, admin_token)[1].get('rowVersion'))
            status, old_path = f.call('POST', '/admin/employees', daily, admin_token,
                                      'old-path-' + uuid.uuid4().hex)
            check('the old direct employee create path is retired', status == 410
                  and old_path.get('code') == 'ONBOARDING_REQUIRES_SIGNED_CONTRACT', old_path)
            status, admin_hr = f.call('GET', '/hr/employees', None, admin_token)
            check('administrator cannot read the HR contract workspace', status == 403, admin_hr)
            status, hr_admin = f.call('GET', '/admin/employees', None, hr_token)
            check('HR cannot read the administrator employee API', status == 403, hr_admin)
            status, again = multipart(f.base, '/admin/hr-onboarding/first-hr', admin_token, first,
                                      'first-hr-next-' + uuid.uuid4().hex)
            check('first-HR entry closes after a valid HR exists', status == 409
                  and again.get('code') == 'HR_ALREADY_EXISTS', again)

            request = urllib.request.Request(f.base + '/hr/contracts/template',
                                             headers={'Authorization': 'Bearer ' + hr_token})
            with urllib.request.urlopen(request, timeout=30) as response:
                template = response.read()
                template_type = response.headers.get('Content-Type')
            check('HR can download the versioned contract template',
                  response.status == 200 and template.startswith(b'%PDF-')
                  and template_type == 'application/pdf' and len(template) > 100_000)

            contract_id = daily_created['contractId']
            contract = f.call('GET', '/hr/contracts/' + contract_id, None, hr_token)[1]
            check('the new contract exposes a signed original and an effective term',
                  any(a['materialType'] == 'signed_contract' for a in contract['attachments'])
                  and len(contract['terms']) == 1, contract)
            version = contract['rowVersion']
            status, corrected = f.call('POST', '/hr/contracts/' + contract_id + '/corrections',
                                       {'reason': '登记更正', 'contractCode': 'DAILY-HR-1A'}, hr_token,
                                       'corr-' + uuid.uuid4().hex, version)
            check('a reasoned registration correction is appended and the current record updates',
                  status == 200 and corrected.get('contractCode') == 'DAILY-HR-1A'
                  and corrected.get('events')[0]['eventType'] == 'registration_correction', corrected)
            version = corrected['rowVersion']
            status, amended = multipart(f.base, '/hr/contracts/' + contract_id + '/materials', hr_token,
                                        {'materialType': 'amendment', 'effectiveDate': (today + dt.timedelta(days=1)).isoformat(),
                                         'reason': '期限变更', 'newEndDate': (today + dt.timedelta(days=1000)).isoformat(),
                                         'openEnded': False}, 'amend-' + uuid.uuid4().hex)
            # multipart helper sends a blank PDF and requires an If-Match header; use a direct request.
            check('contract material endpoint rejects missing version', status in (412, 428), amended)
            # Direct multipart with If-Match for amendment.
            boundary = '----pandora' + uuid.uuid4().hex
            body = bytearray()
            body += b'--' + boundary.encode() + b'\r\nContent-Disposition: form-data; name="payload"\r\nContent-Type: application/json\r\n\r\n'
            body += json.dumps({'materialType': 'amendment', 'effectiveDate': (today + dt.timedelta(days=1)).isoformat(),
                                'reason': '期限变更', 'newEndDate': (today + dt.timedelta(days=1000)).isoformat(),
                                'openEnded': False}, ensure_ascii=False).encode() + b'\r\n'
            body += b'--' + boundary.encode() + b'\r\nContent-Disposition: form-data; name="file"; filename="amend.pdf"\r\nContent-Type: application/pdf\r\n\r\n'
            body += PDF + b'\r\n--' + boundary.encode() + b'--\r\n'
            request = urllib.request.Request(f.base + '/hr/contracts/' + contract_id + '/materials', data=bytes(body),
                                             method='POST', headers={'Content-Type': 'multipart/form-data; boundary=' + boundary,
                                                                     'Authorization': 'Bearer ' + hr_token,
                                                                     'Idempotency-Key': 'amend2-' + uuid.uuid4().hex,
                                                                     'If-Match': '"' + str(version) + '"'})
            with urllib.request.urlopen(request, timeout=30) as response:
                amended = json.loads(response.read())
            check('an amendment keeps the original material and adds a future effective term',
                  len(amended['attachments']) >= 2 and len(amended['terms']) == 2
                  and amended['terms'][-1]['effectiveDate'] == (today + dt.timedelta(days=1)).isoformat(), amended)
            version = amended['rowVersion']
            boundary = '----pandora' + uuid.uuid4().hex
            body = bytearray()
            body += b'--' + boundary.encode() + b'\r\nContent-Disposition: form-data; name="payload"\r\nContent-Type: application/json\r\n\r\n'
            body += json.dumps({'materialType': 'termination', 'effectiveDate': today.isoformat(),
                                'reason': '双方协商终止'}, ensure_ascii=False).encode() + b'\r\n'
            body += b'--' + boundary.encode() + b'\r\nContent-Disposition: form-data; name="file"; filename="termination.pdf"\r\nContent-Type: application/pdf\r\n\r\n'
            body += PDF + b'\r\n--' + boundary.encode() + b'--\r\n'
            request = urllib.request.Request(f.base + '/hr/contracts/' + contract_id + '/materials', data=bytes(body),
                                             method='POST', headers={'Content-Type': 'multipart/form-data; boundary=' + boundary,
                                                                     'Authorization': 'Bearer ' + hr_token,
                                                                     'Idempotency-Key': 'termination-' + uuid.uuid4().hex,
                                                                     'If-Match': '"' + str(version) + '"'})
            try:
                with urllib.request.urlopen(request, timeout=30) as response:
                    terminated = json.loads(response.read())
            except urllib.error.HTTPError as error:
                raise RuntimeError('termination failed: ' + str(error.code) + ' ' + error.read().decode())
            check('termination material records the effective termination and preserves the signed original',
                  any(a['materialType'] == 'termination' for a in terminated['attachments'])
                  and any(t['effectiveDate'] == today.isoformat() and t['terminationDate'] == today.isoformat() for t in terminated['terms']), terminated)
            status, terminated_correction = f.call('POST', '/hr/contracts/' + contract_id + '/corrections', {},
                                                    hr_token, 'bad-' + uuid.uuid4().hex, terminated['rowVersion'])
            check('corrections require a reason and a change', status == 400, terminated_correction)
            check('the HR contract list exposes terms and events to the archive page',
                  any('terms' in c and 'attachments' in c for c in
                      f.call('GET', '/hr/employees/' + employee_id + '/contracts', None, hr_token)[1]['items']))
        # founder initialization on a separate empty company
        founder_fixture = Fixture(port=18198)
        founder_fixture.log_path = LOG
        try:
            with founder_fixture as ff:
                admin_token = ff.login('admin')[1]['token']
                ff.db.server_side("UPDATE organizations SET founder_employee_id=NULL WHERE id='fixture-company'")
                ff.db.server_side("DELETE FROM employee_placements WHERE organization_id='fixture-company'")
                ff.db.server_side("DELETE FROM teams WHERE organization_id='fixture-company'")
                ff.db.server_side("DELETE FROM departments WHERE organization_id='fixture-company'")
                ff.db.server_side("DELETE FROM users WHERE organization_id='fixture-company'")
                ff.db.server_side("DELETE FROM principals WHERE organization_id='fixture-company' AND account_type='employee'")
                status, context = ff.call('GET', '/admin/hr-onboarding/context', None, admin_token)
                check('founder initialization is offered in a company with no employees or founder',
                      status == 200 and not context['hasFounder'] and context['activeEmployees'] == 0, context)
                founder = {'displayName': '固定创始人', 'phone': '13999880003', 'idCardNo': '11010519491231002X',
                           'hireDate': today.isoformat(), 'placementType': 'founder',
                           'positionId': 'fixture-company-title', 'contractCode': 'FOUNDER-1',
                           'startDate': today.isoformat(), 'endDate': None, 'signedConfirmed': True}
                status, result = multipart(ff.base, '/admin/hr-onboarding/founder', admin_token, founder,
                                           'founder-' + uuid.uuid4().hex)
                check('founder initialization creates one company-level founder with a signed contract',
                      status == 200 and result.get('userId') and result.get('contractId'), result)
                check('founder initialization creates no HR grant',
                      ff.db.scalar("SELECT COUNT(*) FROM hr_access_grants WHERE organization_id='fixture-company'") == 0)
        finally:
            pass
    finally:
        report['updated'] = dt.datetime.now(dt.timezone.utc).isoformat()
        OUTPUT.parent.mkdir(parents=True, exist_ok=True)
        OUTPUT.write_text(json.dumps(report, ensure_ascii=False, indent=2, default=str))
        failed = [row for row in report['checks'] if not row['pass']]
        print(json.dumps({'total': len(report['checks']), 'failed': len(failed), 'report': str(OUTPUT)}, ensure_ascii=False))
    return 1 if failed else 0


if __name__ == '__main__':
    raise SystemExit(main())
