import 'dart:convert';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';
import '../../../core/localization/locale_formatters.dart';
import '../../../core/persistence/drift_entity_repository.dart';
import '../domain/person.dart';
import 'people_controller.dart';

List<Person> parseCards(String raw, Iterable<Person> existing) {
  final seen = <String>{};
  bool accept(Person p) {
    final ids = {
      p.name.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' '),
      if (p.phone != null)
        'tel:${p.phone!.replaceAll(RegExp(r'[^0-9۰-۹]'), '')}',
      if (p.email != null) 'mail:${p.email!.toLowerCase()}',
    }..removeAll(['tel:', 'mail:']);
    if (ids.any(seen.contains)) return false;
    seen.addAll(ids);
    return true;
  }

  for (final p in existing) {
    accept(p);
  }
  final result = <Person>[];
  Map<String, String>? fields;
  for (final line
      in raw.replaceAll(RegExp(r'\r?\n[ \t]'), '').split(RegExp(r'\r?\n'))) {
    final i = line.indexOf(':');
    if (i < 1) continue;
    final tag = line.substring(0, i).toUpperCase(),
        key = tag.split(';').first.split('.').last;
    final value = line
        .substring(i + 1)
        .trim()
        .replaceAll(r'\,', ',')
        .replaceAll(r'\;', ';');
    if (key == 'BEGIN' && value.toUpperCase() == 'VCARD') {
      fields = {};
      continue;
    }
    if (fields == null || value.isEmpty || tag.contains('ENCODING=')) continue;
    if (key != 'END') {
      if ({'FN', 'TEL', 'N', 'EMAIL', 'BDAY'}.contains(key)) {
        fields.putIfAbsent(key, () => value);
      }
      continue;
    }
    final f = fields;
    fields = null;
    if (value.toUpperCase() != 'VCARD') continue;
    final name = f['FN'] ?? (f['N'] ?? '').split(';').reversed.join(' ').trim();
    if (name.isEmpty) continue;
    final s = f['BDAY'] ?? '', unknown = s.startsWith('--');
    final v = (unknown ? '2000${s.substring(2)}' : s).replaceAll('-', '');
    DateTime? day;
    if (RegExp(r'^\d{8}$').hasMatch(v)) {
      final y = int.parse(v.substring(0, 4)),
          m = int.parse(v.substring(4, 6)),
          d = int.parse(v.substring(6)),
          a = DateTime(y, m, d);
      if (y >= 1800 &&
          a.month == m &&
          a.day == d &&
          !a.isAfter(DateTime.now())) {
        day = a;
      }
    }
    final p = Person(
      id: const Uuid().v4(),
      name: name,
      phone: f['TEL']?.replaceFirst(RegExp('^tel:', caseSensitive: false), ''),
      email: f['EMAIL'],
      birthDate: day,
      yearless: unknown && day != null,
    );
    if (accept(p)) result.add(p);
  }
  return result;
}

Future<void> importCards(BuildContext c, WidgetRef ref) async {
  final fa = Localizations.localeOf(c).languageCode == 'fa',
      messenger = ScaffoldMessenger.of(c);
  void info(String a, String b) =>
      messenger.showSnackBar(SnackBar(content: Text(fa ? a : b)));
  try {
    final file = await FilePicker.pickFile();
    if (file == null || !c.mounted) return;
    if (await file.length() > 5 * 1024 * 1024) {
      info('حداکثر ۵ مگابایت', 'Maximum 5 MB');
      return;
    }
    final raw = utf8.decode(await file.readAsBytes());
    if (!c.mounted) return;
    final items = parseCards(raw, ref.read(peopleProvider));
    if (items.isEmpty) {
      info('مخاطب تازه‌ای پیدا نشد', 'No new contacts');
      return;
    }
    final chosen = items.toSet();
    final yes = await showDialog<bool>(
      context: c,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          title: Text(fa ? 'افزودن افراد جدید' : 'Import new contacts'),
          content: SizedBox(
            width: 400,
            height: 360,
            child: ListView.builder(
              itemCount: items.length,
              itemBuilder: (_, i) {
                final p = items[i];
                return CheckboxListTile(
                  title: Text(p.name),
                  subtitle: Text(p.phone ?? p.email ?? ''),
                  value: chosen.contains(p),
                  onChanged: (v) =>
                      set(() => v! ? chosen.add(p) : chosen.remove(p)),
                );
              },
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(fa ? 'لغو' : 'Cancel'),
            ),
            FilledButton(
              onPressed: chosen.isEmpty ? null : () => Navigator.pop(ctx, true),
              child: Text(fa ? 'افزودن' : 'Import'),
            ),
          ],
        ),
      ),
    );
    if (yes != true || !c.mounted) return;
    final db = DriftEntityRepository();
    await db.atomic(() async {
      final all = await db.loadTyped('person', Person.fromJson);
      final allowed = parseCards(raw, all).map((p) => p.name).toSet();
      if (db.incomplete || chosen.any((p) => !allowed.contains(p.name))) {
        throw StateError('Reload');
      }
      for (final p in chosen) {
        await db.upsert('person', p.toJson());
      }
    });
    if (c.mounted) {
      ref.invalidate(peopleProvider);
      info('افراد اضافه شدند', 'Contacts imported');
    }
  } catch (_) {
    info(
      'ورود انجام نشد. فایل vCard با کدگذاری UTF-8 را بررسی کنید.',
      'Check the UTF-8 vCard and try again.',
    );
  }
}

