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

OUTPUT = BASE / '.runtime/renew-integration.json'
LOG = BASE / '.runtime/renew-integration-service.log'
PDF = b"%PDF-1.4\n1 0 obj<</Type/Catalog/Pages 2 0 R>>endobj\n2 0 obj<</Type/Pages/Count 0/Kids[]>>endobj\ntrailer<</Root 1 0 R>>\n%%EOF\n"
DOCX = BASE / 'demo-assets' / '劳动合同识别示例.docx'
DOCX_MEDIA = 'application/vnd.openxmlformats-officedocument.wordprocessingml.document'


def multipart(base, path, token, payload, key, filename='contract.pdf', content=PDF, content_type='application/pdf', method='POST', version=None):
    boundary = '----pandora' + uuid.uuid4().hex
    body = bytearray()
    body += b'--' + boundary.encode() + b'\r\nContent-Disposition: form-data; name="payload"\r\nContent-Type: application/json\r\n\r\n'
    body += json.dumps(payload, ensure_ascii=False).encode() + b'\r\n'
    body += b'--' + boundary.encode() + b'\r\nContent-Disposition: form-data; name="file"; filename="' + filename.encode() + b'"\r\nContent-Type: ' + content_type.encode() + b'\r\n\r\n'
    body += content + b'\r\n--' + boundary.encode() + b'--\r\n'
    request = urllib.request.Request(base + path, data=bytes(body), method=method, headers={
        'Content-Type': 'multipart/form-data; boundary=' + boundary,
        'Authorization': 'Bearer ' + token, 'Idempotency-Key': key})
    if version is not None: request.add_header('If-Match',f'"{version}"')
    try:
        with urllib.request.urlopen(request, timeout=30) as response:
            return response.status, json.loads(response.read() or b'{}')
    except urllib.error.HTTPError as error:
        return error.code, json.loads(error.read() or b'{}')


def _download(base, path, token):
    request = urllib.request.Request(base + path, headers={'Authorization': 'Bearer ' + token})
    try:
        with urllib.request.urlopen(request, timeout=30) as response:
            return response.status, response.read(), dict(response.headers)
    except urllib.error.HTTPError as error:
        return error.code, error.read(), dict(error.headers)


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
            check(f'{label} migration chain records V49, V50 and V58',
                  db.scalar("SELECT COUNT(*) FROM flyway_schema_history WHERE version IN ('49','50','58') AND success=1") == 3)
            check(f'{label} migration creates terms, event and supplement tables',
                  db.scalar("SELECT COUNT(*) FROM information_schema.tables WHERE table_schema=DATABASE() "
                            "AND table_name IN ('hr_contract_terms','hr_contract_events','hr_contract_supplements')") == 3)
            check(f'{label} migration allows DOCX contract attachments',
                  db.scalar("SELECT COUNT(*) FROM information_schema.check_constraints WHERE constraint_schema=DATABASE() "
                            "AND constraint_name='ck_hr_attachment_type' AND check_clause LIKE '%wordprocessingml%'") == 1)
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
        ('unlinked', 10, 20, True),
        ('linked-overlap', -3, 20, True),
        ('termination-after-coverage-day', 10, 20, False),
    ]
    for label, start, end, should_show in cases:
        original = contract(label, -30, 15)
        term(original, -1, 9)
        originals[label] = should_show
        renewal = contract(label + '-renewal', start, end, None if label=='unlinked' else original)
        if label == 'amended-end':
            term(renewal, 3, 8)
            term(renewal, 11, 25)
        if label == 'termination-on-coverage-day':
            term(renewal, 10, 20, 10)
        if label == 'termination-after-coverage-day':
            term(renewal, 11, 20, 11)

    for path, key, method in (('expiry?days=30', 'items', 'GET'),
                              ('sms/preview', 'scope', 'POST')):
        status, result = f.call(method, '/hr/contracts/' + path, {} if method == 'POST' else None, hr_token)
        labels = {row['contractCode'] for row in result.get(key, [])}
        actual = {label: label in labels for label in originals}
        check(f'{path} requires effective renewal coverage on the day after expiry',
              status == 200 and actual == originals, actual)

    # Isolated service only. Seed pre-existing queue entries and claim through a simulated gateway.
    queued = {}
    for label in ('exact-coverage','late-start','unlinked','linked-overlap'):
        outbox = str(uuid.uuid4())
        queued[label] = outbox
        f.db.server_side("INSERT INTO sms_outbox(id,organization_id,recipient,content,idempotency_key) VALUES("
                         + ','.join(map(quote,(outbox,org,employee['identifier'],'test',outbox))) + ')')
        f.db.server_side("INSERT INTO hr_contract_alerts(organization_id,contract_id,employee_id,band,end_date,outbox_id) SELECT "
                         "organization_id,id,employee_id,30,"+quote(date(9))+","+quote(outbox)
                         +" FROM hr_contracts WHERE organization_id="+quote(org)+" AND contract_code="+quote(label))
    req = urllib.request.Request(f.base+'/gateway/sms/pending?limit=10',
                                 headers={'X-Gateway-Token':f.launch_env['PANDORA_SMS_GATEWAY_TOKEN']})
    with urllib.request.urlopen(req,timeout=20) as response:
        claimed={row['id'] for row in json.load(response)['items']}
    check('simulated gateway skips continuous renewal but retains gaps and overlaps',
          claimed=={value for key,value in queued.items() if key!='exact-coverage'} and
          f.db.scalar("SELECT COUNT(*) FROM sms_outbox WHERE status='FAILED' AND id="+quote(queued['exact-coverage']))==1)


