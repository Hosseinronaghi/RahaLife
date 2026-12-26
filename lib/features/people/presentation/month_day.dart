import 'package:flutter/material.dart';
import '../../../core/localization/locale_formatters.dart';
import '../../calendar/domain/calendar_system.dart';

CalendarSystem _system(String s) => switch (s) {
  'jalali' => CalendarSystem.solar,
  'lunar' => CalendarSystem.lunar,
  _ => CalendarSystem.gregorian,
};
String monthDayLabel(DateTime d, String calendar, Locale locale) {
  final sys = _system(calendar),
      fa = locale.languageCode == 'fa',
      p = sys.parts(d);
  return localizeDigits('${p.day} ${sys.monthName(p.month, fa)}', locale);
}

Future<DateTime?> pickMonthDay(BuildContext c, String calendar, DateTime? old) {
  final sys = _system(calendar),
      locale = Localizations.localeOf(c),
      fa = locale.languageCode == 'fa';
  final y = switch (sys) {
    CalendarSystem.solar => 1399,
    CalendarSystem.lunar => 1445,
    _ => 2000,
  };
  final p = sys.parts(old ?? sys.date(y, 1, 1));
  int m = p.month, d = p.day;
  return showDialog<DateTime>(
    context: c,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) => AlertDialog(
        scrollable: true,
        title: Text(fa ? 'ماه و روز تولد' : 'Birthday'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            DropdownButton<int>(
              isExpanded: true,
              value: m,
              items: [
                for (int i = 1; i <= 12; i++)
                  DropdownMenuItem(value: i, child: Text(sys.monthName(i, fa))),
              ],
              onChanged: (v) => set(() {
                m = v!;
                d = d.clamp(1, sys.length(y, m));
              }),
            ),
            DropdownButton<int>(
              isExpanded: true,
              value: d,
              items: [
                for (int i = 1; i <= sys.length(y, m); i++)
                  DropdownMenuItem(
                    value: i,
                    child: Text(localizeDigits(i, locale)),
                  ),
              ],
              onChanged: (v) => set(() => d = v!),
            ),
          ],
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(ctx, sys.date(y, m, d)),
            child: Text(fa ? 'انتخاب' : 'Select'),
          ),
        ],
      ),
    ),
  );
}
