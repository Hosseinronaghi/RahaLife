import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqlite3/sqlite3.dart';

const _credential = 'local.database.secret.v1';
const _request = 'local.database.encrypt.next';
const _active = 'local.database.encrypted';
const _storage = FlutterSecureStorage();

Future<void> requestEncryption() async {
  final prefs = await SharedPreferences.getInstance();
  if (!await prefs.setBool(_request, true)) {
    throw StateError('Encryption request was not saved');
  }
}

Future<String?> databaseKey(File source) async {
  final prefs = await SharedPreferences.getInstance();
  if (File('${source.path}.rollback').existsSync()) {
    throw StateError('Foreground recovery required');
  }
  if (!source.existsSync()) {
    if (prefs.getBool(_active) == true) throw StateError('Missing encrypted database');
    return null;
  }
  if (isPlain(source)) {
    if (prefs.getBool(_active) == true) throw StateError('Unexpected clear database');
    return null;
  }
  final key = await _storage.read(key: _credential);
  if (key == null) throw StateError('Missing local database key');
  return key;
}

bool isPlain(File file) {
  if (file.lengthSync() == 0) return true;
  final input = file.openSync();
  try {
    return latin1.decode(input.readSync(16)) == 'SQLite format 3\x00';
  } finally {
    input.closeSync();
  }
}

void _cipher(Database db, String key) {
  if (!RegExp(r'^[a-f0-9]{64}$').hasMatch(key) ||
      db.select('PRAGMA cipher').isEmpty) {
    throw StateError('Encrypted SQLite unavailable');
  }
  db.execute("PRAGMA cipher='chacha20'");
  db.execute('PRAGMA temp_store=MEMORY');
}

void unlockDatabase(Database db, String key) {
  _cipher(db, key);
  db.execute("PRAGMA key='$key'");
  db.select('SELECT count(*) FROM sqlite_master');
}

void _validate(Database db) {
  if (db.select('PRAGMA integrity_check(1)').single.values.first != 'ok') {
    throw StateError('Database validation failed');
  }
}

void _verify(File copy, String key, int schema) {
  if (isPlain(copy)) throw StateError('Encryption not applied');
  final check = sqlite3.open(copy.path, mode: OpenMode.readOnly);
  try {
    unlockDatabase(check, key);
    _validate(check);
    if (check.select('PRAGMA user_version').single.values.first != schema) {
      throw StateError('Unexpected encrypted schema');
    }
  } finally {
    check.close();
  }
}

/// Invoked before Drift opens the file. Never apply rekey to the live database.
void encryptCopy(File source, String key, int maxSchema) {
  final temp = File('${source.path}.encrypting');
  final rollback = File('${source.path}.rollback');
  if (!source.existsSync() || rollback.existsSync() || !isPlain(source)) {
    throw StateError('Unexpected migration state');
  }
  final db = sqlite3.open(source.path, mode: OpenMode.readWrite);
  late int schema;
  try {
    if (db.select('PRAGMA journal_mode=DELETE').single.values.first != 'delete') {
      throw StateError('Database still in use');
    }
    db.execute('BEGIN EXCLUSIVE');
    schema = db.select('PRAGMA user_version').single.values.first as int;
    if (schema > maxSchema) throw StateError('A newer app is required');
    _validate(db);
    for (final suffix in ['', '-journal', '-wal', '-shm']) {
      final stale = File('${temp.path}$suffix');
      if (stale.existsSync()) stale.deleteSync();
    }
    source.copySync(temp.path);
    final copy = sqlite3.open(temp.path, mode: OpenMode.readWrite);
    try {
      _cipher(copy, key);
      copy.execute("PRAGMA rekey='$key'");
    } finally {
      copy.close();
    }
    _verify(temp, key, schema);
  } finally {
    db.close();
  }
  source.renameSync(rollback.path);
  try {
    temp.renameSync(source.path);
    _verify(source, key, schema);
  } catch (_) {
    if (!source.existsSync()) rollback.renameSync(source.path);
    rethrow;
  }
  rollback.deleteSync();
}

Future<String?> prepareVault(File source, int schema) async {
  final prefs = await SharedPreferences.getInstance();
  final rollback = File('${source.path}.rollback');
  if (rollback.existsSync()) {
    if (!source.existsSync()) {
      rollback.renameSync(source.path);
    } else {
      final key = await _storage.read(key: _credential);
      if (key == null) throw StateError('Recovery requires original key');
      final previous = sqlite3.open(rollback.path, mode: OpenMode.readOnly);
      try {
        _verify(source, key, previous.select('PRAGMA user_version').single.values.first as int);
      } finally {
        previous.close();
      }
      rollback.deleteSync();
    }
  }
  final existing = await databaseKey(source);
  if (existing != null) {
    if (prefs.getBool(_active) != true) await prefs.setBool(_active, true);
    return existing;
  }
  if (prefs.getBool(_request) != true) return null;
  if (!source.existsSync() || source.lengthSync() == 0) {
    throw StateError('Expected existing data');
  }
  try {
    var key = await _storage.read(key: _credential);
    if (key == null) {
      final rng = Random.secure();
      key = List.generate(32, (_) => rng.nextInt(256).toRadixString(16).padLeft(2,'0')).join();
      await _storage.write(key: _credential, value: key);
    }
    if (await _storage.read(key: _credential) != key) {
      throw StateError('Local key was not persisted');
    }
    encryptCopy(source, key, schema);
    await prefs.setBool(_active, true);
    return key;
  } finally {
    await prefs.remove(_request);
  }
}
