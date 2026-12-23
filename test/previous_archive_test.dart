import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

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
  test('old encrypted archive is inert until confirmed and restores intact', () async {
    final phase = Platform.environment['RAHA_FIXTURE_PHASE'];
    final folder = Platform.environment['RUNNER_TEMP'];
    // Test-only storage. Never load credentials from a device.
    FlutterSecureStorage.setMockInitialValues({
      'sync.master_key.v1': base64UrlEncode(List.generate(32, (i) => i)),
    });
    SharedPreferences.setMockInitialValues({'sync.device.v1': 'archive-test'});
    final content = Uint8List.fromList(List.generate(33000, (i) => i % 251));
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final destination = DriftEntityRepository(database: db);
    final service = LocalBackupService(
      logicalSnapshot: LogicalDriftSnapshotService(database: db),
    );
    late Uint8List archive;
    late String path;
    if (phase != 'candidate') {
      final source = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(source.close);
      final repo = DriftEntityRepository(database: source);
      final file = await AttachmentStore(repository: repo).put(content, 'پیوست.bin');
      path = file['path'] as String;
      final old = LocalBackupService(
        logicalSnapshot: LogicalDriftSnapshotService(database: source),
      );
      archive = (await old.createEncryptedBackup()).bytes;
      if (phase == 'baseline') {
        await File('$folder/fixture.gcm').writeAsBytes(archive);
        await File('$folder/fixture.path').writeAsString(path);
        return;
      }
    } else {
      archive = await File('$folder/fixture.gcm').readAsBytes();
      path = await File('$folder/fixture.path').readAsString();
    }
    final preview = await service.previewEncryptedBackup(archive);
    expect(preview.plan?.total, 3);
    expect(await db.select(db.entityDocuments).get(), isEmpty);
    await expectLater(
      service.restoreEncryptedBackup(archive, confirm: (_) async => false),
      throwsA(isA<RestoreCancelled>()),
    );
    expect(await db.select(db.entityDocuments).get(), isEmpty);
    await service.restoreEncryptedBackup(archive, confirm: (_) async => true);
    expect(await AttachmentStore(repository: destination).read(path), content);
  });
}
