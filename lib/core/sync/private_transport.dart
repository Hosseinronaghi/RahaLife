import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:cryptography/cryptography.dart' show SecretKey, SecretBoxAuthenticationError;
import 'package:drift/drift.dart';
import '../database/app_database.dart';
import 'canonical_json.dart';
import 'sealed_record_payload.dart';
import 'sync_contract.dart';

String privateNamespace(String key) {
  final bytes = base64Url.decode(key);
  if (bytes.length != 32) throw const FormatException('Invalid workspace key');
  return 'p1_${sha256.convert(bytes).toString().substring(0, 32)}_';
}

/// Private workspaces have a separate remote namespace. Only routing and
/// causal metadata are visible. Never downgrade a private connection.
class PrivateTransport implements SyncTransport {
  PrivateTransport(this.inner, this.db, String key, String account)
      : prefix = privateNamespace(key),
        codec = SealedRecordPayload(SecretKey(base64Url.decode(key)),
          workspaceId: '${privateNamespace(key)}$account', keyVersion: 1),
        scope = '${privateNamespace(key)}$account';

  final AppDatabase db;
  final SyncTransport inner;
  final SealedRecordPayload codec;
  final String scope, prefix;

  Future<SyncEnvelope> _encode(SyncEnvelope change) async {
    final id = change.changeId;
    if (id == null || id.isEmpty) throw const FormatException('Missing change ID');
    final wireId = sha256.convert(utf8.encode('$scope:$id')).toString();
    final source = SyncEnvelope.fromJson({...change.toJson(),
      'changeId': wireId, 'entityType': '$prefix${change.entityType}'});
    final digest = sha256.convert(utf8.encode(canonicalJson(source.toJson()))).toString();
    await db.customStatement('CREATE TABLE IF NOT EXISTS private_outbox ('
        'wire_id TEXT PRIMARY KEY, source_id TEXT NOT NULL, digest TEXT NOT NULL, payload TEXT NOT NULL)');
    final cached = await db.customSelect(
        'SELECT digest,payload FROM private_outbox WHERE wire_id=?',
        variables: [Variable.withString(wireId)]).getSingleOrNull();
    if (cached != null) {
      if (cached.read<String>('digest') != digest) throw StateError('Change ID reused');
      return SyncEnvelope.fromJson({...source.toJson(), 'payload': jsonDecode(cached.read<String>('payload'))});
    }
    final encoded = await codec.seal(source);
    // The PHP current-entity response omits changeId. Bind a copy in the AAD.
    final payload = {...encoded.payload, 'sealedId': wireId};
    await db.customStatement('INSERT INTO private_outbox VALUES(?,?,?,?)',
      [wireId, id, digest, jsonEncode(payload)]);
    return SyncEnvelope.fromJson({...source.toJson(), 'payload': payload});
  }

  Future<SyncEnvelope> _decode(SyncEnvelope wire) async {
    final payload = {...wire.payload};
    final id = payload.remove('sealedId');
    if (!wire.entityType.startsWith(prefix) || id is! String ||
        (wire.changeId != null && id != wire.changeId)) {
      throw const FormatException('Unexpected private record');
    }
    final opened = await codec.open(SyncEnvelope.fromJson({
      ...wire.toJson(), 'changeId': id, 'payload': payload,
    }));
    if (opened.payload['id'] != wire.entityId) {
      throw const FormatException('Private record identity mismatch');
    }
    return SyncEnvelope.fromJson({...opened.toJson(), 'entityType': wire.entityType.substring(prefix.length)});
  }

  @override
  Future<SyncPullResult> pull({required String deviceId, String? cursor}) async {
    final page = await inner.pull(deviceId: deviceId, cursor: cursor);
    final valid = <SyncEnvelope>[];
    final rejected = [...page.rejected];
    for (final wire in page.changes) {
      try {
        valid.add(await _decode(wire));
      } on FormatException {
        rejected.add(jsonEncode(wire.toJson()));
      } on SecretBoxAuthenticationError {
        rejected.add(jsonEncode(wire.toJson()));
      }
    }
    return SyncPullResult(changes: valid, rejected: rejected,
      nextCursor: page.nextCursor, hasMore: page.hasMore);
  }

  @override
  Future<SyncPushResult> push({required String deviceId, required List<SyncEnvelope> changes}) async {
    final wire = <SyncEnvelope>[];
    final originals = <String, SyncEnvelope>{};
    var bytes = 0;
    for (final change in changes) {
      final item = await _encode(change);
      final size = utf8.encode(jsonEncode(item.toJson())).length + 1;
      if (bytes + size > 7 * 1024 * 1024) break;
      bytes += size;
      wire.add(item);
      originals[item.changeId!] = change;
    }
    if (wire.isEmpty) throw StateError('Private record exceeds sync limit');
    final result = await inner.push(deviceId: deviceId, changes: wire);
    final accepted = <String>[];
    final conflicts = <SyncConflict>[];
    for (final id in result.accepted) {
      final original = originals[id];
      if (original == null) throw StateError('Invalid private acknowledgement');
      accepted.add(original.changeId!);
    }
    for (final conflict in result.conflicts) {
      final local = originals[conflict.local.changeId];
      if (local == null) throw StateError('Unexpected conflict');
      final remote = await _decode(conflict.remote);
      if (local.identity != remote.identity) throw StateError('Mismatched conflict');
      if (canonicalJson(local.toJson()..remove('changeId')) ==
          canonicalJson(remote.toJson()..remove('changeId'))) {
        accepted.add(local.changeId!);
      } else {
        conflicts.add(SyncConflict(local: local, remote: remote));
      }
    }
    await db.customStatement('DELETE FROM private_outbox WHERE NOT EXISTS '
      '(SELECT 1 FROM sync_changes WHERE change_id=source_id AND uploaded=0)');
    return SyncPushResult(accepted: accepted, conflicts: conflicts);
  }
}
