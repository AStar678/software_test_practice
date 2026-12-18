#!/usr/bin/env python3
"""Package selected comparison evidence; never include credentials, fixtures or large binaries."""
import hashlib
import json
from pathlib import Path
import re
import zipfile

ROOT = Path(__file__).resolve().parents[3]
OUT = ROOT / 'output/week13-optimization'


def main():
    selected = set()
    def add(path):
        if path.is_dir():
            for child in path.rglob('*'):
                if child.is_file(): add(child)
        elif path.is_file() and '__pycache__' not in path.parts and path.suffix not in {'.class', '.jar', '.pyc'}:
            assert not path.name.startswith('private-'), path
            selected.add(path)

    for run in ['output/week13-performance/formal-run', 'output/week13-optimization/formal-run']:
        summary = json.loads((ROOT/run/'summary.json').read_text())
        assert summary['fixture_cleaned'] and summary['private_fixture_files_removed'] and len(summary['stages']) == 12
        add(ROOT/run)
    for name in ['后端优化前后对比.pdf', '后端优化前后对比.md', '优化前后对比.csv', 'comparison.json',
                 '结果包说明.md',
                 'comparison-figures', '性能测试报告.pdf', '性能测试报告.md', 'aggregate.csv', 'figures',
                 'independent-writes-regression.json', 'independent-writes-regression.log',
                 'daily-items-regression-final.json', 'daily-items-regression-final.log',
                 'actor-guard-upgrade.json', 'actor-guard-upgrade.log', 'migration-v54.json', 'migration-v54.log',
                 'notifications-regression-final.log', 'unit-tests-final.log',
                 'visibility-plan-comparison.json', 'visibility-plan-comparison.log', 'final-run-console.log']:
        path=OUT/name
        assert path.exists(), path
        add(path)
    for name in ['backend/tests/performance', 'backend/docs/performance-optimization-2026-12-17.md',
                 'backend/src/main/java/cn/pandora/common/Writes.java',
                 'backend/src/main/java/cn/pandora/common/Events.java',
                 'backend/src/main/java/cn/pandora/task/TaskController.java',
                 'backend/src/main/java/cn/pandora/task/TaskService.java',
                 'backend/src/main/java/cn/pandora/workspace/WorkspaceController.java',
                 'backend/src/main/java/cn/pandora/workspace/ReminderService.java',
                 'backend/src/main/java/cn/pandora/workspace/EventsWorker.java',
                 'backend/src/main/resources/db/migration/V54__actor_write_guards.sql',
                 'backend/src/test/java/cn/pandora/common/EventsDeliveryEligibilityTest.java',
                 'backend/src/test/java/cn/pandora/common/IndependentWriteBoundaryTest.java',
                 'backend/src/test/java/cn/pandora/workspace/EventsWorkerBatchTest.java',
                 'backend/src/test/java/cn/pandora/workspace/ReminderScanTest.java',
                 'backend/scripts/check_independent_writes.py', 'backend/scripts/check_actor_guard_upgrade.py',
                 'backend/scripts/check_task_visibility_plan.py', 'backend/scripts/fixed_model_fixture.py',
                 'backend/scripts/migration_precheck.py', 'backend/scripts/check_daily_items.py',
                 'backend/scripts/check_apply_notifications.py', 'output/apply-notifications/report.json']:
        add(ROOT/name)
    add(ROOT/'output/apply-notifications/browser-report.json')
    for path in (ROOT/'output/apply-notifications').glob('*.png'):add(path)
    manifest={}
    for path in sorted(selected):
        data=path.read_bytes()
        if path.suffix in {'.json', '.log', '.csv', '.jtl', '.properties', '.md'}:
            text=data.decode('utf-8', errors='replace')
            assert not re.search(r'Bearer\s+[A-Za-z0-9_.~-]{25,}', text), path
            assert not re.search(r'(?:PANDORA_DB_PASSWORD|MYSQL_PWD)\s*[=:]\s*[^\s\"\']{4,}',text),path
        manifest[str(path.relative_to(ROOT))]={'bytes':len(data), 'sha256':hashlib.sha256(data).hexdigest()}
    (OUT/'SHA256SUMS.json').write_text(json.dumps(manifest,ensure_ascii=False,indent=2)+'\n')
    selected.add(OUT/'SHA256SUMS.json')
    archive=OUT/'后端优化复测结果包.zip'
    with zipfile.ZipFile(archive,'w',zipfile.ZIP_DEFLATED,compresslevel=6) as zipped:
        for path in sorted(selected):zipped.write(path,path.relative_to(ROOT))
    with zipfile.ZipFile(archive) as zipped:assert zipped.testzip() is None
    print(json.dumps({'archive':str(archive),'bytes':archive.stat().st_size,'files':len(selected),
                      'sha256':hashlib.sha256(archive.read_bytes()).hexdigest()},ensure_ascii=False))


if __name__=='__main__':
    main()
