import 'package:drift/drift.dart' hide Column;
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import '../../../core/security/device_gate.dart';
import '../../../core/database/database_provider.dart';
import '../../../core/persistence/drift_entity_repository.dart';
import '../../../core/localization/locale_formatters.dart';
import '../domain/cycle_mode.dart';

final contextProvider = StreamProvider<CycleContext>(
  (ref) =>
      (appDatabase.select(appDatabase.entityDocuments)..where(
            (r) =>
                r.entityType.equals('cycle_mode') &
                r.id.equals('current') &
                r.deletedAt.isNull(),
          ))
          .watchSingleOrNull()
          .map(
            (v) => v == null
                ? const CycleContext()
                : CycleContext.read(jsonDecode(v.payloadJson)),
          ),
);
const modes = [
  ('پیگیری معمول', 'Regular tracking'),
  ('بارداری', 'Pregnancy'),
  ('پس از زایمان', 'Postpartum'),
  ('گذار به یائسگی', 'Perimenopause'),
  ('یائسگی', 'Menopause'),
  ('فقط ثبت روزانه', 'Journal only'),
];
Future<void> chooseContext(BuildContext c, CycleContext current) async {
  final fa = Localizations.localeOf(c).languageCode == 'fa';
  final value = await showDialog<int>(
    context: c,
    builder: (ctx) => SimpleDialog(
      title: Text(fa ? 'حالت پیگیری' : 'Tracking mode'),
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 22),
          child: Text(
            fa
                ? 'در همهٔ حالت‌ها جز پیگیری معمول، برآوردها و یادآورهای مبتنی بر آن‌ها متوقف می‌شوند. سوابق باقی می‌مانند. با بازگشت، برآوردها از سوابق تازه شروع می‌شوند.'
                : 'Only regular tracking uses estimates and related reminders. History stays intact. Switching back starts a fresh estimate window.',
          ),
        ),
        for (int n = 0; n < modes.length; n++)
          ListTile(
            leading: Icon(
              n == current.mode
                  ? Icons.radio_button_checked
                  : Icons.radio_button_off,
            ),
            title: Text(fa ? modes[n].$1 : modes[n].$2),
            onTap: () => Navigator.pop(ctx, n),
          ),
      ],
    ),
  );
  if (value == null || value == current.mode) return;
  final repo = DriftEntityRepository();
  try {
    final now = DateUtils.dateOnly(DateTime.now());
    await repo.atomic(() async {
      final before = await repo.loadOne('cycle_mode', 'current');
      if (before != null && before['mode'] != current.mode) {
        throw StateError('Reload');
      }
      final updated = <String, Object?>{
        'id': 'current',
        'mode': value,
        'since': now.toIso8601String(),
      };
      if (before == null) {
        await repo.upsert('cycle_mode', updated);
      } else {
        await repo.updateFromSnapshot('cycle_mode', updated, before);
      }
    });
  } catch (_) {
    if (c.mounted) {
      ScaffoldMessenger.of(c).showSnackBar(
        SnackBar(
          content: Text(fa ? 'تغییر حالت ذخیره نشد' : 'Could not save mode'),
        ),
      );
    }
  }
}

