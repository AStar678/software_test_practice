#!/usr/bin/env python3
"""Real-service acceptance for refactor-customer-management-crm chapter 3 (e13 apply).

Covers source-template maintenance, the 20-column store template, value-only workbook parsing,
preview merge/conflicts/resolution, atomic confirmation, source-name aliases, stale/expired
previews, duplicate/concurrent confirmation and batch audit. Isolated scratch database only.
"""
from __future__ import annotations

import concurrent.futures
import datetime as dt
import io
import json
import re
import urllib.error
import urllib.parse
import urllib.request
import uuid
import zipfile
from pathlib import Path
from xml.sax.saxutils import unescape

from check_helpers import running_database
from crm_workbook_fixture import write_workbook
from migration_precheck import BASE, DEFAULT_OPTION_FILE, Mysql
from prepare_demo import prepare

OUTPUT = BASE.parent / 'audit/refactor-customer-management-crm/chapter3-integration.json'
SERVICE_LOG = BASE / '.runtime/crm-chapter3-service.log'
MANIFEST = BASE / '.runtime/crm-chapter3-manifest.json'
FIXTURES = BASE / '.runtime/crm-chapter3-fixtures'

STORE_HEADERS = ['序号', '用户名称', '会员到期日', '会员备注', '会员权益已省金额', '活动参与次数',
                 '未中奖次数', '订单编号', '收货人', '手机号', '收货地址', '交易单号', '快递公司',
                 '快递单号', '商品信息', '订单金额', '实付金额', '订单状态', '下单时间', '支付状态']
CUSTOM_HEADERS = ['活动编号', '用户名称', '活动主题', '活动日期', '活动备注']


def call(base, method, path, token=None, body=None, key=None, match=None, parts=None, raw=False):
    headers = {}
    if token:
        headers['Authorization'] = 'Bearer ' + token
    if key:
        headers['Idempotency-Key'] = key
    if match:
        headers['If-Match'] = match
    data = None
    if parts is not None:
        boundary = '----crmch3' + uuid.uuid4().hex
        chunks = []
        for name, value in parts:
            if isinstance(value, tuple):
                filename, content = value
                chunks.append(f'--{boundary}\r\nContent-Disposition: form-data; name="{name}"; '
                              f'filename="{filename}"\r\nContent-Type: application/octet-stream\r\n\r\n'.encode()
                              + content + b'\r\n')
            else:
                chunks.append(f'--{boundary}\r\nContent-Disposition: form-data; name="{name}"\r\n\r\n'.encode()
                              + str(value).encode() + b'\r\n')
        chunks.append(f'--{boundary}--\r\n'.encode())
        data = b''.join(chunks)
        headers['Content-Type'] = 'multipart/form-data; boundary=' + boundary
    elif body is not None:
        headers['Content-Type'] = 'application/json'
        data = json.dumps(body, ensure_ascii=False).encode()
    request = urllib.request.Request(base + urllib.parse.quote(path, safe='/?=&%'),
                                     data=data, headers=headers, method=method)
    try:
        with urllib.request.urlopen(request, timeout=60) as response:
            content = response.read()
            if raw:
                return response.status, content, response.headers.get('Content-Type')
            return response.status, (json.loads(content) if content else {})
    except urllib.error.HTTPError as error:
        content = error.read()
        if raw:
            return error.code, content, error.headers.get('Content-Type')
        try:
            return error.code, json.loads(content)
        except Exception:
            return error.code, {'raw': content.decode(errors='replace')}


def login(base, phone):
    return call(base, 'POST', '/api/v1/auth/sessions',
                body={'accountType': 'employee', 'phone': phone, 'password': '111'})


def workbook(path, sheets):
    write_workbook(path, sheets)
    return path


def store_row(user='', order=None, *, serial=None, member_expiry=None, member_note=None,
              member_saved=None, activity_count=None, no_win=None, receiver=None, phone=None,
              address=None, transaction=None, express_company=None, express_no=None, goods=None,
              order_amount=None, paid=None, order_status=None, ordered_at=None, pay_status=None):
    return [serial, user, member_expiry, member_note, member_saved, activity_count, no_win,
            order, receiver, phone, address, transaction, express_company, express_no, goods,
            order_amount, paid, order_status, ordered_at, pay_status]


def custom_row(user='', activity_no=None, title=None, date=None, note=None):
    return [activity_no, user, title, date, note]


def xlsx_headers(content):
    with zipfile.ZipFile(io.BytesIO(content)) as archive:
        names = archive.namelist()
        shared = []
        if 'xl/sharedStrings.xml' in names:
            text = archive.read('xl/sharedStrings.xml').decode()
            for block in re.findall(r'<si>(.*?)</si>', text, re.S):
                shared.append(unescape(re.sub('<[^>]+>', '', block)))
        sheet = archive.read('xl/worksheets/sheet1.xml').decode()
        match = re.search(r'<row[^>]*r="1"[^>]*>(.*?)</row>', sheet, re.S)
        if not match:
            return []
        headers = []
        for cell in re.finditer(r'<c r="([A-Z]+)1"([^>]*)>(.*?)</c>', match.group(1), re.S):
            attributes, body = cell.group(2), cell.group(3)
            if 't="s"' in attributes:
                index = int(re.search(r'<v>(\d+)</v>', body).group(1))
                headers.append(shared[index])
            else:
                value = re.search(r'<t[^>]*>(.*?)</t>', body, re.S)
                headers.append(unescape(value.group(1)) if value else '')
        return headers


