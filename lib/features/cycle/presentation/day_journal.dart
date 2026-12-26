import '../../calendar/domain/calendar_system.dart';
import 'dart:math' as math;
import 'contexts.dart';
import 'cycle_gate.dart';
import 'cycle_report.dart';
import '../../../core/security/device_gate.dart';
import 'package:flutter/material.dart';
import '../../../core/persistence/drift_entity_repository.dart';
import '../../../core/widgets/calendar_date_picker.dart';
import '../../../core/localization/locale_formatters.dart';
import '../domain/cycle_forecast.dart';
import '../domain/cycle_log.dart';

String journalId(DateTime date) => DateTime.utc(
  date.year,
  date.month,
  date.day,
).toIso8601String().substring(0, 10);
const fields = [
  (
    'flow',
    'شدت خونریزی',
    'Flow',
    Icons.water_drop_outlined,
    0xffdc5779,
    'بدون خونریزی|لکه‌بینی|کم|متوسط|زیاد|بسیار زیاد',
    'None|Spotting|Light|Moderate|Heavy|Very heavy',
  ),
  ('pain', 'شدت درد', 'Pain', Icons.monitor_heart_outlined, 0xffe6825d, '', ''),
  (
    'mood',
    'خلق‌وخو',
    'Mood',
    Icons.mood,
    0xff9465c6,
    'آرام|شاد|حساس|نگران|غمگین|عصبی|پرانرژی|بی‌حوصله',
    'Calm|Happy|Sensitive|Anxious|Sad|Irritable|Energetic|Low',
  ),
  (
    'symptoms',
    'علائم جسمی',
    'Symptoms',
    Icons.health_and_safety_outlined,
    0xff179e90,
    'سردرد|کمردرد|نفخ|تهوع|خستگی|حساسیت سینه|گرفتگی|جوش|سرگیجه|تغییر اشتها',
    'Headache|Back pain|Bloating|Nausea|Fatigue|Breast tenderness|Cramps|Acne|Dizziness|Appetite change',
  ),
  (
    'sleep',
    'کیفیت خواب',
    'Sleep',
    Icons.bedtime_outlined,
    0xff657adc,
    'عالی|خوب|معمولی|ضعیف',
    'Great|Good|Fair|Poor',
  ),
  (
    'energy',
    'سطح انرژی',
    'Energy',
    Icons.bolt,
    0xffc48b22,
    'خیلی کم|کم|معمولی|زیاد|خیلی زیاد',
    'Very low|Low|Moderate|High|Very high',
  ),
  (
    'discharge',
    'ترشحات',
    'Discharge',
    Icons.bubble_chart_outlined,
    0xff349abd,
    'خشک|چسبناک|کرمی|آبکی|کشسان',
    'Dry|Sticky|Creamy|Watery|Stretchy',
  ),
  (
    'weight',
    'وزن',
    'Weight',
    Icons.monitor_weight_outlined,
    0xff539467,
    '',
    '',
  ),
  (
    'medicines',
    'داروها',
    'Medicines',
    Icons.medication_outlined,
    0xffc45b92,
    '',
    '',
  ),
  (
    'notes',
    'یادداشت روزانه',
    'Daily notes',
    Icons.note_alt_outlined,
    0xff997956,
    '',
    '',
  ),
];

class DayJournal extends StatefulWidget {
  const DayJournal({
    super.key,
    required this.logs,
    required this.add,
    this.logOn,
    required this.private,
    this.mode = 0,
    this.configure,
  });
  final List<CycleLog> logs;
  final VoidCallback add;
  final ValueChanged<DateTime>? logOn;
  final bool private;
  final int mode;
  final VoidCallback? configure;
  @override
  State<DayJournal> createState() => _DayJournalState();
}

class _DayJournalState extends State<DayJournal> {
  final repo = DriftEntityRepository();
  static const kind = 'cycle_day';
  DateTime date = DateUtils.dateOnly(DateTime.now());
  Map<String, Object?>? row;
  int generation = 0;
  bool busy = true, failed = false, revealed = false;
  Locale get locale => Localizations.localeOf(context);
  bool get fa => locale.languageCode == 'fa';
  String t(String a, String b) => fa ? a : b;
  String digits(Object n) => localizeDigits(n, locale);
  @override
  void initState() {
    super.initState();
    load(date);
  }

