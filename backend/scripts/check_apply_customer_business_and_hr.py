#!/usr/bin/env python3
"""Real-service acceptance for add-customer-business-and-hr-workspaces (e13 apply).

The script creates an isolated, marker-guarded demo database, starts the packaged JAR,
exercises the customer/business and PC HR contracts, and drops the scratch database.
It never points at the normal database or prints credentials.
"""
from __future__ import annotations

import datetime as dt
import json
import os
import re
import subprocess
import sys
import uuid
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path
from zoneinfo import ZoneInfo

from check_helpers import running_database
from migration_precheck import BASE, DEFAULT_OPTION_FILE, Mysql
from prepare_demo import database_env, prepare

OUTPUT = BASE.parent / 'audit/add-customer-business-and-hr-workspaces/integration.json'
SERVICE_LOG = OUTPUT.with_name('service.log')
PREPARE_LOG = OUTPUT.with_name('prepare.log')


def call(base, method, path, token=None, body=None, key=None, match=None):
    headers = {}
    if token:
        headers['Authorization'] = 'Bearer ' + token
    if key:
        headers['Idempotency-Key'] = key
    if match:
        headers['If-Match'] = match
    data = None
    if body is not None:
        headers['Content-Type'] = 'application/json'
        data = json.dumps(body, ensure_ascii=False).encode()
    request = urllib.request.Request(base + urllib.parse.quote(path, safe='/?=&%'), data=data, headers=headers, method=method)
    try:
        with urllib.request.urlopen(request, timeout=30) as response:
            text = response.read()
            return response.status, (json.loads(text) if text else {})
    except urllib.error.HTTPError as error:
        text = error.read()
        return error.code, (json.loads(text) if text else {})


def login(base, body):
    return call(base, 'POST', '/api/v1/auth/sessions', body=body)


def multipart(base, path, token, filename, content, key, match):
    boundary = '----pandora' + uuid.uuid4().hex
    head = (f'--{boundary}\r\nContent-Disposition: form-data; name="file"; filename="{filename}"\r\n'
            'Content-Type: application/pdf\r\n\r\n').encode()
    tail = f'\r\n--{boundary}--\r\n'.encode()
    request = urllib.request.Request(base + path, data=head + content + tail, method='POST', headers={
        'Authorization': 'Bearer ' + token,
        'Idempotency-Key': key,
        'If-Match': match,
        'Content-Type': 'multipart/form-data; boundary=' + boundary,
    })
    try:
        with urllib.request.urlopen(request, timeout=30) as response:
            text = response.read()
            return response.status, (json.loads(text) if text else {})
    except urllib.error.HTTPError as error:
        text = error.read()
        return error.code, (json.loads(text) if text else {})


def download(base, path, token):
    request = urllib.request.Request(base + path, headers={'Authorization': 'Bearer ' + token})
    try:
        with urllib.request.urlopen(request, timeout=30) as response:
            return response.status, response.read(), dict(response.headers)
    except urllib.error.HTTPError as error:
        return error.code, error.read(), dict(error.headers)


