import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:raha_life/core/sync/providers/android_folder.dart';
import 'package:raha_life/core/sync/providers/backup_target.dart';
import 'package:raha_life/core/sync/providers/cloud_cache_io.dart';
import 'package:raha_life/core/sync/providers/google_drive_backup_target.dart';

import 'cloud_oauth_test.dart' show CloudAdapter, json;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final platform = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  tearDown(() => platform.setMockMethodCallHandler(AndroidFolder.channel, null));

  test('a cancelled or invalid grant cannot become a backup destination', () async {
    platform.setMockMethodCallHandler(AndroidFolder.channel, (_) async => null);
    expect(await AndroidFolder.pick(), isNull);
    for (final value in ['https://example.org/tree/a', 'file:///tree/foo', 'content://foo/document/a']) {
      platform.setMockMethodCallHandler(AndroidFolder.channel, (_) async => value);
      await expectLater(AndroidFolder.pick(), throwsFormatException);
    }
  });

  test('grant check, loss of access and disconnect leave sync unavailable', () async {
    const uri = 'content://example.org/tree/RahaLife';
    var granted = true;
    platform.setMockMethodCallHandler(AndroidFolder.channel, (method) async {
      if (method.method == 'pick') return uri;
      expect(method.arguments['uri'], uri);
      if (method.method == 'release') {
        granted = false;
        return null;
      }
      if (!granted) throw PlatformException(code: 'revoked');
      return 'Raha Life';
    });
    final target = (await AndroidFolder.pick())!;
    expect((await target.testConnection()).success, isTrue);
    expect(target.capabilities, isNot(contains(SyncProviderCapability.recordSync)));
    await target.release();
    expect((await target.testConnection()).success, isFalse);
  });

  test('cache rejects empty files and names outside the backup directory', () async {
    await expectLater(useCloudCache('../file', Uint8List(1), (_) async => true), throwsFormatException);
    await expectLater(useCloudCache('Raha-Life-Backup-1.rahabackup', Uint8List(0),
        (_) async => true), throwsFormatException);
  });

  test('Google Drive background backup refuses a changed account before upload', () async {
    platform.setMockMethodCallHandler(AndroidFolder.channel, (method) async {
      expect(method.method, 'authorizeDrive');
      expect(method.arguments['interactive'], isFalse);
      return 'test-grant';
    });
    final adapter = CloudAdapter((request, bytes) async {
      expect(request.uri.path, '/drive/v3/about');
      expect(request.method, 'GET');
      expect(request.followRedirects, isFalse);
      return json({'user': {'permissionId': 'other'}});
    });
    final target = GoogleDriveBackupTarget(
      profile: const SyncConnectionProfile(id: 'oauth-validation', name: 'Drive',
        kind: SyncProviderKind.googleDrive, purpose: SyncTargetPurpose.backup),
      credentials: const {'androidDriveUser': 'expected'},
      dio: Dio()..httpClientAdapter = adapter,
    );
    await expectLater(target.upload(BackupObject(bytes: Uint8List(4),
        fileName: 'file.rahabackup', createdAtUtc: DateTime.utc(2026))), throwsStateError);
    expect(adapter.calls, hasLength(1));
  });
}
