#!/usr/bin/env python3
"""Real-service and browser acceptance for simplify-store-crm chapter 2.

Seeds an isolated V54 demo database, upgrades it through V55/V56, then drives the real
administrator page in headless Chrome and checks the server-side import projections and
administrator boundaries over HTTP. It never touches the normal application database.
"""
from __future__ import annotations

import base64
import datetime as dt
import json
import os
import socket
import subprocess
import sys
import uuid
from pathlib import Path

from check_helpers import running_database
from crm_workbook_fixture import write_workbook
from migration_precheck import BASE, DEFAULT_OPTION_FILE, Mysql
import check_apply_simplify_store_crm_chapter1 as chapter1

OUTPUT = BASE.parent / "audit" / "simplify-store-crm" / "chapter2-acceptance.json"
BROWSER_OUTPUT = BASE.parent / "audit" / "simplify-store-crm" / "chapter2-browser.json"
BROWSER_SCRIPT = BASE / "scripts" / "check_apply_simplify_store_crm_chapter2_browser.js"
FIXTURES = BASE / ".runtime" / "simplify-store-crm-chapter2-fixtures"
SERVICE_LOG = BASE / ".runtime" / "simplify-store-crm-chapter2-service.log"
PASSWORD = "111"

FOUNDER_PHONE = "13800000001"
EMPLOYEE_PHONE = "13800000004"
OTHER_EMPLOYEE_PHONE = "13800000005"
HR_HEAD_PHONE = "13800000051"
AMBIGUOUS_NAME = "浏览器同名客户"


def free_port() -> int:
    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as sock:
        sock.bind(("127.0.0.1", 0))
        return int(sock.getsockname()[1])


def text(db: Mysql, sql: str):
    rows = db.rows(sql)
    return None if not rows or not rows[0] else rows[0][0]


def login(base: str, kind: str, identifier: str, purpose: str | None = None):
    body = {"accountType": kind, "password": PASSWORD}
    if kind == "admin":
        body["accountName"] = identifier
    else:
        body["phone"] = identifier
        if purpose:
            body["purpose"] = purpose
    return chapter1.call(base, "POST", "/api/v1/auth/sessions", body=body)


def key(prefix: str) -> str:
    return f"chapter2-{prefix}-{uuid.uuid4().hex[:16]}"


def write_fixtures():
    FIXTURES.mkdir(parents=True, exist_ok=True)
    valid = write_workbook(FIXTURES / "browser-store-valid.xlsx", [
        ("说明", [["本表仅作文件说明"], ["请使用订单工作表导入"]]),
        ("订单", [
            ["会员到期日", "用户名称", "订单编号", "商品信息", "实付金额", "订单状态",
             "下单时间", "支付状态", "会员权益已省金额", "活动参与次数", "未中奖次数", "会员备注"],
            ["2027-06-30", "浏览器新客户", "BROWSER-NEW-001", "浏览器验收礼盒", "199.00", "待发货",
             "2026-12-01T10:00:00", "已支付", "66.00", "2", "1", "浏览器导入"],
        ]),
    ])
    conflict = write_workbook(FIXTURES / "browser-store-conflict.xlsx", [
        ("订单", [
            ["用户名称", "订单编号", "商品信息", "实付金额", "订单状态", "下单时间", "支付状态",
             "会员到期日", "会员权益已省金额", "活动参与次数", "未中奖次数", "会员备注"],
            [AMBIGUOUS_NAME, "BROWSER-CONFLICT-001", "浏览器冲突商品", "120.00", "已完成",
             "2026-12-02T09:00:00", "已支付", "2027-08-31", "10.00", "1", "0", "浏览器冲突"],
        ]),
    ])
    invalid = write_workbook(FIXTURES / "browser-store-invalid.xlsx", [
        ("无效订单", [
            ["用户名称", "商品信息"],
            ["浏览器无效客户", "缺少必要订单编号"],
        ]),
    ])
    return {"valid": valid, "conflict": conflict, "invalid": invalid}


