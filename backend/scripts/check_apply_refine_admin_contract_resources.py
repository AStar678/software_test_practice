#!/usr/bin/env python3
"""Verify the split administrator resources in the Maven JAR and a real local service."""
from __future__ import annotations

import hashlib
import json
import re
import urllib.request
import zipfile
from datetime import datetime, timezone
from pathlib import Path

from fixed_model_fixture import Fixture
from migration_precheck import BASE

OUTPUT = BASE.parent / 'audit/refine-admin-contract/resources.json'
JAR = BASE / 'target/pandora-backend-0.1.0.jar'


def main() -> int:
    checks = []

    def check(name, condition, evidence=None):
        checks.append({'check': name, 'pass': bool(condition), 'evidence': evidence})
        print(('PASS  ' if condition else 'FAIL  ') + name + ('' if condition else f' -> {evidence}'))
        if not condition:
            raise AssertionError(name)

    html = (BASE.parent / 'admin.html').read_text(encoding='utf-8')
    refs = re.findall(r'<(?:link|script)\b[^>]*?(?:href|src)="(admin/[^"?]+)"', html)
    check('administrator HTML references split local CSS and business modules',
          len([r for r in refs if r.endswith('.css')]) == 1
          and {'admin/core.js', 'admin/employees.js', 'admin/organization.js', 'admin/company.js',
               'admin/hr.js', 'admin/store-import.js', 'admin/boot.js'}.issubset(set(refs)), refs)
    check('administrator HTML has no inline style or inline business script block',
          '<style>' not in html and 'const ADMIN_TABS' not in html and 'crm-pc-import.js' not in html)
    for ref in refs:
        check(f'{ref} exists and is served from the repository root', (BASE.parent / ref).is_file())
        check(f'{ref} is explicitly covered by Maven packaging',
              'admin/**/*.css' in (BASE / 'pom.xml').read_text() or 'admin/**/*.js' in (BASE / 'pom.xml').read_text())

    with zipfile.ZipFile(JAR) as archive:
        packed = set(archive.namelist())
        for ref in refs:
            entry = 'BOOT-INF/classes/static/' + ref
            check(f'{ref} is packed byte-identical in the JAR',
                  entry in packed and archive.read(entry) == (BASE.parent / ref).read_bytes())
        check('retired root import script is absent after a clean package',
              'BOOT-INF/classes/static/crm-pc-import.js' not in packed)

    port = 18201
    with Fixture(port=port) as fixture:
        page = urllib.request.urlopen(f'http://127.0.0.1:{port}/admin.html', timeout=10).read().decode()
        check('running service serves the split administrator page',
              'admin/core.js' in page and 'admin/hr.js' in page and 'crm-pc-import.js' not in page)
        for ref in refs:
            with urllib.request.urlopen(f'http://127.0.0.1:{port}/{ref}', timeout=10) as response:
                body = response.read()
                expected_type = 'text/css' if ref.endswith('.css') else 'javascript'
                check(f'{ref} loads over the real service',
                      response.status == 200 and expected_type in response.headers.get('Content-Type', '')
                      and body and (ref.endswith('.css') or hashlib.sha256(body).digest() == hashlib.sha256((BASE.parent / ref).read_bytes()).digest()))

    failed = [row for row in checks if not row['pass']]
    OUTPUT.parent.mkdir(parents=True, exist_ok=True)
    OUTPUT.write_text(json.dumps({'updated': datetime.now(timezone.utc).isoformat(), 'checks': checks,
                                  'result': 'PASS' if not failed else 'FAIL'}, ensure_ascii=False, indent=2) + '\n')
    print(json.dumps({'total': len(checks), 'failed': len(failed), 'report': str(OUTPUT)}, ensure_ascii=False))
    return 1 if failed else 0


if __name__ == '__main__':
    raise SystemExit(main())
