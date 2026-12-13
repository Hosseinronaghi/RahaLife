import 'dart:convert';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:drift/native.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:raha_life/core/database/app_database.dart';
import 'package:raha_life/core/sync/backup/backup_integrity.dart';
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
  test('chunk order, missing bytes, corruption and embedded files', () {
    verifyFiles(rows().reversed.toList());
    expect(() => verifyFiles(rows()..removeLast()), throwsFormatException);
    final bad = rows();
    (bad.last['payload'] as Map)['bytes'] = 'AQ==';
    expect(() => verifyFiles(bad), throwsFormatException);
    verifyFiles([
      row('attachment_blob', id, {
        'size': data.length,
        'bytes': base64Encode(data),
      }),
    ]);
    expect(() => verifyFiles([rows().first]), throwsFormatException);
  });
  test(
    'corrupt content inside authenticated backup is rejected before selection and writes',
    () async {
      final bytes = await SyncCryptoService().encrypt(
        utf8.encode(
          jsonEncode({
            'format': 'raha-life-backup',
            'payloadVersion': 2,
            'entities': rows()..removeLast(),
          }),
        ),
      );
      await expectLater(
        service.restoreEncryptedBackup(
          bytes,
          choose: (_) => fail('selection reached'),
          confirm: (_) => fail('confirmation reached'),
        ),
        throwsFormatException,
      );
      expect(await snapshot.exportEntities(), isEmpty);
    },
  );
  test('select projects only, include files, keep local preferences', () async {
    final bytes = await SyncCryptoService().encrypt(
      utf8.encode(
        jsonEncode({
          'format': 'raha-life-backup',
          'payloadVersion': 2,
          'entities': rows(),
          'preferences': {'theme.mode': 'light'},
        }),
      ),
    );
    await service.restoreEncryptedBackup(
      bytes,
      choose: (_) async => {'projects'},
      confirm: (p) async => p.plan!.writes == 4 && p.settings == 0,
    );
    expect(await snapshot.exportEntities(), hasLength(4));
    expect(
      (await SharedPreferences.getInstance()).getString('theme.mode'),
      'dark',
    );
  });
  test(
    'history keeps three encrypted versions, recover oldest retained',
    () async {
      for (var i = 0; i < 4; i++) {
        await snapshot.mergeEntities([row('rich_note', 'note-$i')]);
        await service.saveVersion();
      }
      final versions = await service.history();
      expect(versions.map((e) => e.id), [4, 3, 2]);
      final bytes = await service.versionBytes(versions.last.id);
      expect(utf8.decode(bytes), isNot(contains('note-0')));
      await service.restoreEncryptedBackup(
        bytes,
        confirm: (p) async => p.plan!.total == 2,
      );
      expect(await snapshot.exportEntities(), hasLength(4));
    },
  );
  test('export across page and entity boundaries is stable', () async {
    final records = [
      for (var i = 0; i < 405; i++)
        row(i < 201 ? 'project' : 'rich_note', 'id-$i'),
    ];
    expect(await snapshot.mergeEntities(records), 405);
    final exported = await snapshot.exportEntities();
    expect(
      exported.map((r) => r['id']).toSet(),
      records.map((r) => r['id']).toSet(),
    );
    expect((await snapshot.previewEntities(exported)).writes, 0);
  });
  test('bounded preview at 100, 1000, 10000 rows', () async {
    for (final n in [100, 1000, 10000]) {
      final records = [for (var i = 0; i < n; i++) row('rich_note', 'n$i')];
      final timer = Stopwatch()..start();
      final preview = await snapshot.previewEntities(records);
      timer.stop();
      expect(preview.writes, n);
      // ignore: avoid_print
      print('preview $n rows: ${timer.elapsedMilliseconds} ms');
    }
    expect(await snapshot.exportEntities(), isEmpty);
  });
}
