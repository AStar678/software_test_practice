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
            body: dict | None = None) -> tuple[int, dict]:
    headers = {'Content-Type': 'application/json'}
    if token:
        headers['Authorization'] = 'Bearer ' + token
    if method not in ('GET',):
        headers['Idempotency-Key'] = 'crm-ch5-' + uuid.uuid4().hex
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
            status, auth = request(base, 'POST', '/api/v1/auth/sessions', body={
                'accountType': 'employee', 'phone': '13800000004', 'password': '111'})
            employee = auth.get('token')
            check(status == 200 and employee is not None, 'limited employee can log in')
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
