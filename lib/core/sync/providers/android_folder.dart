import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'backup_target.dart';
import 'cloud_cache_stub.dart' if (dart.library.io) 'cloud_cache_io.dart';

/// The folder grant is private to this installation. Only encrypted packages
/// cross the Android document boundary. Never send the recovery key.
class AndroidFolder implements BackupTarget {
  const AndroidFolder(this.uri);
  final String uri;
  static const channel = MethodChannel('com.raha.life/cloud');
  static bool get supported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
  static const limit = 140 * 1024 * 1024;
  static const apps = {
    SyncProviderKind.googleDrive: 'Google Drive',
    SyncProviderKind.dropbox: 'Dropbox',
    SyncProviderKind.oneDrive: 'OneDrive',
  };

  static Future<AndroidFolder?> pick() async {
    final value = await channel.invokeMethod<String>('pick');
    if (value == null) return null;
    final parsed = Uri.tryParse(value);
    if (parsed == null || parsed.scheme != 'content' || parsed.host.isEmpty ||
        parsed.pathSegments.firstOrNull != 'tree') {
      throw const FormatException('invalid_folder');
    }
    return AndroidFolder(value);
  }

  static Future<bool> send(SyncProviderKind app, BackupObject obj) async {
    if (!apps.containsKey(app)) throw ArgumentError('unsupported_cloud_app');
    return useCloudCache(obj.fileName, obj.bytes, (name) async =>
        await channel.invokeMethod<bool>('send', {'app': app.name, 'name': name}) == true,
        retainForShare: true);
  }

  Future<String> label() async {
    final name = await channel.invokeMethod<String>('check', {'uri': uri});
    if (name == null || name.trim().isEmpty) throw StateError('folder_access');
    return name;
  }

  Future<void> release() async {
    try {
      await channel.invokeMethod<void>('release', {'uri': uri});
    } on PlatformException {
      // The OS or user may already have revoked access.
    }
  }

  @override
  SyncProviderKind get kind => SyncProviderKind.androidFolder;
  @override
  Set<SyncProviderCapability> get capabilities => {
    SyncProviderCapability.automaticBackup, SyncProviderCapability.files,
  };

  @override
  Future<BackupTargetTestResult> testConnection() async {
    try {
      await label();
      return const BackupTargetTestResult(success: true, message: 'folder_ready');
    } catch (_) {
      return const BackupTargetTestResult(success: false, message: 'folder_access');
    }
  }

  @override
  Future<void> upload(BackupObject object) async {
    final written = await useCloudCache(object.fileName, object.bytes, (name) =>
        channel.invokeMethod<bool>('write', {'uri': uri, 'name': name}));
    if (written != true) throw StateError('folder_write');
  }

  @override
  Future<BackupObject?> downloadLatest() async {
    final name = 'Raha-Life-Backup-${DateTime.now().microsecondsSinceEpoch}.rahabackup';
    return useCloudCache<BackupObject?>(name, null, (file) async {
      final original = await channel.invokeMethod<String>(
          'latest', {'uri': uri, 'name': file});
      if (original == null) return null;
      final stamp = RegExp(r'^Raha-Life-Backup-(\d{4}-\d\d-\d\d)T(\d\d)-(\d\d)-(\d\d\.\d+Z)\.rahabackup$')
          .firstMatch(original);
      if (stamp == null) throw const FormatException('invalid_backup_name');
      final created = DateTime.parse('${stamp[1]}T${stamp[2]}:${stamp[3]}:${stamp[4]}');
      return BackupObject(bytes: await readCloudCache(file), fileName: original,
          createdAtUtc: created);
    });
  }
}