Future<void> gifts(BuildContext c, Person person) async {
  final db = DriftEntityRepository(),
      locale = Localizations.localeOf(c),
      fa = locale.languageCode == 'fa';
  final list = (await db.loadAll(
    'gift',
  )).where((e) => e['personId'] == person.id).toList();
  if (!c.mounted || db.incomplete) return;
  final title = TextEditingController(), price = TextEditingController();
  bool busy = false;
  await showDialog<void>(
    context: c,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) {
        Future<void> save(
          Map<String, Object?> row, {
          bool remove = false,
        }) async {
          if (busy) return;
          set(() => busy = true);
          try {
            if (remove) {
              await db.deleteFromSnapshot('gift', row);
            } else {
              await db.upsert('gift', row);
            }
            if (ctx.mounted) {
              set(() {
                list.removeWhere((e) => e['id'] == row['id']);
                if (!remove) list.add(row);
                title.clear();
                price.clear();
              });
            }
          } catch (_) {
            if (ctx.mounted) {
              ScaffoldMessenger.of(ctx).showSnackBar(
                SnackBar(content: Text(fa ? 'ذخیره نشد' : 'Could not save')),
              );
            }
          } finally {
            if (ctx.mounted) set(() => busy = false);
          }
        }

        return AlertDialog(
          scrollable: true,
          title: Text('${fa ? "هدیه‌ها" : "Gifts"} · ${person.name}'),
          content: SizedBox(
            width: 400,
            child: Column(
              children: [
                TextField(
                  controller: title,
                  decoration: InputDecoration(
                    labelText: fa ? 'هدیه و مناسبت' : 'Gift and occasion',
                  ),
                ),
                TextField(
                  controller: price,
                  decoration: InputDecoration(
                    labelText: fa ? 'هزینه و واحد پول' : 'Cost and currency',
                  ),
                ),
                FilledButton.icon(
                  icon: const Icon(Icons.add),
                  label: Text(fa ? 'افزودن' : 'Add'),
                  onPressed: busy
                      ? null
                      : () {
                          if (title.text.trim().isNotEmpty) {
                            save({
                              'id': const Uuid().v4(),
                              'personId': person.id,
                              'date': DateTime.now().toIso8601String(),
                              'title': title.text.trim(),
                              'cost': price.text.trim(),
                              'bought': false,
                            });
                          }
                        },
                ),
                for (final row in list.reversed)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text('${row["title"]}'),
                    subtitle: Text(
                      localizeDigits(
                        '${primaryDateLabel(DateTime.parse(row["date"] as String), locale)}\n${row["cost"]}',
                        locale,
                      ),
                    ),
                    leading: Checkbox(
                      value: row['bought'] == true,
                      onChanged: busy
                          ? null
                          : (v) => save({...row, 'bought': v}),
                    ),
                    trailing: IconButton(
                      icon: const Icon(Icons.delete_outline),
                      onPressed: busy
                          ? null
                          : () async {
                              final yes = await showDialog<bool>(
                                context: ctx,
                                builder: (d) => AlertDialog(
                                  title: Text('${row["title"]}'),
                                  actions: [
                                    TextButton(
                                      onPressed: () => Navigator.pop(d, true),
                                      child: Text(fa ? 'حذف' : 'Delete'),
                                    ),
                                  ],
                                ),
                              );
                              if (yes == true && ctx.mounted) {
                                await save(row, remove: true);
                              }
                            },
                    ),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(fa ? 'بستن' : 'Close'),
            ),
          ],
        );
      },
    ),
  );
}
