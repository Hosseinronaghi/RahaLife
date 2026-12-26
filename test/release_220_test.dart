import 'dart:io';
import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:raha_life/features/daily/daily_card.dart';
import 'package:raha_life/features/daily/observances.dart';
import 'package:raha_life/features/daily/event_data.dart';
import 'package:raha_life/features/home/domain/linked_birthdays.dart';
import 'package:raha_life/features/people/presentation/contacts.dart';
import 'package:raha_life/features/people/domain/person.dart';
import 'package:raha_life/features/cycle/domain/cycle_mode.dart';
import 'package:raha_life/features/cycle/domain/cycle_log.dart';
import 'package:raha_life/core/sync/sync_scope.dart';

void main() {
  test('Unique daily selections, attribution and references', () {
    final list =
        jsonDecode(File('assets/daily/sayings.json').readAsStringSync())
            as List;
    expect(list.length, greaterThanOrEqualTo(366));
    expect(list.map((x) => x[0]).toSet(), hasLength(list.length));
    for (final item in list) {
      expect(item[1], isNotEmpty);
      expect(item[2], isNotEmpty);
      expect(Uri.parse(item[3]).scheme, 'https');
    }
    expect({
      for (int i = 0; i < 366; i++)
        dailyIndex(DateTime(2026, 1, 1 + i), 0, list.length),
    }, hasLength(366));
  });
  test('Iran 1405 and overlapping events respect separate filters', () {
    expect(annualEvents.length, greaterThan(550));
    final n = DateTime(2026, 3, 21);
    expect(
      dayEvents(n).map((e) => e.$4),
      containsAll(['نوروز', 'روز جهانی شعر']),
    );
    expect(
      dayEvents(n, hidden: {2}).map((e) => e.$4),
      isNot(contains('روز جهانی شعر')),
    );
    for (final pair in {
      DateTime(2026, 6, 24): 'تاسوعا',
      DateTime(2026, 6, 25): 'عاشورا',
      DateTime(2026, 8, 4): 'اربعین',
    }.entries) {
      expect(
        dayEvents(pair.key).any((e) => e.$4 == pair.value && e.$6),
        isTrue,
      );
    }
    for (int i = 0; i < 366; i++) {
      final day = DateTime(2026, 3, 21 + i);
      expect(dayEvents(day, hidden: {0, 1, 2, 3}), isEmpty);
    }
  });
  test('Birthday contact import, duplicate and invalid dates', () {
    const card = 'BEGIN:VCARD\r\nFN:آ\r\n وا\r\nBDAY:--0229\r\nEND:VCARD';
    final p = parseCards('$card\n$card', []).single;
    expect(p.name, 'آوا');
    expect(parseCards(card, [p]), isEmpty);
    expect(Person.fromJson(p.toJson()).yearless, isTrue);
    expect(Person.fromJson({'id': 'old', 'name': 'Old'}).yearless, isFalse);
    expect(
      parseCards(
        card.replaceFirst('--0229', '2001-02-29'),
        [],
      ).single.birthDate,
      isNull,
    );
    final entry = withPeopleBirthdays([], [p]).single;
    expect(entry.subtype, 'yearless');
    expect(entry.occursOn(DateTime(2028, 2, 29)), isTrue);
  });
  test('Do not use pre-pause observations to forecast after returning', () {
    final logs = [
      for (int i = 1; i <= 3; i++)
        CycleLog(
          id: '$i',
          startDate: DateTime(2026, i, 1),
          flow: FlowIntensity.medium,
          painLevel: 3,
          mood: CycleMood.calm,
        ),
    ];
    for (int i = 1; i <= 5; i++) {
      expect(CycleContext(mode: i).usable(logs), isEmpty);
    }
    expect(CycleContext(since: DateTime(2026, 3)).usable(logs).single.id, '3');
    expect(const CycleContext().usable(logs), hasLength(3));
    expect(syncTypes({}), isNot(contains('cycle_mode')));
    expect(() => CycleContext.read({'mode': 9}), throwsFormatException);
  });
}
