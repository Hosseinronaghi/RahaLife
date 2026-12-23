import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../database/app_database.dart';
import '../../database/database_provider.dart';
import '../canonical_json.dart';
import '../causal_clock.dart';
import '../sync_contract.dart';
import '../drift_sync_store.dart';

enum RestoreAction { insert, update, remove, tombstone, keep, conflict }

typedef PreviewItem = ({
  String type,
  String id,
  String label,
  RestoreAction action,
  bool attachment,
  int? size,
});
typedef MergePlan = ({
  List<PreviewItem> items,
  int total,
  int writes,
  int deletions,
  int conflicts,
  int attachments,
});

class LogicalDriftSnapshotService {
  LogicalDriftSnapshotService({AppDatabase? database})
    : db = database ?? appDatabase;

  final AppDatabase db;
  static const _uuid = Uuid();

  Future<List<Map<String, Object?>>> exportEntities({int? maxPayloadBytes}) async {
    return db.transaction(() async {
      final result = <Map<String, Object?>>[];
      if (maxPayloadBytes != null) {
        final size = await db.customSelect(
          'SELECT COALESCE(SUM(length(CAST(payload_json AS BLOB))),0) AS bytes FROM entity_documents',
        ).getSingle();
        if (size.read<int>('bytes') > maxPayloadBytes) {
          throw StateError('Backup exceeds the supported size.');
        }
      }
      String? lastType, lastId;
      while (true) {
        final query = db.select(db.entityDocuments)
          ..orderBy([
            (row) => OrderingTerm.asc(row.entityType),
            (row) => OrderingTerm.asc(row.id),
          ])
          ..limit(200);
        if (lastType != null) {
          final type = lastType;
          query.where(
            (row) =>
                row.entityType.isBiggerThanValue(type) |
                (row.entityType.equals(type) &
                    row.id.isBiggerThanValue(lastId!)),
          );
        }
        final rows = await query.get();
        for (final row in rows) {
          result.add({
            'id': row.id,
            'entityType': row.entityType,
            'payload': jsonDecode(row.payloadJson),
            'version': row.version,
            'clock': decodeClock(row.clockJson, row.deviceId, row.version),
            'deviceId': row.deviceId,
            'deletedAtUtc': row.deletedAt?.toUtc().toIso8601String(),
            'createdAtUtc': row.createdAt.toUtc().toIso8601String(),
            'updatedAtUtc': row.updatedAt.toUtc().toIso8601String(),
          });
        }
        if (rows.length < 200) break;
        lastType = rows.last.entityType;
        lastId = rows.last.id;
      }
      return result;
    });
  }

  Future<MergePlan> previewEntities(Object? rows) =>
      _process(rows, preview: true);

  /// Non-destructive restore: a backup can fill a new device or recover older
  /// records without erasing newer local edits created after that backup.
  /// Imported rows are queued as baseline deltas so a later record sync can
  /// reconcile them with the selected provider.
  Future<int> mergeEntities(Object? rawEntities) async =>
      (await _process(rawEntities, preview: false)).writes;

