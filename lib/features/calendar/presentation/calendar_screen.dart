import '../../daily/observances.dart';
import '../../../core/notifications/reminder_models.dart';
import 'package:raha_life/core/widgets/action_grid.dart';
import '../../../core/widgets/module_band.dart';
import 'package:go_router/go_router.dart';

import '../../../core/notifications/agenda.dart';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../domain/calendar_system.dart';

import '../../../core/localization/locale_formatters.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../home/domain/home_entry.dart';
import '../../home/presentation/entry_details_sheet.dart';
import '../../home/presentation/home_controller.dart';
import '../../home/presentation/home_entry_ui.dart';
import '../../home/presentation/quick_add_sheet.dart';

enum _CalendarView { month, week, day }

class CalendarScreen extends ConsumerStatefulWidget {
  const CalendarScreen({super.key});

  @override
  ConsumerState<CalendarScreen> createState() => _CalendarScreenState();
}

class _CalendarScreenState extends ConsumerState<CalendarScreen> {
  DateTime selected = DateUtils.dateOnly(DateTime.now());
  _CalendarView view = _CalendarView.month;
  CalendarSystem? choice;
  static const pref = 'calendar.display.system';
  static final first = DateTime(1900);
  static final last = DateTime(2200, 12, 31);
  bool get fa => Localizations.localeOf(context).languageCode == 'fa';
  CalendarSystem get system =>
      choice ?? (fa ? CalendarSystem.solar : CalendarSystem.gregorian);

  String? _language;
  int _revision = 0;

  void visibilityChanged() {
    if (mounted) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    eventFilter.addListener(visibilityChanged);
  }

