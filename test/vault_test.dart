import 'package:raha_life/core/database/vault_settings.dart';
import 'dart:io';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:raha_life/core/database/vault_native.dart';
import 'package:raha_life/core/migration/safe_upgrade_platform_native.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late File file;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    final dir = await Directory.systemTemp.createTemp();
    addTearDown(() => dir.delete(recursive: true));
    file = File('${dir.path}/db');
    final db = sqlite3.open(file.path);
    db.execute('PRAGMA user_version=7');
    db.execute('PRAGMA journal_mode=WAL');
    db.execute('CREATE TABLE fixture(id PRIMARY KEY, value BLOB)');
    db.execute("INSERT INTO fixture VALUES('یادداشت',randomblob(37000))");
    db.close();
  });
  test('consent, encrypted reopen, migration snapshot and lost credential', () async {
    expect(await prepareVault(file, 7), isNull);
    final old = sqlite3.open(file.path);
    final payload = old.select('SELECT value FROM fixture').single['value'];
    old.close();
    await requestEncryption();
    final key = (await prepareVault(file, 7))!;
    expect(isPlain(file), isFalse);
    expect(await databaseKey(file), key);
    await snapshotBeforeUpgrade(file, 8, key: key);
    for (final path in [file.path, '${file.path}.pre-7-to-8.bak']) {
      expect(isPlain(File(path)), isFalse);
      final locked = sqlite3.open(path, mode: OpenMode.readOnly);
      expect(() => locked.select('SELECT * FROM fixture'), throwsA(isA<SqliteException>()));
      locked.close();
      final db = sqlite3.open(path, mode: OpenMode.readOnly);
      unlockDatabase(db, key);
      final row = db.select('SELECT * FROM fixture').single;
      expect(row['id'], 'یادداشت');
      expect(row['value'], payload);
      db.close();
    }
    final bytes = file.readAsBytesSync();
    FlutterSecureStorage.setMockInitialValues({});
    await expectLater(prepareVault(file, 7), throwsStateError);
    expect(file.readAsBytesSync(), bytes);
  });
  test('rollback before promotion and reject newer schema', () async {
    file.renameSync('${file.path}.rollback');
    expect(await prepareVault(file, 7), isNull);
    expect(file.existsSync(), isTrue);
    await requestEncryption();
    await expectLater(prepareVault(file, 6), throwsStateError);
    final db = sqlite3.open(file.path);
    expect(db.select('SELECT id FROM fixture').single['id'], 'یادداشت');
    db.close();
  });
}
