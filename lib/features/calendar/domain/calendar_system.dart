import 'package:shamsi_date/shamsi_date.dart';

typedef CalendarParts = ({int year, int month, int day});

/// Conversion changes only presentation. Records stay on their local civil day.
/// Hijri uses the tabular civil epoch, independent of network and time zone.
enum CalendarSystem {
  solar, gregorian, lunar;

  static final _epoch = DateTime.utc(622, 7, 19);
  static int _yearOffset(int year) => (year - 1) * 354 + (3 + 11 * year) ~/ 30;
  static int _monthOffset(int month) => (month - 1) * 29 + month ~/ 2;

  CalendarParts parts(DateTime day) {
    switch (this) {
      case CalendarSystem.solar:
        final j = Jalali.fromDateTime(day);
        return (year: j.year, month: j.month, day: j.day);
      case CalendarSystem.gregorian:
        return (year: day.year, month: day.month, day: day.day);
      case CalendarSystem.lunar:
        final n = DateTime.utc(day.year, day.month, day.day).difference(_epoch).inDays;
        final y = (30 * n + 10646) ~/ 10631;
        final within = n - _yearOffset(y);
        var m = 1;
        while (m < 12 && within >= _monthOffset(m + 1)) {
          m++;
        }
        return (year: y, month: m, day: within - _monthOffset(m) + 1);
    }
  }

  int length(int year, int month) => switch (this) {
    CalendarSystem.solar => Jalali(year, month, 1).monthLength,
    CalendarSystem.gregorian => DateTime.utc(year, month + 1, 0).day,
    CalendarSystem.lunar => month == 12
        ? _yearOffset(year + 1) - _yearOffset(year) - _monthOffset(12)
        : _monthOffset(month + 1) - _monthOffset(month),
  };

  DateTime date(int year, int month, int day) {
    final d = day.clamp(1, length(year, month)).toInt();
    switch (this) {
      case CalendarSystem.solar:
        return Jalali(year, month, d).toDateTime();
      case CalendarSystem.gregorian:
        return DateTime(year, month, d);
      case CalendarSystem.lunar:
        final utc = _epoch.add(Duration(days: _yearOffset(year) + _monthOffset(month) + d - 1));
        return DateTime(utc.year, utc.month, utc.day);
    }
  }

  DateTime moveMonth(DateTime current, int delta) {
    final p = parts(current);
    final index = p.year * 12 + p.month - 1 + delta;
    return date(index ~/ 12, index % 12 + 1, p.day);
  }

  String label(bool fa) => switch (this) {
    CalendarSystem.solar => fa ? 'شمسی' : 'Solar',
    CalendarSystem.gregorian => fa ? 'میلادی' : 'Gregorian',
    CalendarSystem.lunar => fa ? 'قمری' : 'Hijri',
  };

  String monthName(int month, bool fa) {
    final names = switch (this) {
      CalendarSystem.solar => fa
        ? const ['فروردین','اردیبهشت','خرداد','تیر','مرداد','شهریور','مهر','آبان','آذر','دی','بهمن','اسفند']
        : const ['Farvardin','Ordibehesht','Khordad','Tir','Mordad','Shahrivar','Mehr','Aban','Azar','Dey','Bahman','Esfand'],
      CalendarSystem.gregorian => fa
        ? const ['ژانویه','فوریه','مارس','آوریل','مه','ژوئن','ژوئیه','اوت','سپتامبر','اکتبر','نوامبر','دسامبر']
        : const ['January','February','March','April','May','June','July','August','September','October','November','December'],
      CalendarSystem.lunar => fa
        ? const ['محرم','صفر','ربیع‌الاول','ربیع‌الثانی','جمادی‌الاول','جمادی‌الثانی','رجب','شعبان','رمضان','شوال','ذی‌القعده','ذی‌الحجه']
        : const ['Muharram','Safar','Rabi I','Rabi II','Jumada I','Jumada II','Rajab','Shaaban','Ramadan','Shawwal','Dhu al-Qadah','Dhu al-Hijjah'],
    };
    return names[month - 1];
  }
}

DateTime shiftDay(DateTime d, int n) => DateTime(d.year, d.month, d.day + n);
