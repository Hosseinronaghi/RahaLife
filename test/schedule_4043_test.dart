import 'package:flutter_test/flutter_test.dart';
import 'package:raha_life/core/notifications/reminder_models.dart';
import 'package:raha_life/features/medication/domain/medication_plan.dart';
import 'package:raha_life/features/medication/presentation/medication_controller.dart';

void main() {
  test('invalid clocks, unknown courses and broken end dates never become daily medication', () {
    final plan = const MedicationPlan(id:'A', name:'A', form:MedicationForm.tablet,
      dosage:'1', time:'09:00').toJson();
    for (final row in [
      {...plan, 'time':'24:00'}, {...plan, 'extraTimes':['10:99']},
      {...plan, 'courseType':'custom'}, {...plan, 'endDate':'invalid'},
      {...plan, 'courseType':'fixedDays'}, {...plan, 'everyDays':0},
    ]) {
      expect(() => MedicationPlan.fromJson(row), throwsFormatException);
    }
  });

  test('two daily slots, alternate days, inclusive end and editing preserve identity', () {
    final n = MedicationNotifier(persistenceEnabled: false);
    final start = DateTime(2026, 12, 31);
    final first = n.add(name: 'A', form: MedicationForm.tablet, dosage: '1', time: '09:00');
    final edited = n.add(previous:first, name:'A', form: MedicationForm.tablet, dosage:'1',
      time:'09:00', extraTimes:['21:00', '09:00'], everyDays:2,
      courseType:MedicationCourseType.fixedDays, courseDays:5, startDate:start);
    expect(edited.id, first.id);
    expect(n.state, hasLength(1));
    final saved = MedicationPlan.fromJson(edited.toJson());
    final slots = saved.scheduledTimes(start, start).toList();
    expect(slots, hasLength(6));
    expect(slots.last, DateTime(2027,1,4,21));
    expect(saved.scheduledTimes(DateTime(2027,1,1),start).first, DateTime(2027,1,2,9));
    final once = saved.copyWith(reminder:const ReminderPlan(enabled:true));
    expect(once.scheduledTimes(start, start), hasLength(2));
    expect(once.scheduledTimes(DateTime(2027,1,6), start).last.isBefore(DateTime(2027,1)), isTrue);
  });
}