  Future<MergePlan> _process(
    Object? rawEntities, {
    required bool preview,
  }) async {
    if (rawEntities is! List || rawEntities.any((e) => e is! Map)) {
      throw const FormatException('Invalid backup record list.');
    }
    final seen = <(String, String)>{};
    final items = <PreviewItem>[];
    var merged = 0, conflicts = 0, deletions = 0, attachments = 0;
    await db.transaction(() async {
      for (var start = 0; start < rawEntities.length; start += 200) {
        final batch = rawEntities.sublist(
          start,
          (start + 200).clamp(0, rawEntities.length),
        );
        final ids = batch.map((r) => r['id'].toString()).toSet();
        final types = batch.map((r) => r['entityType'].toString()).toSet();
        final current = await (db.select(
          db.entityDocuments,
        )..where((r) => r.id.isIn(ids) & r.entityType.isIn(types))).get();
        final index = {
          for (final row in current) (row.entityType, row.id): row,
        };
        for (final raw in batch) {
          final map = Map<String, Object?>.from(raw as Map);
          if (map['id'] is! String ||
              map['deviceId'] is! String ||
              map['entityType'] is! String) {
            throw const FormatException('Invalid record identity');
          }
          final id = map['id']?.toString() ?? '',
              type = map['entityType']?.toString() ?? '',
              device = map['deviceId']?.toString() ?? '';
          final version = map.containsKey('version') ? map['version'] : 1;
          if (version is! int || version < 1) {
            throw const FormatException('Invalid backup revision.');
          }
          final updated = _date(map['updatedAtUtc']),
              created = _date(map['createdAtUtc']),
              deleted = _nullableDate(map['deletedAtUtc']);
          if (id.isEmpty ||
              type.isEmpty ||
              device.isEmpty ||
              updated == null ||
              created == null ||
              map['payload'] is! Map ||
              !seen.add((type, id))) {
            throw const FormatException(
              'Invalid or duplicate backup record; restore rolled back.',
            );
          }
          final payload = Map<String, Object?>.from(map['payload'] as Map);
          if (payload['id'] != id) {
            throw const FormatException('Backup payload identifier mismatch');
          }
          final rawClock = map['clock'];
          if (rawClock != null &&
              (rawClock is! Map ||
                  rawClock.values.any((v) => v is! int || v < 0))) {
            throw const FormatException('Invalid backup clock');
          }
          final clock = rawClock is Map && rawClock.isNotEmpty
              ? Map<String, int>.from(rawClock)
              : <String, int>{device: version};
          if (type == 'attachment_blob' && deleted == null) attachments++;
          final existing = index[(type, id)];
          void report(RestoreAction action) {
            if (!preview) return;
            final candidate = payload['title'] ?? payload['name'];
            final title = candidate is String ? candidate.trim() : '';
            final label = title.isEmpty ? id : title;
            items.add((
              type: type,
              id: id,
              label: label.length > 100
                  ? String.fromCharCodes(label.runes.take(100))
                  : label,
              action: action,
              attachment: type == 'attachment_blob' && deleted == null,
              size: type == 'attachment_blob' && payload['size'] is int
                  ? payload['size'] as int
                  : null,
            ));
          }

          if (existing != null) {
            final order = compareClocks(
              decodeClock(
                existing.clockJson,
                existing.deviceId,
                existing.version,
              ),
              clock,
            );
            if (order == ClockOrder.concurrent ||
                (order == ClockOrder.equal &&
                    (canonicalJson(payload) !=
                            canonicalJson(jsonDecode(existing.payloadJson)) ||
                        (deleted != null) != (existing.deletedAt != null)))) {
              conflicts++;
              if (preview) {
                report(RestoreAction.conflict);
                continue;
              }
              final store = DriftSyncStore(providerId: 'restore', database: db);
              await store.saveConflicts([
                SyncConflict(
                  local: (await store.readCurrent(type, id))!,
                  remote: SyncEnvelope(
                    entityType: type,
                    entityId: id,
                    operation: deleted == null
                        ? SyncOperation.upsert
                        : SyncOperation.delete,
                    version: version,
                    updatedAtUtc: updated,
                    deviceId: device,
                    payload: payload,
                    clock: clock,
                    deletedAtUtc: deleted,
                  ),
                ),
              ]);
            }
            if (order != ClockOrder.before) {
              report(RestoreAction.keep);
              continue;
            }
          }
          if (existing != null &&
              existing.deletedAt == null &&
              deleted != null) {
            deletions++;
          }
          if (preview) {
            report(
              deleted != null
                  ? (existing != null && existing.deletedAt == null
                        ? RestoreAction.remove
                        : RestoreAction.tombstone)
                  : existing == null
                  ? RestoreAction.insert
                  : RestoreAction.update,
            );
            merged++;
            continue;
          }
          final encoded = canonicalJson(payload);
          await db
              .into(db.entityDocuments)
              .insertOnConflictUpdate(
                EntityDocumentsCompanion.insert(
                  id: id,
                  entityType: type,
                  payloadJson: encoded,
                  version: Value(version),
                  clockJson: Value(jsonEncode(clock)),
                  deviceId: device,
                  deletedAt: Value(deleted),
                  createdAt: created,
                  updatedAt: updated,
                ),
              );
          await db
              .into(db.syncChanges)
              .insert(
                SyncChangesCompanion.insert(
                  changeId: _uuid.v4(),
                  entityType: type,
                  entityId: id,
                  operation: deleted == null ? 'upsert' : 'delete',
                  payloadJson: encoded,
                  version: version,
                  clockJson: Value(jsonEncode(clock)),
                  deviceId: device,
                  occurredAt: updated,
                ),
              );
          merged++;
        }
      }
    });
    return (
      items: List<PreviewItem>.unmodifiable(items),
      total: rawEntities.length,
      writes: merged,
      conflicts: conflicts,
      deletions: deletions,
      attachments: attachments,
    );
  }

  DateTime? _date(Object? value) {
    if (value is! String || value.isEmpty) return null;
    return DateTime.tryParse(value)?.toUtc();
  }

  DateTime? _nullableDate(Object? value) {
    if (value == null) return null;
    return _date(value) ??
        (throw const FormatException('Invalid deletion timestamp.'));
  }
}
