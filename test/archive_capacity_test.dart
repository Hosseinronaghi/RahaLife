import 'dart:io';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:drift/native.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:raha_life/core/database/app_database.dart';
import 'package:raha_life/core/persistence/attachments.dart';
import 'package:raha_life/core/persistence/drift_entity_repository.dart';
import 'package:raha_life/core/sync/backup/local_backup_service.dart';
import 'package:raha_life/core/sync/backup/logical_drift_snapshot.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  if (!const bool.fromEnvironment('RAHA_CAPACITY')) {
    test('three full-sized files', () {}, skip: 'Set RAHA_CAPACITY to run the separate disk stress test');
    return;
  }
  test('three distinct 32 MiB files survive compact backup and confirmed restore', () async {
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({'sync.device.v1': 'capacity-test'});
    final dir = await Directory.systemTemp.createTemp();
    addTearDown(() => dir.delete(recursive: true));
    final source = AppDatabase.forTesting(NativeDatabase(File('${dir.path}/source')));
    final store = AttachmentStore(repository: DriftEntityRepository(database: source));
    final expected = <String, Digest>{};
    final timer = Stopwatch()..start();
    for (var i = 0; i < 3; i++) {
      final bytes = Uint8List(32 * 1024 * 1024);
      bytes.fillRange(0, bytes.length, i + 10);
      final metadata = await store.put(bytes, 'file-$i.bin');
      expected[metadata['path'] as String] = sha256.convert(bytes);
    }
    expect(expected.length, 3);
    final service = LocalBackupService(logicalSnapshot: LogicalDriftSnapshotService(database: source));
    final archive = (await service.createEncryptedBackup()).bytes;
    await source.close();
    expect(archive.length, greaterThan(128 * 1024 * 1024));
    expect(archive.length, lessThanOrEqualTo(LocalBackupService.maxBackupBytes));
    final db = AppDatabase.forTesting(NativeDatabase(File('${dir.path}/target')));
    addTearDown(db.close);
    final reader = LocalBackupService(logicalSnapshot: LogicalDriftSnapshotService(database: db));
    final target = AttachmentStore(repository: DriftEntityRepository(database: db));
    final summary = await reader.restoreEncryptedBackup(archive, confirm: (preview) async {
      expect(preview.plan!.attachments, 3);
      expect(preview.plan!.conflicts, 0);
      expect(preview.plan!.total, 3075);
      return true;
    });
    expect(summary.entityCount, 3075);
    for (final item in expected.entries) {
      expect(sha256.convert(await target.read(item.key)), item.value);
    }
    // ignore: avoid_print
    print('CAPACITY archive=${archive.length} elapsedMs=${timer.elapsedMilliseconds} peakRss=${ProcessInfo.maxRss}');
  }, timeout: const Timeout(Duration(minutes: 15)));
}
