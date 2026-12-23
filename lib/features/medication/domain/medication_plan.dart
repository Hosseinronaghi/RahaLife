import '../../../core/native/core.dart';
import '../../../core/notifications/reminder_models.dart';

enum MedicationForm {
  tablet,
  capsule,
  syrup,
  drops,
  injection,
  cream,
  inhaler,
  other,
}

enum MedicationCourseType { continuous, fixedDate, fixedDays, asNeeded }

class MedicationPlan {
  const MedicationPlan({
    required this.id,
    required this.name,
    required this.form,
    required this.dosage,
    required this.time,
    this.extraTimes = const [],
    this.everyDays = 1,
    this.unitsPerDose,
    this.genericName,
    this.brandName,
    this.therapeuticGroup,
    this.commonUse,
    this.reasonForUse,
    this.courseType = MedicationCourseType.continuous,
    this.startDate,
    this.endDate,
    this.courseDays,
    this.instructions,
    this.stock,
    this.active = true,
    this.reminder = const ReminderPlan(
      enabled: true,
      repeat: ReminderRepeat.daily,
    ),
  });

  factory MedicationPlan.fromJson(Map<String, Object?> json) {
    final plan = MedicationPlan(
    id: json['id']! as String,
    name: json['name']! as String,
    form: MedicationForm.values.firstWhere(
      (value) => value.name == json['form'],
      orElse: () => MedicationForm.tablet,
    ),
    dosage: json['dosage']! as String,
    time: json['time']! as String,
    extraTimes: (json['extraTimes'] as List? ?? const []).cast<String>().toList(),
    everyDays: json['everyDays'] as int? ?? 1,
    unitsPerDose: (json['unitsPerDose'] as num?)?.toDouble(),
    genericName: json['genericName'] as String?,
    brandName: json['brandName'] as String?,
    therapeuticGroup: json['therapeuticGroup'] as String?,
    commonUse: json['commonUse'] as String?,
    reasonForUse: json['reasonForUse'] as String?,
    courseType: MedicationCourseType.values.firstWhere(
      (value) => value.name == json['courseType'],
      orElse: () => MedicationCourseType.continuous,
    ),
    startDate: json['startDate'] == null
        ? null
        : DateTime.tryParse(json['startDate']! as String),
    endDate: json['endDate'] == null
        ? null
        : DateTime.tryParse(json['endDate']! as String),
    courseDays: (json['courseDays'] as num?)?.toInt(),
    instructions: json['instructions'] as String?,
    stock: (json['stock'] as num?)?.toDouble(),
    active: json['active'] as bool? ?? true,
    reminder: ReminderPlan.fromJson(
      json['reminder'] is Map
          ? Map<String, Object?>.from(json['reminder']! as Map)
          : null,
    ),
  );
    if (plan.id.trim().isEmpty || plan.name.trim().isEmpty ||
        (json['form'] != null && json['form'] != plan.form.name) ||
        (json['courseType'] != null && json['courseType'] != plan.courseType.name) ||
        (json['startDate'] != null && plan.startDate == null) ||
        (json['endDate'] != null && plan.endDate == null) ||
        (plan.courseType == MedicationCourseType.fixedDate && plan.endDate == null) ||
        (plan.courseType == MedicationCourseType.fixedDays &&
            (plan.startDate == null || (plan.courseDays ?? 0) < 1 || plan.courseDays! > 36500)) ||
        plan.everyDays < 1 || plan.everyDays > 365 ||
        (plan.unitsPerDose != null && (!plan.unitsPerDose!.isFinite || plan.unitsPerDose! <= 0)) ||
        [plan.time, ...plan.extraTimes].any((t) => !RegExp(r'^([01]?[0-9]|2[0-3]):[0-5][0-9]$').hasMatch(t))) {
      throw const FormatException('Invalid medication plan');
    }
    return plan;
  }

  final String id;
  final String name;
  final String? genericName;
  final String? brandName;
  final MedicationForm form;
  final String dosage;
  final String time;
  final List<String> extraTimes;
  final int everyDays;
  final double? unitsPerDose;
  List<String> get times => {
    for (final t in [time, ...extraTimes]) t.padLeft(5, '0'),
  }.toList()..sort();

