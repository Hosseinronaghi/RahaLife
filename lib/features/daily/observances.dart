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

const events = <int, Map<int, String>>{
  0: {
    101: 'نوروز|Nowruz',
    102: 'عید نوروز|Nowruz',
    103: 'عید نوروز|Nowruz',
    104: 'عید نوروز|Nowruz',
    112: 'روز جمهوری اسلامی|Republic Day',
    113: 'روز طبیعت|Nature Day',
    314: 'رحلت امام خمینی|Khomeini memorial',
    315: 'قیام ۱۵ خرداد|15 Khordad',
    1122: 'پیروزی انقلاب|Revolution Day',
    1229: 'ملی شدن صنعت نفت|Oil nationalization',
  },
  1: {
    125: 'روز بزرگداشت عطار|Attar Day',
    201: 'روز بزرگداشت سعدی|Saadi Day',
    212: 'روز معلم|Teacher’s Day',
    225: 'روز بزرگداشت فردوسی|Ferdowsi Day',
    228: 'روز بزرگداشت خیام|Khayyam Day',
    708: 'روز بزرگداشت مولانا|Rumi Day',
    720: 'روز بزرگداشت حافظ|Hafez Day',
    930: 'شب یلدا|Yalda Night',
    1110: 'جشن سده|Sadeh',
  },
  2: {
    124: 'روز جهانی آموزش|International Day of Education',
    211: 'زنان و دختران در علم|Women and Girls in Science',
    221: 'روز جهانی زبان مادری|Mother Language Day',
    308: 'روز جهانی زن|International Women’s Day',
    320: 'روز جهانی شادی|International Day of Happiness',
    321: 'روز جهانی شعر|World Poetry Day',
    322: 'روز جهانی آب|World Water Day',
    407: 'روز جهانی سلامت|World Health Day',
    422: 'روز زمین|Earth Day',
    423: 'روز جهانی کتاب|World Book Day',
    501: 'روز جهانی کارگر|Labour Day',
    515: 'روز جهانی خانواده|International Day of Families',
    520: 'روز جهانی زنبور|World Bee Day',
    605: 'روز جهانی محیط زیست|World Environment Day',
    608: 'روز جهانی اقیانوس‌ها|World Oceans Day',
    720: 'روز جهانی شطرنج|World Chess Day',
    730: 'روز جهانی دوستی|Friendship Day',
    812: 'روز جهانی جوانان|International Youth Day',
    908: 'روز جهانی سوادآموزی|Literacy Day',
    921: 'روز جهانی صلح|International Day of Peace',
    1001: 'روز جهانی سالمندان|Older Persons Day',
    1005: 'روز جهانی معلم|World Teachers’ Day',
    1010: 'روز جهانی سلامت روان|World Mental Health Day',
    1016: 'روز جهانی غذا|World Food Day',
    1120: 'روز جهانی کودک|World Children’s Day',
    1203:
        'روز جهانی افراد دارای معلولیت|International Day of Persons with Disabilities',
    1210: 'روز حقوق بشر|Human Rights Day',
  },
  3: {
    109: 'تاسوعا|Tasua',
    110: 'عاشورا|Ashura',
    220: 'اربعین|Arbaeen',
    228: 'رحلت پیامبر|Prophet’s passing',
    317: 'میلاد پیامبر|Prophet’s birthday',
    713: 'میلاد امام علی|Birth of Ali',
    727: 'مبعث|Mabath',
    815: 'نیمهٔ شعبان|Mid-Shaaban',
    921: 'شهادت امام علی|Martyrdom of Ali',
    1001: 'عید فطر|Eid al-Fitr',
    1002: 'عید فطر|Eid al-Fitr',
    1210: 'عید قربان|Eid al-Adha',
    1218: 'عید غدیر|Eid al-Ghadir',
  },
};
final eventFilter = ValueNotifier<Set<int>>({});
Future<void> loadEventFilter() async {
  final p = await SharedPreferences.getInstance();
  eventFilter.value = {
    for (final i in p.getStringList('events.hidden') ?? <String>[])
      if (int.tryParse(i) != null) int.parse(i),
  };
}

class Observances extends StatelessWidget {
  const Observances(this.date, {this.brief = false, super.key});
  final DateTime date;
  final bool brief;
  @override
  Widget build(BuildContext context) {
    final fa = Localizations.localeOf(context).languageCode == 'fa';
    final labels = fa
        ? ['تعطیلات ثابت ایران', 'فرهنگی و ملی', 'جهانی', 'قمری تقریبی']
        : ['Iranian holidays', 'Cultural', 'International', 'Lunar estimates'];
    return ValueListenableBuilder(
      valueListenable: eventFilter,
      builder: (c, off, child) {
        final items = <Widget>[];
        for (final i in events.keys) {
          if (off.contains(i)) continue;
          final p =
              (i == 3
                      ? CalendarSystem.lunar
                      : i == 2
                      ? CalendarSystem.gregorian
                      : CalendarSystem.solar)
                  .parts(date);
          final text = events[i]![p.month * 100 + p.day];
          if (text == null) continue;
          items.add(
            Padding(
              padding: const EdgeInsets.only(top: 5),
              child: Text(
                '${text.split('|')[fa ? 0 : 1]}${i == 3 ? (fa ? ' (تقریبی)' : ' (est.)') : ''}',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: i == 0 ? Theme.of(c).colorScheme.error : null,
                ),
              ),
            ),
          );
        }
        if (!brief) {
          items.add(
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
                    ],
                  ),
                ),
              ),
            ),
          );
        }
        return Column(children: items);
      },
    );
  }
}
