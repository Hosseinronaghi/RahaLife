import 'package:collection/collection.dart';
import 'dart:convert';
import 'package:crypto/crypto.dart' as hashes;
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

class SyncCryptoService {
  SyncCryptoService([FlutterSecureStorage? storage])
    : _storage = storage ?? const FlutterSecureStorage();

  static const _masterKeyStorageKey = 'sync.master_key.v1';
  static const _recoveryKeysStorageKey = 'sync.recovery_keys.v1';
  static Future<void> _keyOperations = Future<void>.value();
  static const _format = 'raha-backup-aesgcm-v1';

  final FlutterSecureStorage _storage;
  final AesGcm _cipher = AesGcm.with256bits();

  Future<T> _serializeKeys<T>(Future<T> Function() operation) {
    final next = _keyOperations.then((_) => operation());
    _keyOperations = next.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    return next;
  }

  Future<SecretKey> getOrCreateMasterKey() =>
      _serializeKeys(_getOrCreateMasterKey);

  Future<SecretKey> _getOrCreateMasterKey() async {
    final existing = await _storage.read(key: _masterKeyStorageKey);
    if (existing != null) {
      final bytes = base64Url.decode(existing);
      if (bytes.length != 32) throw const FormatException('Invalid stored key');
      return SecretKey(bytes);
    }
    if ((await _recoveryKeys()).isNotEmpty) {
      throw StateError('Select a recovery key before creating new backups.');
    }
    final key = await _cipher.newSecretKey();
    final bytes = await key.extractBytes();
    await _storage.write(
      key: _masterKeyStorageKey,
      value: base64UrlEncode(bytes),
    );
    final persisted = await _storage.read(key: _masterKeyStorageKey);
    if (persisted != base64UrlEncode(bytes)) {
      throw StateError('Unable to verify saved recovery key');
    }
    return key;
  }

  Future<String> exportRecoveryKey() async {
    final key = await getOrCreateMasterKey();
    final bytes = await key.extractBytes();
    return base64UrlEncode(bytes);
  }

  Future<List<String>> _recoveryKeys() async {
    final encoded = await _storage.read(key: _recoveryKeysStorageKey);
    return encoded == null
        ? []
        : (jsonDecode(encoded) as List).cast<String>().toList();
  }

  Future<void> importRecoveryKey(String encoded) => _serializeKeys(() async {
    final bytes = base64Url.decode(encoded.trim());
    if (bytes.length != 32) {
      throw const FormatException('Recovery key must contain 32 bytes.');
    }
    final key = base64UrlEncode(bytes);
    final active = await _storage.read(key: _masterKeyStorageKey);
    if (active == key) return;
    if (active == null || active.isEmpty) {
      await _storage.write(key: _masterKeyStorageKey, value: key);
      if (await _storage.read(key: _masterKeyStorageKey) != key) {
        throw StateError('Recovery key import was not saved');
      }
      return;
    }
    final keys = await _recoveryKeys();
    if (keys.contains(key)) return;
    if (keys.length >= 12) throw StateError('Recovery key storage is full.');
    final updated = jsonEncode([...keys, key]);
    await _storage.write(key: _recoveryKeysStorageKey, value: updated);
    if (await _storage.read(key: _recoveryKeysStorageKey) != updated) {
      throw StateError('Recovery key import was not saved');
    }
  });

  String _keyId(List<int> bytes) => hashes.sha256.convert(bytes).toString();
  // The compact envelope keeps the same AES-GCM key and plaintext schema.
  // Authenticate the format marker as additional data to separate formats.
  static final _compact = Uint8List.fromList(ascii.encode('RAHA-GCM-2\n'));
  static const compactThreshold = 8 * 1024 * 1024;

