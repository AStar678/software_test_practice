#!/usr/bin/env python3
"""Refine-crm-workspace live checks against disposable databases.

Covers the server-side active filter, profile key/time projections, retired service-need
authorization, name-grant scope/interval dependencies and rollback, legacy task-link isolation
with ordinary task customer references, the Socrates demo grant, and a normal no-seed startup.
"""
from __future__ import annotations

import datetime as dt
import http.client
import json
import urllib.parse
import uuid
from pathlib import Path

from check_helpers import running_database
from fixed_model_fixture import quote
from migration_precheck import BASE, DEFAULT_OPTION_FILE, Mysql
from prepare_demo import database_env, prepare, SUPPORTED_MANIFEST

PORT = 18246
NORMAL_PORT = 18247
OUTPUT = BASE.parent / 'audit' / 'refine-crm-workspace' / 'backend-acceptance.json'


def request(base: str, method: str, path: str, token: str | None = None,
            body: dict | None = None, version: int | None = None) -> tuple[int, dict]:
    headers = {'Content-Type': 'application/json'}
    if token:
        headers['Authorization'] = 'Bearer ' + token
    if method not in ('GET',):
        headers['Idempotency-Key'] = 'crm-refine-' + uuid.uuid4().hex
    if version is not None:
        headers['If-Match'] = f'"{version}"'
    data = json.dumps(body, ensure_ascii=False).encode() if body is not None else None
    parsed = urllib.parse.urlsplit(base)
    connection = http.client.HTTPConnection(parsed.hostname, parsed.port, timeout=20)
    try:
        connection.request(method, path, data, headers)
        response = connection.getresponse()
        raw = response.read()
        return response.status, json.loads(raw) if raw else {}
    finally:
        connection.close()


def login(base: str, phone: str) -> tuple[int, str | None]:
    code, auth = request(base, 'POST', '/api/v1/auth/sessions', body={
        'accountType': 'employee', 'phone': phone, 'password': '111'})
    return code, auth.get('token')


def instant(value: str) -> dt.datetime:
    return dt.datetime.fromisoformat(value.replace('Z', '+00:00')).astimezone(dt.timezone.utc)


def create_task(db: Mysql, organization: str, creator: str, customer: str | None,
                title: str, state: str = 'doing', status: str = 'applied',
                published: bool = True, deleted: bool = False) -> tuple[str, str]:
    task_id = str(uuid.uuid4())
    version_id = str(uuid.uuid4())
    db.server_side(
        "INSERT INTO tasks(id,organization_id,original_creator_id,current_version_id,execution_state) "
        "VALUES(" + ','.join(map(quote, [task_id, organization, creator, None, state])) + ")")
    db.server_side(
        "INSERT INTO task_versions(id,organization_id,task_id,version_no,title,description,"
        "acceptance_criteria,priority,all_day,start_at,due_at,execution_state,progress_note,status,"
        "customer_id,created_by) VALUES(" + ','.join(map(quote, [
            version_id, organization, task_id, 1, title, '', '', 'medium', 0])) +
        ",DATE_SUB(UTC_TIMESTAMP(6),INTERVAL 2 HOUR),DATE_SUB(UTC_TIMESTAMP(6),INTERVAL 1 HOUR)," +
        ','.join(map(quote, [state, '', status, customer, creator])) + ")")
    if published:
        db.server_side("UPDATE tasks SET current_version_id=" + quote(version_id) +
                       " WHERE organization_id=" + quote(organization) + " AND id=" + quote(task_id))
    if deleted:
        db.server_side("UPDATE tasks SET deleted_at=UTC_TIMESTAMP(6),deleted_by=" + quote(creator) +
                       ",delete_reason='acceptance fixture' WHERE organization_id=" + quote(organization) +
                       " AND id=" + quote(task_id))
    return task_id, version_id


def insert_cross_company(db: Mysql, title: str) -> tuple[str, str]:
    organization = str(uuid.uuid4())
    user = str(uuid.uuid4())
    customer = str(uuid.uuid4())
    db.server_side("INSERT INTO organizations(id,name,time_zone) VALUES(" +
                   ','.join(map(quote, [organization, '另一公司', 'Asia/Shanghai'])) + ")")
    db.server_side("INSERT INTO principals(id,organization_id,account_type) VALUES(" +
                   ','.join(map(quote, [user, organization, 'employee'])) + ")")
    db.server_side("INSERT INTO users(id,organization_id,password_hash,display_name) VALUES(" +
                   ','.join(map(quote, [user, organization, 'x', '另一公司员工'])) + ")")
    db.server_side("INSERT INTO customers(organization_id,id,kind,name,created_by) VALUES(" +
                   ','.join(map(quote, [organization, customer, 'company', '青禾文创', user])) + ")")
    create_task(db, organization, user, customer, title)
    return organization, customer


