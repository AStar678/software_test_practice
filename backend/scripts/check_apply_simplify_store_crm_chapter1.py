#!/usr/bin/env python3
"""Real-service acceptance for simplify-store-crm chapter 1.

Creates an isolated V54 demo database, inserts legacy same-name store data, upgrades it through
V55/V56, and exercises the fixed-store grants, summary and administrator-only import over HTTP.
It never points at the normal application database and never prints credentials.
"""
from __future__ import annotations

import datetime as dt
import json
import os
import subprocess
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
import uuid
from pathlib import Path
from zoneinfo import ZoneInfo

from check_helpers import running_database
from crm_workbook_fixture import write_workbook
from migration_precheck import BASE, DEFAULT_OPTION_FILE, Mysql
from prepare_demo import database_env

PORT = 18234
RUNTIME = BASE / ".runtime"
FIXTURES = RUNTIME / "simplify-store-crm-chapter1-fixtures"
OUTPUT = BASE.parent / "audit" / "simplify-store-crm" / "chapter1-acceptance.json"


def call(base, method, path, token=None, body=None, key=None, match=None, parts=None):
    headers = {}
    if token:
        headers["Authorization"] = "Bearer " + token
    if key:
        headers["Idempotency-Key"] = key
    if match:
        headers["If-Match"] = match
    data = None
    if parts is not None:
        boundary = "----storeverify" + uuid.uuid4().hex
        chunks = []
        for field, value in parts:
            if isinstance(value, tuple):
                filename, content = value
                chunks.append(
                    f'--{boundary}\r\nContent-Disposition: form-data; name="{field}"; '
                    f'filename="{filename}"\r\nContent-Type: application/octet-stream\r\n\r\n'.encode()
                    + content + b"\r\n")
            else:
                chunks.append(
                    f'--{boundary}\r\nContent-Disposition: form-data; name="{field}"\r\n\r\n'.encode()
                    + str(value).encode() + b"\r\n")
        chunks.append(f"--{boundary}--\r\n".encode())
        data = b"".join(chunks)
        headers["Content-Type"] = "multipart/form-data; boundary=" + boundary
    elif body is not None:
        headers["Content-Type"] = "application/json"
        data = json.dumps(body, ensure_ascii=False).encode()
    request = urllib.request.Request(base + path, data=data, headers=headers, method=method)
    try:
        with urllib.request.urlopen(request, timeout=60) as response:
            content = response.read()
            return response.status, (json.loads(content) if content else {})
    except urllib.error.HTTPError as error:
        content = error.read()
        try:
            return error.code, json.loads(content)
        except Exception:
            return error.code, {"raw": content.decode(errors="replace")}


def login(base, kind="employee", identifier="13800000001"):
    field = "phone" if kind == "employee" else "accountName"
    return call(base, "POST", "/api/v1/auth/sessions",
                body={"accountType": kind, field: identifier, "password": "111"})


def create_database():
    name = "pandora_store_check_" + uuid.uuid4().hex[:8]
    admin = Mysql(None, DEFAULT_OPTION_FILE)
    admin.server_side(f"CREATE DATABASE `{name}` CHARACTER SET utf8mb4 COLLATE utf8mb4_0900_ai_ci")
    values = database_env()
    for host in ("localhost", "127.0.0.1"):
        admin.server_side(
            f"GRANT SELECT,INSERT,UPDATE,DELETE,CREATE,ALTER,INDEX,REFERENCES,DROP ON `{name}`.* "
            f"TO '{values['PANDORA_DB_USER']}'@'{host}'")
    admin.server_side("FLUSH PRIVILEGES")
    return name


def seed_legacy(name):
    values = database_env()
    env = {**os.environ, **values,
           "PANDORA_DB_URL": f"jdbc:mysql://127.0.0.1:13306/{name}?connectionTimeZone=UTC&"
                             "forceConnectionTimeZoneToSession=true&allowPublicKeyRetrieval=true&sslMode=DISABLED",
           "PANDORA_PORT": str(PORT), "PANDORA_BIND_ADDRESS": "127.0.0.1", "PANDORA_SEED": "true",
           "PANDORA_WORKER_ENABLED": "false", "PANDORA_DEMO_PASSWORD": "111"}
    log = RUNTIME / "simplify-store-crm-v54-seed.log"
    args = ["java", "-jar", "target/pandora-backend-0.1.0.jar", "--spring.flyway.target=54",
            f"--pandora.demo-target={name}", "--pandora.demo-marker=store-ch1-check",
            "--pandora.demo-initialize=true", "--pandora.worker.initial-delay-ms=3600000",
            "--pandora.worker.delay-ms=3600000"]
    with log.open("w") as output:
        process = subprocess.Popen(args, env=env, cwd=BASE, stdout=output, stderr=subprocess.STDOUT)
        try:
            for _ in range(180):
                if process.poll() is not None:
                    break
                try:
                    if urllib.request.urlopen(f"http://127.0.0.1:{PORT}/health", timeout=1).status == 200:
                        break
                except OSError:
                    pass
                time.sleep(.5)
            else:
                raise RuntimeError("V54 demo seed timed out")
            if process.poll() is not None:
                raise RuntimeError("V54 demo seed failed; see " + str(log))
        finally:
            if process.poll() is None:
                process.terminate()
                try:
                    process.wait(10)
                except subprocess.TimeoutExpired:
                    process.kill()
                    process.wait()


