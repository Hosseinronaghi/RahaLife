import '../calendar/domain/calendar_system.dart';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../core/localization/locale_formatters.dart';

const sayings = [
  [
    'مال از بهر آسایش عمر است نه عمر از بهر گرد کردن مال.',
    'سعدی',
    'گلستان · باب هشتم، حکمت ۱',
    'https://ganjoor.net/saadi/golestan/gbab8/sh1',
  ],
  [
    'در میان کارهایی که می‌کنیم، برخی در اختیار ما هستند و برخی نیستند.',
    'اپیکتتوس',
    'ترجمهٔ آزاد · دست‌نامه، بند ۱',
    'https://classics.mit.edu/Epictetus/epicench.html',
  ],
  [
    'آدمیان از داوری خود دربارهٔ رویدادها آشفته می‌شوند.',
    'اپیکتتوس',
    'ترجمهٔ آزاد · دست‌نامه، بند ۵',
    'https://classics.mit.edu/Epictetus/epicench.html',
  ],
  [
    'زندگیِ نیازموده ارزش زیستن ندارد.',
    'سقراط',
    'ترجمهٔ آزاد · دفاعیهٔ افلاطون، ۳۸الف',
    'https://classics.mit.edu/Plato/apology.html',
  ],
  [
    'همهٔ آدمیان به سرشت خود خواهان دانستن‌اند.',
    'ارسطو',
    'ترجمهٔ آزاد · مابعدالطبیعه، کتاب اول، ۹۸۰الف',
    'https://classics.mit.edu/Aristotle/metaphysics.1.i.html',
  ],
  [
    'هر هنری و هر پژوهشی در پی خیری است.',
    'ارسطو',
    'ترجمهٔ آزاد · اخلاق نیکوماخوس، کتاب اول، ۱۰۹۴الف',
    'https://classics.mit.edu/Aristotle/nicomachaen.1.i.html',
  ],
  [
    'دیگر از اینکه انسان خوب چگونه باید باشد سخن مگو، خود چنین باش.',
    'مارکوس اورلیوس',
    'ترجمهٔ آزاد · تأملات، ۱۰٫۱۶',
    'https://classics.mit.edu/Antoninus/meditations.10.ten.html',
  ],
];
int dailyIndex(DateTime d, int turn, int count) =>
    (DateTime.utc(
              d.year,
              d.month,
              d.day,
            ).difference(DateTime.utc(2026)).inDays *
            4 +
        turn) %
    count;

class DailyCard extends StatefulWidget {
  const DailyCard({super.key, required this.today});
  final DateTime today;
  @override
  State<DailyCard> createState() => _Daily();
}

