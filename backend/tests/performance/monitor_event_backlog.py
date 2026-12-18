#!/usr/bin/env python3
"""Read-only, 10-second event backlog observation for an owned Week13 fixture."""
import argparse
import csv
import json
from pathlib import Path
import re
import sys
import time

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / 'scripts'))
from migration_precheck import Mysql, DEFAULT_OPTION_FILE


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('run', type=Path)
    args = parser.parse_args()
    deadline = time.monotonic() + 1200
    database = None
    while time.monotonic() < deadline:
        log = args.run / 'application.log'
        if log.exists():
            matches = re.findall(r'Migrating schema `([^`]+)`', log.read_text(errors='replace'))
            if matches:
                database = matches[0]
                break
        time.sleep(2)
    if database is None:
        raise RuntimeError('No owned fixture found')
    db = Mysql(database, DEFAULT_OPTION_FILE)
    with (args.run / 'event-backlog.csv').open('w') as handle:
        writer = csv.writer(handle)
        writer.writerow(['timestamp', 'pending_events', 'oldest_pending_seconds', 'recipientless_pending'])
        while time.monotonic() < deadline:
            summary = args.run / 'summary.json'
            if summary.exists() and json.loads(summary.read_text()).get('fixture_cleaned'):
                break
            try:
                rows = db.rows("SELECT COUNT(*),COALESCE(TIMESTAMPDIFF(SECOND,MIN(occurred_at),UTC_TIMESTAMP()),0),"
                               "COALESCE(SUM(JSON_LENGTH(recipients_json)=0),0) FROM domain_events WHERE status='pending'")
                writer.writerow([int(time.time()*1000), *rows[0]])
                handle.flush()
            except Exception:
                # Restoration drops/recreates fixture tables between stages.
                pass
            time.sleep(10)


if __name__ == '__main__':
    main()
