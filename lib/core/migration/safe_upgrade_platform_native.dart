import 'dart:io';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqlite3/sqlite3.dart';
import '../database/app_database.dart';

Future<void> createNativeDatabaseSafetyCopy() async {
  final directory = await getApplicationSupportDirectory();
  await snapshotBeforeUpgrade(File(p.join(directory.path, 'raha_life.sqlite')), currentSchema);
}

Future<void> snapshotBeforeUpgrade(File source, int target) async {
  if (!await source.exists() || await source.length() == 0) return;
  final db = sqlite3.open(source.path, mode: OpenMode.readOnly);
  try {
    final old = db.select('PRAGMA user_version').single.values.first as int;
    if (old > target) throw StateError('A newer app is required');
    if (old == target) return;
    final healthy = db.select('PRAGMA quick_check(1)');
    if (healthy.length != 1 || healthy.single.values.first != 'ok') {
      throw StateError('Database check failed. Original retained.');
    }
    final destination = File('${source.path}.pre-$old-to-$target.bak');
    final temp = File('${destination.path}.partial');
    if (await temp.exists()) await temp.delete();
    try {
      // SQLite includes committed WAL pages in a consistent read snapshot.
      db.execute('VACUUM INTO ?', [temp.path]);
      final check = sqlite3.open(temp.path, mode: OpenMode.readOnly);
      try {
        if (check.select('PRAGMA quick_check').single.values.first != 'ok' ||
            check.select('PRAGMA user_version').single.values.first != old) {
          throw StateError('Invalid safety snapshot');
        }
      } finally {
        check.dispose();
      }
      if (await destination.exists()) {
        await temp.rename('${destination.path}.${DateTime.now().microsecondsSinceEpoch}');
      } else {
        await temp.rename(destination.path);
      }
    } finally {
      if (await temp.exists()) await temp.delete();
    }
  } finally {
    db.dispose();
  }
}