  /// Preserve the v2 wire layout. Hold only the final ciphertext and the
  /// current encoded record while the authenticated stream is running.
  Future<Uint8List> encryptParts(Iterable<List<int>> parts, int length) async {
    if (length < 0 || length > 140 * 1024 * 1024 - 1024) {
      throw StateError('Invalid backup size');
    }
    final key = await getOrCreateMasterKey();
    final nonce = _cipher.newNonce();
    final output = Uint8List(_compact.length + 32 + nonce.length + length + 16);
    var offset = 0;
    void append(List<int> data) {
      output.setAll(offset, data);
      offset += data.length;
    }
    append(_compact);
    append(hashes.sha256.convert(await key.extractBytes()).bytes);
    append(nonce);
    Mac? tag;
    await for (final chunk in _cipher.encryptStream(
      Stream<List<int>>.fromIterable(parts),
      secretKey: key, nonce: nonce, aad: _compact, onMac: (mac) => tag = mac,
    )) {
      append(chunk);
    }
    if (offset != output.length - 16 || tag?.bytes.length != 16) {
      throw StateError('Incomplete backup encryption');
    }
    append(tag!.bytes);
    return output;
  }

  Future<Uint8List> encrypt(Uint8List clearBytes) async {
    if (clearBytes.length >= compactThreshold) {
      return encryptParts([clearBytes], clearBytes.length);
    }
    final key = await getOrCreateMasterKey();
    final box = await _cipher.encrypt(clearBytes, secretKey: key);
    final envelope = <String, Object?>{
      'format': _format,
      'keyId': _keyId(await key.extractBytes()),
      'nonce': base64UrlEncode(box.nonce),
      'cipherText': base64Encode(box.cipherText),
      'mac': base64UrlEncode(box.mac.bytes),
    };
    return Uint8List.fromList(utf8.encode(jsonEncode(envelope)));
  }

  Future<Uint8List> decrypt(Uint8List encryptedBytes) async {
    if (encryptedBytes.isNotEmpty && encryptedBytes.first == _compact.first) {
      final n = _compact.length;
      if (encryptedBytes.length < n + 60 ||
          !const ListEquality<int>().equals(_compact, Uint8List.sublistView(encryptedBytes, 0, n))) {
        throw const FormatException('Invalid archive header');
      }
      final id = hashes.Digest(Uint8List.sublistView(encryptedBytes, n, n + 32));
      final box = SecretBox(Uint8List.sublistView(encryptedBytes, n + 44, encryptedBytes.length - 16),
        nonce: Uint8List.sublistView(encryptedBytes, n + 32, n + 44),
        mac: Mac(Uint8List.sublistView(encryptedBytes, encryptedBytes.length - 16)));
      for (final raw in await _storedKeys()) {
        final bytes = base64Url.decode(raw);
        if (hashes.sha256.convert(bytes) != id) continue;
        try {
          final result = await _cipher.decrypt(box, secretKey: SecretKey(bytes), aad: _compact);
          return result is Uint8List ? result : Uint8List.fromList(result);
        } on SecretBoxAuthenticationError {
          throw const FormatException('Backup authentication failed');
        }
      }
      throw const FormatException('Recovery key required');
    }
    final decoded = jsonDecode(utf8.decode(encryptedBytes));
    if (decoded is! Map || decoded['format'] != _format) {
      throw const FormatException('Unsupported Raha backup format.');
    }
    final box = SecretBox(
      base64Decode(decoded['cipherText']! as String),
      nonce: base64Url.decode(decoded['nonce']! as String),
      mac: Mac(base64Url.decode(decoded['mac']! as String)),
    );
    final keys = await _storedKeys();
    for (final key in keys) {
      final bytes = base64Url.decode(key);
      if (decoded['keyId'] != null && decoded['keyId'] != _keyId(bytes)) {
        continue;
      }
      try {
        final clear = await _cipher.decrypt(box, secretKey: SecretKey(bytes));
        return Uint8List.fromList(clear);
      } on SecretBoxAuthenticationError {
        // Older envelopes lack a key id. Try the next retained key.
      }
    }
    throw const FormatException(
      'Backup authentication failed. Check the recovery key and file.',
    );
  }
  Future<List<String>> _storedKeys() => _serializeKeys(() async {
      final active = await _storage.read(key: _masterKeyStorageKey);
      return [
        if (active != null && active.isNotEmpty) active,
        ...await _recoveryKeys(),
      ];
    });
}
