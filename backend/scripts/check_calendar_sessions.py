"""Two Flutter provider scopes backed by separate sessions in a fresh demo fixture."""
import json
import os
import subprocess
import tempfile
import uuid
from pathlib import Path

from check_apply_simplify_store_crm_chapter1 import call
from run_flutter_acceptance import demo_service, ROOT


def main():
    base = 'http://127.0.0.1:8080/api/v1'
    with tempfile.TemporaryDirectory() as work, demo_service(Path(work), work) as manifest:
        data = json.loads(manifest.read_text())
        for role in ('product-head-1', 'middle'):
            status, session = call(base, 'POST', '/auth/sessions', body={
                'accountType': 'employee', 'phone': data['identities'][role]['identifier'],
                'password': os.getenv('PANDORA_DEMO_PASSWORD', '111')})
            assert status == 200
            (Path(work) / role).write_text('Authorization: Bearer '+session['token']+'\n')
        task = data['objects']['task-product-head-1-1']['id']
        token = (Path(work) / 'product-head-1').read_text().strip().split()[-1]
        path = '/tasks/'+task
        status, original = call(base, 'GET', path, token)
        assert status == 200
        status, result = call(base, 'PATCH', path, token, {
            'command': 'change', 'title': '原画风格最终校准', 'reason': '审片后调整'},
            key='calendar-'+uuid.uuid4().hex, match=f'"{original["rowVersion"]}"')
        assert status == 200 and result['outcome'] == 'pending'
        subprocess.run(['flutter','test','--no-pub','-r','expanded','test/integration/calendar_sessions_test.dart'],
                       cwd=ROOT/'flutter', check=True, env=dict(os.environ,
                       CALENDAR_FIXTURE=work, REVIEW_ID=result['requestId'], OLD_TITLE=original['title']))


if __name__ == '__main__':
    main()
