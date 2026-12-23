import 'package:flutter_test/flutter_test.dart';
import 'package:raha_life/core/settings/app_module.dart';
import 'package:raha_life/features/home/domain/home_entry.dart';

void main() {
  test('habit stats ignore future events and duplicate check-ins', () {
    final habit = HomeEntry(id: 'h', type: HomeEntryType.habit, title: 'read',
      dateTime: DateTime(2026, 12, 1),
      completedDates: ['2026-12-1','2026-12-2','2026-12-2','2026-12-4','2026-12-5']);
    expect(habit.habitProgress(DateTime(2026,12,4)), (days:3, streak:1, scheduled:4));
    expect(appModuleRoute(AppModule.messages), '/messages');
  });
}
