#!/usr/bin/env python3
"""Real-service acceptance for refine-task-workflows-and-employee-validation (e13 apply).

Owns a disposable MySQL database and packaged JAR. Covers the managed task-table relation and
manager projection, administrative history dates/person summaries, reopen owner diagnostics,
employee name/login-phone write validation, and the admin/employee browser regressions.
"""
import datetime as dt
import json
import os
import subprocess
import uuid
from pathlib import Path
from urllib.parse import quote as url_quote
from zoneinfo import ZoneInfo

from fixed_model_fixture import Fixture, PASSWORD
from migration_precheck import BASE

OUTPUT = BASE.parent / 'audit/refine-task-workflows-and-employee-validation'
REPORT = OUTPUT / 'integration.json'
SERVICE_LOG = OUTPUT / 'service.log'
NODE_LOG = OUTPUT / 'browser-node.log'
CHINA = ZoneInfo('Asia/Shanghai')


def main() -> int:
    OUTPUT.mkdir(parents=True, exist_ok=True)
    report = {'updated': dt.datetime.now(dt.timezone.utc).isoformat(), 'checks': []}

    def check(name, condition, evidence=None):
        report['checks'].append({'check': name, 'pass': bool(condition), 'evidence': evidence})
        print(('PASS ' if condition else 'FAIL ') + name, flush=True)
        if not condition:
            raise AssertionError(name + ' :: ' + json.dumps(evidence, ensure_ascii=False, default=str)[:800])

    def chinese_safe(text):
        return bool(text) and not any(word in text for word in ('Exception', 'SQL', 'jdbc', 'http'))

    fixture = Fixture(port=18233)
    fixture.log_path = SERVICE_LOG
    try:
        with fixture as f:
            tokens = {key: f.login(key)[1]['token'] for key in f.identities}
            ids = {key: value['id'] for key, value in f.identities.items()}

            def call(method, path, body=None, who='admin', version=None, key=None):
                return f.call(method, path, body, tokens[who], key or 'refine-' + uuid.uuid4().hex, version)

            def ok(method, path, body=None, who='admin', version=None, key=None):
                status, payload = call(method, path, body, who, version, key)
                if status not in (200, 201):
                    raise RuntimeError(f'{method} {path} -> {status} {json.dumps(payload, ensure_ascii=False)}')
                return payload

            def create_task(title, assignees, all_day=False, day_offset=0):
                now_local = dt.datetime.now(CHINA)
                today = now_local.date() + dt.timedelta(days=day_offset)
                # A timed fixture task must still be in the future when the suite runs after 09:00;
                # the service rejects an already-passed deadline, which is unrelated to any assertion.
                if not all_day and dt.datetime.combine(today, dt.time(9, 0), CHINA) <= now_local:
                    today += dt.timedelta(days=1)
                if all_day:
                    body = {'title': title, 'description': f'{title} 说明', 'priority': 'medium',
                            'allDay': True, 'startDate': today.isoformat(),
                            'dueDate': (today + dt.timedelta(days=1)).isoformat(),
                            'assigneeIds': assignees}
                else:
                    start = dt.datetime.combine(today, dt.time(9, 0), CHINA)
                    due = dt.datetime.combine(today, dt.time(18, 0), CHINA)
                    body = {'title': title, 'description': f'{title} 说明', 'priority': 'high',
                            'allDay': False, 'startAt': start.isoformat(),
                            'dueAt': due.isoformat(), 'assigneeIds': assignees}
                status, payload = call('POST', '/tasks', body, who='founder')
                if status != 201:
                    raise RuntimeError('task seed failed: ' + json.dumps(payload, ensure_ascii=False))
                return payload['taskId']

            def set_owner(task_id, employee_id):
                f.db.server_side('UPDATE task_business_owners SET employee_id=' + quote(employee_id)
                                 + ' WHERE task_id=' + quote(task_id))

            def mark_done(task_id):
                f.db.server_side('UPDATE tasks SET execution_state=' + quote('done') + ' WHERE id=' + quote(task_id))
                f.db.server_side('UPDATE task_versions SET execution_state=' + quote('done')
                                 + ' WHERE id=(SELECT current_version_id FROM tasks WHERE id=' + quote(task_id) + ')')

            def reopen_body(assignees):
                today = dt.datetime.now(CHINA).date() + dt.timedelta(days=2)
                start = dt.datetime.combine(today, dt.time(9, 0), CHINA)
                due = dt.datetime.combine(today + dt.timedelta(days=1), dt.time(18, 0), CHINA)
                return {'command': 'reopen', 'allDay': False, 'startAt': start.isoformat(),
                        'dueAt': due.isoformat(), 'assigneeIds': assignees, 'reason': '重新安排执行'}

            # ---- Task 2.1/2.2: current manager projection and managed table relation.
            managed_only = create_task('管理任务0', [ids['alpha-two-employee']])
            set_owner(managed_only, ids['alpha-one-employee'])
            overlap = create_task('管理任务1', [ids['alpha-one-employee']])
            set_owner(overlap, ids['alpha-one-employee'])
            completed_managed = create_task('管理任务2', [ids['alpha-two-employee']], day_offset=1)
            set_owner(completed_managed, ids['alpha-one-employee'])
            mark_done(completed_managed)
            plain_managed = [create_task(f'管理任务{index}', [ids['alpha-two-employee']], day_offset=1)
                             for index in range(3, 9)]
            for task_id in plain_managed:
                set_owner(task_id, ids['alpha-one-employee'])

            status, detail = call('GET', '/tasks/' + managed_only, who='alpha-one-employee')
            check('a managed-only task opens for its current manager', status == 200, status)
            people = {row['id']: row['displayName'] for row in detail.get('participants', [])}
            check('normal detail exposes the current manager as a name summary',
                  detail.get('businessOwnerId') == ids['alpha-one-employee']
                  and people.get(ids['alpha-one-employee']) == 'alpha-one-employee'
                  and people.get(ids['founder']) == 'founder', people)
            check('detail keeps original creator and ordered assignees separate',
                  detail.get('originalCreatorId') == ids['founder']
                  and detail.get('assigneeIds') == [ids['alpha-two-employee']], detail)

            status, managed_page = call('GET', '/tasks/table?relation=managed&limit=100', who='alpha-one-employee')
            managed_ids = [row['id'] for row in managed_page['items']]
            expected = {managed_only, overlap, completed_managed, *plain_managed}
            check('managed relation returns only currently managed tasks including completed ones',
                  status == 200 and set(managed_ids) == expected and managed_page['total'] == len(expected),
                  {'ids': managed_ids, 'total': managed_page.get('total')})
            check('overlapping management/assignment appears once', managed_ids.count(overlap) == 1, managed_ids)

            status, all_page = call('GET', '/tasks/table?relation=all&limit=100', who='alpha-one-employee')
            all_ids = [row['id'] for row in all_page['items']]
            check('all includes the managed-only tasks exactly once',
                  set(expected).issubset(set(all_ids)) and len(all_ids) == len(set(all_ids)), all_ids)
            status, assigned_page = call('GET', '/tasks/table?relation=assigned&limit=100', who='alpha-one-employee')
            assigned_ids = {row['id'] for row in assigned_page['items']}
            check('assigned excludes managed-only tasks but keeps the overlapping task',
                  managed_only not in assigned_ids and completed_managed not in assigned_ids
                  and overlap in assigned_ids, sorted(assigned_ids))
            status, created_page = call('GET', '/tasks/table?relation=created&limit=100', who='alpha-one-employee')
            check('created excludes every task managed but not created by the caller',
                  not ({managed_only, completed_managed, *plain_managed} & {row['id'] for row in created_page['items']}))

            status, combo = call('GET', '/tasks/table?relation=managed&completion=completed&limit=100',
                                 who='alpha-one-employee')
            check('completion combines with managed relation',
                  status == 200 and [row['id'] for row in combo['items']] == [completed_managed], combo)
            status, searched = call('GET', '/tasks/table?relation=managed&q=' + url_quote('管理任务3') + '&limit=100',
                                    who='alpha-one-employee')
            check('name search combines with managed relation',
                  status == 200 and [row['id'] for row in searched['items']] == [plain_managed[0]], searched)
            # Stable pagination and de-duplication: two pages concatenate to the global order.
            pages, offset = [], 0
            while True:
                status, page = call('GET', f'/tasks/table?relation=managed&sort=title&direction=asc&limit=2&offset={offset}',
                                    who='alpha-one-employee')
                pages.extend(row['id'] for row in page['items'])
                if page.get('nextOffset') is None:
                    break
                offset = page['nextOffset']
            status, one_page = call('GET', '/tasks/table?relation=managed&sort=title&direction=asc&limit=100',
                                    who='alpha-one-employee')
            check('managed paging concatenates to the same stable global order',
                  pages == [row['id'] for row in one_page['items']], {'pages': pages, 'all': one_page['total']})
            status, _ = call('PUT', '/tasks/' + managed_only + '/table-pin', who='alpha-one-employee')
            check('managed-only tasks gain no personal table-pin eligibility', status in (403, 404), status)
            status, _ = call('PUT', '/tasks/' + overlap + '/table-pin', who='alpha-one-employee')
            check('the existing assignee table-pin eligibility is unchanged', status == 200, status)
            calendar = ok('GET', '/tasks?limit=100', who='alpha-one-employee')
            check('managed-only tasks never enter the calendar task list',
                  managed_only not in {row['id'] for row in calendar['items']})
            home = ok('GET', '/home', who='alpha-one-employee')
            board_ids = {row.get('id') for row in (home.get('assignedTasks') or [])}
            check('managed-only tasks never enter the home execution board', managed_only not in board_ids, board_ids)

            # Lost management is re-scoped on the next query, without rewriting provenance.
            set_owner(managed_only, ids['founder'])
            status, again = call('GET', '/tasks/table?relation=managed&limit=100', who='alpha-one-employee')
            check('losing management removes the task from the next managed query',
                  managed_only not in {row['id'] for row in again['items']}, again.get('total'))
            status, detail_again = call('GET', '/tasks/' + managed_only, who='alpha-one-employee')
            check('the former manager can no longer open the managed-only task', status in (403, 404), status)
            f.db.server_side('SELECT 1')

            # ---- V-001: a stored table pin only groups a row while the live pin eligibility holds.
            pin_actor = ids['alpha-one-employee']
            # Both rows are managed-only for this employee: neither is created nor assigned by it.
            normal_managed = create_task('A normal', [ids['alpha-two-employee']], day_offset=1)
            set_owner(normal_managed, pin_actor)
            formerly_assigned = create_task('Z formerly assigned', [pin_actor], day_offset=1)
            set_owner(formerly_assigned, pin_actor)
            status, _ = call('PUT', '/tasks/' + formerly_assigned + '/table-pin', who='alpha-one-employee')
            check('the assignee can pin the task while the assignment still holds', status == 200, status)
            # Remove the execution assignment but keep the current management relation, so the task
            # stays in the managed table without any table-pin eligibility.
            pinned_version = f.db.rows('SELECT current_version_id FROM tasks WHERE id='
                                       + quote(formerly_assigned))[0][0]
            f.db.server_side('DELETE FROM task_version_assignees WHERE version_id=' + quote(pinned_version)
                             + ' AND user_id=' + quote(pin_actor))
            status, pin_page = call('GET', '/tasks/table?relation=managed&sort=title&direction=asc&limit=100',
                                    who='alpha-one-employee')
            pin_rows = [row for row in pin_page.get('items', []) if row['id'] in (normal_managed, formerly_assigned)]
            check('a stale pin does not regroup a now managed-only row',
                  status == 200 and [row['id'] for row in pin_rows] == [normal_managed, formerly_assigned]
                  and all(row.get('tablePinned') is False and row.get('canTablePin') is False for row in pin_rows),
                  pin_rows)
            paged_rows, page_offset = [], 0
            while True:
                status, page = call('GET', f'/tasks/table?relation=managed&sort=title&direction=asc&limit=2&offset={page_offset}',
                                    who='alpha-one-employee')
                paged_rows.extend(page.get('items', []))
                if page.get('nextOffset') is None:
                    break
                page_offset = page['nextOffset']
            check('the paged managed order and row pin flags match the single page',
                  [row['id'] for row in paged_rows] == [row['id'] for row in pin_page.get('items', [])]
                  and all(row.get('tablePinned') is False for row in paged_rows
                          if row['id'] in (normal_managed, formerly_assigned)),
                  [row['id'] for row in paged_rows])

            # ---- Task 3.1: admin history stores the original all-day dates and person references.
            history_task = create_task('历史排期任务', [ids['alpha-one-employee']], all_day=True)
            all_day_version = f.db.rows('SELECT current_version_id FROM tasks WHERE id=' + quote(history_task))[0][0]
            status, task_detail = call('GET', '/tasks/' + history_task, who='founder')
            status, changed = call('PATCH', '/tasks/' + history_task, {
                'command': 'reschedule', 'allDay': False,
                'startAt': (dt.datetime.now(dt.timezone.utc) + dt.timedelta(days=2)).isoformat(),
                'dueAt': (dt.datetime.now(dt.timezone.utc) + dt.timedelta(days=3)).isoformat(),
                'reason': '排期改为定时'}, who='founder', version=task_detail['rowVersion'])
            check('a reschedule creates a timed history version', status == 200, changed)
            f.db.server_side(
                'INSERT INTO task_history_entries(id,organization_id,task_id,actor_id,entry_type,field_name,before_value,after_value,detail_json) '
                'VALUES(' + ','.join(quote(value) for value in (
                    'history-unknown-' + uuid.uuid4().hex[:8], 'fixture-company', history_task,
                    ids['founder'], 'field_change', 'assigneeIds', 'ghost-person',
                    ids['alpha-one-employee'], '{}')) + ')')
            f.db.server_side(
                'INSERT INTO task_history_entries(id,organization_id,task_id,actor_id,entry_type,field_name,before_value,after_value,detail_json) '
                'VALUES(' + ','.join(quote(value) for value in (
                    'history-description-' + uuid.uuid4().hex[:8], 'fixture-company', history_task,
                    ids['founder'], 'field_change', 'description', '原始说明（含 <标签>）',
                    '新说明 & 保留', '{}')) + ')')
            f.db.server_side(
                'INSERT INTO task_history_entries(id,organization_id,task_id,actor_id,entry_type,field_name,before_value,after_value,detail_json) '
                'VALUES(' + ','.join(quote(value) for value in (
                    'history-priority-' + uuid.uuid4().hex[:8], 'fixture-company', history_task,
                    ids['founder'], 'field_change', 'priority', 'high', 'low', '{}')) + ')')
            # An unknown structured field and a free-text description carry the same literal. Only
            # the description may be rendered verbatim; the unknown structured value needs a placeholder.
            legacy_literal = 'legacy_internal_enum'
            for label, field_name, before, after in (
                ('legacy', 'legacyField', legacy_literal, legacy_literal),
                ('free-text', 'description', legacy_literal, '新说明 & 保留'),
            ):
                f.db.server_side(
                    'INSERT INTO task_history_entries(id,organization_id,task_id,actor_id,entry_type,field_name,before_value,after_value,detail_json) '
                    'VALUES(' + ','.join(quote(value) for value in (
                        'history-' + label + '-' + uuid.uuid4().hex[:8], 'fixture-company', history_task,
                        ids['founder'], 'field_change', field_name, before, after, '{}')) + ')')
            f.db.server_side(
                'INSERT INTO task_history_entries(id,organization_id,task_id,actor_id,entry_type,field_name,before_value,after_value,detail_json) '
                'VALUES(' + ','.join(quote(value) for value in (
                    'history-comment-' + uuid.uuid4().hex[:8], 'fixture-company', history_task,
                    ids['founder'], 'request_decided', 'status', 'pending', 'rejected',
                    json.dumps({'kind': 'change', 'status': 'rejected', 'comment': '真实审核意见<保留>'},
                               ensure_ascii=False))) + ')')
            status, history = call('GET', '/admin/tasks/' + history_task + '/history')
            check('administrator task history opens for the seeded task', status == 200 and history.get('taskId') == history_task, {'status': status, 'keys': list(history), 'body': history})
            versions = {row['id']: row for row in history.get('versions', [])}

            def is_all_day(row):
                return row.get('allDay') in (True, 1) or str(row.get('allDay')).lower() == 'true'

            all_day_row = next((row for row in versions.values()
                                if is_all_day(row) and row.get('id') == all_day_version), None)
            if all_day_row is None:
                all_day_row = next((row for row in versions.values() if is_all_day(row)), {})
            check('an all-day history version exposes its stored start/due dates',
                  bool(all_day_row) and all_day_row.get('startDate') and all_day_row.get('dueDate'),
                  {'version': all_day_version, 'row': all_day_row, 'ids': list(versions)})
            timed_rows = [row for row in versions.values() if not is_all_day(row)]
            check('a timed history version exposes its stored timestamps',
                  bool(timed_rows) and all(row.get('startAt') and row.get('dueAt') for row in timed_rows),
                  timed_rows)
            check('history resolves authorized person references to names',
                  history.get('people', {}).get(ids['founder']) == 'founder'
                  and history.get('people', {}).get(ids['alpha-one-employee']) == 'alpha-one-employee',
                  history.get('people'))
            check('an unresolvable person reference is never echoed as an internal id',
                  'ghost-person' not in history.get('people', {}).values(), history.get('people'))
            response_text = json.dumps(history, ensure_ascii=False)
            check('the history response introduces no contact or identity document fields',
                  all(key not in response_text for key in ('loginPhone', 'phone', 'idCard', 'email')), 'projection')
            status, employee_history = call('GET', '/admin/tasks/' + history_task + '/history', who='founder')
            check('an employee token cannot read the administrator history',
                  status == 403 and chinese_safe(employee_history.get('message')), employee_history)
            deleted_task = create_task('软删除历史任务', [ids['alpha-one-employee']])
            deleted_detail = ok('GET', '/tasks/' + deleted_task, who='founder')
            status, deleted = call('DELETE', '/tasks/' + deleted_task, {'reason': '重复创建'},
                                   who='founder', version=deleted_detail['rowVersion'])
            check('a task can be soft-deleted for the history permission probe', status == 200, deleted)
            status, deleted_history = call('GET', '/admin/tasks/' + deleted_task + '/history')
            check('soft-deleted task history stays readable and explicitly marked',
                  status == 200 and deleted_history.get('deleted') is True
                  and deleted_history.get('deleteReason') == '重复创建'
                  and bool(deleted_history.get('versions')), deleted_history)

            # ---- Task 5.1: shared name/login-phone write validation.
            valid_onboard = {'displayName': '新员工王Alice', 'phone': '13977770101', 'idCardNo': '110101198001010010',
                             'placementType': 'employee', 'departmentId': 'fixture-company-alpha',
                             'teamId': 'fixture-company-alpha-one', 'positionId': 'fixture-company-title'}
            users_before = f.db.scalar('SELECT COUNT(*) FROM users')
            for label, name, phone in (
                ('digits in the name', '员工2', '13977770102'),
                ('a space in the name', '王 小明', '13977770103'),
                ('punctuation in the name', '王-小明', '13977770104'),
            ):
                status, error = call('POST', '/admin/employees', {**valid_onboard, 'displayName': name, 'phone': phone})
                check(f'onboarding rejects {label} atomically',
                      status == 400 and '姓名' in error.get('message', '') and chinese_safe(error.get('message')),
                      error)
            for label, phone in (
                ('ten digits', '1397777010'),
                ('twelve digits', '139777701011'),
                ('a country code', '+8613977770101'),
                ('separators', '139-7777-0101'),
                ('letters', '1397777010a'),
            ):
                status, error = call('POST', '/admin/employees', {**valid_onboard, 'phone': phone})
                check(f'onboarding rejects a phone with {label}',
                      status == 400 and '手机号' in error.get('message', '') and chinese_safe(error.get('message')),
                      error)
            check('rejected onboarding wrote no partial employee',
                  f.db.scalar('SELECT COUNT(*) FROM users') == users_before, users_before)
            status, created = call('POST', '/admin/employees', valid_onboard)
            check('a Chinese/English 11-digit onboarding succeeds', status == 201, created)
            check('onboarding returns a one-time initial password', bool(created.get('initialPassword')), created)
            status, _ = f.call('POST', '/auth/sessions',
                               {'accountType': 'employee', 'phone': valid_onboard['phone'],
                                'password': created['initialPassword']})
            check('the new employee can log in with the validated login key', status == 200, status)

            # V-006: the existing 100-character limit counts characters, so a supplementary-plane
            # Han character (one 字, two UTF-16 units) must not be counted twice.
            supplementary_han = '\U00020000'

            def id_card(sequence):
                prefix = '11010119900101' + str(sequence).zfill(3)
                weights = (7, 9, 10, 5, 8, 4, 2, 1, 6, 3, 7, 9, 10, 5, 8, 4, 2)
                total = sum(int(digit) * weight for digit, weight in zip(prefix, weights))
                return prefix + '10X98765432'[total % 11]

            for count, phone, expect_ok in ((51, '13977770551', True), (100, '13977770500', True),
                                            (101, '13977770501', False)):
                # Fresh phone and identity document: the earlier onboarding consumed both.
                status, payload = call('POST', '/admin/employees',
                                       {'displayName': supplementary_han * count,
                                        'phone': phone,
                                        'idCardNo': id_card(count),
                                        **{key: value for key, value in valid_onboard.items()
                                           if key not in ('displayName', 'phone', 'idCardNo')}})
                if expect_ok:
                    check(f'onboarding accepts {count} supplementary-plane Han characters',
                          status == 201, {'status': status, 'body': payload})
                else:
                    check(f'onboarding rejects {count} supplementary-plane Han characters at the shared limit',
                          status == 400 and '姓名' in payload.get('message', '')
                          and chinese_safe(payload.get('message')), payload)

            # Legacy invalid values are preserved and never block unrelated edits.
            target = ids['beta-two-employee']
            f.db.server_side('UPDATE users SET display_name=' + quote('旧名2') + ',phone=' + quote('123')
                             + ',login_phone=' + quote('123') + ' WHERE id=' + quote(target))
            status, _ = f.call('POST', '/auth/sessions',
                               {'accountType': 'employee', 'phone': '123', 'password': PASSWORD})
            check('a legacy non-conforming login key still authenticates', status == 200, status)
            row = ok('GET', '/admin/employees/' + target)
            status, updated = call('PATCH', '/admin/employees/' + target, {'hireDate': '2020-01-02'},
                                   version=row['rowVersion'])
            check('changing an unrelated field succeeds despite a legacy name and phone', status == 200, updated)
            after = ok('GET', '/admin/employees/' + target)
            check('the unchanged legacy name and phone are preserved',
                  after['displayName'] == '旧名2' and after['loginPhone'] == '123', after)
            status, updated = call('PATCH', '/admin/employees/' + target,
                                   {'displayName': '旧名2', 'hireDate': '2020-01-03'},
                                   version=after['rowVersion'])
            check('an older client re-sending the unchanged legacy name is accepted', status == 200, updated)
            after = ok('GET', '/admin/employees/' + target)
            status, updated = call('PATCH', '/admin/employees/' + target, {'displayName': '王新名'},
                                   version=after['rowVersion'])
            check('a changed valid name updates while the old login key stays until changed',
                  status == 200 and ok('GET', '/admin/employees/' + target)['loginPhone'] == '123', updated)
            after = ok('GET', '/admin/employees/' + target)
            for label, body, field in (
                ('an invalid changed name', {'displayName': '坏2'}, 'name'),
                ('a ten-digit changed phone', {'phone': '1397777000'}, 'phone'),
                ('a phone with separators', {'phone': '139-7777-0099'}, 'phone'),
            ):
                before = f.db.rows('SELECT display_name,login_phone FROM users WHERE id=' + quote(target))
                status, error = call('PATCH', '/admin/employees/' + target, body, version=after['rowVersion'])
                still = f.db.rows('SELECT display_name,login_phone FROM users WHERE id=' + quote(target))
                check(f'profile edit rejects {label} without a partial write',
                      status == 400 and chinese_safe(error.get('message')) and still == before, error)
            after = ok('GET', '/admin/employees/' + target)
            status, taken = call('PATCH', '/admin/employees/' + target,
                                 {'phone': f.identities['founder']['identifier']}, version=after['rowVersion'])
            check('a changed login phone keeps the existing uniqueness check', status == 409, taken)
            after = ok('GET', '/admin/employees/' + target)
            status, updated = call('PATCH', '/admin/employees/' + target, {'phone': '13977770099'},
                                   version=after['rowVersion'])
            check('a changed 11-digit phone updates the synchronized login key', status == 200, updated)
            status, _ = f.call('POST', '/auth/sessions',
                               {'accountType': 'employee', 'phone': '13977770099', 'password': PASSWORD})
            check('the employee authenticates with the changed login key', status == 200, status)
            status, _ = f.call('POST', '/auth/sessions',
                               {'accountType': 'employee', 'phone': '123', 'password': PASSWORD})
            check('the replaced legacy login key stops authenticating', status in (400, 401, 404), status)

            # ---- Task 4.1: reopen owner diagnostics and atomic failure.
            reopen_task = create_task('重开负责人任务', [ids['alpha-two-employee']])
            mark_done(reopen_task)
            row = ok('GET', '/tasks/' + reopen_task, who='founder')
            snapshot = f.db.rows('SELECT row_version,current_version_id,execution_round FROM tasks WHERE id='
                                 + quote(reopen_task))
            versions_before = f.db.scalar('SELECT COUNT(*) FROM task_versions WHERE task_id=' + quote(reopen_task))
            # A concurrent departure is represented by the live row: inactive employee, no current placement.
            f.db.server_side('UPDATE users SET active=0 WHERE id=' + quote(ids['alpha-one-employee']))
            f.db.server_side('DELETE FROM employee_placements WHERE employee_id=' + quote(ids['alpha-one-employee'])
                             + ' AND organization_id=' + quote('fixture-company'))
            status, departed = call('PATCH', '/tasks/' + reopen_task,
                                    reopen_body([ids['alpha-one-employee']]), who='founder',
                                    version=row['rowVersion'])
            check('a departed historical owner is rejected with a distinct Chinese message',
                  status == 409 and departed.get('code') == 'ASSIGNEE_DEPARTED'
                  and '已离职' in departed.get('message', '') and '管理员' not in departed.get('message', ''),
                  departed)
            check('the failed reopen changed no task row',
                  f.db.rows('SELECT row_version,current_version_id,execution_round FROM tasks WHERE id='
                            + quote(reopen_task)) == snapshot
                  and f.db.scalar('SELECT COUNT(*) FROM task_versions WHERE task_id=' + quote(reopen_task)) == versions_before)
            admin_uuid = str(uuid.uuid4())
            f.db.server_side("INSERT INTO principals(id,organization_id,account_type) VALUES("
                             + quote(admin_uuid) + "," + quote("fixture-company") + ",'admin')")
            status, admin_error = call('PATCH', '/tasks/' + reopen_task,
                                       reopen_body([admin_uuid]), who='founder', version=row['rowVersion'])
            check('an administrator account is distinguished from a departed employee',
                  status == 409 and admin_error.get('code') == 'ASSIGNEE_ADMIN'
                  and '管理员' in admin_error.get('message', ''), admin_error)
            # An active employee without a current placement makes the fixed organization incomplete;
            # the server refuses formal writes before any reopen owner check (the distinct unavailable
            # reason for such a reference is covered by TaskReopenAssigneeTest).
            f.db.server_side('DELETE FROM employee_placements WHERE employee_id=' + quote(ids['beta-one-employee'])
                             + ' AND organization_id=' + quote('fixture-company'))
            status, unavailable = call('PATCH', '/tasks/' + reopen_task,
                                       reopen_body([ids['beta-one-employee']]), who='founder',
                                       version=row['rowVersion'])
            check('an incomplete organization blocks the reopen before any partial owner change',
                  status == 409 and unavailable.get('code') == 'ORGANIZATION_MAPPING_INCOMPLETE', unavailable)
            f.db.server_side("INSERT INTO employee_placements(organization_id,employee_id,placement_type,"
                             "department_id,team_id,position_id) VALUES("
                             + quote('fixture-company') + "," + quote(ids['beta-one-employee']) + ","
                             + quote('employee') + "," + quote('fixture-company-beta') + ","
                             + quote('fixture-company-beta-one') + "," + quote('fixture-company-title') + ")")
            status, replaced = call('PATCH', '/tasks/' + reopen_task,
                                    reopen_body([ids['beta-two-employee']]), who='founder',
                                    version=row['rowVersion'])
            check('a legal replacement submits through the existing reopen flow', status == 200, replaced)
            check('the successful reopen advances the execution round and keeps old versions',
                  f.db.scalar('SELECT execution_round FROM tasks WHERE id=' + quote(reopen_task)) == 2
                  and f.db.scalar('SELECT COUNT(*) FROM task_versions WHERE task_id=' + quote(reopen_task))
                  == versions_before + 1)

            # ---- Browser regression: admin history readability, field validation, employee managed form.
            browser_managed = create_task('浏览器管理任务', [ids['beta-two-employee']])
            set_owner(browser_managed, ids['alpha-two-employee'])
            def company_text(value):
                parsed = dt.datetime.fromisoformat(str(value).replace('Z', '+00:00')).astimezone(CHINA)
                # Match the browser's zh-CN toLocaleString: month and day are not zero padded.
                return f'{parsed.year}/{parsed.month}/{parsed.day} {parsed:%H:%M:%S}'

            timed_version = timed_rows[0]
            timed_text = company_text(timed_version['startAt']) + ' — ' + company_text(timed_version['dueAt'])
            manifest = {
                'base': f'http://127.0.0.1:{f.port}', 'password': PASSWORD,
                'timedText': timed_text,
                'legacyStructured': legacy_literal,
                'legacyFreeText': '新说明 & 保留',
                'admin': f.identities['admin']['identifier'],
                'historyTaskId': history_task, 'historyTitle': '历史排期任务',
                'employeeId': target, 'employeeName': '王新名', 'employeePhone': '13977770099',
                'legacyEmployeeId': ids['beta-two-head'], 'legacyEmployeeName': '旧名2',
                'managedEmployee': f.identities['alpha-two-employee'],
                'managedTitle': '浏览器管理任务', 'assignedTitle': '重开负责人任务',
            }
            # Give the browser a legacy employee that still has an invalid name and phone.
            f.db.server_side('UPDATE users SET display_name=' + quote('旧名2') + ',phone=' + quote('123')
                             + ',login_phone=' + quote('123') + ' WHERE id=' + quote(ids['beta-two-head']))
            result = subprocess.run(['node', str(BASE / 'scripts/check_apply_refine_task_workflows_browser.js')],
                                    env={**os.environ, 'PANDORA_REFINE_WORKFLOW_FIXTURE': json.dumps(manifest)},
                                    capture_output=True, text=True)
            NODE_LOG.write_text(result.stdout + result.stderr)
            for line in result.stdout.splitlines():
                if line.startswith('PASS ') or line.startswith('FAIL '):
                    report['checks'].append({'check': line[5:], 'pass': line.startswith('PASS '),
                                             'evidence': 'real Chrome'})
            if result.returncode != 0:
                print(result.stdout, result.stderr, flush=True)
                raise AssertionError('browser regression failed')
            report['database'] = f.database
    finally:
        report['updated'] = dt.datetime.now(dt.timezone.utc).isoformat()
        REPORT.write_text(json.dumps(report, ensure_ascii=False, indent=2, default=str))
        failed = [row for row in report['checks'] if not row['pass']]
        print(json.dumps({'total': len(report['checks']), 'failed': len(failed), 'report': str(REPORT)},
                         ensure_ascii=False), flush=True)
    return 0 if not failed else 1


def quote(value):
    return "'" + str(value).replace('\\', '\\\\').replace("'", "''") + "'"


if __name__ == '__main__':
    raise SystemExit(main())
