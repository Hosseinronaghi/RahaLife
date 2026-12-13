import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:raha_life/core/database/app_database.dart';
import 'package:raha_life/core/sync/backup/logical_drift_snapshot.dart';

void main() {
  test(
    'preview accounts for deletes, conflicts and attachments without writing',
    () async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final service = LogicalDriftSnapshotService(database: db);
      Map<String, Object?> record(String id) => {
        'id': id,
        'entityType': 'rich_note',
        'deviceId': 'a',
        'version': 1,
        'payload': {'id': id},
        'createdAtUtc': '2026-01-01T00:00:00Z',
        'updatedAtUtc': '2026-01-02T00:00:00Z',
      };
      await service.mergeEntities([record('a'), record('b')]);
      final data = [
        {...record('a'), 'version': 2, 'deletedAtUtc': '2026-01-03T00:00:00Z'},
        {...record('b'), 'deviceId': 'b'},
        {...record('c'), 'entityType': 'attachment_blob'},
      ];
      final plan = await service.previewEntities(data);
      expect(plan.items.map((e) => e.action), [
        RestoreAction.remove,
        RestoreAction.conflict,
        RestoreAction.insert,
      ]);
      expect(plan, (
        items: plan.items,
        total: 3,
        writes: 2,
        conflicts: 1,
        deletions: 1,
        attachments: 1,
      ));
      expect(await db.select(db.syncConflicts).get(), isEmpty);
      expect(await db.select(db.syncChanges).get(), hasLength(2));
      expect(
        (await db.select(db.entityDocuments).get()).where(
          (e) => e.deletedAt != null,
        ),
        isEmpty,
      );
      expect(await service.mergeEntities(data), plan.writes);
      expect(await db.select(db.syncConflicts).get(), hasLength(1));
    },
  );

  test(
    'invalid tombstone rolls back earlier records and outbound changes',
    () async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final snapshot = LogicalDriftSnapshotService(database: db);
      Map<String, Object?> row(String id) => {
        'id': id,
        'entityType': 'rich_note',
        'deviceId': 'phone',
        'version': 1,
        'payload': {'id': id},
        'createdAtUtc': '2026-01-01T00:00:00Z',
        'updatedAtUtc': '2026-01-02T00:00:00Z',
      };
      await expectLater(
        snapshot.mergeEntities([
          row('a'),
          {...row('b'), 'deletedAtUtc': 'broken'},
        ]),
        throwsFormatException,
      );
      expect(await db.select(db.entityDocuments).get(), isEmpty);
      expect(await db.select(db.syncChanges).get(), isEmpty);
    },
  );

  test('restore never overwrites an equal local revision', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final localTime = DateTime.utc(2026, 8, 15, 10);
    await db
        .into(db.entityDocuments)
        .insert(
          EntityDocumentsCompanion.insert(
            id: 'n1',
            entityType: 'rich_note',
            payloadJson: jsonEncode(const <String, Object?>{
              'id': 'n1',
              'title': 'Local edit',
            }),
            version: const Value(3),
            deviceId: 'windows',
            createdAt: localTime,
            updatedAt: localTime,
          ),
        );

    final snapshot = LogicalDriftSnapshotService(database: db);
    final merged = await snapshot.mergeEntities(<Map<String, Object?>>[
      <String, Object?>{
        'id': 'n1',
        'entityType': 'rich_note',
        'payload': const <String, Object?>{'id': 'n1', 'title': 'Backup edit'},
        'version': 3,
        'deviceId': 'phone',
        'createdAtUtc': localTime.toIso8601String(),
        'updatedAtUtc': DateTime.utc(2026, 8, 15, 12).toIso8601String(),
      },
    ]);

    expect(merged, 0);
    final stored = await db.select(db.entityDocuments).getSingle();
    expect(jsonDecode(stored.payloadJson)['title'], 'Local edit');
    expect(await db.select(db.syncChanges).get(), isEmpty);

    await db.close();
  });

  test('restore preserves divergent higher revision as conflict', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final localTime = DateTime.utc(2026, 8, 15, 10);
    await db
        .into(db.entityDocuments)
        .insert(
          EntityDocumentsCompanion.insert(
            id: 'n1',
            entityType: 'rich_note',
            payloadJson: jsonEncode(const <String, Object?>{
              'id': 'n1',
              'title': 'Old local',
            }),
            version: const Value(2),
            deviceId: 'windows',
            createdAt: localTime,
            updatedAt: localTime,
          ),
        );

    final snapshot = LogicalDriftSnapshotService(database: db);
    final merged = await snapshot.mergeEntities(<Map<String, Object?>>[
      <String, Object?>{
        'id': 'n1',
        'entityType': 'rich_note',
        'payload': const <String, Object?>{'id': 'n1', 'title': 'New backup'},
        'version': 3,
        'deviceId': 'phone',
        'createdAtUtc': localTime.toIso8601String(),
        'updatedAtUtc': DateTime.utc(2026, 8, 15, 12).toIso8601String(),
      },
    ]);

    expect(merged, 0);
    final stored = await db.select(db.entityDocuments).getSingle();
    expect(stored.version, 2);
    expect(jsonDecode(stored.payloadJson)['title'], 'Old local');
    expect(await db.select(db.syncChanges).get(), isEmpty);
    expect(await db.select(db.syncConflicts).get(), hasLength(1));

    await db.close();
  });
}
