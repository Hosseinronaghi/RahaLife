import 'event_data.dart';
import '../home/domain/home_entry.dart';
import '../home/presentation/quick_add_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../core/widgets/calendar_date_picker.dart';
import '../../core/localization/locale_formatters.dart';
import '../calendar/domain/calendar_system.dart';

String dateLabel(DateTime d, Locale l, CalendarSystem s) {
  final p = s.parts(d);
  return localizeDigits(
    '${p.day} ${s.monthName(p.month, l.languageCode == 'fa')} ${p.year}',
    l,
  );
}

Future<void> convertDate(BuildContext c, DateTime initial) async {
  final locale = Localizations.localeOf(c), fa = locale.languageCode == 'fa';
  var d = initial, other = DateUtils.dateOnly(DateTime.now());
  Future<DateTime?> pick(DateTime current, CalendarSystem system) =>
      showCalendarDatePicker(
        c,
        initialDate: current,
        firstDate: DateTime(1800),
        lastDate: DateTime(2200, 12, 31),
        calendar: system.name,
      );
  await showDialog<void>(
    context: c,
    builder: (context) => StatefulBuilder(
      builder: (context, set) {
        final delta = DateTime.utc(d.year, d.month, d.day)
            .difference(DateTime.utc(other.year, other.month, other.day))
            .inDays
            .abs();
        final system = fa ? CalendarSystem.solar : CalendarSystem.gregorian;
        final a = system.parts(d), b = system.parts(other);
        final years =
            b.year -
            a.year -
            (system.date(b.year, a.month, a.day).isAfter(other) ? 1 : 0);
        return SimpleDialog(
          title: Text(fa ? 'تبدیل تاریخ' : 'Convert date'),
          children: [
            for (final s in CalendarSystem.values)
              ListTile(
                title: Text(dateLabel(d, locale, s)),
                subtitle: Text(s.label(fa)),
                onTap: () async {
                  final v = await pick(d, s);
                  if (v != null && context.mounted) set(() => d = v);
                },
                trailing: IconButton(
                  icon: const Icon(Icons.copy),
                  onPressed: () => Clipboard.setData(
                    ClipboardData(text: dateLabel(d, locale, s)),
                  ),
                ),
              ),
            const Divider(),
            ListTile(
              title: Text(fa ? 'فاصله تا تاریخ دوم' : 'Compare with'),
              subtitle: Text(primaryDateLabel(other, locale)),
              trailing: const Icon(Icons.edit_calendar),
              onTap: () async {
                final v = await pick(
                  other,
                  fa ? CalendarSystem.solar : CalendarSystem.gregorian,
                );
                if (v != null && context.mounted) set(() => other = v);
              },
            ),
            Center(
              child: Text(
                fa ? '${localizeDigits(delta, locale)} روز' : '$delta days',
              ),
            ),
            if (years >= 0)
              Center(
                child: Text(
                  fa
                      ? 'سن در تاریخ دوم · ${localizeDigits(years, locale)} سال کامل'
                      : 'Age on second date · $years full years',
                ),
              ),
            Padding(
              padding: const EdgeInsets.all(12),
              child: Text(
                fa
                    ? 'تقویم قمری محاسباتی است و ممکن است با رؤیت هلال متفاوت باشد.'
                    : 'Tabular Hijri dates may differ from moon sightings.',
              ),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(fa ? 'بستن' : 'Close'),
            ),
          ],
        );
      },
    ),
  );
}

typedef EventRule = (int, int, int, String, String, bool, int, int, int);
final eventFilter = ValueNotifier<Set<int>>({});
Future<void> loadEventFilter() async {
  final prefs = await SharedPreferences.getInstance();
  eventFilter.value = {
    for (final x in prefs.getStringList('events.hidden') ?? <String>[])
      if (int.tryParse(x) != null) int.parse(x),
  };
}

final _index = <int, List<EventRule>>{}..addEntries(_byMonth().entries);
Map<int, List<EventRule>> _byMonth() {
  final m = <int, List<EventRule>>{};
  for (final e in annualEvents) {
    (m[e.$1 * 100 + e.$2] ??= []).add(e);
  }
  return m;
}

