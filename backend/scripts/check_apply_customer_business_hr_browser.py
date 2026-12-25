#!/usr/bin/env python3
"""Real Chrome acceptance for the PC HR login split and administrator HR-access entry."""
import datetime as dt
import json
import os
import subprocess
import uuid
import base64
from pathlib import Path

from fixed_model_fixture import Fixture, PASSWORD
from migration_precheck import BASE

AUDIT = BASE / '.runtime'
OUTPUT = AUDIT / 'hr-browser.json'
NODE_LOG = AUDIT / 'hr-browser-node.log'
SERVICE_LOG = AUDIT / 'hr-browser-service.log'
PDF = b'%PDF-1.4\n1 0 obj<</Type/Catalog/Pages 2 0 R>>endobj\n2 0 obj<</Type/Pages/Count 0/Kids[]>>endobj\ntrailer<</Root 1 0 R>>\n%%EOF\n'


def main() -> int:
    report = {'updated': dt.datetime.now(dt.timezone.utc).isoformat(), 'checks': []}
    fixture = Fixture(port=18192)
    fixture.log_path = SERVICE_LOG
    try:
        with fixture as f:
            admin = f.login('admin')[1]
            tokens = {key: f.login(key)[1]['token'] for key in ('admin', 'alpha-one-employee')}
            employee_id = f.identities['alpha-one-employee']['id']
            other_id = f.identities['alpha-two-employee']['id']
            second_position = f.identities['founder']['organizationId'] + '-second-title'
            f.db.server_side("INSERT INTO positions(id,organization_id,name) VALUES('" + second_position + "','"
                             + f.identities['founder']['organizationId'] + "','Second display title')")
            status, grant = f.call('PUT', '/admin/hr-access/' + employee_id, {}, tokens['admin'],
                                   'hr-browser-grant-' + uuid.uuid4().hex)
            if status != 200:
                raise RuntimeError('HR grant seed failed: ' + json.dumps(grant, ensure_ascii=False))
            today = dt.datetime.now().date()
            payload = {
                'base': f'http://127.0.0.1:{f.port}',
                'adminIdentifier': f.identities['admin']['identifier'],
                'hrPhone': f.identities['alpha-one-employee']['identifier'],
                'password': PASSWORD,
                'hrName': 'alpha-one-employee',
                'hrId': employee_id,
                'otherName': 'alpha-two-employee',
                'otherId': other_id,
                'archiveEmployees': {'registration': f.identities['beta-one-employee']['id'],
                                     'renewal': f.identities['beta-two-employee']['id']},
                'secondPositionId': second_position,
                'start': (today - dt.timedelta(days=100)).isoformat(),
                'end': (today + dt.timedelta(days=20)).isoformat(),
                'pdfBase64': base64.b64encode(PDF).decode(),
                'docxBase64': base64.b64encode((BASE / 'demo-assets' / '劳动合同识别示例.docx').read_bytes()).decode(),
                'departmentId': 'fixture-company-alpha',
                'teamId': 'fixture-company-alpha-one',
                'positionId': 'fixture-company-title',
            }
            env = {**os.environ, 'PANDORA_CUSTOMER_HR_BROWSER': json.dumps(payload)}
            env.setdefault('CHROME_BIN', '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome' if Path('/Applications/Google Chrome.app').exists() else '/usr/bin/google-chrome')
            result = subprocess.run(['node', str(BASE / 'scripts/check_apply_customer_business_hr_browser.js')],
                                    env=env, capture_output=True, text=True)
            NODE_LOG.write_text(result.stdout + result.stderr)
            for line in result.stdout.splitlines():
                if line.startswith('PASS  ') or line.startswith('FAIL  '):
                    report['checks'].append({'check': line[6:], 'pass': line.startswith('PASS  '),
                                             'evidence': 'real Chrome'})
            if result.returncode != 0:
                print(result.stdout, result.stderr, flush=True)
                raise AssertionError('HR browser check failed')
    finally:
        report['updated'] = dt.datetime.now(dt.timezone.utc).isoformat()
        OUTPUT.parent.mkdir(parents=True, exist_ok=True)
        OUTPUT.write_text(json.dumps(report, ensure_ascii=False, indent=2, default=str))
        failed = [row for row in report['checks'] if not row['pass']]
        print(json.dumps({'total': len(report['checks']), 'failed': len(failed), 'report': str(OUTPUT)},
                         ensure_ascii=False), flush=True)
    return 0 if not failed else 1


if __name__ == '__main__':
    raise SystemExit(main())