class _Daily extends State<DailyCard> {
  static Future<List<List<String>>>? bank;
  List<List<String>> poems = [];
  SharedPreferences? prefs;
  String get key =>
      'saying.${widget.today.year}-${widget.today.month}-${widget.today.day}';
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    final data = await (bank ??= rootBundle
        .loadString('assets/daily/poems.json')
        .then(
          (s) => (jsonDecode(s) as List)
              .map((v) => List<String>.from(v as List))
              .toList(),
        ));
    final p = await SharedPreferences.getInstance();
    if (mounted) {
      setState(() {
        poems = data;
        prefs = p;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = prefs;
    if (p == null || poems.isEmpty) return const SizedBox.shrink();
    final locale = Localizations.localeOf(context),
        fa = locale.languageCode == 'fa';
    String t(String a, String b) => fa ? a : b;
    final count = p.getInt(key) ?? 0, mode = p.getInt('words.mode') ?? 0;
    final simple = p.getBool('words.simple') ?? false;
    final isPoem = mode == 1 || (mode == 0 && count != 2);
    final zoom = p.getDouble('words.zoom') ?? 1.0;
    final bank = isPoem ? poems : sayings;
    final solar = CalendarSystem.solar.parts(widget.today);
    final poet = const {
      201: 'سعدی',
      228: 'خیام',
      708: 'مولانا',
      720: 'حافظ',
    }[solar.month * 100 + solar.day];
    final collection = isPoem && poet != null
        ? bank.where((v) => v[1] == poet).toList()
        : bank;
    final item = collection[dailyIndex(widget.today, count, collection.length)];
    final text = '${item[0]}\n${item[1]} — ${item[2]}';
    final favs = p.getStringList('words.favs') ?? [],
        liked = favs.contains(text);
    Future<void> update(Future<bool> result) async {
      await result;
      if (mounted) setState(() {});
    }

    if (mode == 3) {
      return Align(
        alignment: AlignmentDirectional.centerEnd,
        child: TextButton(
          onPressed: () => update(p.setInt('words.mode', 0)),
          child: Text(t('نمایش سخن روز', 'Show daily reading')),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 2, 12, 10),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      t('سخن روز', 'Persian reading'),
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                  ),
                  Text(localizeDigits('${count + 1}/4', locale)),
                  IconButton(
                    tooltip: t('بعدی', 'Next'),
                    onPressed: count >= 3
                        ? null
                        : () => update(p.setInt(key, count + 1)),
                    icon: const Icon(Icons.refresh),
                  ),
                  IconButton(
                    tooltip: t('علاقه‌مندی', 'Favorite'),
                    onPressed: () => update(
                      p.setStringList(
                        'words.favs',
                        liked ? (favs..remove(text)) : [...favs, text],
                      ),
                    ),
                    icon: Icon(liked ? Icons.favorite : Icons.favorite_outline),
                  ),
                  PopupMenuButton<int>(
                    onSelected: (n) {
                      if (n < 4) {
                        update(p.setInt('words.mode', n));
                      }
                      if (n == 4) {
                        update(p.setBool('words.simple', !simple));
                      }
                      if (n == 5) {
                        Clipboard.setData(ClipboardData(text: text));
                      }
                      if (n == 6) {
                        SharePlus.instance.share(ShareParams(text: text));
                      }
                      if (n == 8) {
                        update(
                          p.setDouble(
                            'words.zoom',
                            zoom >= 1.2
                                ? 0.85
                                : zoom < 1
                                ? 1.0
                                : 1.2,
                          ),
                        );
                      }
                      if (n == 7) {
                        showDialog<void>(
                          context: context,
                          builder: (c) => SimpleDialog(
                            title: Text(t('علاقه‌مندی‌ها', 'Favorites')),
                            children: [
                              if (favs.isEmpty)
                                Center(child: Text(t('خالی', 'Empty'))),
                              for (final f in favs)
                                ListTile(
                                  title: Text(f),
                                  onTap: () =>
                                      Clipboard.setData(ClipboardData(text: f)),
                                ),
                            ],
                          ),
                        );
                      }
                    },
                    itemBuilder: (_) {
                      final opts = fa
                          ? [
                              'ترکیبی',
                              'فقط شعر',
                              'فقط سخن',
                              'جمع کردن کارت',
                              'تغییر قلم',
                              'کپی',
                              'اشتراک‌گذاری',
                              'علاقه‌مندی‌ها',
                              'اندازهٔ متن',
                            ]
                          : [
                              'Both',
                              'Poems',
                              'Quotes',
                              'Collapse',
                              'Toggle font',
                              'Copy',
                              'Share',
                              'Favorites',
                              'Text size',
                            ];
                      return [
                        for (int i = 0; i < opts.length; i++)
                          PopupMenuItem(value: i, child: Text(opts[i])),
                      ];
                    },
                  ),
                ],
              ),
              Text(
                item[0],
                textDirection: TextDirection.rtl,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontFamily: simple
                      ? 'Vazirmatn'
                      : isPoem
                      ? 'Nastaliq'
                      : 'Marhey',
                  height: simple
                      ? 1.7
                      : isPoem
                      ? 2.35
                      : 1.9,
                  fontSize:
                      zoom *
                      (simple
                          ? 18
                          : isPoem
                          ? 25
                          : 20),
                ),
              ),
              TextButton(
                onPressed: () => launchUrl(
                  Uri.parse(item[3]),
                  mode: LaunchMode.externalApplication,
                ),
                child: Text.rich(
                  TextSpan(
                    text: '${item[1]}  ',
                    style: const TextStyle(fontSize: 12),
                    children: [
                      TextSpan(
                        text: item[2],
                        style: const TextStyle(fontSize: 11),
                      ),
                    ],
                  ),
                  textAlign: TextAlign.center,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