def add_legacy_store_rows(name):
    db = Mysql(name, DEFAULT_OPTION_FILE)
    org = db.rows("SELECT id FROM organizations LIMIT 1")[0][0]
    customer = db.rows("SELECT id FROM customers WHERE name='青禾文创'")[0][0]
    employee = db.rows("SELECT id FROM users WHERE display_name='亚里士多德'")[0][0]
    founder = db.rows(f"SELECT founder_employee_id FROM organizations WHERE id='{org}'")[0][0]
    source = "pc_storex"
    db.server_side(f"INSERT INTO customer_sources(source_key,name,display_order,active) "
                   f"VALUES('{source}','商城',90,1)")
    db.server_side(f"INSERT INTO organization_customer_sources(organization_id,source_key,display_name) "
                   f"VALUES('{org}','{source}','商城')")
    fields = [("col_saved", "会员权益已省金额", "summary"), ("col_activity", "活动参与次数", "summary"),
              ("col_expiry", "会员到期日", "summary"), ("col_order", "订单编号", "detail"),
              ("col_goods", "商品信息", "detail"), ("col_paid", "实付金额", "detail"),
              ("col_time", "下单时间", "detail"), ("col_status", "支付状态", "detail"),
              ("col_orderstatus", "订单状态", "detail")]
    for index, (key, header, section) in enumerate(fields):
        db.server_side(
            f"INSERT INTO customer_source_fields(source_key,field_key,header_name,display_label,value_type,"
            f"section,display_order,read_only,matching_key,detail_key,required,import_column,active) "
            f"VALUES('{source}','{key}','{header}','{header}','text','{section}',{index},0,0,0,0,1,1)")
    business_date = dt.date.fromisoformat(db.rows("SELECT business_date FROM demo_database_identity")[0][0])
    expiry = business_date + dt.timedelta(days=180)
    duplicate_order_date = business_date - dt.timedelta(days=5)
    card = "legacy-store-card-1"
    db.server_side(
        f"INSERT INTO customer_source_cards(organization_id,id,customer_id,source_key,summary_json,created_by) "
        f"VALUES('{org}','{card}','{customer}','{source}',"
        f"'{{\"col_saved\":\"80.00\",\"col_activity\":2,\"col_expiry\":\"{expiry}\"}}','{founder}')")
    new_order_time = business_date.isoformat() + "T09:00:00"
    # Explicit historical non-store data keeps this fixture useful with the current, store-only seed.
    db.server_side(
        f"INSERT INTO customer_source_cards(organization_id,id,customer_id,source_key,summary_json,created_by) "
        f"VALUES('{org}','legacy-annual-card','{customer}','annual_pass',"
        f"'{{\"membership_type\":\"历史演示年卡\"}}','{founder}')")
    legacy_details = [
        ("legacy-store-detail-duplicate", "DEMO-ORDER-001",
         '{"col_order":"DEMO-ORDER-001","col_goods":"演出画册","col_paid":"128.00",'
         f'"col_time":"{duplicate_order_date}T10:00:00","col_status":"已支付","col_orderstatus":"已完成"}}'),
        ("legacy-store-detail-new", "DEMO-ORDER-003",
         '{"col_order":"DEMO-ORDER-003","col_goods":"联名礼盒","col_paid":"200.00",'
         f'"col_time":"{new_order_time}","col_status":"已支付","col_orderstatus":"待发货"}}')]
    for detail_id, key, data in legacy_details:
        db.server_side(
            f"INSERT INTO customer_source_details(organization_id,id,card_id,detail_key,data_json,created_by) "
            f"VALUES('{org}','{detail_id}','{card}','{key}','{data}','{founder}')")
    db.server_side(f"INSERT INTO crm_source_customer_aliases(organization_id,source_key,source_name,customer_id,"
                   f"created_by) VALUES('{org}','{source}','旧青禾','{customer}','{founder}')")
    db.server_side(
        f"INSERT INTO crm_field_grants(id,organization_id,employee_id,customer_id,category,source_key,field_key,"
        f"action,effective_from,expires_at,granted_by) VALUES('legacy-grant-store-saved','{org}','{employee}',"
        f"'{customer}','source','{source}','col_saved','read',DATE_SUB(UTC_TIMESTAMP(6),INTERVAL 1 DAY),"
        f"DATE_ADD(UTC_TIMESTAMP(6),INTERVAL 30 DAY),'{founder}')")
    db.server_side(
        f"INSERT INTO crm_field_grants(id,organization_id,employee_id,customer_id,category,source_key,field_key,"
        f"action,effective_from,expires_at,granted_by) VALUES('legacy-grant-annual','{org}','{employee}',"
        f"'{customer}','source','annual_pass','membership_type','read',DATE_SUB(UTC_TIMESTAMP(6),INTERVAL 1 DAY),"
        f"DATE_ADD(UTC_TIMESTAMP(6),INTERVAL 30 DAY),'{founder}')")
    db.server_side(
        f"INSERT INTO crm_field_grants(id,organization_id,employee_id,customer_id,category,source_key,field_key,"
        f"action,effective_from,granted_by) VALUES('legacy-grant-report','{org}','{employee}',NULL,'report',"
        f"'','','read',DATE_SUB(UTC_TIMESTAMP(6),INTERVAL 1 DAY),'{founder}')")


def add_collision_rows(db):
    org, employee, customer, founder = db.rows(
        "SELECT organization_id,employee_id,customer_id,granted_by FROM crm_field_grants "
        "WHERE id='legacy-grant-store-saved'")[0]
    # Three interval shapes: active legacy, active canonical, and overlapping windows.
    for key, old_key, canonical_start, canonical_end, legacy_start, legacy_end in [
        ("member_saved", "col_saved", -60, -31, -1, 30),
        ("activity_count", "col_activity", -1, 30, -60, -31),
        ("member_expiry", "col_expiry", -10, 10, -5, 30),
    ]:
        for prefix, source, field, start, end in [
            ("canonical", "store", key, canonical_start, canonical_end),
            ("legacy", "pc_storex", old_key, legacy_start, legacy_end),
        ]:
            if prefix == "legacy" and key == "member_saved":
                continue
            db.server_side(
                "INSERT INTO crm_field_grants(id,organization_id,employee_id,customer_id,category,source_key,"
                "field_key,action,effective_from,expires_at,granted_by) VALUES("
                f"'{prefix}-{key}','{org}','{employee}','{customer}','source','{source}','{field}','read',"
                f"TIMESTAMPADD(DAY,{start},UTC_TIMESTAMP(6)),TIMESTAMPADD(DAY,{end},UTC_TIMESTAMP(6)),'{founder}')")
    card = db.rows(f"SELECT id FROM customer_source_cards WHERE customer_id='{customer}' AND source_key='store'")[0][0]
    db.server_side(
        "INSERT INTO customer_source_details(organization_id,id,card_id,detail_key,data_json,created_by,deleted_at,deleted_by) "
        f"VALUES('{org}','canonical-deleted-probe','{card}','DEMO-ORDER-003',"
        f"JSON_OBJECT('order_no','DEMO-ORDER-003'),'{founder}',UTC_TIMESTAMP(6),'{founder}')")
    # A live target row whose stored key differs from its business order number.
    db.server_side(f"UPDATE customer_source_details SET detail_key='old-order-key' WHERE card_id='{card}' "
                   "AND detail_key='DEMO-ORDER-002'")