def create_normal_database(admin: Mysql, name: str) -> None:
    admin.server_side(f'CREATE DATABASE `{name}` CHARACTER SET utf8mb4 COLLATE utf8mb4_0900_ai_ci')
    values = database_env()
    for host in ('localhost', '127.0.0.1'):
        admin.server_side(
            'GRANT SELECT,INSERT,UPDATE,DELETE,CREATE,ALTER,INDEX,REFERENCES,DROP '
            f'ON `{name}`.* TO {quote(values["PANDORA_DB_USER"])}@{quote(host)}')


def main() -> int:
    name = 'pandora_crm_refine_' + uuid.uuid4().hex[:12]
    marker = 'crm-refine-' + uuid.uuid4().hex[:8]
    normal_name = 'pandora_crm_normal_' + uuid.uuid4().hex[:12]
    admin = Mysql(None, DEFAULT_OPTION_FILE)
    db = Mysql(name, DEFAULT_OPTION_FILE)
    normal = Mysql(normal_name, DEFAULT_OPTION_FILE)
    checks: list[tuple[bool, str]] = []

    def check(condition: bool, label: str) -> None:
        checks.append((bool(condition), label))
        print(('PASS ' if condition else 'FAIL ') + label, flush=True)
        if not condition:
            raise AssertionError(label)

    try:
        create_normal_database(admin, name)
        create_normal_database(admin, normal_name)
        manifest = prepare(name, marker, True, PORT)
        check(manifest['manifestVersion'] == SUPPORTED_MANIFEST, 'fresh demo uses the current manifest')
        check(db.scalar("SELECT COUNT(*) FROM crm_field_grants WHERE category IN ('report','task_link')") == 0,
              'fresh demo seeds neither retired report nor legacy task-link grants')
        check(db.scalar("SELECT COUNT(*) FROM crm_field_grants WHERE category='profile' AND field_key='serviceNeed'") == 0,
              'fresh demo seeds no service-need grant')

        studio = db.rows("SELECT id FROM customers WHERE name='青禾文创'")[0][0]
        school = db.rows("SELECT id FROM customers WHERE name='远山学校'")[0][0]
        linzhou = db.rows("SELECT id FROM customers WHERE name='林舟'")[0][0]
        founder = db.rows("SELECT id FROM users WHERE login_phone='13800000001'")[0][0]
        employee = db.rows("SELECT id FROM users WHERE login_phone='13800000004'")[0][0]
        name_only = db.rows("SELECT id FROM users WHERE login_phone='13800000005'")[0][0]
        coverage = db.rows("SELECT id FROM users WHERE login_phone='13800000006'")[0][0]
        middle = db.rows("SELECT id FROM users WHERE login_phone='13800000002'")[0][0]
        founder_grants = db.rows("SELECT id FROM crm_field_grants WHERE employee_id=" + quote(founder))
        check(not founder_grants, 'the founder relies on fixed founder authority, not customer grants')
        middle_grants = db.rows(
            "SELECT category,customer_id,field_key,action FROM crm_field_grants WHERE employee_id=" +
            quote(middle) + " ORDER BY category")
        check(middle_grants == [
            ['customer_task', studio, '', 'read'],
            ['profile', studio, 'name', 'read'],
        ], 'Socrates starts with only Qinghe name and customer-task read grants')
        check(db.scalar("SELECT COUNT(*) FROM crm_field_grants WHERE employee_id=" + quote(coverage)) == 0,
              'name-coverage fixture starts without grants')
        check(db.scalar("SELECT COUNT(*) FROM task_versions WHERE customer_id IS NOT NULL") == 1,
              'fresh demo has one linked task before fixtures')

        # The seeded Qinghe link is completed. Give the other company a live link to its own
        # similarly named customer, and give the local school a live link with no assignee.
        create_task(db, db.rows("SELECT organization_id FROM customers WHERE id=" + quote(school))[0][0],
                    founder, school, '学校当前关联任务', state='doing')
        create_task(db, db.rows("SELECT organization_id FROM customers WHERE id=" + quote(linzhou))[0][0],
                   founder, linzhou, '林舟草稿任务', state='todo', status='proposed', published=False)
        create_task(db, db.rows("SELECT organization_id FROM customers WHERE id=" + quote(linzhou))[0][0],
                    founder, linzhou, '林舟已删除任务', state='doing', deleted=True)
        insert_cross_company(db, '另一公司青禾活跃任务')
        db.server_side("UPDATE customers SET service_need='历史服务需求，不得覆盖' WHERE id=" + quote(studio))

        # A legacy task-link row for the ordinary task form. It must stay out of CRM grant
        # management, yet still provide the ordinary task customer reference together with name.
        legacy_link = str(uuid.uuid4())
        employee_org = db.rows('SELECT organization_id FROM users WHERE id=' + quote(employee))[0][0]
        db.server_side(
            "INSERT INTO crm_field_grants(id,organization_id,employee_id,customer_id,category,source_key,"
            "field_key,action,effective_from,granted_by) VALUES(" +
            ','.join(map(quote, [legacy_link, employee_org, employee, studio, 'task_link', '', '', 'read'])) +
            ",UTC_TIMESTAMP(6)," + quote(founder) + ")")
        linked_task = db.rows(
            "SELECT t.id,t.current_version_id FROM tasks t JOIN task_versions v ON v.organization_id=t.organization_id "
            "AND v.id=t.current_version_id WHERE v.customer_id=" + quote(studio) +
            " AND t.deleted_at IS NULL ORDER BY t.id LIMIT 1")[0]
        db.server_side(
            "INSERT IGNORE INTO task_version_assignees(organization_id,version_id,user_id) VALUES(" +
            ','.join(map(quote, [db.rows('SELECT organization_id FROM users WHERE id=' + quote(employee))[0][0],
                                linked_task[1], employee])) + ")")

        # A normal no-seed migration first stops at V51, then the ordinary upgrade applies V52.
        # Neither step may inject demo data.
        with running_database(normal_name, NORMAL_PORT, BASE / '.runtime/refine-crm-normal.log',
                              extra=('--spring.flyway.target=51',
                                     '--pandora.startup-maintenance-enabled=false')):
            check(normal.scalar("SELECT COUNT(*) FROM flyway_schema_history WHERE version='52'") == 0,
                  'the normal fixture stops before the current migration')
            check(normal.scalar('SELECT COUNT(*) FROM customers') == 0,
                  'the pre-upgrade normal database has no synthetic customers')
            check(normal.scalar('SELECT COUNT(*) FROM crm_field_grants') == 0,
                  'the pre-upgrade normal database has no customer grants')
            check(normal.scalar('SELECT COUNT(*) FROM users') == 0
                  and normal.scalar('SELECT COUNT(*) FROM admin_accounts') == 0,
                  'the pre-upgrade normal database has no demo employee or administrator credentials')
            check(normal.scalar('SELECT COUNT(*) FROM demo_database_identity') == 0,
                  'the pre-upgrade normal database has no demo identity')
        with running_database(normal_name, NORMAL_PORT, BASE / '.runtime/refine-crm-normal-upgrade.log'):
            check(normal.scalar("SELECT COUNT(*) FROM flyway_schema_history WHERE version='52' AND success=1") == 1,
                  'an ordinary upgrade applies the current migration')
            check(normal.scalar('SELECT COUNT(*) FROM customers') == 0
                  and normal.scalar('SELECT COUNT(*) FROM crm_field_grants') == 0,
                  'an ordinary upgrade injects no synthetic customers or grants')
            check(normal.scalar('SELECT COUNT(*) FROM users') == 0
                  and normal.scalar('SELECT COUNT(*) FROM admin_accounts') == 0,
                  'an ordinary upgrade injects no demo employee or administrator credentials')
            check(normal.scalar('SELECT COUNT(*) FROM demo_database_identity') == 0,
                  'an ordinary upgrade writes no demo identity')

        with running_database(name, PORT, BASE / '.runtime/refine-crm-service.log'):
            base = f'http://127.0.0.1:{PORT}'
            code, founder_token = login(base, '13800000001')
            check(code == 200 and founder_token is not None, 'founder can log in')
            code, employee_token = login(base, '13800000004')
            check(code == 200 and employee_token is not None, 'limited employee can log in')
            code, name_token = login(base, '13800000005')
            check(code == 200 and name_token is not None, 'name-only employee can log in')
            code, middle_token = login(base, '13800000002')
            check(code == 200 and middle_token is not None, 'Socrates can log in')
            _, founder_summary = request(base, 'GET', '/api/v1/crm/summary', founder_token)
            server_now = dt.datetime.fromisoformat(founder_summary['serverNow'].replace('Z', '+00:00'))
            iso = lambda value: value.astimezone(dt.timezone.utc).isoformat().replace('+00:00', 'Z')
            from_now = server_now - dt.timedelta(minutes=1)
            t7 = server_now + dt.timedelta(days=7)
            t10 = server_now + dt.timedelta(days=10)
            t30 = server_now + dt.timedelta(days=30)

            code, all_customers = request(base, 'GET', '/api/v1/crm/customers?limit=200', founder_token)
            check(code == 200 and all_customers.get('total') == 3
                  and {row['name'] for row in all_customers['items']} == {'林舟', '青禾文创', '远山学校'},
                  'company-scoped customer reads exclude the other company and its same-name customer')
            code, active_customers = request(base, 'GET', '/api/v1/crm/customers?active=true&limit=200', founder_token)
            check(code == 200 and active_customers.get('total') == 1
                  and [row['name'] for row in active_customers['items']] == ['远山学校'],
                  'active filter counts only an incomplete published current-version link in this company')
            check('tasks' not in active_customers['items'][0]
                  and 'taskCount' not in active_customers['items'][0]
                  and 'assigneeIds' not in active_customers['items'][0],
                  'active discovery exposes no task content, count or assignee')
            code, active_search = request(base, 'GET', '/api/v1/crm/customers?active=true&q=%E8%BF%9C%E5%B1%B1', founder_token)
            check(code == 200 and active_search.get('total') == 1,
                  'active filter composes with customer-name search')
            code, active_no_match = request(base, 'GET', '/api/v1/crm/customers?active=true&q=%E9%9D%92%E7%A6%BE', founder_token)
            check(code == 200 and active_no_match.get('total') == 0,
                  'completed and draft-only customers stay out of active search')
            code, active_page = request(base, 'GET', '/api/v1/crm/customers?active=true&limit=1&offset=1', founder_token)
            check(code == 200 and active_page.get('total') == 1 and active_page.get('items') == [],
                  'active filtering happens before offset and count')
            code, all_page = request(base, 'GET', '/api/v1/crm/customers?limit=1', founder_token)
            check(code == 200 and all_page.get('total') == 3 and len(all_page.get('items', [])) == 1
                  and all_page.get('nextOffset') == 1,
                  'customer pagination totals remain stable')
            code, other_name = request(base, 'GET', '/api/v1/crm/customers?q=%E9%9D%92%E7%A6%BE', founder_token)
            check(code == 200 and other_name.get('total') == 1
                  and other_name['items'][0]['name'] == '青禾文创',
                  'company scope keeps the same-name customer in the other company out of search')
            code, phone_search = request(base, 'GET', '/api/v1/crm/customers?q=13800009901', founder_token)
            check(code == 200 and phone_search.get('total') == 1,
                  'founder can search authorized contact phone')
            code, phone_as_name_only = request(base, 'GET', '/api/v1/crm/customers?q=13800009901', name_token)
            check(code == 200 and phone_as_name_only.get('total') == 0,
                  'unauthorized contact phone does not participate in search')

            # Name-only authority: active discovery works without task-read authority.
            code, _ = request(base, 'PUT', '/api/v1/crm/grants', founder_token, {
                'employeeId': name_only, 'category': 'profile', 'fieldKey': 'name', 'action': 'read'})
            check(code == 200, 'name-only employee can be granted company-wide customer-name read')
            code, name_summary = request(base, 'GET', '/api/v1/crm/summary', name_token)
            check(code == 200 and name_summary.get('entryVisible') is True
                  and name_summary.get('customerScope', {}).get('all') is True
                  and [g['category'] for g in name_summary.get('grants', [])] == ['profile'],
                  'name read alone opens the customer workspace')
            code, name_active = request(base, 'GET', '/api/v1/crm/customers?active=true', name_token)
            check(code == 200 and name_active.get('total') == 1
                  and name_active['items'][0]['name'] == '远山学校',
                  'name-only employee sees active status without task-read authority')
            code, _ = request(base, 'GET', f'/api/v1/crm/customers/{school}/tasks', name_token)
            check(code == 403, 'active status still does not grant customer-task detail')
            code, name_detail = request(base, 'GET', f'/api/v1/crm/customers/{studio}', name_token)
            check(code == 200 and 'name' in name_detail
                  and all(key not in name_detail for key in
                          ('kind', 'phone', 'email', 'profileSource', 'remarks', 'createdAt',
                           'serviceNeed', 'updatedAt')),
                  'name-only detail projects only its permitted profile key')
            check(name_detail.get('contacts') == [] and not name_detail.get('storeSummary') and 'sources' not in name_detail
                  and name_detail.get('taskReadable') is False and 'tasks' not in name_detail
                  and name_detail.get('followUpReadable') is False,
                  'unpermitted customer sections are absent from the projection')

            code, _ = request(base, 'PUT', '/api/v1/crm/grants', founder_token, {
                'employeeId': name_only, 'customerId': studio, 'category': 'profile',
                'fieldKey': 'kind', 'action': 'read'})
            check(code == 200, 'type read is separately grantable when name covers it')
            code, kind_detail = request(base, 'GET', f'/api/v1/crm/customers/{studio}', name_token)
            check(code == 200 and kind_detail.get('kind') == 'company'
                  and 'createdAt' not in kind_detail,
                  'granting type does not expose creation time')
            code, _ = request(base, 'PUT', '/api/v1/crm/grants', founder_token, {
                'employeeId': name_only, 'customerId': studio, 'category': 'profile',
                'fieldKey': 'createdAt', 'action': 'read'})
            check(code == 200, 'creation time read is separately grantable')
            code, time_detail = request(base, 'GET', f'/api/v1/crm/customers/{studio}', name_token)
            check(code == 200 and time_detail.get('createdAt')
                  and 'updatedAt' not in time_detail and 'serviceNeed' not in time_detail,
                  'creation time appears without update metadata or retired service need')
            code, _ = request(base, 'PUT', '/api/v1/crm/grants', founder_token, {
                'employeeId': name_only, 'customerId': linzhou, 'category': 'profile',
                'fieldKey': 'profileSource', 'action': 'read'})
            check(code == 200, 'an authorized empty profile source can be granted')
            code, empty_detail = request(base, 'GET', f'/api/v1/crm/customers/{linzhou}', name_token)
            check(code == 200 and 'profileSource' in empty_detail and empty_detail['profileSource'] is None,
                  'authorized empty values remain present keys, not missing keys')

            _, founder_grants_view = request(base, 'GET', '/api/v1/crm/grants', founder_token)
            profile_fields = {row['key'] for row in founder_grants_view.get('profileFields', [])}
            check('createdAt' in profile_fields and 'serviceNeed' not in profile_fields,
                  'grant catalogue exposes creation time and retires service need')
            check(all(item.get('category') not in ('report', 'task_link')
                      for item in founder_grants_view.get('items', [])),
                  'grant listing excludes retired report and task-link categories')

            founder_detail = request(base, 'GET', f'/api/v1/crm/customers/{studio}', founder_token)[1]
            check('serviceNeed' not in founder_detail and 'updatedAt' not in founder_detail,
                  'founder detail also omits service need and update metadata')
            code, _ = request(base, 'PATCH', f'/api/v1/crm/customers/{studio}', founder_token,
                              {'serviceNeed': '覆盖后的需求'}, version=founder_detail.get('rowVersion'))
            check(code == 400, 'service need is rejected on customer edit')
            check(db.rows("SELECT service_need FROM customers WHERE id=" + quote(studio))[0][0] ==
                  '历史服务需求，不得覆盖',
                  'historical service-need value is preserved unchanged')
            code, _ = request(base, 'PUT', '/api/v1/crm/grants', founder_token, {
                'employeeId': name_only, 'customerId': studio, 'category': 'profile',
                'fieldKey': 'serviceNeed', 'action': 'read'})
            check(code == 400, 'service need is rejected by the grant API')

            # Socrates can read Qinghe tasks but cannot edit the profile.
            _, middle_summary = request(base, 'GET', '/api/v1/crm/summary', middle_token)
            check(middle_summary.get('founder') is False and middle_summary.get('entryVisible') is True
                  and middle_summary.get('customerScope') == {'all': False, 'customerIds': [studio]}
                  and sorted(g['category'] for g in middle_summary.get('grants', [])) ==
                      ['customer_task', 'profile']
                  and middle_summary.get('taskLinkGrants') in ([], None),
                  'Socrates demo authority is limited to Qinghe name and customer-task read')
            code, middle_tasks = request(base, 'GET', f'/api/v1/crm/customers/{studio}/tasks?status=all', middle_token)
            check(code == 200 and middle_tasks.get('total', 0) >= 1,
                  'Socrates can open the published linked tasks of Qinghe')
            _, middle_detail = request(base, 'GET', f'/api/v1/crm/customers/{studio}', middle_token)
            code, _ = request(base, 'PATCH', f'/api/v1/crm/customers/{studio}', middle_token,
                              {'remarks': '越权修改'}, version=middle_detail.get('rowVersion'))
            check(code == 403, 'Socrates does not receive customer edit authority')

            # Legacy task-link grants are isolated from CRM management and still serve ordinary tasks.
            _, employee_summary = request(base, 'GET', '/api/v1/crm/summary', employee_token)
            check(all(g['category'] != 'task_link' for g in employee_summary.get('grants', []))
                  and any(g.get('id') == legacy_link for g in employee_summary.get('taskLinkGrants', [])),
                  'legacy task-link authority is separated from the CRM grant list')
            code, _ = request(base, 'DELETE', '/api/v1/crm/grants/' + legacy_link, founder_token, {})
            check(code == 404 and db.scalar(
                'SELECT COUNT(*) FROM crm_field_grants WHERE id=' + quote(legacy_link)) == 1,
                'CRM revoke refuses the isolated legacy task-link grant')
            code, _ = request(base, 'PUT', '/api/v1/crm/grants', founder_token, {
                'employeeId': employee, 'customerId': studio, 'category': 'task_link',
                'action': 'read'})
            check(code == 400, 'CRM grant creation refuses legacy task-link authority')
            _, employee_grants_view = request(base, 'GET', '/api/v1/crm/grants?employeeId=' + employee, founder_token)
            customer_task_grant = next((item['id'] for item in employee_grants_view.get('items', [])
                                        if item['category'] == 'customer_task'
                                        and item.get('customerId') == studio), None)
            check(customer_task_grant is not None, 'the demo employee has the explicit customer-task grant')
            code, _ = request(base, 'DELETE', '/api/v1/crm/grants/' + customer_task_grant, founder_token, {})
            check(code == 200, 'founder can remove explicit customer-task authority')
            code, _ = request(base, 'GET', f'/api/v1/crm/customers/{studio}/tasks?status=all', employee_token)
            check(code == 403, 'CRM task detail requires the explicit customer-task grant')
            code, ordinary_task = request(base, 'GET', '/api/v1/tasks/' + linked_task[0], employee_token)
            check(code == 200 and ordinary_task.get('customer', {}).get('id') == studio,
                  'ordinary task detail still reads the customer through the legacy task-link grant')
            hidden_task, _ = create_task(db, employee_org, employee, linzhou, '无名称授权的关联任务')
            for scope in ('selected', 'company-wide'):
                if scope == 'company-wide':
                    db.server_side('UPDATE crm_field_grants SET customer_id=NULL WHERE id=' + quote(legacy_link))
                code, detail = request(base, 'GET', '/api/v1/tasks/' + linked_task[0], employee_token)
                list_code, tasks = request(base, 'GET', '/api/v1/tasks?limit=100', employee_token)
                listed = {task['taskId']: task for task in tasks.get('items', [])}
                check(code == 200 and detail.get('customer', {}).get('id') == studio
                      and list_code == 200 and listed.get(linked_task[0], {}).get('customer', {}).get('id') == studio,
                      f'ordinary task detail and list preserve references with {scope} legacy link read')
                code, detail = request(base, 'GET', '/api/v1/tasks/' + hidden_task, employee_token)
                check(code == 200 and 'customer' not in detail and hidden_task in listed
                      and 'customer' not in listed[hidden_task],
                      f'{scope} legacy link read leaves a customer without name read hidden')
                code, _ = request(base, 'GET', f'/api/v1/crm/customers/{studio}/tasks', employee_token)
                check(code == 403, f'{scope} legacy link read does not authorize CRM tasks')
            request(base, 'PUT', '/api/v1/crm/grants', founder_token, {
                'employeeId': employee, 'customerId': studio, 'category': 'customer_task',
                'action': 'read'})

            # Name coverage: missing dependency, scope, same-batch atomicity, gaps and revocation.
            for fields in (('name', 'phone'), ('phone', 'name')):
                code, immediate = request(base, 'PUT', '/api/v1/crm/grants', founder_token, {'grants': [
                    {'employeeId': coverage, 'customerId': linzhou, 'category': 'profile',
                     'fieldKey': field, 'action': 'read'} for field in fields
                ]})
                immediate_items = immediate.get('items', [])
                check(code == 200 and len(immediate_items) == 2
                      and len({item['effectiveFrom'] for item in immediate_items}) == 1,
                      f'immediate batch shares one default start in {fields} order')
                for item in immediate_items:
                    request(base, 'DELETE', '/api/v1/crm/grants/' + item['id'], founder_token, {})
                check(db.scalar('SELECT COUNT(*) FROM crm_field_grants WHERE employee_id=' + quote(coverage)) == 0,
                      'the next name-coverage case starts without fixture grants')
            code, _ = request(base, 'PUT', '/api/v1/crm/grants', founder_token, {
                'employeeId': coverage, 'customerId': studio, 'category': 'customer_task',
                'action': 'read', 'expiresAt': iso(t30)})
            check(code == 400 and db.scalar(
                "SELECT COUNT(*) FROM crm_field_grants WHERE employee_id=" + quote(coverage)) == 0,
                'a dependent grant without a covering name is refused and not stored')
            code, selected_name = request(base, 'PUT', '/api/v1/crm/grants', founder_token, {
                'employeeId': coverage, 'customerId': studio, 'category': 'profile',
                'fieldKey': 'name', 'action': 'read', 'effectiveFrom': iso(from_now),
                'expiresAt': iso(t30)})
            check(code == 200, 'a selected-customer finite name grant can be created')
            code, _ = request(base, 'PUT', '/api/v1/crm/grants', founder_token, {
                'employeeId': coverage, 'category': 'contact', 'action': 'read',
                'effectiveFrom': iso(from_now), 'expiresAt': iso(t30)})
            check(code == 400, 'a selected name grant cannot cover a company-wide dependent grant')
            _, coverage_grants = request(base, 'GET', '/api/v1/crm/grants?employeeId=' + coverage, founder_token)
            check(db.scalar("SELECT COUNT(*) FROM crm_field_grants WHERE employee_id=" + quote(coverage) +
                            " AND category='contact'") == 0,
                  'the scope-mismatched contact grant leaves no row')
            code, _ = request(base, 'DELETE', '/api/v1/crm/grants/' + selected_name['id'],
                              founder_token, {})
            check(code == 200, 'the setup name grant can be revoked')
            code, _ = request(base, 'PUT', '/api/v1/crm/grants', founder_token, {'grants': [
                {'employeeId': coverage, 'customerId': studio, 'category': 'profile',
                 'fieldKey': 'name', 'action': 'read', 'effectiveFrom': iso(from_now),
                 'expiresAt': iso(t7)},
                {'employeeId': coverage, 'customerId': studio, 'category': 'customer_task',
                 'action': 'read', 'effectiveFrom': iso(from_now), 'expiresAt': iso(t30)},
            ]})
            check(code == 400 and db.scalar(
                "SELECT COUNT(*) FROM crm_field_grants WHERE employee_id=" + quote(coverage)) == 0,
                'an under-covered batch rolls back both its name and dependent grants')
            code, successful_batch = request(base, 'PUT', '/api/v1/crm/grants', founder_token, {'grants': [
                {'employeeId': coverage, 'customerId': studio, 'category': 'profile',
                 'fieldKey': 'name', 'action': 'read', 'effectiveFrom': iso(from_now),
                 'expiresAt': iso(t30)},
                {'employeeId': coverage, 'customerId': studio, 'category': 'customer_task',
                 'action': 'read', 'effectiveFrom': iso(from_now), 'expiresAt': iso(t30)},
            ]})
            check(code == 200 and len(successful_batch.get('items', [])) == 2
                  and all(instant(item.get('expiresAt')) == t30
                          for item in successful_batch.get('items', [])),
                  'a covering name and dependent batch commits both with the same expiry')
            code, _ = request(base, 'PUT', '/api/v1/crm/grants', founder_token, {
                'employeeId': coverage, 'customerId': studio, 'category': 'contact',
                'action': 'read', 'effectiveFrom': iso(from_now)})
            check(code == 400, 'a finite name grant cannot cover a long-term dependent')
            for item in successful_batch['items']:
                request(base, 'DELETE', '/api/v1/crm/grants/' + item['id'], founder_token, {})
            code, all_name = request(base, 'PUT', '/api/v1/crm/grants', founder_token, {
                'employeeId': coverage, 'category': 'profile', 'fieldKey': 'name',
                'action': 'read', 'effectiveFrom': iso(from_now), 'expiresAt': iso(t7)})
            check(code == 200 and all_name.get('id'), 'a seven-day company-wide name grant is created')
            code, future_name = request(base, 'PUT', '/api/v1/crm/grants', founder_token, {
                'employeeId': coverage, 'customerId': studio, 'category': 'profile',
                'fieldKey': 'name', 'action': 'read', 'effectiveFrom': iso(t10),
                'expiresAt': iso(t30)})
            check(code == 200, 'a future selected name interval can be added')
            code, _ = request(base, 'PUT', '/api/v1/crm/grants', founder_token, {
                'employeeId': coverage, 'customerId': studio, 'category': 'contact',
                'action': 'read', 'effectiveFrom': iso(from_now), 'expiresAt': iso(t30)})
            check(code == 400, 'a gap between company-wide and selected name intervals is refused')
            code, _ = request(base, 'PUT', '/api/v1/crm/grants', founder_token, {
                'employeeId': coverage, 'category': 'profile', 'fieldKey': 'name',
                'action': 'read', 'effectiveFrom': iso(from_now), 'expiresAt': iso(t30)})
            code, contact_after_union = request(base, 'PUT', '/api/v1/crm/grants', founder_token, {
                'employeeId': coverage, 'customerId': studio, 'category': 'contact',
                'action': 'read', 'effectiveFrom': iso(from_now), 'expiresAt': iso(t30)})
            check(code == 200 and contact_after_union.get('id'),
                  'continuous union of company-wide and selected name intervals covers a dependent')
            code, _ = request(base, 'DELETE', '/api/v1/crm/grants/' + future_name['id'],
                              founder_token, {})
            active_path = f'/api/v1/crm/grants?employeeId={coverage}&customerId={studio}&activeOnly=true'
            code, current_grants = request(base, 'GET', active_path, founder_token)
            check(code == 200 and any(row['id'] == contact_after_union['id'] and row['active'] is True
                                      for row in current_grants.get('items', [])),
                  'a remaining applicable name grant keeps the dependent active')
            code, _ = request(base, 'DELETE', '/api/v1/crm/grants/' + all_name['id'],
                              founder_token, {})
            check(code == 200, 'both covering name intervals can be revoked')
            code, current_grants = request(base, 'GET', active_path, founder_token)
            check(code == 200 and not current_grants.get('items'),
                  'current grants hide the dependent once all name coverage is revoked')
            code, all_grants = request(base, 'GET', f'/api/v1/crm/grants?employeeId={coverage}', founder_token)
            check(code == 200 and any(row['id'] == contact_after_union['id'] and row['active'] is False
                                      for row in all_grants.get('items', [])),
                  'management still lists the uncovered dependent as inactive')
            _, after_revoke = request(base, 'GET', '/api/v1/crm/summary', login(base, '13800000006')[1])
            check(after_revoke.get('entryVisible') is False
                  and any(item['category'] == 'contact' for item in after_revoke.get('grants', []))
                  and db.scalar("SELECT COUNT(*) FROM crm_field_grants WHERE employee_id=" +
                                quote(coverage) + " AND category='contact'") == 1,
                  'revoking the name immediately disables the remaining dependent authority')
            code, _ = request(base, 'GET', f'/api/v1/crm/customers/{studio}',
                              login(base, '13800000006')[1])
            check(code == 404, 'the revoked employee cannot open the dependent customer detail')

            # Founder view and the Linzhou/Qinghe minimum-authority acceptance sample.
            for customer_id, expected in ((linzhou, {'name': '林舟', 'kind': 'personal'}),
                                          (studio, {'name': '青禾文创', 'kind': 'company'})):
                code, detail = request(base, 'GET', f'/api/v1/crm/customers/{customer_id}', founder_token)
                check(code == 200 and all(detail.get(k) == v for k, v in expected.items()),
                      'founder sees ' + expected['name'] + ' with its business fields')
                check('serviceNeed' not in detail and 'updatedAt' not in detail,
                      'founder view of ' + expected['name'] + ' omits retired/update metadata')
            _, founder_studio = request(base, 'GET', f'/api/v1/crm/customers/{studio}', founder_token)
            check(founder_studio.get('taskReadable') is True and len(founder_studio.get('tasks', [])) == 1
                  and founder_studio.get('followUpReadable') is True
                  and len(founder_studio.get('followUps', [])) == 5
                  and len(request(base, 'GET', f'/api/v1/crm/customers/{studio}/follow-ups?limit=5&offset=0', founder_token)[1]['items']) == 5,
                  'founder sees Qinghe task preview and follow-up context')
            _, founder_linzhou = request(base, 'GET', f'/api/v1/crm/customers/{linzhou}', founder_token)
            check(founder_linzhou.get('name') == '林舟' and founder_linzhou.get('kind') == 'personal'
                  and 'serviceNeed' not in founder_linzhou,
                  'founder sees Linzhou without retired service need')

        report = {
            'updated': dt.datetime.now(dt.timezone.utc).isoformat(),
            'change': 'refine-crm-workspace',
            'checks': [{'check': label, 'pass': ok} for ok, label in checks],
            'result': 'PASS',
        }
        OUTPUT.parent.mkdir(parents=True, exist_ok=True)
        OUTPUT.write_text(json.dumps(report, ensure_ascii=False, indent=2) + '\n')
        print(f'{len(checks)} refine-crm-workspace backend checks passed', flush=True)
        return 0
    except Exception as error:
        report = {
            'updated': dt.datetime.now(dt.timezone.utc).isoformat(),
            'change': 'refine-crm-workspace',
            'checks': [{'check': label, 'pass': ok} for ok, label in checks],
            'result': 'FAIL',
            'failure': str(error),
        }
        OUTPUT.parent.mkdir(parents=True, exist_ok=True)
        OUTPUT.write_text(json.dumps(report, ensure_ascii=False, indent=2) + '\n')
        print('FAIL: ' + str(error), flush=True)
        return 1
    finally:
        admin.server_side(f'DROP DATABASE IF EXISTS `{name}`')
        admin.server_side(f'DROP DATABASE IF EXISTS `{normal_name}`')


if __name__ == '__main__':
    raise SystemExit(main())