def main() -> int:
    FIXTURES.mkdir(parents=True, exist_ok=True)
    OUTPUT.parent.mkdir(parents=True, exist_ok=True)
    report = {"updated": dt.datetime.now(dt.timezone.utc).isoformat(), "checks": []}

    def check(name, condition, evidence=None):
        report["checks"].append({"check": name, "pass": bool(condition), "evidence": evidence})
        print(("PASS " if condition else "FAIL ") + name, flush=True)
        if not condition:
            raise AssertionError(name)

    workbooks = write_fixtures()
    database = chapter1.create_database()
    print("scratch database:", database, flush=True)
    (BASE / ".runtime" / "simplify-store-crm-chapter2-db.txt").write_text(database + "\n")
    try:
        chapter1.PORT = free_port()
        chapter1.seed_legacy(database)
        port = free_port()
        with running_database(database, port, SERVICE_LOG):
            base = f"http://127.0.0.1:{port}"
            db = Mysql(database, DEFAULT_OPTION_FILE)

            check("seeded V54 database upgrades through V55/V56",
                  db.rows("SELECT version FROM flyway_schema_history WHERE version IN ('55','56') "
                          "AND success=1 ORDER BY version") == [["55"], ["56"]])
            check("migrated store keeps its fixed active import fields",
                  db.scalar("SELECT COUNT(*) FROM customer_source_fields WHERE source_key='store' AND active=1") == 20
                  and db.scalar("SELECT COUNT(*) FROM customer_source_fields WHERE source_key='store' "
                                "AND active=1 AND import_column=1") == 20)
            check("HR access grantees remain available for the HR import denial",
                  db.scalar("SELECT COUNT(*) FROM hr_access_grants WHERE active=1") == 2)

            admin_id = text(db, "SELECT id FROM admin_accounts WHERE account_name='admin'")
            admin_display = text(db, "SELECT display_name FROM admin_accounts WHERE account_name='admin'")
            seeded_customer = text(db, "SELECT id FROM customers WHERE name='青禾文创'")
            seeded_task = text(db, "SELECT task_id FROM task_versions WHERE customer_id="
                                   "'" + seeded_customer + "' ORDER BY task_id LIMIT 1")
            followup_before = db.scalar("SELECT COUNT(*) FROM crm_follow_up_logs WHERE customer_id='"
                                         + seeded_customer + "'")

            status, admin_login = login(base, "admin", "admin")
            status_founder, founder_login = login(base, "employee", FOUNDER_PHONE, "app")
            status_employee, employee_login = login(base, "employee", EMPLOYEE_PHONE, "app")
            status_other, other_login = login(base, "employee", OTHER_EMPLOYEE_PHONE, "app")
            status_hr, hr_login = login(base, "employee", EMPLOYEE_PHONE, "hr")
            status_hrhead, hrhead_login = login(base, "employee", HR_HEAD_PHONE, "hr")
            check("administrator, founder, employee, HR employee and HR head can sign in",
                  status == 200 and status_founder == 200 and status_employee == 200
                  and status_other == 200 and status_hr == 200 and status_hrhead == 200,
                  {"admin": status, "founder": status_founder, "employee": status_employee,
                   "other": status_other, "hr": status_hr, "hrHead": status_hrhead})
            admin_token = admin_login["token"]
            founder_token = founder_login["token"]
            employee_token = employee_login["token"]
            other_token = other_login["token"]
            hr_token = hr_login["token"]
            hrhead_token = hrhead_login["token"]
            check("administrator session purpose is app and HR session is restricted to hr",
                  admin_login.get("sessionPurpose") == "app" and hr_login.get("sessionPurpose") == "hr")
            check("administrator identity is the real seeded administrator",
                  admin_login["user"]["id"] == admin_id
                  and admin_login["user"]["displayName"] == admin_display)

            valid_upload = ("file", (workbooks["valid"].name, workbooks["valid"].read_bytes()))
            for label, token, expected_code in [
                ("founder", founder_token, "FORBIDDEN"),
                ("ordinary employee", other_token, "FORBIDDEN"),
                ("HR employee", hr_token, "HR_SESSION_SCOPE_LIMITED"),
                ("HR head", hrhead_token, "HR_SESSION_SCOPE_LIMITED"),
            ]:
                status_list, payload_list = chapter1.call(
                    base, "GET", "/api/v1/admin/crm/imports", token)
                status_post, payload_post = chapter1.call(
                    base, "POST", "/api/v1/admin/crm/imports", token,
                    parts=[valid_upload], key=key("denied-preview"))
                check(f"{label} has no CRM import authority (list and upload)",
                      status_list == 403 and payload_list.get("code") == expected_code
                      and status_post == 403 and payload_post.get("code") == expected_code,
                      {"list": status_list, "code": payload_list.get("code"),
                       "upload": status_post, "uploadCode": payload_post.get("code")})

            # Same-name customers give the browser a real matching conflict to resolve.
            create_bodies = [
                {"kind": "personal", "name": AMBIGUOUS_NAME, "phone": "13900001111",
                 "email": "browser-same-personal@example.test"},
                {"kind": "company", "name": AMBIGUOUS_NAME, "phone": "13900002222",
                 "email": "browser-same-company@example.test"},
            ]
            created = []
            for index, body in enumerate(create_bodies, start=1):
                status_create, payload_create = chapter1.call(
                    base, "POST", "/api/v1/crm/customers", founder_token, body, key=key(f"same-name-{index}"))
                check(f"create same-name candidate {index} as founder", status_create == 200, payload_create)
                created.append(payload_create["id"])
            personal_id, company_id = created
            check("the two matching candidates are distinct customers of this company",
                  db.scalar("SELECT COUNT(*) FROM customers WHERE name='" + AMBIGUOUS_NAME + "'") == 2)

            manifest = {
                "base": base,
                "output": str(BROWSER_OUTPUT),
                "screenshotDir": str(OUTPUT.parent),
                "admin": {"identifier": "admin", "password": PASSWORD, "displayName": admin_display,
                          "id": admin_id},
                "workbooks": {
                    name: {"fileName": path.name,
                           "base64": base64.b64encode(path.read_bytes()).decode("ascii")}
                    for name, path in workbooks.items()
                },
                "ambiguous": {"name": AMBIGUOUS_NAME, "personalId": personal_id, "companyId": company_id,
                              "personalPhone": "13900001111", "companyPhone": "13900002222"},
                "founderPhone": FOUNDER_PHONE,
                "hrPhone": EMPLOYEE_PHONE,
                "password": PASSWORD,
                "founderAppToken": founder_token,
                "employeeAppToken": other_token,
                "newCustomerName": "浏览器新客户",
                "newOrderNo": "BROWSER-NEW-001",
                "conflictOrderNo": "BROWSER-CONFLICT-001",
            }
            env = {**os.environ, "PANDORA_STORE_CRM_BROWSER": json.dumps(manifest, ensure_ascii=False)}
            browser_run = subprocess.run(
                ["node", str(BROWSER_SCRIPT)], env=env, capture_output=True, text=True,
                encoding="utf-8", timeout=240)
            print(browser_run.stdout, flush=True)
            if browser_run.returncode != 0:
                print(browser_run.stderr, file=sys.stderr, flush=True)
                raise RuntimeError("browser chapter-two check failed; see " + str(BROWSER_OUTPUT))
            browser_report = json.loads(BROWSER_OUTPUT.read_text(encoding="utf-8"))
            report["browser"] = browser_report
            for row in browser_report["checks"]:
                report["checks"].append({"check": "browser: " + row["check"],
                                         "pass": bool(row["pass"]), "evidence": row.get("evidence")})
            check("browser run completed all chapter-two checks",
                  len(browser_report["checks"]) >= 20 and all(row["pass"] for row in browser_report["checks"]),
                  {"checks": len(browser_report["checks"])})

            # ---- Browser-persisted import data.
            check("browser-imported new customer persisted with one store card and one order",
                  db.scalar("SELECT COUNT(*) FROM customers WHERE name='浏览器新客户'") == 1
                  and db.scalar("SELECT COUNT(*) FROM customer_source_details WHERE detail_key='BROWSER-NEW-001'") == 1
                  and db.scalar("SELECT COUNT(*) FROM customer_source_cards c JOIN customers cu "
                                "ON cu.organization_id=c.organization_id AND cu.id=c.customer_id "
                                "WHERE cu.name='浏览器新客户' AND c.source_key='store'") == 1)
            new_customer_id = text(db, "SELECT id FROM customers WHERE name='浏览器新客户'")
            check("browser-imported store summary keeps fixed cumulative values",
                  text(db, "SELECT JSON_UNQUOTE(JSON_EXTRACT(summary_json,'$.member_expiry')) FROM customer_source_cards "
                           "WHERE organization_id=(SELECT organization_id FROM customers WHERE id='" + new_customer_id + "') "
                           "AND customer_id='" + new_customer_id + "' AND source_key='store'") == "2027-06-30"
                  and text(db, "SELECT JSON_UNQUOTE(JSON_EXTRACT(summary_json,'$.member_saved')) FROM customer_source_cards "
                               "WHERE customer_id='" + new_customer_id + "' AND source_key='store'") == "66.00")
            check("the chosen same-name candidate owns the conflict order, not the other candidate",
                  text(db, "SELECT c.customer_id FROM customer_source_details d JOIN customer_source_cards c "
                           "ON c.organization_id=d.organization_id AND c.id=d.card_id "
                           "WHERE d.detail_key='BROWSER-CONFLICT-001'") == company_id
                  and db.scalar("SELECT COUNT(*) FROM customer_source_cards WHERE customer_id='" + personal_id + "' "
                                "AND source_key='store'") == 0)

            # ---- Batch list, real operator and source batch projection.
            status, listing = chapter1.call(base, "GET", "/api/v1/admin/crm/imports?limit=100", admin_token)
            check("administrator can list only the store batches of this import session",
                  status == 200 and listing.get("total", 0) >= 3
                  and all(item["sourceKey"] == "store" for item in listing["items"]))
            by_name = {item["fileName"]: item for item in listing["items"]}
            for file_name in (workbooks["valid"].name, workbooks["conflict"].name):
                item = by_name.get(file_name, {})
                check("confirmed batch shows real operator, source and result: " + file_name,
                      item.get("status") == "confirmed"
                      and item.get("createdBy") == admin_id and item.get("creatorName") == admin_display
                      and item.get("confirmerName") == admin_display
                      and item.get("sourceName") == "商城"
                      and bool(item.get("createdAt")) and bool(item.get("confirmedAt"))
                      and "totals" in item, {k: item.get(k) for k in (
                          "status", "createdBy", "creatorName", "confirmerName", "sourceName", "createdAt",
                          "confirmedAt")})
            failed_item = by_name.get(workbooks["invalid"].name, {})
            check("failed preview is recorded as a batch with its real operator and source",
                  failed_item.get("status") == "failed" and failed_item.get("creatorName") == admin_display
                  and failed_item.get("sourceName") == "商城", failed_item.get("status"))
            allowed_list_keys = {"id", "sourceKey", "sourceName", "status", "fileName", "sheet",
                                 "templateVersion", "createdBy", "creatorName", "createdAt",
                                 "confirmedAt", "confirmerName", "rowVersion", "expiresAt", "totals",
                                 "confirmable"}
            check("batch list projection omits preview rows, plans and mapping",
                  all(set(item) <= allowed_list_keys for item in listing["items"]),
                  sorted({key for item in listing["items"] for key in item} - allowed_list_keys))

            valid_id = by_name[workbooks["valid"].name]["id"]
            status, valid_batch = chapter1.call(base, "GET", "/api/v1/admin/crm/imports/" + valid_id, admin_token)
            check("batch detail keeps the fixed store mapping and real confirmer",
                  status == 200 and valid_batch["mapping"].get("fixedStoreVersion")
                  and len(valid_batch["mapping"].get("fields", [])) == 20
                  and valid_batch.get("confirmerName") == admin_display
                  and valid_batch["result"]["totals"]["createdCustomers"] == 1
                  and valid_batch["result"]["totals"]["createdDetails"] == 1)
            audit_actor = text(db, "SELECT actor_id FROM audit_logs WHERE object_id='" + valid_id
                                   + "' AND action='crm.import.confirmed' ORDER BY created_at DESC LIMIT 1")
            audit_source = text(db, "SELECT JSON_UNQUOTE(JSON_EXTRACT(details_json,'$.sourceKey')) "
                                    "FROM audit_logs WHERE object_id='" + valid_id
                                    + "' AND action='crm.import.confirmed' ORDER BY created_at DESC LIMIT 1")
            check("confirmation audit records the real administrator and the store source",
                  audit_actor == admin_id and audit_source == "store",
                  {"actor": audit_actor, "source": audit_source})

            # ---- Minimal matching-candidate projection and attempted over-reach through import.
            conflict_bytes = workbooks["conflict"].read_bytes()
            status, conflict_batch = chapter1.call(
                base, "POST", "/api/v1/admin/crm/imports", admin_token, key=key("projection-preview"),
                parts=[("file", (workbooks["conflict"].name, conflict_bytes))])
            issue = next((entry for entry in (conflict_batch.get("preview") or {}).get("issues", [])
                          if entry.get("code") == "AMBIGUOUS_CUSTOMER"), None)
            candidates = (issue or {}).get("details", [])
            check("same-name preview exposes only the minimal candidate projection",
                  status == 200 and conflict_batch.get("preview", {}).get("confirmable") is False
                  and issue is not None and len(candidates) == 2
                  and all(set(candidate) == {"id", "name", "kind", "phone", "email"}
                          for candidate in candidates)
                  and {candidate["id"] for candidate in candidates} == {personal_id, company_id}
                  and all(candidate["name"] == AMBIGUOUS_NAME for candidate in candidates),
                  candidates)
            display_customer = (conflict_batch.get("preview", {}).get("customers") or [{}])[0]
            check("preview customer projection excludes profile, task, follow-up and grant data",
                  set(display_customer) == {"userName", "action", "customerId", "kind", "newCustomer",
                                             "rows", "summary", "details", "issues"},
                  sorted(display_customer))

            stale_status, stale_payload = chapter1.call(
                base, "PUT", f"/api/v1/admin/crm/imports/{conflict_batch['id']}/resolutions", admin_token,
                {"resolutions": [{"rowNo": issue["rowNo"] if issue else 2, "customerId": seeded_customer}]},
                key=key("outside-candidate"), match='"' + str(conflict_batch["rowVersion"]) + '"')
            check("administrator cannot resolve a preview to a customer outside the offered candidates",
                  stale_status == 409 and stale_payload.get("code") == "IMPORT_PREVIEW_STALE",
                  {"status": stale_status, "code": stale_payload.get("code")})
            status, after_bad = chapter1.call(
                base, "GET", "/api/v1/admin/crm/imports/" + conflict_batch["id"], admin_token)
            check("rejected out-of-candidate resolution leaves the batch non-confirmable",
                  status == 200 and after_bad.get("confirmable") is False
                  and any(entry.get("code") == "AMBIGUOUS_CUSTOMER"
                          for entry in after_bad.get("preview", {}).get("issues", [])))

            # ---- Administrator must not read customer business or CRM grants through other routes.
            boundary_calls = [
                ("customer list", "GET", "/api/v1/crm/customers", None),
                ("customer detail", "GET", "/api/v1/crm/customers/" + seeded_customer, None),
                ("customer summary", "GET", "/api/v1/crm/summary", None),
                ("grant catalogue", "GET", "/api/v1/crm/grants", None),
                ("grant write", "PUT", "/api/v1/crm/grants",
                 {"employeeId": text(db, "SELECT id FROM users WHERE login_phone='" + EMPLOYEE_PHONE + "'"),
                  "customerId": seeded_customer, "category": "profile", "fieldKey": "name", "action": "read"}),
                ("grant revoke", "DELETE", "/api/v1/crm/grants/not-a-grant", None),
                ("follow-up list", "GET", "/api/v1/crm/customers/" + seeded_customer + "/follow-ups", None),
                ("follow-up create", "POST", "/api/v1/crm/customers/" + seeded_customer + "/follow-ups",
                 {"body": "管理员不应能新增跟进"}),
                ("customer task list", "GET", "/api/v1/crm/customers/" + seeded_customer + "/tasks", None),
                ("customer task detail", "GET", "/api/v1/crm/customers/" + seeded_customer + "/tasks/"
                 + (seeded_task or "missing"), None),
                ("customer contact create", "POST", "/api/v1/crm/customers/" + seeded_customer + "/contacts",
                 {"name": "管理员不应能新增联系人"}),
                ("customer create", "POST", "/api/v1/crm/customers",
                 {"kind": "personal", "name": "管理员不应能新增客户"}),
            ]
            boundary_results = []
            for label, method, path, body in boundary_calls:
                boundary_status, boundary_payload = chapter1.call(
                    base, method, path, admin_token, body, key=key("boundary-" + label) if method != "GET" else None)
                boundary_results.append({"label": label, "status": boundary_status,
                                         "code": boundary_payload.get("code")})
                check("administrator is refused CRM " + label,
                      boundary_status == 403 and boundary_payload.get("code") == "BUSINESS_ROLE_REQUIRED",
                      {"status": boundary_status, "code": boundary_payload.get("code")})
            check("administrator boundary calls leave follow-up and customer data unchanged",
                  db.scalar("SELECT COUNT(*) FROM crm_follow_up_logs WHERE customer_id='"
                             + seeded_customer + "'") == followup_before
                  and db.scalar("SELECT COUNT(*) FROM customers WHERE name='管理员不应能新增客户'") == 0
                  and db.scalar("SELECT COUNT(*) FROM customer_contacts WHERE name='管理员不应能新增联系人'") == 0)

            # The import flow still lists and reads its own batches after those refusals.
            status, listing_after = chapter1.call(base, "GET", "/api/v1/admin/crm/imports?limit=100", admin_token)
            check("administrator keeps the dedicated import flow after boundary checks",
                  status == 200 and any(item["id"] == valid_id for item in listing_after["items"]))
            check("all chapter-two checks passed",
                  all(row["pass"] for row in report["checks"]), {"count": len(report["checks"])})

            OUTPUT.write_text(json.dumps(report, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
            print(f"PASS {len(report['checks'])} checks; output: {OUTPUT}")
            return 0
    finally:
        if os.environ.get("KEEP_SCRATCH_DB") != "1":
            Mysql(None, DEFAULT_OPTION_FILE).server_side(
                f"DROP DATABASE IF EXISTS `{database}`")


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except Exception as error:
        print("FAILED:", error, file=sys.stderr)
        raise
