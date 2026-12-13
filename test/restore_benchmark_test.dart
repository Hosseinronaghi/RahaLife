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
  test(
    'preview a populated database with 10000 notes and a 4 MiB file',
    () async {
      FlutterSecureStorage.setMockInitialValues({});
      SharedPreferences.setMockInitialValues({});
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final snapshot = LogicalDriftSnapshotService(database: db);
      final service = LocalBackupService(logicalSnapshot: snapshot);
      final store = AttachmentStore(
        repository: DriftEntityRepository(database: db),
      );
      await store.put(Uint8List(4 * 1024 * 1024), 'synthetic.bin');
      for (var page = 0; page < 50; page++) {
        final rows = [
          for (var i = page * 200; i < (page + 1) * 200; i++)
            {
              'id': 'id-$i',
              'entityType': 'rich_note',
              'deviceId': 'offline',
              'version': 1,
              'payload': {
                'id': 'id-$i',
                'title': 'برنامهٔ روز $i',
                'plainText': 'یادداشت آزمایشی ' * 10,
              },
              'createdAtUtc': '2026-01-01T00:00:00Z',
              'updatedAtUtc': '2026-01-01T00:00:00Z',
            },
        ];
        await snapshot.mergeEntities(rows);
      }
      final bytes = (await service.createEncryptedBackup()).bytes;
      final before = ProcessInfo.currentRss;
      final timer = Stopwatch()..start();
      final preview = await service.previewEncryptedBackup(bytes);
      timer.stop();
      final after = ProcessInfo.currentRss;
      expect(preview.plan!.writes, 0);
      expect(preview.plan!.total, 10129);
      expect(preview.plan!.attachments, 1);
      expect(preview.plan!.conflicts, 0);
      // ignore: avoid_print
      print(
        'backup=${bytes.length} elapsedMs=${timer.elapsedMilliseconds} rssBefore=$before rssAfter=$after processPeak=${ProcessInfo.maxRss}',
      );
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );
}
