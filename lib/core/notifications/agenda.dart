import 'package:drift/drift.dart';
import '../../features/cycle/domain/cycle_mode.dart';
import '../../features/medication/domain/medication_dose.dart';
import '../../features/cycle/domain/cycle_forecast.dart';
import '../../features/people/domain/person.dart';
import '../../features/home/domain/linked_birthdays.dart';
import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../database/database_provider.dart';
import '../../features/home/domain/home_entry.dart';
import '../../features/medication/domain/medication_plan.dart';
import '../../features/cycle/domain/cycle_log.dart';
import 'reminder_models.dart';
import '../persistence/write_status.dart';

class AgendaItem {
  const AgendaItem(
    this.key,
    this.title,
    this.at,
    this.route,
    this.plan, {
    this.done = false,
    this.doseOutcome,
    this.recurringKey,
    this.type = 'affair',
    this.entityId,
    this.entityType,
  });
  final String key, title, route, type;
  final String? entityId, entityType, recurringKey;
  final DateTime at;
  final ReminderPlan plan;
  final bool done;
  final DoseOutcome? doseOutcome;
  bool get completed =>
      doseOutcome == null ? done : doseOutcome == DoseOutcome.taken;
}

final agendaProvider = StreamProvider<List<AgendaItem>>(
  (ref) =>
      (appDatabase.select(appDatabase.entityDocuments)..where(
            (r) =>
                r.deletedAt.isNull() &
                r.entityType.isIn([
                  'home_entry',
                  'person',
                  'medication_plan',
                  'medication_dose',
                  'entertainment',
                  'shopping_list',
                  'finance_transaction',
                  'rich_note',
                  'project',
                  'cycle_log',
                  'cycle_mode',
                ]),
          ))
          .watch()
          .map((rows) {
            final result = <AgendaItem>[], cycles = <CycleLog>[];
            var mode = const CycleContext();
            final now = DateTime.now();
            final day = DateTime(now.year, now.month, now.day);
            final people = <Person>[];
            final home = <HomeEntry>[];
            final doses = <String, MedicationDose>{};
            final snoozes = <String, List<MedicationDose>>{};
            const firstPass = {'medication_dose', 'person', 'home_entry'};
            for (final row in rows) {
              if (!firstPass.contains(row.entityType)) continue;
              try {
                final data = Map<String, Object?>.from(
                  jsonDecode(row.payloadJson) as Map,
                );
                if (data['archived'] == true) continue;
                if (row.entityType == 'medication_dose') {
                  final dose = MedicationDose.fromJson(data);
                  doses[dose.id] = dose;
                  if (dose.outcome == DoseOutcome.postponed &&
                      dose.remindAt != null) {
                    (snoozes[dose.planId] ??= []).add(dose);
                  }
                }
                if (row.entityType == 'person') {
                  people.add(Person.fromJson(data));
                }
                if (row.entityType == 'home_entry') {
                  home.add(HomeEntry.fromJson(data));
                }
              } catch (_) {
                WriteStatus.report(
                  'رکورد ناخوانا / Unreadable record (${row.entityType})',
                );
              }
            }
            for (final entry in withPeopleBirthdays(home, people)) {
              for (
                var i = entry.recurring ? -365 : 0;
                i < (entry.recurring ? 366 : 1);
                i++
              ) {
                final date = entry.recurring
                    ? DateTime(day.year, day.month, day.day + i)
                    : entry.dateTime;
                if (entry.recurring && !entry.occursOn(date)) continue;
                result.add(
                  AgendaItem(
                    'home:${entry.id}:${date.year}-${date.month}-${date.day}',
                    entry.title,
                    DateTime(
                      date.year,
                      date.month,
                      date.day,
                      entry.dateTime.hour,
                      entry.dateTime.minute,
                    ),
                    '/module/${entry.type.name}',
                    entry.reminder,
                    done: entry.completedOn(date),
                    type:
                        entry.type == HomeEntryType.affair &&
                            entry.subtype == 'call'
                        ? 'call'
                        : entry.type.name,
                    entityId: entry.id,
                    entityType: 'home_entry',
                  ),
                );
              }
            }
            for (final row in rows) {
              if (row.entityType == 'cycle_mode') {
                try {
                  mode = CycleContext.read(jsonDecode(row.payloadJson));
                } catch (_) {
                  mode = const CycleContext(mode: 5);
                }
                continue;
              }
              if (firstPass.contains(row.entityType)) continue;
              try {
                final data = Map<String, Object?>.from(
                  jsonDecode(row.payloadJson) as Map,
                );
                if (data['archived'] == true) {
                  continue;
                }
                if (row.entityType == 'cycle_log') {
                  cycles.add(CycleLog.fromJson(data));
                  continue;
                }
                if (row.entityType == 'entertainment') {
                  final at = DateTime.tryParse(
                    data['plannedAt']?.toString() ?? '',
                  );
                  if (at != null) {
                    result.add(
                      AgendaItem(
                        'entertainment:${row.id}',
                        data['title']?.toString() ?? '',
                        at.toLocal(),
                        '/entertainment',
                        ReminderPlan(enabled: data['remind'] == true),
                        done: data['status'] == 'done',
                        type: 'entertainment',
                      ),
                    );
                  }
                  continue;
                }
                if (row.entityType == 'medication_plan') {
                  final medicine = MedicationPlan.fromJson(data);
                  if (!medicine.active ||
                      medicine.courseType == MedicationCourseType.asNeeded) {
                    continue;
                  }
                  for (final dose
                      in snoozes[medicine.id] ?? const <MedicationDose>[]) {
                    result.add(
                      AgendaItem(
                        'dose-snooze:${dose.id}',
                        medicine.name,
                        dose.remindAt!.toLocal(),
                        '/medication',
                        ReminderPlan(
                          enabled: true,
                          kind: medicine.reminder.kind,
                        ),
                        type: 'medication',
                      ),
                    );
                  }
                  for (final date in medicine.scheduledTimes(
                    now,
                    row.createdAt,
                  )) {
                    final slot = '${date.hour}-${date.minute}';
                    result.add(
                      AgendaItem(
                        'medication:${row.id}:$slot:${date.year}-${date.month}-${date.day}',
                        medicine.name,
                        date,
                        '/medication',
                        medicine.reminder,
                        recurringKey:
                            medicine.courseType ==
                                    MedicationCourseType.continuous &&
                                medicine.calculatedEndDate == null &&
                                medicine.everyDays == 1 &&
                                medicine.reminder.repeat == ReminderRepeat.daily
                            ? 'medication:${row.id}:$slot'
                            : null,
                        doseOutcome:
                            doses[MedicationDose.occurrenceId(
                                  medicine.id,
                                  date,
                                )]
                                ?.outcome,
                        done: doses.containsKey(
                          MedicationDose.occurrenceId(medicine.id, date),
                        ),
                        type: 'medication',
                      ),
                    );
                  }
                } else {
                  final field = switch (row.entityType) {
                    'shopping_list' => 'scheduledAt',
                    'finance_transaction' => 'dueDate',
                    'rich_note' => 'scheduledAt',
                    'project' => 'dueDate',
                    _ => '',
                  };
                  final at = DateTime.tryParse(data[field]?.toString() ?? '');
                  if (at == null ||
                      data['paid'] == true ||
                      data['completed'] == true) {
                    continue;
                  }
                  final route = switch (row.entityType) {
                    'shopping_list' => '/shopping/${row.id}',
                    'finance_transaction' => '/finance',
                    'rich_note' => '/notes',
                    _ => '/projects/${row.id}',
                  };
                  result.add(
                    AgendaItem(
                      '${row.entityType}:${row.id}',
                      (data['title'] ??
                              data['note'] ??
                              data['billType'] ??
                              row.entityType)
                          .toString(),
                      at.toLocal(),
                      route,
                      ReminderPlan.fromJson(
                        data['reminder'] is Map
                            ? Map<String, Object?>.from(data['reminder'] as Map)
                            : null,
                      ),
                      type: row.entityType,
                    ),
                  );
                }
              } catch (_) {
                WriteStatus.report(
                  'رکورد ناخوانا / Unreadable record (${row.entityType})',
                );
              }
            }
            cycles.sort((a, b) => a.startDate.compareTo(b.startDate));
            final forecast = CycleForecast.fromLogs(mode.usable(cycles));
            if (forecast != null && forecast.hasEnoughHistory) {
              final last = cycles.last, predicted = forecast.start;
              if (last.conflictReminders) {
                final conflicts = result
                    .where(
                      (e) =>
                          !e.done &&
                          e.type != 'birthday' &&
                          e.type != 'medication' &&
                          forecast.overlaps(e.at),
                    )
                    .toList();
                for (final event in conflicts) {
                  result.add(
                    AgendaItem(
                      'cycle-conflict:${event.key}',
                      'مدیریت زندگی رها',
                      event.at,
                      '/cycle',
                      const ReminderPlan(enabled: true, minutesBefore: 1440),
                      type: 'cycle_conflict',
                    ),
                  );
                }
              }
              final parts = last.predictionReminderTime.split(':');
              result.add(
                AgendaItem(
                  'cycle:${last.id}',
                  'Raha Life',
                  DateTime(
                    predicted.year,
                    predicted.month,
                    predicted.day,
                    int.tryParse(parts.first) ?? 9,
                    parts.length > 1 ? int.tryParse(parts[1]) ?? 0 : 0,
                  ),
                  '/cycle',
                  last.predictionReminder,
                  type: 'cycle',
                ),
              );
            }
            result.sort((a, b) => a.at.compareTo(b.at));
            return result;
          }),
);