def check_archive_matching(f, token, fields, check):
    for mode, key in [('registration', 'beta-one-employee'), ('renewal', 'beta-two-employee')]:
        employee = f.identities[key]['id']
        path = '/hr/employees/' + employee + '/contracts'
        payload = dict(contractCode=fields['contractCode'], startDate=fields['contractStartDate'],
                       endDate=fields['contractEndDate'], regularSalary=fields['regularSalary'], signedConfirmed=True)
        if mode == 'renewal':
            status, parent = multipart(f.base, path, token, dict(contractCode='prior', startDate='2025-01-01',
                                       endDate='2026-11-30', signedConfirmed=True), uuid.uuid4().hex)
            check('PDF predecessor accepts manual entry', status == 200)
            payload.update(renewalOfContractId=parent['id'], renewalOfRowVersion=parent['rowVersion'])

        def counts():
            return [f.db.scalar('SELECT COUNT(*) FROM '+table+' WHERE employee_id='+quote(employee))
                    for table in ('hr_contracts','hr_contract_attachments','hr_contract_terms','hr_contract_supplements')]

        def archive(body):
            return multipart(f.base, path, token, body, uuid.uuid4().hex, 'signed.docx', DOCX.read_bytes(), DOCX_MEDIA)

        before = counts()
        for field, value, label in [('contractCode','wrong','合同编号'), ('startDate','2026-12-02','合同开始日'),
                                    ('endDate','2029-12-01','合同截止日'), ('endDate',None,'合同截止日'),
                                    ('regularSalary','private-draft','正式工资')]:
            wrong = {**payload, field:value}
            if value is None:
                del wrong[field]
            status, error = archive(wrong)
            check(mode+' rejects DOCX mismatch '+field+' without writes',
                  status == 409 and error.get('code') == 'CONTRACT_FIELD_MISMATCH'
                  and label in error['message'] and fields['regularSalary'] not in str(error)
                  and 'private-draft' not in str(error) and counts() == before)
        status, saved = archive(payload)
        check(mode+' accepts corrected DOCX and fills omitted recognized terms',
              status == 200 and saved['supplements']['workLocation'] == fields['workLocation']
              and counts() == [n+1 for n in before])


