#!/usr/bin/env python3
"""Real-service acceptance for refactor-customer-management-crm chapter 1 (e13 apply).

Covers the empty-database migration, the V41/V42 upgrade with existing customer/membership/business
history, founder-managed time-limited field grants, and field-level projection of profile, contacts,
source cards, source details and membership fulfillment. The script creates isolated scratch
databases, never points at the normal database and never prints credentials.
"""
from __future__ import annotations

import datetime as dt
import json
import os
import time
import urllib.error
import urllib.parse
import urllib.request
import uuid
from pathlib import Path
from zoneinfo import ZoneInfo

from check_helpers import running_database
from migration_precheck import BASE, DEFAULT_OPTION_FILE, Mysql
from prepare_demo import prepare

OUTPUT = BASE.parent / 'audit/refactor-customer-management-crm/chapter1-integration.json'
MANIFEST = BASE / '.runtime/crm-chapter1-upgrade-manifest.json'
EMPTY_LOG = BASE / '.runtime/crm-chapter1-empty.log'
LEGACY_LOG = BASE / '.runtime/crm-chapter1-legacy.log'
LEGACY_UPGRADE_LOG = BASE / '.runtime/crm-chapter1-legacy-upgrade.log'
UPGRADE_LOG = BASE / '.runtime/crm-chapter1-upgrade.log'
SERVICE_LOG = BASE / '.runtime/crm-chapter1-service.log'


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
    request = urllib.request.Request(base + urllib.parse.quote(path, safe='/?=&%'),
                                     data=data, headers=headers, method=method)
    try:
        with urllib.request.urlopen(request, timeout=30) as response:
            text = response.read()
            return response.status, (json.loads(text) if text else {})
    except urllib.error.HTTPError as error:
        text = error.read()
        return error.code, (json.loads(text) if text else {})


def login(base, phone):
    return call(base, 'POST', '/api/v1/auth/sessions',
                body={'accountType': 'employee', 'phone': phone, 'password': '111'})


def login_admin(base):
    return call(base, 'POST', '/api/v1/auth/sessions',
                body={'accountType': 'admin', 'accountName': 'admin', 'password': '111'})


def now_iso(delta_seconds=0):
    return (dt.datetime.now(dt.timezone.utc) + dt.timedelta(seconds=delta_seconds)).isoformat().replace('+00:00', 'Z')


def token_of(response):
    return response[1].get('token')


