"""Run the report's HTTP checks against a disposable local MySQL and backend."""

from pathlib import Path
from tempfile import TemporaryDirectory
import csv
import os
import secrets
import socket
import subprocess
import sys
import time
import json
import urllib.request
import urllib.error

root = Path.cwd()
sys.path.insert(0, str(root / "backend/scripts"))
import fixed_model_fixture as model

rows = []
def record(case, response, status, code=None):
    actual, body = response
    actual_code = body.get("code", "")
    passed = actual == status and (code is None or actual_code == code)
    rows.append((case, status, code or "", actual, actual_code, "通过" if passed else "失败"))
    print(case, actual, actual_code, flush=True)
    return body

def upload(fixture, token, data):
    boundary = "pandora-security-test"
    prefix = (f'--{boundary}\r\nContent-Disposition: form-data; name="file"; filename="orders.xlsx"\r\n'
              'Content-Type: application/vnd.openxmlformats-officedocument.spreadsheetml.sheet\r\n\r\n')
    payload = prefix.encode() + data + f'\r\n--{boundary}--\r\n'.encode()
    request = urllib.request.Request(fixture.base + "/admin/crm/imports/workbook", data=payload, headers={
        "Authorization": "Bearer " + token, "Content-Type": "multipart/form-data; boundary=" + boundary})
    try:
        reply = urllib.request.urlopen(request, timeout=15)
    except urllib.error.HTTPError as error:
        reply = error
    with reply:
        return reply.status, json.load(reply)

def verify(fixture):
    record("HTTP-A01 未提供会话访问本人身份", fixture.call("GET", "/auth/session"), 401, "UNAUTHENTICATED")
    record("HTTP-A02 无匹配会话访问本人身份", fixture.call("GET", "/auth/session", token="fixture-unknown-session"), 401, "UNAUTHENTICATED")
    record("HTTP-A03 正确账号错误密码", fixture.login("admin", "Fixture-wrong-password"), 401, "BAD_CREDENTIALS")
    admin = record("HTTP-A04 正确账号登录", fixture.login("admin"), 200)["token"]
    record("HTTP-A05 有效会话访问本人身份", fixture.call("GET", "/auth/session", token=admin), 200)
    employee = fixture.login("founder")[1]["token"]
    peer = fixture.login("alpha-one-employee")[1]["token"]
    outsider = fixture.login("other-founder")[1]["token"]
    daily = fixture.call("POST", "/daily-items", {"date": "2026-12-26", "body": "安全测试自建日程"},
                         token=employee, key=secrets.token_hex(16))[1]["id"]
    record("HTTP-P01 本人读取日程", fixture.call("GET", "/daily-items/" + daily, token=employee), 200)
    record("HTTP-P02 同公司其他员工读取私有日程", fixture.call("GET", "/daily-items/" + daily, token=peer), 404)
    record("HTTP-P03 其他公司创始人读取私有日程", fixture.call("GET", "/daily-items/" + daily, token=outsider), 404)
    record("HTTP-P04 员工访问管理员审核日志", fixture.call("GET", "/admin/audit-logs", token=employee), 403, "FORBIDDEN")
    workbook = (root / "backend/demo-assets/商城客户导入示例.xlsx").read_bytes()
    record("HTTP-F01 管理员查看合法 Excel", upload(fixture, admin, workbook), 200)
    record("HTTP-F02 普通业务账号查看合法 Excel", upload(fixture, peer, workbook), 403, "FORBIDDEN")
    record("HTTP-F03 Excel 文件名和媒体类型下的纯文本", upload(fixture, admin, b"plain text"), 400, "INVALID_WORKBOOK")
    record("HTTP-F04 超出应用 8 MiB 上限 1 字节", upload(fixture, admin, bytes(8 * 1024 * 1024 + 1)), 400, "WORKBOOK_TOO_LARGE")
    record("HTTP-F05 超出容器单文件 10 MiB 上限 1 字节", upload(fixture, admin, bytes(10 * 1024 * 1024 + 1)), 413)
    record("HTTP-A06 注销会话", fixture.call("DELETE", "/auth/sessions/current", token=admin), 200)
    record("HTTP-A07 注销后再次验证会话", fixture.call("GET", "/auth/session", token=admin), 401, "UNAUTHENTICATED")
    account = fixture.identities["admin"]["identifier"]
    account_name = "O'Neil"
    fixture.db.server_side("UPDATE admin_accounts SET account_name=" + model.quote(account_name)
                           + " WHERE account_name=" + model.quote(account))
    fixture.identities["admin"]["identifier"] = account_name
    record("HTTP-S01 含撇号的测试账号正确登录", fixture.login("admin"), 200)
    fixture.identities["admin"]["identifier"] = "ONeil"
    record("HTTP-S02 移除撇号后按不同账号处理", fixture.login("admin"), 401, "BAD_CREDENTIALS")

