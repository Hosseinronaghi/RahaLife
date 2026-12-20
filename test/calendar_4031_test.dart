import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:raha_life/core/widgets/action_grid.dart';
import 'package:raha_life/features/calendar/domain/calendar_system.dart';

void main() {
  test('conversions preserve the same local day', () {
    final day = DateTime(2026, 12, 21, 21);
    expect(CalendarSystem.solar.parts(day), (year: 1405, month: 9, day: 30));
    expect(CalendarSystem.lunar.parts(day), (year: 1448, month: 7, day: 11));
    expect(CalendarSystem.solar.date(1404, 1, 1), DateTime(2025, 3, 21));
    expect(CalendarSystem.lunar.date(1445, 9, 1), DateTime(2024, 3, 11));
    for (final cal in CalendarSystem.values) {
      for (var y = 1900; y <= 2200; y++) {
        for (var m = 1; m <= 12; m++) {
          final d = DateTime(y, m + 1, 0);
          final p = cal.parts(d);
          expect(cal.date(p.year, p.month, p.day), d);
        }
      }
    }
  });

  test('calendar boundaries clamp day when the next month is shorter', () {
    expect(CalendarSystem.solar.length(1403, 12), 30);
    expect(CalendarSystem.solar.length(1404, 12), 29);
    expect(CalendarSystem.lunar.length(1445, 12), 30);
    expect(CalendarSystem.lunar.length(1446, 12), 29);
    expect(CalendarSystem.gregorian.moveMonth(DateTime(2024, 1, 31), 1), DateTime(2024, 2, 29));
    expect(CalendarSystem.solar.moveMonth(DateTime(2025, 3, 21), -1), DateTime(2025, 2, 19));
    expect(shiftDay(DateTime(2026, 12, 30), 7), DateTime(2027, 1, 6));
  });

  testWidgets('a partial last row keeps the same target sizes', (tester) async {
    for (final width in [320.0, 720.0]) {
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: SizedBox(
        width: width,
        child: ActionGrid([
          for (var i = 0; i < 5; i++)
            actionItem('مورد $i', Icons.check, () {}),
        ], columns: 4),
      ))));
      final buttons = find.byType(OutlinedButton);
      expect(buttons, findsNWidgets(5));
      final size = tester.getSize(buttons.first);
      for (var i = 1; i < 5; i++) {
        expect(tester.getSize(buttons.at(i)), size);
      }
    }
  });
}
