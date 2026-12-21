import 'dart:io';
import 'dart:typed_data';
import 'package:path_provider/path_provider.dart';

const _limit = 140 * 1024 * 1024;

Future<File> _cache(String name) async {
  if (!RegExp(r'^Raha-Life-Backup-[0-9T.Z-]+\.rahabackup$').hasMatch(name)) {
    throw const FormatException('invalid_backup_name');
  }
  final root = await getTemporaryDirectory();
  final dir = await Directory('${root.path}/raha-cloud').create(recursive: true);
  return File('${dir.path}/$name');
}

Future<Uint8List> readCloudCache(String name) async {
  final file = await _cache(name);
  final length = await file.length();
  if (length == 0 || length > _limit) throw const FormatException('backup_size');
  return file.readAsBytes();
}

Future<T> useCloudCache<T>(String name, Uint8List? bytes,
    Future<T> Function(String) action, {bool retainForShare = false}) async {
  if (bytes != null && (bytes.isEmpty || bytes.length > _limit)) {
    throw const FormatException('backup_size');
  }
  final file = await _cache(name);
  var keep = false;
  try {
    await for (final old in file.parent.list(followLinks: false)) {
      if (old is File && DateTime.now().difference(await old.lastModified()).inDays >= 1) {
        try {
          await old.delete();
        } on FileSystemException {
          // A concurrent cache eviction is harmless.
        }
      }
    }
    if (bytes != null) await file.writeAsBytes(bytes, flush: true);
    final result = await action(name);
    keep = retainForShare && result == true;
    return result;
  } finally {
    if (!keep && await file.exists()) await file.delete();
  }
}
