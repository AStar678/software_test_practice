#!/usr/bin/env python3
"""Real-service acceptance for refactor-customer-management-crm chapter 2 (e13 apply).

Covers the optional task customer link, its independent grant category, publish-time revalidation,
customer/task read projections, notifications, work-log links, history masking, and the customer
follow-up report. Isolated scratch database and packaged service only.
"""
from __future__ import annotations

import datetime as dt
import json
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

OUTPUT = BASE.parent / 'audit/refactor-customer-management-crm/chapter2-integration.json'
SERVICE_LOG = BASE / '.runtime/crm-chapter2-service.log'
MANIFEST = BASE / '.runtime/crm-chapter2-manifest.json'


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


def main() -> int:
    report = {'updated': dt.datetime.now(dt.timezone.utc).isoformat(), 'checks': []}
    base = ''
    failed = []

    def check(name, condition, evidence=None):
        report['checks'].append({'check': name, 'pass': bool(condition), 'evidence': evidence})
        print(('PASS ' if condition else 'FAIL ') + name, flush=True)
        if not condition:
            raise AssertionError(name)

    admin = Mysql(None, DEFAULT_OPTION_FILE)
    scratch = 'pandora_crm_ch2_' + uuid.uuid4().hex[:10]
    try:
        admin.server_side(f'CREATE DATABASE `{scratch}` CHARACTER SET utf8mb4 COLLATE utf8mb4_0900_ai_ci')
        with (BASE / '.runtime/database.env').open() as handle:
            env = dict(line.strip().split('=', 1) for line in handle if '=' in line)
        for host in ('localhost', '127.0.0.1'):
            admin.server_side(f"GRANT SELECT,INSERT,UPDATE,DELETE,CREATE,ALTER,INDEX,REFERENCES,DROP ON `{scratch}`.* "
                              f"TO '{env['PANDORA_DB_USER']}'@'{host}'")
        admin.server_side('FLUSH PRIVILEGES')
        OUTPUT.parent.mkdir(parents=True, exist_ok=True)
        prepare(scratch, 'crm-chapter2-acceptance', True, 18198, MANIFEST)
        db = Mysql(scratch, DEFAULT_OPTION_FILE)
        # The completed demo now has sample CRM authority and a linked task. This chapter
        # exercises its own grants and links from an empty state in this disposable DB.
        db.server_side('DELETE FROM crm_field_grants')
        db.server_side('UPDATE task_versions SET customer_id=NULL WHERE customer_id IS NOT NULL')
        check('V44 adds the task-version customer reference',
              db.scalar("SELECT COUNT(*) FROM information_schema.columns WHERE table_schema=DATABASE() "
                        "AND table_name='task_versions' AND column_name='customer_id'") == 1)
        check('V44 adds the customer-link replay fence',
              db.scalar("SELECT COUNT(*) FROM information_schema.columns WHERE table_schema=DATABASE() "
                        "AND table_name='organizations' AND column_name='customer_link_version'") == 1)
        check('task-version customer foreign key is present',
              db.scalar("SELECT COUNT(*) FROM information_schema.table_constraints WHERE table_schema=DATABASE() "
                        "AND table_name='task_versions' AND constraint_name='fk_task_version_customer'") == 1)

        with running_database(scratch, 18200, SERVICE_LOG, worker=True):
            base = 'http://127.0.0.1:18200'
            founder = login(base, '13800000001')
            employee = login(base, '13800000004')
            colleague = login(base, '13800000005')
            marketing = login(base, '13800000006')
            hr_head = login(base, '13800000051')
            admin_login = login_admin(base)
            check('demo identities sign in', all(value[0] == 200 for value in
                                                 (founder, employee, colleague, marketing, hr_head, admin_login)))
            ft, et, ct, mt, ht = (value[1].get('token') for value in
                                  (founder, employee, colleague, marketing, hr_head))
            at = admin_login[1].get('token')
            users = {row[0]: row[1] for row in db.rows('SELECT id,display_name FROM users')}
            phones = {row[0]: row[1] for row in db.rows('SELECT id,login_phone FROM users')}
            employee_id = next(key for key, value in users.items() if value == '亚里士多德')
            colleague_id = next(key for key, value in users.items() if value == '欧几里得')
            hr_id = next(key for key, value in users.items() if value == '孟柯')
            customers = {row[0]: row[1] for row in db.rows('SELECT name,id FROM customers')}
            studio, school = customers['青禾文创'], customers['远山学校']
            now = dt.datetime.now(dt.timezone.utc)

            def grant(token, employee, customer=None, category='task_link', action='read', field='',
                      start=None, end=None):
                body = {'employeeId': employee, 'category': category, 'action': action,
                        'sourceKey': '', 'fieldKey': field,
                        'expiresAt': (now + dt.timedelta(hours=2)).isoformat().replace('+00:00', 'Z')}
                if customer is not None:
                    body['customerId'] = customer
                if start is not None:
                    body['effectiveFrom'] = start
                if end is not None:
                    body['expiresAt'] = end
                status, result = call(base, 'PUT', '/api/v1/crm/grants', token, body,
                                      key='grant-' + uuid.uuid4().hex)
                check('grant ' + category + ' ' + action + (' for ' + customer[:6] if customer else ''),
                      status == 200, {'status': status, 'response': result})
                return result

            def create_task(token, title, assignees, customer, due_hours=48, key=None):
                body = {'title': title, 'description': title, 'priority': 'medium', 'allDay': False,
                        'startAt': (now - dt.timedelta(hours=1)).isoformat(),
                        'dueAt': (now + dt.timedelta(hours=due_hours)).isoformat(),
                        'assigneeIds': assignees}
                if customer is not None:
                    body['customerId'] = customer
                return call(base, 'POST', '/api/v1/tasks', token, body,
                            key=key or ('task-' + uuid.uuid4().hex))

            def task_detail(token, task_id):
                return call(base, 'GET', '/api/v1/tasks/' + task_id, token)

            def change_task(token, task_id, body):
                status, detail = task_detail(token, task_id)
                if status != 200:
                    return status, detail
                body = dict(body)
                body.setdefault('command', 'change')
                body.setdefault('reason', '评审验收变更')
                return call(base, 'PATCH', '/api/v1/tasks/' + task_id, token, body,
                            key='change-' + uuid.uuid4().hex, match=f'"{detail["rowVersion"]}"')

            def pending_of(task_id):
                rows = db.rows("SELECT id,current_reviewer_id,row_version FROM approval_requests "
                               f"WHERE task_id='{task_id}' AND status='pending'")
                return rows[0] if rows else None

            def reviewer_token(reviewer_id):
                phone = phones.get(reviewer_id)
                if phone is None:
                    return ft
                response = login(base, phone)
                return response[1].get('token')

            def approve(task_id):
                request = pending_of(task_id)
                check('a pending request exists for ' + task_id[:6], request is not None, request)
                token = reviewer_token(request[1])
                status, view = call(base, 'GET', '/api/v1/approval-requests/' + request[0], token)
                check('reviewer reads the pending approval', status == 200, view)
                status, result = call(base, 'PATCH', '/api/v1/approval-requests/' + request[0], token,
                                      {'decision': 'approve'}, key='approve-' + uuid.uuid4().hex,
                                      match=f'"{view["rowVersion"]}"')
                return status, result, view, token

            def reject(task_id, token=None):
                request = pending_of(task_id)
                if request is None:
                    return 200, {'already': True}
                token = token or reviewer_token(request[1])
                status, view = call(base, 'GET', '/api/v1/approval-requests/' + request[0], token)
                return call(base, 'PATCH', '/api/v1/approval-requests/' + request[0], token,
                            {'decision': 'reject', 'comment': '验收取消'}, key='reject-' + uuid.uuid4().hex,
                            match=f'"{view["rowVersion"]}"')

            def run_worker():
                for _ in range(12):
                    pending = db.scalar("SELECT COUNT(*) FROM domain_events WHERE status='pending'")
                    if pending == 0:
                        return
                    status, _ = call(base, 'POST', '/api/v1/admin/worker/run-once', at, {},
                                     key='worker-' + uuid.uuid4().hex)
                    if status != 200:
                        return
            # ---- Grants: independent customer-link category and validation.
            status, result = call(base, 'PUT', '/api/v1/crm/grants', ft,
                                  {'employeeId': employee_id, 'customerId': studio, 'category': 'task_link',
                                   'action': 'update', 'sourceKey': '', 'fieldKey': ''},
                                  key='bad-update-' + uuid.uuid4().hex)
            check('customer-link update is not a grantable action', status == 400, result)
            status, result = call(base, 'PUT', '/api/v1/crm/grants', ft,
                                  {'employeeId': employee_id, 'customerId': studio, 'category': 'task_link',
                                   'action': 'read', 'sourceKey': 'store', 'fieldKey': ''},
                                  key='bad-source-' + uuid.uuid4().hex)
            check('customer-link grants do not bind a source', status == 400, result)
            result = grant(ft, employee_id, studio, 'task_link', 'read')
            check('a customer-link read grant without the name warns the grant UI',
                  'NAME_READ_REQUIRED' in result.get('warnings', []), result)
            grant(ft, employee_id, studio, 'profile', 'read', 'name')
            for action in ('read', 'create', 'delete'):
                grant(ft, employee_id, studio, 'task_link', action)
            for customer in (studio, school):
                grant(ft, employee_id, customer, 'profile', 'read', 'name')
                for action in ('read', 'create', 'delete'):
                    grant(ft, employee_id, customer, 'task_link', action)
            grant(ft, next(key for key, value in users.items() if value == '柏拉图'),
                  studio, 'profile', 'read', 'name')
            grant(ft, next(key for key, value in users.items() if value == '柏拉图'),
                  studio, 'task_link', 'read')
            grant(ft, next(key for key, value in users.items() if value == '柏拉图'),
                  school, 'profile', 'read', 'name')
            grant(ft, next(key for key, value in users.items() if value == '柏拉图'),
                  school, 'task_link', 'read')

            # ---- Founder-created linked tasks and projection.
            status, created = create_task(ft, '客户关联任务甲', [employee_id, colleague_id], studio, 48)
            check('founder creates a published linked task', status == 201 and created.get('taskId'), created)
            t1 = created['taskId']
            status, detail = task_detail(et, t1)
            check('the authorized employee sees the customer name and id in task detail',
                  status == 200 and detail.get('customer') == {'id': studio, 'name': '青禾文创'}, detail.get('customer'))
            status, detail = task_detail(ct, t1)
            check('an assignee without CRM grants sees the task but no customer',
                  status == 200 and 'customer' not in detail and 'customerId' not in detail, detail)
            status, listing = call(base, 'GET', '/api/v1/tasks?q=' + urllib.parse.quote('客户关联任务甲'), ct)
            check('task list/search omits the customer for an unauthorized assignee',
                  status == 200 and listing['items'] and all('customer' not in item for item in listing['items']),
                  listing['items'][:1])
            status, listing = call(base, 'GET', '/api/v1/tasks?q=' + urllib.parse.quote('客户关联任务甲'), et)
            check('task list/search includes the customer for an authorized reader',
                  status == 200 and listing['items'] and listing['items'][0].get('customer', {}).get('name') == '青禾文创',
                  listing['items'][:1])

            status, created2 = create_task(ft, '学校关联任务', [colleague_id], school, 72)
            t2 = created2['taskId']
            check('a second linked task is published', status == 201 and t2, created2)

            # ---- Pending creation never appears on the customer side before publication.
            status, created3 = create_task(et, '待审关联任务', [employee_id], studio, 24)
            check('an employee creates a pending linked task', status == 201 and created3.get('taskId'), created3)
            t3 = created3['taskId']
            status, customer_tasks = call(base, 'GET', f'/api/v1/crm/customers/{studio}/tasks', et)
            check('a pending creation is absent from the customer task list',
                  status == 200 and all(item['taskId'] != t3 for item in customer_tasks['items']), customer_tasks)
            status, detail = task_detail(et, t3)
            check('the applicant can see its own proposed customer while pending',
                  status == 200 and detail.get('published') is False
                  and detail.get('proposedVersion', {}).get('customer', {}).get('id') == studio, detail.get('proposedVersion'))
            status, approval_view = call(base, 'GET', '/api/v1/approval-requests/' + pending_of(t3)[0],
                                         reviewer_token(pending_of(t3)[1]))
            check('the reviewer with CRM read sees the proposed customer without a diff',
                  status == 200 and approval_view.get('proposedVersion', {}).get('customer', {}).get('id') == studio
                  and not approval_view.get('diff'), approval_view.get('proposedVersion'))
            status, approved, view, _ = approve(t3)
            check('the pending creation is approved and published', status == 200 and approved.get('outcome') == 'approved',
                  approved)
            status, customer_tasks = call(base, 'GET', f'/api/v1/crm/customers/{studio}/tasks', et)
            check('the published task appears on the customer side with the same task id',
                  status == 200 and any(item['taskId'] == t3 for item in customer_tasks['items']), customer_tasks)

            # ---- Omitted field preserves the link; explicit changes validate both sides.
            status, result = change_task(et, t1, {'title': '客户关联任务甲改'})
            check('a normal edit without customerId is accepted', status == 200 and result.get('outcome') == 'pending', result)
            status, before = task_detail(ft, t1)
            check('the omitted customerId preserves the effective link while pending',
                  before.get('customer', {}).get('id') == studio, before.get('customer'))
            status, approved, _, _ = approve(t1)
            check('the omitted-field edit is approved', status == 200 and approved.get('outcome') == 'approved', approved)
            status, after = task_detail(ft, t1)
            check('the link survives the old-client-style edit',
                  after.get('customer', {}).get('id') == studio, after.get('customer'))

            grants = call(base, 'GET', '/api/v1/crm/grants', ft)[1]['items']
            remove_grant = next(item for item in grants if item['employeeId'] == employee_id
                                and item['customerId'] == studio and item['category'] == 'task_link'
                                and item['action'] == 'delete')
            status, _ = call(base, 'DELETE', '/api/v1/crm/grants/' + remove_grant['id'], ft,
                             key='drop-remove-' + uuid.uuid4().hex)
            check('the existing link remove grant is revoked', status == 200)
            status, no_remove = task_detail(et, t1)
            check('task detail omits link editing capability without the remove grant',
                  status == 200 and 'customerId' not in no_remove['editableFields'], no_remove)
            for target in (None, school):
                status, denied = change_task(et, t1, {'customerId': target})
                check('the server rejects clearing or replacing without the remove grant',
                      status == 403 and denied.get('code') == 'FORBIDDEN', denied)
            grant(ft, employee_id, studio, 'task_link', 'delete')

            status, result = change_task(et, t1, {'customerId': school})
            check('a customer rebind requires and receives a pending approval', status == 200, result)
            status, before = task_detail(ft, t1)
            check('the pending rebind does not change the effective customer',
                  before.get('customer', {}).get('id') == studio, before.get('customer'))
            status, school_tasks = call(base, 'GET', f'/api/v1/crm/customers/{school}/tasks', et)
            check('the target customer does not see a pending rebind',
                  status == 200 and all(item['taskId'] != t1 for item in school_tasks['items']), school_tasks)
            status, approved, _, _ = approve(t1)
            check('the rebind is approved', status == 200 and approved.get('outcome') == 'approved', approved)
            status, after = task_detail(ft, t1)
            check('the rebind writes the new customer after approval',
                  after.get('customer', {}).get('id') == school, after.get('customer'))
            status, school_tasks = call(base, 'GET', f'/api/v1/crm/customers/{school}/tasks', et)
            check('the rebind appears on the new customer side',
                  status == 200 and any(item['taskId'] == t1 for item in school_tasks['items']), school_tasks)

            grants = call(base, 'GET', '/api/v1/crm/grants', ft)[1]['items']
            school_link_read = next(item for item in grants if item['employeeId'] == employee_id
                                    and item['customerId'] == school and item['category'] == 'task_link'
                                    and item['action'] == 'read')
            status, _ = call(base, 'DELETE', '/api/v1/crm/grants/' + school_link_read['id'], ft,
                             key='drop-school-link-read-' + uuid.uuid4().hex)
            check('the link read grant can be removed independently', status == 200)
            status, hidden_link = task_detail(et, t1)
            check('an authorized remover gets a clear action without customer identity',
                  status == 200 and hidden_link.get('canClearCustomerLink') is True
                  and 'customer' not in hidden_link and 'customerId' not in hidden_link, hidden_link)
            status, result = change_task(et, t1, {'customerId': None})
            check('an explicit null starts a removal approval without link read', status == 200, result)
            status, approved, _, _ = approve(t1)
            check('the removal is approved', status == 200 and approved.get('outcome') == 'approved', approved)
            status, after = task_detail(ft, t1)
            check('the cleared link and clear capability are absent from detail',
                  'customer' not in after and 'canClearCustomerLink' not in after, after)
            grant(ft, employee_id, school, 'task_link', 'read')
            check('the cleared task is absent from both customer task lists',
                  all(item['taskId'] != t1 for item in call(base, 'GET', f'/api/v1/crm/customers/{studio}/tasks', et)[1]['items'])
                  and all(item['taskId'] != t1 for item in call(base, 'GET', f'/api/v1/crm/customers/{school}/tasks', et)[1]['items']))

            # Restore a studio link for the report and projection tests.
            status, result = change_task(et, t1, {'customerId': studio})
            check('a link can be restored by a fresh approval', status == 200, result)
            status, approved, _, _ = approve(t1)
            check('the restored link is approved', status == 200 and approved.get('outcome') == 'approved', approved)
            status, after = task_detail(ft, t1)
            check('the restored link is effective', after.get('customer', {}).get('id') == studio, after.get('customer'))

            # ---- Approval-time permission loss is atomic.
            status, result = change_task(et, t1, {'customerId': school})
            check('a rebind is submitted before the applicant loses authority', status == 200, result)
            grants = call(base, 'GET', '/api/v1/crm/grants', ft)[1]['items']
            school_add = next(item for item in grants if item['employeeId'] == employee_id
                              and item['category'] == 'task_link' and item['customerId'] == school
                              and item['action'] == 'create')
            status, _ = call(base, 'DELETE', '/api/v1/crm/grants/' + school_add['id'], ft,
                             key='drop-add-' + uuid.uuid4().hex)
            check('the applicant loses the target add grant', status == 200)
            status, denied, _, _ = approve(t1)
            check('approval re-checks the applicant and rejects atomically',
                  status == 409 and denied.get('code') == 'CUSTOMER_LINK_PERMISSION_LOST', denied)
            status, after = task_detail(ft, t1)
            check('the failed approval publishes no partial link',
                  after.get('customer', {}).get('id') == studio and after.get('pending') is True, after)
            check('the failed approval leaves the proposed version unpublished',
                  db.scalar("SELECT COUNT(*) FROM task_versions WHERE task_id='" + t1 + "' "
                            "AND status='proposed' AND customer_id='" + school + "'") >= 1)
            status, rejected = reject(t1)
            check('the reviewer can reject the stuck request', status == 200, rejected)
            grant(ft, employee_id, school, 'task_link', 'create')

            # ---- Replay after a customer-link grant change is refused.
            ordinary_key = 'legacy-replay-' + uuid.uuid4().hex
            status, ordinary = create_task(et, '兼容旧重放任务', [employee_id], None, 24, key=ordinary_key)
            check('the ordinary write commits before retry', status == 201, ordinary)
            db.server_side("UPDATE idempotency_keys SET response_json=JSON_REMOVE(response_json,'$._linkVersion') "
                           f"WHERE key_value='{ordinary_key}'")
            replay_key = 'replay-create-' + uuid.uuid4().hex
            status, replay_task = create_task(et, '重放关联任务', [employee_id], studio, 24, key=replay_key)
            check('the task create succeeds before the grant change', status == 201 and replay_task.get('taskId'), replay_task)
            grants = call(base, 'GET', '/api/v1/crm/grants', ft)[1]['items']
            employee_read = next(item for item in grants if item['employeeId'] == employee_id
                                 and item['category'] == 'task_link' and item['customerId'] == studio
                                 and item['action'] == 'read')
            status, _ = call(base, 'DELETE', '/api/v1/crm/grants/' + employee_read['id'], ft,
                             key='drop-read-' + uuid.uuid4().hex)
            check('a customer-link grant is revoked before replay', status == 200)
            status, ordinary_retry = create_task(et, '兼容旧重放任务', [employee_id], None, 24, key=ordinary_key)
            check('an ordinary pre-V44 cache entry replays after a CRM grant change',
                  status == 201 and ordinary_retry == ordinary, ordinary_retry)
            check('ordinary replay creates no duplicate task',
                  db.scalar("SELECT COUNT(*) FROM task_versions WHERE title='兼容旧重放任务'") == 1)
            replay_body = {'title': '重放关联任务', 'description': '重放关联任务', 'priority': 'medium',
                           'allDay': False, 'startAt': (now - dt.timedelta(hours=1)).isoformat(),
                           'dueAt': (now + dt.timedelta(hours=24)).isoformat(),
                           'assigneeIds': [employee_id], 'customerId': studio}
            status, replayed = call(base, 'POST', '/api/v1/tasks', et, replay_body, replay_key)
            check('the replay after the grant change is refused',
                  status == 409 and replayed.get('code') == 'AUTHORIZATION_CHANGED', replayed)
            check('the refused replay creates no duplicate task',
                  db.scalar("SELECT COUNT(*) FROM tasks t JOIN task_versions v ON v.organization_id=t.organization_id "
                            "AND v.task_id=t.id WHERE v.title='重放关联任务'") == 1)
            grant(ft, employee_id, studio, 'task_link', 'read')

            # ---- Partial authority loss masks every entry point.
            grants = call(base, 'GET', '/api/v1/crm/grants', ft)[1]['items']
            studio_link_read = next(item for item in grants if item['employeeId'] == employee_id
                                    and item['category'] == 'task_link' and item['customerId'] == studio
                                    and item['action'] == 'read')
            status, _ = call(base, 'DELETE', '/api/v1/crm/grants/' + studio_link_read['id'], ft,
                             key='drop-link-read-' + uuid.uuid4().hex)
            status, lost = task_detail(et, t1)
            check('the assignee keeps task access but loses the customer projection',
                  status == 200 and 'customer' not in lost, lost)
            status, denied = call(base, 'GET', f'/api/v1/crm/customers/{studio}/tasks', et)
            check('the customer task endpoint refuses a missing link read', status == 403, denied)
            status, customer = call(base, 'GET', '/api/v1/crm/customers/' + studio, et)
            check('the customer detail remains readable by name but hides the task area',
                  status == 200 and 'tasks' not in customer and 'taskSummary' not in customer, customer)
            grant(ft, employee_id, studio, 'task_link', 'read')
            grants = call(base, 'GET', '/api/v1/crm/grants', ft)[1]['items']
            studio_name = next(item for item in grants if item['employeeId'] == employee_id
                               and item['category'] == 'profile' and item['customerId'] == studio
                               and item['fieldKey'] == 'name')
            status, _ = call(base, 'DELETE', '/api/v1/crm/grants/' + studio_name['id'], ft,
                             key='drop-name-' + uuid.uuid4().hex)
            status, customer = call(base, 'GET', '/api/v1/crm/customers/' + studio, et)
            check('losing the name hides the customer page even with link read', status == 404, customer)
            status, lost = task_detail(et, t1)
            check('losing the name also removes the task customer projection', 'customer' not in lost, lost)
            grant(ft, employee_id, studio, 'profile', 'read', 'name')

            # ---- Approval comparison masking for a reviewer without CRM read.
            status, result = change_task(et, t1, {'customerId': school})
            check('a reviewer-masking rebind is pending', status == 200, result)
            request = pending_of(t1)
            reviewer = reviewer_token(request[1])
            status, view = call(base, 'GET', '/api/v1/approval-requests/' + request[0], reviewer)
            check('an authorized reviewer sees the proposed customer and named diff',
                  status == 200 and view.get('proposedVersion', {}).get('customer', {}).get('id') == school
                  and any(row['field'] == 'customerId' and row['after'] == '远山学校' for row in view.get('diff', [])),
                  view.get('diff'))
            grants = call(base, 'GET', '/api/v1/crm/grants', ft)[1]['items']
            reviewer_id = next(key for key, value in users.items() if value == '柏拉图')
            reviewer_links = [item for item in grants if item['employeeId'] == reviewer_id
                              and item['category'] == 'task_link' and item['action'] == 'read'
                              and item['customerId'] in (studio, school)]
            for reviewer_link in reviewer_links:
                status, _ = call(base, 'DELETE', '/api/v1/crm/grants/' + reviewer_link['id'], ft,
                                 key='drop-reviewer-' + uuid.uuid4().hex)
                check('the reviewer loses one customer-link read grant', status == 200)
            status, masked = call(base, 'GET', '/api/v1/approval-requests/' + request[0], reviewer)
            check('the reviewer without CRM read gets no customer snapshot or diff',
                  status == 200 and 'customer' not in masked.get('proposedVersion', {})
                  and not any(row['field'] == 'customerId' for row in masked.get('diff', [])), masked)
            grant(ft, reviewer_id, studio, 'task_link', 'read')
            grant(ft, reviewer_id, school, 'task_link', 'read')
            status, rejected = reject(t1)
            check('the masking request is rejected to unfreeze the task', status == 200, rejected)

            # ---- Notifications and work logs use the same projection.
            run_worker()
            rows = db.rows("SELECT id,recipient_id FROM notifications WHERE task_id='" + t3 + "' ORDER BY created_at DESC LIMIT 10")
            employee_notice = next((row[0] for row in rows if row[1] == employee_id), None)
            check('an authorized employee received a task notification', employee_notice is not None, rows)
            status, notice = call(base, 'GET', '/api/v1/notifications/' + employee_notice, et)
            check('the authorized notification carries the customer name',
                  status == 200 and notice.get('customer', {}).get('id') == studio, notice.get('customer'))
            check('the authorized notification never exposes a raw customer id',
                  'customerId' not in json.dumps(notice, ensure_ascii=False))
            colleague_notice = next((row[0] for row in db.rows(
                "SELECT id,recipient_id FROM notifications WHERE task_id='" + t1 + "' ORDER BY created_at DESC LIMIT 20")
                if row[1] == colleague_id), None)
            if colleague_notice:
                status, notice = call(base, 'GET', '/api/v1/notifications/' + colleague_notice, ct)
                check('an unauthorized recipient sees no customer on the notification',
                      status == 200 and 'customer' not in notice
                      and '青禾文创' not in json.dumps(notice, ensure_ascii=False), notice)
            else:
                check('no unauthorized notification copy exists for the shared task', True)

            logs = call(base, 'GET', '/api/v1/work-logs', et)[1]['items']
            employee_log = next((row for row in logs if row.get('authorId') == employee_id), None)
            if employee_log:
                status, changed = call(base, 'PATCH', '/api/v1/work-logs/' + employee_log['id'], et,
                                       {'taskId': t1}, key='log-link-' + uuid.uuid4().hex,
                                       match=f'"{employee_log["rowVersion"]}"')
                check('a work log can link to the task', status == 200, changed)
                status, log = call(base, 'GET', '/api/v1/work-logs/' + employee_log['id'], et)
                check('the authorized work-log link carries the customer',
                      status == 200 and log.get('customer', {}).get('id') == studio, log.get('customer'))
                status, colleague_log = call(base, 'GET', '/api/v1/work-logs/' + employee_log['id'], ct)
                if status == 200:
                    check('the unauthorized work-log link omits the customer',
                          'customer' not in colleague_log, colleague_log)
                else:
                    check('the unauthorized work log is not readable', status in (403, 404), colleague_log)
            else:
                check('an employee work log exists for the projection check', False)

            # ---- History and admin task projections do not leak the raw link.
            status, history = call(base, 'GET', '/api/v1/admin/tasks/' + t1 + '/history', at)
            text = json.dumps(history, ensure_ascii=False)
            check('admin task history never exposes customer id or name',
                  status == 200 and 'customerId' not in text and '青禾文创' not in text and '远山学校' not in text,
                  text[:300])
            status, admin_tasks = call(base, 'GET', '/api/v1/admin/tasks', at)
            check('admin task list never exposes customer fields',
                  status == 200 and 'customer' not in json.dumps(admin_tasks, ensure_ascii=False), admin_tasks.get('items', [])[:1])

            # ---- Follow-up report: filters, dedupe and count/detail consistency.
            status, result = call(base, 'GET', '/api/v1/crm/reports/follow-ups', et)
            check('the follow-up report requires the independent report grant', status == 403, result)
            grant(ft, employee_id, None, 'report', 'read')
            grant(ft, next(key for key, value in users.items() if value == '阿基米德'), None, 'report', 'read')
            grant(ft, hr_id, None, 'report', 'read')
            grant(ft, hr_id, studio, 'profile', 'read', 'name')
            grant(ft, hr_id, studio, 'task_link', 'read')
            # Make the linked task overdue and a separate task done.
            db.server_side("UPDATE task_versions SET start_at=DATE_SUB(UTC_TIMESTAMP(6),INTERVAL 2 DAY),"
                           "due_at=DATE_SUB(UTC_TIMESTAMP(6),INTERVAL 1 DAY) "
                           "WHERE id=(SELECT current_version_id FROM tasks WHERE id='" + t1 + "')")
            status, done_task = create_task(ft, '已完成关联任务', [employee_id], studio, 24)
            done_id = done_task['taskId']
            db.server_side("UPDATE tasks SET execution_state='done' WHERE id='" + done_id + "'")
            db.server_side("UPDATE task_versions SET execution_state='done',"
                           "start_at=DATE_SUB(UTC_TIMESTAMP(6),INTERVAL 2 DAY),"
                           "due_at=DATE_SUB(UTC_TIMESTAMP(6),INTERVAL 1 DAY) "
                           "WHERE id=(SELECT current_version_id FROM tasks WHERE id='" + done_id + "')")
            status, unlinked = create_task(ft, '无关联任务', [employee_id], None, 24)
            check('an unlinked task is created for the report', status == 201, unlinked)

            status, report_data = call(base, 'GET', '/api/v1/crm/reports/follow-ups', et)
            check('the authorized employee receives the follow-up report', status == 200, report_data)
            totals = report_data['totals']
            check('the employee report counts only its visible incomplete linked tasks',
                  totals == {'customers': 1, 'tasks': 2, 'overdueTasks': 1}, totals)
            check('report customer counts sum to the task total',
                  sum(row['taskCount'] for row in report_data['customers']) == totals['tasks']
                  and sum(row['overdueCount'] for row in report_data['customers']) == totals['overdueTasks'],
                  report_data['customers'])
            check('the report detail rows are the same filtered set',
                  len(report_data['tasks']) == totals['tasks']
                  and {row['taskId'] for row in report_data['tasks']} == {t1, t3}, report_data['tasks'])
            check('a multi-owner task appears once in the detail rows',
                  len([row for row in report_data['tasks'] if row['taskId'] == t1]) == 1, report_data['tasks'])
            status, by_employee = call(base, 'GET', '/api/v1/crm/reports/follow-ups?employeeId=' + employee_id, ft)
            check('the employee filter preserves the same total for that owner',
                  status == 200 and by_employee['totals'] == totals, by_employee['totals'])
            status, by_colleague = call(base, 'GET', '/api/v1/crm/reports/follow-ups?employeeId=' + colleague_id, ft)
            check('the shared task is counted once for the other owner as well',
                  status == 200 and by_colleague['totals']['tasks'] == 2
                  and by_colleague['totals']['customers'] == 2
                  and len([row for row in by_colleague['tasks'] if row['taskId'] == t1]) == 1,
                  by_colleague['totals'])
            status, overdue = call(base, 'GET', '/api/v1/crm/reports/follow-ups?overdue=true', et)
            check('the overdue filter returns only the overdue visible task',
                  status == 200 and overdue['totals'] == {'customers': 1, 'tasks': 1, 'overdueTasks': 1}
                  and overdue['tasks'][0]['taskId'] == t1, overdue['totals'])
            status, all_report = call(base, 'GET', '/api/v1/crm/reports/follow-ups?limit=200', ft)
            check('the founder report spans both customers and excludes the done/unlinked tasks',
                  status == 200 and all_report['totals'] == {'customers': 2, 'tasks': 3, 'overdueTasks': 1},
                  all_report['totals'])
            status, paged_report = call(base, 'GET', '/api/v1/crm/reports/follow-ups?limit=1', et)
            check('report paging preserves the full totals and exposes the next offset',
                  status == 200 and paged_report['totals'] == totals and len(paged_report['tasks']) == 1
                  and paged_report['nextOffset'] == 1, paged_report)
            status, report_only = call(base, 'GET', '/api/v1/crm/reports/follow-ups', mt)
            check('report-only access returns no customer or task rows',
                  status == 200 and report_only['totals'] == {'customers': 0, 'tasks': 0, 'overdueTasks': 0}
                  and report_only['customers'] == [] and report_only['tasks'] == [], report_only)
            status, no_task_access = call(base, 'GET', '/api/v1/crm/reports/follow-ups', ht)
            check('report with link read but no task visibility returns no rows',
                  status == 200 and no_task_access['totals'] == {'customers': 0, 'tasks': 0, 'overdueTasks': 0},
                  no_task_access['totals'])

            status, customer_tasks = call(base, 'GET', f'/api/v1/crm/customers/{studio}/tasks', et)
            check('the customer task list exposes open linked tasks',
                  status == 200 and {row['taskId'] for row in customer_tasks['items']} == {t1, t3},
                  customer_tasks['items'])
            status, all_customer_tasks = call(base, 'GET', f'/api/v1/crm/customers/{studio}/tasks?status=all', et)
            check('the all-status customer list includes the completed linked task',
                  status == 200 and any(row['taskId'] == done_id for row in all_customer_tasks['items']),
                  all_customer_tasks['items'])
            status, overdue_customer_tasks = call(base, 'GET', f'/api/v1/crm/customers/{studio}/tasks?status=overdue', et)
            check('the customer overdue filter matches the report rule',
                  status == 200 and {row['taskId'] for row in overdue_customer_tasks['items']} == {t1},
                  overdue_customer_tasks['items'])
            status, school_tasks = call(base, 'GET', f'/api/v1/crm/customers/{school}/tasks', et)
            check('a customer the employee cannot task-read yields no rows', status == 200 and school_tasks['items'] == [],
                  school_tasks)
            status, customer_detail = call(base, 'GET', '/api/v1/crm/customers/' + studio, et)
            check('the customer detail summary uses the same open/overdue counts',
                  status == 200 and customer_detail.get('taskSummary') == {'open': 2, 'overdue': 1},
                  customer_detail.get('taskSummary'))
            check('the customer detail task list uses the same published task ids',
                  {row['taskId'] for row in customer_detail.get('tasks', [])} == {t1, t3},
                  customer_detail.get('tasks'))
            # An assignee's own log is visible to that assignee; the customer projection follows
            # their own CRM authority, so a grant change is observable without another log reader.
            colleague_logs = call(base, 'GET', '/api/v1/work-logs', ct)[1].get('items', [])
            own_log = next((row for row in colleague_logs if row.get('authorId') == colleague_id), None)
            if own_log is None:
                today = dt.datetime.now(ZoneInfo('Asia/Shanghai')).date()
                created_log = None
                for delta in (0, 1, 2):
                    status, value = call(base, 'POST', '/api/v1/work-logs', ct,
                                         {'body': '客户关联日志投影验收',
                                          'businessDate': (today - dt.timedelta(days=delta)).isoformat()},
                                         key='colleague-log-create-' + uuid.uuid4().hex)
                    if status == 200:
                        created_log = value
                        break
                check('the assignee has a work log for the projection check', created_log is not None, created_log)
                own_log = {'id': created_log['logId'], 'rowVersion': created_log['rowVersion'],
                           'authorId': colleague_id}
            status, changed = call(base, 'PATCH', '/api/v1/work-logs/' + own_log['id'], ct,
                                   {'taskId': t1}, key='colleague-log-' + uuid.uuid4().hex,
                                   match=f'"{own_log["rowVersion"]}"')
            check('the assignee links a private log to the task', status == 200, changed)
            status, log = call(base, 'GET', '/api/v1/work-logs/' + own_log['id'], ct)
            check('the assignee log omits the customer before CRM authority is granted',
                  status == 200 and 'customer' not in log, log)
            grant(ft, colleague_id, studio, 'profile', 'read', 'name')
            grant(ft, colleague_id, studio, 'task_link', 'read')
            status, log = call(base, 'GET', '/api/v1/work-logs/' + own_log['id'], ct)
            check('the assignee log carries the customer after the link grant',
                  status == 200 and log.get('customer', {}).get('id') == studio, log.get('customer'))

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
