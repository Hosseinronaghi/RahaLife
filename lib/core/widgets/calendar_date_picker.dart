import 'package:flutter/material.dart';
import '../localization/locale_formatters.dart';
import '../../features/calendar/domain/calendar_system.dart';

Future<DateTime?> showCalendarDatePicker(
  BuildContext context, {
  required DateTime initialDate,
  required DateTime firstDate,
  required DateTime lastDate,
  required String calendar,
}) {
  final system = switch (calendar) {
    'jalali' || 'solar' => CalendarSystem.solar,
    'lunar' => CalendarSystem.lunar,
    _ => CalendarSystem.gregorian,
  };
  final lo = DateUtils.dateOnly(firstDate), hi = DateUtils.dateOnly(lastDate);
  DateTime clamp(DateTime d) => d.isBefore(lo)
      ? lo
      : d.isAfter(hi)
      ? hi
      : DateUtils.dateOnly(d);
  var value = clamp(initialDate);
  final locale = Localizations.localeOf(context),
      fa = locale.languageCode == 'fa';
  final start = system.parts(lo).year, end = system.parts(hi).year;
  return showDialog<DateTime>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, set) {
        final p = system.parts(value), length = system.length(p.year, p.month);
        final offset = (system.date(p.year, p.month, 1).weekday + 1) % 7;
        final days = fa
            ? ['ش', 'ی', 'د', 'س', 'چ', 'پ', 'ج']
            : ['Sa', 'Su', 'Mo', 'Tu', 'We', 'Th', 'Fr'];
        final scheme = Theme.of(c).colorScheme;
        return AlertDialog(
          insetPadding: const EdgeInsets.symmetric(horizontal: 10),
          contentPadding: const EdgeInsets.all(14),
          scrollable: true,
          title: Text(system.label(fa), textAlign: TextAlign.center),
          content: SizedBox(
            width: 340,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: DropdownButton<int>(
                        isExpanded: true,
                        value: p.year,
                        items: [
                          for (var y = end; y >= start; y--)
                            DropdownMenuItem(
                              value: y,
                              child: Text(localizeDigits(y, locale)),
                            ),
                        ],
                        onChanged: (v) {
                          if (v != null) {
                            set(
                              () =>
                                  value = clamp(system.date(v, p.month, p.day)),
                            );
                          }
                        },
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: DropdownButton<int>(
                        isExpanded: true,
                        value: p.month,
                        items: [
                          for (var m = 1; m <= 12; m++)
                            DropdownMenuItem(
                              value: m,
                              child: Text(system.monthName(m, fa)),
                            ),
                        ],
                        onChanged: (v) {
                          if (v != null) {
                            set(
                              () =>
                                  value = clamp(system.date(p.year, v, p.day)),
                            );
                          }
                        },
                      ),
                    ),
                  ],
                ),
                Table(
                  children: [
                    TableRow(
                      children: [for (final s in days) Center(child: Text(s))],
                    ),
                    for (int w = 0; w * 7 < length + offset; w++)
                      TableRow(
                        children: List.generate(7, (i) {
                          final d = w * 7 + i - offset + 1;
                          if (d < 1 || d > length) {
                            return const SizedBox.shrink();
                          }
                          final dt = system.date(p.year, p.month, d);
                          return TextButton(
                            style: TextButton.styleFrom(
                              padding: EdgeInsets.zero,
                              backgroundColor: d == p.day
                                  ? scheme.primary
                                  : null,
                              foregroundColor: d == p.day
                                  ? scheme.onPrimary
                                  : null,
                            ),
                            onPressed: dt.isBefore(lo) || dt.isAfter(hi)
                                ? null
                                : () => set(() => value = dt),
                            child: Text(localizeDigits(d, locale)),
                          );
                        }),
                      ),
                  ],
                ),
                Text(compactDualDate(value, locale)),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c),
              child: Text(fa ? 'لغو' : 'Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, value),
              child: Text(fa ? 'انتخاب' : 'Select'),
            ),
          ],
        );
      },
    ),
  );
}