def check_same_day_correction(f, token, today, check):
    def day(offset):
        return (today + dt.timedelta(days=offset)).isoformat()

    def expiry(contract_id):
        status, result = f.call('GET','/hr/contracts/expiry?days=30',None,token)
        assert status == 200
        return [item['effectiveEndDate'] for item in result['items'] if item['id'] == contract_id]

    for key, end in [('alpha-two-employee',day(20)), ('beta-head',None)]:
        employee = f.identities[key]['id']
        path = '/hr/employees/'+employee+'/contracts'
        status, original = multipart(f.base,path,token,dict(contractCode='initial', startDate=day(-30),
                                     endDate=day(5),signedConfirmed=True),uuid.uuid4().hex)
        check('original appears in expiry list',status == 200 and expiry(original['id']) == [day(5)])
        contract = '/hr/contracts/'+original['id']
        status, amended = multipart(f.base,contract+'/materials',token,dict(materialType='amendment',
                                    effectiveDate=day(-30),newEndDate=end,openEnded=end is None,reason='signed'),
                                    uuid.uuid4().hex,version=original['rowVersion'])
        expected = [end] if end else []
        check('same-day amendment updates expiry', status == 200 and expiry(original['id']) == expected)
        for change in [dict(contractCode='corrected'),dict(endDate=day(8)),dict(startDate=day(-31))]:
            status, saved = f.call('POST',contract+'/corrections',dict(reason='registration',**change),
                                   token,uuid.uuid4().hex,amended['rowVersion'])
            row = f.call('GET',contract,None,token)[1]
            check('same-day agreement survives '+next(iter(change))+' correction '+('fixed' if end else 'open'),
                  status == 200 and row['contractCode'] == 'corrected' and row.get('effectiveEndDate') == end
                  and row.get('renewalStart') == (day(21) if end else None) and expiry(original['id']) == expected
                  and row['attachments'] == amended['attachments'] and row['events'][:-1] == amended['events']
                  and row['events'][-1]['eventType'] == 'registration_correction'
                  and (change.get('startDate') or row['terms'] == amended['terms']))
            amended = saved
        agreement = next(a for a in row['attachments'] if a['materialType']=='amendment')
        check('signed amendment remains downloadable',
              _download(f.base,'/hr/attachments/'+agreement['id']+'/download',token)[1] == PDF)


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
    os.environ['PANDORA_SMS_GATEWAY_TOKEN'] = uuid.uuid4().hex
    os.environ['PANDORA_HR_CONTRACT_SMS_ENABLED'] = 'true'
    os.environ['PANDORA_HR_SMS_ALLOWED_PHONES'] = ''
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
            check('HR can download the versioned DOCX contract template',
                  response.status == 200 and template.startswith(b'PK')
                  and template_type == 'application/vnd.openxmlformats-officedocument.wordprocessingml.document'
                  and len(template) > 10_000)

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

            # Delivered DOCX example: real preview, actual onboarding, stored terms and DOCX download.
            docx_bytes = DOCX.read_bytes()
            status, preview = multipart(f.base, '/hr/onboarding/preview', hr_token, {},
                                        'docx-preview-' + uuid.uuid4().hex, '劳动合同识别示例.docx', docx_bytes, DOCX_MEDIA)
            fields = preview.get('fields') or {}
            check('delivered DOCX example is recognized with staff and contract terms',
                  status == 200 and preview.get('mediaType') == DOCX_MEDIA
                  and fields.get('employeeName') == '林晓岚' and fields.get('regularSalary') == '正式工资为人民币10000元/月。'
                  and fields.get('workLocation') == '北京市朝阳区示例路88号'
                  and fields.get('signingDate') == '2026-11-28', preview)
            check_archive_matching(f, hr_token, fields, check)
            check_same_day_correction(f, hr_token, dt.datetime.now(ZoneInfo(zone)).date(), check)
            docx_payload = {
                'displayName': fields.get('employeeName'), 'phone': fields.get('loginPhone'),
                'idCardNo': fields.get('idCardNo'), 'hireDate': fields.get('actualHireDate'),
                'placementType': 'employee', 'departmentId': 'fixture-company-alpha',
                'teamId': 'fixture-company-alpha-one', 'positionId': 'fixture-company-title',
                'contractCode': fields.get('contractCode'), 'startDate': fields.get('contractStartDate'),
                'endDate': fields.get('contractEndDate'), 'signedConfirmed': True,
                **{key: fields.get(key) for key in ('workContent','workLocation','probationPeriod','probationSalary',
                    'regularSalary','salaryStructure','payDay','workingHours','leaveArrangement','socialInsurance',
                    'benefits','laborProtection','otherTerms','signingDate')},
            }
            before_users = f.db.scalar('SELECT COUNT(*) FROM users')
            status, docx_created = multipart(f.base, '/hr/onboarding', hr_token, docx_payload,
                                             'docx-onboard-' + uuid.uuid4().hex, '劳动合同识别示例.docx', docx_bytes, DOCX_MEDIA)
            check('delivered DOCX example completes real onboarding atomically',
                  status == 200 and docx_created.get('userId') and docx_created.get('contractId'), docx_created)
            check('DOCX onboarding creates exactly one employee and keeps hire/start dates independent',
                  f.db.scalar('SELECT COUNT(*) FROM users') == before_users + 1
                  and f.call('GET', '/hr/employees/' + docx_created['userId'], None, hr_token)[1]['hireDate'] == '2026-12-01')
            status, docx_contract = f.call('GET', '/hr/contracts/' + docx_created['contractId'], None, hr_token)
            check('DOCX contract exposes stored terms, signing date and DOCX attachment',
                  status == 200 and docx_contract['supplements']['regularSalary'] == fields.get('regularSalary')
                  and docx_contract['supplements']['workContent'] == fields.get('workContent')
                  and docx_contract['supplements']['signingDate'] == '2026-11-28'
                  and any(a['contentType'] == DOCX_MEDIA for a in docx_contract['attachments']), docx_contract)
            docx_attachment = next(a for a in docx_contract['attachments'] if a['contentType'] == DOCX_MEDIA)
            status, downloaded_docx, headers = _download(f.base, '/hr/attachments/' + docx_attachment['id'] + '/download', hr_token)
            check('authorized HR downloads the exact archived DOCX with correct media type',
                  status == 200 and downloaded_docx == docx_bytes
                  and headers.get('Content-Type', '').startswith(DOCX_MEDIA), headers.get('Content-Type'))
            path = '/hr/employees/' + docx_created['userId'] + '/contracts'
            payload = {'contractCode': 'DOCX-RENEW-1', 'startDate': '2029-12-01', 'endDate': '2032-11-30',
                       'renewalOfContractId': docx_created['contractId'], 'signedConfirmed': True,
                       'renewalOfRowVersion': docx_contract['rowVersion'], 'regularSalary': '人民币12000元/月。'}
            for change in [{'renewalOfContractId': None}, {'renewalOfContractId': contract_id},
                           {'renewalOfRowVersion': 999}, {'renewalOfRowVersion': None}, {'startDate':'2029-11-30'}]:
                check('invalid predecessor or overlap rejected '+str(list(change)),
                      multipart(f.base,path,hr_token,{**payload,**change},uuid.uuid4().hex)[0]==400)
            from concurrent.futures import ThreadPoolExecutor
            keys = [uuid.uuid4().hex for _ in range(2)]
            with ThreadPoolExecutor(2) as pool:
                results = list(pool.map(lambda key: multipart(f.base,path,hr_token,payload,key),keys))
            check('only one concurrent renewal succeeds',sorted(r[0] for r in results)==[200,400], [r[0] for r in results])
            index = next(i for i,r in enumerate(results) if r[0]==200)
            status, second_contract = results[index]
            check('same key replays',multipart(f.base,path,hr_token,payload,keys[index])[1]['id']==second_contract['id'])
            check('two contracts and two originals',all(f.db.scalar('SELECT COUNT(*) FROM '+table+' WHERE employee_id='+quote(docx_created['userId']))==2
                  for table in ('hr_contracts','hr_contract_attachments')))
            original = '/hr/contracts/'+docx_created['contractId']
            before = f.call('GET',original,None,hr_token)[1]
            for end in ['2030-01-01',None]:
                code,_ = multipart(f.base,original+'/materials',hr_token,{'materialType':'amendment',
                    'effectiveDate':'2028-01-01','reason':'extension','newEndDate':end,'openEnded':end is None},
                    uuid.uuid4().hex,version=before['rowVersion'])
                check('future extension rolls back all materials and events',code==400 and f.call('GET',original,None,hr_token)[1]==before)
            check('future agreement not applied early',amended['effectiveEndDate']==daily['endDate'] and amended['futureTerms'])
            check('future renewal and continuity',second_contract['status']=='待生效' and before['continuity']=='已连续续签')
            check('renewal PDF downloadable',_download(f.base,'/hr/attachments/'+second_contract['attachments'][0]['id']+'/download',hr_token)[1]==PDF)
            for table,col in [('hr_contracts','id'),('hr_contract_terms','contract_id')]:
                f.db.server_side("UPDATE "+table+" SET end_date='2030-01-10' WHERE "+col+"="+quote(before['id']))
            if os.getenv('HR_BASELINE_JAR'):
                f.db.server_side("INSERT INTO customers(id,organization_id,kind,name,phone,created_by) VALUES(UUID(),'fixture-company','personal','legacy','abc',"+quote(employee_id)+")")
                def snapshot():
                    return [f.db.rows(sql) for sql in [
                        'SELECT id,sha256,sha2(content,256) FROM hr_contract_attachments ORDER BY id',
                        'SELECT id,event_type,reason FROM hr_contract_events ORDER BY id',
                        'SELECT id,phone FROM customers ORDER BY id',
                        'SELECT id,start_date,end_date FROM hr_contracts ORDER BY id']]
                baseline = snapshot()
                current_jar = f.launch_args[2]
                for stage,jar in [('baseline',os.environ['HR_BASELINE_JAR']),('upgrade',current_jar),
                                  ('rollback',os.environ['HR_BASELINE_JAR']),('restore',current_jar)]:
                    f.launch_args[2]=jar
                    f.restart()
                    admin_token=f.login('admin')[1]['token']
                    hr_token=f.call('POST','/auth/sessions',{'accountType':'employee','phone':first['phone'],'password':'Employee@2026','purpose':'hr'})[1]['token']
                    check(stage+' preserves originals events legacy contact and dates',snapshot()==baseline)
                    code,listing=f.call('GET','/hr/contracts/expiry?days=30',None,hr_token)
                    check(stage+' reminder list available',code==200)
                    labels={x['contractCode'] for x in listing['items']}
                    if stage=='baseline': old_labels=labels
                    if stage=='upgrade': new_labels=labels
                    if stage=='rollback': check('rollback reminder list',labels==old_labels)
                    if stage=='restore': check('restored reminder list',labels==new_labels)
            for end in ['2030-01-01','2029-11-30']:
                check('legacy overlap flagged',f.call('GET',original,None,hr_token)[1]['conflicts'])
                code,before=f.call('POST',original+'/corrections',{'reason':'原件核对','endDate':end},hr_token,uuid.uuid4().hex,before['rowVersion'])
                check('incremental correction preserves signed original',code==200 and before['attachments'][0]['id']==docx_attachment['id'])
            check('conflict cleared',not before['conflicts'])
            check('other company profile rejected',f.call('GET','/hr/employees/'+f.identities['other-founder']['id']+'/contracts',None,hr_token)[0]==404)
            for sql in ['DELETE FROM employee_placements WHERE employee_id=', 'UPDATE users SET active=0 WHERE id=', 'UPDATE principals SET active=0 WHERE id=']:
                f.db.server_side(sql+quote(docx_created['userId']))
            history=f.call('GET',original,None,hr_token)[1]
            check('departed employee history only',not history['canAmend'] and 'renewalStart' not in history and history['canTerminate'])
            check('a renewal keeps its own salary terms separate from the original DOCX contract',
                  status == 200 and second_contract.get('supplements', {}).get('regularSalary') == '人民币12000元/月。'
                  and second_contract.get('renewalOfContractId') == docx_created['contractId'], second_contract)
            status, employee_contracts = f.call('GET', '/hr/employees/' + docx_created['userId'] + '/contracts', None, hr_token)
            salaries = {c['contractCode']: c.get('supplements', {}).get('regularSalary') for c in employee_contracts.get('items', [])}
            check('contract list projects both contracts with independent stored salary terms',
                  status == 200 and salaries.get('DEMO-LC-2026-001') == fields.get('regularSalary')
                  and salaries.get('DOCX-RENEW-1') == '人民币12000元/月。', salaries)
            app_employee = f.login('alpha-one-employee')[1]['token']
            for label, token in (('administrator', admin_token), ('ordinary employee', app_employee)):
                status, denied = f.call('GET', '/hr/contracts/' + docx_created['contractId'], None, token)
                check(f'{label} cannot read contract salary and terms', status == 403, denied)
            duplicate_before = f.db.scalar('SELECT COUNT(*) FROM users')
            status, duplicate = multipart(f.base, '/hr/onboarding', hr_token, {**docx_payload, 'displayName': '重复手机号'},
                                          'dup-phone-' + uuid.uuid4().hex, '劳动合同识别示例.docx', docx_bytes, DOCX_MEDIA)
            check('failed DOCX onboarding leaves no partial employee or contract',
                  status in (400, 409) and f.db.scalar('SELECT COUNT(*) FROM users') == duplicate_before, duplicate)
            status, revoked = f.call('DELETE', '/admin/hr-access/' + employee_id, {}, admin_token,
                                     'revoke-hr-' + uuid.uuid4().hex)
            status_after, revoked_contract = f.call('GET', '/hr/contracts/' + docx_created['contractId'], None, hr_token)
            check('revoked HR session loses contract salary and terms access',
                  status == 200 and status_after == 403, revoked_contract)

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
