import 'dart:io';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:raha_life/core/database/app_database.dart';
import 'package:raha_life/core/migration/safe_upgrade_platform_native.dart';
import 'package:raha_life/core/notifications/agenda.dart';
import 'package:raha_life/core/notifications/reminder_coordinator.dart';
import 'package:raha_life/core/notifications/reminder_models.dart';
import 'package:raha_life/core/persistence/drift_entity_repository.dart';
import 'package:raha_life/core/persistence/write_status.dart';
import 'package:raha_life/features/medication/domain/medication_plan.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('partial medication load preserves healthy and damaged rows and outbox', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    addTearDown(WriteStatus.resetForReload);
    final repo = DriftEntityRepository(database: db, deviceIdentity: () async => 'phone');
    const type = 'medication_plan';
    Map<String, Object?> row(String id) => MedicationPlan(id: id,
      name: 'test', form: MedicationForm.tablet, dosage: '1', time: '10:00').toJson();
    await repo.replaceAll(type, [row('a'), {...row('b'), 'name': 7}, row('c')]);
    final good = await repo.loadTyped(type, MedicationPlan.fromJson);
    expect(good.map((e) => e.id), unorderedEquals(['a', 'c']));
    await expectLater(repo.replaceAll(type, [row('d')]), throwsStateError);
    expect(await db.select(db.syncChanges).get(), hasLength(3));
    expect((await db.select(db.entityDocuments).get()).every((r) => r.deletedAt == null), isTrue);
    await repo.upsert(type, row('b'));
    expect(await repo.loadTyped(type, MedicationPlan.fromJson), hasLength(3));
    expect(repo.incomplete, isFalse);
  });
  test('sixty non-medical items cannot displace recurring medication', () {
    final day = DateTime(2027);
    final due = [
      for (var i = 0; i < 60; i++) AgendaItem('t:$i', '', day, '/', const ReminderPlan()),
      for (var i = 0; i < 31; i++) for (var m = 0; m < 3; m++)
        AgendaItem('medication:$m:$i', '', day.add(Duration(days: i)), '/',
          const ReminderPlan(repeat: ReminderRepeat.daily), type: 'medication', recurringKey: 'medication:$m'),
    ];
    final planned = selectSchedules(due);
    expect(planned, hasLength(63));
    expect(planned.take(3).map((e) => e.recurringKey).toSet(), hasLength(3));
    expect(planned.take(3).every((e) => e.type == 'medication'), isTrue);
  });
  test('pre-upgrade snapshot includes committed WAL and refuses downgrade', () async {
    final dir = await Directory.systemTemp.createTemp();
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/test.db');
    final source = sqlite3.open(file.path);
    addTearDown(source.dispose);
    source.execute('PRAGMA journal_mode=WAL');
    source.execute('PRAGMA user_version=7');
    source.execute('CREATE TABLE sample(id INTEGER)');
    source.execute('INSERT INTO sample VALUES(42)');
    await snapshotBeforeUpgrade(file, 8);
    final copy = sqlite3.open('${file.path}.pre-7-to-8.bak', mode: OpenMode.readOnly);
    addTearDown(copy.dispose);
    expect(copy.select('SELECT id FROM sample').single['id'], 42);
    await expectLater(snapshotBeforeUpgrade(file, 6), throwsStateError);
  });
}