  Iterable<DateTime> scheduledTimes(DateTime now, DateTime created) sync* {
    if (!active || courseType == MedicationCourseType.asNeeded) return;
    if (everyDays < 1 || everyDays > 365) throw const FormatException('Invalid interval');
    final anchor = startDate ?? created.toLocal();
    final once = reminder.repeat == ReminderRepeat.none;
    final start = DateTime.utc(anchor.year, anchor.month, anchor.day);
    final today = DateTime.utc(now.year, now.month, now.day);
    final first = once || start.isAfter(today) ? start : today;
    for (var i = 0; i < (once ? 1 : 31); i++) {
      final day = first.add(Duration(days: i));
      final elapsed = day.difference(start).inDays;
      final due = evaluate(3, elapsed, everyDays);
      if (due == null ? elapsed % everyDays != 0 : due == 0) continue;
      for (final value in times) {
        final parts = value.split(':');
        if (parts.length != 2) throw const FormatException('Invalid time');
        final h = int.parse(parts.first), m = int.parse(parts.last);
        if (h < 0 || h > 23 || m < 0 || m > 59) throw const FormatException('Invalid time');
        final date = DateTime(day.year, day.month, day.day, h, m);
        if (isCourseFinished(date)) return;
        yield date;
      }
    }
  }
  final String? therapeuticGroup;
  final String? commonUse;
  final String? reasonForUse;
  final MedicationCourseType courseType;
  final DateTime? startDate;
  final DateTime? endDate;
  final int? courseDays;
  final String? instructions;
  final double? stock;
  final bool active;
  final ReminderPlan reminder;

  DateTime? get calculatedEndDate {
    if (endDate != null) return endDate;
    if (courseType == MedicationCourseType.fixedDays &&
        startDate != null &&
        courseDays != null) {
      return DateTime(startDate!.year, startDate!.month,
          startDate!.day + (courseDays! > 0 ? courseDays! - 1 : 0));
    }
    return null;
  }

  bool isCourseFinished([DateTime? now]) {
    final end = calculatedEndDate;
    if (end == null) return false;
    final current = now ?? DateTime.now();
    return current.isAfter(DateTime(end.year, end.month, end.day, 23, 59, 59));
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'genericName': genericName,
    'brandName': brandName,
    'form': form.name,
    'dosage': dosage,
    'time': time,
    if (extraTimes.isNotEmpty) 'extraTimes': extraTimes,
    if (everyDays != 1) 'everyDays': everyDays,
    if (unitsPerDose != null) 'unitsPerDose': unitsPerDose,
    'therapeuticGroup': therapeuticGroup,
    'commonUse': commonUse,
    'reasonForUse': reasonForUse,
    'courseType': courseType.name,
    'startDate': startDate?.toIso8601String(),
    'endDate': endDate?.toIso8601String(),
    'courseDays': courseDays,
    'instructions': instructions,
    'stock': stock,
    'active': active,
    'reminder': reminder.toJson(),
  };

  MedicationPlan copyWith({
    bool? active,
    double? stock,
    ReminderPlan? reminder,
  }) => MedicationPlan(
    id: id,
    name: name,
    genericName: genericName,
    brandName: brandName,
    form: form,
    dosage: dosage,
    time: time,
    everyDays: everyDays,
    extraTimes: extraTimes,
    unitsPerDose: unitsPerDose,
    therapeuticGroup: therapeuticGroup,
    commonUse: commonUse,
    reasonForUse: reasonForUse,
    courseType: courseType,
    startDate: startDate,
    endDate: endDate,
    courseDays: courseDays,
    instructions: instructions,
    stock: stock ?? this.stock,
    active: active ?? this.active,
    reminder: reminder ?? this.reminder,
  );

  DateTime nextDoseDateTime([DateTime? now]) {
    final current = now ?? DateTime.now();
    final parts = time.split(':');
    final hour = int.tryParse(parts.first) ?? 0;
    final minute = parts.length > 1 ? int.tryParse(parts[1]) ?? 0 : 0;
    var result = DateTime(
      current.year,
      current.month,
      current.day,
      hour,
      minute,
    );
    if (!result.isAfter(current)) {
      result = DateTime(
        result.year,
        result.month,
        result.day + 1,
        hour,
        minute,
      );
    }
    if (startDate != null && result.isBefore(startDate!)) {
      result = DateTime(
        startDate!.year,
        startDate!.month,
        startDate!.day,
        hour,
        minute,
      );
    }
    return result;
  }
}
