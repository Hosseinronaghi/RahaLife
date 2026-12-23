import 'dart:convert';
import 'package:drift/drift.dart' hide Column;
import '../../../core/database/database_provider.dart';
import '../domain/medication_dose.dart';
import '../../../core/persistence/write_status.dart';

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../../core/notifications/reminder_models.dart';
import '../../../core/notifications/reminder_service.dart';
import '../../../core/persistence/drift_entity_repository.dart';
import '../domain/medication_plan.dart';

class MedicationNotifier extends StateNotifier<List<MedicationPlan>> {
  MedicationNotifier({
    this.persistenceEnabled = true,
    DriftEntityRepository? repository,
  }) : _repository = repository ?? DriftEntityRepository(),
       super(const []) {
    if (persistenceEnabled) {
      _ready = WriteStatus.load(_load);
    }
  }

  static const _entityType = 'medication_plan';
  static const _uuid = Uuid();
  Future<void> _ready = Future<void>.value();
  final bool persistenceEnabled;
  final DriftEntityRepository _repository;

  bool _loadFailed = false;

  Future<void> _load() async {
    try {
      await _repository.migrateLegacyList(
        migrationKey: 'v0.7.medications.v1',
        entityType: _entityType,
        preferenceKeys: const ['medications.v1'],
      );
      state = await _repository.loadTyped(_entityType, MedicationPlan.fromJson);
    } catch (error) {
      _loadFailed = true;
      WriteStatus.report(error);
    }
  }

  Future<void> _persist() async {
    if (!persistenceEnabled) return;
    await _ready;
    if (_loadFailed || _repository.incomplete) {
      throw StateError('بارگذاری ناقص است. / Reload before editing.');
    }
    await _repository.replaceAll(
      _entityType,
      state.map((item) => item.toJson()),
    );
  }

  MedicationPlan add({
    required String name,
    required MedicationForm form,
    required String dosage,
    required String time,
    MedicationPlan? previous,
    List<String> extraTimes = const [],
    int everyDays = 1,
    double? unitsPerDose,
    String? genericName,
    String? brandName,
    String? therapeuticGroup,
    String? commonUse,
    String? reasonForUse,
    MedicationCourseType courseType = MedicationCourseType.continuous,
    DateTime? startDate,
    DateTime? endDate,
    int? courseDays,
    String? instructions,
    double? stock,
    ReminderPlan reminder = const ReminderPlan(
      enabled: true,
      repeat: ReminderRepeat.daily,
    ),
  }) {
    if (previous != null && !state.contains(previous)) {
      throw StateError('Medication changed; reload before editing');
    }
    final plan = MedicationPlan(
      id: previous?.id ?? _uuid.v4(),
      active: previous?.active ?? true,
      extraTimes: extraTimes,
      everyDays: everyDays,
      unitsPerDose: unitsPerDose,
      name: name.trim(),
      form: form,
      dosage: dosage.trim(),
      time: time,
      genericName: genericName?.trim(),
      brandName: brandName?.trim(),
      therapeuticGroup: therapeuticGroup?.trim(),
      commonUse: commonUse?.trim(),
      reasonForUse: reasonForUse?.trim(),
      courseType: courseType,
      startDate: startDate,
      endDate: endDate,
      courseDays: courseDays,
      instructions: instructions?.trim(),
      stock: stock,
      reminder: reminder,
    );
    state = [for (final item in state) if (item.id != plan.id) item, plan];
    WriteStatus.track(_persist(), retry: _persist);
    return plan;
  }

  MedicationPlan? toggleActive(String id) {
    MedicationPlan? updated;
    state = [
      for (final item in state)
        if (item.id == id)
          updated = item.copyWith(active: !item.active)
        else
          item,
    ];
    WriteStatus.track(_persist(), retry: _persist);
    if (persistenceEnabled && updated != null && !updated.active) {
      unawaited(ReminderService.instance.cancel('medication:$id'));
    }
    return updated;
  }

  void delete(String id) {
    state = state.where((item) => item.id != id).toList();
    if (persistenceEnabled) {
      unawaited(ReminderService.instance.cancel('medication:$id'));
    }
    WriteStatus.track(_persist(), retry: _persist);
  }
}

final medicationProvider =
    StateNotifierProvider<MedicationNotifier, List<MedicationPlan>>(
      (ref) => MedicationNotifier(),
    );

// A corrected or duplicated occurrence is counted only once, without
// parsing any medication instructions or inferring dosage from free text.
final inventoryProvider = StreamProvider<Map<String, double>>((ref) =>
  (appDatabase.select(appDatabase.entityDocuments)
    ..where((r) => r.entityType.equals('medication_dose') & r.deletedAt.isNull()))
  .watch().map((rows) {
    final used = <String, double>{};
    for (final row in rows) {
      final raw = jsonDecode(row.payloadJson) as Map<String, dynamic>;
      if (raw['archived'] == true || raw['usedUnits'] == null) continue;
      final dose = MedicationDose.fromJson(raw);
      if (dose.outcome == DoseOutcome.taken) {
        used[dose.planId] = (used[dose.planId] ?? 0) + (raw['usedUnits'] as num).toDouble();
      }
    }
    return used;
  }));
