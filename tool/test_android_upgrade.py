"""Verify an in-place update on a disposable emulator using only synthetic data."""
from contextlib import closing
import base64
import hashlib
import json
import os
from pathlib import Path
import sqlite3
import subprocess
import sys
import tempfile
import time
import uuid


def command(*args, **kwargs):
    return subprocess.run(args, check=True, timeout=90, **kwargs).stdout


def adb(*args, **kwargs):
    return command('adb', '-e', *args, **kwargs)


def output(*args):
    return adb(*args, stdout=subprocess.PIPE).decode().strip()


def launch(app_id):
    adb('shell', 'monkey', '-p', app_id, '-c',
        'android.intent.category.LAUNCHER', '1')


def database_path(app_id):
    for _ in range(45):
        matches = output('shell', 'run-as', app_id, 'find', '.', '-name',
                         'raha_life.sqlite').splitlines()
        if matches:
            return matches[0]
        time.sleep(1)
    raise RuntimeError('Raha Life did not open its SQLite database')


def snapshot(app_id, database, path, *, stop=True):
    if stop:
        adb('shell', 'am', 'force-stop', app_id)
    for suffix in ('', '-wal'):
        name = database + suffix
        Path(str(path) + suffix).unlink(missing_ok=True)
        try:
            data = adb('exec-out', 'run-as', app_id, 'cat', name,
                       stdout=subprocess.PIPE, stderr=subprocess.PIPE)
        except subprocess.CalledProcessError:
            if not suffix:
                raise
        else:
            Path(str(path) + suffix).write_bytes(data)


def wait_for_schema(app_id, database, temporary):
    # SQLite creates the file before Drift finishes the schema transaction.
    # Read disposable copies while the app is still running; never stop the
    # baseline while its first schema transaction may still be in flight.
    probe = Path(temporary) / 'schema-probe.sqlite'
    for _ in range(45):
        snapshot(app_id, database, probe, stop=False)
        try:
            with closing(sqlite3.connect(f'{probe.as_uri()}?mode=ro', uri=True)) as db:
                ready = db.execute(
                    "SELECT 1 FROM sqlite_master WHERE type='table' "
                    "AND name='entity_documents'"
                ).fetchone()
                if ready:
                    return
        except sqlite3.DatabaseError:
            pass  # A live copy may race a checkpoint; retry the probe only.
        time.sleep(1)
    raise RuntimeError('Baseline app did not finish initializing the note schema')


