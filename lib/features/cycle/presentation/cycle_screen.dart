import 'cycle_gate.dart';
import 'contexts.dart';
import '../../../core/widgets/calendar_date_picker.dart';
import '../../../core/security/device_gate.dart';
import 'day_journal.dart';
import '../../../core/widgets/retained_popup.dart';
import '../../../core/notifications/agenda.dart';
import '../domain/cycle_forecast.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/localization/locale_formatters.dart';
import '../../../core/notifications/reminder_models.dart';
import '../../../core/notifications/reminder_service.dart';
import '../../../core/widgets/reminder_editor.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../domain/cycle_log.dart';
import 'cycle_controller.dart';

class CycleScreen extends ConsumerWidget {
  const CycleScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final locale = Localizations.localeOf(context);
    final logs = ref.watch(cycleProvider);
    final hideSensitive = ref.watch(cyclePrivacyProvider);
    final fa = locale.languageCode == 'fa';
    final tracking = ref.watch(contextProvider);
    final mode = tracking.valueOrNull;
    final eligible = mode?.usable(logs) ?? <CycleLog>[];
    final forecast = CycleForecast.fromLogs(eligible);
    final conflicts =
        (ref.watch(agendaProvider).asData?.value ?? <AgendaItem>[])
            .where(
              (e) =>
                  !e.done &&
                  e.type != 'cycle' &&
                  e.type != 'cycle_conflict' &&
                  e.type != 'birthday' &&
                  e.type != 'medication' &&
                  (forecast?.hasEnoughHistory == true &&
                      forecast!.overlaps(e.at)),
            )
            .toList();
    final now = DateTime.now();
    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.cycle),
        actions: [
          if (DeviceGate.supported)
            ValueListenableBuilder(
              valueListenable: CycleGate.enabled,
              builder: (c, on, _) => IconButton(
                tooltip: fa ? 'قفل چرخه' : 'Cycle lock',
                onPressed: () => CycleGate.configure(context),
                icon: Icon(on ? Icons.lock_outline : Icons.lock_open),
              ),
            ),
          IconButton(
            tooltip: l10n.privacy,
            onPressed: () => _showPrivacy(context, ref, hideSensitive),
            icon: Icon(
              hideSensitive
                  ? Icons.visibility_off_rounded
                  : Icons.visibility_rounded,
            ),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 100),
        children: [
          DayJournal(
            logs: eligible,
            mode: mode?.mode ?? 5,
            configure: mode == null ? null : () => chooseContext(context, mode),
            private: hideSensitive,
            add: () => showCycleForm(context, ref),
            logOn: (day) => showCycleForm(context, ref, day: day),
          ),
          if (tracking.hasError)
            TextButton(
              onPressed: () => ref.invalidate(contextProvider),
              child: Text(
                fa ? 'بارگیری دوبارهٔ حالت پیگیری' : 'Reload tracking mode',
              ),
            ),
          if (!hideSensitive && forecast != null)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      forecast.hasEnoughHistory
                          ? (fa
                                ? 'برآورد بر پایهٔ سوابق شما'
                                : 'Estimate from your records')
                          : (fa
                                ? 'سابقه برای برآورد شخصی کافی نیست'
                                : 'Not enough history for a personal estimate'),
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 8),
                    if (forecast.hasEnoughHistory)
                      Text(
                        localizeDigits(
                          fa
                              ? 'فاصله: ${forecast.intervalDays} روز · مدت: ${forecast.durationDays} روز · تعداد فاصله‌های ثبت‌شده: ${forecast.samples}'
                              : 'Interval: ${forecast.intervalDays} days · Duration: ${forecast.durationDays} days · Samples: ${forecast.samples}',
                          locale,
                        ),
                      ),
                    Text(
                      fa
                          ? 'این تاریخ تقریبی است؛ هم‌زمانی برنامه‌ها به معنی تداخل پزشکی نیست.'
                          : 'Dates are approximate. Schedule overlap does not imply a medical interaction.',
                    ),
                    if (forecast.hasEnoughHistory &&
                        forecast.start.isBefore(
                          DateTime(now.year, now.month, now.day),
                        ))
                      Text(
                        fa
                            ? 'تاریخ برآورد گذشته است؛ برای برآورد تازه، سابقه را به‌روز کنید.'
                            : 'Estimate is in the past. Update records for a new forecast.',
                      ),
                  ],
                ),
              ),
            ),
          if (!hideSensitive && conflicts.isNotEmpty)
            Card(
              child: Column(
                children: [
                  ListTile(
                    leading: const Icon(Icons.event_busy_outlined),
                    title: Text(
                      fa ? 'هم‌زمانی با برنامه‌ها' : 'Schedule overlaps',
                    ),
                    subtitle: Text(
                      hideSensitive
                          ? (fa
                                ? 'برای دیدن جزئیات، نمایش اطلاعات خصوصی را فعال کنید.'
                                : 'Reveal private details to view overlaps.')
                          : localizeDigits('${conflicts.length}', locale),
                    ),
                  ),
                  if (!hideSensitive)
                    for (final event in conflicts)
                      ListTile(
                        title: Text(event.title),
                        subtitle: Text(compactDualDate(event.at, locale)),
                        onTap: () => context.push(event.route),
                      ),
                ],
              ),
            ),
          if (hideSensitive)
            const SizedBox.shrink()
          else if (logs.isEmpty)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  children: [
                    const Icon(Icons.calendar_month_rounded, size: 46),
                    const SizedBox(height: 10),
                    Text(l10n.noCycleRecords),
                  ],
                ),
              ),
            )
          else ...[
            Text(
              l10n.cycleInsights,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            for (final log in logs)
              Card(
                child: ListTile(
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 8,
                  ),
                  leading: CircleAvatar(
                    backgroundColor: const Color(
                      0xFFE11D48,
                    ).withValues(alpha: 0.12),
                    child: const Icon(
                      Icons.water_drop_rounded,
                      color: Color(0xFFE11D48),
                    ),
                  ),
                  onTap: () => showCycleForm(context, ref, log: log),
                  title: Text(compactDualDate(log.startDate, locale)),
                  subtitle: hideSensitive
                      ? Text(
                          l10n.cyclePrivateHint,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        )
                      : Text(
                          [
                            _flowLabel(l10n, log.flow),
                            '${l10n.painLevel}: ${localizeDigits(log.painLevel.toString(), locale)}',
                            _moodLabel(l10n, log.mood),
                            if (log.symptoms.isNotEmpty)
                              log.symptoms.join('، '),
                          ].join(' • '),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                  trailing: IconButton(
                    tooltip: l10n.delete,
                    onPressed: () async {
                      final yes = await showDialog<bool>(
                        context: context,
                        builder: (c) => AlertDialog(
                          title: Text(
                            fa ? 'این دوره حذف شود؟' : 'Delete this period?',
                          ),
                          content: Text(compactDualDate(log.startDate, locale)),
                          actions: [
                            TextButton(
                              onPressed: () => Navigator.pop(c),
                              child: Text(fa ? 'لغو' : 'Cancel'),
                            ),
                            FilledButton(
                              onPressed: () => Navigator.pop(c, true),
                              child: Text(l10n.delete),
                            ),
                          ],
                        ),
                      );
                      if (yes == true && context.mounted) {
                        ref.read(cycleProvider.notifier).delete(log.id);
                      }
                    },
                    icon: const Icon(Icons.delete_outline_rounded),
                  ),
                ),
              ),
          ],
          const SizedBox(height: 14),
          Card(
            child: ListTile(
              contentPadding: const EdgeInsets.all(16),
              leading: const Icon(Icons.lock_outline_rounded),
              title: Text(l10n.privacy),
              subtitle: Text(l10n.cyclePrivateHint),
              trailing: Switch.adaptive(
                value: hideSensitive,
                onChanged: (value) => ref
                    .read(cyclePrivacyProvider.notifier)
                    .setHideSensitive(value),
              ),
            ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.small(
        onPressed: () => showCycleForm(context, ref),
        child: const Icon(Icons.add_rounded),
      ),
    );
  }
}