  @override
  void dispose() {
    eventFilter.removeListener(visibilityChanged);
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_language == null) loadEventFilter();
    final language = Localizations.localeOf(context).languageCode;
    if (_language == language) return;
    final initial = _language == null;
    _language = language;
    choice = null;
    final revision = ++_revision;
    SharedPreferences.getInstance().then((prefs) async {
      if (!mounted || revision != _revision) return;
      if (initial && prefs.getString('$pref.language') == language) {
        final saved = CalendarSystem.values
            .where((v) => v.name == prefs.getString(pref))
            .firstOrNull;
        if (saved != null) setState(() => choice = saved);
      } else {
        await prefs.remove(pref);
        if (!mounted || revision != _revision) return;
        await prefs.setString('$pref.language', language);
      }
    });
  }

  Future<void> choose(CalendarSystem value) async {
    final revision = ++_revision;
    final language = _language!;
    setState(() => choice = value);
    final prefs = await SharedPreferences.getInstance();
    if (revision != _revision) return;
    await prefs.setString('$pref.language', language);
    if (revision == _revision) await prefs.setString(pref, value.name);
  }

  void select(DateTime date) => setState(() {
    selected = date.isBefore(first)
        ? first
        : date.isAfter(last)
        ? last
        : date;
  });

  DateTime step(int n) => view == _CalendarView.month
      ? system.moveMonth(selected, n)
      : shiftDay(selected, n * (view == _CalendarView.week ? 7 : 1));

  Future<void> pick(bool year) async {
    final active = system;
    final part = active.parts(selected);
    final start = year ? active.parts(first).year : 1;
    final end = year ? active.parts(last).year : 12;
    final current = year ? part.year : part.month;
    final locale = Localizations.localeOf(context);
    final result = await showDialog<int>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(
          year
              ? (fa ? 'انتخاب سال' : 'Choose year')
              : (fa ? 'انتخاب ماه' : 'Choose month'),
        ),
        contentPadding: const EdgeInsets.all(16),
        content: SizedBox(
          width: 380,
          height: 330,
          child: _PickerGrid(
            start: start,
            end: end,
            current: current,
            label: (n) =>
                year ? localizeDigits(n, locale) : active.monthName(n, fa),
            enabled: (n) =>
                year ||
                (!active.date(part.year, n, 1).isAfter(last) &&
                    !active.date(part.year, n, 31).isBefore(first)),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: Text(AppLocalizations.of(c).cancel),
          ),
        ],
      ),
    );
    if (!mounted || result == null) return;
    select(
      active.date(
        year ? result : part.year,
        year ? part.month : result,
        part.day,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final locale = Localizations.localeOf(context);
    final scheme = Theme.of(context).colorScheme;
    final original = ref.watch(effectiveHomeEntriesProvider);
    final specialized =
        (ref.watch(agendaProvider).valueOrNull ?? <AgendaItem>[]).where(
          (e) => !e.key.startsWith('home:'),
        );
    final entries = [
      ...original,
      for (final e in specialized)
        HomeEntry(
          id: e.key,
          type: HomeEntryType.appointment,
          title: e.title,
          dateTime: e.at,
          details: e.route,
          completed: e.done,
        ),
    ];

    final today = DateUtils.dateOnly(DateTime.now());
    final remaining = entries
        .where((e) => !e.completedOn(today) && e.occursOn(today))
        .length;
    final part = system.parts(selected);
    final week = (fa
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
            'Monday',
            'Tuesday',
            'Wednesday',
            'Thursday',
            'Friday',
            'Saturday',
            'Sunday',
          ])[selected.weekday - 1];
    String formatted(CalendarSystem kind) {
      final d = kind.parts(selected);
      return localizeDigits(
        '${d.day} ${kind.monthName(d.month, fa)} ${d.year}',
        locale,
      );
    }

    final others = CalendarSystem.values.where((s) => s != system);
    final periods = [l10n.calendarMonth, l10n.calendarWeek, l10n.calendarDay];
    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.calendar),
        actions: [
          IconButton(
            onPressed: () => convertDate(context, selected),
            icon: const Icon(Icons.swap_horiz),
            tooltip: fa ? 'تبدیل تاریخ' : 'Convert date',
          ),
          IconButton.filled(
            tooltip: l10n.quickAdd,
            color: scheme.onPrimary,
            onPressed: () => showQuickAdd(context, initialDate: selected),
            icon: const Icon(Icons.add_rounded),
          ),
          TextButton(
            onPressed: () => select(today),
            child: Text(fa ? 'امروز' : 'Today'),
          ),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                child: EqualTabs(
                  labels: periods,
                  current: view.index,
                  onTap: (i) => setState(() => view = _CalendarView.values[i]),
                ),
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 100),
                  children: [
                    Container(
                      decoration: BoxDecoration(
                        color: scheme.surfaceContainerLow,
                        border: Border.all(color: scheme.outlineVariant),
                        borderRadius: BorderRadius.circular(22),
                      ),
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        children: [
                          Text(
                            '$week ${formatted(system)}',
                            key: const ValueKey('calendar-date'),
                            textAlign: TextAlign.center,
                            style: Theme.of(context).textTheme.titleLarge
                                ?.copyWith(color: scheme.onSurface),
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            alignment: WrapAlignment.center,
                            spacing: 16,
                            runSpacing: 4,
                            children: [
                              for (final other in others)
                                Text(
                                  formatted(other),
                                  style: Theme.of(context).textTheme.bodyMedium
                                      ?.copyWith(color: scheme.onSurface),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    EqualTabs(
                      labels: [
                        for (final cal in CalendarSystem.values) cal.label(fa),
                      ],
                      current: system.index,
                      onTap: (i) => choose(CalendarSystem.values[i]),
                    ),
                    const SizedBox(height: 12),
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(8, 8, 8, 12),
                        child: Column(
                          children: [
                            Row(
                              children: [
                                IconButton(
                                  tooltip: fa ? 'قبلی' : 'Previous',
                                  onPressed: !selected.isAfter(first)
                                      ? null
                                      : () => select(step(-1)),
                                  icon: const Icon(Icons.chevron_left_rounded),
                                ),
                                Expanded(
                                  child: TextButton(
                                    key: const ValueKey('calendar-month'),
                                    onPressed: () => pick(false),
                                    style: TextButton.styleFrom(
                                      padding: EdgeInsets.zero,
                                    ),
                                    child: FittedBox(
                                      fit: BoxFit.scaleDown,
                                      child: Row(
                                        children: [
                                          Text(
                                            system.monthName(part.month, fa),
                                          ),
                                          const Icon(
                                            Icons.arrow_drop_down,
                                            size: 18,
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                                Expanded(
                                  child: TextButton(
                                    key: const ValueKey('calendar-year'),
                                    onPressed: () => pick(true),
                                    style: TextButton.styleFrom(
                                      padding: EdgeInsets.zero,
                                    ),
                                    child: FittedBox(
                                      fit: BoxFit.scaleDown,
                                      child: Row(
                                        children: [
                                          Text(
                                            localizeDigits(part.year, locale),
                                          ),
                                          const Icon(
                                            Icons.arrow_drop_down,
                                            size: 18,
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                                IconButton(
                                  tooltip: fa ? 'بعدی' : 'Next',
                                  onPressed: !selected.isBefore(last)
                                      ? null
                                      : () => select(step(1)),
                                  icon: const Icon(Icons.chevron_right_rounded),
                                ),
                              ],
                            ),
                            if (view != _CalendarView.day)
                              _Days(
                                system: system,
                                selected: selected,
                                weekly: view == _CalendarView.week,
                                entries: entries,
                                onSelected: select,
                                first: first,
                                last: last,
                              ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Observances(selected, select: select),
                    _SelectedDayAgenda(date: selected, entries: entries),
                    const SizedBox(height: 12),
                    ModuleBand(
                      Area.calendar,
                      remaining,
                      'باقی‌ماندهٔ امروز',
                      'Remaining today',
                      action: () => setState(() {
                        selected = DateUtils.dateOnly(DateTime.now());
                        view = _CalendarView.day;
                      }),
                    ),
                    Text(
                      fa
                          ? 'تاریخ قمری محاسباتی است و ممکن است با رؤیت هلال یک روز تفاوت داشته باشد.'
                          : 'Civil Hijri dates may differ from moon sightings by a day.',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PickerGrid extends StatefulWidget {
  const _PickerGrid({
    required this.start,
    required this.end,
    required this.current,
    required this.label,
    required this.enabled,
  });
  final int start, end, current;
  final String Function(int) label;
  final bool Function(int) enabled;
  @override
  State<_PickerGrid> createState() => _PickerState();
}

class _PickerState extends State<_PickerGrid> {
  late final ScrollController scroll = ScrollController(
    initialScrollOffset:
        (((widget.current - widget.start) ~/ 3 - 2).clamp(0, 999).toDouble()) *
        56.0,
  );
  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return GridView.builder(
      controller: scroll,
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
        mainAxisExtent: 52,
        mainAxisSpacing: 4,
        crossAxisSpacing: 4,
      ),
      itemCount: widget.end - widget.start + 1,
      itemBuilder: (c, i) {
        final n = i + widget.start;
        return TextButton(
          onPressed: widget.enabled(n) ? () => Navigator.pop(c, n) : null,
          style: TextButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 3),
            backgroundColor: n == widget.current
                ? scheme.primaryContainer
                : null,
            foregroundColor: n == widget.current
                ? scheme.onPrimaryContainer
                : null,
          ),
          child: FittedBox(fit: BoxFit.scaleDown, child: Text(widget.label(n))),
        );
      },
    );
  }
}

class _Days extends StatelessWidget {
  const _Days({
    required this.system,
    required this.selected,
    required this.weekly,
    required this.entries,
    required this.onSelected,
    required this.first,
    required this.last,
  });
  final CalendarSystem system;
  final DateTime selected, first, last;
  final bool weekly;
  final List<HomeEntry> entries;
  final ValueChanged<DateTime> onSelected;

  @override
  Widget build(BuildContext context) {
    final locale = Localizations.localeOf(context);
    final fa = locale.languageCode == 'fa';
    final labels = fa
        ? const ['ش', 'ی', 'د', 'س', 'چ', 'پ', 'ج']
        : const ['Mo', 'Tu', 'We', 'Th', 'Fr', 'Sa', 'Su'];
    final part = system.parts(selected);
    // Avoid rescanning every single-date event for each calendar cell.
    final once = <DateTime>{};
    final repeating = <HomeEntry>[];
    for (final entry in entries) {
      if (entry.type == HomeEntryType.birthday ||
          entry.type == HomeEntryType.habit ||
          entry.reminder.repeat != ReminderRepeat.none) {
        repeating.add(entry);
      } else {
        once.add(DateUtils.dateOnly(entry.dateTime));
      }
    }
    final anchor = weekly ? selected : system.date(part.year, part.month, 1);
    final offset = (anchor.weekday - (fa ? 6 : 1)) % 7;
    final days = system.length(part.year, part.month);
    final scheme = Theme.of(context).colorScheme;
    final today = DateUtils.dateOnly(DateTime.now());
    return Column(
      children: [
        const SizedBox(height: 8),
        Row(
          children: [
            for (final label in labels)
              Expanded(
                child: Text(
                  label,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.labelMedium,
                ),
              ),
          ],
        ),
        const SizedBox(height: 6),
        GridView.builder(
          shrinkWrap: true,
          padding: EdgeInsets.zero,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 7,
            mainAxisExtent: 48,
            mainAxisSpacing: 2,
            crossAxisSpacing: 2,
          ),
          itemCount: weekly ? 7 : ((days + offset + 6) ~/ 7) * 7,
          itemBuilder: (c, i) {
            if (!weekly && (i < offset || i >= offset + days)) {
              return const SizedBox.shrink();
            }
            final date = shiftDay(anchor, i - offset);
            final active = DateUtils.isSameDay(date, selected);
            final current = DateUtils.isSameDay(date, today);
            final enabled = !date.isBefore(first) && !date.isAfter(last);
            final holiday = dayEvents(
              date,
              hidden: eventFilter.value,
            ).any((e) => e.$6);
            final ink = active
                ? scheme.onPrimary
                : current
                ? scheme.onPrimaryContainer
                : holiday
                ? scheme.error
                : scheme.onSurface;
            final value = system.parts(date);
            final hasEvents =
                once.contains(DateUtils.dateOnly(date)) ||
                repeating.any((e) => e.occursOn(date));
            return Semantics(
              selected: active,
              button: true,
              enabled: enabled,
              label: localizeDigits(
                '${value.day} ${system.monthName(value.month, fa)} ${value.year}',
                locale,
              ),
              hint: hasEvents ? (fa ? 'دارای برنامه' : 'Has events') : null,
              child: Material(
                borderRadius: BorderRadius.circular(14),
                color: active
                    ? scheme.primary
                    : current
                    ? scheme.primaryContainer
                    : Colors.transparent,
                child: InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: enabled ? () => onSelected(date) : null,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      ExcludeSemantics(
                        child: Text(
                          localizeDigits(value.day, locale),
                          style: TextStyle(
                            color: enabled ? ink : scheme.outline,
                            fontWeight: active || current
                                ? FontWeight.w800
                                : FontWeight.w500,
                          ),
                        ),
                      ),
                      if (hasEvents)
                        Positioned(
                          bottom: 4,
                          child: Icon(
                            Icons.circle,
                            color: active ? scheme.onPrimary : scheme.primary,
                            size: 5,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ],
    );
  }
}

class _SelectedDayAgenda extends StatelessWidget {
  const _SelectedDayAgenda({required this.date, required this.entries});

  final DateTime date;
  final List<HomeEntry> entries;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final locale = Localizations.localeOf(context);
    final items = entries.where((item) => item.occursOn(date)).toList()
      ..sort((a, b) => a.dateTime.compareTo(b.dateTime));
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              locale.languageCode == 'fa' ? 'برنامهٔ روز' : 'Day agenda',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 12),
            if (items.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 18),
                child: Text(
                  locale.languageCode == 'fa'
                      ? 'برای این روز برنامه‌ای ثبت نشده است.'
                      : 'Nothing scheduled for this date.',
                  textAlign: TextAlign.center,
                ),
              )
            else
              for (var index = 0; index < items.length; index++) ...[
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    homeEntryTypeIcon(items[index].type),
                    color: homeEntryTypeColor(
                      items[index].type,
                      Theme.of(context).colorScheme,
                    ),
                  ),
                  title: Text(items[index].title),
                  subtitle: Text(
                    '${localizedTime(items[index].dateTime, locale)} · ${homeEntryTypeLabel(l10n, items[index].type)}',
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () =>
                      items[index].id.contains(':') &&
                          (items[index].details?.startsWith('/') ?? false)
                      ? context.push(items[index].details!)
                      : showEntryDetails(
                          context,
                          items[index],
                          occurrenceDate: date,
                        ),
                ),
                if (index < items.length - 1) const Divider(),
              ],
          ],
        ),
      ),
    );
  }
}
