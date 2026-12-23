import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'backup_target.dart';

const archiveLimit = 140 * 1024 * 1024;

Future<Uint8List> readBounded(Stream<List<int>> stream, {int limit = archiveLimit}) async {
  final bytes = BytesBuilder(copy: false);
  await for (final part in stream) {
    if (part.length > limit - bytes.length) {
      throw const FormatException('Archive exceeds transfer limit');
    }
    bytes.add(part);
  }
  return bytes.takeBytes();
}

Future<Uint8List?> readArchive(Response<ResponseBody> response) async {
  final status = response.statusCode ?? 0;
  if (status == 404) {
    await response.data?.stream.listen(null).cancel();
    return null;
  }
  if (status != 200 || response.data == null) {
    await response.data?.stream.listen(null).cancel();
    throw StateError('Backup download failed ($status)');
  }
  return readBounded(response.data!.stream);
}

mixin VerifiedArchive implements BackupTarget {
  static const latest = 'latest.rahabackup';
  static const previous = 'previous.rahabackup';
  Future<void> putNamed(String name, BackupObject object);
  Future<BackupObject?> getNamed(String name);

  Future<void> _verifiedWrite(String name, BackupObject value) async {
    await putNamed(name, value);
    final copy = await getNamed(name);
    if (copy == null || sha256.convert(copy.bytes) != sha256.convert(value.bytes)) {
      throw StateError('Remote verification failed');
    }
  }

  Future<void> rotate(BackupObject object,
      Future<DateTime?> Function(Uint8List) validate) async {
    final old = await getNamed(latest);
    if (old != null) {
      // Never replace a foreign-key, unreadable or newer remote backup.
      final date = await validate(old.bytes);
      if (date == null || date.isAfter(object.createdAtUtc)) {
        throw StateError('Remote backup is newer or undated');
      }
      await _verifiedWrite(previous, old);
    }
    await _verifiedWrite(latest, object);
  }

  @override
  Future<void> upload(BackupObject object) async {
    if (await getNamed(latest) != null) throw StateError('Use validated rotation');
    await _verifiedWrite(latest, object);
  }

  @override
  Future<BackupObject?> downloadLatest() => getNamed(latest);

  Future<BackupObject?> recoverable(Future<void> Function(Uint8List) validate) async {
    final current = await getNamed(latest);
    if (current != null) {
      try {
        await validate(current.bytes);
        return current;
      } on FormatException {
        // Only a valid previous version can reach the usual confirmation dialog.
      }
    }
    final saved = await getNamed(previous);
    if (saved != null) {
      await validate(saved.bytes);
    } else if (current != null) {
      throw const FormatException('No readable archive');
    }
    return saved;
  }
}
