import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:raha_life/features/shopping/presentation/catalog.dart';
import 'package:raha_life/features/shopping/domain/shopping_list.dart';
import 'package:raha_life/features/cycle/presentation/day_journal.dart';
import 'package:raha_life/features/daily/daily_card.dart';
import 'package:raha_life/features/calendar/domain/calendar_system.dart';
import 'package:raha_life/features/home/domain/home_entry.dart';
import 'package:raha_life/core/sync/sync_scope.dart';

void main() {
  test('catalog bilingual entries and classic item roundtrip', () {
    final data = File('assets/daily/grocery.txt').readAsStringSync();
    final fa = parseCatalog(data, true), en = parseCatalog(data, false);
    expect(fa.length, 300);
    expect(fa.map((g) => g.title).toSet().length, 300);
    expect(fa.map((g) => g.alt), en.map((g) => g.title));
    expect(groceryKey('سیب زمینی'), groceryKey('سيب‌زميني'));
    final old = ShoppingItemData.fromJson({
      'id': 'old',
      'title': 'oil',
      'quantity': 3,
      'unit': 'lb',
    });
    expect(old.price, isNull);
    expect(old.copyWith(checked: true).quantity, 3);
    final priced = ShoppingItemData.fromJson({...old.toJson(), 'price': 12.5});
    expect(priced.copyWith(checked: true).price, 12.5);
  });
  test('daily source integrity', () {
    final items =
        jsonDecode(File('assets/daily/poems.json').readAsStringSync()) as List;
    expect(items.length, 1464);
    expect(items.map((e) => e[0]).toSet().length, 1464);
    for (final p in items) {
      expect(Uri.parse(p[3]).host, 'ganjoor.net');
    }
    expect(
      {
        for (int d = 0; d < 366; d++)
          for (int n = 0; n < 4; n++)
            dailyIndex(DateTime(2026, 1, 1 + d), n, 1464),
      }.length,
      1464,
    );
  });
  test('cycle days are civil dates and excluded from default sync', () {
    expect(journalId(DateTime(2026, 12, 26, 23, 59)), '2026-12-26');
    expect(fields.map((f) => f.$1).toSet().length, 10);
    expect(syncTypes({}), isNot(contains('cycle_day')));
  });
  test('anniversaries preserve subtype and lunar recurrence', () {
    const system = CalendarSystem.lunar;
    final row = HomeEntry(
      id: 'x',
      type: HomeEntryType.birthday,
      subtype: 'anniversary',
      title: 'a',
      dateTime: system.date(1445, 8, 2),
      calendar: 'lunar',
    );
    final item = HomeEntry.fromJson(row.toJson());
    expect(item.subtype, 'anniversary');
    expect(item.occursOn(system.date(1446, 8, 2)), isTrue);
    expect(item.occursOn(system.date(1446, 8, 3)), isFalse);
  });
}
