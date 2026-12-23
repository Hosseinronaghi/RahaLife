"""Disposable GitHub hosted Windows profiles only. Never use a user's DB."""
import json
import os
from pathlib import Path
import sqlite3
import subprocess
import time
import uuid

if os.getenv('RUNNER_ENVIRONMENT') != 'github-hosted' or os.getenv('GITHUB_ACTIONS') != 'true':
    raise SystemExit('Requires disposable hosted runner')
base = Path(os.environ['APPDATA'])
def databases():
    return list(base.rglob('raha_life.sqlite'))


def launch(folder):
    exe = Path(folder,'raha_life.exe').resolve()
    with subprocess.Popen([exe],cwd=exe.parent) as proc:
        try:
            for _ in range(30):
                time.sleep(1)
                if proc.poll() is not None:
                    raise RuntimeError(f'{folder} exited early: {proc.returncode}')
                if databases():
                    time.sleep(8)
                    assert proc.poll() is None
                    return
            raise RuntimeError('No SQLite profile')
        finally:
            if proc.poll() is None:
                proc.terminate()
                proc.wait(timeout=10)


assert not databases()
launch('old')
db, = databases()
print('Original path:',db.relative_to(base))
key = str(uuid.uuid4())
payload = json.dumps(dict(id=key,title='آزمون رها',plainText='متن',
                          deltaJson=json.dumps([{'insert':'متن\n'}]),updatedAt='2026-11-25T00:00:00Z'))
with sqlite3.connect(db) as conn:
    conn.execute('INSERT INTO entity_documents(id,entity_type,payload_json,version,device_id,created_at,updated_at) VALUES(?,?,?,?,?,?,?)',
                 (key,'rich_note',payload,1,'store-fixture',1795564800,1795564800))
conn.close()
for folder in ['payload','unpacked']:
    launch(folder)
    assert databases()==[db]
    with sqlite3.connect(db) as conn:
        assert conn.execute('PRAGMA quick_check').fetchall()==[('ok',)]
        assert conn.execute('SELECT payload_json FROM entity_documents WHERE id=? AND deleted_at IS NULL',(key,)).fetchone()==(payload,)
    conn.close()
    print(folder,'startup, original path, SQLite integrity and Persian fixture passed')
