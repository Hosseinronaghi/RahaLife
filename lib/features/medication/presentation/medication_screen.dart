import '../../../core/widgets/module_band.dart';
import 'medication_history_screen.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/localization/locale_formatters.dart';
import '../../../core/notifications/reminder_models.dart';
import '../../../core/notifications/reminder_service.dart';
import '../../../core/widgets/reminder_editor.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../domain/medication_catalog.dart';
import '../domain/medication_plan.dart';
import 'medication_controller.dart';

class MedicationScreen extends ConsumerStatefulWidget {
  const MedicationScreen({super.key});

  @override
  ConsumerState<MedicationScreen> createState() => _MedicationScreenState();
}

class _MedicationScreenState extends ConsumerState<MedicationScreen> {
  bool filtered = false;
  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final locale = Localizations.localeOf(context);
    final allItems = ref.watch(medicationProvider);
    final inventory = allItems.any((p) => p.stock != null)
        ? ref.watch(inventoryProvider).valueOrNull : null;
    final matching = allItems
        .where((item) => !item.isCourseFinished())
        .toList(growable: false);
    final plans = filtered ? matching : allItems;
    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.medication),
        actions: [
          IconButton(
            tooltip: locale.languageCode == 'fa' ? 'وضعیت یادآوری' : 'Reminder status',
            icon: const Icon(Icons.notifications_active_outlined),
            onPressed: () async {
              final service = ReminderService.instance;
              final fa = locale.languageCode == 'fa';
              final gap = service.firstUnscheduledDose.value;
              await showDialog<void>(
                context: context,
                builder: (c) => AlertDialog(
                  title: Text(fa ? 'وضعیت یادآوری' : 'Reminder status'),
                  content: Text([
                    ?service.lastError.value,
                    if (gap != null) fa ? 'اولین نوبت خارج از ظرفیت $gap' : 'First dose outside capacity $gap',
                    if (gap == null) fa ? 'وضعیت را با اعلان آزمایشی بررسی کنید.' : 'Use a test notification to verify delivery.',
                  ].join('\n')),
                  actions: [
                    TextButton(onPressed: () async {
                      if (await service.requestPermissions()) {
                        await service.showTest(title: 'Raha Life', body: fa ? 'آزمون یادآوری' : 'Reminder test');
                      }
                      if (c.mounted) Navigator.pop(c);
                    }, child: Text(fa ? 'بررسی مجوز و آزمون' : 'Permissions and test')),
                  ],
                ),
              );
            },
          ),
          IconButton(
            tooltip: locale.languageCode == 'fa'
                ? 'ویرایش و بازیابی'
                : 'Edit / Restore',
            icon: const Icon(Icons.edit_note),
            onPressed: () => context.push('/records'),
          ),
          IconButton(
            tooltip: l10n.medicationCatalog,
            onPressed: () => _showCatalog(
              context,
              onSelected: (item) =>
                  showMedicationForm(context, ref, catalogItem: item),
            ),
            icon: const Icon(Icons.manage_search_rounded),
          ),
        ],
      ),
      body: Column(
        children: [
          if (allItems.any((p) => p.active && p.reminder.enabled))
            ListenableBuilder(
              listenable: Listenable.merge([
                ReminderService.instance.lastError,
                ReminderService.instance.firstUnscheduledDose,
              ]),
              builder: (context, _) {
                final service = ReminderService.instance;
                final gap = service.firstUnscheduledDose.value;
                final message = service.lastError.value;
                if (gap == null && message == null) return const SizedBox.shrink();
                final fa = locale.languageCode == 'fa';
                return Semantics(liveRegion: true, child: Container(
                  width: double.infinity,
                  color: Theme.of(context).colorScheme.errorContainer,
                  padding: const EdgeInsets.all(12),
                  child: Text([
                    if (message != null)
                      fa ? 'هشدارها را از «وضعیت یادآوری» بررسی کنید.' : 'Review your reminder status.',
                    if (gap != null)
                      fa ? 'پیش از ${compactDualDate(gap, locale)} برنامه را دوباره باز کنید.'
                         : 'Reopen before ${compactDualDate(gap, locale)} to refill reminders.',
                  ].join('\n'), style: TextStyle(color: Theme.of(context).colorScheme.onErrorContainer)),
                ));
              },
            ),
          ModuleBand(
            Area.medication,
            matching.length,
            filtered ? 'دوره‌های تمام‌نشده · نمایش همه' : 'دوره‌های تمام‌نشده',
            filtered ? 'Unfinished courses · Show all' : 'Unfinished courses',
            active: filtered,
            action: () => setState(() => filtered = !filtered),
          ),
          Expanded(
            child: filtered && matching.isEmpty
                ? Center(
                    child: TextButton(
                      onPressed: () => setState(() => filtered = false),
                      child: Text(
                        Localizations.localeOf(context).languageCode == 'fa'
                            ? 'موردی پیدا نشد · نمایش همه'
                            : 'No matches · Show all',
                      ),
                    ),
                  )
                : plans.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(28),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 96,
                            height: 96,
                            decoration: BoxDecoration(
                              color: Area.medication
                                  .ink(context)
                                  .withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(30),
                            ),
                            child: Icon(
                              Icons.medication_liquid_rounded,
                              size: 48,
                              color: Area.medication.ink(context),
                            ),
                          ),
                          const SizedBox(height: 18),
                          Text(l10n.noMedications),
                          const SizedBox(height: 8),
                          Text(
                            l10n.recordingOnly,
                            textAlign: TextAlign.center,
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                          const SizedBox(height: 18),
                          FilledButton.icon(
                            onPressed: () => showMedicationForm(context, ref),
                            icon: const Icon(Icons.add_rounded),
                            label: Text(l10n.addMedicine),
                          ),
                        ],
                      ),
                    ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 100),
                    itemCount: plans.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 10),
                    itemBuilder: (context, index) {
                      final plan = plans[index];
                      final finished = plan.isCourseFinished();
                      return Card(
                        clipBehavior: Clip.antiAlias,
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Row(
                                children: [
                                  Container(
                                    width: 50,
                                    height: 50,
                                    decoration: BoxDecoration(
                                      color: Area.medication
                                          .ink(context)
                                          .withValues(alpha: 0.12),
                                      borderRadius: BorderRadius.circular(17),
                                    ),
                                    child: Icon(
                                      Icons.medication_rounded,
                                      color: Area.medication.ink(context),
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          plan.name,
                                          style: Theme.of(
                                            context,
                                          ).textTheme.titleMedium,
                                        ),
                                        Text(
                                          '${_formLabel(l10n, plan.form)} • ${plan.dosage}',
                                        ),
                                        if (plan.therapeuticGroup?.isNotEmpty ??
                                            false)
                                          Text(
                                            plan.therapeuticGroup!,
                                            style: Theme.of(
                                              context,
                                            ).textTheme.bodySmall,
                                          ),
                                      ],
                                    ),
                                  ),
                                  Switch(
                                    value: plan.active && !finished,
                                    onChanged: finished
                                        ? null
                                        : (_) async {
                                            final updated = ref
                                                .read(
                                                  medicationProvider.notifier,
                                                )
                                                .toggleActive(plan.id);
                                            if (updated != null &&
                                                updated.active) {
                                              await _scheduleMedication(
                                                updated,
                                                l10n,
                                              );
                                            }
                                          },
                                  ),
                                ],
                              ),
                              const SizedBox(height: 12),
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: [
                                  Chip(
                                    avatar: const Icon(
                                      Icons.schedule_rounded,
                                      size: 18,
                                    ),
                                    label: Text(
                                      localizeDigits(plan.times.join(' · '), locale),
                                    ),
                                  ),
                                  Chip(
                                    avatar: const Icon(
                                      Icons.timelapse_rounded,
                                      size: 18,
                                    ),
                                    label: Text(
                                      _courseLabel(l10n, plan, locale),
                                    ),
                                  ),
                                  if (plan.stock != null)
                                    Chip(
                                      avatar: const Icon(
                                        Icons.inventory_2_outlined,
                                        size: 18,
                                      ),
                                      label: Text(
                                        inventory == null ? '…' :
                                            '${l10n.stock}: ${localizeDigits((plan.stock! - (inventory[plan.id] ?? 0)).clamp(0, double.infinity).toStringAsFixed(2), locale)}',
                                      ),
                                    ),
                                  if (finished)
                                    Chip(
                                      avatar: const Icon(
                                        Icons.flag_circle_rounded,
                                        size: 18,
                                      ),
                                      label: Text(l10n.medicationFinished),
                                    ),
                                ],
                              ),
                              if (plan.reasonForUse?.isNotEmpty ?? false) ...[
                                const SizedBox(height: 10),
                                Text(
                                  '${l10n.reasonForUse}: ${plan.reasonForUse}',
                                ),
                              ],
                              if (plan.instructions?.isNotEmpty ?? false) ...[
                                const SizedBox(height: 6),
                                Text(
                                  plan.instructions!,
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                              ],
                              const SizedBox(height: 12),
                              Row(
                                children: [
                                  Expanded(
                                    child: FilledButton.tonalIcon(
                                      onPressed: () =>
                                          Navigator.of(context).push(
                                            MaterialPageRoute<void>(
                                              builder: (_) =>
                                                  MedicationHistoryScreen(
                                                    plan: plan,
                                                  ),
                                            ),
                                          ),
                                      icon: const Icon(Icons.check_rounded),
                                      label: Text(
                                        locale.languageCode == 'fa'
                                            ? 'ثبت و سابقه مصرف'
                                            : 'Record / dose history',
                                      ),
                                    ),
                                  ),
                                  IconButton(
                                    tooltip: locale.languageCode == 'fa' ? 'ویرایش برنامه' : 'Edit schedule',
                                    onPressed: () => showMedicationForm(context, ref, existing: plan),
                                    icon: const Icon(Icons.edit_outlined),
                                  ),
                                  IconButton(
                                    tooltip: l10n.delete,
                                    onPressed: () => ref
                                        .read(medicationProvider.notifier)
                                        .delete(plan.id),
                                    icon: const Icon(
                                      Icons.delete_outline_rounded,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.small(
        onPressed: () => showMedicationForm(context, ref),
        child: const Icon(Icons.add_rounded),
      ),
    );
  }
}

String _formLabel(AppLocalizations l10n, MedicationForm form) => switch (form) {
  MedicationForm.tablet => l10n.tablet,
  MedicationForm.capsule => l10n.capsule,
  MedicationForm.syrup => l10n.syrup,
  MedicationForm.drops => l10n.drops,
  MedicationForm.injection => l10n.injection,
  MedicationForm.cream => l10n.cream,
  MedicationForm.inhaler => l10n.inhaler,
  MedicationForm.other => l10n.other,
};

String _courseTypeLabel(AppLocalizations l10n, MedicationCourseType type) =>
    switch (type) {
      MedicationCourseType.continuous => l10n.courseContinuous,
      MedicationCourseType.fixedDate => l10n.courseFixed,
      MedicationCourseType.fixedDays => l10n.courseDays,
      MedicationCourseType.asNeeded => l10n.courseAsNeeded,
    };

String _courseLabel(AppLocalizations l10n, MedicationPlan plan, Locale locale) {
  final end = plan.calculatedEndDate;
  if (end != null) {
    return '${_courseTypeLabel(l10n, plan.courseType)} • ${compactDualDate(end, locale)}';
  }
  if (plan.courseDays != null) {
    return '${_courseTypeLabel(l10n, plan.courseType)} • ${localizeDigits(plan.courseDays.toString(), locale)}';
  }
  return _courseTypeLabel(l10n, plan.courseType);
}

Future<void> _scheduleMedication(
  MedicationPlan plan,
  AppLocalizations l10n,
) async {
  if (!plan.active || !plan.reminder.enabled || plan.isCourseFinished()) return;
  await ReminderService.instance.requestPermissions();
  // Persisted data is reconciled by ReminderCoordinator.
}

Future<void> _showCatalog(
  BuildContext context, {
  required ValueChanged<MedicationCatalogItem> onSelected,
}) async {
  final l10n = AppLocalizations.of(context);
  final query = TextEditingController();
  var search = '';
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (sheetContext) => StatefulBuilder(
      builder: (context, setState) {
        final lang = Localizations.localeOf(context).languageCode;
        final results = medicationStarterCatalog.where((item) {
          final haystack =
              '${item.genericName} ${item.nameFor(lang)} ${item.groupFor(lang)} ${item.commonUseFor(lang)}'
                  .toLowerCase();
          return haystack.contains(search.toLowerCase());
        }).toList();
        return FractionallySizedBox(
          heightFactor: 0.84,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Column(
              children: [
                Text(
                  l10n.medicationCatalog,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 8),
                Text(
                  l10n.recordingOnly,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: query,
                  autofocus: true,
                  decoration: InputDecoration(
                    hintText: l10n.searchMedicine,
                    prefixIcon: const Icon(Icons.search_rounded),
                  ),
                  onChanged: (value) => setState(() => search = value),
                ),
                const SizedBox(height: 10),
                Expanded(
                  child: ListView.separated(
                    itemCount: results.length,
                    separatorBuilder: (_, _) => const Divider(height: 1),
                    itemBuilder: (_, index) {
                      final item = results[index];
                      return ListTile(
                        leading: const Icon(Icons.medication_outlined),
                        title: Text(item.nameFor(lang)),
                        trailing: item.sourceUrl == null
                            ? null
                            : IconButton(
                                tooltip: lang == 'fa'
                                    ? 'اطلاعات و عوارض'
                                    : 'Information and side effects',
                                icon: const Icon(Icons.info_outline),
                                onPressed: () =>
                                    _showMedicineInfo(context, item),
                              ),
                        subtitle: Text(
                          '${item.groupFor(lang)} • ${item.commonUseFor(lang)}',
                        ),
                        onTap: () {
                          Navigator.pop(sheetContext);
                          onSelected(item);
                        },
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
  query.dispose();
}

Future<void> showMedicationForm(
  BuildContext context,
  WidgetRef ref, {
  MedicationCatalogItem? catalogItem,
  MedicationPlan? existing,
}) async {
  final l10n = AppLocalizations.of(context);
  final formKey = GlobalKey<FormState>();
  final name = TextEditingController(
    text: existing?.name ??
        catalogItem?.nameFor(Localizations.localeOf(context).languageCode) ??
        '',
  );
  final brand = TextEditingController(text: existing?.brandName);
  final dosage = TextEditingController(text: existing?.dosage);
  final reason = TextEditingController(text: existing?.reasonForUse);
  final instructions = TextEditingController(text: existing?.instructions);
  final stock = TextEditingController(text: existing?.stock?.toString());
  final days = TextEditingController(text: existing?.courseDays?.toString());
  var selectedCatalog = catalogItem;
  var form = existing?.form ?? selectedCatalog?.defaultForm ?? MedicationForm.tablet;
  final units = TextEditingController(text: existing?.unitsPerDose?.toString());
  var interval = existing?.everyDays ?? 1;
  final extra = <String>{...?existing?.extraTimes};
  String clock(TimeOfDay t) => '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
  var time = existing == null ? TimeOfDay.now() : TimeOfDay.fromDateTime(existing.nextDoseDateTime());
  var courseType = existing?.courseType ?? MedicationCourseType.continuous;
  var startDate = DateUtils.dateOnly(existing?.startDate ?? DateTime.now());
  DateTime? endDate = existing?.endDate;
  var reminder = existing?.reminder ?? const ReminderPlan(
    enabled: true,
    repeat: ReminderRepeat.daily,
  );

  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (sheetContext) => StatefulBuilder(
      builder: (context, setState) {
        final locale = Localizations.localeOf(context);
        final lang = locale.languageCode;
        return Padding(
          padding: EdgeInsets.fromLTRB(
            20,
            0,
            20,
            24 + MediaQuery.viewInsetsOf(context).bottom,
          ),
          child: SingleChildScrollView(
            child: Form(
              key: formKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          l10n.addMedicine,
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                      ),
                      TextButton.icon(
                        onPressed: () async {
                          await _showCatalog(
                            context,
                            onSelected: (selected) {
                              name.text = selected.nameFor(
                                Localizations.localeOf(context).languageCode,
                              );
                              setState(() {
                                selectedCatalog = selected;
                                form = selected.defaultForm;
                              });
                            },
                          );
                        },
                        icon: const Icon(Icons.search_rounded),
                        label: Text(l10n.selectFromCatalog),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: name,
                    autofocus: selectedCatalog == null,
                    decoration: InputDecoration(labelText: l10n.medicineName),
                    validator: (value) => value == null || value.trim().isEmpty
                        ? l10n.requiredField
                        : null,
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: brand,
                    decoration: InputDecoration(
                      labelText: '${l10n.brandName} (${l10n.optional})',
                    ),
                  ),
                  if (selectedCatalog != null) ...[
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Theme.of(
                          context,
                        ).colorScheme.surfaceContainerHighest,
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Text(
                        '${selectedCatalog?.groupFor(lang) ?? ''} • ${selectedCatalog?.commonUseFor(lang) ?? ''}',
                      ),
                    ),
                  ],
                  if (selectedCatalog?.sourceUrl != null)
                    TextButton.icon(
                      onPressed: () =>
                          _showMedicineInfo(context, selectedCatalog!),
                      icon: const Icon(Icons.info_outline),
                      label: Text(
                        lang == 'fa'
                            ? 'اطلاعات و عوارض مهم'
                            : 'Information and important side effects',
                      ),
                    ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<MedicationForm>(
                    initialValue: form,
                    decoration: InputDecoration(labelText: l10n.medicineForm),
                    items: MedicationForm.values
                        .map(
                          (value) => DropdownMenuItem(
                            value: value,
                            child: Text(_formLabel(l10n, value)),
                          ),
                        )
                        .toList(),
                    onChanged: (value) {
                      if (value != null) setState(() => form = value);
                    },
                  ),
                  const SizedBox(height: 10),
                  TextFormField(
                    controller: dosage,
                    decoration: InputDecoration(labelText: l10n.dosage),
                    validator: (value) => value == null || value.trim().isEmpty
                        ? l10n.requiredField
                        : null,
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: reason,
                    decoration: InputDecoration(labelText: l10n.reasonForUse),
                  ),
                  const SizedBox(height: 10),
                  OutlinedButton.icon(
                    onPressed: () async {
                      final selected = await showTimePicker(
                        context: context,
                        initialTime: time,
                      );
                      if (selected != null) setState(() => time = selected);
                    },
                    icon: const Icon(Icons.schedule_rounded),
                    label: Text(localizeDigits(time.format(context), locale)),
                  ),
                  const SizedBox(height: 10),
                  Wrap(spacing: 8, children: [
                    for (final slot in extra) InputChip(label: Text(localizeDigits(slot, locale)),
                      onDeleted: () => setState(() => extra.remove(slot))),
                    ActionChip(
                      avatar: const Icon(Icons.add_alarm_rounded),
                      label: Text(lang == 'fa' ? 'نوبت دیگر' : 'Another time'),
                      onPressed: () async {
                        final t = await showTimePicker(context: context, initialTime: time);
                        if (t != null && t != time && context.mounted) {
                          setState(() => extra.add(clock(t)));
                        }
                      }),
                  ]),
                  if (reminder.repeat != ReminderRepeat.none)
                    SwitchListTile(
                      value: interval == 2,
                      onChanged: (value) => setState(() => interval = value ? 2 : 1),
                      title: Text(lang == 'fa' ? 'یک روز در میان' : 'Every other day')),
                  DropdownButtonFormField<MedicationCourseType>(
                    initialValue: courseType,
                    decoration: InputDecoration(labelText: l10n.courseType),
                    items: MedicationCourseType.values
                        .map(
                          (value) => DropdownMenuItem(
                            value: value,
                            child: Text(_courseTypeLabel(l10n, value)),
                          ),
                        )
                        .toList(),
                    onChanged: (value) {
                      if (value != null) setState(() => courseType = value);
                    },
                  ),
                  const SizedBox(height: 10),
                  OutlinedButton.icon(
                    onPressed: () async {
                      final selected = await showDatePicker(
                        context: context,
                        firstDate: DateTime(2000),
                        lastDate: DateTime(2120),
                        initialDate: startDate,
                      );
                      if (selected != null) {
                        setState(() => startDate = selected);
                      }
                    },
                    icon: const Icon(Icons.play_circle_outline_rounded),
                    label: Text(
                      '${l10n.courseStart}: ${compactDualDate(startDate, locale)}',
                    ),
                  ),
                  if (courseType == MedicationCourseType.fixedDate) ...[
                    const SizedBox(height: 10),
                    OutlinedButton.icon(
                      onPressed: () async {
                        final selected = await showDatePicker(
                          context: context,
                          firstDate: startDate,
                          lastDate: DateTime(2120),
                          initialDate: endDate == null || endDate!.isBefore(startDate) ? startDate : endDate!,
                        );
                        if (selected != null) {
                          setState(() => endDate = selected);
                        }
                      },
                      icon: const Icon(Icons.stop_circle_outlined),
                      label: Text(
                        endDate == null
                            ? l10n.courseEnd
                            : '${l10n.courseEnd}: ${compactDualDate(endDate!, locale)}',
                      ),
                    ),
                  ],
                  if (courseType == MedicationCourseType.fixedDays) ...[
                    const SizedBox(height: 10),
                    TextField(
                      controller: days,
                      keyboardType: TextInputType.number,
                      decoration: InputDecoration(
                        labelText: l10n.courseLengthDays,
                      ),
                    ),
                  ],
                  const SizedBox(height: 10),
                  TextFormField(
                    controller: units,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(labelText: lang == 'fa'
                      ? 'کسر از موجودی برای هر مصرف (اختیاری)' : 'Stock used per recorded dose (optional)'),
                    validator: (v) {
                      if (v == null || v.trim().isEmpty) return null;
                      final n = double.tryParse(toEnglishDigits(v));
                      return n == null || !n.isFinite || n <= 0 ? l10n.requiredField : null;
                    },
                  ),
                  const SizedBox(height: 10),
                  TextFormField(
                    controller: stock,
                    validator: (v) {
                      if (v == null || v.trim().isEmpty) return null;
                      final n = double.tryParse(toEnglishDigits(v));
                      return n == null || !n.isFinite || n < 0 ? l10n.requiredField : null;
                    },
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                      labelText: '${l10n.stock} (${l10n.optional})',
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: instructions,
                    minLines: 2,
                    maxLines: 4,
                    decoration: InputDecoration(labelText: l10n.instructions),
                  ),
                  const SizedBox(height: 14),
                  ReminderEditor(
                    plan: reminder,
                    repeatOptions: const [
                      ReminderRepeat.daily,
                      ReminderRepeat.none,
                    ],
                    allowedBeforeMinutes: const [0, 5, 10, 15, 30, 60],
                    onChanged: (value) => setState(() => reminder = value),
                  ),
                  const SizedBox(height: 18),
                  FilledButton(
                    onPressed: () async {
                      if (!(formKey.currentState?.validate() ?? false)) return;
                      final length = int.tryParse(toEnglishDigits(days.text));
                      if ((courseType == MedicationCourseType.fixedDays &&
                           (length == null || length < 1 || length > 36500)) ||
                          (courseType == MedicationCourseType.fixedDate &&
                           (endDate == null || endDate!.isBefore(startDate)))) {
                        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                          content: Text(lang == 'fa' ? 'مدت یا پایان دوره را درست وارد کنید.' : 'Check course length or end date.'),
                        ));
                        return;
                      }
                      final timeText =
                          '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}';
                      final plan = ref
                          .read(medicationProvider.notifier)
                          .add(
                            name: name.text,
                            genericName:
                                selectedCatalog?.genericName ?? existing?.genericName ?? name.text,
                            brandName: brand.text,
                            therapeuticGroup: selectedCatalog?.groupFor(lang) ?? existing?.therapeuticGroup,
                            commonUse: selectedCatalog?.commonUseFor(lang) ?? existing?.commonUse,
                            reasonForUse: reason.text,
                            form: form,
                            dosage: dosage.text,
                            time: timeText,
                            previous: existing,
                            everyDays: interval,
                            extraTimes: extra.where((t) => t != timeText).toList(),
                            unitsPerDose: double.tryParse(toEnglishDigits(units.text)),
                            courseType: courseType,
                            startDate: startDate,
                            endDate: courseType == MedicationCourseType.fixedDate ? endDate : null,
                            courseDays: courseType == MedicationCourseType.fixedDays ? length : null,
                            instructions: instructions.text,
                            stock: double.tryParse(toEnglishDigits(stock.text)),
                            reminder: reminder,
                          );
                      await _scheduleMedication(plan, l10n);
                      if (sheetContext.mounted) Navigator.pop(sheetContext);
                    },
                    child: Text(l10n.save),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    ),
  );
  name.dispose();
  brand.dispose();
  dosage.dispose();
  reason.dispose();
  instructions.dispose();
  stock.dispose();
  units.dispose();
  days.dispose();
}

Future<void> _showMedicineInfo(
  BuildContext context,
  MedicationCatalogItem item,
) async {
  final fa = Localizations.localeOf(context).languageCode == 'fa';
  await showDialog<void>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(item.nameFor(fa ? 'fa' : 'en')),
      content: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(item.commonUseFor(fa ? 'fa' : 'en')),
            const SizedBox(height: 12),
            Text(item.safetyFor(fa ? 'fa' : 'en') ?? ''),
            const SizedBox(height: 12),
            Text(
              fa
                  ? 'این خلاصه همه عوارض را پوشش نمی‌دهد. شکل، مقدار و دوره مصرف را طبق نسخه ثبت کنید. برای علائم شدید با اورژانس محل خود تماس بگیرید.'
                  : 'This is not a complete list of side effects. Record formulation, dose and duration from your prescription. For severe symptoms contact local emergency services.',
            ),
            const SizedBox(height: 8),
            Text(
              '${fa ? 'تاریخ بررسی منبع' : 'Source checked'}: ${item.checkedOn ?? ''}',
            ),
          ],
        ),
      ),
      actions: [
        if (item.sourceUrl != null)
          TextButton(
            onPressed: () async {
              final ok = await launchUrl(
                Uri.parse(item.sourceUrl!),
                mode: LaunchMode.externalApplication,
              );
              if (!ok && c.mounted) {
                ScaffoldMessenger.of(c).showSnackBar(
                  SnackBar(
                    content: Text(
                      fa
                          ? 'بازکردن منبع ناموفق بود.'
                          : 'Could not open source.',
                    ),
                  ),
                );
              }
            },
            child: Text(fa ? 'مشاهده منبع' : 'Read source'),
          ),
        TextButton(
          onPressed: () => Navigator.pop(c),
          child: Text(fa ? 'بستن' : 'Close'),
        ),
      ],
    ),
  );
}
