import '../calendar/domain/calendar_system.dart';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../core/localization/locale_formatters.dart';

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
  List<List<String>> poems = [], sayings = [];
  static Future<List<List<String>>>? quotes;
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
    final extra = await (quotes ??= rootBundle
        .loadString('assets/daily/sayings.json')
        .then(
          (raw) => (jsonDecode(raw) as List)
              .map((v) => List<String>.from(v as List))
              .toList(),
        ));
    final p = await SharedPreferences.getInstance();
    if (mounted) {
      setState(() {
        poems = data;
        sayings = extra;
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
    final pool = collection.isEmpty ? bank : collection;
    final item = pool[dailyIndex(widget.today, count, pool.length)];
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
                      if (n == 9) {
                        browseReadings(context, poems, sayings);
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
                              'جست‌وجو در گنجینه',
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
                              'Reading library',
                            ];
                      return [
                        for (int i = 0; i < opts.length; i++)
                          PopupMenuItem(value: i, child: Text(opts[i])),
                      ];
                    },
                  ),
                ],
              ),
              if (isPoem && !simple)
                Couplet(item[0], zoom: zoom)
              else
                Text(
                  item[0],
                  textDirection: TextDirection.rtl,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: simple ? 'Vazirmatn' : 'Marhey',
                    height: simple ? 1.75 : 1.95,
                    fontSize: zoom * (simple ? 18 : 20),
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

class Couplet extends StatelessWidget {
  const Couplet(this.text, {this.zoom = 1, super.key});
  final String text;
  final double zoom;
  @override
  Widget build(BuildContext c) => LayoutBuilder(
    builder: (c, box) {
      final lines = text
          .split('\n')
          .map((x) => x.trim())
          .where((x) => x.isNotEmpty);
      final size = MediaQuery.textScalerOf(c).scale(32 * zoom);
      final style = TextStyle(
        fontFamily: 'Nastaliq',
        fontFamilyFallback: const ['Vazirmatn'],
        fontSize: size,
        fontWeight: FontWeight.normal,
        letterSpacing: 0,
        wordSpacing: 0,
        locale: const Locale('fa'),
        height: 2.25,
        leadingDistribution: TextLeadingDistribution.even,
      );
      double width = 0;
      for (final line in lines) {
        final painter = TextPainter(
          text: TextSpan(text: line, style: style),
          textDirection: TextDirection.rtl,
          maxLines: 1,
        )..layout();
        if (width < painter.width) width = painter.width;
        painter.dispose();
      }
      final ratio = ((box.maxWidth - 44) / (width + 1)).clamp(.01, 1.0);
      final scale = size * ratio;
      final accessible = scale < 19 || (size > 40 && scale < size * .8);
      return Semantics(
        label: text,
        excludeSemantics: true,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 24, 8),
          child: Column(
            children: [
              for (final line in lines)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: Text(
                    line,
                    textDirection: TextDirection.rtl,
                    textAlign: TextAlign.center,
                    textScaler: TextScaler.noScaling,
                    style: style.copyWith(fontSize: accessible ? size : scale),
                  ),
                ),
            ],
          ),
        ),
      );
    },
  );
}

Future<void> browseReadings(
  BuildContext c,
  List<List<String>> poems,
  List<List<String>> quotes,
) async {
  final fa = Localizations.localeOf(c).languageCode == 'fa';
  String normalize(String s) => s
      .replaceAll(RegExp('[\u064B-\u065F\u200c ]'), '')
      .replaceAll('ي', 'ی')
      .replaceAll('ك', 'ک');
  var q = '', author = '';
  bool verse = false;
  await showModalBottomSheet<void>(
    context: c,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) {
        final all = verse ? poems : quotes;
        final subset = all
            .where(
              (a) =>
                  (author == '' || author == a[1]) &&
                  (q.isEmpty || normalize(a.take(3).join(' ')).contains(q)),
            )
            .toList();
        return FractionallySizedBox(
          heightFactor: .92,
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              16,
              14,
              16,
              MediaQuery.viewInsetsOf(ctx).bottom + 8,
            ),
            child: Column(
              children: [
                SegmentedButton<bool>(
                  segments: [
                    ButtonSegment(
                      value: false,
                      label: Text(fa ? 'سخن' : 'Sayings'),
                    ),
                    ButtonSegment(
                      value: true,
                      label: Text(fa ? 'شعر' : 'Poetry'),
                    ),
                  ],
                  selected: {verse},
                  onSelectionChanged: (v) => set(() {
                    verse = v.first;
                    author = '';
                  }),
                ),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        onChanged: (s) => set(() => q = normalize(s)),
                        decoration: InputDecoration(
                          hintText: fa
                              ? 'متن، نام یا منبع'
                              : 'Text, author, source',
                          prefixIcon: const Icon(Icons.search),
                        ),
                      ),
                    ),
                    PopupMenuButton<String>(
                      tooltip: fa ? 'پدیدآورنده' : 'Author',
                      icon: Icon(
                        author.isEmpty
                            ? Icons.filter_alt_outlined
                            : Icons.filter_alt,
                      ),
                      onSelected: (v) => set(() => author = v),
                      itemBuilder: (_) => [
                        for (final n in {'', ...all.map((a) => a[1])})
                          PopupMenuItem(
                            value: n,
                            child: Text(n.isEmpty ? (fa ? 'همه' : 'All') : n),
                          ),
                      ],
                    ),
                  ],
                ),
                Text(
                  localizeDigits(
                    '${subset.length}  $author',
                    Localizations.localeOf(ctx),
                  ),
                ),
                Expanded(
                  child: ListView.builder(
                    itemCount: subset.length,
                    itemBuilder: (ctx, i) {
                      final a = subset[i];
                      return Card(
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(
                            children: [
                              if (verse)
                                Couplet(a[0])
                              else
                                Text(
                                  a[0],
                                  textDirection: TextDirection.rtl,
                                  textAlign: TextAlign.center,
                                ),
                              Row(
                                children: [
                                  Expanded(
                                    child: TextButton(
                                      onPressed: () => launchUrl(
                                        Uri.parse(a[3]),
                                        mode: LaunchMode.externalApplication,
                                      ),
                                      child: Text(
                                        '${a[1]} · ${a[2]}',
                                        textAlign: TextAlign.center,
                                        style: const TextStyle(fontSize: 12),
                                      ),
                                    ),
                                  ),
                                  IconButton(
                                    onPressed: () => Clipboard.setData(
                                      ClipboardData(text: a.join('\n')),
                                    ),
                                    icon: const Icon(Icons.copy_outlined),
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
          ),
        );
      },
    ),
  );
}
