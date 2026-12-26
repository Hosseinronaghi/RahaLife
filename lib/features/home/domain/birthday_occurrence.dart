import '../../calendar/domain/calendar_system.dart';
import 'home_entry.dart';

/// Calendar-day arithmetic avoids DST truncating a day into 23 hours.
int? birthdayDaysAway(HomeEntry entry, DateTime now) {
  final system = switch (entry.calendar) {
    'jalali' => CalendarSystem.solar,
    'lunar' => CalendarSystem.lunar,
    _ => CalendarSystem.gregorian,
  };
  final parts = system.parts(entry.dateTime);
  final current = system.parts(now);
  for (var year = current.year; year <= current.year + 5; year++) {
    final day = system.date(year, parts.month, parts.day);
    final delta = DateTime.utc(
      day.year,
      day.month,
      day.day,
    ).difference(DateTime.utc(now.year, now.month, now.day)).inDays;
    if (delta >= 0 && entry.occursOn(day)) return delta;
  }
  return null;
}

int birthdayGroup(HomeEntry e, DateTime now) {
  final days = birthdayDaysAway(e, now);
  if (days == 0) return 0;
  if (days == 1) return 1;
  if (days != null && days <= 7) return 2;
  if (e.occursOn(DateTime(now.year, now.month, now.day - 1))) return 3;
  return 4;
}