// Month starts transcribed from the final 1405 University of Tehran calendar.
// Data for annual observances only. User-entered dates remain unchanged.
const _starts = [
  (1, 1, 10),
  (1, 30, 11),
  (2, 28, 12),
  (3, 26, 1),
  (4, 25, 2),
  (5, 23, 3),
  (6, 22, 4),
  (7, 20, 5),
  (8, 20, 6),
  (9, 20, 7),
  (10, 20, 8),
  (11, 19, 9),
  (12, 19, 10),
];
(int, int, int) _lunar(DateTime day, CalendarParts solar) {
  if (solar.year == 1405) {
    final n =
        (solar.month - 1) * 30 + ((solar.month - 1).clamp(0, 6)) + solar.day;
    int at((int, int, int) e) =>
        (e.$1 - 1) * 30 + ((e.$1 - 1).clamp(0, 6)) + e.$2;
    final i = _starts.lastIndexWhere((e) => at(e) <= n);
    final e = _starts[i];
    return (
      e.$3,
      n - at(e) + 1,
      i + 1 < _starts.length ? at(_starts[i + 1]) - at(e) : 30,
    );
  }
  final a = CalendarSystem.lunar.parts(day);
  return (a.month, a.day, CalendarSystem.lunar.length(a.year, a.month));
}

List<EventRule> dayEvents(DateTime day, {Set<int> hidden = const {}}) {
  final s = CalendarSystem.solar.parts(day);
  final lunar = _lunar(day, s);
  final found = <EventRule>[];
  for (final g in [0, 3, 2, 1]) {
    if (hidden.contains(g)) continue;
    final (m, d, len) = switch (g) {
      3 => lunar,
      2 => (day.month, day.day, DateUtils.getDaysInMonth(day.year, day.month)),
      _ => (s.month, s.day, CalendarSystem.solar.length(s.year, s.month)),
    };
    for (final e in _index[100 * g + m] ?? const <EventRule>[]) {
      final ok = switch (e.$7) {
        1 => (day.weekday + 1) % 7 == e.$8 && d + 7 > len,
        2 => (day.weekday + 1) % 7 == e.$8 && (d - 1) ~/ 7 + 1 == e.$9,
        3 => d == len,
        4 => false,
        _ => e.$3 == d,
      };
      if (ok) found.add(e);
    }
  }
  if (!hidden.contains(2) &&
      day.month == 9 &&
      DateTime.utc(
            day.year,
            day.month,
            day.day,
          ).difference(DateTime.utc(day.year)).inDays ==
          255) {
    found.addAll(_index[201]!.where((e) => e.$7 == 4));
  }
  int score(EventRule e) => e.$6
      ? 0
      : e.$5.isNotEmpty
      ? 1
      : 2;
  return found..sort((a, b) => score(a).compareTo(score(b)));
}

String eventName(EventRule e, DateTime d, bool fa) {
  final title = !fa && e.$5.isNotEmpty ? e.$5 : e.$4;
  return e.$1 == 3 && CalendarSystem.solar.parts(d).year != 1405
      ? '$title${fa ? ' (تقریبی)' : ' (est.)'}'
      : title;
}

class Observances extends StatefulWidget {
  const Observances(this.date, {this.brief = false, this.select, super.key});
  final DateTime date;
  final bool brief;
  final ValueChanged<DateTime>? select;
  @override
  State<Observances> createState() => _Observances();
}

