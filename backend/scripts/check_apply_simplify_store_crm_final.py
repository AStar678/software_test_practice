#!/usr/bin/env python3
"""Live acceptance for the current fixed-store demo and atomic multi-employee grants."""
from __future__ import annotations

import datetime as dt
import json
import uuid

from check_helpers import running_database
from check_apply_simplify_store_crm_chapter1 import call, create_database, login
from check_apply_simplify_store_crm_chapter2 import free_port
from migration_precheck import BASE, DEFAULT_OPTION_FILE, Mysql
from fixed_model_fixture import quote
from prepare_demo import prepare, SUPPORTED_MANIFEST

RUNTIME = BASE / ".runtime"
WORKBOOK = BASE / "demo-assets" / "商城客户导入示例.xlsx"
OUTPUT = RUNTIME / "renew-crm.json"
CRM = "/api/v1/crm"
IMPORTS = "/api/v1/admin/crm/imports"


def main():
    checks = []
    demo = create_database()
    normal = create_database()
    db = Mysql(demo, DEFAULT_OPTION_FILE)
    admin_db = Mysql(None, DEFAULT_OPTION_FILE)

    def check(label, condition, evidence=None):
        checks.append({"check": label, "pass": bool(condition), "evidence": evidence})
        print(("PASS " if condition else "FAIL ") + label, flush=True)
        if not condition:
            raise AssertionError(label)

    def request(base, method, path, token, body=None, key=None, **kwargs):
        return call(base, method, path, token, body,
                    key=key or ("final-store-" + uuid.uuid4().hex if method != "GET" else None),
                    **kwargs)

    def grant_count():
        return db.scalar("SELECT COUNT(*) FROM crm_field_grants")

    try:
        marker = "store-final-" + uuid.uuid4().hex
        first = prepare(demo, marker, True, free_port())
        second = prepare(demo, marker, False, free_port())
        check("explicit preparation is repeatable with the current manifest",
              first["manifestVersion"] == SUPPORTED_MANIFEST and first["counts"] == second["counts"])
        check("retired synthetic business records, membership and permissions are absent",
              all(first["counts"][table] == 0 for table in (
                  "customer_memberships", "membership_benefits", "benefit_fulfillments",
                  "business_records", "customer_business_grants")) and
              db.scalar("SELECT COUNT(*) FROM customer_source_cards WHERE source_key<>'store'") == 0 and
              db.scalar("SELECT COUNT(*) FROM crm_field_grants WHERE category='report' OR "
                        "(category='source' AND source_key<>'store')") == 0)
        with running_database(normal, free_port(), RUNTIME / "store-final-normal.log"):
            ordinary = Mysql(normal, DEFAULT_OPTION_FILE)
            check("ordinary startup upgrades an empty database without synthetic identities or customers",
                  all(ordinary.scalar("SELECT COUNT(*) FROM " + table) == 0 for table in
                      ("users", "admin_accounts", "customers", "crm_field_grants", "demo_seed_keys")))

        port = free_port()
        with running_database(demo, port, RUNTIME / "store-final-service.log"):
            base = f"http://127.0.0.1:{port}"
            founder = login(base)[1]["token"]
            administrator = login(base, "admin", "admin")[1]["token"]
            socrates = login(base, identifier="13800000002")[1]["token"]
            employee_auths = [login(base, identifier=phone)[1] for phone in
                              ("13800000004", "13800000005", "13800000006")]
            ids = [auth["user"]["id"] for auth in employee_auths]
            studio = db.rows("SELECT id FROM customers WHERE name='青禾文创'")[0][0]
            status, profile = request(base, "GET", CRM + "/customers/" + studio, socrates)
            check("Socrates can read Qinghe name and linked tasks with no edit authority",
                  status == 200 and profile["name"] == "青禾文创" and profile["taskReadable"] is True
                  and request(base, "GET", CRM + "/customers/" + studio + "/tasks", socrates)[0] == 200
                  and request(base, "POST", CRM + "/customers/" + studio + "/follow-ups", socrates,
                              {"body": "unauthorized"})[0] == 403)
            pages = [request(base, "GET", CRM + "/customers/" + studio +
                             f"/follow-ups?limit=5&offset={offset}", founder)[1]["items"]
                     for offset in (0, 5, 10)]
            check("demo contains twelve distinct follow-up logs including long text",
                  list(map(len, pages)) == [5, 5, 2] and
                  len({row["id"] for page in pages for row in page}) == 12 and
                  any(len(row["body"]) > 100 for page in pages for row in page))

            upload = [("file", (WORKBOOK.name, WORKBOOK.read_bytes()))]
            status, batch = request(base, "POST", IMPORTS, administrator, parts=upload)
            check("delivered file previews two customers and four orders",
                  status == 200 and batch["confirmable"] and
                  batch["preview"]["totals"]["newCustomers"] == 2 and
                  batch["preview"]["totals"]["newDetails"] == 4, batch.get("totals"))
            batch_id = batch["id"]
            status, batch = request(base, "PUT", IMPORTS + "/" + batch_id + "/resolutions",
                                    administrator, {"resolutions": [
                                        {"rowNo": 2, "newCustomerKind": "personal"},
                                        {"rowNo": 4, "newCustomerKind": "company"}]},
                                    match=f'"{batch["rowVersion"]}"')
            check("both customer kinds can be confirmed in the delivered workbook",
                  status == 200 and batch["confirmable"] and
                  {row["kind"] for row in batch["preview"]["customers"]} == {"personal", "company"})
            status, result = request(base, "POST", IMPORTS + "/" + batch_id + "/confirm",
                                     administrator, {}, match=f'"{batch["rowVersion"]}"')
            check("real administrator confirms the actual workbook",
                  status == 200 and result["result"]["totals"]["createdDetails"] == 4)
            personal = db.rows("SELECT id FROM customers WHERE name='示例客户小岚'")[0][0]
            company = db.rows("SELECT id FROM customers WHERE name='示例星河工作室'")[0][0]
            _, profile = request(base, "GET", CRM + "/customers/" + personal, founder)
            store = profile["storeSummary"]
            check("personal summary counts two paid orders and one cumulative value",
                  profile["kind"] == "personal" and store["paidOrderCount"] == 2 and
                  store["paidTotal"] == "300.00" and store["memberSaved"] == "80.00" and
                  store["activityCount"] == 3, store)
            _, profile = request(base, "GET", CRM + "/customers/" + company, founder)
            store = profile["storeSummary"]
            check("company summary excludes the unpaid order",
                  profile["kind"] == "company" and store["paidOrderCount"] == 1 and
                  store["paidTotal"] == "180.00", store)
            _, batch = request(base, "POST", IMPORTS, administrator, parts=upload)
            check("reupload detects all four unchanged orders", batch["confirmable"] and
                  batch["preview"]["totals"]["unchangedDetails"] == 4)
            status, result = request(base, "POST", IMPORTS + "/" + batch["id"] + "/confirm",
                                     administrator, {}, match=f'"{batch["rowVersion"]}"')
            check("confirm reimport does not duplicate orders", status == 200 and
                  result["result"]["totals"]["createdDetails"] == 0 and
                  result["result"]["totals"]["updatedDetails"] == 0)

            now = dt.datetime.now(dt.timezone.utc).replace(microsecond=0) - dt.timedelta(minutes=1)
            start = now.isoformat()
            short = (now + dt.timedelta(days=7)).isoformat()
            end = (now + dt.timedelta(days=30)).isoformat()
            def name(employee, expiry=None, supplement=False):
                return dict(employeeId=employee, customerId=personal, category="profile",
                            action="read", fieldKey="name", effectiveFrom=start,
                            **({"expiresAt": expiry} if expiry else {}),
                            **({"supplementName": True} if supplement else {}))
            def follow(employee, action, expiry=end):
                return dict(employeeId=employee, customerId=personal, category="follow_up",
                            action=action, effectiveFrom=start, expiresAt=expiry)
            path = CRM + "/grants"
            check("seed short and indefinite name grants",
                  request(base, "PUT", path, founder, {"grants": [name(ids[0], short), name(ids[1])]},)[0] == 200)
            options = [follow(employee, action) for employee in ids for action in ("read", "create")]
            before = grant_count()
            check("missing name coverage fails the whole batch",
                  request(base, "PUT", path, founder, {"grants": options})[0] == 400 and grant_count() == before)
            batch = {"grants": [name(employee, end, True) for employee in ids] + options}
            invalid = {"grants": batch["grants"] + [follow(str(uuid.uuid4()), "read")]}
            check("missing employee rolls back every earlier write",
                  request(base, "PUT", path, founder, invalid)[0] == 404 and grant_count() == before)
            # Model a completed offboarding in the scratch fixture: the inactive employee
            # no longer occupies an organization-tree placement, and the founder stays valid.
            placement = db.rows("SELECT organization_id,employee_id,placement_type,department_id,"
                                "team_id,position_id,row_version FROM employee_placements WHERE employee_id=" +
                                quote(ids[2]))[0]
            db.server_side("DELETE FROM employee_placements WHERE employee_id=" + quote(ids[2]))
            db.server_side("UPDATE users SET active=0 WHERE id=" + quote(ids[2]))
            db.server_side("UPDATE principals SET active=0 WHERE id=" + quote(ids[2]))
            try:
                status, payload = request(base, "PUT", path, founder, batch)
                check("deactivated selected employee causes all earlier rows to roll back",
                      status == 404 and grant_count() == before, {"status": status, "code": payload.get("code")})
            finally:
                db.server_side("UPDATE users SET active=1 WHERE id=" + quote(ids[2]))
                db.server_side("UPDATE principals SET active=1 WHERE id=" + quote(ids[2]))
                db.server_side("INSERT INTO employee_placements(organization_id,employee_id,placement_type,"
                               "department_id,team_id,position_id,row_version) VALUES(" +
                               ",".join(map(quote, placement)) + ")")
            conflicting = {"grants": batch["grants"] + [follow(ids[0], "read", short)]}
            check("contradictory duplicate grant fails atomically",
                  request(base, "PUT", path, founder, conflicting)[0] == 400 and grant_count() == before)
            check("invalid time interval is atomic",
                  request(base, "PUT", path, founder, {"grants": batch["grants"] + [follow(ids[0], "read", start)]})[0] == 400
                  and grant_count() == before)
            check("oversized request is rejected without writes",
                  request(base, "PUT", path, founder, {"grants": [options[0]] * 601})[0] == 400 and grant_count() == before)
            operation = "store-grant-retry-" + uuid.uuid4().hex
            status, saved = request(base, "PUT", path, founder, batch, key=operation)
            check("one transaction grants three employees both follow-up actions", status == 200 and
                  grant_count() == before + 7, saved.get("code"))
            audit_count = db.scalar("SELECT COUNT(*) FROM crm_grant_audit")
            check("same operation key replays without duplicate audit writes",
                  request(base, "PUT", path, founder, batch, key=operation)[0] == 200 and
                  db.scalar("SELECT COUNT(*) FROM crm_grant_audit") == audit_count)
            _, view = request(base, "GET", path + "?activeOnly=true", founder)
            rows = [row for row in view["items"] if row["customerId"] == personal and row["employeeId"] in ids]
            check("all employees share actions and finite expiry, existing indefinite name is preserved",
                  len(rows) == 9 and
                  all(row["expiresAt"] is None for row in rows
                      if row["employeeId"] == ids[1] and row["category"] == "profile") and
                  len({row["expiresAt"] for row in rows if row["category"] == "follow_up"}) == 1 and
                  all(row["expiresAt"] is not None and
                      dt.datetime.fromisoformat(row["expiresAt"].replace("Z", "+00:00")) >= dt.datetime.fromisoformat(end)
                      for row in rows if row["employeeId"] != ids[1] and row["category"] == "profile"))
            for auth in employee_auths:
                token = auth["token"]
                check("each selected employee can read and create only in the granted customer",
                      request(base, "GET", CRM + "/customers/" + personal + "/follow-ups", token)[0] == 200 and
                      request(base, "POST", CRM + "/customers/" + personal + "/follow-ups", token, {"body": "合成回访"})[0] == 200 and
                      request(base, "POST", CRM + "/customers/" + company + "/follow-ups", token, {"body": "越权"})[0] in (403, 404))
            future_from = (now + dt.timedelta(days=60)).isoformat()
            future_until = (now + dt.timedelta(days=90)).isoformat()
            future_name = dict(name(ids[0], future_until), customerId=company, effectiveFrom=future_from)
            check("a scheduled future name grant can be saved",
                  request(base, "PUT", path, founder, future_name)[0] == 200)
            before_conflict = grant_count()
            gap_batch = {"grants": [
                dict(name(ids[0], end, True), customerId=company),
                dict(follow(ids[0], "read"), customerId=company),
            ]}
            check("disjoint name validity is rejected without silently broadening permissions",
                  request(base, "PUT", path, founder, gap_batch)[0] == 400 and grant_count() == before_conflict)
            victim = next(row for row in rows if row["employeeId"] == ids[0] and row["category"] == "profile")
            check("revoking name removes dependent active grants",
                  request(base, "DELETE", path + "/" + victim["id"], founder, {})[0] == 200 and
                  not any(row["employeeId"] == ids[0] and row["customerId"] == personal
                          for row in request(base, "GET", path + "?activeOnly=true", founder)[1]["items"]))
            # Cross the former 200-row limit using distinct valid rows in a single request.
            founder_id = db.rows("SELECT founder_employee_id FROM organizations")[0][0]
            employees = [row["id"] for row in view["employees"] if row["id"] != founder_id]
            # Keep the valid-batch fixture within the API limit as the catalogue grows.
            customer_limit = 600 // (3 * len(employees))
            customers = [row[0] for row in db.rows(f"SELECT id FROM customers ORDER BY id LIMIT {customer_limit}")]
            large = [dict(grant, customerId=customer)
                     for employee in employees for customer in customers
                     for grant in (name(employee), follow(employee, "read"), follow(employee, "create"))]
            status, result = request(base, "PUT", path, founder, {"grants": large})
            check("a valid batch beyond the former 200-row limit commits in one request",
                  200 < len(large) <= 600 and status == 200 and len(result.get("items", [])) == len(large),
                  {"rows": len(large), "status": status})
            customers_path = CRM + '/customers'
            code, company_row = request(base,'POST',customers_path,founder,{'name':'测试单位','kind':'company'})
            check('company without profile contacts',code==200)
            for contact in (False,True):
                path = customers_path+'/'+company_row['id']+'/contacts' if contact else customers_path
                payload = {'name':'测试联系人'} if contact else {'name':'测试个人','kind':'personal'}
                table = 'customer_contacts' if contact else 'customers'
                count = db.scalar('SELECT COUNT(*) FROM '+table)
                for field, values in [('phone',['abc','123','++86','010--12345678','1'*40,'1'*41]),
                                      ('email',['a@@b','a..b@example.com','a@','a@-b.com','a'*195+'@b.com'])]:
                    for value in values:
                        code,error=request(base,'POST',path,founder,{**payload,field:value})
                        check(table+' rejects '+field+' without writing',code==400 and error.get('code')=='INVALID_'+field.upper()
                              and db.scalar('SELECT COUNT(*) FROM '+table)==count)
                for phone in ['13800138000','010-12345678','+44 20 7946 0958',None]:
                    code,row=request(base,'POST',path,founder,{**payload,'phone':phone,'email':' a+b@example.com '})
                    check(table+' accepts optional and formatted values',code==200)
                    detail=request(base,'GET',customers_path+'/'+(company_row if contact else row)['id'],founder)[1]
                    view=next(c for c in detail['contacts'] if c['id']==row['id']) if contact else detail
                    check('contact readback',view.get('phone')==phone and view['email']=='a+b@example.com')
                target=(CRM+'/contacts/' if contact else customers_path+'/')+row['id']
                where=' WHERE id='+quote(row['id'])
                db.server_side("UPDATE "+table+" SET phone='abc'"+where)
                def patch(fields):
                    return request(base,'PATCH',target,founder,fields,match='"'+str(row['rowVersion'])+'"')
                for fields in [{'name':'失效','phone':'123'},{'name':'失效','email':'a@@b'}]:
                    check('atomic rejection',patch(fields)[0]==400 and db.rows('SELECT name FROM '+table+where)[0][0]==payload['name'])
                code,row=patch({'phone':'abc','name':'修改后'})
                check('unchanged legacy phone',code==200 and db.rows('SELECT phone FROM '+table+where)[0][0]=='abc')
                code,row=patch({'phone':'  ','email':'a'*194+'@b.com'})
                check('explicit clearing and 200 character email',code==200 and
                      db.scalar('SELECT COUNT(*) FROM '+table+where+' AND phone IS NULL AND CHAR_LENGTH(email)=200')==1)
        return 0
    finally:
        OUTPUT.parent.mkdir(parents=True, exist_ok=True)
        OUTPUT.write_text(json.dumps({"checks": checks}, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
        for database in (demo, normal):
            admin_db.server_side(f"DROP DATABASE IF EXISTS `{database}`")


if __name__ == "__main__":
    raise SystemExit(main())