def main():
    old_apk, new_apk = sys.argv[1:]
    root = Path(os.environ['ANDROID_HOME'])
    aapt = max((root / 'build-tools').glob('*/aapt'),
               key=lambda p: tuple(int(n) for n in p.parent.name.split('.')
                                   if n.isdigit()))

    def identity(apk):
        info = command(str(aapt), 'dump', 'badging', apk, stdout=subprocess.PIPE)
        package = next(line for line in info.decode().splitlines()
                       if line.startswith('package:'))
        fields = {field.split('=', 1)[0]: field.split('=', 1)[1].strip("'")
                  for field in package.split() if '=' in field}
        return fields['name'], int(fields['versionCode'])

    old_app, old_version = identity(old_apk)
    new_app, new_version = identity(new_apk)
    assert old_app == new_app and new_version > old_version, (old_app, new_app)
    assert output('shell', 'getprop', 'ro.kernel.qemu') == '1'
    installed = output('shell', 'pm', 'list', 'packages', new_app).splitlines()
    assert f'package:{new_app}' not in installed, 'A clean emulator is required'

    marker = str(uuid.uuid4())
    title = 'Synthetic upgrade fixture ' + marker
    body = 'متن ساختگی برای آزمون ارتقا'
    payload = json.dumps({
        'id': marker, 'title': title, 'plainText': body,
        'deltaJson': json.dumps([{'insert': body + '\n'}]),
        'updatedAt': '2026-11-25T00:00:00Z',
    })
    with tempfile.TemporaryDirectory() as temporary:
        old_db = Path(temporary) / 'baseline.sqlite'
        new_db = Path(temporary) / 'upgraded.sqlite'
        adb('install', old_apk)
        launch(old_app)
        db_path = database_path(old_app)
        wait_for_schema(old_app, db_path, temporary)
        snapshot(old_app, db_path, old_db)
        with sqlite3.connect(old_db) as db:
            db.execute('PRAGMA journal_mode=DELETE')
            db.execute('''
                INSERT INTO entity_documents
                    (id, entity_type, payload_json, version, device_id, created_at, updated_at)
                VALUES (?, 'rich_note', ?, 1, 'upgrade-fixture', 1795564800, 1795564800)
            ''', (marker, payload))
            plan = json.dumps({
                'id': marker + '-plan', 'name': 'Fixture', 'dosage': '1',
                'form': 'tablet', 'time': '10:15', 'courseType': 'fixedDate',
                'endDate': '2099-12-31', 'active': True,
                'reminder': {'enabled': True, 'repeat': 'daily', 'kind': 'notification'}
            })
            db.execute("INSERT INTO entity_documents "
                       "(id,entity_type,payload_json,version,device_id,created_at,updated_at) "
                       "VALUES (?, 'medication_plan', ?, 1, 'upgrade-fixture', 1704067200, 1704067200)",
                       (marker + '-plan', plan))
            raw = bytes(range(256)) * 150
            blob = hashlib.sha256(raw).hexdigest()
            parts = [raw[:32768], raw[32768:]]
            documents = [('attachment_blob', {'id': blob, 'size': len(raw),
                          'name': 'پیوست.bin', 'chunks': len(parts)})]
            for index, data in enumerate(parts):
                documents.append(('attachment_chunk', {
                    'id': f'{blob}:{index}', 'attachmentId': blob, 'index': index,
                    'bytes': base64.b64encode(data).decode('ascii')}))
            for kind, record in documents:
                db.execute("INSERT INTO entity_documents "
                           "(id,entity_type,payload_json,version,device_id,created_at,updated_at) "
                           "VALUES (?, ?, ?, 1, 'upgrade-fixture', 1704067200, 1704067200)",
                           (record['id'], kind, json.dumps(record)))
        # Write the synthetic fixture into the stopped app sandbox. No external
        # device or user database is read or written.
        adb('shell', 'run-as', old_app, 'rm', '-f', db_path + '-wal', db_path + '-shm')
        adb('shell', '-T', f'run-as {old_app} sh -c "cat > {db_path}"',
            input=old_db.read_bytes())

        adb('install', '-r', new_apk)
        adb('shell', 'pm', 'grant', new_app, 'android.permission.POST_NOTIFICATIONS')
        launch(new_app)
        database_path(new_app)
        time.sleep(8)
        assert output('shell', 'pidof', new_app), 'The upgraded app did not stay open'
        def preferences():
            return output('shell', 'run-as', new_app, 'cat', 'shared_prefs/FlutterSharedPreferences.xml')

        for _ in range(60):
            prefs = preferences()
            if 'reminders.refill.ready' in prefs and marker + '-plan' in prefs:
                break
            time.sleep(1)
        else:
            raise RuntimeError('No foreground medication schedule was recorded')
        print('PASS: upgrade registered reminders for the existing course')
        snapshot(new_app, db_path, new_db, stop=False)
        with sqlite3.connect(new_db) as db:
            assert db.execute('PRAGMA quick_check').fetchone() == ('ok',)
            for kind, record in documents:
                row = db.execute("SELECT payload_json FROM entity_documents "
                                 "WHERE id=? AND entity_type=? AND deleted_at IS NULL",
                                 (record['id'], kind)).fetchone()
                assert row and json.loads(row[0]) == record, 'Attachment changed during upgrade'
            print('PASS: multi-part attachment retained')
            restored = db.execute(
                "SELECT payload_json FROM entity_documents WHERE entity_type='rich_note' AND id=?",
                (marker,),
            ).fetchone()
        assert restored is not None, 'The note was lost during the upgrade'
        assert json.loads(restored[0])['title'] == title
        assert json.loads(restored[0])['plainText'] == body
        with sqlite3.connect(new_db) as db:
            assert db.execute('SELECT payload_json FROM entity_documents WHERE id=? AND deleted_at IS NULL',
                              (marker + '-plan',)).fetchone() == (plan,)
    print(f'PASS: Android debug upgrade {old_version} -> {new_version}; original note retained')


    # Trigger consent only in this fresh, synthetic emulator sandbox. Force
    # reminder registration to generate fresh proof on both cold starts.
    for initial in (True, False):
        adb('shell', 'am', 'force-stop', new_app)
        folder = db_path.rsplit('/', 1)[0]
        adb('shell', 'run-as', new_app, 'rm', '-f', folder + '/probe-result')
        adb('shell', '-T', f'run-as {new_app} sh -c "cat > {folder}/upgrade-probe"',
            input=b'encrypt' if initial else b'reopen')
        launch(new_app)
        for _ in range(90):
            # Preferences persist across process launches. Wait for a newly
            # committed report before reading flags from the current launch.
            if 'probe-result' in output('shell', 'run-as', new_app, 'ls', folder).splitlines():
                prefs = preferences()
                if 'reminders.refill.ready' in prefs and 'local.database.encrypted' in prefs:
                    break
            time.sleep(1)
        else:
            prefs = preferences()
            print('Requested:', 'local.database.encrypt.next' in prefs,
                  'Enabled:', 'local.database.encrypted' in prefs,
                  'Refill:', 'reminders.refill.ready' in prefs)
            raise RuntimeError('Encrypted cold start did not finish')
        result = json.loads(output('exec-out', 'run-as', new_app, 'cat', folder + '/probe-result'))
        assert result['phase'] == ('encrypt' if initial else 'reopen')
        actual = {(kind, row['id']): row for kind, row in result['rows']}
        assert len(actual) == 5
        assert actual['rich_note', marker] == json.loads(payload)
        assert actual['medication_plan', marker + '-plan'] == json.loads(plan)
        for kind, row in documents:
            assert actual[kind, row['id']] == row
        adb('shell', 'run-as', new_app, 'rm', '-f', folder + '/probe-result')
        data = adb('exec-out', 'run-as', new_app, 'cat', db_path, stdout=subprocess.PIPE)
        assert len(data) >= 512 and not data.startswith(b'SQLite format 3')
        assert marker.encode() not in data
        print('PASS: encrypted Android migration' if initial else 'PASS: encrypted Android reopen')

    # Put the disposable emulator app in the background, simulate normal
    # process reclamation (not force-stop), and run the OS job immediately.
    adb('shell', 'input', 'keyevent', 'KEYCODE_HOME')
    # ActivityManager can ignore am kill while the activity is still in
    # transition. Retry normal background reclamation, never force-stop,
    # and require two consecutive observations with no application process.
    def app_processes():
        names = output('shell', 'ps', '-A', '-o', 'NAME').splitlines()
        return [n.strip() for n in names
                if n.strip() == new_app or n.strip().startswith(new_app + ':')]

    for attempt in range(24):
        time.sleep(3)
        adb('shell', 'am', 'kill', '--user', '0', new_app)
        time.sleep(2)
        if app_processes():
            continue
        time.sleep(1)
        if not app_processes():
            print('PASS: confirmed process exit on attempt', attempt + 1)
            break
    else:
        raise AssertionError('App process did not exit: ' + str(app_processes()))
    assert 'reminders.lastRefill' not in preferences(), 'Expected a fresh job run'
    adb('shell', 'cmd', 'jobscheduler', 'run', '-f', new_app, '4045001')
    for _ in range(75):
        if 'reminders.lastRefill' in preferences():
            print('PASS: Android ran the background refill with no UI process')
            return
        time.sleep(1)
    raise RuntimeError('Background reminder refresh did not complete')


if __name__ == '__main__':
    main()