  @override
  void didUpdateWidget(DayJournal oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.private != oldWidget.private) revealed = false;
  }

  Future<void> load(DateTime d) async {
    final seq = ++generation;
    setState(() {
      date = d;
      busy = true;
      failed = false;
      row = null;
    });
    try {
      final data = await repo.loadOne(kind, journalId(d));
      if (mounted && seq == generation) {
        setState(() {
          row = data;
          busy = false;
        });
      }
    } catch (_) {
      if (mounted && seq == generation) {
        setState(() {
          failed = true;
          busy = false;
        });
      }
    }
  }

  Future<void> choose() async {
    final d = await showCalendarDatePicker(
      context,
      initialDate: date,
      firstDate: DateTime(1900),
      lastDate: DateTime.now(),
      calendar: fa ? 'jalali' : 'gregorian',
    );
    if (mounted && d != null) await load(d);
  }

  String label(int i, Object? v) {
    if (v == null) return t('ثبت نشده', 'Not logged');
    if (i == 1) return digits('$v / 10');
    if (i == 7) return digits('$v kg');
    if (i >= 8 || v is List && v.isEmpty) return t('ثبت شده', 'Recorded');
    final names = (fa ? fields[i].$6 : fields[i].$7).split('|');
    return (v is List ? v : [v])
        .map((n) => n is int && n >= 0 && n < names.length ? names[n] : '…')
        .join(fa ? '، ' : ', ');
  }

  Future<void> editSigns() async {
    final key = 'mode.${widget.mode}', base = row;
    final updated = await chooseSigns(
      context,
      widget.mode,
      ((base?[key] as List?) ?? []).whereType<int>().toList(),
    );
    if (updated == null || !mounted) return;
    await commit(base, {key: updated.isEmpty ? null : updated});
  }

  Future<void> edit(int i) async {
    final field = fields[i], key = field.$1, base = row;
    Object? v = base?[key];
    final extras = switch (i) {
      1 => {
        'painWhere': t('محل درد', 'Location'),
        'painType': t('نوع درد', 'Type'),
        'painTime': t('مدت درد', 'Duration'),
      },
      3 => {'symptomOther': t('علائم دیگر', 'Other symptoms')},
      9 => {
        'temperature': t('دمای پایه (°C)', 'Basal temperature (°C)'),
        'ovulationTest': t('نتیجهٔ تست تخمک‌گذاری', 'Ovulation test result'),
      },
      _ => <String, String>{},
    };
    final values = {for (final k in extras.keys) k: base?[k]?.toString() ?? ''};
    final zones = {
      if (base?['zones'] is List) ...(base!['zones'] as List).whereType<int>(),
    };
    final choices = (fa ? field.$6 : field.$7).split('|');
    final symptoms = {if (v is List) ...v.whereType<int>()};
    String? error;
    final accepted = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          scrollable: true,
          title: Text(t(field.$2, field.$3)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(primaryDateLabel(date, locale)),
              const SizedBox(height: 14),
              if (i == 1) ...[
                Text(digits('${v ?? 0} / 10')),
                Slider(
                  min: 0,
                  max: 10,
                  divisions: 10,
                  value: (v as num? ?? 0).toDouble(),
                  onChanged: (x) => set(() => v = x.round()),
                ),
                PainMap(
                  selected: zones,
                  onToggle: (j) => set(() {
                    if (!zones.add(j)) zones.remove(j);
                  }),
                ),
              ] else if (i >= 7)
                TextFormField(
                  initialValue: v?.toString(),
                  maxLines: i == 7 ? 1 : 4,
                  maxLength: i == 7 ? 7 : 2000,
                  keyboardType: i == 7
                      ? const TextInputType.numberWithOptions(decimal: true)
                      : TextInputType.multiline,
                  decoration: InputDecoration(
                    labelText: i == 7 ? 'kg' : t(field.$2, field.$3),
                  ),
                  onChanged: (s) => v = s.trim(),
                )
              else
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    for (int j = 0; j < choices.length; j++)
                      FilterChip(
                        label: Text(choices[j]),
                        selected: i == 3 ? symptoms.contains(j) : v == j,
                        onSelected: (on) => set(() {
                          if (i == 3) {
                            if (on) {
                              symptoms.add(j);
                            } else {
                              symptoms.remove(j);
                            }
                            v = symptoms.toList()..sort();
                          } else {
                            v = j;
                          }
                        }),
                      ),
                  ],
                ),
              for (final entry in extras.entries)
                TextFormField(
                  initialValue: values[entry.key],
                  maxLength: 90,
                  decoration: InputDecoration(labelText: entry.value),
                  onChanged: (s) => values[entry.key] = s.trim(),
                ),
              if (error != null)
                Text(
                  error!,
                  style: TextStyle(color: Theme.of(c).colorScheme.error),
                ),
            ],
          ),
          actions: [
            if (base?[key] != null)
              TextButton(
                onPressed: () {
                  v = null;
                  values.clear();
                  zones.clear();
                  Navigator.pop(c, true);
                },
                child: Text(t('پاک کردن', 'Clear')),
              ),
            TextButton(
              onPressed: () => Navigator.pop(c),
              child: Text(t('لغو', 'Cancel')),
            ),
            FilledButton(
              onPressed: () {
                if (i == 1) v ??= 0;
                if (i == 7) {
                  final n = double.tryParse(
                    toEnglishDigits('$v').replaceAll('٫', '.'),
                  );
                  if (n == null || !n.isFinite || n <= 0) {
                    set(
                      () => error = t('وزن معتبر وارد کنید', 'Invalid weight'),
                    );
                    return;
                  }
                  v = n;
                }
                final extra = values.values.any((e) => e.isNotEmpty);
                if (extra && i == 9 && (v == null || v == '')) {
                  v = t('ثبت شاخص‌ها', 'Measurements');
                }
                if (extra && i == 3) v = symptoms.toList()..sort();
                if (v == null ||
                    v == '' ||
                    i == 3 && symptoms.isEmpty && !extra) {
                  set(() => error = t('یک مقدار وارد کنید', 'Enter a value'));
                  return;
                }
                Navigator.pop(c, true);
              },
              child: Text(t('ذخیره', 'Save')),
            ),
          ],
        ),
      ),
    );
    if (accepted != true || !mounted) return;
    await commit(base, {
      key: v,
      if (i == 1) 'zones': zones.isEmpty ? null : zones.toList(),
      for (final k in extras.keys)
        k: values[k]?.isNotEmpty == true ? values[k] : null,
    });
  }

  Future<void> commit(
    Map<String, Object?>? base,
    Map<String, Object?> changes,
  ) async {
    setState(() => busy = true);
    final id = journalId(date);
    final next = <String, Object?>{...?base, 'id': id, ...changes}
      ..removeWhere((k, x) => x == null);
    if (base == null && next.length == 1) {
      setState(() => busy = false);
      return;
    }
    try {
      await repo.atomic(() async {
        if (base == null) {
          if (await repo.loadOne(kind, id) != null) {
            throw StateError('Concurrent entry');
          }
          await repo.upsert(kind, next);
        } else if (next.length == 1) {
          await repo.deleteFromSnapshot(kind, base);
        } else {
          await repo.updateFromSnapshot(kind, next, base);
        }
      });
      if (mounted) await load(date);
    } catch (_) {
      if (mounted) {
        setState(() => failed = true);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              t('ذخیره نشد، دوباره بارگیری کنید', 'Not saved, reload'),
            ),
          ),
        );
      }
    }
  }

  Future<void> history() async {
    try {
      final rows = await repo.loadAll(kind)
        ..sort((a, b) => a['id'].toString().compareTo(b['id'].toString()));
      if (!mounted) return;
      var months = 3;
      final now = DateTime.now();
      final recent = rows.reversed.toList();
      await showModalBottomSheet<void>(
        context: context,
        showDragHandle: true,
        builder: (c) => StatefulBuilder(
          builder: (c, redraw) {
            final cutoff = journalId(
              DateTime(now.year, now.month - months + 1, 1),
            );
            final days = recent
                .where(
                  (r) =>
                      months == 0 || r['id'].toString().compareTo(cutoff) >= 0,
                )
                .toList();
            final painScores = days.map((e) => e['pain']).whereType<num>();
            final mean = painScores.isEmpty
                ? '—'
                : (painScores.reduce((a, b) => a + b) / painScores.length)
                      .toStringAsFixed(1);
            final bleeding = days
                .where((e) => e['flow'] is int && (e['flow'] as int) > 0)
                .length;
            return ListView.builder(
              itemCount: days.length + 1,
              itemBuilder: (c, i) {
                if (i == 0) {
                  return Column(
                    children: [
                      if (days.isNotEmpty)
                        OutlinedButton.icon(
                          onPressed: () => exportSummary(c, days),
                          icon: const Icon(Icons.picture_as_pdf_outlined),
                          label: Text(t('گزارش PDF', 'PDF summary')),
                        ),
                      Wrap(
                        spacing: 6,
                        children: [
                          for (final n in [3, 6, 12, 0])
                            ChoiceChip(
                              label: Text(
                                n == 0
                                    ? t('همه', 'All')
                                    : t('${digits(n)} ماه', '$n months'),
                              ),
                              selected: n == months,
                              onSelected: (_) => redraw(() => months = n),
                            ),
                        ],
                      ),
                      Text(
                        t(
                          'میانگین درد ${digits(mean)} · روزهای خونریزی ${digits(bleeding)}',
                          'Average pain $mean · $bleeding bleeding days',
                        ),
                      ),
                      ListTile(
                        title: Text(t('گزارش و تاریخچه', 'Journal history')),
                        subtitle: Text(
                          t(
                            '${digits(days.length)} روز ثبت شده · نمودار شدت درد',
                            '${days.length} days · pain scores',
                          ),
                        ),
                      ),
                    ],
                  );
                }
                final record = days[i - 1],
                    d = DateTime.parse(record['id'] as String),
                    pain = record['pain'];
                return ListTile(
                  title: Text(primaryDateLabel(d, locale)),
                  isThreeLine: false,

                  subtitle: pain is num
                      ? LinearProgressIndicator(value: pain / 10)
                      : null,
                  trailing: pain == null ? null : Text(label(1, pain)),
                  onTap: () {
                    Navigator.pop(c);
                    load(d);
                  },
                );
              },
            );
          },
        ),
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(t('خطا در خواندن گزارش', 'Cannot read report')),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final now = DateUtils.dateOnly(DateTime.now());
    final logs =
        widget.logs.where((e) => calendarDays(date, e.startDate) >= 0).toList()
          ..sort((a, b) => a.startDate.compareTo(b.startDate));
    final forecast = CycleForecast.fromLogs(logs);
    final day = logs.isEmpty
        ? null
        : 1 + calendarDays(date, logs.last.startDate);
    final has = forecast?.hasEnoughHistory == true;
    final left = has ? calendarDays(forecast!.start, date) : null;
    final count = has ? forecast!.intervalDays : 0;
    final intervals = [
      for (var i = 1; i < logs.length; i++)
        calendarDays(logs[i].startDate, logs[i - 1].startDate),
    ];
    final estimated =
        has &&
        intervals.reversed.take(6).every((n) => n >= 26 && n <= 32) &&
        day != null &&
        day <= count;
    final start = DateTime(
      date.year,
      date.month,
      date.day - (date.weekday + 1) % 7,
    );
    final hide = widget.private && !revealed;
    final theme = Theme.of(context), scheme = theme.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Card(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(26),
          ),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              children: [
                if (!hide) ...[
                  if (widget.configure != null)
                    TextButton.icon(
                      onPressed: widget.configure,
                      icon: const Icon(Icons.tune),
                      label: Text(
                        fa ? modes[widget.mode].$1 : modes[widget.mode].$2,
                      ),
                    ),
                  if (widget.mode != 0)
                    Padding(
                      padding: const EdgeInsets.all(10),
                      child: Text(
                        t(
                          'برآورد و یادآور دوره در این حالت متوقف است.',
                          'Period estimates and alerts are paused.',
                        ),
                        textAlign: TextAlign.center,
                      ),
                    )
                  else
                    Center(
                      child: CustomPaint(
                        painter: _Ring(
                          count,
                          day ?? 0,
                          forecast?.durationDays ?? 0,
                          scheme.outlineVariant,
                          estimated,
                        ),
                        child: SizedBox.square(
                          dimension: 204,
                          child: Center(
                            child: Padding(
                              padding: const EdgeInsets.all(24),
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(
                                      Icons.spa_outlined,
                                      color: Color(0xffda698e),
                                      size: 30,
                                    ),
                                    Text(
                                      day == null
                                          ? t('چرخهٔ من', 'My cycle')
                                          : t(
                                              'روز ${digits(day)} چرخه',
                                              'Day $day',
                                            ),
                                      style: theme.textTheme.titleLarge,
                                    ),
                                    Text(
                                      has
                                          ? t(
                                              'چرخهٔ تقریبی ${digits(count)} روزه',
                                              'Estimated $count days',
                                            )
                                          : t(
                                              'سوابق کافی نیست',
                                              'Insufficient history',
                                            ),
                                    ),
                                    if (left != null && left >= 0)
                                      Text(
                                        t(
                                          '${digits(left)} روز تا قاعدگی احتمالی',
                                          'Period in ~$left days',
                                        ),
                                        style: TextStyle(color: scheme.primary),
                                      ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  if (estimated)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        t(
                          'فیروزه‌ای · احتمال باروری در روزهای ۸ تا ۱۹\nیاسی · بازهٔ احتمالی تخمک‌گذاری، حدود ۱۰ تا ۱۶ روز پیش از دورهٔ بعد\nتقریبی است. برای پیشگیری از بارداری به این برآورد تکیه نکنید.',
                          'Teal · possible fertile days 8–19\nLilac · possible ovulation ~10–16 days before next period\nEstimates only. Do not rely on these for contraception.',
                        ),
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodySmall,
                      ),
                    ),
                  const SizedBox(height: 6),
                ] else
                  TextButton.icon(
                    icon: const Icon(Icons.visibility_outlined),
                    label: Text(t('نمایش موقت جزئیات', 'Reveal details')),
                    onPressed: () => setState(() => revealed = true),
                  ),
                Row(
                  children: [
                    IconButton(
                      onPressed: date.isAfter(DateTime(1900, 1, 7))
                          ? () => load(
                              DateTime(date.year, date.month, date.day - 7),
                            )
                          : null,
                      icon: const Icon(Icons.chevron_left),
                    ),
                    Expanded(
                      child: TextButton.icon(
                        onPressed: choose,
                        icon: const Icon(Icons.calendar_month_outlined),
                        label: Text(
                          primaryDateLabel(date, locale),
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: calendarDays(now, start) > 6
                          ? () => load(
                              DateTime(
                                    date.year,
                                    date.month,
                                    date.day + 7,
                                  ).isAfter(now)
                                  ? now
                                  : DateTime(
                                      date.year,
                                      date.month,
                                      date.day + 7,
                                    ),
                            )
                          : null,
                      icon: const Icon(Icons.chevron_right),
                    ),
                  ],
                ),
                Row(
                  children: List.generate(7, (i) {
                    final d = DateTime(start.year, start.month, start.day + i),
                        active = DateUtils.isSameDay(d, date);
                    return Expanded(
                      child: TextButton(
                        style: TextButton.styleFrom(
                          padding: EdgeInsets.zero,
                          backgroundColor: active ? scheme.primary : null,
                          foregroundColor: active ? scheme.onPrimary : null,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        onPressed: d.isAfter(now) || d.isBefore(DateTime(1900))
                            ? null
                            : () => load(d),
                        child: Column(
                          children: [
                            Text(
                              (fa
                                  ? ['ش', 'ی', 'د', 'س', 'چ', 'پ', 'ج']
                                  : [
                                      'Sa',
                                      'Su',
                                      'Mo',
                                      'Tu',
                                      'We',
                                      'Th',
                                      'Fr',
                                    ])[i],
                            ),
                            Text(
                              digits(
                                fa ? CalendarSystem.solar.parts(d).day : d.day,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  }),
                ),
              ],
            ),
          ),
        ),
        Row(
          children: [
            Expanded(
              child: Text(
                t('ثبت روزانه', 'Daily log'),
                style: theme.textTheme.titleMedium,
              ),
            ),
            if (!DateUtils.isSameDay(now, date))
              TextButton(
                onPressed: () => load(now),
                child: Text(t('امروز', 'Today')),
              ),
            if (!hide)
              IconButton(
                tooltip: t('تاریخچه', 'History'),
                onPressed: history,
                icon: const Icon(Icons.bar_chart),
              ),
          ],
        ),
        if (failed)
          TextButton(
            onPressed: () => load(date),
            child: Text(t('تلاش دوباره', 'Retry')),
          )
        else if (busy)
          const SizedBox(height: 8)
        else
          LayoutBuilder(
            builder: (c, box) {
              final scale = MediaQuery.textScalerOf(c).scale(14) / 14;
              final cols = box.maxWidth < 320 || scale > 1.3 ? 1 : 2;
              return Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  for (int i = 0; i < fields.length; i++)
                    SizedBox(
                      width: (box.maxWidth - 10 * (cols - 1)) / cols,
                      height: 56 + 30 * scale,
                      child: FilledButton.tonal(
                        style: FilledButton.styleFrom(
                          backgroundColor: scheme.surfaceContainerLow,
                          foregroundColor: scheme.onSurface,
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          side: BorderSide(color: scheme.outlineVariant),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(19),
                          ),
                        ),
                        onPressed: () => edit(i),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    t(fields[i].$2, fields[i].$3),
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  if (!hide)
                                    Text(
                                      label(i, row?[fields[i].$1]),
                                      style: theme.textTheme.bodySmall,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 4),
                            Container(
                              width: 38,
                              height: 38,
                              decoration: BoxDecoration(
                                color: Color(
                                  fields[i].$5,
                                ).withValues(alpha: .14),
                                borderRadius: BorderRadius.circular(14),
                              ),
                              child: Icon(
                                fields[i].$4,
                                color: Color(fields[i].$5),
                                size: 24,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        const SizedBox(height: 12),
        if (!hide && !busy && !failed) ...[
          if (widget.mode > 0 && widget.mode < 5)
            OutlinedButton.icon(
              onPressed: editSigns,
              icon: const Icon(Icons.checklist),
              label: Text(
                t('وضعیت امروز · ', 'Log · ') +
                    (fa ? modes[widget.mode].$1 : modes[widget.mode].$2) +
                    (row?['mode.${widget.mode}'] != null ? ' ✓' : ''),
              ),
            ),
          for (int n = 1; n <= 4; n++)
            if (row?['mode.$n'] is List)
              Text(
                [
                  for (final i in (row!['mode.$n'] as List).whereType<int>())
                    if (i >= 0 && i < signs[(n - 1).clamp(0, 2)].length)
                      fa
                          ? signs[(n - 1).clamp(0, 2)][i].$1
                          : signs[(n - 1).clamp(0, 2)][i].$2,
                ].join(fa ? '، ' : ', '),
                textAlign: TextAlign.center,
              ),
          if (DeviceGate.supported)
            OutlinedButton.icon(
              onPressed: () async {
                if (!CycleGate.enabled.value) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        t(
                          'برای ثبت خصوصی ابتدا قفل چرخه را فعال کنید.',
                          'Enable the cycle lock first.',
                        ),
                      ),
                    ),
                  );
                  return;
                }
                await privateRecord(context, date, journalId(date));
              },
              icon: const Icon(Icons.lock_outline),
              label: Text(t('ثبت خصوصی رابطه', 'Private intimacy log')),
            ),
          const SizedBox(height: 8),
        ],
        FilledButton.icon(
          onPressed: widget.logOn == null
              ? widget.add
              : () => widget.logOn!(date),
          icon: const Icon(Icons.add),
          label: Text(t('ثبت دوره', 'Log period')),
        ),
        if (widget.private && revealed)
          TextButton(
            onPressed: () => setState(() => revealed = false),
            child: Text(t('پنهان کردن', 'Hide')),
          ),
        const SizedBox(height: 12),
      ],
    );
  }
}

class _Ring extends CustomPainter {
  _Ring(this.count, this.day, this.duration, this.base, this.estimated);
  final bool estimated;
  final int count, day, duration;
  final Color base;
  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero), r = size.width / 2 - 9;
    final pen = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 8
      ..color = base;
    if (count < 2 || count > 55) {
      canvas.drawCircle(center, r, pen);
      return;
    }
    final step = math.pi * 2 / count;
    for (int i = 0; i < count; i++) {
      final a = i * step - math.pi / 2;
      pen.color = i < duration
          ? const Color(0xffdc6489)
          : estimated && i >= 7 && i <= 18
          ? const Color(0xff42b8ae)
          : base;
      if (estimated && count - i >= 10 && count - i <= 16) {
        canvas.drawArc(
          Rect.fromCircle(center: center, radius: r - 10),
          a + .03,
          step - .06,
          false,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 4
            ..color = const Color(0xffa78bda),
        );
      }
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: r),
        a + .055,
        step - .11,
        false,
        pen,
      );
      if (i + 1 == day) {
        canvas.drawCircle(
          center + Offset.fromDirection(a + step / 2, r),
          8,
          Paint()..color = const Color(0xffaa395f),
        );
      }
    }
  }

  @override
  bool shouldRepaint(_Ring old) =>
      old.estimated != estimated ||
      old.count != count ||
      old.day != day ||
      old.duration != duration ||
      old.base != base;
}

class PainMap extends StatelessWidget {
  const PainMap({super.key, required this.selected, required this.onToggle});
  final Set<int> selected;
  final ValueChanged<int> onToggle;
  @override
  Widget build(BuildContext c) {
    final fa = Localizations.localeOf(c).languageCode == 'fa';
    final labels = fa
        ? ['سر', 'قفسهٔ سینه', 'شکم', 'لگن', 'کمر', 'ران‌ها']
        : ['Head', 'Chest', 'Abdomen', 'Pelvis', 'Lower back', 'Thighs'];
    const points = [
      Offset(46, 23),
      Offset(46, 75),
      Offset(46, 112),
      Offset(46, 142),
      Offset(150, 109),
      Offset(150, 167),
    ];
    return Column(
      children: [
        Text(fa ? 'محل درد · روبه‌رو و پشت' : 'Pain areas · front and back'),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: SizedBox(
            width: 196,
            height: 222,
            child: Stack(
              children: [
                const Positioned.fill(child: CustomPaint(painter: _Body())),
                for (int n = 0; n < points.length; n++)
                  Positioned(
                    left: points[n].dx - 15,
                    top: points[n].dy - 15,
                    child: Semantics(
                      button: true,
                      selected: selected.contains(n),
                      label: labels[n],
                      child: InkWell(
                        onTap: () => onToggle(n),
                        child: CircleAvatar(
                          radius: 15,
                          backgroundColor: selected.contains(n)
                              ? const Color(0xffad2553)
                              : const Color(0xff446775),
                          child: Text(
                            localizeDigits(n + 1, Localizations.localeOf(c)),
                            style: const TextStyle(color: Colors.white),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        Wrap(
          spacing: 4,
          children: [
            for (int n = 0; n < labels.length; n++)
              FilterChip(
                label: Text(
                  '${localizeDigits(n + 1, Localizations.localeOf(c))} · ${labels[n]}',
                ),
                selected: selected.contains(n),
                onSelected: (_) => onToggle(n),
              ),
          ],
        ),
      ],
    );
  }
}

class _Body extends CustomPainter {
  const _Body();
  @override
  void paint(Canvas c, Size size) {
    final p = Paint()
      ..color = const Color(0xffbecdd1)
      ..strokeCap = StrokeCap.round;
    for (final x in [46.0, 150.0]) {
      c.drawCircle(Offset(x, 23), 19, p);
      p.strokeWidth = 14;
      c.drawLine(Offset(x, 39), Offset(x, 55), p);
      c.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(x - 23, 51, 46, 101),
          const Radius.circular(19),
        ),
        p,
      );
      for (final side in [-1, 1]) {
        p.strokeWidth = 13;
        c.drawLine(Offset(x + 22 * side, 64), Offset(x + 36 * side, 134), p);
        p.strokeWidth = 18;
        c.drawLine(Offset(x + 11 * side, 143), Offset(x + 14 * side, 211), p);
      }
    }
  }

  @override
  bool shouldRepaint(_Body old) => false;
}
