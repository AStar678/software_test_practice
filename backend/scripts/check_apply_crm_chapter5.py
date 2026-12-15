#!/usr/bin/env python3
"""Fresh CRM demo and legacy-retirement smoke check against disposable databases."""
from __future__ import annotations

import json
import os
import sys
import tempfile
from pathlib import Path
import urllib.error
import urllib.request
import uuid

from check_helpers import running_database
from crm_workbook_fixture import write_workbook
from fixed_model_fixture import quote
from migration_precheck import BASE, DEFAULT_OPTION_FILE, Mysql
from prepare_demo import database_env, prepare


def request(base: str, method: str, path: str, token: str | None = None,
            body: dict | None = None, version: int | None = None) -> tuple[int, dict]:
    headers = {'Content-Type': 'application/json'}
    if token:
        headers['Authorization'] = 'Bearer ' + token
    if method not in ('GET',):
        headers['Idempotency-Key'] = 'crm-ch5-' + uuid.uuid4().hex
    if version is not None:
        headers['If-Match'] = f'"{version}"'
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(base + path, data=data, headers=headers, method=method)
    try:
        with urllib.request.urlopen(req, timeout=20) as response:
            return response.status, json.load(response)
    except urllib.error.HTTPError as error:
        return error.code, json.loads(error.read())


def multipart(base: str, path: str, token: str, fields: dict, file_path: str) -> tuple[int, dict]:
    boundary = '----crm-ch5-' + uuid.uuid4().hex
    body = bytearray()
    for key, value in fields.items():
        body += b'--' + boundary.encode() + b'\r\nContent-Disposition: form-data; name="' + key.encode() + b'"\r\n\r\n'
        body += str(value).encode() + b'\r\n'
    body += b'--' + boundary.encode() + b'\r\nContent-Disposition: form-data; name="file"; filename="crm.xlsx"\r\nContent-Type: application/vnd.openxmlformats-officedocument.spreadsheetml.sheet\r\n\r\n'
    body += Path(file_path).read_bytes() + b'\r\n--' + boundary.encode() + b'--\r\n'
    request = urllib.request.Request(base + path, data=bytes(body), method='POST', headers={
        'Content-Type': 'multipart/form-data; boundary=' + boundary,
        'Authorization': 'Bearer ' + token,
        'Idempotency-Key': 'crm-ch5-' + uuid.uuid4().hex})
    try:
        with urllib.request.urlopen(request, timeout=30) as response:
            return response.status, json.loads(response.read() or b'{}')
    except urllib.error.HTTPError as error:
        return error.code, json.loads(error.read() or b'{}')


