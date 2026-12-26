import '../../daily/daily_card.dart';
import '../../daily/observances.dart';
import '../../profile/presentation/profile_screen.dart';
import '../../../core/widgets/space_grid.dart';
import '../../calendar/domain/calendar_system.dart';
import '../../../core/widgets/action_grid.dart';
import '../../home/presentation/entry_details_sheet.dart';
import '../../medication/domain/medication_dose.dart';
import '../../home/presentation/home_controller.dart';

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/notifications/agenda.dart';
import '../../../core/localization/locale_formatters.dart';
import '../../../core/settings/app_module.dart';
import '../../../core/settings/app_settings.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../home/presentation/quick_add_sheet.dart';
import '../../workspace/record_editor.dart';
import '../../sync/presentation/sync_controller.dart';

String agendaSection(String type) => switch (type) {
  'shopping_list' => 'shopping',
  'finance_transaction' => 'finance',
  'rich_note' => 'note',
  'cycle_conflict' => 'cycle',
  _ => type,
};

class TodayScreen extends ConsumerStatefulWidget {
  const TodayScreen({super.key});
  @override
  ConsumerState<TodayScreen> createState() => _TodayState();
}

class _TodayState extends ConsumerState<TodayScreen> {
  int offset = 0, capacity = 6;
  List<String> slots = [
    'affairs',
    'projects',
    'notes',
    'shopping',
    'medication',
    'finance',
  ];
  Timer? timer;
  @override
  void initState() {
    super.initState();
    _load();
    unawaited(loadEventFilter());
    var day = DateTime.now();
    timer = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted) {
        setState(() {});
        final current = DateTime.now();
        if (!DateUtils.isSameDay(day, current)) {
          day = current;
          ref.invalidate(agendaProvider);
        }
      }
    });
  }

  Future<void> _load() async {
    final p = await SharedPreferences.getInstance();
    if (mounted) {
      setState(() {
        final stored = p.getInt('home.capacity') ?? 6;
        capacity = [4, 6, 8, 12, 16].contains(stored) ? stored : 6;
        slots = (p.getStringList('home.slots') ?? slots)
            .where((n) => AppModule.values.any((m) => m.name == n))
            .toSet()
            .toList();
      });
    }
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  Future<void> customize() async {
    var draftCapacity = capacity;
    final draftSlots = [...slots];
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (c) => StatefulBuilder(
        builder: (c, set) {
          return SizedBox(
            height: MediaQuery.sizeOf(c).height * .8,
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.all(20),
                  child: Text(
                    tr(c, 'خانهٔ من', 'My home'),
                    style: Theme.of(c).textTheme.headlineSmall,
                  ),
                ),
                ListTile(
                  title: Text(tr(c, 'تعداد میان‌برها', 'Shortcut capacity')),
                  trailing: DropdownButton<int>(
                    value: draftCapacity,
                    items: [4, 6, 8, 12, 16]
                        .map(
                          (n) => DropdownMenuItem(value: n, child: Text('$n')),
                        )
                        .toList(),
                    onChanged: (v) => set(() => draftCapacity = v!),
                  ),
                ),
                Expanded(
                  child: ReorderableListView(
                    onReorderItem: (a, b) {
                      set(() {
                        final item = draftSlots.removeAt(a);
                        draftSlots.insert(b, item);
                      });
                    },
                    children: [
                      for (final name in draftSlots)
                        ListTile(
                          key: ValueKey(name),
                          leading: const Icon(Icons.drag_indicator),
                          title: Text(
                            appModuleLabel(
                              AppLocalizations.of(c),
                              AppModule.values.firstWhere(
                                (m) => m.name == name,
                              ),
                            ),
                          ),
                          trailing: IconButton(
                            icon: const Icon(Icons.remove_circle_outline),
                            onPressed: () => set(() => draftSlots.remove(name)),
                          ),
                        ),
                    ],
                  ),
                ),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final module in AppModule.values)
                      if (!draftSlots.contains(module.name))
                        ActionChip(
                          label: Text(
                            appModuleLabel(AppLocalizations.of(c), module),
                          ),
                          onPressed: () {
                            if (draftSlots.length >= draftCapacity) {
                              ScaffoldMessenger.of(c).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    tr(
                                      c,
                                      'ظرفیت را بیشتر کن یا یک میان‌بر را بردار',
                                      'Increase capacity or remove a shortcut',
                                    ),
                                  ),
                                ),
                              );
                              return;
                            }
                            set(() => draftSlots.add(module.name));
                          },
                        ),
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: FilledButton(
                    onPressed: () async {
                      final p = await SharedPreferences.getInstance();
                      await p.setInt('home.capacity', draftCapacity);
                      await p.setStringList('home.slots', draftSlots);
                      if (c.mounted) Navigator.pop(c, true);
                    },
                    child: Text(tr(c, 'ذخیرهٔ چیدمان', 'Save layout')),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
    if (mounted && saved == true) {
      setState(() {
        capacity = draftCapacity;
        slots = draftSlots;
      });
    }
  }

  @override
  Widget build(BuildContext c) {
    final scheme = Theme.of(c).colorScheme,
        l10n = AppLocalizations.of(c),
        locale = Localizations.localeOf(c);
    final now = DateTime.now();
    final date = DateTime(now.year, now.month, now.day + offset);
    final schedule = ref.watch(agendaProvider);
    final all = schedule.valueOrNull ?? <AgendaItem>[];
    final daily = all
        .where(
          (e) =>
              e.at.year == date.year &&
              e.at.month == date.month &&
              e.at.day == date.day,
        )
        .toList();
    const sectionNames = {
      'birthday': ['تولدهای این روز', 'Birthdays'],
      'appointment': ['قرارها', 'Appointments'],
      'call': ['تماس‌ها', 'Calls'],
      'shopping': ['خریدها', 'Shopping'],
      'medication': ['داروها', 'Medication'],
      'finance': ['پرداخت‌ها', 'Payments'],
      'entertainment': ['سرگرمی', 'Entertainment'],
      'affair': ['کارها و پیگیری‌ها', 'Tasks and follow-ups'],
      'habit': ['عادت‌ها', 'Habits'],
      'project': ['پروژه‌ها', 'Projects'],
      'cycle': ['یادآوری‌های شخصی', 'Personal reminders'],
      'note': ['یادداشت‌ها', 'Notes'],
    };
    final items = [...daily]..sort((a, b) => a.at.compareTo(b.at));
    final done = daily.where((e) => e.completed).length;
    final next = daily
        .where((e) => !e.done && !e.at.isBefore(now) && e.type != 'birthday')
        .firstOrNull;
    final sync = ref.watch(
      syncSettingsProvider.select(
        (state) => (
          conflicts: state.conflicts,
          quarantinedChanges: state.quarantinedChanges + state.rejectedRows,
          pendingChanges: state.canAutoSync && state.autoSync
              ? state.pendingChanges
              : 0,
          lastBackupAt: state.lastBackupAt,
        ),
      ),
    );
    final settings = ref.watch(appSettingsProvider);
    final profile = ref.watch(displayProfileProvider).valueOrNull;
    final name = profile?['name']?.toString().trim() ?? '';
    final modules = slots
        .map(
          (n) => AppModule.values.firstWhere(
            (m) => m.name == n,
            orElse: () => AppModule.notes,
          ),
        )
        .where((m) => !settings.hiddenModules.contains(m))
        .take(capacity)
        .toList();
    final dayWidgets = <Widget>[
      Container(
        key: const ValueKey('today-summary'),
        padding: EdgeInsets.all(MediaQuery.sizeOf(c).width < 550 ? 16 : 24),
        decoration: BoxDecoration(
          color: scheme.surfaceContainerLow,
          border: Border.all(
            color: scheme.outlineVariant.withValues(alpha: .65),
          ),
          borderRadius: BorderRadius.circular(24),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Wrap(
                alignment: WrapAlignment.center,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 6,
                children: [
                  Semantics(
                    header: true,
                    child: Text(
                      primaryDateLabel(date, locale),
                      key: const ValueKey('home-date'),
                      style: Theme.of(c).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  Text(
                    '(${dateLabel(date, locale, locale.languageCode == 'fa' ? CalendarSystem.gregorian : CalendarSystem.solar)})',
                    style: Theme.of(c).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
            Observances(date, brief: true),
            const SizedBox(height: 12),
            _DayStrip(
              now: now,
              offset: offset,
              onChanged: (i) => setState(() => offset = i),
            ),
            const SizedBox(height: 12),
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: _Metric(
                      value: localizedNumber(daily.length, locale),
                      label: tr(c, 'برنامهٔ روز', 'Planned'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _Metric(
                      value: localizedNumber(done, locale),
                      label: tr(c, 'انجام‌شده', 'Completed'),
                    ),
                  ),
                ],
              ),
            ),
            if (daily.isNotEmpty) ...[
              const SizedBox(height: 14),
              LinearProgressIndicator(
                value: done / daily.length,
                minHeight: 6,
                borderRadius: BorderRadius.circular(6),
                semanticsLabel: tr(c, 'پیشرفت روز', 'Daily progress'),
              ),
            ],
            if (next != null) ...[
              const SizedBox(height: 12),
              Text(
                '${tr(c, 'برنامهٔ بعدی', 'Up next')} · ${localizedTime(next.at, locale)}',
                style: Theme.of(c).textTheme.labelLarge,
              ),
              Text(
                next.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(c).textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ],
        ),
      ),
      const SizedBox(height: 16),
      DailyCard(today: now),
      if (schedule.isLoading)
        const Center(child: CircularProgressIndicator())
      else if (schedule.hasError)
        OutlinedButton.icon(
          onPressed: () => ref.invalidate(agendaProvider),
          icon: const Icon(Icons.refresh),
          label: Text(
            tr(c, 'برنامه خوانده نشد؛ تلاش دوباره', 'Retry loading agenda'),
          ),
        )
      else if (items.isEmpty)
        Card(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(
              children: [
                Icon(Icons.wb_sunny_outlined, size: 40, color: scheme.primary),
                const SizedBox(height: 16),
                Text(
                  tr(
                    c,
                    'این روز هنوز برنامه‌ای ندارد',
                    'Nothing planned for this day',
                  ),
                ),
                TextButton(
                  onPressed: () => showQuickAdd(c, initialDate: date),
                  child: Text(l10n.addNewItem),
                ),
              ],
            ),
          ),
        )
      else
        for (var itemIndex = 0; itemIndex < items.length; itemIndex++)
          Builder(
            builder: (c) {
              final item = items[itemIndex];
              final section =
                  sectionNames[agendaSection(item.type)] ??
                  ['سایر موعدها', 'Other events'];
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Card(
                    margin: const EdgeInsets.only(bottom: 10),
                    child: ListTile(
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 10,
                      ),
                      leading: Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: item.completed
                              ? scheme.tertiaryContainer
                              : scheme.secondaryContainer,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Icon(switch (item.doseOutcome) {
                          DoseOutcome.notTaken => Icons.remove_circle_outline,
                          DoseOutcome.postponed => Icons.snooze,
                          _ => item.completed ? Icons.check : Icons.schedule,
                        }),
                      ),
                      title: Text(
                        item.title,
                        style: TextStyle(
                          fontWeight: item.completed
                              ? FontWeight.normal
                              : FontWeight.w600,
                        ),
                      ),

                      subtitle: Text(
                        [
                          localizedTime(item.at, locale),
                          tr(c, section[0], section[1]),
                          if (item.doseOutcome == DoseOutcome.notTaken)
                            tr(c, 'مصرف نشد', 'Not taken'),
                          if (item.doseOutcome == DoseOutcome.postponed)
                            tr(c, 'به تعویق افتاد', 'Postponed'),
                          if (item.doseOutcome == DoseOutcome.taken)
                            tr(c, 'مصرف شد', 'Taken'),
                        ].join(' · '),
                      ),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () {
                        if (item.entityType == 'home_entry') {
                          final entry = ref
                              .read(effectiveHomeEntriesProvider)
                              .where((e) => e.id == item.entityId)
                              .firstOrNull;
                          if (entry != null) {
                            showEntryDetails(c, entry, occurrenceDate: item.at);
                            return;
                          }
                        }
                        c.push(item.route);
                      },
                    ),
                  ),
                ],
              );
            },
          ),
    ];
    final spaces = <Widget>[
      Row(
        children: [
          Expanded(
            child: Text(
              tr(c, 'فضای من', 'My spaces'),
              style: Theme.of(c).textTheme.titleLarge,
            ),
          ),
          TextButton(
            onPressed: () => c.push('/lists'),
            child: Text(tr(c, 'همهٔ بخش‌ها', 'All spaces')),
          ),
        ],
      ),
      const SizedBox(height: 12),
      SpaceGrid(
        modules: modules,
        open: (module) => c.push(appModuleRoute(module)),
      ),
      const SizedBox(height: 20),
      Text(
        tr(c, 'دسترسی سریع', 'Shortcuts'),
        style: Theme.of(c).textTheme.titleMedium,
      ),
      const SizedBox(height: 12),
      ActionGrid([
        for (final action in [
          ('/desk', 'میز کار', 'Workspace', Icons.space_dashboard_outlined),
          ('/records', 'مدیریت و بازگردانی', 'Edit & restore', Icons.history),
          ('/bookmarks', 'نشانک‌ها', 'Bookmarks', Icons.bookmarks_outlined),
          ('/connections', 'ارتباطات', 'Connections', Icons.people_outline),
          ('/assistant', 'دستیار', 'Assistant', Icons.auto_awesome_outlined),
        ])
          actionItem(
            tr(c, action.$2, action.$3),
            action.$4,
            () => c.push(action.$1),
          ),
      ], columns: 4),
      const SizedBox(height: 20),
      Text(
        tr(c, 'همگام‌سازی و پشتیبان', 'Sync and backup'),
        style: Theme.of(c).textTheme.titleMedium,
      ),
      const SizedBox(height: 12),
      ActionGrid([
        actionItem(
          sync.conflicts > 0 || sync.quarantinedChanges > 0
              ? tr(c, 'نیاز به بررسی', 'Review sync')
              : sync.pendingChanges > 0
              ? tr(c, 'در انتظار همگام‌سازی', 'Waiting to sync')
              : tr(c, 'مرکز همگام‌سازی', 'Sync center'),
          sync.conflicts > 0 || sync.quarantinedChanges > 0
              ? Icons.sync_problem
              : Icons.sync_rounded,
          () => c.push('/sync'),
        ),
        actionItem(
          sync.lastBackupAt == null
              ? tr(c, 'ساخت اولین پشتیبان', 'Create first backup')
              : tr(c, 'نسخهٔ پشتیبان', 'Backup'),
          Icons.backup_outlined,
          () => c.push('/backup'),
        ),
      ], columns: 4),
      if (sync.lastBackupAt case final DateTime stamp)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(
            '${tr(c, 'آخرین پشتیبان', 'Last backup')} · ${primaryDateLabel(stamp.toLocal(), locale)}',
            style: Theme.of(c).textTheme.bodySmall,
          ),
        ),
    ];
    return Scaffold(
      appBar: AppBar(
        title: Text(
          name.isEmpty
              ? l10n.appName
              : tr(c, 'مدیریت زندگی $name', '$name’s Life'),
          maxLines: 2,
          style: Theme.of(c).textTheme.titleMedium,
        ),
        actions: [
          if (MediaQuery.sizeOf(c).width < 920)
            IconButton.filled(
              tooltip: l10n.quickAdd,
              color: scheme.onPrimary,
              onPressed: () => showQuickAdd(c, initialDate: date),
              icon: const Icon(Icons.add),
            ),
          IconButton(
            tooltip: l10n.search,
            onPressed: () => c.push('/search'),
            icon: const Icon(Icons.search),
          ),
          IconButton(
            tooltip: tr(c, 'چیدمان خانه', 'Customize home'),
            onPressed: customize,
            icon: const Icon(Icons.dashboard_customize_outlined),
          ),
          IconButton(
            tooltip: l10n.notifications,
            onPressed: () => c.push('/agenda'),
            icon: const Icon(Icons.notifications_outlined),
          ),
        ],
      ),
      body: LayoutBuilder(
        builder: (context, bounds) {
          const inset = EdgeInsets.fromLTRB(16, 8, 16, 32);
          if (bounds.maxWidth < 940) {
            return ListView(
              padding: inset,
              children: [...dayWidgets, const SizedBox(height: 24), ...spaces],
            );
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                flex: 3,
                child: ListView(
                  key: const PageStorageKey('day-list'),
                  primary: false,
                  padding: inset,
                  children: dayWidgets,
                ),
              ),
              const VerticalDivider(width: 1),
              Expanded(
                flex: 2,
                child: ListView(
                  key: const PageStorageKey('spaces-list'),
                  primary: false,
                  padding: inset,
                  children: spaces,
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _Metric extends StatelessWidget {
  const _Metric({required this.value, required this.label});
  final String value, label;
  @override
  Widget build(BuildContext c) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
    decoration: BoxDecoration(
      color: Theme.of(c).colorScheme.surfaceContainerLow,
      borderRadius: BorderRadius.circular(18),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          value,
          style: Theme.of(c).textTheme.titleLarge?.copyWith(
            color: Theme.of(c).colorScheme.primary,
          ),
        ),
        const SizedBox(width: 10),
        Flexible(child: Text(label)),
      ],
    ),
  );
}

class _DayStrip extends StatelessWidget {
  const _DayStrip({
    required this.now,
    required this.offset,
    required this.onChanged,
  });
  final DateTime now;
  final int offset;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final locale = Localizations.localeOf(context);
    final fa = locale.languageCode == 'fa';
    final scheme = Theme.of(context).colorScheme;
    final cal = fa ? CalendarSystem.solar : CalendarSystem.gregorian;
    final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
    return LayoutBuilder(
      builder: (c, box) {
        final count = ((box.maxWidth + 8) / (94 * scale)).floor().clamp(1, 7);
        final width = (box.maxWidth + 8) / count - 8;
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (var i = 0; i < 7; i++) ...[
                if (i > 0) const SizedBox(width: 8),
                Builder(
                  builder: (c) {
                    final day = DateTime(now.year, now.month, now.day + i);
                    final d = cal.parts(day);
                    final date = localizeDigits(
                      '${d.day} ${cal.monthName(d.month, fa)}',
                      locale,
                    );
                    final active = i == offset;
                    final label = i == 0
                        ? AppLocalizations.of(c).today
                        : (fa
                              ? const [
                                  'دوشنبه',
                                  'سه‌شنبه',
                                  'چهارشنبه',
                                  'پنجشنبه',
                                  'جمعه',
                                  'شنبه',
                                  'یکشنبه',
                                ]
                              : const [
                                  'Mon',
                                  'Tue',
                                  'Wed',
                                  'Thu',
                                  'Fri',
                                  'Sat',
                                  'Sun',
                                ])[day.weekday - 1];
                    return SizedBox(
                      width: width,
                      height: 66 * scale.clamp(1.0, 2.0).toDouble(),
                      child: Semantics(
                        selected: active,
                        child: FilledButton(
                          key: ValueKey('home-day-$i'),
                          onPressed: () => onChanged(i),
                          style: FilledButton.styleFrom(
                            backgroundColor: active
                                ? scheme.primary
                                : scheme.surfaceContainer,
                            foregroundColor: active
                                ? scheme.onPrimary
                                : scheme.onSurface,
                            padding: const EdgeInsets.symmetric(horizontal: 6),
                          ),
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  label,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  date,
                                  style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}
