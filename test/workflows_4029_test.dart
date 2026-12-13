import 'package:flutter/foundation.dart' as foundation;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:raha_life/core/database/app_database.dart';
import 'package:raha_life/core/notifications/reminder_service.dart';
import 'package:raha_life/core/persistence/drift_entity_repository.dart';
import 'package:raha_life/core/persistence/write_status.dart';
import 'package:raha_life/features/finance/domain/finance_models.dart';
import 'package:raha_life/features/home/domain/home_entry.dart';
import 'package:raha_life/features/home/presentation/home_controller.dart';
import 'package:raha_life/features/notes/presentation/notes_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppDatabase db;
  late DriftEntityRepository repo;
  setUp(() {
    SharedPreferences.setMockInitialValues({'sync.device.v1': 'local'});
    db = AppDatabase.forTesting(NativeDatabase.memory());
    repo = DriftEntityRepository(database: db);
  });
  tearDown(() async {
    await db.close();
    WriteStatus.resetForReload();
  });

  test('a queued identical save retries after rollback', () async {
    var fail = true;
    final writer = DriftEntityRepository(database: db, deviceIdentity: () async {
      if (fail) {
        fail = false;
        throw StateError('unavailable');
      }
      return 'A';
    });
    const data = [{'id': 'one', 'name': 'draft'}];
    final first = expectLater(writer.replaceAll('person', data), throwsStateError);
    final second = writer.replaceAll('person', data);
    await Future.wait([first, second]);
    expect((await writer.loadOne('person', 'one'))?['name'], 'draft');
    expect(await db.select(db.syncChanges).get(), hasLength(1));
  });

  test('only conflicting item is reported, batch stays atomic', () async {
    await repo.replaceAll('person', [
      for (final id in ['a', 'b']) {'id': id, 'name': 'original'},
    ]);
    await repo.upsert('person', {'id': 'b', 'name': 'remote'});
    await expectLater(repo.replaceAll('person', [
      for (final id in ['a', 'b']) {'id': id, 'name': 'local'},
    ]), throwsA(isA<ConcurrentRecordEdit>()));
    expect((await repo.loadOne('person', 'a'))?['name'], 'original');
    expect((await repo.loadOne('person', 'b'))?['name'], 'remote');
    expect(await db.select(db.syncConflicts).get(), hasLength(1));
  });

  test('history excludes other plans, archived and removed doses', () async {
    for (final id in ['keep', 'archived', 'deleted', 'other']) {
      await repo.upsert('medication_dose', {
        'id': id, 'planId': id == 'other' ? 'b' : 'a', 'archived': id == 'archived',
      });
    }
    await repo.delete('medication_dose', 'deleted');
    final rows = await repo.medicationHistory('a');
    expect(rows.single['id'], 'keep');
    expect(await repo.medicationHistory("a' OR 1=1"), isEmpty);
  });

  test('archived note survives reopening and can be restored', () async {
    await repo.upsert('rich_note', {
      'id': 'n', 'updatedAt': '2026-01-02T00:00:00Z',
      'archived': true, 'plainText': 'یادداشت',
    });
    final notes = NotesNotifier(repository: repo);
    addTearDown(notes.dispose);
    while (WriteStatus.loading.value > 0) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    expect(notes.state.single.archived, isTrue);
    notes.archive('n', archived: false);
    await WriteStatus.flush();
    expect((await repo.loadAll('rich_note')).single['plainText'], 'یادداشت');
  });

  test('memory-only deletion leaves device reminders alone', () async {
    final service = ReminderService.instance;
    final original = service.lastError.value;
    final home = HomeEntriesNotifier(persistenceEnabled: false, repository: repo);
    addTearDown(home.dispose);
    final entry = home.add(type: HomeEntryType.appointment, title: 'A', dateTime: DateTime(2026));
    home.delete(entry.id);
    await WriteStatus.flush();
    await Future<void>.delayed(Duration.zero);
    expect(home.state, isEmpty);
    expect(service.lastError.value, original);
  });

  test('editing an appointment immediately reorders the calendar', () {
    final home = HomeEntriesNotifier(persistenceEnabled: false, repository: repo);
    addTearDown(home.dispose);
    final a = home.add(type: HomeEntryType.appointment, title: 'A', dateTime: DateTime(2026, 1, 1, 8));
    home.add(type: HomeEntryType.appointment, title: 'B', dateTime: DateTime(2026, 1, 1, 9));
    home.update(a.copyWith(dateTime: DateTime(2026, 1, 1, 10)));
    expect(home.forDate(DateTime(2026)).last.id, a.id);
  });

  test('project net flow excludes balances, internal moves and unpaid items', () {
    FinanceTransaction row(FinanceTransactionType type, int n,
        {String account = 'a', String project = 'p', bool paid = false}) =>
      FinanceTransaction(id: '${type.name}$n', accountId: account, projectId: project,
          type: type, dateTime: DateTime(2026), amountMinor: n, paid: paid);
    final state = FinanceState(accounts: const [
      FinanceAccount(id: 'a', name: 'Cash', openingBalanceMinor: 50000),
      FinanceAccount(id: 'b', name: 'Bank', currencyCode: 'USD'),
    ], transactions: [
      row(FinanceTransactionType.income, 900),
      row(FinanceTransactionType.expense, 250),
      row(FinanceTransactionType.transfer, 500),
      row(FinanceTransactionType.saving, 600),
      row(FinanceTransactionType.bill, 125),
      row(FinanceTransactionType.debt, 49, paid: true),
      row(FinanceTransactionType.receivable, 100, paid: true),
      row(FinanceTransactionType.income, 200, project: 'q'),
      row(FinanceTransactionType.expense, 99, account: 'b'),
    ]);
    expect(state.projectCashFlow('p'), {'IRT': BigInt.from(701), 'USD': BigInt.from(-99)});
  });

  test('large snapshot writes just one delta after a nested edit', () async {
    final rows = <Map<String, Object?>>[
      for (var i = 0; i < 2000; i++)
        {'id': 'n$i', 'tags': ['a', 'b'], 'meta': {'pinned': false}},
    ];
    await repo.replaceAll('rich_note', rows);
    final timer = Stopwatch()..start();
    await repo.replaceAll('rich_note', rows.reversed);
    (rows[1000]['tags']! as List<String>)[1] = 'updated';
    await repo.replaceAll('rich_note', rows);
    timer.stop();
    foundation.debugPrint('4029: unchanged + one edit over 2000 notes: ${timer.elapsedMilliseconds} ms');
    final changes = await db.select(db.syncChanges).get();
    expect(changes, hasLength(2001));
    expect((await repo.loadOne('rich_note', 'n1000'))?['tags'], ['a', 'updated']);
  });
}