out = Path(sys.argv[1])
with TemporaryDirectory(prefix="pandora-db-") as temporary:
    base = Path(temporary)
    runtime = base / ".runtime"
    runtime.mkdir(mode=0o700)
    datadir = runtime / "data"
    socket_file = runtime / "mysql.sock"
    # The reused Fixture connects to this fixed project port.
    with socket.socket() as port_guard:
        port_guard.bind(("127.0.0.1", 13306))
    subprocess.run(["mysqld", "--no-defaults", "--initialize-insecure",
                    "--datadir=" + str(datadir), "--log-error=" + str(runtime / "init.log")], check=True)
    command = ["mysqld", "--no-defaults", "--datadir=" + str(datadir), "--socket=" + str(socket_file),
               "--pid-file=" + str(runtime / "mysql.pid"), "--port=13306", "--bind-address=127.0.0.1",
               "--mysqlx=0", "--skip-log-bin", "--skip-name-resolve", "--default-time-zone=+00:00"]
    with (out.parent / "mysql-runtime.log").open("w") as mysql_log:
        process = subprocess.Popen(command, stdout=mysql_log, stderr=mysql_log)
        try:
            client = ["mysql", "--no-defaults", "--socket=" + str(socket_file), "-uroot"]
            for _ in range(100):
                if process.poll() is not None:
                    raise RuntimeError("temporary MySQL exited")
                if subprocess.run(client + ["-e", "SELECT 1"], capture_output=True).returncode == 0:
                    break
                time.sleep(0.2)
            else:
                raise RuntimeError("temporary MySQL did not start")
            maintainer = secrets.token_hex(20)
            application = secrets.token_hex(20)
            sql = f"""
            CREATE USER 'security_admin'@'127.0.0.1' IDENTIFIED BY '{maintainer}';
            GRANT ALL PRIVILEGES ON *.* TO 'security_admin'@'127.0.0.1' WITH GRANT OPTION;
            CREATE USER 'security_app'@'localhost' IDENTIFIED BY '{application}';
            CREATE USER 'security_app'@'127.0.0.1' IDENTIFIED BY '{application}';
            """
            subprocess.run(client, input=sql, text=True, check=True)
            model.BASE = base
            model.DEFAULT_OPTION_FILE = runtime / "mysql-admin.cnf"
            model.DEFAULT_OPTION_FILE.write_text("[client]\nuser=security_admin\npassword=" + maintainer + "\n")
            (runtime / "database.env").write_text("PANDORA_DB_USER=security_app\nPANDORA_DB_PASSWORD=" + application + "\n")
            os.environ["PANDORA_FIXTURE_JAR"] = str(root / "backend/target/pandora-backend-0.1.0.jar")
            fixture = model.Fixture(port=18581)
            fixture.log_path = out.parent / "http-runtime.log"
            with fixture as running:
                verify(running)
            assert fixture.admin.scalar("SELECT COUNT(*) FROM information_schema.SCHEMATA WHERE SCHEMA_NAME="
                                        + model.quote(fixture.database)) == 0
        finally:
            if rows:
                with out.open("w", encoding="utf-8-sig", newline="") as report:
                    writer = csv.writer(report)
                    writer.writerow(("用例", "预期状态", "预期错误码", "实际状态", "实际错误码", "结果"))
                    writer.writerows(rows)
            if process.poll() is None:
                process.terminate()
                process.wait(timeout=20)
print(f"HTTP results: {sum(row[-1] == '通过' for row in rows)}/{len(rows)} passed", flush=True)
sys.exit(any(row[-1] != "通过" for row in rows))
