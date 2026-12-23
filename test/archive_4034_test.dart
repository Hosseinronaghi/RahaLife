import 'dart:typed_data';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:raha_life/core/sync/backup/sync_crypto_service.dart';
import 'package:raha_life/core/sync/providers/backup_target.dart';
import 'package:raha_life/core/sync/providers/verified_archive.dart';

class _Target extends Fake with VerifiedArchive {
  final files = <String, BackupObject>{};
  bool fail = false;
  @override
  Future<void> putNamed(String name, BackupObject object) async {
    if (fail && name == VerifiedArchive.latest) {
      files.remove(name);
      throw StateError('disconnect');
    }
    files[name] = object;
  }
  @override
  Future<BackupObject?> getNamed(String name) async => files[name];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('interrupted replacement keeps the verified last archive', () async {
    final target = _Target();
    BackupObject blob(int day) => BackupObject(bytes: Uint8List.fromList([day]),
      fileName: 'snapshot', createdAtUtc: DateTime.utc(2026, 12, day));
    Future<DateTime> date(Uint8List bytes) async => DateTime.utc(2026, 12, bytes.first);
    await target.rotate(blob(2), date);
    await expectLater(target.rotate(blob(1), date), throwsStateError);
    target.fail = true;
    await expectLater(target.rotate(blob(3), date), throwsStateError);
    final old = await target.recoverable((data) async { expect(data.first, 2); });
    expect(old!.bytes.first, 2);
  });
  test('bounded response rejects overflow during download', () async {
    await expectLater(readBounded(Stream.fromIterable([[1, 2], [3]]), limit: 2), throwsFormatException);
  });
  test('compact and legacy envelopes authenticate and round trip', () async {
    FlutterSecureStorage.setMockInitialValues({});
    final crypto = SyncCryptoService();
    for (final n in [16, 8 * 1024 * 1024]) {
      final original = Uint8List(n)..last = 123;
      final data = await crypto.encrypt(original);
      final result = await crypto.decrypt(data);
      expect(result.length, n);
      expect(result.last, 123);
      if (n > 16) {
        expect(data.length, lessThan(n + 128));
        data.last ^= 1;
        await expectLater(crypto.decrypt(data), throwsFormatException);
      }
    }
  });
}
