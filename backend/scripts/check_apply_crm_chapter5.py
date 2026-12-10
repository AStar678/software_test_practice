#!/usr/bin/env python3
"""Fresh CRM demo and legacy-retirement smoke check against disposable databases."""
from __future__ import annotations

import json
import os
import sys
import urllib.error
import urllib.request
import uuid

from check_helpers import running_database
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
        check(first['manifestVersion'] == 5 and first['counts'] == second['counts'],
              'manifest 5 repeats without changing data')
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
            check(any(record.get('contributions') for card in detail.get('sources', [])
                      for record in card.get('legacyHistory', [])),
                  'founder sees retained contribution history under its source')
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
            status, linked = request(base, 'GET', '/api/v1/crm/customers/' + studio + '/tasks', employee)
            check(status == 200 and linked.get('total', 0) >= 1,
                  'linked task is visible through the same customer')
            status, assignees = request(base, 'GET', '/api/v1/crm/reports/assignees', token)
            check(status == 200 and assignees.get('items'),
                  'report filter offers assignees from visible linked tasks')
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