def main() -> int:
    name = 'pandora_crm_ch5_' + uuid.uuid4().hex[:12]
    marker = 'crm-ch5-' + uuid.uuid4().hex[:8]
    admin = Mysql(None, DEFAULT_OPTION_FILE)
    db = Mysql(name, DEFAULT_OPTION_FILE)
    port = 18245
    checks = 0

    def check(condition: bool, label: str) -> None:
        nonlocal checks
        checks += 1
        print(('PASS ' if condition else 'FAIL ') + label, flush=True)
        if not condition:
            raise AssertionError(label)

    try:
        admin.server_side(f'CREATE DATABASE `{name}` CHARACTER SET utf8mb4 COLLATE utf8mb4_0900_ai_ci')
        values = database_env()
        for host in ('localhost', '127.0.0.1'):
            admin.server_side(f'GRANT SELECT,INSERT,UPDATE,DELETE,CREATE,ALTER,INDEX,REFERENCES,DROP '
                              f'ON `{name}`.* TO {quote(values["PANDORA_DB_USER"])}@{quote(host)}')
        first = prepare(name, marker, True, port)
        second = prepare(name, marker, False, port)
        check(first['manifestVersion'] == 7 and first['counts'] == second['counts'],
              'manifest 7 repeats without changing data')
        check(db.scalar('SELECT COUNT(*) FROM customer_source_cards') >= 3,
              'fresh demo creates CRM source cards')
        check(db.scalar('SELECT COUNT(*) FROM customer_source_details') >= 4,
              'fresh demo creates orders and shared activities')
        check(db.scalar("SELECT COUNT(*) FROM customer_memberships WHERE source_key='annual_pass'") >= 2,
              'annual passes retain the correct source and two periods')
        check(db.scalar('SELECT COUNT(*) FROM crm_field_grants') >= 7,
              'fresh demo creates field grants')
        check(db.scalar('SELECT COUNT(*) FROM task_versions WHERE customer_id IS NOT NULL') >= 1,
              'fresh demo links an existing task to a customer')
        studio = db.rows("SELECT id FROM customers WHERE name='青禾文创'")[0][0]
        with running_database(name, port, BASE / '.runtime/crm-chapter5-service.log'):
            base = f'http://127.0.0.1:{port}'
            status, auth = request(base, 'POST', '/api/v1/auth/sessions', body={
                'accountType': 'employee', 'phone': '13800000001', 'password': '111'})
            check(status == 200 and 'token' in auth, 'founder can log in')
            token = auth['token']
            status, summary = request(base, 'GET', '/api/v1/crm/summary', token)
            check(status == 200 and summary.get('founder') is True,
                  'new CRM entry uses current permissions')
            status, customers = request(base, 'GET', '/api/v1/crm/customers', token)
            check(status == 200 and customers.get('total', 0) >= 3,
                  'CRM reads seeded customers')
            status, detail = request(base, 'GET', '/api/v1/crm/customers/' + studio, token)
            store = next((card for card in detail.get('sources', [])
                          if card.get('sourceKey') == 'store'), {})
            check(status == 200 and len(store.get('details', [])) == 2,
                  'founder sees two store orders under one source card')
            check(store.get('fieldLabels', {}).get('goods_info') == '商品信息',
                  'store fields expose Chinese display labels')
            check(detail.get('followUpReadable') is True
                  and len(detail.get('followUps', [])) == 5,
                  'customer detail previews the latest five readable follow-ups')
            status, task_page = request(base, 'GET',
                                        '/api/v1/crm/customers/' + studio + '/tasks?status=all', token)
            check(status == 200 and task_page.get('total', 0) >= 1
                  and any(task.get('done') is True for task in task_page.get('items', [])),
                  'CRM full task list includes completed linked tasks')
            task_id = task_page['items'][0]['taskId']
            status, task = request(base, 'GET', f'/api/v1/crm/customers/{studio}/tasks/{task_id}', token)
            published = db.rows("SELECT v.description FROM tasks t JOIN task_versions v "
                                "ON v.organization_id=t.organization_id AND v.id=t.current_version_id "
                                "WHERE t.id=" + quote(task_id))[0][0]
            names = db.rows("SELECT u.display_name FROM tasks t JOIN task_version_assignees a "
                            "ON a.organization_id=t.organization_id AND a.version_id=t.current_version_id "
                            "JOIN users u ON u.organization_id=a.organization_id AND u.id=a.user_id "
                            "WHERE t.id=" + quote(task_id) + " ORDER BY a.ordinal,a.user_id")
            check(status == 200 and task.get('description') == published
                  and task.get('assigneeNames') == [row[0] for row in names] and 'assigneeIds' not in task,
                  'CRM task detail projects the published description and ordered assignee names')
            status, active_grants = request(base, 'GET',
                                            '/api/v1/crm/grants?activeOnly=true&customerId=' + studio, token)
            check(status == 200 and all(item.get('active') is True for item in active_grants.get('items', []))
                  and active_grants.get('items'),
                  'current active grants are server-filtered by validity and customer')
            check(any(record.get('contributions') for card in detail.get('sources', [])
                      for record in card.get('legacyHistory', [])),
                  'founder sees retained contribution history under its source')
            status, admin_auth = request(base, 'POST', '/api/v1/auth/sessions', body={
                'accountType': 'admin', 'accountName': 'admin', 'password': '111'})
            admin_token = admin_auth.get('token')
            workbook = Path(tempfile.gettempdir()) / ('crm-ch5-import-' + uuid.uuid4().hex + '.xlsx')
            write_workbook(workbook, [('订单', [
                ['备注', '订单编号', '下单时间', '用户名称', '商品信息', '支付状态', '实付金额'],
                ['验收商城订单', 'ORD-CH5-IMPORT', '2026-12-14', '青禾文创', '验收画册', '已支付', 88],
            ])])
            status, inspected = multipart(base, '/api/v1/admin/crm/imports/workbook', admin_token, {}, str(workbook))
            check(status == 200 and any(sheet.get('name') == '订单' for sheet in inspected.get('sheets', [])),
                  'PC import inspects the workbook and finds its sheet')
            labels = {'备注': '备注', '订单编号': '订单编号', '下单时间': '下单时间', '用户名称': '客户名称',
                      '商品信息': '商品信息', '支付状态': '支付状态', '实付金额': '实付金额'}
            status, previewed = multipart(base, '/api/v1/admin/crm/imports', admin_token, {
                'sheet': '订单', 'nameColumn': '用户名称', 'recordColumn': '订单编号',
                'sourceName': '验收商城', 'labels': json.dumps(labels, ensure_ascii=False)}, str(workbook))
            check(status == 200 and (previewed.get('confirmable') is True
                  or previewed.get('preview', {}).get('confirmable') is True),
                  'PC import preview matches the fourth-column customer name')
            confirm_req = urllib.request.Request(base + '/api/v1/admin/crm/imports/' + previewed['id'] + '/confirm',
                                                 data=b'{}', method='POST', headers={
                                                     'Content-Type': 'application/json',
                                                     'Authorization': 'Bearer ' + admin_token,
                                                     'Idempotency-Key': 'crm-ch5-confirm-' + uuid.uuid4().hex,
                                                     'If-Match': '"' + str(previewed.get('rowVersion')) + '"'})
            try:
                with urllib.request.urlopen(confirm_req, timeout=30) as response:
                    confirmed = json.loads(response.read() or b'{}')
                    confirm_status = response.status
            except urllib.error.HTTPError as error:
                confirm_status = error.code
                confirmed = json.loads(error.read() or b'{}')
            check(confirm_status == 200 and confirmed.get('status') == 'confirmed',
                  'PC import confirms the mapped source atomically')
            status, imported_detail = request(base, 'GET', '/api/v1/crm/customers/' + studio, token)
            imported_source = next((card for card in imported_detail.get('sources', [])
                                    if card.get('name') == '验收商城'), {})
            check(status == 200 and imported_source.get('details'),
                  'Flutter-facing CRM read sees the imported source records')

            import_path = '/api/v1/admin/crm/imports'
            source_key = imported_source['sourceKey']
            order_field = next(field['key'] for field in previewed['mapping']['fields'] if field['detailKey'])
            check(imported_source['fieldLabels'][order_field] == '订单编号'
                  and imported_source['details'][0]['fields'][order_field] == 'ORD-CH5-IMPORT',
                  'the selected workbook order number is projected with its business label')
            org, founder = db.rows("SELECT organization_id,created_by FROM customers WHERE id=" + quote(studio))[0]
            exact_id = str(uuid.uuid4())
            alternate = db.rows("SELECT id FROM customers WHERE id<>" + quote(studio) + " ORDER BY id LIMIT 1")[0][0]
            db.server_side("UPDATE customers SET name='青禾文创旧档' WHERE id=" + quote(studio))
            db.server_side("INSERT INTO customers(id,organization_id,kind,name,created_by) VALUES("
                           + ','.join(map(quote, [exact_id, org, 'company', '青禾文创', founder])) + ")")
            import_headers = ['订单编号', '客户名称', '商品信息']

            def preview_order(order: str, customer: str, product: str = '验收画册') -> dict:
                write_workbook(workbook, [('订单', [import_headers, [order, customer, product]])])
                code, batch = multipart(base, import_path, admin_token, {
                    'sheet': '订单', 'nameColumn': '客户名称', 'recordColumn': '订单编号',
                    'sourceKey': source_key,
                    'labels': json.dumps({field: field for field in import_headers}, ensure_ascii=False),
                }, str(workbook))
                check(code == 200, f'{order} can be previewed')
                return batch

            def resolve_order(batch: dict, customer_id: str, row_no: int = 2) -> tuple[int, dict]:
                return request(base, 'PUT', f"{import_path}/{batch['id']}/resolutions", admin_token,
                               {'resolutions': [{'rowNo': row_no, 'customerId': customer_id}]}, batch['rowVersion'])

            def confirm_order(batch: dict) -> tuple[int, dict]:
                return request(base, 'POST', f"{import_path}/{batch['id']}/confirm", admin_token,
                               {}, batch['rowVersion'])

            ownership = preview_order('ORD-CH5-IMPORT', '表格中的另一客户名', '更新后的画册')
            issue = next(issue for issue in ownership['preview']['issues']
                         if issue['code'] == 'SOURCE_OWNERSHIP_CONFLICT')
            ownership_state = ("SELECT d.id,c.customer_id,d.row_version FROM customer_source_details d "
                               "JOIN customer_source_cards c ON c.organization_id=d.organization_id "
                               "AND c.id=d.card_id WHERE c.source_key=" + quote(source_key)
                               + " AND d.detail_key='ORD-CH5-IMPORT'")
            original = db.rows(ownership_state)
            customer_count = db.scalar('SELECT COUNT(*) FROM customers')
            db.server_side("UPDATE customer_source_details SET data_json=JSON_REMOVE(data_json,"
                           + quote('$.' + order_field) + ") WHERE id=" + quote(original[0][0]))
            _, prior_customer = request(base, 'GET', f'/api/v1/crm/customers/{studio}', token)
            prior_store = next(card for card in prior_customer['sources'] if card['sourceKey'] == source_key)
            check(prior_store['details'][0]['fields'][order_field] == 'ORD-CH5-IMPORT',
                  'a confirmed import without the stored field retains its real order number')
            db.server_side("UPDATE customer_source_details SET row_version=row_version+1 WHERE id="
                           + quote(original[0][0]))
            check(resolve_order(ownership, studio, issue['rowNo'])[0] == 409,
                  'a changed order rejects an older owner choice')
            ownership = preview_order('ORD-CH5-IMPORT', '表格中的另一客户名', '更新后的画册')
            original = db.rows(ownership_state)
            check([candidate['id'] for candidate in issue['details']] == [studio]
                  and resolve_order(ownership, alternate, issue['rowNo'])[0] == 409
                  and confirm_order(ownership)[0] == 409,
                  'the ownership conflict offers only the existing owner and blocks unresolved writes')
            code, resolved = resolve_order(ownership, studio, issue['rowNo'])
            check(code == 200 and resolved.get('confirmable'), 'the offered owner resolves the conflict')
            check(db.rows(ownership_state) == original
                  and db.scalar('SELECT COUNT(*) FROM customers') == customer_count,
                  'ownership preview leaves business writes to confirmation')
            db.server_side("UPDATE customer_source_details SET row_version=row_version+1 WHERE id="
                           + quote(original[0][0]))
            current = db.rows(ownership_state)
            check(confirm_order(resolved)[0] == 409 and db.rows(ownership_state) == current
                  and db.scalar('SELECT COUNT(*) FROM customers') == customer_count,
                  'confirmation rejects a stale ownership resolution before writes')
            ownership = preview_order('ORD-CH5-IMPORT', '表格中的另一客户名', '更新后的画册')
            code, resolved = resolve_order(ownership, studio, issue['rowNo'])
            check(code == 200 and resolved.get('confirmable'), 'the refreshed owner choice resolves')
            code, confirmed_ownership = confirm_order(resolved)
            check(code == 200 and confirmed_ownership['result']['totals']['createdCustomers'] == 0
                  and confirmed_ownership['result']['customers'][0]['customerId'] == studio
                  and confirmed_ownership['result']['customers'][0]['details'][0]['id'] == original[0][0]
                  and confirmed_ownership['result']['totals']['updatedDetails'] == 1,
                  'confirmation updates the existing order without changing ownership')

            for order, chosen in [('ORD-HISTORY', studio), ('ORD-EXACT', exact_id)]:
                batch = preview_order(order, '青禾文创')
                candidates = [item['id'] for issue in batch['preview']['issues']
                              for item in issue.get('details', []) if isinstance(item, dict)]
                check(set(candidates) == {studio, exact_id}, 'preview offers the exact and historical customers')
                check(resolve_order(batch, alternate)[0] == 409, 'out-of-candidate resolution is denied')
                code, resolved = resolve_order(batch, chosen)
                check(code == 200 and resolved.get('confirmable'), 'eligible candidate resolves the conflict')
                check(confirm_order(resolved)[0] == 200, 'either eligible choice can be confirmed')
                actual = db.rows("SELECT c.customer_id FROM customer_source_details d "
                                 "JOIN customer_source_cards c ON d.organization_id=c.organization_id "
                                 "AND d.card_id=c.id WHERE c.source_key=" + quote(source_key)
                                 + " AND d.detail_key=" + quote(order))
                check(actual == [[chosen]], 'the confirmed detail uses the chosen customer')

            stale = preview_order('ORD-STALE', '青禾文创')
            check(stale.get('confirmable') is True, 'matching preview begins confirmable')
            db.server_side("UPDATE customers SET name='青禾文创' WHERE id=" + quote(studio))
            detail_count = db.scalar('SELECT COUNT(*) FROM customer_source_details')
            check(confirm_order(stale)[0] == 409 and
                  db.scalar('SELECT COUNT(*) FROM customer_source_details') == detail_count,
                  'new same-name candidate invalidates preview without a write')
            db.server_side("UPDATE customers SET name='青禾文创旧档' WHERE id=" + quote(studio))
            db.server_side("UPDATE customer_source_details d JOIN customer_source_cards c "
                           "ON d.organization_id=c.organization_id AND d.card_id=c.id "
                           "SET d.deleted_at=UTC_TIMESTAMP(6) WHERE c.source_key=" + quote(source_key)
                           + " AND d.detail_key='ORD-EXACT'")
            restoration = preview_order('ORD-EXACT', '青禾文创')
            check(restoration.get('confirmable') is True and any(
                detail.get('action') == 'restore' for customer in restoration['preview']['customers']
                for detail in customer['details']), 'deleted order is marked for restoration')

            partial_headers = ['用户名称', '会员到期日', '会员备注', '活动参与次数']
            write_workbook(workbook, [('订单', [partial_headers, ['青禾文创旧档', '2028-12-31', '仅摘要', 3]])])
            count_memberships = db.scalar('SELECT COUNT(*) FROM customer_memberships')
            code, partial = multipart(base, import_path, admin_token, {
                'sheet': '订单', 'nameColumn': '用户名称', 'sourceKey': 'store',
                'labels': json.dumps({field: field for field in partial_headers}, ensure_ascii=False),
            }, str(workbook))
            check(code == 200 and confirm_order(partial)[0] == 200, 'partial membership summary can be imported')
            code, projected = request(base, 'GET', f'/api/v1/crm/customers/{studio}', token)
            summary_store = next(card for card in projected['sources'] if card['sourceKey'] == 'store')
            check(code == 200 and summary_store['summary'].get('member_expiry') == '2028-12-31'
                  and db.scalar('SELECT COUNT(*) FROM customer_memberships') == count_memberships,
                  'a partial summary is readable without creating membership entitlement')
            write_workbook(workbook, [('订单', [['客户名称', '商品信息'], ['青禾文创旧档', '无编号商品']])])
            code, no_number = multipart(base, import_path, admin_token, {
                'sheet': '订单', 'nameColumn': '客户名称', 'sourceKey': source_key,
                'labels': json.dumps({'商品信息': '商品信息'}),
            }, str(workbook))
            check(code == 200 and confirm_order(no_number)[0] == 200, 'the order without a record column imports')
            _, projected = request(base, 'GET', f'/api/v1/crm/customers/{studio}', token)
            order_card = next(card for card in projected['sources'] if card['sourceKey'] == source_key)
            generated = next(record for record in order_card['details']
                             if '无编号商品' in record['fields'].values())
            check('detailKey' not in generated and order_field not in generated['fields']
                  and 'batch_row_identity' not in generated['fields'],
                  'generated record identity stays out of the source projection')

            sheets = ('第一页', '第二页')
            write_workbook(workbook, [(sheet, [['客户', '商品'], ['青禾文创旧档', sheet + '商品']])
                                      for sheet in sheets])

            def import_unnumbered(sheet: str) -> dict:
                code, batch = multipart(base, import_path, admin_token, {
                    'sheet': sheet, 'nameColumn': '客户', 'sourceKey': source_key,
                    'labels': json.dumps({'商品': '商品'}),
                }, str(workbook))
                check(code == 200 and batch.get('confirmable'), f'{sheet} can be previewed without a record column')
                code, confirmed = confirm_order(batch)
                check(code == 200, f'{sheet} confirms without a record column')
                return confirmed

            def unnumbered_records() -> dict:
                code, customer_view = request(base, 'GET', f'/api/v1/crm/customers/{studio}', token)
                check(code == 200, 'source records can be read back')
                card = next(card for card in customer_view['sources'] if card['sourceKey'] == source_key)
                return {record['id']: record for record in card['details']}

            def first_detail(confirmed: dict) -> dict:
                return confirmed['result']['customers'][0]['details'][0]

            sheet_records = {}
            for sheet in sheets:
                confirmed = import_unnumbered(sheet)
                check(confirmed['result']['totals']['createdDetails'] == 1,
                      f'{sheet} creates its own record even with the same original row number')
                sheet_records[sheet] = confirmed
            original_records = unnumbered_records()
            for sheet, confirmed in sheet_records.items():
                detail_id = first_detail(confirmed)['id']
                check(sheet + '商品' in original_records[detail_id]['fields'].values(),
                      f'{sheet} retains its original product')
                replay = import_unnumbered(sheet)
                check(replay['result']['totals']['unchangedDetails'] == 1
                      and replay['result']['customers'][0]['details'][0]['id'] == detail_id,
                      f'reimporting {sheet} matches its existing record')
            check(unnumbered_records() == original_records, 'reimport leaves both records and their versions intact')

            # Simulate earlier confirmations sharing the same key, with the second sheet's data surviving.
            first_batch, second_batch = (sheet_records[sheet] for sheet in sheets)
            legacy_key = f"file_{second_batch['fileHash']}_2"
            first_id = first_detail(first_batch)['id']
            second_id = first_detail(second_batch)['id']
            db.server_side("DELETE FROM customer_source_details WHERE id=" + quote(first_id))
            db.server_side("UPDATE customer_source_details SET detail_key=" + quote(legacy_key)
                           + " WHERE id=" + quote(second_id))
            for previous, confirmed_at in [(first_batch, '2026-01-01'), (second_batch, '2026-01-02')]:
                db.server_side("UPDATE crm_import_batches SET mapping_json=JSON_REMOVE(mapping_json,"
                               "'$.generatedRecordVersion'),confirmed_at=" + quote(confirmed_at)
                               + " WHERE id=" + quote(previous['id']))
                db.server_side("UPDATE crm_import_rows SET detail_key=" + quote(legacy_key)
                               + " WHERE batch_id=" + quote(previous['id']))

            restored = import_unnumbered(sheets[0])
            legacy = import_unnumbered(sheets[1])
            restored_id = first_detail(restored)['id']
            both_records = unnumbered_records()
            check(restored['result']['totals']['createdDetails'] == 1
                  and restored_id != second_id
                  and sheets[0] + '商品' in both_records[restored_id]['fields'].values(),
                  'an earlier sheet sharing the old key is recovered as a separate record')
            check(legacy['result']['totals']['unchangedDetails'] == 1
                  and first_detail(legacy)['id'] == second_id and both_records[second_id] == original_records[second_id],
                  'the last legacy sheet reuses its surviving record without changing it')

            numbered = preview_order('ORD-CH5-IMPORT', '表格中的另一客户名', '更新后的画册')
            code, replay = confirm_order(numbered)
            check(code == 200 and replay['result']['totals']['unchangedDetails'] == 1
                  and first_detail(replay)['id'] == original[0][0],
                  'a selected workbook order number still matches the existing record')
            workbook.unlink()
            status, auth = request(base, 'POST', '/api/v1/auth/sessions', body={
                'accountType': 'employee', 'phone': '13800000004', 'password': '111'})
            employee = auth.get('token')
            check(status == 200 and employee is not None, 'limited employee can log in')
            employee_id = db.rows("SELECT id FROM users WHERE login_phone='13800000004'")[0][0]
            product_field = next(field['key'] for field in previewed['mapping']['fields'] if field['header'] == '商品信息')
            order_grant = dict(employeeId=employee_id, customerId=studio, category='source',
                               action='read', sourceKey=source_key)
            code, _ = request(base, 'PUT', '/api/v1/crm/grants', token,
                              dict(order_grant, fieldKey=product_field))
            _, limited_order = request(base, 'GET', f'/api/v1/crm/customers/{studio}', employee)
            limited_card = next(card for card in limited_order['sources'] if card['sourceKey'] == source_key)
            check(code == 200 and limited_card['details'] and all(
                order_field not in record['fields'] and 'detailKey' not in record for record in limited_card['details']),
                'a different field grant never exposes the order number')
            code, _ = request(base, 'PUT', '/api/v1/crm/grants', token,
                              dict(order_grant, fieldKey=order_field))
            _, allowed_order = request(base, 'GET', f'/api/v1/crm/customers/{studio}', employee)
            allowed_card = next(card for card in allowed_order['sources'] if card['sourceKey'] == source_key)
            check(code == 200 and any(record['fields'].get(order_field) == 'ORD-CH5-IMPORT'
                  for record in allowed_card['details']), 'the order number appears with its field grant')
            salon_customer = db.rows(
                "SELECT bc.customer_id FROM business_record_customers bc JOIN business_records b "
                "ON bc.organization_id=b.organization_id AND bc.business_id=b.id "
                "WHERE b.business_type='salon' ORDER BY (bc.customer_id=" + quote(studio)
                + ") DESC LIMIT 1")[0][0]
            def field_grant(category: str, field: str, **extra) -> dict:
                return dict(employeeId=employee_id, customerId=salon_customer, category=category,
                            action='read', fieldKey=field, **extra)

            code, saved = request(base, 'PUT', '/api/v1/crm/grants', token, {'grants': [
                field_grant('profile', 'name'),
                field_grant('source', 'record_title', sourceKey='salon'),
                field_grant('source', 'record_date', sourceKey='salon'),
            ]})
            code_detail, history_view = request(base, 'GET', f'/api/v1/crm/customers/{salon_customer}', employee)
            salon = next((card for card in history_view.get('sources', [])
                          if card.get('sourceKey') == 'salon'), {})
            legacy = salon.get('legacyHistory', [])
            check(code == 200 and code_detail == 200 and legacy
                  and all(set(record) == {'id', 'title', 'businessDate'} for record in legacy),
                  'shared salon history projects only title and date on the granted customer')
            date_grant_id = saved['items'][2]['id']
            code, _ = request(base, 'DELETE', '/api/v1/crm/grants/' + date_grant_id, token, {})
            _, after_revoke = request(base, 'GET', f'/api/v1/crm/customers/{salon_customer}', employee)
            legacy = next(card for card in after_revoke['sources']
                          if card['sourceKey'] == 'salon')['legacyHistory']
            check(code == 200 and all(set(record) == {'id', 'title'} for record in legacy),
                  'revocation removes the field from the existing employee session')
            status, limited_summary = request(base, 'GET', '/api/v1/crm/summary', employee)
            check(status == 200 and limited_summary.get('serverNow')
                  and limited_summary.get('nextGrantExpiry'),
                  'limited employee receives the next authority expiry for immediate UI clearing')
            status, limited = request(base, 'GET', '/api/v1/crm/customers/' + studio, employee)
            limited_store = next((card for card in limited.get('sources', [])
                                  if card.get('sourceKey') == 'store'), {})
            check(status == 200 and all(set(order.get('fields', {})) <= {'order_no', 'paid_amount'}
                                        for order in limited_store.get('details', [])),
                  'limited employee sees only granted order fields')
            status, linked = request(base, 'GET', '/api/v1/crm/customers/' + studio + '/tasks?status=all', employee)
            check(status == 200 and linked.get('total', 0) >= 1
                  and any(task.get('done') is True for task in linked.get('items', [])),
                  'authorized employee can read completed customer tasks through the dedicated route')
            check(limited.get('taskReadable') is True and limited.get('followUpReadable') is True,
                  'limited detail exposes only current customer-task and follow-up permissions')
            status, follow = request(base, 'GET',
                                     '/api/v1/crm/customers/' + studio + '/follow-ups', employee)
            check(status == 200 and follow.get('total', 0) >= 5
                  and all(item.get('authorName') for item in follow.get('items', [])),
                  'follow-up history retains the real author')
            status, no_auth = request(base, 'POST', '/api/v1/auth/sessions', body={
                'accountType': 'employee', 'phone': '13800000005', 'password': '111'})
            check(status == 200, 'employee without CRM grants can log in')
            status, denied = request(base, 'GET', '/api/v1/crm/summary', no_auth.get('token'))
            check(status == 200 and denied.get('entryVisible') is False,
                  'employee without CRM grants has no customer workspace entry')
            no_grant_id, no_grant_name = db.rows(
                "SELECT id,display_name FROM users WHERE login_phone='13800000005'")[0]
            scope = dict(employeeId=no_grant_id, customerId=studio)
            code, _ = request(base, 'PUT', '/api/v1/crm/grants', token, {'grants': [
                dict(scope, category='profile', action='read', fieldKey='name'),
                dict(scope, category='follow_up', action='create'),
            ]})
            follow_path = f'/api/v1/crm/customers/{studio}/follow-ups'
            code_write, response = request(base, 'POST', follow_path, no_auth['token'],
                                           {'body': '仅可新增的跟进情况'})
            code_read, _ = request(base, 'GET', follow_path, no_auth['token'])
            check(code == 200 and code_write == 200 and response == {'created': True} and code_read == 403,
                  'create-only employee receives success without a readable follow-up')
            code, after_append = request(base, 'GET', '/api/v1/crm/customers/' + studio, token)
            check(code == 200 and after_append['followUps'][0].get('body') == '仅可新增的跟进情况'
                  and after_append['followUps'][0].get('authorName') == no_grant_name
                  and after_append['followUps'][0].get('createdAt'),
                  'authorized preview shows the appended log with its real author and timestamp')
            status, old = request(base, 'GET', '/api/v1/business/customers', token)
            check(status == 410 and old.get('code') == 'LEGACY_BUSINESS_RETIRED',
                  'old coarse customer API is retired')
            status, old = request(base, 'POST', '/api/v1/business/business-records', token, {})
            check(status == 410 and old.get('code') == 'LEGACY_BUSINESS_RETIRED',
                  'old business-record write API is retired')
            status, old = request(base, 'GET', '/api/v1/business/candidates', token)
            check(status == 410 and old.get('code') == 'LEGACY_BUSINESS_RETIRED',
                  'old coarse candidate API is retired')
        print(f'{checks} chapter-5 smoke checks passed', flush=True)
        return 0
    finally:
        admin.server_side(f'DROP DATABASE IF EXISTS `{name}`')


if __name__ == '__main__':
    sys.exit(main())
