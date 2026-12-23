import 'core/native/core.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'core/app_version.dart';
import 'core/database/database_provider.dart';
import 'core/notifications/agenda.dart';
import 'core/notifications/reminder_coordinator.dart';
import 'core/security/device_gate.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app/app.dart';
import 'core/migration/primary_data_migration.dart';
import 'core/migration/safe_upgrade.dart';
import 'core/notifications/reminder_service.dart';
import 'core/sync/backup/local_backup_service.dart';


Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    if (const bool.fromEnvironment('REQUIRE_RAHA_CORE') && !rustAvailable) {
      throw StateError('Native core missing');
    }
    await DeviceGate.initialize();
    await SafeUpgradeCoordinator.prepare();
    await LocalBackupService().resumePendingRestore();
    await PrimaryDataMigrationCoordinator.migrateAll();
  } catch (_) {
    runApp(const MaterialApp(home: Scaffold(
      body: SafeArea(child: Center(child: Padding(
        padding: EdgeInsets.all(24),
        child: Text('آماده‌سازی امن اطلاعات ممکن نشد. برنامه را حذف نکنید. فضای خالی دستگاه و نسخهٔ نصب‌شده را بررسی کنید و برنامه را دوباره باز کنید.\n\nSafe startup stopped. Keep the app installed, check free space and version, then reopen.',
          textAlign: TextAlign.center, style: TextStyle(fontFamily: 'Vazirmatn')),
      ))),
    )));
    return;
  }
  await ReminderService.instance.initialize();
  runApp(const ProviderScope(child: RahaLifeApp()));
}

// Never let an OS job be the first opener of a database after an upgrade.
@pragma('vm:entry-point')
Future<void> refillReminders() async {
  WidgetsFlutterBinding.ensureInitialized();
  final container = ProviderContainer();
  var ok = false;
  var opened = false;
  try {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getString(refillVersionKey) != rahaAppVersion) {
      ok = true;
      return;
    }
    opened = true;
    final items = await container.read(agendaProvider.future);
    await ReminderCoordinator().reconcile(items, background: true);
    await prefs.setInt('reminders.lastRefill', DateTime.now().millisecondsSinceEpoch);
    ok = true;
  } finally {
    container.dispose();
    if (opened) await appDatabase.close();
    await refillChannel.invokeMethod<void>('finished', ok);
  }
}