class _Observances extends State<Observances> {
  bool more = false;
  @override
  void didUpdateWidget(Observances oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.date != widget.date) more = false;
  }

  Future<void> browse(bool fa) async {
    final d = widget.date;
    final system = fa ? CalendarSystem.solar : CalendarSystem.gregorian;
    final year = system.parts(d).year;
    final start = system.date(year, 1, 1);
    final data = <(DateTime, EventRule)>[];
    for (
      var day = start;
      day.isBefore(system.date(year + 1, 1, 1));
      day = DateUtils.addDaysToDate(day, 1)
    ) {
      for (final event in dayEvents(day, hidden: eventFilter.value)) {
        data.add((day, event));
      }
    }
    String q = '';
    bool only = false;
    final result = await showModalBottomSheet<DateTime>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (c) => StatefulBuilder(
        builder: (c, set) {
          final list = data
              .where(
                (x) =>
                    (!only || x.$2.$6) &&
                    ('${x.$2.$4} ${x.$2.$5}').toLowerCase().contains(q),
              )
              .toList();
          return Padding(
            padding: EdgeInsets.fromLTRB(
              16,
              16,
              16,
              MediaQuery.viewInsetsOf(c).bottom + 6,
            ),
            child: SizedBox(
              height: MediaQuery.sizeOf(c).height * .75,
              child: Column(
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          decoration: InputDecoration(
                            prefixIcon: const Icon(Icons.search),
                            hintText: fa ? 'جست‌وجوی مناسبت' : 'Search events',
                          ),
                          onChanged: (s) =>
                              set(() => q = s.trim().toLowerCase()),
                        ),
                      ),
                      const SizedBox(width: 6),
                      FilterChip(
                        label: Text(fa ? 'تعطیل' : 'Holidays'),
                        selected: only,
                        onSelected: (v) => set(() => only = v),
                      ),
                    ],
                  ),
                  Text(
                    localizeDigits(
                      fa
                          ? 'سال $year · ${list.length} مناسبت'
                          : '$year · ${list.length} events',
                      Localizations.localeOf(c),
                    ),
                  ),
                  Expanded(
                    child: ListView.builder(
                      itemCount: list.length,
                      itemBuilder: (c, i) {
                        final (day, e) = list[i];
                        return ListTile(
                          title: Text(eventName(e, day, fa)),
                          subtitle: Text(
                            dateLabel(day, Localizations.localeOf(c), system),
                          ),
                          leading: Icon(
                            e.$6 ? Icons.event_busy : Icons.event_outlined,
                            color: e.$6 ? Theme.of(c).colorScheme.error : null,
                          ),
                          onTap: () => Navigator.pop(c, day),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
    if (mounted && result != null) widget.select?.call(result);
  }

  @override
  Widget build(BuildContext c) {
    final fa = Localizations.localeOf(c).languageCode == 'fa', d = widget.date;
    final labels = fa
        ? ['تعطیلات ثابت ایران', 'فرهنگی و ملی', 'جهانی و میلادی', 'قمری']
        : ['Iranian holidays', 'Cultural', 'International', 'Lunar'];
    return ValueListenableBuilder(
      valueListenable: eventFilter,
      builder: (c, off, _) {
        final list = dayEvents(d, hidden: off);
        final limit = widget.brief ? 2 : 4;
        return Column(
          children: [
            for (final e in list.take(more ? list.length : limit))
              Padding(
                padding: const EdgeInsets.only(top: 5),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        eventName(e, d, fa),
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: e.$6 ? Theme.of(c).colorScheme.error : null,
                        ),
                      ),
                    ),
                    if (!widget.brief &&
                        !d.isBefore(DateUtils.dateOnly(DateTime.now())))
                      IconButton(
                        tooltip: fa ? 'افزودن یادآور' : 'Add reminder',
                        icon: const Icon(Icons.add_alert_outlined, size: 20),
                        onPressed: () => showAddEntry(
                          c,
                          HomeEntryType.affair,
                          initialDate: d,
                          eventTitle: eventName(e, d, fa),
                        ),
                      ),
                  ],
                ),
              ),
            if (list.length > limit)
              TextButton(
                onPressed: () => setState(() => more = !more),
                child: Text(
                  more
                      ? (fa ? 'کمتر' : 'Less')
                      : localizeDigits(
                          fa
                              ? '${list.length - limit} مناسبت دیگر'
                              : '${list.length - limit} more',
                          Localizations.localeOf(c),
                        ),
                ),
              ),
            if (!widget.brief)
              Wrap(
                alignment: WrapAlignment.center,
                children: [
                  if (widget.select != null)
                    TextButton.icon(
                      onPressed: () => browse(fa),
                      icon: const Icon(Icons.manage_search),
                      label: Text(fa ? 'فهرست سال' : 'Year list'),
                    ),
                  TextButton.icon(
                    icon: const Icon(Icons.tune, size: 18),
                    label: Text(fa ? 'مناسبت‌ها' : 'Observances'),
                    onPressed: () => showDialog<void>(
                      context: c,
                      builder: (ctx) => StatefulBuilder(
                        builder: (ctx, set) => SimpleDialog(
                          children: [
                            for (int i = 0; i < 4; i++)
                              CheckboxListTile(
                                title: Text(labels[i]),
                                value: !eventFilter.value.contains(i),
                                onChanged: (v) async {
                                  final next = {...eventFilter.value};
                                  if (v == true) {
                                    next.remove(i);
                                  } else {
                                    next.add(i);
                                  }
                                  set(() => eventFilter.value = next);
                                  await (await SharedPreferences.getInstance())
                                      .setStringList(
                                        'events.hidden',
                                        next.map((n) => '$n').toList(),
                                      );
                                },
                              ),
                            Padding(
                              padding: const EdgeInsets.all(16),
                              child: Text(
                                fa
                                    ? 'مناسبت‌های قمری سال ۱۴۰۵ طبق تقویم منتشرشدهٔ دانشگاه تهران و برای سایر سال‌ها محاسباتی هستند. عنوان‌های ایرانی به زبان اصلی هم نمایش داده می‌شوند.'
                                    : 'Lunar events use the published Iranian calendar for 1405 and estimates for other years. Some titles are in Persian.',
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
          ],
        );
      },
    );
  }
}
