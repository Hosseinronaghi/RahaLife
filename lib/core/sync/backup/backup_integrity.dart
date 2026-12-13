import 'dart:convert';
import 'package:crypto/crypto.dart';
import '../../persistence/attachments.dart';

class _Digest implements Sink<Digest> {
  late Digest value;
  @override
  void add(Digest data) => value = data;
  @override
  void close() {}
}

Set<String> _references(Object? value) {
  final ids = <String>{};
  void visit(Object? item) {
    if (item is Map) {
      if (item['attachmentId'] case final String id) ids.add(id);
      for (final entry in item.entries) {
        final value = entry.value;
        if (value is Map ||
            value is List ||
            entry.key == 'path' ||
            entry.key == 'attachmentPath') {
          visit(value);
        }
      }
    } else if (item is List) {
      item.forEach(visit);
    } else if (item is String &&
        item.startsWith('raha-attachment:') &&
        !item.contains(' ')) {
      ids.add(item.substring(16));
    }
  }

  visit(value);
  return ids;
}

void verifyBackupFiles(List rows) {
  final files = <String, Map>{}, parts = <String, Map>{};
  final requiredIds = <String>{};
  final seen = <(String, String)>{};
  for (final row in rows) {
    if (row is! Map ||
        row['payload'] is! Map ||
        row['entityType'] is! String ||
        row['id'] is! String) {
      throw const FormatException('Invalid backup record');
    }
    if (!seen.add((row['entityType'] as String, row['id'] as String)) ||
        row['payload']['id'] != row['id']) {
      throw const FormatException('Invalid or duplicate backup identity');
    }
    if (row['deletedAtUtc'] != null) continue;
    final payload = row['payload'] as Map;
    final id = row['id'] as String;
    if (row['entityType'] == 'attachment_blob') {
      files[id] = payload;
    } else if (row['entityType'] == 'attachment_chunk') {
      parts[id] = payload;
    } else {
      requiredIds.addAll(_references(payload));
    }
  }
  if (!files.keys.toSet().containsAll(requiredIds)) {
    throw const FormatException('Missing attachment / پیوست یافت نشد');
  }
  for (final entry in files.entries) {
    final file = entry.value, id = entry.key;
    final size = file['size'];
    Never fail() => throw FormatException(
      'پیوست ناسالم / Invalid attachment: ${file["name"] ?? id}',
    );
    if (size is! int ||
        size < 1 ||
        size > AttachmentStore.maxBytes ||
        file['id'] != id) {
      fail();
    }
    final digest = _Digest();
    final sink = sha256.startChunkedConversion(digest);
    void add(Object? encoded, int length) {
      if (encoded is! String || encoded.length != 4 * ((length + 2) ~/ 3)) {
        fail();
      }
      try {
        final data = base64Decode(encoded);
        if (data.length != length) fail();
        sink.add(data);
      } on FormatException {
        fail();
      }
    }

    if (file['bytes'] != null) {
      add(file['bytes'], size);
    } else {
      const step = AttachmentStore.chunkBytes;
      final count = (size + step - 1) ~/ step;
      if (file['chunks'] != count) fail();
      for (var i = 0; i < count; i++) {
        final part = parts.remove('$id:$i');
        if (part == null ||
            part['index'] != i ||
            part['attachmentId'] != id ||
            part['id'] != '$id:$i') {
          fail();
        }
        add(part['bytes'], i == count - 1 ? size - i * step : step);
      }
    }
    sink.close();
    if (digest.value.toString() != id) fail();
  }
  if (parts.isNotEmpty) {
    throw const FormatException('Orphan attachment chunks / قطعات بدون فایل');
  }
}
