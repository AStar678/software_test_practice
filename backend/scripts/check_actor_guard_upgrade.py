#!/usr/bin/env python3
"""Verify that a V53 command's idempotent replay survives the V54 actor guard upgrade."""
import argparse
import json
import os
from pathlib import Path
import uuid
from fixed_model_fixture import Fixture


def main():
    parser=argparse.ArgumentParser();parser.add_argument('--before-jar',type=Path,required=True)
    parser.add_argument('--after-jar',type=Path,required=True);args=parser.parse_args()
    out=Path(__file__).resolve().parents[2]/'output/week13-optimization'
    original=os.environ.get('PANDORA_FIXTURE_JAR')
    os.environ['PANDORA_FIXTURE_JAR']=str(args.before_jar.resolve())
    os.environ['PANDORA_HOLIDAY_BACKGROUND_ENABLED']='false'
    f=Fixture(port=18236);f.log_path=out/'actor-guard-upgrade-service.log'
    try:
        with f:
            token=f.login('alpha-one-employee')[1]['token'];day=f.call('GET','/home',token=token)[1]['businessDate']
            key='upgrade-'+uuid.uuid4().hex;body={'date':day,'body':'Original command'}
            status,first=f.call('POST','/daily-items',body,token,key);assert status==200
            assert f.db.scalar('SELECT MAX(CAST(version AS UNSIGNED)) FROM flyway_schema_history')==53
            f.launch_args[2]=str(args.after_jar.resolve());f.restart()
            assert f.db.scalar('SELECT MAX(CAST(version AS UNSIGNED)) FROM flyway_schema_history')==54
            status,replay=f.call('POST','/daily-items',body,token,key)
            assert status==200 and first['id']==replay['id']
            assert f.db.scalar('SELECT COUNT(*) FROM daily_items')==1
            report={'pass':True,'same_id_after_upgrade':True,'item_count':1,
                    'guard_count':f.db.scalar('SELECT COUNT(*) FROM actor_write_guards'),'status':status}
        report['fixture_cleaned']=True
        (out/'actor-guard-upgrade.json').write_text(json.dumps(report,indent=2)+'\n')
        print('PASS original V53 command replays once after V54 upgrade')
    finally:
        if original is None:os.environ.pop('PANDORA_FIXTURE_JAR',None)
        else:os.environ['PANDORA_FIXTURE_JAR']=original


if __name__=='__main__':main()