def main() -> int:
    report = {'updated': dt.datetime.now(dt.timezone.utc).isoformat(), 'checks': []}
    failed = []

    def check(name, condition, evidence=None):
        report['checks'].append({'check': name, 'pass': bool(condition), 'evidence': evidence})
        print(('PASS ' if condition else 'FAIL ') + name, flush=True)
        if not condition:
            raise AssertionError(name)

    admin = Mysql(None, DEFAULT_OPTION_FILE)
    scratch = 'pandora_crm_ch3_' + uuid.uuid4().hex[:10]
    FIXTURES.mkdir(parents=True, exist_ok=True)
    try:
        admin.server_side(f'CREATE DATABASE `{scratch}` CHARACTER SET utf8mb4 COLLATE utf8mb4_0900_ai_ci')
        with (BASE / '.runtime/database.env').open() as handle:
            env = dict(line.strip().split('=', 1) for line in handle if '=' in line)
        for host in ('localhost', '127.0.0.1'):
            admin.server_side(f"GRANT SELECT,INSERT,UPDATE,DELETE,CREATE,ALTER,INDEX,REFERENCES,DROP ON `{scratch}`.* "
                              f"TO '{env['PANDORA_DB_USER']}'@'{host}'")
        admin.server_side('FLUSH PRIVILEGES')
        OUTPUT.parent.mkdir(parents=True, exist_ok=True)
        prepare(scratch, 'crm-chapter3-acceptance', True, 18221, MANIFEST)
        db = Mysql(scratch, DEFAULT_OPTION_FILE)
        # Import acceptance starts without source cards; the final demo seeds those
        # separately for product walkthroughs. Reset only this disposable DB.
        db.server_side('DELETE FROM customer_source_details')
        db.server_side('DELETE FROM customer_source_cards')

        # ---- Schema and template catalogue.
        check('V45 adds the template import flags',
              db.scalar("SELECT COUNT(*) FROM information_schema.columns WHERE table_schema=DATABASE() "
                        "AND table_name='customer_source_fields' AND column_name IN "
                        "('required','import_column','active')") == 3)
        check('V45 creates source-name aliases',
              db.scalar("SELECT COUNT(*) FROM information_schema.tables WHERE table_schema=DATABASE() "
                        "AND table_name='crm_source_customer_aliases'") == 1)
        check('V45 adds batch provenance and plan columns',
              db.scalar("SELECT COUNT(*) FROM information_schema.columns WHERE table_schema=DATABASE() "
                        "AND table_name='crm_import_batches' AND column_name IN "
                        "('file_name','file_hash','sheet_name','plan_json','error_json','confirmed_by')") == 6)
        check('V45 adds import row card/name references',
              db.scalar("SELECT COUNT(*) FROM information_schema.columns WHERE table_schema=DATABASE() "
                        "AND table_name='crm_import_rows' AND column_name IN ('card_id','customer_name')") == 2)
        check('every source has one active matching field',
              db.scalar("SELECT COUNT(*) FROM customer_sources s WHERE s.active=1 AND "
                        "(SELECT COUNT(*) FROM customer_source_fields f WHERE f.source_key=s.source_key "
                        "AND f.active=1 AND f.matching_key=1)=1") == 6)
        check('the store template has 20 import columns',
              db.scalar("SELECT COUNT(*) FROM customer_source_fields WHERE source_key='store' "
                        "AND import_column=1") == 20)
        check('the store template marks 用户名称 and 订单编号 as required',
              db.scalar("SELECT COUNT(*) FROM customer_source_fields WHERE source_key='store' "
                        "AND field_key IN ('user_name','order_no') AND required=1") == 2)

        with running_database(scratch, 18222, SERVICE_LOG, worker=False):
            base = 'http://127.0.0.1:18222'
            founder = login(base, '13800000001')
            employee = login(base, '13800000005')
            check('demo identities sign in', founder[0] == 200 and employee[0] == 200,
                  {'founder': founder[0], 'employee': employee[0]})
            ft, et = founder[1]['token'], employee[1]['token']
            customers = {row[1]: row[0] for row in db.rows('SELECT id,name FROM customers')}
            studio, school = customers['青禾文创'], customers['远山学校']

            def customer_id(name):
                rows = db.rows("SELECT id FROM customers WHERE BINARY name='" + name.replace("'", "''") + "'")
                return rows[0][0] if rows else None

            def db_value(sql):
                rows = db.rows(sql)
                return rows[0][0] if rows else None

            def customer_count():
                return db.scalar('SELECT COUNT(*) FROM customers')

            def card(customer, source='store'):
                rows = db.rows("SELECT id,summary_json,row_version FROM customer_source_cards "
                               f"WHERE customer_id='{customer}' AND source_key='{source}'")
                return rows[0] if rows else None

            def detail(customer, key, source='store'):
                rows = db.rows("SELECT d.id,d.data_json,d.row_version FROM customer_source_details d "
                               "JOIN customer_source_cards c ON c.organization_id=d.organization_id AND c.id=d.card_id "
                               f"WHERE c.customer_id='{customer}' AND c.source_key='{source}' "
                               f"AND d.detail_key='{key}'")
                return rows[0] if rows else None

            def detail_count(customer, source='store'):
                return db.scalar("SELECT COUNT(*) FROM customer_source_details d JOIN customer_source_cards c "
                                 "ON c.organization_id=d.organization_id AND c.id=d.card_id "
                                 f"WHERE c.customer_id='{customer}' AND c.source_key='{source}' AND d.deleted_at IS NULL")

            def counts():
                return (customer_count(),
                        db.scalar('SELECT COUNT(*) FROM customer_source_cards'),
                        db.scalar('SELECT COUNT(*) FROM customer_source_details'),
                        db.scalar('SELECT COUNT(*) FROM crm_source_customer_aliases'),
                        db.scalar('SELECT COUNT(*) FROM customer_memberships'))

            def detail_response(token, customer):
                status, body = call(base, 'GET', '/api/v1/crm/customers/' + customer, token)
                check('customer detail is readable', status == 200, body)
                return body

            def card_node(body, source='store'):
                return next((item for item in body.get('sources', []) if item['sourceKey'] == source), None)

            def detail_node(card_view, key):
                return next((item for item in card_view.get('details', []) if item.get('detailKey') == key), None)

            def preview_file(token, path, source='store', sheet='订单', key=None):
                return call(base, 'POST', '/api/v1/crm/imports', token,
                            parts=[('sourceKey', source), ('sheet', sheet), ('file', (path.name, path.read_bytes()))],
                            key=key or ('preview-' + uuid.uuid4().hex))

            def confirm_batch(token, batch, key=None, match=None):
                return call(base, 'POST', f'/api/v1/crm/imports/{batch["id"]}/confirm', token,
                            key=key or ('confirm-' + uuid.uuid4().hex),
                            match=match or f'"{batch["rowVersion"]}"')

            def resolve_batch(token, batch, resolutions, key=None, match=None):
                return call(base, 'PUT', f'/api/v1/crm/imports/{batch["id"]}/resolutions', token,
                            body={'resolutions': resolutions}, key=key or ('resolve-' + uuid.uuid4().hex),
                            match=match or f'"{batch["rowVersion"]}"')

            def plan_customer(preview, name):
                return next((item for item in preview['preview']['customers'] if item['userName'] == name), None)

            def plan_detail(customer_plan, key):
                return next((item for item in customer_plan['details'] if item['detailKey'] == key), None)

            def batch_row(batch_id, row_no):
                rows = db.rows("SELECT status,customer_id,card_id,customer_name,detail_key,message,original_json "
                               f"FROM crm_import_rows WHERE batch_id='{batch_id}' AND row_no={row_no}")
                return rows[0] if rows else None

            def template_body(name='合作伙伴活动', kind='company', active=True, fields=None):
                return {'name': name, 'defaultCustomerKind': kind, 'active': active,
                        'fields': fields or [
                            {'key': 'user_name', 'header': '用户名称', 'type': 'text', 'section': 'summary',
                             'order': 5, 'readOnly': True, 'matchingKey': True, 'required': True,
                             'importColumn': True},
                            {'key': 'activity_no', 'header': '活动编号', 'type': 'identifier', 'section': 'detail',
                             'order': 10, 'detailKey': True, 'required': True, 'importColumn': True},
                            {'key': 'activity_title', 'header': '活动主题', 'type': 'text', 'section': 'detail',
                             'order': 20, 'importColumn': True},
                            {'key': 'activity_date', 'header': '活动日期', 'type': 'date', 'section': 'detail',
                             'order': 30, 'importColumn': True},
                            {'key': 'activity_note', 'header': '活动备注', 'type': 'text', 'section': 'detail',
                             'order': 40, 'importColumn': True},
                        ]}

            # ---- Founder-only template maintenance.
            status, _ = call(base, 'GET', '/api/v1/crm/source-templates', et)
            check('an employee cannot list source templates', status == 403)
            status, _ = call(base, 'GET', '/api/v1/crm/source-templates/store/workbook', et)
            check('an employee cannot download the import template', status == 403)
            status, listed = call(base, 'GET', '/api/v1/crm/source-templates', ft)
            check('the founder sees the six source templates', status == 200 and len(listed['items']) == 6, listed)
            store_template = next(item for item in listed['items'] if item['key'] == 'store')
            check('the store template exposes import/required flags',
                  len([field for field in store_template['fields'] if field['importColumn']]) == 20
                  and all('required' in field for field in store_template['fields']), store_template)
            status, content, content_type = call(base, 'GET', '/api/v1/crm/source-templates/store/workbook',
                                                 ft, raw=True)
            headers = xlsx_headers(content) if status == 200 else []
            check('the 20-column store workbook keeps 用户名称 in the second column',
                  status == 200 and 'spreadsheetml' in (content_type or '') and len(headers) == 20
                  and headers[1] == '用户名称' and '订单编号' in headers
                  and headers[0] == '序号', headers)

            status, created = call(base, 'PUT', '/api/v1/crm/source-templates/partner_activity', ft,
                                   body=template_body(), key='template-' + uuid.uuid4().hex)
            check('the founder creates an independent source template', status == 200
                  and created['key'] == 'partner_activity'
                  and len([field for field in created['fields'] if field['importColumn']]) == 5, created)
            status, custom_content, _ = call(base, 'GET',
                                             '/api/v1/crm/source-templates/partner_activity/workbook', ft, raw=True)
            custom_headers = xlsx_headers(custom_content) if status == 200 else []
            check('the independent template keeps its own headers and detail key order',
                  status == 200 and custom_headers == CUSTOM_HEADERS, custom_headers)
            check('template maintenance is written to the audit trail',
                  db.scalar("SELECT COUNT(*) FROM audit_logs WHERE action='crm.source_template.saved'") >= 1)

            invalid = template_body(fields=[field for field in template_body()['fields'] if not field.get('matchingKey')])
            status, _ = call(base, 'PUT', '/api/v1/crm/source-templates/partner_activity', ft, body=invalid,
                             key='bad-template-1-' + uuid.uuid4().hex)
            check('a template without a matching field is refused', status == 400)
            invalid = template_body()
            invalid['fields'] = [dict(field) for field in invalid['fields']]
            invalid['fields'][2]['header'] = '用户名称'
            status, _ = call(base, 'PUT', '/api/v1/crm/source-templates/partner_activity', ft, body=invalid,
                             key='bad-template-2-' + uuid.uuid4().hex)
            check('a duplicate template header is refused', status == 400)
            invalid = template_body()
            invalid['fields'] = [dict(field, importColumn=False) for field in invalid['fields']]
            status, _ = call(base, 'PUT', '/api/v1/crm/source-templates/partner_activity', ft, body=invalid,
                             key='bad-template-3-' + uuid.uuid4().hex)
            check('a template without import columns is refused', status == 400)
            invalid = template_body()
            invalid['fields'] = [dict(field) for field in invalid['fields']]
            invalid['fields'][2]['matchingKey'] = True
            status, _ = call(base, 'PUT', '/api/v1/crm/source-templates/partner_activity', ft, body=invalid,
                             key='bad-template-4-' + uuid.uuid4().hex)
            check('two matching fields are refused', status == 400)

            # ---- Store import: two orders, a duplicate order row, a pure membership row and a new customer.
            main_file = workbook(FIXTURES / 'store-main.xlsx', [('订单', [STORE_HEADERS, store_row(
                '青禾文创', 'ORD-A', serial=1, member_expiry=dt.date(2027, 6, 30), member_note='年卡会员',
                member_saved='120.50', activity_count=2, no_win=1, receiver='张三', phone='13800001111',
                address='上海市浦东新区', transaction={'value': 45, 'style': 'zeros'}, express_company='顺丰',
                express_no={'value': 123, 'style': 'zeros'}, goods='商品A', order_amount=1299.5,
                paid='1299.50', order_status='已发货', ordered_at=dt.datetime(2026, 11, 1, 10, 30),
                pay_status='已支付'), store_row(
                '青禾文创', 'ORD-B', serial=2, receiver='李四', phone='13800002222', address='上海市徐汇区',
                transaction={'value': 46, 'style': 'zeros'}, express_company='顺丰',
                express_no={'value': 124, 'style': 'zeros'}, goods='商品B', order_amount='88.00',
                paid='88.00', order_status='待发货', ordered_at=dt.datetime(2026, 11, 2, 9, 15),
                pay_status='已支付'), store_row(
                '青禾文创', 'ORD-B', serial=3, receiver='李四', phone='13800002222', address='上海市徐汇区',
                transaction={'value': 46, 'style': 'zeros'}, express_company='顺丰',
                express_no={'value': 124, 'style': 'zeros'}, goods='商品C', order_amount='88.00',
                paid='88.00', order_status='待发货', ordered_at=dt.datetime(2026, 11, 2, 9, 15),
                pay_status='已支付'), store_row(
                '新客户甲', serial=4, member_expiry=dt.date(2027, 3, 1), member_note='纯会员',
                member_saved='50.00', activity_count=3, no_win=1), store_row(
                '新客户乙', 'ORD-C', serial=5, receiver='王五', phone='13800003333', address='杭州市西湖区',
                transaction={'value': 47, 'style': 'zeros'}, express_company='中通',
                express_no={'value': 125, 'style': 'zeros'}, goods='商品D', order_amount=10,
                paid='10.00', order_status='待发货', ordered_at=dt.datetime(2026, 11, 3, 8, 0),
                pay_status='已支付'), []])])
            before = counts()
            status, preview = preview_file(ft, main_file)
            check('the founder previews a store workbook', status == 200 and preview['status'] == 'preview', preview)
            check('the valid workbook is confirmable', preview['confirmable'] is True
                  and preview['preview']['confirmable'] is True, preview.get('preview', {}).get('totals'))
            totals = preview['preview']['totals']
            check('the preview counts five data rows and no errors',
                  totals['rows'] == 5 and totals['errors'] == 0 and totals['conflicts'] == 0, totals)
            study = plan_customer(preview, '青禾文创')
            check('the existing customer is planned as an update',
                  study and study['action'] == 'updated' and study['newCustomer'] is False
                  and study['kind'] == 'company', study)
            check('the same customer has both order details', study
                  and {item['detailKey'] for item in study['details']} == {'ORD-A', 'ORD-B'}, study['details'])
            order_b = plan_detail(study, 'ORD-B')
            check('rows with the same order number aggregate their goods',
                  order_b and order_b['after'].get('goods_info') == '商品B\n商品C', order_b)
            check('the preview shows preview-time summary differences',
                  {change['field'] for change in study['summary']['changes']} >=
                  {'member_expiry', 'member_note', 'member_saved', 'activity_count', 'no_win_count'},
                  study['summary']['changes'])
            membership_customer = plan_customer(preview, '新客户甲')
            check('the pure membership row plans a new customer without details',
                  membership_customer and membership_customer['action'] == 'new'
                  and membership_customer['details'] == []
                  and membership_customer['summary']['after'].get('member_note') == '纯会员',
                  membership_customer)
            second_new = plan_customer(preview, '新客户乙')
            check('the second new customer defaults to the personal type',
                  second_new and second_new['action'] == 'new' and second_new['kind'] == 'personal', second_new)
            warnings = {item['field'] for item in preview['preview']['warnings']}
            check('numeric identifier cells are warned but keep their formatted value',
                  'transaction_no' in warnings and 'express_no' in warnings, preview['preview']['warnings'])
            check('preview writes no customer, card, detail or alias rows', counts() == before, counts())

            status, confirmed = confirm_batch(ft, preview)
            check('the preview confirms in one transaction', status == 200
                  and confirmed['status'] == 'confirmed' and confirmed['result']['status'] == 'confirmed', confirmed)
            result_totals = confirmed['result']['totals']
            check('confirmation reports two new customers and three created details',
                  result_totals['createdCustomers'] == 2 and result_totals['createdDetails'] == 3, result_totals)
            check('the existing customer gets a store card with two orders',
                  card(studio) is not None and detail_count(studio) == 2, card(studio))
            first = detail(studio, 'ORD-A')
            second = detail(studio, 'ORD-B')
            first_data = json.loads(first[1])
            second_data = json.loads(second[1])
            check('identifier leading zeros, dates and amounts are stored as values',
                  first_data['transaction_no'] == '00045' and first_data['express_no'] == '00123'
                  and first_data['order_amount'] == '1299.50' and first_data['paid_amount'] == '1299.50'
                  and first_data['ordered_at'] == '2026-11-01T10:30', first_data)
            check('the aggregated order keeps every distinct goods value',
                  second_data['goods_info'] == '商品B\n商品C' and second_data['order_amount'] == '88.00',
                  second_data)
            # Fix the creation ordering independently of the workbook's placement dates.
            db.server_side("UPDATE customer_source_details SET created_at=CASE detail_key "
                           "WHEN 'ORD-A' THEN '2026-11-03 00:00:00' ELSE '2026-11-04 00:00:00' END "
                           "WHERE detail_key IN ('ORD-A','ORD-B')")
            status, full = call(base, 'GET', f'/api/v1/crm/customers/{studio}', ft)
            store = next(source for source in full['sources'] if source['sourceKey'] == 'store')
            check('the full reader sees orders by placement and the latest status',
                  status == 200 and [row['detailKey'] for row in store['details']] == ['ORD-B', 'ORD-A']
                  and store['latestOrderStatus'] == '待发货', store)
            limited_id = db.rows("SELECT id FROM users WHERE login_phone='13800000005'")[0][0]
            for category, source, field in [('profile', '', 'name'), ('source', 'store', 'order_status')]:
                status, _ = call(base, 'PUT', '/api/v1/crm/grants', ft,
                                 body={'employeeId': limited_id, 'customerId': studio, 'category': category,
                                       'sourceKey': source, 'fieldKey': field, 'action': 'read'},
                                 key='order-reader-' + uuid.uuid4().hex)
                check('the limited order reader grant is saved', status == 200)
            status, limited = call(base, 'GET', f'/api/v1/crm/customers/{studio}', et)
            store = next(source for source in limited['sources'] if source['sourceKey'] == 'store')
            check('restricted placement neither reorders nor contributes a latest status',
                  status == 200 and 'latestOrderStatus' not in store and
                  [row['fields'] for row in store['details']] ==
                  [{'order_status': '已发货'}, {'order_status': '待发货'}], store)
            pure = card(customer_id('新客户甲'))
            pure_summary = json.loads(pure[1]) if pure else {}
            check('a pure membership row writes only the store summary',
                  pure is not None and pure_summary.get('member_note') == '纯会员'
                  and pure_summary.get('member_expiry') == '2027-03-01'
                  and pure_summary.get('member_saved') == '50.00'
                  and detail_count(customer_id('新客户甲')) == 0, pure_summary)
            check('a store summary never creates a structured membership',
                  db.scalar("SELECT COUNT(*) FROM customer_memberships WHERE customer_id='"
                            + customer_id('新客户甲') + "'") == 0
                  and db.scalar("SELECT COUNT(*) FROM membership_benefits WHERE membership_id IN "
                                "(SELECT id FROM customer_memberships WHERE customer_id='"
                                + customer_id('新客户甲') + "')") == 0)
            second_customer = customer_id('新客户乙')
            check('the new customer keeps the planned type',
                  db.scalar("SELECT COUNT(*) FROM customers WHERE id='" + second_customer + "' AND kind='personal'") == 1
                  and detail(second_customer, 'ORD-C') is not None)
            check('confirmed source names become aliases',
                  db.scalar('SELECT COUNT(*) FROM crm_source_customer_aliases') == 3)
            row = batch_row(preview['id'], 2)
            check('each batch row is traceable to its customer, card and original values',
                  row and row[1] == studio and row[2] == card(studio)[0]
                  and json.loads(row[6])['raw']['transaction_no'] == '00045', row)

            status, again = confirm_batch(ft, preview, key='confirm-same-' + uuid.uuid4().hex)
            check('a confirmed batch cannot be confirmed again', status == 409
                  and again.get('code') == 'IMPORT_ALREADY_CONFIRMED', again)
            check('confirmation is written to the audit trail',
                  db.scalar("SELECT COUNT(*) FROM audit_logs WHERE action='crm.import.confirmed' "
                            f"AND object_id='{preview['id']}'") == 1)
            check('the refused duplicate confirm adds no detail', detail_count(studio) == 2)

            replay_file = workbook(FIXTURES / 'store-main-copy.xlsx', [('订单', [STORE_HEADERS, store_row(
                '青禾文创', 'ORD-A', serial=1, member_expiry=dt.date(2027, 6, 30), member_note='年卡会员',
                member_saved='120.50', activity_count=2, no_win=1, receiver='张三', phone='13800001111',
                address='上海市浦东新区', transaction={'value': 45, 'style': 'zeros'}, express_company='顺丰',
                express_no={'value': 123, 'style': 'zeros'}, goods='商品A', order_amount=1299.5,
                paid='1299.50', order_status='已发货', ordered_at=dt.datetime(2026, 11, 1, 10, 30),
                pay_status='已支付'), store_row(
                '青禾文创', 'ORD-B', serial=2, receiver='李四', phone='13800002222', address='上海市徐汇区',
                transaction={'value': 46, 'style': 'zeros'}, express_company='顺丰',
                express_no={'value': 124, 'style': 'zeros'}, goods='商品B', order_amount='88.00',
                paid='88.00', order_status='待发货', ordered_at=dt.datetime(2026, 11, 2, 9, 15),
                pay_status='已支付'), store_row(
                '青禾文创', 'ORD-B', serial=3, receiver='李四', phone='13800002222', address='上海市徐汇区',
                transaction={'value': 46, 'style': 'zeros'}, express_company='顺丰',
                express_no={'value': 124, 'style': 'zeros'}, goods='商品C', order_amount='88.00',
                paid='88.00', order_status='待发货', ordered_at=dt.datetime(2026, 11, 2, 9, 15),
                pay_status='已支付'), store_row(
                '新客户甲', serial=4, member_expiry=dt.date(2027, 3, 1), member_note='纯会员',
                member_saved='50.00', activity_count=3, no_win=1), store_row(
                '新客户乙', 'ORD-C', serial=5, receiver='王五', phone='13800003333', address='杭州市西湖区',
                transaction={'value': 47, 'style': 'zeros'}, express_company='中通',
                express_no={'value': 125, 'style': 'zeros'}, goods='商品D', order_amount=10,
                paid='10.00', order_status='待发货', ordered_at=dt.datetime(2026, 11, 3, 8, 0),
                pay_status='已支付')])])
            status, reimport = preview_file(ft, replay_file)
            check('re-importing the same values previews as unchanged',
                  status == 200 and reimport['confirmable'] is True
                  and reimport['preview']['totals']['newDetails'] == 0
                  and reimport['preview']['totals']['newCustomers'] == 0
                  and reimport['preview']['totals']['unchangedCustomers'] == 3,
                  reimport.get('preview', {}).get('totals'))
            versions_before = (card(studio)[2], detail(studio, 'ORD-A')[2], detail(studio, 'ORD-B')[2])
            status, reimported = confirm_batch(ft, reimport)
            versions_after = (card(studio)[2], detail(studio, 'ORD-A')[2], detail(studio, 'ORD-B')[2])
            check('an unchanged re-import writes no duplicate or version change',
                  status == 200 and reimported['result']['totals']['createdDetails'] == 0
                  and reimported['result']['totals']['updatedDetails'] == 0
                  and versions_before == versions_after and detail_count(studio) == 2,
                  {'totals': reimported['result']['totals'], 'versions': versions_after})

            status, _ = call(base, 'POST', '/api/v1/crm/imports', ft,
                             parts=[('sourceKey', 'store'), ('sheet', '订单'),
                                    ('file', ('store-main.xlsx', main_file.read_bytes()))])
            check('a preview without an idempotency key is refused', status == 400)
            status, no_match = preview_file(ft, replay_file)
            status, refused = call(base, 'POST', f'/api/v1/crm/imports/{no_match["id"]}/confirm', ft,
                                   key='confirm-no-match-' + uuid.uuid4().hex)
            check('confirmation without If-Match is refused', status == 428, refused)

            # ---- Blank preservation and protection of manual data.
            study_detail = detail_response(ft, studio)
            store_view = card_node(study_detail)
            status, _ = call(base, 'PUT', f'/api/v1/crm/customers/{studio}/sources/store', ft,
                             body={'member_note': '手工备注'}, key='manual-note-' + uuid.uuid4().hex,
                             match=f'"{store_view["rowVersion"]}"')
            check('a founder can set a manual source summary value', status == 200)
            status, _ = call(base, 'PATCH', f'/api/v1/crm/customers/{studio}', ft,
                             body={'phone': '021-55559999'}, key='manual-phone-' + uuid.uuid4().hex,
                             match=f'"{study_detail["rowVersion"]}"')
            check('a founder can set a manual profile value', status == 200)
            status, membership = call(base, 'POST', f'/api/v1/crm/customers/{studio}/memberships', ft,
                                      body={'sourceKey': 'annual_pass', 'membershipType': '手工年卡',
                                            'startDate': '2026-01-01', 'endDate': '2026-12-31'},
                                      key='manual-membership-' + uuid.uuid4().hex)
            check('a structured annual-pass membership is created manually', status == 200, membership)
            blank_file = workbook(FIXTURES / 'store-blank-note.xlsx', [('订单', [STORE_HEADERS, store_row(
                '青禾文创', 'ORD-E', serial=6, receiver='赵六', phone='13800004444', address='南京市鼓楼区',
                transaction={'value': 48, 'style': 'zeros'}, express_company='顺丰',
                express_no={'value': 126, 'style': 'zeros'}, goods='商品E', order_amount='66.00',
                paid='66.00', order_status='待发货', ordered_at=dt.datetime(2026, 11, 4, 7, 30),
                pay_status='已支付')])])
            status, blank_preview = preview_file(ft, blank_file)
            blank_plan = plan_customer(blank_preview, '青禾文创')
            check('blank cells preserve the existing summary in preview',
                  status == 200 and 'member_note' not in
                  {change['field'] for change in blank_plan['summary']['changes']}, blank_plan)
            status, blank_confirmed = confirm_batch(ft, blank_preview)
            check('a blank-cell import keeps the manually set note and phone',
                  status == 200
                  and json.loads(card(studio)[1]).get('member_note') == '手工备注'
                  and db_value("SELECT phone FROM customers WHERE id='" + studio + "'") == '021-55559999',
                  json.loads(card(studio)[1]))
            check('an import does not overwrite a manually created annual pass',
                  db.scalar("SELECT COUNT(*) FROM customer_memberships WHERE customer_id='" + studio
                            + "' AND membership_type='手工年卡'") == 1)

            # ---- Rename alias and ownership of the source name.
            study_detail = detail_response(ft, studio)
            status, _ = call(base, 'PATCH', f'/api/v1/crm/customers/{studio}', ft,
                             body={'name': '青禾文创改名'}, key='rename-' + uuid.uuid4().hex,
                             match=f'"{study_detail["rowVersion"]}"')
            check('the customer is renamed after the first import', status == 200)
            old_name_file = workbook(FIXTURES / 'store-old-name.xlsx', [('订单', [STORE_HEADERS, store_row(
                '青禾文创', 'ORD-D', serial=7, receiver='钱七', phone='13800005555', address='苏州市姑苏区',
                transaction={'value': 49, 'style': 'zeros'}, express_company='顺丰',
                express_no={'value': 127, 'style': 'zeros'}, goods='商品F', order_amount='77.00',
                paid='77.00', order_status='待发货', ordered_at=dt.datetime(2026, 11, 5, 6, 0),
                pay_status='已支付')])])
            status, alias_preview = preview_file(ft, old_name_file)
            alias_plan = plan_customer(alias_preview, '青禾文创')
            check('a renamed customer is found by its confirmed source name',
                  status == 200 and alias_plan and alias_plan['customerId'] == studio
                  and alias_plan['newCustomer'] is False, alias_plan)
            before_customers = customer_count()
            status, alias_confirmed = confirm_batch(ft, alias_preview)
            check('the aliased re-import updates the original customer and creates no duplicate',
                  status == 200 and customer_count() == before_customers
                  and detail(studio, 'ORD-D') is not None
                  and customer_id('青禾文创') is None, alias_confirmed)

            status, new_name = call(base, 'POST', '/api/v1/crm/customers', ft,
                                    body={'kind': 'personal', 'name': '青禾文创'},
                                    key='new-old-name-' + uuid.uuid4().hex)
            check('a different customer can take the old name', status == 200, new_name)
            conflict_file = workbook(FIXTURES / 'store-alias-conflict.xlsx', [('订单', [STORE_HEADERS, store_row(
                '青禾文创', 'ORD-D2', serial=8, receiver='孙八', phone='13800006666', address='成都市锦江区',
                transaction={'value': 50, 'style': 'zeros'}, express_company='顺丰',
                express_no={'value': 128, 'style': 'zeros'}, goods='商品G', order_amount='55.00',
                paid='55.00', order_status='待发货', ordered_at=dt.datetime(2026, 11, 6, 5, 0),
                pay_status='已支付')])])
            status, alias_conflict = preview_file(ft, conflict_file)
            conflict_plan = plan_customer(alias_conflict, '青禾文创')
            check('a current-name match against a different customer is an explicit conflict',
                  status == 200 and alias_conflict['confirmable'] is False
                  and any(issue['code'] == 'ALIAS_CONFLICT' for issue in conflict_plan['issues'])
                  and len(conflict_plan['issues'][0].get('details', [])) == 2, conflict_plan.get('issues'))
            status, refused = confirm_batch(ft, alias_conflict)
            check('an unresolved alias conflict writes nothing', status == 409, refused)
            status, resolved = resolve_batch(ft, alias_conflict,
                                             [{'rowNo': 2, 'customerId': studio}])
            check('resolving the alias conflict makes the preview confirmable',
                  status == 200 and resolved['confirmable'] is True, resolved.get('preview', {}).get('issues'))
            status, resolved_confirm = confirm_batch(ft, resolved)
            new_old_name_id = customer_id('青禾文创')
            check('the resolved customer receives the order and the other stays untouched',
                  status == 200 and detail(studio, 'ORD-D2') is not None
                  and card(new_old_name_id) is None, resolved_confirm)

            # ---- Legacy duplicate names require an explicit customer choice.
            created_ids = []
            for index, kind in enumerate(('personal', 'company')):
                status, value = call(base, 'POST', '/api/v1/crm/customers', ft,
                                     body={'kind': kind, 'name': '重名客户'},
                                     key='duplicate-name-' + str(index) + '-' + uuid.uuid4().hex)
                check('a duplicate-name customer is created', status == 200, value)
                created_ids.append(value['id'])
            ambiguous_file = workbook(FIXTURES / 'store-ambiguous.xlsx', [('订单', [STORE_HEADERS, store_row(
                '重名客户', 'ORD-AMB', serial=9, receiver='周九', phone='13800007777', address='武汉市江岸区',
                transaction={'value': 51, 'style': 'zeros'}, express_company='顺丰',
                express_no={'value': 129, 'style': 'zeros'}, goods='商品H', order_amount='44.00',
                paid='44.00', order_status='待发货', ordered_at=dt.datetime(2026, 11, 7, 4, 0),
                pay_status='已支付')])])
            status, ambiguous = preview_file(ft, ambiguous_file)
            ambiguous_plan = plan_customer(ambiguous, '重名客户')
            check('multiple existing customers produce a blocking conflict',
                  status == 200 and ambiguous['confirmable'] is False
                  and any(issue['code'] == 'AMBIGUOUS_CUSTOMER' for issue in ambiguous_plan['issues'])
                  and len(ambiguous_plan['issues'][0].get('details', [])) == 2, ambiguous_plan.get('issues'))
            status, refused = confirm_batch(ft, ambiguous)
            check('an ambiguous batch is not confirmed', status == 409, refused)
            status, resolved = resolve_batch(ft, ambiguous, [{'rowNo': 2, 'customerId': created_ids[0]}])
            check('choosing one of the duplicate customers resolves the conflict',
                  status == 200 and resolved['confirmable'] is True, resolved.get('preview', {}).get('issues'))
            status, resolved_confirm = confirm_batch(ft, resolved)
            check('only the chosen duplicate receives the order',
                  status == 200 and detail(created_ids[0], 'ORD-AMB') is not None
                  and card(created_ids[1]) is None, resolved_confirm)
            status, still_ambiguous = preview_file(ft, ambiguous_file)
            check('a still-ambiguous name keeps requiring a choice even with an alias',
                  status == 200 and still_ambiguous['confirmable'] is False
                  and any(issue['code'] == 'AMBIGUOUS_CUSTOMER'
                          for issue in plan_customer(still_ambiguous, '重名客户')['issues']))

            # ---- Group-level conflicts inside one batch.
            summary_conflict_file = workbook(FIXTURES / 'store-summary-conflict.xlsx', [('订单', [STORE_HEADERS,
                store_row('青禾文创改名', 'ORD-S1', serial=10, member_note='A', receiver='甲', order_amount='10.00',
                          paid='10.00', order_status='待发货', ordered_at=dt.datetime(2026, 11, 8, 3, 0),
                          pay_status='已支付'),
                store_row('青禾文创改名', 'ORD-S2', serial=11, member_note='B', receiver='乙', order_amount='10.00',
                          paid='10.00', order_status='待发货', ordered_at=dt.datetime(2026, 11, 8, 3, 0),
                          pay_status='已支付')])])
            status, summary_conflict = preview_file(ft, summary_conflict_file)
            check('different summary values for one customer block the batch',
                  status == 200 and summary_conflict['confirmable'] is False
                  and any(issue['code'] == 'SUMMARY_CONFLICT'
                          for issue in plan_customer(summary_conflict, '青禾文创改名')['issues']),
                  plan_customer(summary_conflict, '青禾文创改名').get('issues'))
            before = counts()
            status, refused = confirm_batch(ft, summary_conflict)
            check('a summary conflict writes nothing', status == 409 and counts() == before, refused)
            detail_conflict_file = workbook(FIXTURES / 'store-detail-conflict.xlsx', [('订单', [STORE_HEADERS,
                store_row('青禾文创改名', 'ORD-DUP', serial=12, receiver='甲', order_amount='10.00',
                          paid='10.00', order_status='待发货', ordered_at=dt.datetime(2026, 11, 8, 3, 0),
                          pay_status='已支付'),
                store_row('青禾文创改名', 'ORD-DUP', serial=13, receiver='甲', order_amount='20.00',
                          paid='20.00', order_status='待发货', ordered_at=dt.datetime(2026, 11, 8, 3, 0),
                          pay_status='已支付')])])
            status, detail_conflict = preview_file(ft, detail_conflict_file)
            check('different values for one order block the batch',
                  status == 200 and detail_conflict['confirmable'] is False
                  and any(issue['code'] == 'DETAIL_CONFLICT'
                          for issue in plan_customer(detail_conflict, '青禾文创改名')['issues']),
                  plan_customer(detail_conflict, '青禾文创改名').get('issues'))
            before = counts()
            status, refused = confirm_batch(ft, detail_conflict)
            check('a detail conflict writes nothing', status == 409 and counts() == before, refused)
            status, corrected = resolve_batch(ft, detail_conflict, [
                {'rowNo': 2, 'fields': {'order_amount': '15.00', 'paid_amount': '15.00'}},
                {'rowNo': 3, 'fields': {'order_amount': '15.00', 'paid_amount': '15.00'}}])
            check('a conflicting business value can be corrected in the preview',
                  status == 200 and corrected['confirmable'] is True
                  and plan_detail(plan_customer(corrected, '青禾文创改名'), 'ORD-DUP')['after'].get('order_amount') == '15.00',
                  plan_customer(corrected, '青禾文创改名'))
            status, corrected_confirm = confirm_batch(ft, corrected)
            check('the corrected order is written once',
                  status == 200 and detail(studio, 'ORD-DUP') is not None
                  and json.loads(detail(studio, 'ORD-DUP')[1])['order_amount'] == '15.00', corrected_confirm)

            # ---- Independent source headers and source ownership.
            activity_file = workbook(FIXTURES / 'partner-a.xlsx', [('活动', [CUSTOM_HEADERS, custom_row(
                '青禾文创改名', 'ACT-1', '合作伙伴沙龙', dt.date(2026, 10, 1), '首次活动')])])
            status, activity_preview = preview_file(ft, activity_file, 'partner_activity', '活动')
            check('the independent source preview is valid', status == 200
                  and activity_preview['confirmable'] is True, activity_preview)
            status, activity_confirmed = confirm_batch(ft, activity_preview)
            custom_card = card(studio, 'partner_activity')
            custom_detail = detail(studio, 'ACT-1', 'partner_activity')
            check('the independent source writes its own card and detail',
                  status == 200 and custom_card is not None and custom_detail is not None
                  and json.loads(custom_detail[1])['activity_title'] == '合作伙伴沙龙'
                  and json.loads(custom_detail[1])['activity_date'] == '2026-10-01', custom_detail)
            ownership_file = workbook(FIXTURES / 'partner-owner-conflict.xlsx', [('活动', [CUSTOM_HEADERS, custom_row(
                '远山学校', 'ACT-1', '另一客户的同名活动', dt.date(2026, 10, 2), '冲突')])])
            status, ownership = preview_file(ft, ownership_file, 'partner_activity', '活动')
            check('an activity number owned by another customer is a blocking conflict',
                  status == 200 and ownership['confirmable'] is False
                  and any(issue['code'] == 'SOURCE_OWNERSHIP_CONFLICT'
                          for issue in plan_customer(ownership, '远山学校')['issues']),
                  plan_customer(ownership, '远山学校').get('issues'))
            before = counts()
            status, refused = confirm_batch(ft, ownership)
            check('a source ownership conflict writes nothing', status == 409 and counts() == before, refused)
            second_activity = workbook(FIXTURES / 'partner-b.xlsx', [('活动', [CUSTOM_HEADERS, custom_row(
                '远山学校', 'ACT-2', '学校开放日', dt.date(2026, 10, 3), '独立来源')])])
            status, second_preview = preview_file(ft, second_activity, 'partner_activity', '活动')
            status, second_confirmed = confirm_batch(ft, second_preview)
            check('another customer can own a different activity number',
                  status == 200 and detail(school, 'ACT-2', 'partner_activity') is not None, second_confirmed)

            # ---- Template changes invalidate an old preview.
            stale_template_file = workbook(FIXTURES / 'partner-c.xlsx', [('活动', [CUSTOM_HEADERS, custom_row(
                '远山学校', 'ACT-3', '模板变更前', dt.date(2026, 10, 4), '待确认')])])
            status, stale_template = preview_file(ft, stale_template_file, 'partner_activity', '活动')
            check('a preview exists before the template changes', status == 200, stale_template)
            updated_fields = [dict(field) for field in template_body()['fields']]
            updated_fields[2]['header'] = '活动名称'
            status, updated = call(base, 'PUT', '/api/v1/crm/source-templates/partner_activity', ft,
                                   body=template_body(fields=updated_fields),
                                   key='template-change-' + uuid.uuid4().hex)
            check('the founder can change an independent template header', status == 200
                  and updated['rowVersion'] >= 2, updated)
            status, refused = confirm_batch(ft, stale_template)
            check('confirmation after a template change is refused atomically',
                  status == 409 and refused.get('code') == 'IMPORT_TEMPLATE_CHANGED', refused)
            check('the template-changed batch wrote no activity', detail(school, 'ACT-3', 'partner_activity') is None)
            new_header_file = workbook(FIXTURES / 'partner-c2.xlsx', [('活动', [[
                '活动编号', '用户名称', '活动名称', '活动日期', '活动备注'],
                custom_row('远山学校', 'ACT-3', '模板变更后', dt.date(2026, 10, 4), '新表头')])])
            status, new_header_preview = preview_file(ft, new_header_file, 'partner_activity', '活动')
            status, new_header_confirmed = confirm_batch(ft, new_header_preview)
            check('the new template header imports normally',
                  status == 200 and detail(school, 'ACT-3', 'partner_activity') is not None, new_header_confirmed)

            # ---- Stale and expired previews.
            stale_file = workbook(FIXTURES / 'store-stale.xlsx', [('订单', [STORE_HEADERS, store_row(
                '青禾文创改名', 'ORD-STALE', serial=14, receiver='陈十', order_amount='12.00', paid='12.00',
                order_status='待发货', ordered_at=dt.datetime(2026, 11, 9, 2, 0), pay_status='已支付')])])
            status, stale_preview = preview_file(ft, stale_file)
            current = card(studio)
            status, _ = call(base, 'PUT', f'/api/v1/crm/customers/{studio}/sources/store', ft,
                             body={'member_note': '并发修改'}, key='concurrent-card-' + uuid.uuid4().hex,
                             match=f'"{current[2]}"')
            check('the card is changed after its preview', status == 200)
            status, refused = confirm_batch(ft, stale_preview)
            check('a changed card invalidates the preview',
                  status == 409 and refused.get('code') == 'IMPORT_PREVIEW_STALE', refused)
            check('the stale preview writes no order', detail(studio, 'ORD-STALE') is None)

            update_file = workbook(FIXTURES / 'store-stale-detail.xlsx', [('订单', [STORE_HEADERS, store_row(
                '青禾文创改名', 'ORD-A', serial=15, receiver='张三', phone='13800001111',
                address='上海市浦东新区', transaction={'value': 45, 'style': 'zeros'}, express_company='顺丰',
                express_no={'value': 123, 'style': 'zeros'}, goods='商品A', order_amount=1299.5,
                paid='777.00', order_status='已发货', ordered_at=dt.datetime(2026, 11, 1, 10, 30),
                pay_status='已支付')])])
            status, detail_stale = preview_file(ft, update_file)
            current_detail = detail(studio, 'ORD-A')
            status, _ = call(base, 'PATCH', '/api/v1/crm/source-details/' + current_detail[0], ft,
                             body={'address': '并发地址'}, key='concurrent-detail-' + uuid.uuid4().hex,
                             match=f'"{current_detail[2]}"')
            check('the detail is changed after its preview', status == 200)
            status, refused = confirm_batch(ft, detail_stale)
            check('a changed detail invalidates the preview',
                  status == 409 and refused.get('code') == 'IMPORT_PREVIEW_STALE', refused)
            check('the stale detail preview does not change the stored amount',
                  json.loads(detail(studio, 'ORD-A')[1]).get('paid_amount') == '1299.50')

            expiry_file = workbook(FIXTURES / 'store-expired.xlsx', [('订单', [STORE_HEADERS, store_row(
                '青禾文创改名', 'ORD-EXP', serial=16, receiver='林十一', order_amount='13.00', paid='13.00',
                order_status='待发货', ordered_at=dt.datetime(2026, 11, 10, 1, 0), pay_status='已支付')])])
            status, expiry_preview = preview_file(ft, expiry_file)
            db.server_side("UPDATE crm_import_batches SET created_at=DATE_SUB(UTC_TIMESTAMP(6),INTERVAL 2 DAY) "
                           f"WHERE id='{expiry_preview['id']}'")
            status, refused = confirm_batch(ft, expiry_preview)
            check('an expired preview is refused',
                  status == 409 and refused.get('code') == 'IMPORT_PREVIEW_EXPIRED', refused)
            check('an expired preview writes no order', detail(studio, 'ORD-EXP') is None)

            # ---- Header errors and invalid values.
            before = counts()
            missing_headers = list(STORE_HEADERS)
            del missing_headers[7]
            missing_rows = [missing_headers, store_row(
                '青禾文创改名', serial=17, receiver='甲', order_amount='1.00', paid='1.00',
                order_status='待发货', ordered_at=dt.datetime(2026, 11, 11), pay_status='已支付')]
            missing_rows[1].pop(7)
            missing_file = workbook(FIXTURES / 'store-missing.xlsx', [('订单', missing_rows)])
            status, missing = preview_file(ft, missing_file)
            missing_issues = missing.get('error', {}).get('issues', [])
            check('a missing required header reports its name and location',
                  status == 200 and missing['status'] == 'failed'
                  and any(issue['code'] == 'MISSING_COLUMN' and issue.get('header') == '订单编号'
                          and issue.get('cell') for issue in missing_issues), missing_issues)
            status, refused = confirm_batch(ft, missing)
            check('a header-invalid batch cannot be confirmed',
                  status == 409 and refused.get('code') == 'IMPORT_BATCH_FAILED', refused)
            check('a header-invalid batch writes no data', counts() == before, counts())

            duplicate_headers = list(STORE_HEADERS)
            duplicate_headers[0] = '用户名称'
            duplicate_rows = [duplicate_headers, store_row(
                '青禾文创改名', 'ORD-DUP2', serial=18, receiver='乙', order_amount='1.00', paid='1.00',
                order_status='待发货', ordered_at=dt.datetime(2026, 11, 11), pay_status='已支付')]
            duplicate_file = workbook(FIXTURES / 'store-duplicate.xlsx', [('订单', duplicate_rows)])
            status, duplicate = preview_file(ft, duplicate_file)
            check('a duplicate header reports both locations',
                  status == 200 and duplicate['status'] == 'failed'
                  and sum(1 for issue in duplicate.get('error', {}).get('issues', [])
                          if issue['code'] == 'DUPLICATE_HEADER') >= 2,
                  duplicate.get('error', {}).get('issues'))

            wrong_headers = list(STORE_HEADERS)
            wrong_headers[0], wrong_headers[1] = wrong_headers[1], wrong_headers[0]
            wrong_row = store_row('青禾文创改名', 'ORD-WRONG', serial=19, receiver='丙', order_amount='1.00',
                                  paid='1.00', order_status='待发货', ordered_at=dt.datetime(2026, 11, 11),
                                  pay_status='已支付')
            wrong_row[0], wrong_row[1] = wrong_row[1], wrong_row[0]
            wrong_file = workbook(FIXTURES / 'store-wrong-second.xlsx', [('订单', [wrong_headers, wrong_row])])
            status, wrong = preview_file(ft, wrong_file)
            check('the second column must be 用户名称',
                  status == 200 and wrong['status'] == 'failed'
                  and any(issue['code'] == 'HEADER_MISMATCH' and issue.get('cell') == 'B1'
                          for issue in wrong.get('error', {}).get('issues', [])),
                  wrong.get('error', {}).get('issues'))

            bad_amount_file = workbook(FIXTURES / 'store-bad-amount.xlsx', [('订单', [STORE_HEADERS, store_row(
                '青禾文创改名', 'ORD-BAD', serial=20, receiver='丁', order_amount='abc', paid='1.00',
                order_status='待发货', ordered_at=dt.datetime(2026, 11, 11), pay_status='已支付')])])
            status, bad_amount = preview_file(ft, bad_amount_file)
            row_issues = bad_amount.get('preview', {}).get('rowIssues', [])
            check('an invalid amount reports its row and column',
                  status == 200 and bad_amount['confirmable'] is False
                  and any(issue['code'] == 'INVALID_VALUE' and issue.get('field') == 'order_amount'
                          and issue.get('cell') == 'P2' for issue in row_issues), row_issues)
            status, refused = confirm_batch(ft, bad_amount)
            check('an invalid-value batch writes nothing',
                  status == 409 and counts() == before, refused)

            blank_user_file = workbook(FIXTURES / 'store-blank-user.xlsx', [('订单', [STORE_HEADERS, store_row(
                '', 'ORD-NOUSER', serial=21, receiver='戊', order_amount='1.00', paid='1.00',
                order_status='待发货', ordered_at=dt.datetime(2026, 11, 11), pay_status='已支付')])])
            status, blank_user = preview_file(ft, blank_user_file)
            check('an empty user name reports the row and cell',
                  status == 200 and blank_user['confirmable'] is False
                  and any(issue['code'] == 'EMPTY_USER_NAME' and issue.get('cell') == 'B2'
                          for issue in blank_user.get('preview', {}).get('rowIssues', [])),
                  blank_user.get('preview', {}).get('rowIssues'))

            empty_file = workbook(FIXTURES / 'store-empty.xlsx', [('订单', [STORE_HEADERS])])
            status, empty = preview_file(ft, empty_file)
            check('a workbook with no data rows is a failed batch',
                  status == 200 and empty['status'] == 'failed'
                  and any(issue['code'] == 'EMPTY_WORKBOOK'
                          for issue in empty.get('error', {}).get('issues', [])),
                  empty.get('error', {}).get('issues'))

            # ---- New-customer type resolution.
            kind_file = workbook(FIXTURES / 'store-kind.xlsx', [('订单', [STORE_HEADERS, store_row(
                '新客户丙', 'ORD-KIND', serial=22, receiver='己', order_amount='9.00', paid='9.00',
                order_status='待发货', ordered_at=dt.datetime(2026, 11, 12), pay_status='已支付')])])
            status, kind_preview = preview_file(ft, kind_file)
            kind_plan = plan_customer(kind_preview, '新客户丙')
            check('a new customer previews the source default type',
                  status == 200 and kind_plan['action'] == 'new' and kind_plan['kind'] == 'personal', kind_plan)
            status, kind_resolved = resolve_batch(ft, kind_preview, [{'rowNo': 2, 'newCustomerKind': 'company'}])
            check('the preview can change the new-customer type',
                  status == 200 and plan_customer(kind_resolved, '新客户丙')['kind'] == 'company', kind_resolved)
            status, kind_confirmed = confirm_batch(ft, kind_resolved)
            third = customer_id('新客户丙')
            check('the confirmed customer uses the chosen type',
                  status == 200 and db_value("SELECT kind FROM customers WHERE id='" + third + "'") == 'company',
                  kind_confirmed)

            # ---- Duplicate and concurrent confirmation.
            concurrent_file = workbook(FIXTURES / 'store-concurrent.xlsx', [('订单', [STORE_HEADERS, store_row(
                '并发客户', 'ORD-CONCUR', serial=23, receiver='庚', order_amount='8.00', paid='8.00',
                order_status='待发货', ordered_at=dt.datetime(2026, 11, 13), pay_status='已支付')])])
            status, first_preview = preview_file(ft, concurrent_file)
            status2, second_preview = preview_file(ft, concurrent_file)
            check('two previews of the same new customer exist', status == 200 and status2 == 200
                  and first_preview['id'] != second_preview['id'])

            def confirm_worker(batch):
                return call(base, 'POST', f'/api/v1/crm/imports/{batch["id"]}/confirm', ft,
                            key='concurrent-confirm-' + uuid.uuid4().hex,
                            match=f'"{batch["rowVersion"]}"')

            with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
                outcomes = list(pool.map(confirm_worker, [first_preview, second_preview]))
            statuses = sorted(item[0] for item in outcomes)
            check('concurrent confirmations serialize to one success and one refusal',
                  statuses == [200, 409], outcomes)
            concurrent_id = customer_id('并发客户')
            check('concurrent confirmation creates exactly one customer, card and order',
                  db.scalar("SELECT COUNT(*) FROM customers WHERE BINARY name='并发客户'") == 1
                  and detail_count(concurrent_id) == 1
                  and card(concurrent_id) is not None,
                  {'customers': db.scalar("SELECT COUNT(*) FROM customers WHERE BINARY name='并发客户'"),
                   'details': detail_count(concurrent_id)})
            winner_index = next(index for index, item in enumerate(outcomes) if item[0] == 200)
            winner = (first_preview, second_preview)[winner_index]
            status, replayed = confirm_batch(ft, winner,
                                             key='concurrent-replay-' + uuid.uuid4().hex)
            check('a different key cannot confirm the already-confirmed batch',
                  status == 409 and replayed.get('code') == 'IMPORT_ALREADY_CONFIRMED', replayed)
            check('the confirmed concurrent batch keeps one order', detail_count(concurrent_id) == 1)

            # ---- Multi-sheet selection.
            multi_file = workbook(FIXTURES / 'store-multi.xlsx', [
                ('忽略', [['不是导入表头'], ['值']]),
                ('订单', [STORE_HEADERS, store_row(
                    '多表客户', 'ORD-SHEET', serial=24, receiver='辛', order_amount='7.00', paid='7.00',
                    order_status='待发货', ordered_at=dt.datetime(2026, 11, 14), pay_status='已支付')])])
            status, sheets = call(base, 'POST', '/api/v1/crm/imports/workbook', ft,
                                  parts=[('file', (multi_file.name, multi_file.read_bytes()))])
            check('the workbook endpoint lists every worksheet',
                  status == 200 and [item['name'] for item in sheets['sheets']] == ['忽略', '订单'], sheets)
            status, missing_sheet = preview_file(ft, multi_file, 'store', '不存在')
            check('a missing worksheet is refused', status == 400
                  and missing_sheet.get('code') == 'SHEET_NOT_FOUND', missing_sheet)
            status, selected = preview_file(ft, multi_file, 'store', '订单')
            status, selected_confirmed = confirm_batch(ft, selected)
            multi_id = customer_id('多表客户')
            check('the selected worksheet imports its data',
                  status == 200 and multi_id and detail(multi_id, 'ORD-SHEET') is not None, selected_confirmed)

            # ---- Batch query, list and access control.
            status, batch_view = call(base, 'GET', f'/api/v1/crm/imports/{preview["id"]}', ft)
            check('the confirmed batch can be queried with its rows',
                  status == 200 and batch_view['status'] == 'confirmed'
                  and batch_view['result']['totals']['createdDetails'] == 3
                  and len(batch_view['rows']) == 5
                  and batch_view['confirmedBy'] and batch_view['creatorName']
                  and any(row['customerId'] == studio and row['cardId'] == card(studio)[0]
                          for row in batch_view['rows']), batch_view)
            status, listed_batches = call(base, 'GET', '/api/v1/crm/imports?limit=100', ft)
            check('the founder can list import batches',
                  status == 200 and any(item['id'] == preview['id'] for item in listed_batches['items']),
                  listed_batches.get('total'))
            status, _ = call(base, 'GET', '/api/v1/crm/imports', et)
            check('an employee cannot list import batches', status == 403)
            status, _ = call(base, 'GET', f'/api/v1/crm/imports/{preview["id"]}', et)
            check('an employee cannot read an import batch', status == 403)
            status, _ = call(base, 'POST', '/api/v1/crm/imports', et,
                             parts=[('sourceKey', 'store'), ('sheet', '订单'),
                                    ('file', ('store-main.xlsx', main_file.read_bytes()))],
                             key='employee-preview-' + uuid.uuid4().hex)
            check('an employee cannot preview an import', status == 403)
            status, _ = call(base, 'POST', f'/api/v1/crm/imports/{no_match["id"]}/confirm', et,
                             key='employee-confirm-' + uuid.uuid4().hex,
                             match=f'"{no_match["rowVersion"]}"')
            check('an employee cannot confirm an import', status == 403)
            status, _ = call(base, 'PUT', '/api/v1/crm/source-templates/store', et,
                             body={'name': '商城'}, key='employee-template-' + uuid.uuid4().hex)
            check('an employee cannot change a source template', status == 403)

            report['result'] = 'PASS'
    except AssertionError as error:
        report['result'] = 'FAIL'
        report['failure'] = str(error)
        raise
    finally:
        report['updated'] = dt.datetime.now(dt.timezone.utc).isoformat()
        OUTPUT.parent.mkdir(parents=True, exist_ok=True)
        OUTPUT.write_text(json.dumps(report, ensure_ascii=False, indent=2, default=str) + '\n')
        try:
            admin.server_side(f'DROP DATABASE IF EXISTS `{scratch}`')
        except Exception:
            pass
    return 0


if __name__ == '__main__':
    raise SystemExit(main())