const signs = [
  [
    ('تهوع', 'Nausea'),
    ('تغییر اشتها', 'Appetite change'),
    ('خستگی', 'Fatigue'),
    ('تغییر خواب', 'Sleep change'),
  ],
  [
    ('استراحت', 'Rest'),
    ('شیردهی', 'Feeding'),
    ('تغییر خلق', 'Mood change'),
    ('نیاز به کمک', 'Need support'),
  ],
  [
    ('گرگرفتگی', 'Hot flashes'),
    ('تعریق شبانه', 'Night sweats'),
    ('تغییر خواب', 'Sleep change'),
    ('تغییر خلق', 'Mood change'),
    ('خشکی', 'Dryness'),
  ],
];
Future<List<int>?> chooseSigns(
  BuildContext c,
  int mode,
  List<int> previous,
) async {
  final fa = Localizations.localeOf(c).languageCode == 'fa';
  final opts = signs[(mode - 1).clamp(0, 2)];
  final selected = previous.toSet();
  return showDialog<List<int>>(
    context: c,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, redraw) => AlertDialog(
        title: Text(fa ? modes[mode].$1 : modes[mode].$2),
        scrollable: true,
        content: Wrap(
          spacing: 6,
          children: [
            for (int j = 0; j < opts.length; j++)
              FilterChip(
                label: Text(fa ? opts[j].$1 : opts[j].$2),
                selected: selected.contains(j),
                onSelected: (v) => redraw(() {
                  if (v) {
                    selected.add(j);
                  } else {
                    selected.remove(j);
                  }
                }),
              ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(fa ? 'لغو' : 'Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, selected.toList()),
            child: Text(fa ? 'ذخیره' : 'Save'),
          ),
        ],
      ),
    ),
  );
}

Future<void> privateRecord(BuildContext c, DateTime day, String id) async {
  const vault = FlutterSecureStorage();
  final locale = Localizations.localeOf(c), fa = locale.languageCode == 'fa';
  String t(String a, String b) => fa ? a : b;
  void message(String s) {
    if (c.mounted) {
      ScaffoldMessenger.of(c).showSnackBar(SnackBar(content: Text(s)));
    }
  }

  if (!DeviceGate.supported || !await DeviceGate.authenticate()) {
    message(t('تأیید هویت دستگاه لازم است', 'Device authentication required'));
    return;
  }
  if (!c.mounted || ModalRoute.of(c)?.isCurrent == false) return;
  try {
    await DeviceGate.protectKey(true);
    final key = 'private.intimacy.v1.$id';
    final old = await vault.read(key: key);
    if (!c.mounted) return;
    int? choice = old == null ? null : int.parse(old);
    final labels = fa
        ? ['رابطه با محافظت', 'رابطه بدون محافظت', 'ثبت رابطه بدون جزئیات']
        : ['Protected', 'Unprotected', 'Without details'];
    final answer = await showDialog<int>(
      context: c,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          scrollable: true,
          title: Text(t('ثبت خصوصی رابطه', 'Private intimacy log')),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(primaryDateLabel(day, locale)),
              Text(
                t(
                  'فقط در فضای امن همین دستگاه ذخیره می‌شود. در پشتیبان رها، همگام‌سازی و گزارش PDF قرار نمی‌گیرد.',
                  'Stored in device secure storage only. Excluded from Raha backups, sync and PDF.',
                ),
              ),
              for (int n = 0; n < labels.length; n++)
                ListTile(
                  leading: Icon(
                    choice == n
                        ? Icons.radio_button_checked
                        : Icons.radio_button_off,
                  ),
                  onTap: () => set(() => choice = n),
                  title: Text(labels[n]),
                ),
            ],
          ),
          actions: [
            if (old != null)
              TextButton(
                onPressed: () => Navigator.pop(ctx, -1),
                child: Text(t('حذف', 'Delete')),
              ),
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(t('لغو', 'Cancel')),
            ),
            FilledButton(
              onPressed: choice == null
                  ? null
                  : () => Navigator.pop(ctx, choice),
              child: Text(t('ذخیره', 'Save')),
            ),
          ],
        ),
      ),
    );
    if (answer == null || !c.mounted) return;
    if (answer < 0) {
      final ok = await showDialog<bool>(
        context: c,
        builder: (ctx) => AlertDialog(
          title: Text(
            t(
              'ثبت خصوصی این روز حذف شود؟',
              'Delete private entry for this day?',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(t('لغو', 'Cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(t('حذف', 'Delete')),
            ),
          ],
        ),
      );
      if (ok != true) return;
      await vault.delete(key: key);
    } else {
      await vault.write(key: key, value: '$answer');
    }
    message(t('تغییر ذخیره شد', 'Change saved'));
  } catch (_) {
    message(t('فضای امن در دسترس نیست', 'Secure storage unavailable'));
  }
}