def check_migration_conflicts(database, db, check):
    def refuse(label, message):
        before = db.rows("SELECT id,customer_id,source_key,summary_json FROM customer_source_cards ORDER BY id")
        details = db.rows("SELECT id,card_id,detail_key,data_json FROM customer_source_details ORDER BY id")
        grants = db.rows("SELECT id,source_key,field_key,effective_from,expires_at FROM crm_field_grants ORDER BY id")
        alias_query = ("SELECT organization_id,source_key,source_name,customer_id,created_by,created_at,updated_at "
                       "FROM crm_source_customer_aliases ORDER BY organization_id,source_key,source_name")
        aliases = db.rows(alias_query)
        log = RUNTIME / (label + ".log")
        try:
            with running_database(database, PORT, log):
                raise AssertionError("conflicting migration unexpectedly started")
        except RuntimeError:
            check(label, message in log.read_text()
                  and before == db.rows("SELECT id,customer_id,source_key,summary_json FROM customer_source_cards ORDER BY id")
                  and details == db.rows("SELECT id,card_id,detail_key,data_json FROM customer_source_details ORDER BY id")
                  and grants == db.rows("SELECT id,source_key,field_key,effective_from,expires_at FROM crm_field_grants ORDER BY id")
                  and aliases == db.rows(alias_query))
        # This is the isolated fixture's failed Flyway history entry; clear it to simulate repair
        # after correcting the original records, before retrying the unchanged migration.
        db.server_side("DELETE FROM flyway_schema_history WHERE version='55' AND success=0")

    db.server_side("UPDATE customer_source_cards SET summary_json=JSON_SET(summary_json,'$.col_activity',3) "
                   "WHERE id='legacy-store-card-1'")
    refuse("migration refuses conflicting customer cumulative values without changes", "Conflicting store values")
    db.server_side("UPDATE customer_source_cards SET summary_json=JSON_SET(summary_json,'$.col_activity',2) "
                   "WHERE id='legacy-store-card-1'")
    customer = db.rows("SELECT customer_id FROM customer_source_cards WHERE id='legacy-store-card-1'")[0][0]
    other = db.rows("SELECT id FROM customers WHERE name='林舟'")[0][0]
    db.server_side(f"UPDATE customer_source_cards SET customer_id='{other}',summary_json=JSON_OBJECT() "
                   "WHERE id='legacy-store-card-1'")
    refuse("migration refuses ambiguous order ownership without changes", "Conflicting store order ownership")
    expiry = dt.date.fromisoformat(db.rows("SELECT business_date FROM demo_database_identity")[0][0]) + dt.timedelta(days=180)
    db.server_side(f"UPDATE customer_source_cards SET customer_id='{customer}',"
                   f"summary_json=JSON_OBJECT('col_saved','80.00','col_activity',2,'col_expiry','{expiry}') "
                   "WHERE id='legacy-store-card-1'")
    db.server_side(
        "INSERT INTO crm_source_customer_aliases(organization_id,source_key,source_name,customer_id,created_by) "
        "SELECT a.organization_id,'store',a.source_name,c.id,a.created_by "
        "FROM crm_source_customer_aliases a JOIN customers c ON c.organization_id=a.organization_id "
        "WHERE a.source_key='pc_storex' AND a.source_name='旧青禾' AND c.name='林舟'")
    refuse("migration refuses ambiguous historical aliases without changes", "Conflicting store alias ownership")
    alias_log = (RUNTIME / "migration refuses ambiguous historical aliases without changes.log").read_text()
    check("historical alias conflict identifies both original mappings for correction",
          all(value in alias_log for value in ("旧青禾", "source=pc_storex, customer=" + customer,
                                               "source=store, customer=" + other)))
    db.server_side(f"UPDATE crm_source_customer_aliases SET customer_id='{customer}' "
                   "WHERE source_key='store' AND source_name='旧青禾'")
    # Distinct exact names were valid in separate historical sources, even under the old collation.
    for source, name, owner in [
        ("store", "CaseAlias", customer), ("pc_storex", "casealias", customer),
        ("store", "OwnerAlias", other), ("pc_storex", "owneralias", customer),
        ("store", "FreshAlias", customer), ("annual_pass", "旧青禾", other),
    ]:
        db.server_side(
            "INSERT INTO crm_source_customer_aliases(organization_id,source_key,source_name,customer_id,created_by) "
            f"SELECT organization_id,'{source}','{name}','{owner}',created_by "
            "FROM customer_source_cards WHERE id='legacy-store-card-1'")


