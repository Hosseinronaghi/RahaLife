"""Instrument only a throwaway Android debug target. Release entry point is untouched."""
from pathlib import Path
p = Path('lib/main.dart')
out = Path('lib/emulator_upgrade.dart')
s = p.read_text()
before = '    await SafeUpgradeCoordinator.prepare();'
after = '    await PrimaryDataMigrationCoordinator.migrateAll();'
assert s.count(before) == 1 and s.count(after) == 1
s = """import 'dart:io';
import 'dart:convert';
import 'package:path_provider/path_provider.dart';
import 'core/database/vault_settings.dart';
""" + s
s = s.replace(before, """
    if (!const bool.fromEnvironment('REQUIRE_RAHA_CORE') ||
        const bool.fromEnvironment('dart.vm.product')) {
      throw StateError('Disposable debug builds only');
    }
    final folder = await getApplicationSupportDirectory();
    final request = File('${folder.path}/upgrade-probe');
    final probe = request.existsSync() ? request.readAsStringSync() : '';
    if (probe.isNotEmpty) {
      final state = await SharedPreferences.getInstance();
      await state.remove(refillVersionKey);
      await state.remove('reminders.lastRefill');
      if (probe == 'encrypt') await requestEncryption();
      await request.delete();
      debugPrint('RAHA_FIXTURE startup');
    }
""" + before)
s = s.replace(after, after + """
    if (probe.isNotEmpty) {
      final state = await SharedPreferences.getInstance();
      if (state.getBool(encryptionActive) != true) throw StateError('Missing flag');
      final rows = await appDatabase.customSelect(
        "SELECT id, entity_type, payload_json FROM entity_documents "
        "WHERE device_id='upgrade-fixture' AND deleted_at IS NULL ORDER BY id"
      ).get();
      final report = [for (final row in rows)
        [row.data['entity_type'], jsonDecode(row.data['payload_json'] as String)]];
      final staged = File('${folder.path}/probe-writing');
      await staged.writeAsString(jsonEncode({'phase': probe, 'rows': report}), flush: true);
      await staged.rename('${folder.path}/probe-result');
      debugPrint('RAHA_FIXTURE verified');
    }
""")
s = s.replace('  } catch (_) {', '''  } catch (error, trace) {
    debugPrint('RAHA_FIXTURE startup failed ${error.runtimeType}');
    for (final frame in trace.toString().split('\\n').take(10)) {
      debugPrint('RAHA_FIXTURE frame $frame');
    }''', 1)
out.write_text(s)
