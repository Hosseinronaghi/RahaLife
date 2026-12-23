import 'dart:convert';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:raha_life/core/database/app_database.dart';
import 'package:raha_life/core/sync/backup/local_backup_service.dart';
import 'package:raha_life/core/sync/backup/logical_drift_snapshot.dart';
import 'package:raha_life/core/sync/backup/sync_crypto_service.dart';

void main() {
  test('streamed ciphertext opens in compact reader and rejects tampering', () async {
    final service = SyncCryptoService();
    final parts = [for (final n in [1, 15, 33, 65537, 3]) Uint8List(n)..fillRange(0, n, n & 255)];
    final clear = parts.expand((p) => p).toList();
    final archive = await service.encryptParts(parts, clear.length);
    expect(await service.decrypt(archive), clear);
    archive.last ^= 1;
    await expectLater(service.decrypt(archive), throwsFormatException);
    await expectLater(service.encryptParts(parts, clear.length + 1), throwsStateError);
  });
  test('malformed active keys are never replaced automatically', () async {
    const storage = FlutterSecureStorage();
    for (final broken in ['', 'AA==', '!']) {
      FlutterSecureStorage.setMockInitialValues({'sync.master_key.v1': broken});
      await expectLater(SyncCryptoService().exportRecoveryKey(), throwsFormatException);
      expect(await storage.read(key: 'sync.master_key.v1'), broken);
    }
  });
  test('secondary recovery keys remain usable across restart', () async {
    final service = SyncCryptoService();
    final original = await service.exportRecoveryKey();
    final plain = Uint8List.fromList([0, 127, 255]);
    final archive = await service.encrypt(plain);
    FlutterSecureStorage.setMockInitialValues({});
    final other = await service.exportRecoveryKey();
    await service.importRecoveryKey(original);
    final restarted = SyncCryptoService();
    expect(await restarted.exportRecoveryKey(), other);
    expect(await restarted.decrypt(archive), plain);
    expect(archive, isNotEmpty);
  });
  test('cancel after decrypt keeps current preferences and records', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final service = LocalBackupService(
      logicalSnapshot: LogicalDriftSnapshotService(database: db),
    );
    final backup = await service.createEncryptedBackup();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('theme.mode', 'light');
    await expectLater(
      service.restoreEncryptedBackup(
        backup.bytes,
        confirm: (preview) async {
          expect(preview.settings, 1);
          expect(preview.plan?.total, 0);
          return false;
        },
      ),
      throwsA(isA<RestoreCancelled>()),
    );
    expect(prefs.getString('theme.mode'), 'light');
    expect(await db.select(db.syncChanges).get(), isEmpty);
  });
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({
      'federation.outbox': 'old-message',
      'federation.outbox.encrypted.v1': 'device-only-ciphertext',
      'theme.mode': 'dark',
    });
  });
  test(
    'portable backups exclude both old and encrypted device outboxes',
    () async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final crypto = SyncCryptoService();
      final service = LocalBackupService(
        crypto: crypto,
        logicalSnapshot: LogicalDriftSnapshotService(database: db),
      );
      final backup = await service.createEncryptedBackup();
      final payload =
          jsonDecode(utf8.decode(await crypto.decrypt(backup.bytes))) as Map;
      expect(payload['preferences'], {'theme.mode': 'dark'});
    },
  );
  test(
    'restoring an older backup does not replace this devices queue',
    () async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final crypto = SyncCryptoService();
      final service = LocalBackupService(
        crypto: crypto,
        logicalSnapshot: LogicalDriftSnapshotService(database: db),
      );
      final bytes = await crypto.encrypt(
        Uint8List.fromList(
          utf8.encode(
            jsonEncode({
              'format': 'raha-life-backup',
              'payloadVersion': 2,
              'entities': [],
              'preferences': {
                'federation.outbox': 'foreign-old-message',
                'federation.outbox.encrypted.v1': 'foreign-key-ciphertext',
                'theme.mode': 'light',
              },
            }),
          ),
        ),
      );
      await service.restoreEncryptedBackup(bytes, confirm: (_) async => true);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('federation.outbox'), 'old-message');
      expect(
        prefs.getString('federation.outbox.encrypted.v1'),
        'device-only-ciphertext',
      );
      expect(prefs.getString('theme.mode'), 'light');
    },
  );
}
