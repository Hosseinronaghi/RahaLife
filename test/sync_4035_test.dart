import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:raha_life/core/database/app_database.dart';
import 'package:raha_life/core/sync/drift_sync_store.dart';
import 'package:raha_life/core/sync/providers/raha_http_sync_transport.dart';
import 'package:raha_life/core/sync/providers/transport_security.dart';
import 'package:raha_life/core/sync/sync_contract.dart';

class _Mixed extends Fake implements SyncTransport {
  @override
  Future<SyncPullResult> pull({required String deviceId, String? cursor}) async {
    final page = decodeRemoteRows([
      {'entityId': 'broken'},
      {'entityType': 'person', 'entityId': 'ok', 'deviceId':'a', 'operation':'upsert',
        'updatedAtUtc': '2026-03-01T10:00:00Z', 'payload': {'id': 'ok'}, 'version': 1},
    ], null);
    return SyncPullResult(changes: page.valid, nextCursor: '2', rejected: page.rejected);
  }
}

void main() {
  test('public HTTP and ambiguous literal forms are rejected even with opt-in', () {
    for (final host in ['example.org','192.168.1.1.example.org','010.1.2.3','172.32.0.1','10.1.1.256']) {
      expect(localHttpHost(host), isFalse);
      expect(() => RahaHttpSyncTransport(baseUrl:'http://$host', token:'', allowInsecureHttp:true), throwsFormatException);
    }
    for (final host in ['localhost','127.0.0.1','::1','192.168.1.5','172.31.0.1','10.0.1.1']) {
      expect(localHttpHost(host), isTrue);
    }
  });
  test('quarantine and cursor commit together and duplicate seeds stay bounded', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final store = DriftSyncStore(providerId: 'private', database: db);
    final engine = RecordSyncEngine(deviceId: 'phone', store: store, transport: _Mixed());
    expect((await engine.sync()).downloaded, 1);
    expect(await store.readCursor(), '2');
    await engine.sync();
    expect(await store.rejectedCount(), 1);
    expect(await DriftSyncStore(providerId: 'other', database: db).rejectedCount(), 0);
    await store.requeueAllChanges();
    await store.requeueAllChanges();
    expect(await store.pendingCount(), 1);
  });
}