def main():
    RUNTIME.mkdir(exist_ok=True)
    FIXTURES.mkdir(exist_ok=True)
    OUTPUT.parent.mkdir(parents=True, exist_ok=True)
    report = {"updated": dt.datetime.now(dt.timezone.utc).isoformat(), "checks": []}

    def check(name, condition, evidence=None):
        report["checks"].append({"check": name, "pass": bool(condition), "evidence": evidence})
        print(("PASS " if condition else "FAIL ") + name, flush=True)
        if not condition:
            raise AssertionError(name)

    database = create_database()
    print("scratch database:", database, flush=True)
    (RUNTIME / "simplify-store-crm-chapter1-db.txt").write_text(database + "\n")
    seed_legacy(database)
    add_legacy_store_rows(database)
    legacy = Mysql(database, DEFAULT_OPTION_FILE)
    add_collision_rows(legacy)
    check_migration_conflicts(database, legacy, check)
    preserved = {
        "customers": legacy.rows("SELECT id,name,kind FROM customers ORDER BY id"),
        "contacts": legacy.rows("SELECT id,customer_id,name,phone,email FROM customer_contacts ORDER BY id"),
        "followUps": legacy.rows("SELECT id,customer_id,body,author_id FROM crm_follow_up_logs ORDER BY id"),
        "taskLinks": legacy.rows("SELECT task_id,id,customer_id FROM task_versions "
                                 "WHERE customer_id IS NOT NULL ORDER BY task_id,id"),
    }

    with running_database(database, PORT, RUNTIME / "simplify-store-crm-chapter1-service.log"):
        db = Mysql(database, DEFAULT_OPTION_FILE)
        check("V55/V56/V57 migrate successfully",
              db.rows("SELECT version FROM flyway_schema_history WHERE version IN ('55','56','57') "
                      "AND success=1 ORDER BY version") == [["55"], ["56"], ["57"]])
        check("disjoint grants preserve the active identity and original intervals",
              db.rows("SELECT id FROM crm_field_grants WHERE id IN "
                      "('legacy-grant-store-saved','canonical-member_saved','canonical-activity_count','legacy-activity_count') "
                      "ORDER BY id") == [["canonical-activity_count"], ["legacy-grant-store-saved"]]
              and db.scalar("SELECT COUNT(*) FROM crm_field_grants WHERE id IN "
                            "('legacy-grant-store-saved','canonical-activity_count') "
                            "AND effective_from>DATE_SUB(UTC_TIMESTAMP(6),INTERVAL 2 DAY) "
                            "AND expires_at>DATE_ADD(UTC_TIMESTAMP(6),INTERVAL 29 DAY)") == 2
              and db.scalar("SELECT COUNT(*) FROM crm_grant_audit WHERE id IN "
                            "('legacy-grant-store-saved','canonical-member_saved','canonical-activity_count','legacy-activity_count')") == 4)
        check("overlapping store grant windows merge continuously",
              db.scalar("SELECT COUNT(*) FROM crm_field_grants WHERE id='canonical-member_expiry' "
                        "AND effective_from<DATE_SUB(UTC_TIMESTAMP(6),INTERVAL 9 DAY) "
                        "AND expires_at>DATE_ADD(UTC_TIMESTAMP(6),INTERVAL 29 DAY)") == 1)
        check("live legacy order replaces occupied tombstone with audit evidence",
              db.scalar("SELECT COUNT(*) FROM customer_source_details WHERE id='legacy-store-detail-new' "
                        "AND detail_key='DEMO-ORDER-003' AND deleted_at IS NULL") == 1
              and db.scalar("SELECT COUNT(*) FROM crm_record_audit WHERE object_id='canonical-deleted-probe' "
                            "AND JSON_EXTRACT(snapshot_json,'$.deletedAt') IS NOT NULL") == 1
              and db.scalar("SELECT COUNT(*) FROM customer_source_details WHERE detail_key='old-order-key'") == 0)
        # Keep the original permission projection checks isolated to their one granted field.
        db.server_side("DELETE FROM crm_field_grants WHERE id IN ('canonical-activity_count','canonical-member_expiry')")
        check("only the store source is active", db.rows(
            "SELECT source_key FROM customer_sources WHERE active=1") == [["store"]])
        check("store import columns remain available while grantable fields stay fixed",
              db.scalar("SELECT COUNT(*) FROM customer_source_fields WHERE source_key='store' AND active=1") == 20
              and db.scalar("SELECT COUNT(*) FROM crm_field_grants WHERE category='report'") == 0)
        check("legacy same-name store card is merged into the customer identity",
              db.scalar("SELECT COUNT(*) FROM customer_source_cards WHERE customer_id="
                        "'97aba1ef-c1d9-36c0-8949-c110c41e6429' AND source_key='store'") == 1)
        check("legacy duplicate order is deduplicated and canonical keys are restored",
              db.scalar("SELECT COUNT(*) FROM customer_source_details d JOIN customer_source_cards c "
                        "ON c.organization_id=d.organization_id AND c.id=d.card_id WHERE c.source_key='store' "
                        "AND c.customer_id='97aba1ef-c1d9-36c0-8949-c110c41e6429'") == 3
              and db.scalar("SELECT COUNT(*) FROM customer_source_details d JOIN customer_source_cards c "
                            "ON c.organization_id=d.organization_id AND c.id=d.card_id WHERE c.source_key='store' "
                            "AND c.customer_id='97aba1ef-c1d9-36c0-8949-c110c41e6429' AND d.detail_key='DEMO-ORDER-001'") == 1
              and db.scalar("SELECT COUNT(*) FROM customer_source_details d JOIN customer_source_cards c "
                            "ON c.organization_id=d.organization_id AND c.id=d.card_id WHERE c.source_key='store' "
                            "AND c.customer_id='97aba1ef-c1d9-36c0-8949-c110c41e6429' "
                            "AND JSON_CONTAINS_PATH(d.data_json,'one','$.col_saved','$.col_order','$.col_status')") == 0
              and db.scalar("SELECT COUNT(*) FROM customer_source_details d JOIN customer_source_cards c "
                            "ON c.organization_id=d.organization_id AND c.id=d.card_id WHERE c.source_key='store' "
                            "AND c.customer_id='97aba1ef-c1d9-36c0-8949-c110c41e6429' "
                            "AND d.detail_key=JSON_UNQUOTE(JSON_EXTRACT(d.data_json,'$.order_no'))") == 3)
        check("legal store field grants are normalized and other-source/report grants retired",
              db.scalar("SELECT COUNT(*) FROM crm_field_grants WHERE category='source' "
                        "AND source_key='store' AND field_key='member_saved'") == 1
              and db.scalar("SELECT COUNT(*) FROM crm_field_grants WHERE source_key IN "
                            "('annual_pass','pc_storex') OR category='report'") == 0)
        check("customer, contact, follow-up and task identities are preserved",
              preserved["customers"] and preserved["contacts"] and preserved["followUps"]
              and preserved["taskLinks"]
              and db.rows("SELECT id,name,kind FROM customers ORDER BY id") == preserved["customers"]
              and db.rows("SELECT id,customer_id,name,phone,email FROM customer_contacts ORDER BY id")
                  == preserved["contacts"]
              and db.rows("SELECT id,customer_id,body,author_id FROM crm_follow_up_logs ORDER BY id")
                  == preserved["followUps"]
              and db.rows("SELECT task_id,id,customer_id FROM task_versions "
                          "WHERE customer_id IS NOT NULL ORDER BY task_id,id") == preserved["taskLinks"],
              {"taskLinks": len(preserved["taskLinks"]), "customers": len(preserved["customers"])})

        base = f"http://127.0.0.1:{PORT}"
        sf, founder = login(base)
        se, employee = login(base, identifier="13800000004")
        sa, admin = login(base, "admin", "admin")
        check("founder, employee and administrator can sign in", sf == se == sa == 200)
        ft, et, at = founder["token"], employee["token"], admin["token"]
        employee_id = employee["user"]["id"]
        customer_id = "97aba1ef-c1d9-36c0-8949-c110c41e6429"
        business_date = dt.date.fromisoformat(db.rows("SELECT business_date FROM demo_database_identity")[0][0])

        status, summary = call(base, "GET", "/api/v1/crm/summary", ft)
        check("CRM catalogue exposes only store and fixed grantable fields",
              status == 200
              and [s["key"] for s in summary["categories"]["source"]] == ["store"]
              and len(summary["categories"]["source"][0]["fields"]) == 11)
        check("CRM categories no longer include reports",
              set(summary["categories"]) == {"profile", "contact", "source", "customer_task", "follow_up"})
        status, grants = call(base, "GET", "/api/v1/crm/grants", ft)
        check("grant page lists one store source with 11 fixed fields",
              status == 200 and [s["key"] for s in grants["sources"]] == ["store"]
              and len(grants["sources"][0]["fields"]) == 11)
        for label, payload in [
            ("non-grantable store column", {"employeeId": employee_id, "customerId": customer_id,
             "category": "source", "sourceKey": "store", "fieldKey": "serial_no", "action": "read"}),
            ("non-store source", {"employeeId": employee_id, "customerId": customer_id,
             "category": "source", "sourceKey": "annual_pass", "fieldKey": "membership_type", "action": "read"}),
            ("retired report", {"employeeId": employee_id, "customerId": customer_id,
             "category": "report", "action": "read"})]:
            status, result = call(base, "PUT", "/api/v1/crm/grants", ft, payload,
                                  key="invalid-grant-" + uuid.uuid4().hex[:12])
            check("grant rejects " + label, status == 400 and result.get("code") == "INVALID_INPUT", result)

        status, detail = call(base, "GET", f"/api/v1/crm/customers/{customer_id}", ft)
        store = detail["storeSummary"]
        check("customer detail is a flat store summary without source/record arrays",
              status == 200 and "sources" not in detail and "latestOrderStatus" not in detail
              and detail.get("kind") == "company")
        check("founder sees normalized cumulative and paid-order totals",
              store["memberSaved"] == "80.00" and store["activityCount"] == 2
              and store["paidOrderCount"] == 3 and store["paidTotal"] == "384.00"
              and store["latestOrder"]["goodsInfo"] == "联名礼盒", store)
        status, detail = call(base, "GET", f"/api/v1/crm/customers/{customer_id}", et)
        check("employee starts with only the explicitly granted store field",
              status == 200 and detail["storeSummary"].get("memberSaved") == "80.00"
              and "paidOrderCount" not in detail["storeSummary"]
              and "memberExpiry" not in detail["storeSummary"],
              detail["storeSummary"])
        for field in ("member_expiry", "pay_status", "ordered_at", "goods_info", "order_status"):
            status, result = call(base, "PUT", "/api/v1/crm/grants", ft,
                                  {"employeeId": employee_id, "customerId": customer_id, "category": "source",
                                   "sourceKey": "store", "fieldKey": field, "action": "read"},
                                  key="grant-" + uuid.uuid4().hex[:20])
            check("grant store field " + field, status == 200, result)
        status, detail = call(base, "GET", f"/api/v1/crm/customers/{customer_id}", et)
        check("summary appears only after every calculation dependency is readable",
              detail["storeSummary"].get("memberExpiry") == (business_date + dt.timedelta(days=180)).isoformat()
              and detail["storeSummary"].get("paidOrderCount") == 3
              and detail["storeSummary"].get("paidTotal") == "384.00"
              and detail["storeSummary"].get("latestOrderAt") == business_date.isoformat() + "T09:00:00"
              and detail["storeSummary"]["latestOrder"] ==
                  {"goodsInfo": "联名礼盒", "paidAmount": "200.00", "orderStatus": "待发货"},
              detail["storeSummary"])

        for label, method, path, actor, body in [
            ("membership", "POST", f"/api/v1/crm/customers/{customer_id}/memberships", ft, {}),
            ("source card", "PUT", f"/api/v1/crm/customers/{customer_id}/sources/store", ft, {}),
            ("customer audit", "GET", f"/api/v1/crm/customers/{customer_id}/audit", ft, None)]:
            status, result = call(base, method, path, actor, body)
            check("retired CRM route has no handler: " + label, status == 404, result)
        status, result = call(base, "GET", "/api/v1/crm/customers", at)
        check("administrator cannot read the CRM customer API", status == 403, result)

        headers = ["商品信息", "实付金额", "订单状态", "下单时间", "支付状态", "会员到期日", "会员备注",
                   "会员权益已省金额", "活动参与次数", "未中奖次数", "用户名称", "订单编号"]
        rows = [headers,
                ["验收画册", "100.00", "已完成", "2026-12-01T10:00:00", "已支付", "2027-12-31",
                 "验收会员", "80.00", "3", "0", "商城验收客户", "VERIFY-A-001"],
                ["验收礼盒", "200.00", "待发货", "2026-12-02T11:30:00", "已支付", "2027-12-31",
                 "验收会员", "80.00", "3", "0", "商城验收客户", "VERIFY-A-002"]]
        workbook = write_workbook(FIXTURES / "accept.xlsx", [("订单", rows)])
        status, batch = call(base, "POST", "/api/v1/admin/crm/imports", at, key="preview-accept-0001",
                             parts=[("file", (workbook.name, workbook.read_bytes()))])
        check("admin preview recognizes reordered headers without configuration",
              status == 200 and batch["status"] == "preview" and batch["confirmable"]
              and batch["preview"]["totals"]["newCustomers"] == 1
              and batch["preview"]["totals"]["newDetails"] == 2, batch.get("preview", {}).get("totals"))
        batch_id, expected_version = batch["id"], batch["rowVersion"]
        status, batch = call(base, "PUT", f"/api/v1/admin/crm/imports/{batch_id}/resolutions", at,
                             {"resolutions": [{"rowNo": 2, "newCustomerKind": "company"}]},
                             key="resolve-accept-0001", match=f'"{expected_version}"')
        check("new customer type is resolved in preview", status == 200 and batch["confirmable"]
              and batch["preview"]["customers"][0]["kind"] == "company")
        status, confirmed = call(base, "POST", f"/api/v1/admin/crm/imports/{batch_id}/confirm", at, {},
                                 key="confirm-accept-0001", match=f'"{batch["rowVersion"]}"')
        check("confirmation writes two deduplicated paid orders and one store card",
              status == 200 and confirmed["status"] == "confirmed"
              and confirmed["result"]["totals"]["createdCustomers"] == 1
              and confirmed["result"]["totals"]["createdDetails"] == 2, confirmed.get("result", {}).get("totals"))
        status, replay = call(base, "POST", f"/api/v1/admin/crm/imports/{batch_id}/confirm", at, {},
                              key="confirm-accept-0001", match=f'"{batch["rowVersion"]}"')
        check("same idempotency key replays the confirmation without rewriting",
              status == 200 and replay["result"]["totals"] == confirmed["result"]["totals"])
        status, result = call(base, "POST", f"/api/v1/admin/crm/imports/{batch_id}/confirm", at, {},
                              key="confirm-accept-0002", match=f'"{batch["rowVersion"]}"')
        check("new key cannot confirm an already confirmed batch",
              status == 409 and result.get("code") == "IMPORT_ALREADY_CONFIRMED", result)
        created = db.rows("SELECT id FROM customers WHERE name='商城验收客户' AND organization_id="
                          "(SELECT organization_id FROM crm_import_batches WHERE id='" + batch_id + "')")[0][0]
        status, detail = call(base, "GET", "/api/v1/crm/customers/" + created, ft)
        store = detail["storeSummary"]
        check("imported cumulative values are counted once and orders are summed once",
              store["memberSaved"] == "80.00" and store["activityCount"] == 3 and store["noWinCount"] == 0
              and store["paidOrderCount"] == 2 and store["paidTotal"] == "300.00"
              and store["latestOrder"]["goodsInfo"] == "验收礼盒", store)
        status, again = call(base, "POST", "/api/v1/admin/crm/imports", at, key="preview-accept-0002",
                             parts=[("file", (workbook.name, workbook.read_bytes()))])
        check("reimport preview is entirely unchanged",
              status == 200 and again["confirmable"] and again["preview"]["totals"]["newCustomers"] == 0
              and again["preview"]["totals"]["newDetails"] == 0
              and again["preview"]["totals"]["unchangedDetails"] == 2,
              again.get("preview", {}).get("totals"))
        status, replayed = call(base, "POST", f"/api/v1/admin/crm/imports/{again['id']}/confirm", at, {},
                                key="confirm-accept-0002", match=f'"{again["rowVersion"]}"')
        check("reimport confirmation creates no duplicate detail",
              status == 200 and replayed["result"]["totals"]["createdDetails"] == 0
              and replayed["result"]["totals"]["updatedDetails"] == 0
              and db.scalar("SELECT COUNT(*) FROM customer_source_details d JOIN customer_source_cards c "
                            "ON c.organization_id=d.organization_id AND c.id=d.card_id "
                            "WHERE c.customer_id='" + created + "'") == 2,
              replayed.get("result", {}).get("totals"))

        sources_before = db.scalar("SELECT COUNT(*) FROM customer_sources")
        fields_before = db.scalar("SELECT COUNT(*) FROM customer_source_fields")
        status, rejected = call(base, "POST", "/api/v1/admin/crm/imports", at, key="preview-old-params-01",
                                parts=[("file", (workbook.name, workbook.read_bytes())),
                                       ("sourceKey", "annual_pass"), ("nameColumn", "用户名称")])
        check("old source/mapping parameters are rejected without creating catalogue rows",
              status == 400 and rejected.get("code") == "FIXED_STORE_IMPORT_REQUIRED"
              and db.scalar("SELECT COUNT(*) FROM customer_sources") == sources_before
              and db.scalar("SELECT COUNT(*) FROM customer_source_fields") == fields_before, rejected)
        status, bad = call(base, "POST", "/api/v1/admin/crm/imports", at, key="preview-missing-0001",
                           parts=[("file", ("missing.xlsx", write_workbook(
                               FIXTURES / "missing.xlsx", [("订单", [["用户名称", "商品信息"], ["无订单客户", "画册"]])]
                           ).read_bytes()))])
        check("missing required order header fails preview", status == 200 and bad["status"] == "failed"
              and any(i.get("code") == "MISSING_COLUMN" and i.get("field") == "order_no"
                      for i in bad["error"]["issues"]), bad.get("error"))
        status, duplicate = call(base, "POST", "/api/v1/admin/crm/imports", at, key="preview-dup-header-001",
                                 parts=[("file", ("duplicate.xlsx", write_workbook(
                                     FIXTURES / "duplicate.xlsx", [("订单", [["用户名称", "订单编号", "订单编号"],
                                                                             ["重复表头客户", "DUP-1", "DUP-2"]])]
                                 ).read_bytes()))])
        check("duplicate header fails preview", status == 200 and duplicate["status"] == "failed"
              and any(i.get("code") == "DUPLICATE_HEADER" for i in duplicate["error"]["issues"]),
              duplicate.get("error"))
        status, unknown = call(base, "POST", "/api/v1/admin/crm/imports", at, key="preview-unknown-col-01",
                               parts=[("file", ("unknown.xlsx", write_workbook(
                                   FIXTURES / "unknown.xlsx", [("订单", [["用户名称", "订单编号", "神秘列"],
                                                                     ["未知列验收客户", "VERIFY-UNKNOWN-1", "忽略我"]])]
                               ).read_bytes()))])
        check("unknown header is only a warning and creates no source/field",
              status == 200 and unknown["status"] == "preview"
              and any(i.get("code") == "UNKNOWN_COLUMN" for i in unknown["preview"]["warnings"])
              and db.scalar("SELECT COUNT(*) FROM customer_sources") == sources_before
              and db.scalar("SELECT COUNT(*) FROM customer_source_fields") == fields_before, unknown.get("preview", {}).get("warnings"))
        invalid = FIXTURES / "invalid.xlsx"
        invalid.write_bytes(b"not an excel workbook")
        status, result = call(base, "POST", "/api/v1/admin/crm/imports", at, key="preview-invalid-file01",
                              parts=[("file", (invalid.name, invalid.read_bytes()))])
        check("invalid workbook bytes are rejected", status == 400, result)
        def upload(label, rows):
            book = write_workbook(FIXTURES / (label + ".xlsx"), [("订单", rows)])
            return call(base, "POST", "/api/v1/admin/crm/imports", at, key="preview-" + label,
                        parts=[("file", (book.name, book.read_bytes()))])

        def confirm(label, batch):
            return call(base, "POST", f"/api/v1/admin/crm/imports/{batch['id']}/confirm", at, {},
                        key="confirm-" + label, match=f'"{batch["rowVersion"]}"')

        check("resolved historical aliases consolidate to the intended identity",
              db.rows("SELECT source_key,customer_id FROM crm_source_customer_aliases WHERE source_name='旧青禾'")
              == [["store", customer_id]])
        alias_sheet = [["用户名称", "订单编号", "支付状态", "实付金额"],
                       ["旧青禾", "VERIFY-LEGACY-ALIAS-001", "已支付", "123"]]
        status, historical = upload("historical-alias", alias_sheet)
        check("corrected historical alias previews the intended customer",
              status == 200 and historical["confirmable"]
              and [c["customerId"] for c in historical["preview"]["customers"]] == [customer_id])
        check("corrected historical alias confirms the intended order ownership",
              confirm("historical-alias", historical)[0] == 200
              and db.rows("SELECT c.customer_id FROM customer_source_details d JOIN customer_source_cards c "
                          "ON d.organization_id=c.organization_id AND d.card_id=c.id "
                          "WHERE d.detail_key='VERIFY-LEGACY-ALIAS-001'") == [[customer_id]])
        status, repeated_alias = upload("historical-alias-repeat", alias_sheet)
        check("corrected historical alias reimport is unchanged",
              status == 200 and repeated_alias["confirmable"]
              and repeated_alias["preview"]["totals"]["unchangedDetails"] == 1
              and confirm("historical-alias-repeat", repeated_alias)[0] == 200)
        status, stale_alias = upload("historical-alias-stale", alias_sheet)
        check("historical alias produces a fresh confirmable preview", status == 200 and stale_alias["confirmable"])
        other_customer = db.rows("SELECT id FROM customers WHERE name='林舟'")[0][0]
        db.server_side(f"UPDATE crm_source_customer_aliases SET customer_id='{other_customer}' "
                       "WHERE source_key='store' AND source_name='旧青禾'")
        status, stale_result = confirm("historical-alias-stale", stale_alias)
        check("changed historical alias rejects stale confirmation without moving the order",
              status == 409 and stale_result.get("code") == "IMPORT_PREVIEW_STALE"
              and db.rows("SELECT c.customer_id FROM customer_source_details d JOIN customer_source_cards c "
                          "ON d.organization_id=c.organization_id AND d.card_id=c.id "
                          "WHERE d.detail_key='VERIFY-LEGACY-ALIAS-001'") == [[customer_id]])
        db.server_side(f"UPDATE crm_source_customer_aliases SET customer_id='{customer_id}' "
                       "WHERE source_key='store' AND source_name='旧青禾'")

        exact_aliases = [["CaseAlias", customer_id], ["casealias", customer_id],
                         ["OwnerAlias", other_customer], ["owneralias", customer_id]]
        alias_query = ("SELECT source_name,customer_id FROM crm_source_customer_aliases WHERE source_key='store' "
                       "AND source_name IN ('CaseAlias','casealias','OwnerAlias','owneralias') ORDER BY BINARY source_name")
        check("migration preserves all exact case variants and retires non-store aliases",
              db.rows(alias_query) == sorted(exact_aliases)
              and db.scalar("SELECT COUNT(*) FROM crm_source_customer_aliases WHERE source_key<>'store'") == 0)
        customer_count = db.scalar("SELECT COUNT(*) FROM customers")
        for index, (name, owner) in enumerate(exact_aliases):
            order = f"VERIFY-CASE-ALIAS-{index}"
            status, case_batch = upload(f"case-alias-{index}", [alias_sheet[0], [name, order, "已支付", "123"]])
            check("exact historical name matches its intended customer: " + name,
                  status == 200 and case_batch["confirmable"]
                  and [c["customerId"] for c in case_batch["preview"]["customers"]] == [owner])
            check("exact historical name confirms its intended order: " + name,
                  confirm(f"case-alias-{index}", case_batch)[0] == 200
                  and db.rows("SELECT c.customer_id FROM customer_source_details d JOIN customer_source_cards c "
                              "ON d.organization_id=c.organization_id AND d.card_id=c.id "
                              f"WHERE d.detail_key='{order}'") == [[owner]])
        check("case-variant imports preserve both aliases without creating duplicate customers",
              db.rows(alias_query) == sorted(exact_aliases) and db.scalar("SELECT COUNT(*) FROM customers") == customer_count)

        status, fresh = upload("fresh-case-alias", [alias_sheet[0], ["freshalias", "VERIFY-FRESH-CASE", "已支付", "30"]])
        check("an unmatched exact name can create its own customer beside a case variant",
              status == 200 and fresh["confirmable"] and fresh["preview"]["customers"][0]["newCustomer"]
              and confirm("fresh-case-alias", fresh)[0] == 200)
        fresh_customer = db.rows("SELECT id FROM customers WHERE BINARY name='freshalias'")[0][0]
        check("new case-variant import leaves the historical alias and its customer intact",
              fresh_customer != customer_id and db.scalar("SELECT COUNT(*) FROM customers") == customer_count + 1
              and db.rows("SELECT source_name,customer_id FROM crm_source_customer_aliases WHERE source_key='store' "
                          "AND source_name IN ('FreshAlias','freshalias') ORDER BY BINARY source_name")
              == [["FreshAlias", customer_id], ["freshalias", fresh_customer]]
              and db.rows("SELECT c.customer_id FROM customer_source_details d JOIN customer_source_cards c "
                          "ON d.organization_id=c.organization_id AND d.card_id=c.id "
                          "WHERE d.detail_key='VERIFY-FRESH-CASE'") == [[fresh_customer]])
        status, renamed_match = call(base, "POST", "/api/v1/crm/customers", ft,
                                     {"kind": "personal", "name": "FreshAlias"}, key="create-exact-alias-conflict")
        check("create a current exact name conflicting with its historical alias", status == 200)
        current_id = renamed_match["id"]
        status, alias_choice = upload("exact-alias-choice", [alias_sheet[0], ["FreshAlias", "VERIFY-ALIAS-CHOICE", "已支付", "20"]])
        check("conflicting exact current and historical names need an explicit selection",
              status == 200 and not alias_choice["confirmable"]
              and any(i["code"] == "ALIAS_CONFLICT" for i in alias_choice["preview"]["issues"]))
        status, chosen_alias = call(base, "PUT", f"/api/v1/admin/crm/imports/{alias_choice['id']}/resolutions", at,
                                    {"resolutions": [{"rowNo": 2, "customerId": current_id}]},
                                    key="resolve-exact-alias-choice", match=f'"{alias_choice["rowVersion"]}"')
        check("authorized exact alias reassignment preserves the separate case variant",
              status == 200 and chosen_alias["confirmable"]
              and confirm("exact-alias-choice", chosen_alias)[0] == 200
              and db.rows("SELECT source_name,customer_id FROM crm_source_customer_aliases WHERE source_key='store' "
                          "AND source_name IN ('FreshAlias','freshalias') ORDER BY BINARY source_name")
              == [["FreshAlias", current_id], ["freshalias", fresh_customer]])

        headers = ["用户名称", "订单编号", "会员权益已省金额"]
        snapshot = lambda: db.rows("SELECT id,customer_id,summary_json FROM customer_source_cards ORDER BY id")
        before = snapshot()
        before_details = db.scalar("SELECT COUNT(*) FROM customer_source_details")
        status, alias_conflict = upload("alias-conflict", [headers, ["青禾文创", "ALIAS-1", "80"],
                                                          ["旧青禾", "ALIAS-2", "90"]])
        check("alias cumulative conflict locates both original rows",
              status == 200 and not alias_conflict["confirmable"]
              and any(i["code"] == "SUMMARY_CONFLICT" and i.get("details") == [2, 3]
                      for i in alias_conflict["preview"]["issues"]), alias_conflict.get("preview"))
        check("alias conflict confirmation writes nothing",
              confirm("alias-conflict", alias_conflict)[0] == 409 and snapshot() == before
              and db.scalar("SELECT COUNT(*) FROM customer_source_details") == before_details)
        status, resolved = call(base, "PUT", f"/api/v1/admin/crm/imports/{alias_conflict['id']}/resolutions", at,
                                {"resolutions": [{"rowNo": 3, "fields": {"member_saved": "80"}}]},
                                key="resolve-alias-conflict", match=f'"{alias_conflict["rowVersion"]}"')
        check("resolved alias rows share one card with separate orders", status == 200 and resolved["confirmable"]
              and len(resolved["preview"]["customers"]) == 1 and confirm("alias-resolved", resolved)[0] == 200
              and db.scalar("SELECT COUNT(*) FROM customer_source_details WHERE detail_key IN ('ALIAS-1','ALIAS-2')") == 2)
        before = snapshot()
        before_details = db.scalar("SELECT COUNT(*) FROM customer_source_details")
        status, missing = upload("missing-order-cell", [headers, ["青禾文创", "", "60"]])
        check("summary-only row requires an order number", status == 200 and not missing["confirmable"]
              and any(i["code"] == "DETAIL_KEY_REQUIRED" and i["rowNo"] == 2
                      for i in missing["preview"]["rowIssues"]), missing.get("preview"))
        check("missing order confirmation writes nothing", confirm("missing-order-cell", missing)[0] == 409
              and snapshot() == before and db.scalar("SELECT COUNT(*) FROM customer_source_details") == before_details)
        status, corrected = upload("corrected-order-cell", [headers, ["青禾文创", "ALIAS-3", "60"]])
        check("corrected required order can be confirmed", status == 200 and corrected["confirmable"]
              and confirm("corrected-order-cell", corrected)[0] == 200)
        # Historical alias and current name can point to a customer with no existing store card.
        org, school, founder_id = db.rows("SELECT organization_id,id,created_by FROM customers WHERE name='远山学校'")[0]
        check("alias fixture starts without a store card",
              db.scalar(f"SELECT COUNT(*) FROM customer_source_cards WHERE customer_id='{school}' AND source_key='store'") == 0)
        db.server_side("INSERT INTO crm_source_customer_aliases(organization_id,source_key,source_name,customer_id,created_by) "
                       f"VALUES('{org}','store','旧远山学校','{school}','{founder_id}')")
        status, identical = upload("alias-no-card", [headers, ["远山学校", "ALIAS-SCHOOL-1", "80"],
                                                    ["旧远山学校", "ALIAS-SCHOOL-2", "80"]])
        check("equal alias values preview one new card", status == 200 and identical["confirmable"]
              and len(identical["preview"]["customers"]) == 1)
        status, explicitly_matched = call(base, "PUT", f"/api/v1/admin/crm/imports/{identical['id']}/resolutions", at,
                                          {"resolutions": [{"rowNo": 3, "customerId": school}]},
                                          key="resolve-alias-no-card", match=f'"{identical["rowVersion"]}"')
        check("explicit alias selection confirms one card, two orders and one summary",
              status == 200 and explicitly_matched["confirmable"]
              and confirm("alias-no-card", explicitly_matched)[0] == 200
              and db.scalar(f"SELECT COUNT(*) FROM customer_source_cards WHERE customer_id='{school}' AND source_key='store'") == 1
              and db.scalar("SELECT COUNT(*) FROM customer_source_details WHERE detail_key IN "
                            "('ALIAS-SCHOOL-1','ALIAS-SCHOOL-2')") == 2
              and call(base, "GET", f"/api/v1/crm/customers/{school}", ft)[1]["storeSummary"]["memberSaved"] == "80.00")
        status, conflict = call(base, "POST", "/api/v1/admin/crm/imports", at, key="preview-summary-conf-01",
                                parts=[("file", ("summary-conflict.xlsx", write_workbook(
                                    FIXTURES / "summary-conflict.xlsx",
                                    [("订单", [["用户名称", "订单编号", "会员权益已省金额"],
                                               ["累计冲突客户", "VERIFY-CONFLICT-1", "80.00"],
                                               ["累计冲突客户", "VERIFY-CONFLICT-2", "90.00"]])]).read_bytes()))])
        check("conflicting cumulative values block confirmation",
              status == 200 and not conflict["confirmable"]
              and any(i.get("code") == "SUMMARY_CONFLICT" for i in conflict["preview"]["issues"]),
              conflict.get("preview", {}).get("issues"))
        status, result = call(base, "POST", f"/api/v1/admin/crm/imports/{conflict['id']}/confirm", at, {},
                              key="confirm-summary-conf-1", match=f'"{conflict["rowVersion"]}"')
        check("unresolved cumulative conflict writes nothing",
              status == 409 and result.get("code") == "IMPORT_HAS_CONFLICTS", result)
        status, ownership = call(base, "POST", "/api/v1/admin/crm/imports", at, key="preview-ownership-001",
                                 parts=[("file", ("ownership.xlsx", write_workbook(
                                     FIXTURES / "ownership.xlsx", [("订单", [["用户名称", "订单编号", "商品信息"],
                                                                             ["归属冲突客户", "DEMO-ORDER-001", "画册"]])]
                                 ).read_bytes()))])
        check("order owned by another customer is a conflict with only candidate projection",
              status == 200 and not ownership["confirmable"]
              and any(i.get("code") == "SOURCE_OWNERSHIP_CONFLICT" for i in ownership["preview"]["issues"]),
              ownership.get("preview", {}).get("issues"))
        status, both = call(base, "POST", "/api/v1/admin/crm/imports", at, key="preview-detail-conf-01",
                            parts=[("file", ("detail-conflict.xlsx", write_workbook(
                                FIXTURES / "detail-conflict.xlsx",
                                [("订单", [["用户名称", "订单编号"], ["同单甲方", "VERIFY-BOTH-1"],
                                           ["同单乙方", "VERIFY-BOTH-1"]])]).read_bytes()))])
        check("same order under two names is a detail conflict",
              status == 200 and not both["confirmable"]
              and any(i.get("code") == "DETAIL_CONFLICT" for i in both["preview"]["issues"]),
              both.get("preview", {}).get("issues"))
        for index in (1, 2):
            status, created_customer = call(base, "POST", "/api/v1/crm/customers", ft,
                                            {"kind": "personal", "name": "同名验收客户"},
                                            key=f"create-ambiguous-00{index}")
            check("create ambiguous same-name customer", status == 200, created_customer)
        status, ambiguous = call(base, "POST", "/api/v1/admin/crm/imports", at, key="preview-ambiguous-001",
                                 parts=[("file", ("ambiguous.xlsx", write_workbook(
                                     FIXTURES / "ambiguous.xlsx", [("订单", [["订单编号", "用户名称"],
                                                                             ["VERIFY-AMBIG-1", "同名验收客户"]])]
                                 ).read_bytes()))])
        ambiguous_issue = next((i for i in ambiguous.get("preview", {}).get("issues", [])
                                if i.get("code") == "AMBIGUOUS_CUSTOMER"), None)
        check("same-name match requires choosing from minimal candidates",
              status == 200 and not ambiguous["confirmable"] and ambiguous_issue is not None
              and len(ambiguous_issue["details"]) == 2
              and all(set(c) == {"id", "name", "kind", "phone", "email"}
                      for c in ambiguous_issue["details"]), ambiguous_issue)
        status, expired = call(base, "POST", "/api/v1/admin/crm/imports", at, key="preview-expired-0001",
                               parts=[("file", ("expired.xlsx", write_workbook(
                                   FIXTURES / "expired.xlsx", [("订单", [["用户名称", "订单编号"],
                                                                         ["过期批次客户", "VERIFY-EXPIRE-1"]])]).read_bytes()))])
        db.server_side("UPDATE crm_import_batches SET created_at=DATE_SUB(UTC_TIMESTAMP(6),INTERVAL 2 DAY) "
                       "WHERE id='" + expired["id"] + "'")
        status, result = call(base, "POST", f"/api/v1/admin/crm/imports/{expired['id']}/confirm", at, {},
                              key="confirm-expired-0001", match=f'"{expired["rowVersion"]}"')
        check("expired preview cannot confirm", status == 409 and result.get("code") == "IMPORT_PREVIEW_EXPIRED", result)
        status, stale = call(base, "POST", "/api/v1/admin/crm/imports", at, key="preview-stale-0001",
                             parts=[("file", ("stale.xlsx", write_workbook(
                                 FIXTURES / "stale.xlsx", [("订单", [["用户名称", "订单编号"],
                                                                     ["过期匹配客户", "VERIFY-STALE-1"]])]).read_bytes()))])
        status, created_customer = call(base, "POST", "/api/v1/crm/customers", ft,
                                        {"kind": "company", "name": "过期匹配客户"}, key="create-stale-match-01")
        check("setup stale-match customer", status == 200, created_customer)
        status, result = call(base, "POST", f"/api/v1/admin/crm/imports/{stale['id']}/confirm", at, {},
                              key="confirm-stale-00001", match=f'"{stale["rowVersion"]}"')
        check("changed match after preview rejects confirmation", status == 409
              and result.get("code") == "IMPORT_PREVIEW_STALE", result)
        status, result = call(base, "POST", "/api/v1/admin/crm/imports", ft, key="preview-founder-denied1",
                              parts=[("file", (workbook.name, workbook.read_bytes()))])
        check("founder loses PC import authority", status == 403, result)
        status, result = call(base, "POST", "/api/v1/admin/crm/imports", et, key="preview-employee-denied1",
                              parts=[("file", (workbook.name, workbook.read_bytes()))])
        check("ordinary employee has no import authority", status == 403, result)

        # Company-date boundary and an explicit missing expiry (unset, never inferred).
        today = dt.datetime.now(ZoneInfo("Asia/Shanghai")).date()
        tomorrow = today + dt.timedelta(days=1)
        yesterday = today - dt.timedelta(days=1)
        boundary = write_workbook(FIXTURES / "expiry-boundary.xlsx", [("订单", [
            ["会员到期日", "用户名称", "订单编号"],
            [today.isoformat(), "当日会员客户", "VERIFY-TODAY-1"],
            [tomorrow.isoformat(), "次日会员客户", "VERIFY-TOMORROW-1"],
            [yesterday.isoformat(), "昨日到期客户", "VERIFY-YESTERDAY-1"],
            ["", "未设到期客户", "VERIFY-NOEXPIRY-1"]])])
        status, batch = call(base, "POST", "/api/v1/admin/crm/imports", at, key="preview-boundary-0001",
                             parts=[("file", (boundary.name, boundary.read_bytes()))])
        status, confirmed = call(base, "POST", f"/api/v1/admin/crm/imports/{batch['id']}/confirm", at, {},
                                 key="confirm-boundary-0001", match=f'"{batch["rowVersion"]}"')
        check("expiry boundary import confirms", status == 200 and confirmed.get("status") == "confirmed",
              confirmed.get("result"))
        for name, expected in [("当日会员客户", "active"), ("次日会员客户", "active"),
                               ("昨日到期客户", "expired")]:
            cid = db.rows("SELECT id FROM customers WHERE name='" + name + "'")[0][0]
            status, detail = call(base, "GET", f"/api/v1/crm/customers/{cid}", ft)
            check("expiry boundary status: " + name, detail["storeSummary"].get("membershipStatus") == expected,
                  detail.get("storeSummary"))
        cid = db.rows("SELECT id FROM customers WHERE name='当日会员客户'")[0][0]
        for category, field in [("profile", "name"), ("source", "member_expiry")]:
            body = {"employeeId": employee_id, "customerId": cid, "category": category, "action": "read"}
            if category == "profile":
                body["fieldKey"] = field
            else:
                body.update({"sourceKey": "store", "fieldKey": field})
            status, result = call(base, "PUT", "/api/v1/crm/grants", ft, body,
                                  key="grant-boundary-" + field + "-01")
            check("grant boundary dependency " + field, status == 200, result)
        # A grant only for expiry cannot reveal an order aggregate.
        status, detail = call(base, "GET", f"/api/v1/crm/customers/{cid}", et)
        check("a reader granted only expiry and name gets no order aggregate",
              status == 200 and detail["storeSummary"] ==
                  {"memberExpiry": today.isoformat(), "membershipStatus": "active"}, detail.get("storeSummary"))
        cid = db.rows("SELECT id FROM customers WHERE name='未设到期客户'")[0][0]
        status, detail = call(base, "GET", f"/api/v1/crm/customers/{cid}", ft)
        check("missing expiry is unset rather than inferred",
              status == 200 and detail["storeSummary"].get("memberExpiry") is None
              and "membershipStatus" not in detail["storeSummary"], detail.get("storeSummary"))

    empty_database = create_database()
    with running_database(empty_database, PORT + 1,
                          RUNTIME / "simplify-store-crm-chapter1-empty.log"):
        empty = Mysql(empty_database, DEFAULT_OPTION_FILE)
        check("empty database also migrates cleanly through V56",
              empty.rows("SELECT version FROM flyway_schema_history WHERE version IN ('55','56') "
                         "AND success=1 ORDER BY version") == [["55"], ["56"]])
        check("empty database keeps only the fixed active store catalogue",
              empty.rows("SELECT source_key FROM customer_sources WHERE active=1") == [["store"]]
              and empty.scalar("SELECT COUNT(*) FROM customer_source_fields "
                               "WHERE source_key='store' AND active=1") == 20)
        check("empty upgrade creates no synthetic customer, card or grant",
              empty.scalar("SELECT COUNT(*) FROM customers") == 0
              and empty.scalar("SELECT COUNT(*) FROM customer_source_cards") == 0
              and empty.scalar("SELECT COUNT(*) FROM crm_field_grants") == 0)

    OUTPUT.write_text(json.dumps(report, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print(f"PASS {len(report['checks'])} checks; output: {OUTPUT}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
