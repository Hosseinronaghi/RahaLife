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
