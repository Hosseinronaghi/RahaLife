import 'dart:convert';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:raha_life/core/persistence/attachments.dart';
import 'package:raha_life/core/persistence/drift_entity_repository.dart';
import 'package:drift/native.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:raha_life/core/database/app_database.dart';
import 'package:raha_life/core/sync/backup/local_backup_service.dart';
import 'package:raha_life/core/sync/backup/logical_drift_snapshot.dart';
import 'package:raha_life/core/sync/backup/sync_crypto_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppDatabase db;
  late LocalBackupService service;
  late LogicalDriftSnapshotService snapshot;
  final data = Uint8List(32769);
  final id = sha256.convert(data).toString();
  Map<String, Object?> row(
    String type,
    String key, [
    Map<String, Object?> extras = const {},
  ]) => {
    'id': key,
    'deviceId': 'phone',
    'entityType': type,
    'payload': {'id': key, ...extras},
    'createdAtUtc': '2026-01-01T00:00:00Z',
    'updatedAtUtc': '2026-01-02T00:00:00Z',
  };
  List<Map<String, Object?>> rows() => [
    row('project', 'p', {'path': 'raha-attachment:$id'}),
    row('rich_note', 'n'),
    row('attachment_blob', id, {
      'size': 32769,
      'chunks': 2,
      'name': 'demo.bin',
    }),
    for (var i = 0; i < 2; i++)
      row('attachment_chunk', '$id:$i', {
        'attachmentId': id,
        'index': i,
        'bytes': base64Encode(i == 0 ? data.sublist(0, 32768) : [0]),
      }),
  ];
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({'theme.mode': 'dark'});
    db = AppDatabase.forTesting(NativeDatabase.memory());
    snapshot = LogicalDriftSnapshotService(database: db);
    service = LocalBackupService(logicalSnapshot: snapshot);
  });
  tearDown(() async => db.close());
  Future<Uint8List> pack(List records, {int version = 2}) =>
      SyncCryptoService().encrypt(
        utf8.encode(
          jsonEncode({
            'format': 'raha-life-backup',
            'payloadVersion': version,
            'entities': records,
            'createdAtUtc': '2026-01-01T00:00:00Z',
            'preferences': {'theme.mode': 'light'},
          }),
        ),
      );
  Future<void> unchanged() async {
    expect(await snapshot.exportEntities(), isEmpty);
    expect(await db.select(db.syncChanges).get(), isEmpty);
    expect(await db.select(db.syncConflicts).get(), isEmpty);
    expect(
      await db
          .customSelect(
            "SELECT 1 FROM sqlite_master WHERE name='backup_restore_journal'",
          )
          .get(),
      isEmpty,
    );
    expect(
      (await SharedPreferences.getInstance()).getString('theme.mode'),
      'dark',
    );
  }

  test(
    'standalone preview, cancellation and failed callback leave no traces',
    () async {
      final bytes = await pack(rows());
      final preview = await service.previewEncryptedBackup(bytes);
      expect(preview.plan!.total, 5);
      expect(preview.plan!.attachments, 1);
      expect(
        preview.plan!.items.singleWhere((e) => e.attachment).label,
        'demo.bin',
      );
      expect(preview.settings, 1);
      expect(() => preview.plan!.items.clear(), throwsUnsupportedError);
      await unchanged();
      await expectLater(
        service.restoreEncryptedBackup(bytes, confirm: (_) async => false),
        throwsA(isA<RestoreCancelled>()),
      );
      await unchanged();
      await expectLater(
        service.restoreEncryptedBackup(
          bytes,
          confirm: (_) async => throw StateError('closed'),
        ),
        throwsStateError,
      );
      await unchanged();
    },
  );
  test('invalid input never reaches confirmation', () async {
    final bad = await pack(rows());
    final envelope = jsonDecode(utf8.decode(bad)) as Map;
    final mac = base64Url.decode(envelope['mac']);
    mac[0] ^= 1;
    envelope['mac'] = base64UrlEncode(mac);
    for (final bytes in [
      utf8.encode(jsonEncode(envelope)),
      await pack(rows()..removeLast()),
      await pack([row('rich_note', 'x'), row('rich_note', 'x')]),
      await pack([
        {
          ...row('project', 'p'),
          'clock': {'d': -1},
        },
      ]),
      await pack([
        {...row('project', 'p'), 'deletedAtUtc': 'invalid'},
      ]),
      await pack([], version: 99),
    ]) {
      await expectLater(
        service.restoreEncryptedBackup(
          bytes,
          confirm: (_) => fail('invalid backup approved'),
        ),
        throwsFormatException,
      );
      await unchanged();
    }
  });
  test(
    'preview matches insert, update, keep, deletion and conflict after explicit approval',
    () async {
      Map<String, Object?> note(String k) =>
          row('rich_note', k, {'title': 'یادداشت $k'});
      await snapshot.mergeEntities([
        for (final key in ['keep', 'update', 'delete', 'conflict']) note(key),
      ]);
      final original = await snapshot.exportEntities();
      final bytes = await pack([
        note('new'),
        note('keep'),
        {...note('update'), 'version': 2},
        {
          ...note('delete'),
          'version': 2,
          'deletedAtUtc': '2026-01-03T00:00:00Z',
        },
        {...note('conflict'), 'deviceId': 'desktop'},
      ]);
      final result = await service.restoreEncryptedBackup(
        bytes,
        confirm: (preview) async {
          final plan = preview.plan!;
          expect(plan.items.map((e) => e.action), [
            RestoreAction.insert,
            RestoreAction.keep,
            RestoreAction.update,
            RestoreAction.remove,
            RestoreAction.conflict,
          ]);
          expect([plan.writes, plan.deletions, plan.conflicts], [3, 1, 1]);
          expect(await snapshot.exportEntities(), original);
          expect(await db.select(db.syncChanges).get(), hasLength(4));
          expect(await db.select(db.syncConflicts).get(), isEmpty);
          return true;
        },
      );
      expect(result.entityCount, 3);
      expect(await db.select(db.syncConflicts).get(), hasLength(1));
      expect(await db.select(db.syncChanges).get(), hasLength(7));
      expect(
        (await SharedPreferences.getInstance()).getString('theme.mode'),
        'light',
      );
    },
  );
  test(
    'new local edit while dialog is open invalidates prior approval',
    () async {
      final bytes = await pack([row('rich_note', 'n')]);
      await expectLater(
        service.restoreEncryptedBackup(
          bytes,
          confirm: (_) async {
            await snapshot.mergeEntities([
              {
                ...row('rich_note', 'n', {'title': 'local'}),
                'deviceId': 'local',
              },
            ]);
            return true;
          },
        ),
        throwsA(isA<RestorePlanChanged>()),
      );
      expect(await db.select(db.syncConflicts).get(), isEmpty);
      expect(await db.select(db.syncChanges).get(), hasLength(1));
      expect(
        (await SharedPreferences.getInstance()).getString('theme.mode'),
        'dark',
      );
    },
  );
  test('legacy preview does not invent counts or restore on cancel', () async {
    await expectLater(
      service.restoreEncryptedBackup(
        await pack([], version: 1),
        confirm: (p) async {
          expect(p.plan, isNull);
          return false;
        },
      ),
      throwsA(isA<RestoreCancelled>()),
    );
    await unchanged();
  });
  test(
    'repeated preview does not resume an earlier preference journal',
    () async {
      await db.customStatement(
        'CREATE TABLE backup_restore_journal (id INTEGER PRIMARY KEY, settings_json TEXT NOT NULL, legacy INTEGER NOT NULL)',
      );
      await db.customStatement(
        'INSERT INTO backup_restore_journal VALUES (1,?,0)',
        [
          jsonEncode({'theme.mode': 'light'}),
        ],
      );
      final bytes = await pack(rows());
      for (var i = 0; i < 2; i++) {
        await service.previewEncryptedBackup(bytes);
      }
      expect(
        (await SharedPreferences.getInstance()).getString('theme.mode'),
        'dark',
      );
      expect(
        await db.customSelect('SELECT * FROM backup_restore_journal').get(),
        hasLength(1),
      );
    },
  );

  test(
    'new device previews encrypted 4025 export only after key import, then restores exact bytes',
    () async {
      final crypto = SyncCryptoService();
      final originalKey = await crypto.exportRecoveryKey();
      final original = AttachmentStore(
        repository: DriftEntityRepository(database: db),
      );
      final file = await original.put(data, 'پیوست.bin');
      final package = await service.createEncryptedBackup();
      await db.close();
      db = AppDatabase.forTesting(NativeDatabase.memory());
      snapshot = LogicalDriftSnapshotService(database: db);
      service = LocalBackupService(logicalSnapshot: snapshot);
      FlutterSecureStorage.setMockInitialValues({});
      final deviceKey = await crypto.exportRecoveryKey();
      await expectLater(
        service.previewEncryptedBackup(package.bytes),
        throwsFormatException,
      );
      await crypto.importRecoveryKey(originalKey);
      final preview = await service.previewEncryptedBackup(package.bytes);
      expect(preview.plan!.attachments, 1);
      await unchanged();
      await service.restoreEncryptedBackup(
        package.bytes,
        confirm: (p) async =>
            p.plan!.attachments == 1 && p.plan!.conflicts == 0,
      );
      final other = AttachmentStore(
        repository: DriftEntityRepository(database: db),
      );
      expect(await other.read(file['path'] as String), data);
      expect(await crypto.exportRecoveryKey(), deviceKey);
    },
  );

  test(
    '4027 history, selected project and attachment, cancel then approve on fresh store',
    () async {
      await snapshot.mergeEntities(rows());
      await service.saveVersion();
      final version = (await service.history()).single;
      final bytes = await service.versionBytes(version.id);
      await db.close();
      db = AppDatabase.forTesting(NativeDatabase.memory());
      snapshot = LogicalDriftSnapshotService(database: db);
      service = LocalBackupService(logicalSnapshot: snapshot);
      for (final approved in [false, true]) {
        final op = service.restoreEncryptedBackup(
          bytes,
          choose: (groups) async {
            expect(
              groups,
              containsAll(['settings', 'files', 'projects', 'notes']),
            );
            return {'projects'};
          },
          confirm: (p) async {
            expect(p.settings, 0);
            expect(p.plan!.attachments, 1);
            expect(
              p.plan!.items.map((e) => e.type),
              unorderedEquals([
                'project',
                'attachment_blob',
                'attachment_chunk',
                'attachment_chunk',
              ]),
            );
            await unchanged();
            return approved;
          },
        );
        if (!approved) {
          await expectLater(op, throwsA(isA<RestoreCancelled>()));
          await unchanged();
        } else {
          expect((await op).entityCount, 4);
          expect(
            (await snapshot.exportEntities()).any(
              (r) => r['entityType'] == 'rich_note',
            ),
            isFalse,
          );
          expect(await service.history(), isEmpty);
        }
      }
    },
  );
  test('cancel group selection before preview never applies data', () async {
    await expectLater(
      service.restoreEncryptedBackup(
        await pack(rows()),
        choose: (_) async => null,
        confirm: (_) => fail('unexpected approval'),
      ),
      throwsA(isA<RestoreCancelled>()),
    );
    await unchanged();
  });
}