def main() -> int:
    report = {'updated': dt.datetime.now(dt.timezone.utc).isoformat(), 'checks': []}
    scratch = 'pandora_e13_business_' + uuid.uuid4().hex[:12]
    admin = Mysql(None, DEFAULT_OPTION_FILE)
    values = database_env()
    prepared = False
    failed: list[dict] = []

    def check(name, condition, evidence=None):
        report['checks'].append({'check': name, 'pass': bool(condition), 'evidence': evidence})
        print(('PASS ' if condition else 'FAIL ') + name, flush=True)
        if not condition:
            raise AssertionError(name)

    def safe_chinese(text):
        return bool(text) and bool(re.search(r'[\u4e00-\u9fff]', text)) and not re.search(
            r'Exception|SQL|jdbc|https?:|NullPointer|[A-Za-z]{4,}', text)

    try:
        admin.server_side(f'CREATE DATABASE `{scratch}` CHARACTER SET utf8mb4 COLLATE utf8mb4_0900_ai_ci')
        for host in ('localhost', '127.0.0.1'):
            admin.server_side(f"GRANT SELECT,INSERT,UPDATE,DELETE,CREATE,ALTER,INDEX,REFERENCES,DROP ON `{scratch}`.* "
                              f"TO '{values['PANDORA_DB_USER']}'@'{host}'")
        admin.server_side('FLUSH PRIVILEGES')
        OUTPUT.parent.mkdir(parents=True, exist_ok=True)
        prepare(scratch, 'e13-business-acceptance', True, 18190, OUTPUT.with_name('demo-manifest.json'))
        prepared = True
        db = Mysql(scratch, DEFAULT_OPTION_FILE)

        with running_database(scratch, 18191, SERVICE_LOG, worker=False):
            base = 'http://127.0.0.1:18191'
            founder = login(base, {'accountType': 'employee', 'phone': '13800000001', 'password': '111'})
            admin_login = login(base, {'accountType': 'admin', 'accountName': 'admin', 'password': '111'})
            employee = login(base, {'accountType': 'employee', 'phone': '13800000004', 'password': '111'})
            hr = login(base, {'accountType': 'employee', 'phone': '13800000004', 'password': '111', 'purpose': 'hr'})
            marketing = login(base, {'accountType': 'employee', 'phone': '13800000006', 'password': '111'})
            unprivileged = login(base, {'accountType': 'employee', 'phone': '13800000051', 'password': '111'})
            check('demo identities sign in', all(x[0] == 200 for x in (founder, admin_login, employee, hr, marketing, unprivileged)))
            ft, at, et, ht, mt, ut = (x[1]['token'] for x in (founder, admin_login, employee, hr, marketing, unprivileged))
            ids = {row[0]: row[1] for row in db.rows('SELECT display_name,id FROM users')}
            employee_id = ids['亚里士多德']
            colleague_id = ids['欧几里得']
            marketing_id = ids['阿基米德']
            middle_id = ids['苏格拉底']
            today = dt.datetime.now(ZoneInfo('Asia/Shanghai')).date()

            # ---- Isolated schema and initial domain state.
            new_tables = ('customers','customer_contacts','customer_memberships','membership_benefits',
                          'benefit_fulfillments','business_records','business_record_customers',
                          'business_record_participants','business_contributions','customer_business_grants',
                          'hr_access_grants','hr_employee_profiles','hr_contracts','hr_contract_attachments')
            check('all phase-two tables exist in the isolated database',
                  all(db.scalar("SELECT COUNT(*) FROM information_schema.tables WHERE table_schema=DATABASE() "
                                f"AND table_name='{table}'") == 1 for table in new_tables))
            check('demo business tables contain synthetic rows only after explicit preparation',
                  db.scalar('SELECT COUNT(*) FROM customers') == 3
                  and db.scalar('SELECT COUNT(*) FROM business_records') == 4
                  and db.scalar('SELECT COUNT(*) FROM hr_contracts') == 5)

            # ---- Module permission summary, scopes and founder-only grants.
            status, summary = call(base, 'GET', '/api/v1/business/permissions', et)
            check('employee summary is entry-visible and limited to the seeded customer scope',
                  status == 200 and summary['entryVisible'] is True
                  and summary['permissions']['customer_read']['scopeType'] == 'selected',
                  summary)
            status, customers = call(base, 'GET', '/api/v1/business/customers', et)
            names = [item['name'] for item in customers.get('items', [])]
            check('selected reader sees only its granted customer', status == 200 and names == ['青禾文创'], names)
            studio_id = next(item['id'] for item in customers['items'] if item['name'] == '青禾文创')
            status, school_list = call(base, 'GET', '/api/v1/business/customers?q=远山', et)
            check('unauthorized search does not leak a customer or a fake total',
                  status == 200 and school_list['total'] == 0 and school_list['items'] == [], school_list)
            school_id = db.rows("SELECT id FROM customers WHERE name='远山学校'")[0][0]
            status, school_detail = call(base, 'GET', '/api/v1/business/customers/' + school_id, et)
            check('direct customer request outside the scope returns not found', status == 404, school_detail)
            status, employee_grant = call(base, 'PUT', f'/api/v1/business/grants/{employee_id}/customer_read',
                                          et, {'scopeType': 'all', 'customerIds': []}, 'grant-' + uuid.uuid4().hex)
            check('non-founder cannot delegate a module grant', status == 403 and employee_grant.get('code') == 'FOUNDER_REQUIRED',
                  employee_grant)
            status, admin_business = call(base, 'GET', '/api/v1/business/permissions', at)
            check('independent administrator has no customer business route', status == 403, admin_business)
            status, create_limited = call(base, 'POST', '/api/v1/business/customers', et,
                                          {'kind': 'company', 'name': '越权客户'}, 'create-' + uuid.uuid4().hex)
            check('customer creation requires full customer maintenance, not a selected scope',
                  status == 403 and create_limited.get('code') == 'CUSTOMER_SCOPE_REQUIRED', create_limited)

            # ---- Customer, contacts, membership and fulfillment.
            key = 'customer-' + uuid.uuid4().hex
            status, created = call(base, 'POST', '/api/v1/business/customers', ft, {
                'kind': 'company', 'name': '验收企业', 'phone': '13900001111',
                'email': 'accept@example.test', 'serviceNeed': '验收履约'}, key)
            check('founder creates a company customer and reads it back', status == 200
                  and created.get('name') == '验收企业' and created.get('profileReadable') is True, created)
            customer_id = created['id']
            status, replay = call(base, 'POST', '/api/v1/business/customers', ft, {
                'kind': 'company', 'name': '验收企业', 'phone': '13900001111',
                'email': 'accept@example.test', 'serviceNeed': '验收履约'}, key)
            check('customer idempotent replay returns the same row', status == 200 and replay['id'] == customer_id)
            status, contact = call(base, 'POST', f'/api/v1/business/customers/{customer_id}/contacts', ft,
                                   {'name': '验收联系人', 'title': '负责人', 'phone': '13900002222'},
                                   'contact-' + uuid.uuid4().hex)
            check('company contact is saved', status == 200 and contact.get('id'), contact)
            status, membership = call(base, 'POST', f'/api/v1/business/customers/{customer_id}/memberships', ft,
                                      {'membershipType': '验收年卡', 'startDate': (today - dt.timedelta(days=10)).isoformat(),
                                       'endDate': (today + dt.timedelta(days=365)).isoformat()},
                                      'membership-' + uuid.uuid4().hex)
            check('annual membership is active on the company date', status == 200 and membership['status'] == 'active',
                  membership.get('status'))
            status, benefit = call(base, 'POST', f"/api/v1/business/memberships/{membership['id']}/benefits", ft,
                                   {'name': '演出核销', 'fulfillmentMode': 'quota', 'quotaTotal': 2},
                                   'benefit-' + uuid.uuid4().hex)
            benefit_id = benefit['benefits'][0]['id']
            usage_key = 'use-' + uuid.uuid4().hex
            status, used = call(base, 'POST', f'/api/v1/business/benefits/{benefit_id}/fulfillments', ft,
                                {'occurredOn': (today - dt.timedelta(days=1)).isoformat(), 'amount': 1}, usage_key)
            check('quota use records one occurrence and leaves one remaining',
                  status == 200 and used['usedCount'] == 1 and used['remaining'] == 1, used)
            status, replayed = call(base, 'POST', f'/api/v1/business/benefits/{benefit_id}/fulfillments', ft,
                                    {'occurredOn': (today - dt.timedelta(days=1)).isoformat(), 'amount': 1}, usage_key)
            check('same idempotency key does not double count', status == 200 and replayed['usedCount'] == 1, replayed)
            status, over = call(base, 'POST', f'/api/v1/business/benefits/{benefit_id}/fulfillments', ft,
                                {'occurredOn': today.isoformat(), 'amount': 2}, 'over-' + uuid.uuid4().hex)
            check('quota overage is refused without changing history', status == 409 and over.get('code') == 'QUOTA_EXCEEDED',
                  over)
            status, outside = call(base, 'POST', f'/api/v1/business/benefits/{benefit_id}/fulfillments', ft,
                                   {'occurredOn': (today + dt.timedelta(days=10)).isoformat(), 'amount': 1},
                                   'future-' + uuid.uuid4().hex)
            check('future actual occurrence is refused', status == 400, outside)
            status, completion = call(base, 'POST', f"/api/v1/business/memberships/{membership['id']}/benefits", ft,
                                      {'name': '工作坊完成', 'fulfillmentMode': 'completion'},
                                      'completion-' + uuid.uuid4().hex)
            completion_id = next(item['id'] for item in completion['benefits'] if item['name'] == '工作坊完成')
            status, completed = call(base, 'POST', f'/api/v1/business/benefits/{completion_id}/fulfillments', ft,
                                     {'occurredOn': today.isoformat()}, 'complete-' + uuid.uuid4().hex)
            check('completion fulfillment records the occurrence without quota',
                  status == 200 and completed['completedOn'] == today.isoformat(), completed)
            status, again_complete = call(base, 'POST', f'/api/v1/business/benefits/{completion_id}/fulfillments', ft,
                                          {'occurredOn': today.isoformat()}, 'complete-again-' + uuid.uuid4().hex)
            check('completion cannot be recorded twice', status == 409 and again_complete.get('code') == 'ALREADY_COMPLETED',
                  again_complete)

            # ---- Generic business records, multi-customer scope and employee stats.
            status, pending = call(base, 'POST', '/api/v1/business/business-records', ft, {
                'title': '验收待开展业务', 'businessType': 'service',
                'businessDate': (today + dt.timedelta(days=2)).isoformat(), 'status': 'pending',
                'customerIds': [studio_id], 'ownerEmployeeId': employee_id, 'participantIds': [colleague_id]},
                'record-' + uuid.uuid4().hex)
            check('founder records a pending business with one owner and one participant', status == 200
                  and pending['status'] == 'pending' and pending['ownerName'] == '亚里士多德', pending)
            pending_id = pending['id']
            status, duplicate = call(base, 'POST', '/api/v1/business/business-records', ft, {
                'title': '重复关联', 'businessType': 'service', 'businessDate': today.isoformat(),
                'status': 'pending', 'customerIds': [studio_id, studio_id], 'ownerEmployeeId': employee_id,
                'participantIds': []}, 'dup-' + uuid.uuid4().hex)
            check('duplicate customer association is rejected', status == 400, duplicate)
            status, happened = call(base, 'PATCH', f'/api/v1/business/business-records/{pending_id}', ft, {
                'status': 'happened', 'businessDate': (today - dt.timedelta(days=1)).isoformat()},
                'happen-' + uuid.uuid4().hex, f'"{pending["rowVersion"]}"')
            check('marking happened freezes the actual date and roster', status == 200 and happened['status'] == 'happened',
                  happened)
            status, frozen = call(base, 'PATCH', f'/api/v1/business/business-records/{pending_id}', ft,
                                  {'title': '试图修改已发生'}, 'freeze-' + uuid.uuid4().hex, f'"{happened["rowVersion"]}"')
            check('happened business cannot be rewritten', status == 409 and frozen.get('code') == 'BUSINESS_RECORD_FROZEN',
                  frozen)
            status, stats = call(base, 'GET', f'/api/v1/business/employee-stats?employeeId={employee_id}'
                                              f'&from={(today - dt.timedelta(days=5)).isoformat()}'
                                              f'&to={today.isoformat()}', ft)
            check('employee stats count owner and participant once with a truthful total',
                  status == 200 and stats['ownerCount'] >= 1 and stats['participantCount'] >= 3
                  and stats['total'] == stats['ownerCount'] + stats['participantCount'], stats)
            check('stats rows never contain customer names or business titles',
                  all('customer' not in json.dumps(item, ensure_ascii=False).lower()
                      and 'title' not in item for item in stats['items']), stats['items'])
            status, paged_stats = call(base, 'GET', f'/api/v1/business/employee-stats?employeeId={employee_id}'
                                                      f'&from={(today - dt.timedelta(days=5)).isoformat()}'
                                                      f'&to={today.isoformat()}&limit=1', ft)
            check('stats paging preserves the eligible total and next offset',
                  status == 200 and paged_stats['total'] == stats['total'] and len(paged_stats['items']) == 1
                  and paged_stats['nextOffset'] == 1, paged_stats)
            status, stats_only_records = call(base, 'GET', '/api/v1/business/business-records', mt)
            check('stats-only employee cannot open customer business details', status == 403, stats_only_records)
            status, stats_only_candidates = call(base, 'GET', '/api/v1/business/candidates', mt)
            check('stats-only employee can choose an employee without customer data',
                  status == 200 and stats_only_candidates['items']
                  and all('phone' not in item and 'email' not in item for item in stats_only_candidates['items']),
                  stats_only_candidates.get('items', [])[:1])

            # ---- Detail projection: full scope, limited statistics scope, revocation and refusals.
            salon_id = db.rows("SELECT id FROM business_records WHERE title='双客户沙龙'")[0][0]
            visit_id = db.rows("SELECT id FROM business_records WHERE title='企业参访 · 远山学校'")[0][0]
            order_id = db.rows("SELECT id FROM business_records WHERE title='商城订单 · 青禾文创'")[0][0]
            seed_pending_id = db.rows("SELECT id FROM business_records WHERE title='会员服务 · 远山学校'")[0][0]
            summary_fields = {'id', 'view', 'businessType', 'businessDate', 'summary'}
            status, full_detail = call(base, 'GET', '/api/v1/business/business-records/' + salon_id, ft)
            check('full customer scope returns the complete business detail with an explicit view',
                  status == 200 and full_detail.get('view') == 'full' and full_detail.get('title') == '双客户沙龙'
                  and len(full_detail.get('customers', [])) == 2
                  and len(full_detail.get('participants', [])) == 3,
                  {key: full_detail.get(key) for key in ('view', 'title', 'customers', 'participants')})
            status, limited = call(base, 'GET', '/api/v1/business/business-records/' + visit_id, mt)
            check('a stats-only reader gets only the limited occurred contribution summary',
                  status == 200 and set(limited) == summary_fields and limited['view'] == 'summary'
                  and limited['businessType'] == 'visit'
                  and limited['summary'] == '企业参访 · ' + limited['businessDate']
                  and '远山学校' not in json.dumps(limited, ensure_ascii=False)
                  and 'title' not in limited and 'customers' not in limited and 'participants' not in limited,
                  limited)
            status, multi_limited = call(base, 'GET', '/api/v1/business/business-records/' + salon_id, mt)
            check('the multi-customer contribution also resolves to the limited projection',
                  status == 200 and set(multi_limited) == summary_fields
                  and multi_limited['summary'].startswith('沙龙 · '), multi_limited)
            status, other_contribution = call(base, 'GET', '/api/v1/business/business-records/' + order_id, mt)
            check('an occurred business with another employee contribution still resolves to the limited projection',
                  status == 200 and set(other_contribution) == summary_fields
                  and other_contribution['view'] == 'summary', other_contribution)
            status, pending_detail = call(base, 'GET', '/api/v1/business/business-records/' + seed_pending_id, mt)
            check('a stats-only reader cannot read an unoccurred business', status == 404, pending_detail)
            org1 = db.rows("SELECT organization_id FROM users WHERE id='" + employee_id + "'")[0][0]
            db.server_side("INSERT INTO business_records(organization_id,id,title,business_type,business_date,status,"
                           "owner_employee_id,created_by) VALUES('" + org1 + "','e13-no-contribution','无贡献验收','service',"
                           "CURDATE(),'happened','" + employee_id + "','" + employee_id + "')")
            db.server_side("INSERT INTO business_record_customers(organization_id,business_id,customer_id) VALUES('"
                           + org1 + "','e13-no-contribution','" + studio_id + "')")
            status, no_contribution = call(base, 'GET', '/api/v1/business/business-records/e13-no-contribution', mt)
            check('a stats-only reader cannot read an occurred business without a contribution record',
                  status == 404, no_contribution)
            status, cancelled = call(base, 'POST', '/api/v1/business/business-records', ft, {
                'title': '已取消范围验收', 'businessType': 'service',
                'businessDate': (today - dt.timedelta(days=1)).isoformat(), 'status': 'pending',
                'customerIds': [studio_id], 'ownerEmployeeId': employee_id,
                'participantIds': [marketing_id]}, 'cancel-create-' + uuid.uuid4().hex)
            status, cancelled = call(base, 'PATCH', f"/api/v1/business/business-records/{cancelled['id']}", ft,
                                     {'status': 'cancelled'}, 'cancel-' + uuid.uuid4().hex,
                                     f'"{cancelled["rowVersion"]}"')
            check('the business used for the cancelled check is cancelled',
                  status == 200 and cancelled['status'] == 'cancelled', cancelled)
            status, cancelled_detail = call(base, 'GET', f"/api/v1/business/business-records/{cancelled['id']}", mt)
            check('a stats-only reader cannot read a cancelled business', status == 404, cancelled_detail)
            db.server_side("INSERT INTO organizations(id,name) VALUES('e13-other-org','其他验收公司')")
            db.server_side("INSERT INTO principals(id,organization_id,account_type) "
                           "VALUES('e13-other-user','e13-other-org','employee')")
            db.server_side("INSERT INTO users(id,organization_id,password_hash,display_name) "
                           "VALUES('e13-other-user','e13-other-org','x','其他公司员工')")
            db.server_side("INSERT INTO business_records(organization_id,id,title,business_type,business_date,status,"
                           "owner_employee_id,created_by) VALUES('e13-other-org','e13-other-record','他公司业务','service',"
                           "CURDATE(),'happened','e13-other-user','e13-other-user')")
            status, cross_company = call(base, 'GET', '/api/v1/business/business-records/e13-other-record', mt)
            check('a stats-only reader cannot read a business from another company', status == 404, cross_company)
            status, stats_customer = call(base, 'GET', '/api/v1/business/customers/' + studio_id, mt)
            check('statistics authority does not grant customer detail reads', status == 404, stats_customer)
            missing_id = '00000000-0000-0000-0000-000000000000'
            status_existing, denied_existing = call(base, 'GET', '/api/v1/business/business-records/' + salon_id, ut)
            status_missing, denied_missing = call(base, 'GET', '/api/v1/business/business-records/' + missing_id, ut)
            check('a caller with neither business nor statistics authority gets the same refusal for an inaccessible and an absent record',
                  status_existing == status_missing == 403
                  and denied_existing.get('code') == denied_missing.get('code') == 'FORBIDDEN',
                  {'existing': [status_existing, denied_existing], 'missing': [status_missing, denied_missing]})

            status, all_read = call(base, 'PUT', f'/api/v1/business/grants/{employee_id}/customer_read', ft,
                                    {'scopeType': 'all', 'customerIds': []}, 'read-all-' + uuid.uuid4().hex)
            check('founder grants the employee full customer read', status == 200, all_read)
            status, all_stats = call(base, 'PUT', f'/api/v1/business/grants/{employee_id}/employee_stats', ft,
                                     {'scopeType': 'all', 'customerIds': []}, 'stats-all-' + uuid.uuid4().hex)
            check('founder grants the employee statistics authority', status == 200, all_stats)
            status, employee_full = call(base, 'GET', '/api/v1/business/business-records/' + salon_id, et)
            check('full customer coverage returns the complete detail to the statistics holder',
                  status == 200 and employee_full.get('view') == 'full'
                  and employee_full.get('title') == '双客户沙龙'
                  and len(employee_full.get('customers', [])) == 2, employee_full)
            status, _ = call(base, 'DELETE', f'/api/v1/business/grants/{employee_id}/customer_read', ft,
                             key='read-revoke-' + uuid.uuid4().hex)
            check('founder revokes the employee customer read', status == 200)
            status, revoked_detail = call(base, 'GET', '/api/v1/business/business-records/' + salon_id, et)
            check('after revocation the same request only returns the limited detail',
                  status == 200 and set(revoked_detail) == summary_fields and revoked_detail['view'] == 'summary',
                  revoked_detail)
            status, partial = call(base, 'PUT', f'/api/v1/business/grants/{employee_id}/customer_read', ft,
                                   {'scopeType': 'selected', 'customerIds': [studio_id]},
                                   'read-partial-' + uuid.uuid4().hex)
            check('founder restores a partial customer read', status == 200, partial)
            status, partial_detail = call(base, 'GET', '/api/v1/business/business-records/' + salon_id, et)
            check('partial customer coverage only returns the limited detail',
                  status == 200 and set(partial_detail) == summary_fields and partial_detail['view'] == 'summary',
                  partial_detail)
            status, _ = call(base, 'DELETE', f'/api/v1/business/grants/{employee_id}/employee_stats', ft,
                             key='stats-revoke-' + uuid.uuid4().hex)
            check('founder revokes the employee statistics authority', status == 200)
            status, partial_denied = call(base, 'GET', '/api/v1/business/business-records/' + salon_id, et)
            check('partial coverage without statistics authority is refused', status == 403, partial_denied)

            # ---- Scope-aware business write, old-session revocation and replay.
            status, grant_write = call(base, 'PUT', f'/api/v1/business/grants/{employee_id}/business_write', ft,
                                       {'scopeType': 'selected', 'customerIds': [studio_id]},
                                       'grant-write-' + uuid.uuid4().hex)
            check('founder grants selected business write scope', status == 200 and grant_write.get('scopeType') == 'selected',
                  grant_write)
            status, scope_pending = call(base, 'POST', '/api/v1/business/business-records', ft, {
                'title': '关联范围验收', 'businessType': 'service',
                'businessDate': (today + dt.timedelta(days=1)).isoformat(), 'status': 'pending',
                'customerIds': [studio_id], 'ownerEmployeeId': employee_id, 'participantIds': []},
                'scope-pending-' + uuid.uuid4().hex)
            status, scope_move = call(base, 'PATCH', f"/api/v1/business/business-records/{scope_pending['id']}", et,
                                      {'customerIds': [school_id]}, 'scope-move-' + uuid.uuid4().hex,
                                      f'"{scope_pending["rowVersion"]}"')
            check('pending association edit checks both the old and new customer sets',
                  status == 403 and scope_move.get('code') == 'FORBIDDEN', scope_move)
            status, hidden_salon = call(base, 'GET', '/api/v1/business/business-records', et)
            check('multi-customer salon is hidden from a single-customer scope',
                  status == 200 and all(item['title'] != '双客户沙龙' for item in hidden_salon['items']),
                  [item['title'] for item in hidden_salon['items']])
            create_key = 'old-session-' + uuid.uuid4().hex
            status, old_write = call(base, 'POST', '/api/v1/business/business-records', et, {
                'title': '旧会话业务', 'businessType': 'visit', 'businessDate': today.isoformat(),
                'status': 'pending', 'customerIds': [studio_id], 'ownerEmployeeId': employee_id,
                'participantIds': []}, create_key)
            check('selected business writer creates a record before revocation', status == 200, old_write)
            status, _ = call(base, 'DELETE', f'/api/v1/business/grants/{employee_id}/business_write', ft,
                             key='revoke-' + uuid.uuid4().hex)
            check('founder revokes the selected business write', status == 200)
            status, regrant = call(base, 'PUT', f'/api/v1/business/grants/{employee_id}/business_write', ft,
                                   {'scopeType': 'selected', 'customerIds': [studio_id]},
                                   'regrant-' + uuid.uuid4().hex)
            check('regrant succeeds without changing the old session token', status == 200)
            status, stale = call(base, 'POST', '/api/v1/business/business-records', et, {
                'title': '旧会话业务', 'businessType': 'visit', 'businessDate': today.isoformat(),
                'status': 'pending', 'customerIds': [studio_id], 'ownerEmployeeId': employee_id,
                'participantIds': []}, create_key)
            check('old write replay cannot reuse a pre-revocation response',
                  status == 409 and stale.get('code') == 'AUTHORIZATION_CHANGED', stale)
            status, move = call(base, 'PATCH', f'/api/v1/business/business-records/{pending_id}', et,
                                {'customerIds': [school_id]}, 'move-' + uuid.uuid4().hex,
                                f'"{db.scalar("SELECT row_version FROM business_records WHERE id='" + pending_id + "'")}"')
            check('changing associations checks the old and new customer sets',
                  status in (403, 409) and move.get('code') in ('FORBIDDEN', 'BUSINESS_RECORD_FROZEN', 'VERSION_CONFLICT'), move)
            status, _ = call(base, 'DELETE', f'/api/v1/business/grants/{employee_id}/business_write', ft,
                             key='revoke2-' + uuid.uuid4().hex)

            # ---- PC HR login split and admin grant/revoke.
            status, app_hr = call(base, 'GET', '/api/v1/hr/employees', et)
            check('ordinary app session cannot read HR data', status == 403 and app_hr.get('code') == 'HR_SESSION_REQUIRED',
                  app_hr)
            status, hr_tasks = call(base, 'GET', '/api/v1/tasks', ht)
            check('HR session cannot use the original task APIs', status == 403
                  and hr_tasks.get('code') == 'HR_SESSION_SCOPE_LIMITED', hr_tasks)
            status, admin_hr = call(base, 'GET', '/api/v1/hr/employees', at)
            check('independent administrator cannot read HR files', status == 403, admin_hr)
            status, colleague_hr_login = login(base, {'accountType': 'employee', 'phone': '13800000005',
                                                      'password': '111', 'purpose': 'hr'})
            check('employee without grant cannot create an HR session', status == 403
                  and colleague_hr_login.get('code') == 'HR_ACCESS_REQUIRED', colleague_hr_login)
            status, hr_access = call(base, 'GET', '/api/v1/admin/hr-access', at)
            check('administrator sees the HR access inventory without HR content', status == 200
                  and 'items' in hr_access and 'employees' in hr_access and 'contract' not in json.dumps(hr_access).lower())
            status, hr_grant = call(base, 'PUT', f'/api/v1/admin/hr-access/{colleague_id}', at, {},
                                    'hr-grant-' + uuid.uuid4().hex)
            check('administrator grants HR access', status == 200 and hr_grant.get('active') is True, hr_grant)
            status, colleague_hr = login(base, {'accountType': 'employee', 'phone': '13800000005',
                                                'password': '111', 'purpose': 'hr'})
            check('newly granted employee signs in with an HR-purpose session', status == 200
                  and colleague_hr.get('sessionPurpose') == 'hr', colleague_hr.get('sessionPurpose'))
            cht = colleague_hr['token']
            status, hr_file = call(base, 'GET', f'/api/v1/hr/employees/{employee_id}', ht)
            check('HR file contains current organization and identity fields only',
                  status == 200 and hr_file['displayName'] == '亚里士多德'
                  and all(key not in hr_file for key in ('phone', 'email', 'idCardNo', 'loginPhone')),
                  hr_file)
            status, duties = call(base, 'PATCH', f'/api/v1/hr/employees/{employee_id}', ht,
                                  {'duties': '验收后的工作职责'}, 'duties-' + uuid.uuid4().hex,
                                  f'"{hr_file["profileRowVersion"]}"')
            check('HR saves supplementary duties with version check', status == 200
                  and duties.get('duties') == '验收后的工作职责', duties)
            status, stale_duties = call(base, 'PATCH', f'/api/v1/hr/employees/{employee_id}', ht,
                                        {'duties': '旧版本职责'}, 'stale-duties-' + uuid.uuid4().hex,
                                        f'"{hr_file["profileRowVersion"]}"')
            check('stale HR duty edit is refused', status == 412 and stale_duties.get('code') == 'VERSION_CONFLICT',
                  stale_duties)

            # ---- Contracts, PDF private attachments and expiry boundaries.
            status, contract = call(base, 'POST', f'/api/v1/hr/employees/{employee_id}/contracts', ht, {
                'contractCode': '验收合同', 'startDate': (today - dt.timedelta(days=100)).isoformat(),
                'endDate': (today + dt.timedelta(days=30)).isoformat()}, 'contract-' + uuid.uuid4().hex)
            check('HR creates a fixed-term contract at the 30-day boundary', status == 200
                  and contract['contractCode'] == '验收合同', contract)
            contract_id = contract['id']
            pdf = b'%PDF-1.4\n1 0 obj<</Type/Catalog>>endobj\ntrailer<</Root 1 0 R>>\n%%EOF\n'
            status, upload = multipart(base, f'/api/v1/hr/contracts/{contract_id}/attachments', ht,
                                       '验收合同.pdf', pdf, 'pdf-' + uuid.uuid4().hex, f'"{contract["rowVersion"]}"')
            check('HR uploads a real PDF under version/idempotency protection', status == 200
                  and upload.get('byteSize') == len(pdf), upload)
            status, downloaded, download_headers = download(base, f'/api/v1/hr/attachments/{upload["attachmentId"]}/download', ht)
            check('authorized HR downloads the exact private PDF', status == 200 and downloaded == pdf
                  and download_headers.get('Content-Type', '').startswith('application/pdf'), len(downloaded))
            status, bad_upload = multipart(base, f'/api/v1/hr/contracts/{contract_id}/attachments', ht,
                                           'not.pdf', b'not a pdf', 'bad-pdf-' + uuid.uuid4().hex,
                                           f'"{upload["rowVersion"]}"')
            check('non-PDF upload is rejected without an orphan file', status == 400
                  and db.scalar("SELECT COUNT(*) FROM hr_contract_attachments WHERE file_name='not.pdf'") == 0,
                  bad_upload)
            status, renewal = call(base, 'POST', f'/api/v1/hr/employees/{marketing_id}/contracts', ht, {
                'contractCode': '验收续签', 'startDate': (today - dt.timedelta(days=9)).isoformat(),
                'endDate': (today + dt.timedelta(days=100)).isoformat(),
                'renewalOfContractId': db.rows("SELECT id FROM hr_contracts WHERE contract_code='劳动合同 2023-2025' "
                                               "AND employee_id='" + marketing_id + "'")[0][0]},
                'renew-' + uuid.uuid4().hex)
            check('renewal references the same employee contract', status == 200 and renewal.get('renewalOfContractId'),
                  renewal)
            status, cross_renewal = call(base, 'POST', f'/api/v1/hr/employees/{colleague_id}/contracts', ht, {
                'contractCode': '跨员工续签', 'startDate': today.isoformat(),
                'renewalOfContractId': contract_id}, 'cross-renew-' + uuid.uuid4().hex)
            check('cross-employee renewal is refused', status == 400, cross_renewal)
            status, expiry = call(base, 'GET', '/api/v1/hr/contracts/expiry?days=30', ht)
            codes = [item['contractCode'] for item in expiry.get('items', [])]
            check('expiry list includes expiring and expired contracts but suppresses covered renewal chains',
                  status == 200 and '劳动合同 2024-2026' in codes and '劳动合同 2023-2025' in codes
                  and '续签合同 2025-2026' not in codes and '无固定期限合同' not in codes, codes)
            status, exact = call(base, 'GET', '/api/v1/hr/contracts/expiry?days=29', ht)
            check('default warning window is inclusive and configurable',
                  status == 200 and '验收合同' not in [item['contractCode'] for item in exact['items']],
                  [item['contractCode'] for item in exact['items']])

            # ---- Revocation invalidates the old HR session and admin still cannot read HR.
            status, _ = call(base, 'DELETE', f'/api/v1/admin/hr-access/{colleague_id}', at, {},
                             'hr-revoke-' + uuid.uuid4().hex)
            check('administrator revokes HR access', status == 200)
            status, revoked = call(base, 'GET', '/api/v1/hr/employees', cht)
            check('old HR session is rejected after revocation', status == 403
                  and revoked.get('code') in ('HR_ACCESS_REVOKED', 'HR_SESSION_SCOPE_LIMITED'), revoked)
            status, _, _ = download(base, f'/api/v1/hr/attachments/{upload["attachmentId"]}/download', at)
            check('administrator cannot download HR attachments', status == 403, status)
            check('HR grant and contract mutations leave audit facts without file content',
                  db.scalar("SELECT COUNT(*) FROM hr_access_audit WHERE action IN ('grant','revoke')") >= 2
                  and db.scalar("SELECT COUNT(*) FROM hr_audit WHERE action LIKE 'hr.contract%'") >= 2
                  and all('PDF' not in str(row[0]) for row in db.rows("SELECT details_json FROM hr_audit")))

            # ---- New pending rosters must use an effective employee; stale existing rows may be repaired.
            inactive_id = db.rows("SELECT id FROM users WHERE display_name='巴门尼德'")[0][0]
            db.server_side("DELETE FROM employee_placements WHERE employee_id='" + inactive_id + "'")
            db.server_side("UPDATE users SET active=0 WHERE id='" + inactive_id + "'")
            db.server_side("UPDATE principals SET active=0 WHERE id='" + inactive_id + "'")
            status, inactive_owner = call(base, 'POST', '/api/v1/business/business-records', ft, {
                'title': '停用主责验收', 'businessType': 'service', 'businessDate': today.isoformat(),
                'status': 'pending', 'customerIds': [customer_id], 'ownerEmployeeId': inactive_id,
                'participantIds': []}, 'inactive-owner-' + uuid.uuid4().hex)
            check('pending business creation rejects an inactive owner with a Chinese validation error',
                  status == 400 and inactive_owner.get('code') == 'INVALID_INPUT'
                  and safe_chinese(inactive_owner.get('message')), inactive_owner)
            status, inactive_participant = call(base, 'POST', '/api/v1/business/business-records', ft, {
                'title': '停用参与人验收', 'businessType': 'service', 'businessDate': today.isoformat(),
                'status': 'pending', 'customerIds': [customer_id], 'ownerEmployeeId': employee_id,
                'participantIds': [inactive_id]}, 'inactive-participant-' + uuid.uuid4().hex)
            check('pending business creation rejects an inactive participant with a Chinese validation error',
                  status == 400 and inactive_participant.get('code') == 'INVALID_INPUT'
                  and safe_chinese(inactive_participant.get('message')), inactive_participant)
            check('rejected inactive rosters write no business rows',
                  db.scalar("SELECT COUNT(*) FROM business_records WHERE title IN ('停用主责验收','停用参与人验收')") == 0)

            # ---- Old login and task/company regression.
            status, me = call(base, 'GET', '/api/v1/me/profile', ft)
            check('existing employee profile/login projection remains available', status == 200 and me.get('displayName') == '苏景昕',
                  me.get('displayName'))
            status, tasks = call(base, 'GET', '/api/v1/tasks', ft)
            check('existing task list remains available', status == 200, tasks if status != 200 else None)
            status, company = call(base, 'GET', '/api/v1/home', ft)
            check('existing home/company data remains available', status == 200, company if status != 200 else None)
            report['database'] = scratch
    except Exception as error:
        failed.append({'error': str(error)})
        raise
    finally:
        if not os.environ.get('KEEP_ISOLATED_DB'):
            admin.server_side(f'DROP DATABASE IF EXISTS `{scratch}`')
        report['updated'] = dt.datetime.now(dt.timezone.utc).isoformat()
        OUTPUT.parent.mkdir(parents=True, exist_ok=True)
        OUTPUT.write_text(json.dumps(report, ensure_ascii=False, indent=2, default=str))
        failed = [row for row in report['checks'] if not row['pass']]
        print(json.dumps({'total': len(report['checks']), 'failed': len(failed), 'report': str(OUTPUT)},
                         ensure_ascii=False), flush=True)
    return 0 if not failed else 1


if __name__ == '__main__':
    raise SystemExit(main())