def main() -> int:
    report = {'updated': dt.datetime.now(dt.timezone.utc).isoformat(), 'checks': []}
    base_url = ''

    def check(name, condition, evidence=None):
        report['checks'].append({'check': name, 'pass': bool(condition), 'evidence': evidence})
        print(('PASS ' if condition else 'FAIL ') + name, flush=True)
        if not condition:
            raise AssertionError(name)

    admin = Mysql(None, DEFAULT_OPTION_FILE)
    suffix = uuid.uuid4().hex[:10]
    empty = 'pandora_crm_empty_' + suffix
    upgrade = 'pandora_crm_upgrade_' + suffix
    legacy = 'pandora_crm_legacy_' + suffix
    databases = [empty, legacy, upgrade]
    prepared = False

    def grant(token, employee, customer=None, category='profile', source='', field='', action='read',
              start=None, end=None, expect=200):
        body = {'employeeId': employee, 'category': category, 'sourceKey': source,
                'fieldKey': field, 'action': action}
        if customer is not None:
            body['customerId'] = customer
        if start is not None:
            body['effectiveFrom'] = start
        if end is not None:
            body['expiresAt'] = end
        status, result = call(base_url, 'PUT', '/api/v1/crm/grants', token, body,
                              key='grant-' + uuid.uuid4().hex)
        check('grant ' + (result.get('category') or category) + ' ' + (field or 'collection') + ' ' + action
              if expect == 200 else 'grant rejected with ' + str(expect),
              status == expect, {'status': status, 'response': result})
        return result

    def grants_of(employee):
        status, result = call(base_url, 'GET', '/api/v1/crm/grants', ft)
        check('founder reads the grant list', status == 200, status)
        return [item for item in result['items'] if item['employeeId'] == employee]

    def revoke_all(employee):
        for item in grants_of(employee):
            status, _ = call(base_url, 'DELETE', '/api/v1/crm/grants/' + item['id'], ft,
                             key='revoke-' + uuid.uuid4().hex)
            check('founder revokes a grant', status == 200, status)
        check('all grants for the employee are gone', grants_of(employee) == [], grants_of(employee))

    def customer_detail(token, customer_id, expect=200):
        return call(base_url, 'GET', '/api/v1/crm/customers/' + customer_id, token)

    def source_card(detail, source_key):
        return next((item for item in detail.get('sources', []) if item['sourceKey'] == source_key), None)

    def detail_row(detail, source_key, detail_key=None, detail_id=None):
        card = source_card(detail, source_key)
        if not card:
            return None
        for item in card['details']:
            if detail_key is not None and item.get('detailKey') == detail_key:
                return item
            if detail_id is not None and item['id'] == detail_id:
                return item
        return None

    try:
        for database in databases:
            admin.server_side(f'CREATE DATABASE `{database}` CHARACTER SET utf8mb4 COLLATE utf8mb4_0900_ai_ci')
            # The helper credentials come from the project option file; grant the application account.
            with (BASE / '.runtime/database.env').open() as handle:
                env = dict(line.strip().split('=', 1) for line in handle if '=' in line)
            for host in ('localhost', '127.0.0.1'):
                admin.server_side(
                    f"GRANT SELECT,INSERT,UPDATE,DELETE,CREATE,ALTER,INDEX,REFERENCES,DROP ON `{database}`.* "
                    f"TO '{env['PANDORA_DB_USER']}'@'{host}'")
            admin.server_side('FLUSH PRIVILEGES')
        OUTPUT.parent.mkdir(parents=True, exist_ok=True)

        # ---- Empty database: the complete migration chain must build the CRM structure.
        with running_database(empty, 18190, EMPTY_LOG):
            edb = Mysql(empty, DEFAULT_OPTION_FILE)
            tables = {row[0] for row in edb.rows(
                "SELECT table_name FROM information_schema.tables WHERE table_schema=DATABASE()")}
            for table in ('customer_sources', 'customer_source_fields', 'customer_source_cards',
                          'customer_source_details', 'crm_field_grants', 'crm_grant_audit', 'crm_record_audit',
                          'crm_import_batches', 'crm_import_rows'):
                check('empty database creates ' + table, table in tables)
            check('default source catalogue is complete', edb.scalar('SELECT COUNT(*) FROM customer_sources') == 6)
            check('the store template carries the twenty-column field set',
                  edb.scalar("SELECT COUNT(*) FROM customer_source_fields WHERE source_key='store'") >= 20)
            check('store order number is the stable detail key',
                  edb.scalar("SELECT COUNT(*) FROM customer_source_fields WHERE source_key='store' "
                             "AND field_key='order_no' AND detail_key=1") == 1)
            check('empty database holds no synthetic customer data',
                  edb.scalar('SELECT COUNT(*) FROM customers') == 0
                  and edb.scalar('SELECT COUNT(*) FROM customer_source_cards') == 0
                  and edb.scalar('SELECT COUNT(*) FROM crm_field_grants') == 0)
            membership_columns = {row[0] for row in edb.rows(
                "SELECT column_name FROM information_schema.columns WHERE table_schema=DATABASE() "
                "AND table_name='customer_memberships'")}
            check('membership rows carry a source identity and traceable deletion',
                  {'source_key', 'deleted_at', 'deleted_by'} <= membership_columns)
            contact_columns = {row[0] for row in edb.rows(
                "SELECT column_name FROM information_schema.columns WHERE table_schema=DATABASE() "
                "AND table_name='customer_contacts'")}
            check('contact rows support traceable deletion', {'deleted_at', 'deleted_by'} <= contact_columns)
            indexes = {(row[0], row[1]) for row in edb.rows(
                "SELECT table_name,index_name FROM information_schema.statistics "
                "WHERE table_schema=DATABASE() AND non_unique=0")}
            check('one card per customer and source',
                  ('customer_source_cards', 'uq_customer_source_card') in indexes)
            check('one detail per card and business key',
                  ('customer_source_details', 'uq_customer_source_detail') in indexes)
            check('one field grant per employee, scope, field and action',
                  ('crm_field_grants', 'uq_crm_field_grant') in indexes)
            check('one import row per batch and workbook row',
                  ('crm_import_rows', 'uq_crm_import_row') in indexes)
            check('import identity records keep a template version and status',
                  {'template_version', 'status', 'preview_json', 'result_json'} <=
                  {row[0] for row in edb.rows("SELECT column_name FROM information_schema.columns "
                                              "WHERE table_schema=DATABASE() AND table_name='crm_import_batches'")})
            constraints = {row[0] for row in edb.rows(
                "SELECT constraint_name FROM information_schema.table_constraints "
                "WHERE table_schema=DATABASE() AND constraint_type='FOREIGN KEY'")}
            check('membership source and card/detail relationships are enforced',
                  {'fk_customer_membership_source', 'fk_customer_source_card_source',
                   'fk_customer_source_detail_card'} <= constraints)

        # ---- A V42 fixture upgraded through V43/V44: existing IDs and history are preserved.
        with running_database(legacy, 18190, LEGACY_LOG,
                              extra=('--spring.flyway.target=42',
                                     '--pandora.startup-maintenance-enabled=false')):
            pass
        ldb = Mysql(legacy, DEFAULT_OPTION_FILE)
        check('legacy fixture stops at V42',
              ldb.scalar("SELECT COUNT(*) FROM flyway_schema_history WHERE version='43'") == 0)
        ldb.server_side("""
            INSERT INTO organizations(id,name,time_zone,authz_version,customer_business_version)
              VALUES('legacy-org','升级验收公司','Asia/Shanghai',1,1);
            INSERT INTO principals(id,organization_id,account_type,active)
              VALUES('legacy-user','legacy-org','employee',1);
            INSERT INTO users(id,organization_id,password_hash,display_name,active)
              VALUES('legacy-user','legacy-org','x','旧库员工',1);
            UPDATE organizations SET founder_employee_id='legacy-user' WHERE id='legacy-org';
            INSERT INTO customers(organization_id,id,kind,name,created_by,row_version) VALUES
              ('legacy-org','legacy-c1','company','旧库客户甲','legacy-user',1),
              ('legacy-org','legacy-c2','personal','旧库客户乙','legacy-user',1);
            INSERT INTO customer_contacts(organization_id,id,customer_id,name)
              VALUES('legacy-org','legacy-contact','legacy-c1','旧库联系人');
            INSERT INTO customer_memberships(organization_id,id,customer_id,membership_type,start_date,end_date,created_by)
              VALUES('legacy-org','legacy-m1','legacy-c1','演出年卡',CURDATE(),DATE_ADD(CURDATE(),INTERVAL 30 DAY),'legacy-user'),
                    ('legacy-org','legacy-m2','legacy-c2','校园会员服务',CURDATE(),DATE_ADD(CURDATE(),INTERVAL 30 DAY),'legacy-user');
            INSERT INTO membership_benefits(organization_id,id,membership_id,name,fulfillment_mode,quota_total)
              VALUES('legacy-org','legacy-b1','legacy-m1','旧库核销','quota',3);
            INSERT INTO benefit_fulfillments(organization_id,id,benefit_id,occurred_on,action,amount,created_by)
              VALUES('legacy-org','legacy-f1','legacy-b1',CURDATE(),'use',1,'legacy-user');
            INSERT INTO business_records(organization_id,id,title,business_type,business_date,status,owner_employee_id,created_by) VALUES
              ('legacy-org','legacy-order','旧库商城订单','order',CURDATE(),'happened','legacy-user','legacy-user'),
              ('legacy-org','legacy-salon','旧库双客户沙龙','salon',CURDATE(),'happened','legacy-user','legacy-user'),
              ('legacy-org','legacy-visit','旧库企业参访','visit',CURDATE(),'happened','legacy-user','legacy-user');
            INSERT INTO business_record_customers(organization_id,business_id,customer_id) VALUES
              ('legacy-org','legacy-order','legacy-c1'),
              ('legacy-org','legacy-salon','legacy-c1'),
              ('legacy-org','legacy-salon','legacy-c2'),
              ('legacy-org','legacy-visit','legacy-c2');
        """)
        with running_database(legacy, 18193, LEGACY_UPGRADE_LOG):
            check('legacy upgrade applies V43 and V44',
                  ldb.scalar("SELECT COUNT(*) FROM flyway_schema_history WHERE version IN ('43','44') AND success=1") == 2)
            legacy_customers = {row[0]: row[1] for row in ldb.rows('SELECT id,name FROM customers ORDER BY id')}
            check('legacy customer IDs and names survive', legacy_customers ==
                  {'legacy-c1': '旧库客户甲', 'legacy-c2': '旧库客户乙'}, legacy_customers)
            legacy_sources = {row[0]: row[1] for row in
                              ldb.rows('SELECT membership_type,source_key FROM customer_memberships')}
            check('legacy annual pass and membership service resolve to their cards',
                  legacy_sources.get('演出年卡') == 'annual_pass'
                  and legacy_sources.get('校园会员服务') == 'membership_service', legacy_sources)
            legacy_cards = {(row[0], row[1]) for row in
                            ldb.rows('SELECT customer_id,source_key FROM customer_source_cards')}
            check('legacy business history becomes one card per customer and source',
                  legacy_cards == {('legacy-c1', 'store'), ('legacy-c1', 'salon'),
                                   ('legacy-c2', 'salon'), ('legacy-c2', 'visit')}, legacy_cards)
            legacy_details = {(row[0], row[1]) for row in ldb.rows(
                "SELECT card.customer_id,d.detail_key FROM customer_source_details d "
                "JOIN customer_source_cards card ON card.organization_id=d.organization_id AND card.id=d.card_id "
                "WHERE d.deleted_at IS NULL")}
            check('legacy history becomes one detail per customer link',
                  legacy_details == {('legacy-c1', 'legacy-order'), ('legacy-c1', 'legacy-salon'),
                                     ('legacy-c2', 'legacy-salon'), ('legacy-c2', 'legacy-visit')},
                  legacy_details)
            shared = ldb.rows("SELECT card.customer_id FROM customer_source_details d "
                              "JOIN customer_source_cards card ON card.organization_id=d.organization_id "
                              "AND card.id=d.card_id WHERE d.detail_key='legacy-salon'")
            check('a shared legacy salon remains under both customers', len(shared) == 2, shared)
            check('legacy card summaries carry the latest activity date',
                  ldb.scalar('SELECT COUNT(*) FROM customer_source_cards') == 4
                  and ldb.scalar("SELECT COUNT(*) FROM customer_source_cards WHERE JSON_EXTRACT(summary_json,'$.last_activity_date') IS NULL") == 0)
            check('V44 adds the task link columns after the legacy upgrade',
                  ldb.scalar("SELECT COUNT(*) FROM information_schema.columns WHERE table_schema=DATABASE() "
                             "AND table_name='task_versions' AND column_name='customer_id'") == 1
                  and ldb.scalar("SELECT COUNT(*) FROM information_schema.columns WHERE table_schema=DATABASE() "
                                 "AND table_name='organizations' AND column_name='customer_link_version'") == 1)

        # The latest demo supplies the identities and CRM records used by the HTTP checks.
        prepare(upgrade, 'crm-chapter1-upgrade', True, 18191, MANIFEST)
        prepared = True
        db = Mysql(upgrade, DEFAULT_OPTION_FILE)
        # Chapter 1 verifies grants from a neutral baseline. The final explicit demo now
        # includes CRM grants, so clear only this disposable acceptance database.
        db.server_side('DELETE FROM crm_field_grants')
        db.server_side('DELETE FROM customer_source_details')
        db.server_side('DELETE FROM customer_source_cards')
        db.server_side("DELETE FROM customer_memberships WHERE membership_type='演出年卡' AND end_date<CURDATE()")
        db.server_side('UPDATE task_versions SET customer_id=NULL WHERE customer_id IS NOT NULL')
        # The fresh seed writes memberships after the migrations; align the annual-pass demo row with
        # the same source identity the V43 upgrade heuristic assigns.
        db.server_side("UPDATE customer_memberships SET source_key='annual_pass' "
                       "WHERE membership_type='演出年卡'")

        with running_database(upgrade, 18192, SERVICE_LOG):
            base_url = 'http://127.0.0.1:18192'
            # ---- Identities and initial state.
            founder = login(base_url, '13800000001')
            employee = login(base_url, '13800000004')
            colleague = login(base_url, '13800000005')
            marketing = login(base_url, '13800000006')
            middle = login(base_url, '13800000002')
            admin_login = login_admin(base_url)
            check('demo identities sign in', all(response[0] == 200 for response in
                                                 (founder, employee, colleague, marketing, middle, admin_login)))
            ft, et, ct, mt, mid_t = (token_of(response) for response in
                                     (founder, employee, colleague, marketing, middle))
            at = token_of(admin_login)
            user_ids = {row[0]: row[1] for row in db.rows('SELECT display_name,id FROM users')}
            customer_ids = {row[0]: row[1] for row in db.rows('SELECT name,id FROM customers')}
            employee_id = user_ids['亚里士多德']
            colleague_id = user_ids['欧几里得']
            marketing_id = user_ids['阿基米德']
            middle_id = user_ids['苏格拉底']
            studio = customer_ids['青禾文创']
            school = customer_ids['远山学校']
            personal = customer_ids['林舟']

            # ---- Entry visibility never grows from the old coarse grants.
            status, summary = call(base_url, 'GET', '/api/v1/crm/summary', ft)
            check('founder sees the CRM entry, full scope and reports',
                  status == 200 and summary['founder'] and summary['entryVisible'] and summary['report']
                  and summary['customerScope']['all'] is True, summary)
            status, summary = call(base_url, 'GET', '/api/v1/crm/summary', et)
            check('an old coarse customer grant does not open the field-level module',
                  status == 200 and summary['entryVisible'] is False and summary['customerScope']['all'] is False,
                  summary)
            status, listing = call(base_url, 'GET', '/api/v1/crm/customers', et)
            check('a CRM employee without field grants sees no customers or count',
                  status == 200 and listing['total'] == 0 and listing['items'] == [], listing)
            status, denied = customer_detail(et, studio)
            check('direct access outside the field grants is not found', status == 404, denied)
            status, denied = call(base_url, 'GET', '/api/v1/crm/summary', at)
            check('the independent administrator has no CRM route', status == 403, denied)

            status, result = call(base_url, 'PUT', '/api/v1/crm/grants', et,
                                  {'employeeId': employee_id, 'customerId': studio, 'category': 'profile',
                                   'fieldKey': 'name', 'action': 'read'},
                                  key='non-founder-' + uuid.uuid4().hex)
            check('a non-founder cannot delegate customer authority',
                  status == 403 and result.get('code') == 'FOUNDER_REQUIRED', result)

            # ---- Founder grant catalogue, grants, validity and audit.
            status, catalogue = call(base_url, 'GET', '/api/v1/crm/grants', ft)
            check('founder grant page exposes employees, customers, sources and audit',
                  status == 200 and len(catalogue['employees']) >= 12 and len(catalogue['customers']) == 3
                  and len(catalogue['sources']) == 6 and len(catalogue['sources'][0]['fields']) >= 20
                  and 'audit' in catalogue, list(catalogue))
            check('the store template starts with twenty source columns',
                  len(next(source for source in catalogue['sources'] if source['key'] == 'store')['fields']) >= 20)

            result = grant(ft, employee_id, studio, 'source', 'store', 'paid_amount', 'read',
                           end=now_iso(3600))
            check('granting a value field without the customer name warns the grant UI',
                  'NAME_READ_REQUIRED' in result.get('warnings', []), result)
            status, listing = call(base_url, 'GET', '/api/v1/crm/customers', et)
            check('a value grant without the name does not open the customer list',
                  status == 200 and listing['total'] == 0 and listing['items'] == [], listing)
            status, hidden = customer_detail(et, studio)
            check('a value grant without the name does not open the customer page', status == 404, hidden)
            result = grant(ft, employee_id, studio, 'profile', '', 'name', 'read', end=now_iso(3600))
            check('granting the name clears the warning', result.get('warnings') == [], result)
            result = grant(ft, employee_id, studio, 'source', 'store', 'member_note', 'read',
                           end=now_iso(3600))
            check('a value grant can be added on its own', result.get('fieldKey') == 'member_note', result)
            status, result = call(base_url, 'PUT', '/api/v1/crm/grants', ft,
                                  {'employeeId': employee_id, 'customerId': studio, 'category': 'profile',
                                   'fieldKey': 'phone', 'action': 'read',
                                   'effectiveFrom': now_iso(0), 'expiresAt': now_iso(-10)},
                                  key='bad-validity-' + uuid.uuid4().hex)
            check('a grant cannot expire before it starts', status == 400, result)
            status, result = call(base_url, 'PUT', '/api/v1/crm/grants', ft,
                                  {'employeeId': employee_id, 'customerId': studio, 'category': 'source',
                                   'sourceKey': 'store', 'fieldKey': 'order_no', 'action': 'delete'},
                                  key='bad-delete-' + uuid.uuid4().hex)
            check('delete authority is only granted at the record collection', status == 400, result)
            status, result = call(base_url, 'PUT', '/api/v1/crm/grants', ft,
                                  {'employeeId': employee_id, 'customerId': studio, 'category': 'report',
                                   'sourceKey': '', 'fieldKey': '', 'action': 'read'},
                                  key='bad-report-' + uuid.uuid4().hex)
            check('report authority is independent of a customer scope', status == 400, result)
            status, result = call(base_url, 'PUT', '/api/v1/crm/grants', ft,
                                  {'employeeId': 'no-such-employee', 'category': 'profile',
                                   'fieldKey': 'name', 'action': 'read'},
                                  key='bad-employee-' + uuid.uuid4().hex)
            check('grants to a non-employee are rejected', status == 404, result)

            db.server_side("INSERT INTO organizations(id,name) VALUES('crm-other-org','其他公司')")
            db.server_side("INSERT INTO principals(id,organization_id,account_type,active) "
                              "VALUES('crm-other-user','crm-other-org','employee',1)")
            db.server_side("INSERT INTO users(id,organization_id,password_hash,display_name,active) "
                              "VALUES('crm-other-user','crm-other-org','x','其他员工',1)")
            db.server_side("INSERT INTO customers(organization_id,id,kind,name,created_by) "
                              "VALUES('crm-other-org','crm-other-customer','company','其他客户','crm-other-user')")
            status, result = call(base_url, 'PUT', '/api/v1/crm/grants', ft,
                                  {'employeeId': 'crm-other-user', 'category': 'profile',
                                   'fieldKey': 'name', 'action': 'read'},
                                  key='cross-employee-' + uuid.uuid4().hex)
            check('a grant cannot target another company employee', status == 404, result)
            status, result = call(base_url, 'PUT', '/api/v1/crm/grants', ft,
                                  {'employeeId': employee_id, 'customerId': 'crm-other-customer',
                                   'category': 'profile', 'fieldKey': 'name', 'action': 'read'},
                                  key='cross-customer-' + uuid.uuid4().hex)
            check('a grant cannot target another company customer', status == 404, result)
            status, result = customer_detail(ft, 'crm-other-customer')
            check('a founder cannot read another company customer', status == 404, result)

            item = next(value for value in grants_of(employee_id) if value['fieldKey'] == 'member_note')
            status, revoked = call(base_url, 'DELETE', '/api/v1/crm/grants/' + item['id'], ft,
                                   key='revoke-note-' + uuid.uuid4().hex)
            check('the founder revokes one field grant', status == 200 and revoked.get('revoked') is True, revoked)
            status, result = call(base_url, 'DELETE', '/api/v1/crm/grants/' + item['id'], ft,
                                  key='revoke-missing-' + uuid.uuid4().hex)
            check('revoking an absent grant is not found', status == 404, result)
            status, result = call(base_url, 'DELETE', '/api/v1/crm/grants/' + item['id'], et,
                                  key='revoke-forbidden-' + uuid.uuid4().hex)
            check('a non-founder cannot revoke a grant', status == 403, result)
            status, catalogue = call(base_url, 'GET', '/api/v1/crm/grants', ft)
            audit = catalogue['audit']
            check('grant and revoke changes are audited with operator and scope',
                  any(row['changeAction'] == 'revoke' and row['employeeName'] == '亚里士多德'
                      and row['fieldKey'] == 'member_note' for row in audit), audit[:2])
            check('the grant list marks current validity',
                  all('active' in row for row in catalogue['items'])
                  and any(row['active'] for row in catalogue['items']))

            # ---- Field projection, search and counts.
            status, founder_detail = customer_detail(ft, studio)
            existing_store = source_card(founder_detail, 'store')
            status, created = call(base_url, 'PUT', f'/api/v1/crm/customers/{studio}/sources/store', ft,
                                   {'member_expiry': '2027-12-31', 'member_note': '年度会员'},
                                   'card-' + uuid.uuid4().hex,
                                   match=f'"{existing_store["rowVersion"]}"' if existing_store else None)
            check('founder stores the store-card summary', status == 200, created)
            status, created = call(base_url, 'POST', f'/api/v1/crm/customers/{studio}/sources/store/details',
                                   ft, {'detailKey': 'ORD-9001', 'receiver_name': '张三',
                                        'phone': '13900001234', 'paid_amount': '12.50',
                                        'goods_info': '演出票 2 张', 'transaction_no': '00045',
                                        'order_status': '已完成'}, 'detail-' + uuid.uuid4().hex)
            check('founder stores a store order detail', status == 200, created)
            status, detail = customer_detail(et, studio)
            check('a reader with name and one value only sees that customer',
                  status == 200 and detail['name'] == '青禾文创'
                  and 'phone' not in detail and 'kind' not in detail
                  and detail['readableProfileFields'] == ['name'], detail)
            store = source_card(detail, 'store')
            check('one granted detail value opens only that value on the card',
                  store is not None and store['summary'] == {}
                  and len(store['details']) == 1
                  and store['details'][0]['fields'] == {'paid_amount': '12.50'}, store)
            check('an unreadable detail business key is not returned',
                  all('detailKey' not in row for row in store['details']), store['details'])

            status, listing = call(base_url, 'GET', '/api/v1/crm/customers?q=' + urllib.parse.quote('青禾'), et)
            check('a readable name can be searched', status == 200 and listing['total'] == 1, listing)
            for needle in ('13900001234', '021-55550001', '周宁'):
                status, listing = call(base_url, 'GET',
                                       '/api/v1/crm/customers?q=' + urllib.parse.quote(needle), et)
                check('a search never matches an unreadable value: ' + needle,
                      status == 200 and listing['total'] == 0 and listing['items'] == [], listing)
            status, listing = call(base_url, 'GET', '/api/v1/crm/customers?kind=personal', et)
            check('a filter over an unreadable profile field cannot act as an oracle',
                  status == 200 and listing['total'] == 0, listing)

            grant(ft, employee_id, studio, 'source', 'store', 'phone', 'read', end=now_iso(3600))
            status, detail = customer_detail(et, studio)
            store = source_card(detail, 'store')
            row = next(value for value in store['details'] if value['fields'].get('paid_amount') == '12.50')
            check('the store phone is readable while its same-named profile field is not',
                  row['fields'].get('phone') == '13900001234' and 'phone' not in detail
                  and detail['contacts'] == [], detail)
            grant(ft, employee_id, studio, 'contact', '', 'phone', 'read', end=now_iso(3600))
            status, detail = customer_detail(et, studio)
            check('a contact phone is isolated from the source-detail phone',
                  detail['contacts'] and detail['contacts'][0].get('phone') == '021-55550001'
                  and 'name' not in detail['contacts'][0] and 'title' not in detail['contacts'][0],
                  detail['contacts'])
            grant(ft, employee_id, studio, 'profile', '', 'phone', 'read', end=now_iso(3600))
            status, detail = customer_detail(et, studio)
            check('the profile phone is isolated from the contact and order phones',
                  detail.get('phone') == '021-55550001' and 'email' not in detail
                  and 'serviceNeed' not in detail, detail)
            grant(ft, employee_id, studio, 'source', 'store', 'member_expiry', 'read', end=now_iso(3600))
            status, detail = customer_detail(et, studio)
            store = source_card(detail, 'store')
            check('a granted summary value appears without other summary values',
                  store['summary'] == {'member_expiry': '2027-12-31'}, store['summary'])

            grant(ft, employee_id, school, 'profile', '', 'name', 'read', end=now_iso(3600))
            status, listing = call(base_url, 'GET', '/api/v1/crm/customers', et)
            check('the list count follows the readable customer scope', status == 200 and listing['total'] == 2,
                  listing)
            status, listing = call(base_url, 'GET', '/api/v1/crm/customers?q=' + urllib.parse.quote('远山'), et)
            check('search returns only the newly readable customer', status == 200
                  and listing['total'] == 1 and listing['items'][0]['name'] == '远山学校', listing)
            school_name_grant = next(item for item in grants_of(employee_id)
                                     if item['customerId'] == school and item['fieldKey'] == 'name')
            status, _ = call(base_url, 'DELETE', '/api/v1/crm/grants/' + school_name_grant['id'], ft,
                             key='revoke-school-' + uuid.uuid4().hex)
            check('revoking one customer scope restores the filtered count', status == 200)
            status, listing = call(base_url, 'GET', '/api/v1/crm/customers?q=' + urllib.parse.quote('远山'), et)
            check('the revoked customer disappears from search and count',
                  status == 200 and listing['total'] == 0, listing)

            # ---- Customer profile writes and first-assignment/create/read checks.
            for field in ('kind', 'name', 'phone', 'serviceNeed'):
                grant(ft, colleague_id, None, 'profile', '', field, 'create', end=now_iso(3600))
            grant(ft, colleague_id, None, 'profile', '', '', 'create', end=now_iso(3600))
            status, created_customer = call(base_url, 'POST', '/api/v1/crm/customers', ct,
                                            {'kind': 'company', 'name': '验收客户', 'phone': '13900007654',
                                             'serviceNeed': '验收服务'}, 'new-customer-' + uuid.uuid4().hex)
            check('a create-only employee can create a customer and gets a result',
                  status == 200 and created_customer.get('id') and created_customer.get('updated') is True,
                  created_customer)
            new_customer = created_customer['id']
            status, result = customer_detail(ct, new_customer)
            check('create-only authority does not return customer fields', status == 404, result)
            grant(ft, colleague_id, new_customer, 'profile', '', 'name', 'read', end=now_iso(3600))
            status, detail = customer_detail(ct, new_customer)
            check('adding a read grant reveals only the name', status == 200
                  and detail.get('name') == '验收客户' and 'phone' not in detail and 'serviceNeed' not in detail,
                  detail)
            status, result = call(base_url, 'PATCH', '/api/v1/crm/customers/' + new_customer, ct,
                                  {'name': '验收客户甲'}, key='rename-' + uuid.uuid4().hex,
                                  match=f'"{detail["rowVersion"]}"')
            check('changing a field without update authority is refused', status == 403, result)
            grant(ft, colleague_id, new_customer, 'profile', '', 'name', 'update', end=now_iso(3600))
            status, result = call(base_url, 'PATCH', '/api/v1/crm/customers/' + new_customer, ct,
                                  {'name': '验收客户甲'}, key='rename2-' + uuid.uuid4().hex,
                                  match=f'"{detail["rowVersion"]}"')
            check('update plus read changes the field', status == 200, result)
            status, detail = customer_detail(ct, new_customer)
            check('the updated name is read back', detail.get('name') == '验收客户甲', detail)
            status, result = call(base_url, 'PATCH', '/api/v1/crm/customers/' + new_customer, ct,
                                  {'phone': '13900001111'}, key='phone-' + uuid.uuid4().hex,
                                  match=f'"{detail["rowVersion"]}"')
            check('a field without read and update grants is not writable', status == 403, result)
            grant(ft, colleague_id, new_customer, 'profile', '', 'phone', 'update', end=now_iso(3600))
            status, result = call(base_url, 'PATCH', '/api/v1/crm/customers/' + new_customer, ct,
                                  {'phone': '13900001111'}, key='phone2-' + uuid.uuid4().hex,
                                  match=f'"{detail["rowVersion"]}"')
            check('field update without the same-field read is refused', status == 403, result)
            grant(ft, colleague_id, new_customer, 'profile', '', 'phone', 'read', end=now_iso(3600))
            status, result = call(base_url, 'PATCH', '/api/v1/crm/customers/' + new_customer, ct,
                                  {'phone': '13900001111'}, key='phone3-' + uuid.uuid4().hex,
                                  match=f'"{detail["rowVersion"]}"')
            check('update with the same-field read succeeds', status == 200, result)
            status, detail = customer_detail(ct, new_customer)
            check('the updated phone is read back', detail.get('phone') == '13900001111', detail)
            grant(ft, colleague_id, new_customer, 'profile', '', 'email', 'update', end=now_iso(3600))
            grant(ft, colleague_id, new_customer, 'profile', '', 'email', 'read', end=now_iso(3600))
            status, result = call(base_url, 'PATCH', '/api/v1/crm/customers/' + new_customer, ct,
                                  {'email': 'first@example.test'}, key='first-' + uuid.uuid4().hex,
                                  match=f'"{detail["rowVersion"]}"')
            check('the first assignment of an empty field requires create authority', status == 403, result)
            grant(ft, colleague_id, new_customer, 'profile', '', 'email', 'create', end=now_iso(3600))
            status, result = call(base_url, 'PATCH', '/api/v1/crm/customers/' + new_customer, ct,
                                  {'email': 'first@example.test'}, key='first2-' + uuid.uuid4().hex,
                                  match=f'"{detail["rowVersion"]}"')
            check('the first assignment succeeds with create plus read', status == 200, result)
            status, detail = customer_detail(ct, new_customer)
            status, result = call(base_url, 'PATCH', '/api/v1/crm/customers/' + new_customer, ct,
                                  {'phone': None}, key='clear-' + uuid.uuid4().hex,
                                  match=f'"{detail["rowVersion"]}"')
            check('clearing a value is an update and succeeds with update plus read', status == 200, result)
            status, detail = customer_detail(ct, new_customer)
            check('the cleared value reads back as null', detail.get('phone') is None, detail)
            status, result = call(base_url, 'PATCH', '/api/v1/crm/customers/' + new_customer, ct,
                                  {'name': '缺少版本'}, key='no-match-' + uuid.uuid4().hex)
            check('a profile update without If-Match is refused', status == 428, result)
            status, result = call(base_url, 'PATCH', '/api/v1/crm/customers/' + new_customer, ct,
                                  {'unknown': 'x'}, key='unknown-' + uuid.uuid4().hex,
                                  match=f'"{detail["rowVersion"]}"')
            check('unknown profile fields are rejected', status == 400, result)
            status, result = call(base_url, 'POST', f'/api/v1/crm/customers/{personal}/contacts', ct,
                                  {'name': '个人联系人'}, key='personal-contact-' + uuid.uuid4().hex)
            check('contacts remain limited to company customers', status == 400, result)

            # ---- Contacts: collection create/delete, field update plus read, traceable delete.
            grant(ft, employee_id, studio, 'contact', '', '', 'create', end=now_iso(3600))
            grant(ft, employee_id, studio, 'contact', '', 'name', 'create', end=now_iso(3600))
            grant(ft, employee_id, studio, 'contact', '', 'phone', 'create', end=now_iso(3600))
            status, created_contact = call(base_url, 'POST', f'/api/v1/crm/customers/{studio}/contacts', et,
                                           {'name': '验收联系人', 'phone': '13900002222'},
                                           'contact-' + uuid.uuid4().hex)
            check('a contact can be added with collection and field create authority',
                  status == 200 and created_contact.get('id'), created_contact)
            contact_id = created_contact['id']
            status, detail = customer_detail(et, studio)
            contact = next(row for row in detail['contacts'] if row['id'] == contact_id)
            check('the contact name is not visible without its read grant',
                  'name' not in contact and contact.get('phone') == '13900002222', contact)
            grant(ft, employee_id, studio, 'contact', '', 'name', 'read', end=now_iso(3600))
            grant(ft, employee_id, studio, 'contact', '', 'name', 'update', end=now_iso(3600))
            status, detail = customer_detail(et, studio)
            contact = next(row for row in detail['contacts'] if row['id'] == contact_id)
            status, result = call(base_url, 'PATCH', '/api/v1/crm/contacts/' + contact_id, et,
                                  {'name': '验收联系人甲'}, key='ct-rename-' + uuid.uuid4().hex,
                                  match=f'"{contact["rowVersion"]}"')
            check('a contact field updates with read and update authority', status == 200, result)
            status, detail = customer_detail(et, studio)
            contact = next(row for row in detail['contacts'] if row['id'] == contact_id)
            check('the contact update is read back', contact.get('name') == '验收联系人甲', contact)
            status, result = call(base_url, 'PATCH', '/api/v1/crm/contacts/' + contact_id, ft,
                                  {'title': '负责人'}, key='ct-title-founder-' + uuid.uuid4().hex,
                                  match=f'"{contact["rowVersion"]}"')
            check('the founder seeds a title for the read-dependency check', status == 200, result)
            status, detail = customer_detail(et, studio)
            contact = next(row for row in detail['contacts'] if row['id'] == contact_id)
            grant(ft, employee_id, studio, 'contact', '', 'title', 'update', end=now_iso(3600))
            status, result = call(base_url, 'PATCH', '/api/v1/crm/contacts/' + contact_id, et,
                                  {'title': '负责人甲'}, key='ct-title-' + uuid.uuid4().hex,
                                  match=f'"{contact["rowVersion"]}"')
            check('changing a contact field requires the same-field read authority', status == 403, result)
            grant(ft, employee_id, studio, 'contact', '', 'title', 'read', end=now_iso(3600))
            status, result = call(base_url, 'PATCH', '/api/v1/crm/contacts/' + contact_id, et,
                                  {'title': '负责人甲'}, key='ct-title2-' + uuid.uuid4().hex,
                                  match=f'"{contact["rowVersion"]}"')
            check('the contact field changes after read is granted', status == 200, result)
            status, result = call(base_url, 'DELETE', '/api/v1/crm/contacts/' + contact_id, et,
                                  key='ct-delete-' + uuid.uuid4().hex)
            check('a contact delete requires collection delete authority', status == 403, result)
            grant(ft, employee_id, studio, 'contact', '', '', 'delete', end=now_iso(3600))
            status, result = call(base_url, 'DELETE', '/api/v1/crm/contacts/' + contact_id, et,
                                  key='ct-delete2-' + uuid.uuid4().hex)
            check('the contact delete succeeds and is soft', status == 200 and result.get('deleted') is True,
                  result)
            status, detail = customer_detail(et, studio)
            check('the deleted contact no longer appears',
                  all(row['id'] != contact_id for row in detail['contacts']))
            status, audit = call(base_url, 'GET', f'/api/v1/crm/customers/{studio}/audit', ft)
            check('the deleted contact is traceable in the founder audit view',
                  status == 200 and any(row['objectType'] == 'contact' and row['objectId'] == contact_id
                                        for row in audit['items']), audit['items'][:1])
            status, result = call(base_url, 'GET', f'/api/v1/crm/customers/{studio}/audit', et)
            check('the audit view is founder-only', status == 403, result)
            status, result = call(base_url, 'DELETE', '/api/v1/crm/contacts/' + contact_id, et,
                                  key='ct-delete-again-' + uuid.uuid4().hex)
            check('a second delete of the same contact is not found', status == 404, result)

            # ---- Source-card and detail writes, read-only fields, deletion traceability.
            grant(ft, employee_id, studio, 'source', 'store', '', 'create', end=now_iso(3600))
            grant(ft, employee_id, studio, 'source', 'store', '', 'update', end=now_iso(3600))
            grant(ft, employee_id, studio, 'source', 'store', '', 'delete', end=now_iso(3600))
            for field in ('receiver_name', 'paid_amount', 'transaction_no', 'address', 'record_title', 'serial_no'):
                grant(ft, employee_id, studio, 'source', 'store', field, 'create', end=now_iso(3600))
            for field in ('order_no', 'receiver_name', 'paid_amount', 'transaction_no', 'address', 'record_title'):
                grant(ft, employee_id, studio, 'source', 'store', field, 'read', end=now_iso(3600))
                grant(ft, employee_id, studio, 'source', 'store', field, 'update', end=now_iso(3600))
            status, created_detail = call(base_url, 'POST',
                                          f'/api/v1/crm/customers/{studio}/sources/store/details', et,
                                          {'detailKey': 'ORD-EMP-2', 'receiver_name': '李四',
                                           'paid_amount': '88.00', 'transaction_no': '00045'},
                                          'emp-detail-' + uuid.uuid4().hex)
            check('a source detail can be added with collection and field create authority',
                  status == 200 and created_detail.get('id'), created_detail)
            detail_id = created_detail['id']
            status, duplicate = call(base_url, 'POST',
                                     f'/api/v1/crm/customers/{studio}/sources/store/details', et,
                                     {'detailKey': 'ORD-EMP-2', 'receiver_name': '重复'},
                                     'emp-dup-' + uuid.uuid4().hex)
            check('a duplicate source detail key is refused', status == 409, duplicate)
            def current_store_row():
                _, current_detail = customer_detail(et, studio)
                return detail_row(current_detail, 'store', 'ORD-EMP-2')

            row = current_store_row()
            check('the detail key and leading-zero identifier are preserved verbatim',
                  row and row['detailKey'] == 'ORD-EMP-2'
                  and row['fields'].get('transaction_no') == '00045'
                  and row['fields'].get('receiver_name') == '李四', row)
            status, result = call(base_url, 'PATCH', '/api/v1/crm/source-details/' + detail_id, et,
                                  {'address': '上海市'}, key='addr-' + uuid.uuid4().hex,
                                  match=f'"{row["rowVersion"]}"')
            check('the first assignment of a detail field succeeds with create plus read',
                  status == 200, result)
            row = current_store_row()
            status, result = call(base_url, 'PATCH', '/api/v1/crm/source-details/' + detail_id, et,
                                  {'record_status': 'happened'}, key='readonly-' + uuid.uuid4().hex,
                                  match=f'"{row["rowVersion"]}"')
            check('a read-only detail field cannot be written', status == 400, result)
            status, result = call(base_url, 'PATCH', '/api/v1/crm/source-details/' + detail_id, et,
                                  {'unknown_field': 'x'}, key='detail-unknown-' + uuid.uuid4().hex,
                                  match=f'"{row["rowVersion"]}"')
            check('unknown detail fields are rejected', status == 400, result)
            status, result = call(base_url, 'PATCH', '/api/v1/crm/source-details/' + detail_id, et,
                                  {'paid_amount': '99.00'}, key='detail-update-' + uuid.uuid4().hex,
                                  match=f'"{row["rowVersion"]}"')
            check('a detail value updates with read and update authority', status == 200, result)
            row = current_store_row()
            check('the updated detail value is read back', row['fields'].get('paid_amount') == '99.00', row)
            status, result = call(base_url, 'PATCH', '/api/v1/crm/source-details/' + detail_id, et,
                                  {'paid_amount': '10.00'}, key='detail-no-match-' + uuid.uuid4().hex)
            check('a detail update without If-Match is refused', status == 428, result)
            status, result = call(base_url, 'PUT', f'/api/v1/crm/customers/{personal}/sources/annual_pass', ft,
                                  {'membership_type': '手工写入'}, key='membership-card-' + uuid.uuid4().hex)
            check('membership cards are not edited as free-form summaries', status == 400, result)
            status, founder_detail = customer_detail(ft, studio)
            founder_store = source_card(founder_detail, 'store')
            status, result = call(base_url, 'PUT', f'/api/v1/crm/customers/{studio}/sources/store', ft,
                                  {'serial_no': '0002'}, key='readonly-summary-' + uuid.uuid4().hex,
                                  match=f'"{founder_store["rowVersion"]}"')
            check('a read-only summary field cannot be written', status == 400, result)
            status, result = call(base_url, 'DELETE', '/api/v1/crm/source-details/' + detail_id, et,
                                  key='detail-delete-' + uuid.uuid4().hex)
            check('the source detail delete succeeds with collection delete authority',
                  status == 200 and result.get('deleted') is True, result)
            status, detail = customer_detail(et, studio)
            check('the deleted source detail disappears from the card',
                  detail_row(detail, 'store', 'ORD-EMP-2') is None)
            status, audit = call(base_url, 'GET', f'/api/v1/crm/customers/{studio}/audit', ft)
            check('the deleted source detail keeps a full snapshot',
                  any(row['objectType'] == 'source_detail' and row['objectId'] == detail_id
                      and 'ORD-EMP-2' in (row.get('snapshotJson') or '') for row in audit['items']),
                  audit['items'][:1])
            status, result = call(base_url, 'DELETE', '/api/v1/crm/source-details/' + detail_id, et,
                                  key='detail-delete-again-' + uuid.uuid4().hex)
            check('a second delete of the same detail is not found', status == 404, result)

            # ---- Membership eligibility, field projection, quota and expiry.
            grant(ft, employee_id, personal, 'profile', '', 'name', 'read', end=now_iso(3600))
            grant(ft, employee_id, personal, 'source', 'annual_pass', '', 'read', end=now_iso(3600))
            status, detail = customer_detail(et, personal)
            card = source_card(detail, 'annual_pass')
            membership = card['memberships'][0] if card and card['memberships'] else None
            check('the upgraded annual pass is shown under its source card',
                  membership is not None and membership['fields'].get('membership_type') == '演出年卡'
                  and membership['fields'].get('membership_status') == 'active', membership)
            benefit = membership['benefits'][0] if membership and membership['benefits'] else None
            check('the quota benefit exposes usage and history',
                  benefit is not None and benefit['fields'].get('quota_total') == 12
                  and benefit['fields'].get('remaining') == 10 and len(benefit['fulfillments']) == 2, benefit)

            # A fresh target sees only the granted benefit field.
            grant(ft, marketing_id, personal, 'profile', '', 'name', 'read', end=now_iso(3600))
            grant(ft, marketing_id, personal, 'source', 'annual_pass', 'benefit_name', 'read',
                  end=now_iso(3600))
            status, detail = customer_detail(mt, personal)
            card = source_card(detail, 'annual_pass')
            limited = card['memberships'][0] if card and card['memberships'] else None
            check('a narrow benefit read does not reveal quota, remaining or fulfillment history',
                  limited is not None and limited['fields'] == {}
                  and limited['benefits'][0]['fields'] == {'benefit_name': '年度演出核销'}
                  and limited['benefits'][0]['fulfillments'] == [], limited)
            revoke_all(marketing_id)

            grant(ft, employee_id, personal, 'source', 'annual_pass', '', 'create', end=now_iso(3600))
            for field in ('membership_type', 'start_date', 'end_date', 'benefit_name', 'fulfillment_mode',
                          'quota_total', 'fulfillment_occurred_on', 'fulfillment_amount'):
                grant(ft, employee_id, personal, 'source', 'annual_pass', field, 'create', end=now_iso(3600))
            today = dt.datetime.now(ZoneInfo('Asia/Shanghai')).date()
            status, membership_created = call(base_url, 'POST',
                                              f'/api/v1/crm/customers/{personal}/memberships', et,
                                              {'sourceKey': 'annual_pass', 'membershipType': '验收年卡',
                                               'startDate': (today - dt.timedelta(days=1)).isoformat(),
                                               'endDate': (today + dt.timedelta(days=30)).isoformat()},
                                              'membership-' + uuid.uuid4().hex)
            check('a membership is created with collection and field create authority',
                  status == 200 and membership_created.get('id'), membership_created)
            member_id = membership_created['id']
            status, benefit_created = call(base_url, 'POST', f'/api/v1/crm/memberships/{member_id}/benefits', et,
                                           {'name': '验收核销', 'fulfillmentMode': 'quota', 'quotaTotal': 2},
                                           'benefit-' + uuid.uuid4().hex)
            check('a quota benefit is created', status == 200 and benefit_created.get('id'), benefit_created)
            benefit_id = benefit_created['id']
            fulfill_key = 'fulfill-' + uuid.uuid4().hex
            status, first_use = call(base_url, 'POST', f'/api/v1/crm/benefits/{benefit_id}/fulfillments', et,
                                     {'occurredOn': today.isoformat(), 'amount': 1}, fulfill_key)
            check('a quota use is recorded once', status == 200, first_use)
            status, replay = call(base_url, 'POST', f'/api/v1/crm/benefits/{benefit_id}/fulfillments', et,
                                  {'occurredOn': today.isoformat(), 'amount': 1}, fulfill_key)
            check('replaying the same fulfillment does not double count', status == 200, replay)
            status, detail = customer_detail(et, personal)
            card = source_card(detail, 'annual_pass')
            created_membership = next(row for row in card['memberships'] if row['id'] == member_id)
            created_benefit = next(row for row in created_membership['benefits'] if row['id'] == benefit_id)
            check('the quota shows one use after the replay', created_benefit['fields'].get('used_count') == 1,
                  created_benefit)
            status, over = call(base_url, 'POST', f'/api/v1/crm/benefits/{benefit_id}/fulfillments', et,
                                {'occurredOn': today.isoformat(), 'amount': 2},
                                'over-' + uuid.uuid4().hex)
            check('over-quota use is refused without writing history',
                  status == 409 and over.get('code') == 'QUOTA_EXCEEDED', over)
            status, outside = call(base_url, 'POST', f'/api/v1/crm/benefits/{benefit_id}/fulfillments', et,
                                   {'occurredOn': (today - dt.timedelta(days=2)).isoformat(), 'amount': 1},
                                   'outside-' + uuid.uuid4().hex)
            check('a use outside the membership period is refused', status == 400, outside)
            status, future = call(base_url, 'POST', f'/api/v1/crm/benefits/{benefit_id}/fulfillments', et,
                                  {'occurredOn': (today + dt.timedelta(days=1)).isoformat(), 'amount': 1},
                                  'future-' + uuid.uuid4().hex)
            check('a future use is refused', status == 400, future)
            status, completion = call(base_url, 'POST', f'/api/v1/crm/memberships/{member_id}/benefits', et,
                                      {'name': '验收完成', 'fulfillmentMode': 'completion'},
                                      'completion-' + uuid.uuid4().hex)
            check('a completion benefit is created', status == 200, completion)
            status, detail = customer_detail(et, personal)
            card = source_card(detail, 'annual_pass')
            created_membership = next(row for row in card['memberships'] if row['id'] == member_id)
            completion_id = next(row['id'] for row in created_membership['benefits']
                                 if row['fields'].get('benefit_name') == '验收完成')
            status, completed = call(base_url, 'POST', f'/api/v1/crm/benefits/{completion_id}/fulfillments', et,
                                     {'occurredOn': today.isoformat()}, 'complete-' + uuid.uuid4().hex)
            check('a completion benefit can be completed', status == 200, completed)
            status, again = call(base_url, 'POST', f'/api/v1/crm/benefits/{completion_id}/fulfillments', et,
                                 {'occurredOn': today.isoformat()}, 'complete2-' + uuid.uuid4().hex)
            check('a completion benefit cannot be completed twice',
                  status == 409 and again.get('code') == 'ALREADY_COMPLETED', again)
            status, detail = customer_detail(et, personal)
            card = source_card(detail, 'annual_pass')
            created_membership = next(row for row in card['memberships'] if row['id'] == member_id)
            status, result = call(base_url, 'PATCH', '/api/v1/crm/memberships/' + member_id, et,
                                  {'endDate': (today + dt.timedelta(days=60)).isoformat()},
                                  'membership-update-' + uuid.uuid4().hex,
                                  match=f'"{created_membership["rowVersion"]}"')
            check('a membership end date update without its field grant is refused', status == 403, result)
            grant(ft, employee_id, personal, 'source', 'annual_pass', 'end_date', 'read', end=now_iso(3600))
            grant(ft, employee_id, personal, 'source', 'annual_pass', 'end_date', 'update', end=now_iso(3600))
            status, result = call(base_url, 'PATCH', '/api/v1/crm/memberships/' + member_id, et,
                                  {'endDate': (today + dt.timedelta(days=60)).isoformat()},
                                  'membership-update2-' + uuid.uuid4().hex,
                                  match=f'"{created_membership["rowVersion"]}"')
            check('a membership end date updates with read and update authority', status == 200, result)
            status, detail = customer_detail(et, personal)
            created_membership = next(row for row in source_card(detail, 'annual_pass')['memberships']
                                      if row['id'] == member_id)
            check('the membership end date is read back',
                  created_membership['fields'].get('end_date') == (today + dt.timedelta(days=60)).isoformat(),
                  created_membership)
            status, expired_membership = call(base_url, 'POST',
                                              f'/api/v1/crm/customers/{personal}/memberships', et,
                                              {'sourceKey': 'annual_pass', 'membershipType': '过期年卡',
                                               'startDate': (today - dt.timedelta(days=10)).isoformat(),
                                               'endDate': (today - dt.timedelta(days=1)).isoformat()},
                                              'expired-membership-' + uuid.uuid4().hex)
            check('an already expired membership can be retained with its history',
                  status == 200 and expired_membership.get('id'), expired_membership)
            status, expired_benefit = call(base_url, 'POST',
                                           f"/api/v1/crm/memberships/{expired_membership['id']}/benefits", et,
                                           {'name': '过期核销', 'fulfillmentMode': 'quota', 'quotaTotal': 2},
                                           'expired-benefit-' + uuid.uuid4().hex)
            check('an expired membership keeps its benefit history', status == 200, expired_benefit)
            status, expired_use = call(base_url, 'POST',
                                       f"/api/v1/crm/benefits/{expired_benefit['id']}/fulfillments", et,
                                       {'occurredOn': today.isoformat(), 'amount': 1},
                                       'expired-use-' + uuid.uuid4().hex)
            check('an expired membership refuses a new fulfillment', status == 400, expired_use)

            status, result = call(base_url, 'DELETE', '/api/v1/crm/memberships/' + member_id, et,
                                  key='member-delete-' + uuid.uuid4().hex)
            check('membership deletion requires collection delete authority', status == 403, result)
            grant(ft, employee_id, personal, 'source', 'annual_pass', '', 'delete', end=now_iso(3600))
            status, result = call(base_url, 'DELETE', '/api/v1/crm/benefits/' + benefit_id, et,
                                  key='benefit-delete-' + uuid.uuid4().hex)
            check('a benefit delete is traceable and checks collection delete authority',
                  status == 200 and result.get('deleted') is True, result)
            status, detail = customer_detail(et, personal)
            created_membership = next(row for row in source_card(detail, 'annual_pass')['memberships']
                                      if row['id'] == member_id)
            check('the deleted benefit disappears from the membership',
                  all(row['id'] != benefit_id for row in created_membership['benefits']))
            status, audit = call(base_url, 'GET', f'/api/v1/crm/customers/{personal}/audit', ft)
            check('the benefit deletion keeps a snapshot',
                  any(row['objectType'] == 'membership_benefit' and row['objectId'] == benefit_id
                      for row in audit['items']), audit['items'][:1])
            status, result = call(base_url, 'DELETE', '/api/v1/crm/memberships/' + member_id, et,
                                  key='member-delete2-' + uuid.uuid4().hex)
            check('the membership is deleted with its benefits', status == 200 and result.get('deleted') is True,
                  result)
            status, detail = customer_detail(et, personal)
            check('the deleted membership and its benefits disappear from the card',
                  all(row['id'] != member_id for row in source_card(detail, 'annual_pass')['memberships']))
            status, audit = call(base_url, 'GET', f'/api/v1/crm/customers/{personal}/audit', ft)
            check('the membership deletion is audited with benefit snapshots',
                  any(row['objectType'] == 'membership' and row['objectId'] == member_id
                      and 'benefits' in (row.get('snapshotJson') or '') for row in audit['items']),
                  audit['items'][:1])

            # ---- A shared activity stays scoped to the readable customer.
            salon_key = 'SHARED-SALON-1'
            activity_date = dt.datetime.now(ZoneInfo('Asia/Shanghai')).date().isoformat()
            for target in (studio, school):
                status, salon_detail = call(base_url, 'POST',
                                            f'/api/v1/crm/customers/{target}/sources/salon/details', ft,
                                            {'detailKey': salon_key, 'activity_title': '双客户沙龙',
                                             'activity_date': activity_date, 'activity_site': '上海',
                                             'note': '共享活动'}, 'salon-' + uuid.uuid4().hex)
                check('a shared salon detail is created under a customer', status == 200, salon_detail)
            status, studio_detail = customer_detail(ft, studio)
            status, school_detail = customer_detail(ft, school)
            studio_salon = detail_row(studio_detail, 'salon', salon_key)
            school_salon = detail_row(school_detail, 'salon', salon_key)
            check('the shared salon is present under both customers',
                  studio_salon is not None and school_salon is not None
                  and studio_salon['detailKey'] == school_salon['detailKey'] == salon_key,
                  {'studio': studio_salon, 'school': school_salon})
            grant(ft, employee_id, studio, 'source', 'salon', '', 'read', end=now_iso(3600))
            status, detail = customer_detail(et, studio)
            shared = detail_row(detail, 'salon', salon_key)
            check('the readable customer shows the shared activity fields',
                  shared is not None and shared['fields'].get('activity_title') == '双客户沙龙', shared)
            status, result = customer_detail(et, school)
            check('the unreadable customer and its salon stay hidden', status == 404, result)
            status, listing = call(base_url, 'GET', '/api/v1/crm/customers?q=' + urllib.parse.quote('远山'), et)
            check('the shared activity never leaks the other customer into search',
                  status == 200 and listing['total'] == 0, listing)
            status, result = call(base_url, 'PATCH', '/api/v1/crm/source-details/' + school_salon['id'], et,
                                  {'note': '越权'}, key='shared-write-' + uuid.uuid4().hex,
                                  match=f'"{school_salon["rowVersion"]}"')
            check('a detail update through the other customer is refused', status == 403, result)

            # ---- Old sessions lose authority immediately; replays never return old data.
            grant(ft, marketing_id, studio, 'profile', '', 'name', 'read', end=now_iso(3))
            grant(ft, marketing_id, studio, 'source', 'store', 'paid_amount', 'read', end=now_iso(3))
            status, detail = customer_detail(mt, studio)
            check('an existing session reads before the expiry boundary', status == 200
                  and detail.get('name') == '青禾文创', detail)
            time.sleep(3.5)
            status, result = customer_detail(mt, studio)
            check('the same session loses the customer after the expiry boundary', status == 404, result)
            status, summary = call(base_url, 'GET', '/api/v1/crm/summary', mt)
            check('the expired grants leave no entry and no scope',
                  summary['entryVisible'] is False and summary['customerScope']['all'] is False, summary)

            grant(ft, middle_id, studio, 'profile', '', 'name', 'read',
                  start=now_iso(2), end=now_iso(3600))
            status, listing = call(base_url, 'GET', '/api/v1/crm/customers', mid_t)
            check('a grant before its start time does not apply', status == 200 and listing['total'] == 0, listing)
            time.sleep(2.5)
            status, listing = call(base_url, 'GET', '/api/v1/crm/customers', mid_t)
            check('the grant applies after its effective start', status == 200 and listing['total'] == 1, listing)

            grant(ft, colleague_id, studio, 'source', 'store', '', 'create', end=now_iso(3600))
            grant(ft, colleague_id, studio, 'source', 'store', 'receiver_name', 'create', end=now_iso(3600))
            replay_key = 'replay-' + uuid.uuid4().hex
            replay_body = {'detailKey': 'ORD-REPLAY-1', 'receiver_name': '重放'}
            status, replay_result = call(base_url, 'POST',
                                         f'/api/v1/crm/customers/{studio}/sources/store/details', ct,
                                         replay_body, replay_key)
            check('an employee detail write succeeds before revocation', status == 200, replay_result)
            revoke_all(colleague_id)
            status, denied = call(base_url, 'POST',
                                  f'/api/v1/crm/customers/{studio}/sources/store/details', ct,
                                  replay_body, replay_key)
            check('a replay after revocation is refused instead of returning the old response',
                  status in (403, 409) and denied.get('code') in ('FORBIDDEN', 'AUTHORIZATION_CHANGED'),
                  {'status': status, 'response': denied})
            check('the refused replay writes no second row',
                  db.scalar("SELECT COUNT(*) FROM customer_source_details WHERE detail_key='ORD-REPLAY-1'") == 1)

            for field in ('kind', 'name'):
                grant(ft, colleague_id, None, 'profile', '', field, 'create', end=now_iso(3600))
            grant(ft, colleague_id, None, 'profile', '', '', 'create', end=now_iso(3600))
            create_key = 'replay-customer-' + uuid.uuid4().hex
            create_body = {'kind': 'personal', 'name': '重放客户'}
            status, created = call(base_url, 'POST', '/api/v1/crm/customers', ct, create_body, create_key)
            check('a create-only customer write succeeds before revocation', status == 200, created)
            revoke_all(colleague_id)
            status, denied = call(base_url, 'POST', '/api/v1/crm/customers', ct, create_body, create_key)
            check('a customer-create replay after revocation is refused', status in (403, 409), denied)
            check('the refused create replay writes no duplicate customer',
                  db.scalar("SELECT COUNT(*) FROM customers WHERE name='重放客户'") == 1)

            # ---- Report-only access remains independent from customer and task data.
            grant(ft, marketing_id, None, 'report', '', '', 'read', end=now_iso(3600))
            status, summary = call(base_url, 'GET', '/api/v1/crm/summary', mt)
            check('report-only authority makes the module entry visible',
                  status == 200 and summary['entryVisible'] is True and summary['report'] is True, summary)
            status, listing = call(base_url, 'GET', '/api/v1/crm/customers', mt)
            check('report-only authority does not reveal customer rows or counts',
                  status == 200 and listing['total'] == 0 and listing['items'] == [], listing)
            status, result = customer_detail(mt, studio)
            check('report-only authority cannot open a customer detail', status == 404, result)

            report['result'] = 'PASS'
    except AssertionError as error:
        report['result'] = 'FAIL'
        report['failure'] = str(error)
        raise
    finally:
        report['updated'] = dt.datetime.now(dt.timezone.utc).isoformat()
        OUTPUT.parent.mkdir(parents=True, exist_ok=True)
        OUTPUT.write_text(json.dumps(report, ensure_ascii=False, indent=2, default=str) + '\n')
        for database in databases:
            try:
                admin.server_side(f'DROP DATABASE IF EXISTS `{database}`')
            except Exception:
                pass
    return 0


if __name__ == '__main__':
    raise SystemExit(main())