Future<void> _showPrivacy(
  BuildContext context,
  WidgetRef ref,
  bool current,
) async {
  final l10n = AppLocalizations.of(context);
  await showRetainedBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (_) => Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(l10n.privacy, style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 12),
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            title: Text(l10n.hideSensitiveWidgetData),
            subtitle: Text(l10n.cyclePrivateHint),
            value: current,
            onChanged: (value) {
              ref.read(cyclePrivacyProvider.notifier).setHideSensitive(value);
              Navigator.pop(context);
            },
          ),
        ],
      ),
    ),
  );
}

String _flowLabel(AppLocalizations l10n, FlowIntensity flow) => switch (flow) {
  FlowIntensity.light => l10n.flowLight,
  FlowIntensity.medium => l10n.flowMedium,
  FlowIntensity.heavy => l10n.flowHeavy,
};

String _moodLabel(AppLocalizations l10n, CycleMood mood) => switch (mood) {
  CycleMood.calm => l10n.moodCalm,
  CycleMood.sensitive => l10n.moodSensitive,
  CycleMood.low => l10n.moodLow,
  CycleMood.energetic => l10n.moodEnergetic,
  CycleMood.irritable => l10n.moodIrritable,
  CycleMood.other => l10n.other,
};

Future<void> showCycleForm(
  BuildContext context,
  WidgetRef ref, {
  CycleLog? log,
  DateTime? day,
}) async {
  final l10n = AppLocalizations.of(context);
  final tracking = ref.read(contextProvider).valueOrNull;
  final predicts = tracking?.mode == 0;
  var start = log?.startDate ?? day ?? DateTime.now();
  DateTime? end = log?.endDate;
  var flow = log?.flow ?? FlowIntensity.medium;
  var pain = log?.painLevel.toDouble() ?? 0.0;
  var mood = log?.mood ?? CycleMood.calm;
  var reminder = log?.predictionReminder ?? const ReminderPlan();
  var conflictReminders = log?.conflictReminders ?? false;
  final parts = (log?.predictionReminderTime ?? '09:00').split(':');
  var reminderTime = TimeOfDay(
    hour: int.tryParse(parts.first) ?? 9,
    minute: int.tryParse(parts.last) ?? 0,
  );
  final notes = TextEditingController(text: log?.notes ?? '');
  final selectedSymptoms = <String>{...?log?.symptoms};
  final symptomChoices = Localizations.localeOf(context).languageCode == 'fa'
      ? const ['سردرد', 'نفخ', 'خستگی', 'حساسیت سینه', 'کمردرد', 'تهوع']
      : const [
          'Headache',
          'Bloating',
          'Fatigue',
          'Breast tenderness',
          'Back pain',
          'Nausea',
        ];

  await showRetainedBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (sheetContext) => StatefulBuilder(
      builder: (context, setState) {
        final locale = Localizations.localeOf(context);
        return Padding(
          padding: EdgeInsets.fromLTRB(
            20,
            0,
            20,
            24 + MediaQuery.viewInsetsOf(context).bottom,
          ),
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  l10n.addCycleRecord,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () async {
                          final value = await showCalendarDatePicker(
                            context,
                            calendar: locale.languageCode == 'fa'
                                ? 'jalali'
                                : 'gregorian',
                            firstDate: DateTime(1900),
                            lastDate: DateTime.now(),
                            initialDate: start,
                          );
                          if (value != null) setState(() => start = value);
                        },
                        icon: const Icon(Icons.play_arrow_rounded),
                        label: Text(
                          '${l10n.startDate}: ${compactDualDate(start, locale)}',
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () async {
                          final value = await showCalendarDatePicker(
                            context,
                            calendar: locale.languageCode == 'fa'
                                ? 'jalali'
                                : 'gregorian',
                            firstDate: start,
                            lastDate: DateTime.now(),
                            initialDate: end ?? start,
                          );
                          if (value != null) setState(() => end = value);
                        },
                        icon: const Icon(Icons.stop_rounded),
                        label: Text(
                          end == null
                              ? l10n.endDateOptional
                              : compactDualDate(end!, locale),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<FlowIntensity>(
                  initialValue: flow,
                  decoration: InputDecoration(labelText: l10n.flowIntensity),
                  items: FlowIntensity.values
                      .map(
                        (value) => DropdownMenuItem(
                          value: value,
                          child: Text(_flowLabel(l10n, value)),
                        ),
                      )
                      .toList(),
                  onChanged: (value) {
                    if (value != null) setState(() => flow = value);
                  },
                ),
                const SizedBox(height: 12),
                Text(
                  '${l10n.painLevel}: ${localizeDigits(pain.round().toString(), locale)}',
                ),
                Slider(
                  value: pain,
                  max: 10,
                  divisions: 10,
                  onChanged: (value) => setState(() => pain = value),
                ),
                DropdownButtonFormField<CycleMood>(
                  initialValue: mood,
                  decoration: InputDecoration(labelText: l10n.mood),
                  items: CycleMood.values
                      .map(
                        (value) => DropdownMenuItem(
                          value: value,
                          child: Text(_moodLabel(l10n, value)),
                        ),
                      )
                      .toList(),
                  onChanged: (value) {
                    if (value != null) setState(() => mood = value);
                  },
                ),
                const SizedBox(height: 12),
                Text(
                  l10n.symptoms,
                  style: Theme.of(context).textTheme.labelLarge,
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final symptom in symptomChoices)
                      FilterChip(
                        selected: selectedSymptoms.contains(symptom),
                        label: Text(symptom),
                        onSelected: (selected) => setState(() {
                          if (selected) {
                            selectedSymptoms.add(symptom);
                          } else {
                            selectedSymptoms.remove(symptom);
                          }
                        }),
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: notes,
                  minLines: 2,
                  maxLines: 4,
                  decoration: InputDecoration(labelText: l10n.notes),
                ),
                const SizedBox(height: 14),
                if (predicts) ...[
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      locale.languageCode == 'fa'
                          ? 'یادآوری خصوصیِ هم‌زمانی برنامه‌ها'
                          : 'Private overlap reminders',
                    ),
                    subtitle: Text(
                      locale.languageCode == 'fa'
                          ? 'یک روز قبل؛ عنوان اعلان بدون جزئیات چرخه است.'
                          : 'One day before, with a discreet notification title.',
                    ),
                    value: conflictReminders,
                    onChanged: (v) => setState(() => conflictReminders = v),
                  ),
                  ReminderEditor(
                    plan: reminder,
                    allowedBeforeMinutes: const [0, 1440, 2880, 4320, 10080],
                    repeatOptions: const [ReminderRepeat.none],
                    onChanged: (value) => setState(() => reminder = value),
                  ),
                  if (reminder.enabled) ...[
                    const SizedBox(height: 10),
                    OutlinedButton.icon(
                      onPressed: () async {
                        final selected = await showTimePicker(
                          context: context,
                          initialTime: reminderTime,
                        );
                        if (selected != null) {
                          setState(() => reminderTime = selected);
                        }
                      },
                      icon: const Icon(Icons.schedule_rounded),
                      label: Text(
                        localizeDigits(reminderTime.format(context), locale),
                      ),
                    ),
                  ],
                ],
                const SizedBox(height: 18),
                FilledButton(
                  onPressed: () async {
                    if (end != null && calendarDays(end!, start) < 0) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            locale.languageCode == 'fa'
                                ? 'پایان نباید قبل از شروع باشد.'
                                : 'End cannot precede start.',
                          ),
                        ),
                      );
                      return;
                    }
                    if (ref
                        .read(cycleProvider)
                        .any(
                          (e) =>
                              e.id != log?.id &&
                              DateUtils.isSameDay(e.startDate, start),
                        )) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            locale.languageCode == 'fa'
                                ? 'دوره‌ای با این تاریخ شروع ثبت شده است.'
                                : 'A period already starts on this date.',
                          ),
                        ),
                      );
                      return;
                    }
                    final timeText =
                        '${reminderTime.hour.toString().padLeft(2, '0')}:${reminderTime.minute.toString().padLeft(2, '0')}';
                    ref
                        .read(cycleProvider.notifier)
                        .add(
                          id: log?.id,
                          conflictReminders: conflictReminders,
                          startDate: start,
                          endDate: end,
                          flow: flow,
                          painLevel: pain.round(),
                          mood: mood,
                          notes: notes.text,
                          symptoms: selectedSymptoms.toList(growable: false),
                          predictionReminder: reminder,
                          predictionReminderTime: timeText,
                        );
                    final forecast = CycleForecast.fromLogs(
                      ref.read(cycleProvider),
                    );
                    if (predicts &&
                        (reminder.enabled || conflictReminders) &&
                        forecast?.hasEnoughHistory == true) {
                      await ReminderService.instance.requestPermissions();
                      // Persisted data is reconciled by ReminderCoordinator.
                    }
                    if (sheetContext.mounted) Navigator.pop(sheetContext);
                  },
                  child: Text(l10n.save),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
  notes.dispose();
}
