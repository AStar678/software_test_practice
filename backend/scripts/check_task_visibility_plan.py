#!/usr/bin/env python3
"""Compare equivalent manager task-visibility plans on the performance fixture."""
import datetime as dt
import json
import os
from pathlib import Path
import sys
import subprocess

from fixed_model_fixture import Fixture, quote

ROOT=Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT/'backend/tests/performance'))
from run_week13 import seed
from migration_precheck import DEFAULT_OPTION_FILE


def main():
    out=ROOT/'output/week13-optimization';out.mkdir(parents=True,exist_ok=True)
    os.environ['PANDORA_HOLIDAY_BACKGROUND_ENABLED']='false';os.environ['PANDORA_HR_CONTRACT_SMS_ENABLED']='false'
    f=Fixture(port=18235,worker=True);f.log_path=out/'visibility-plan-service.log'
    private=out/'private-visibility-users.csv';snapshot=out/'private-visibility-baseline.sql';report={}
    try:
        with f:
            today=dt.datetime.now(dt.timezone(dt.timedelta(hours=8))).date()
            people=seed(f,256,1200,private,str(today+dt.timedelta(days=7)),str(today))
            # Match the benchmark's restored baseline, including freshly recreated table statistics.
            with snapshot.open('w') as handle:
                os.chmod(snapshot,0o600)
                subprocess.run(['mysqldump','--defaults-file='+str(DEFAULT_OPTION_FILE),'-h','127.0.0.1','-P','13306',
                    '--single-transaction','--set-gtid-purged=OFF','--no-tablespaces','--skip-comments',f.database],
                    stdout=handle,stderr=subprocess.PIPE,check=True)
            f.process.terminate();f.process.wait(timeout=20);f.db.import_sql(snapshot,f.database);f.restart()
            for index in range(30):
                assert f.call('GET','/tasks?limit=20',token=people[index]['token'])[0]==200
            for role,column,unit in [('alpha-one-head','team_id','fixture-company-alpha-one'),
                                     ('alpha-head','department_id','fixture-company-alpha')]:
                actor=quote(f.identities[role]['id']);org=quote('fixture-company')
                base='t.original_creator_id='+actor+' OR EXISTS (SELECT 1 FROM task_version_assignees a WHERE a.organization_id=t.organization_id AND a.version_id=t.current_version_id AND a.user_id='+actor+') OR EXISTS (SELECT 1 FROM task_business_owners b WHERE b.organization_id=t.organization_id AND b.task_id=t.id AND b.employee_id='+actor+')'
                tail=' WHERE a.organization_id=t.organization_id AND a.version_id=t.current_version_id AND u.active=1 AND pr.active=1 AND pr.account_type=\'employee\' AND ep.'+column+'='+quote(unit)+')'
                joins='employee_placements ep ON ep.organization_id=a.organization_id AND ep.employee_id=a.user_id JOIN users u ON u.organization_id=ep.organization_id AND u.id=ep.employee_id JOIN principals pr ON pr.organization_id=u.organization_id AND pr.id=u.id'
                optimized=joins.replace('JOIN users','STRAIGHT_JOIN users').replace('JOIN principals','STRAIGHT_JOIN principals')
                predicates={'before':base+' OR EXISTS (SELECT 1 FROM task_version_assignees a JOIN '+joins+tail,
                            'after':base+' OR EXISTS (SELECT 1 FROM task_version_assignees a FORCE INDEX (PRIMARY) STRAIGHT_JOIN '+optimized+tail}
                identities={};report[role]={}
                for name,predicate in predicates.items():
                    sql='SELECT t.* FROM tasks t WHERE t.organization_id='+org+' AND t.deleted_at IS NULL AND t.current_version_id IS NOT NULL AND ('+predicate+') ORDER BY t.created_at DESC,t.id'
                    rows=f.db.rows(sql);identities[name]={row[0] for row in rows}
                    plan=f.db.rows('EXPLAIN ANALYZE '+sql)
                    report[role][name]={'sql':sql,'rows':len(rows),'plan':plan}
                    print(role,name,plan[0][0].splitlines()[0],flush=True)
                assert identities['before']==identities['after'],'Visibility result changed'
                report[role]['same_visible_task_ids']=True
            report['fixture_cleaned']=False
        report['fixture_cleaned']=True
    finally:
        private.unlink(missing_ok=True);snapshot.unlink(missing_ok=True)
        (out/'visibility-plan-comparison.json').write_text(json.dumps(report,ensure_ascii=False,indent=2)+'\n')


if __name__=='__main__':main()
