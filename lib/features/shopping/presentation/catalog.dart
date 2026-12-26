import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../domain/shopping_list.dart';
import '../../../core/localization/locale_formatters.dart';

typedef Grocery = ({
  String title,
  String alt,
  String unit,
  String category,
  int group,
});
List<Grocery> parseCatalog(String raw, bool fa) {
  final rows = <Grocery>[];
  for (final line in raw.trim().split('\n')) {
    final f = line.trim().split('|'), a = f[4].split(','), b = f[5].split(',');
    final group = rows.length ~/ 15;
    for (int i = 0; i < a.length; i++) {
      rows.add((
        title: fa ? a[i] : b[i],
        alt: fa ? b[i] : a[i],
        category: f[fa ? 0 : 1],
        unit: a[i] == 'تخم‌مرغ' ? (fa ? 'عدد' : 'item') : f[fa ? 2 : 3],
        group: group,
      ));
    }
  }
  return rows;
}

String groceryKey(String s) => s
    .toLowerCase()
    .replaceAll('ي', 'ی')
    .replaceAll('ك', 'ک')
    .replaceAll(RegExp(r'[\s‌-]'), '');
Future<List<Grocery>?> catalog(
  BuildContext context,
  List<ShoppingListData> history,
  ShoppingListData current,
) async {
  final fa = Localizations.localeOf(context).languageCode == 'fa';
  final all = parseCatalog(
    await rootBundle.loadString('assets/daily/grocery.txt'),
    fa,
  );
  final prefs = await SharedPreferences.getInstance(),
      favs = prefs.getStringList('shopping.star') ?? [];
  final hidden = prefs.getStringList('shopping.catalog.hidden') ?? [];
  final names = all.expand((g) => [g.title, g.alt]).map(groceryKey).toSet();
  final freq = <String, int>{};
  for (final list in history) {
    for (final item in list.items) {
      final key = groceryKey(item.title);
      freq[key] = (freq[key] ?? 0) + 1;
      if (names.add(key)) {
        all.add((
          title: item.title,
          alt: item.title,
          unit: item.unit ?? '',
          category: fa ? 'شخصی' : 'Custom',
          group: 20,
        ));
      }
    }
  }
  final icons = [
    Icons.bakery_dining,
    Icons.icecream,
    Icons.egg,
    Icons.apple,
    Icons.eco,
    Icons.grain,
    Icons.spa,
    Icons.kitchen,
    Icons.local_cafe,
    Icons.cookie,
    Icons.forest,
    Icons.ac_unit,
    Icons.cleaning_services,
    Icons.soap,
    Icons.house,
    Icons.soup_kitchen,
    Icons.child_care,
    Icons.pets,
    Icons.edit,
    Icons.directions_car,
    Icons.star,
  ];
  final baskets = fa
      ? ['روزانه', 'هفتگی', 'ماهانه', 'مهمانی', 'سفر']
      : ['Daily', 'Weekly', 'Monthly', 'Party', 'Travel'];
  const presets = [
    [0, 15, 43, 63],
    [1, 7, 18, 30, 45, 60, 61, 62, 64],
    [7, 14, 75, 90, 105, 107, 108, 122, 180, 210],
    [30, 46, 47, 131, 135, 150, 230],
    [4, 120, 139, 145, 210, 240],
  ];
  final existing = current.items.map((e) => groceryKey(e.title)).toSet();
  bool has(Grocery g) =>
      existing.contains(groceryKey(g.title)) ||
      existing.contains(groceryKey(g.alt));
  final selected = <Grocery>{};
  var q = '', filter = '', stars = false;
  int score(Grocery e) =>
      (freq[groceryKey(e.title)] ?? 0) + (favs.contains(e.title) ? 9999 : 0);
  if (!context.mounted) return null;
  return showModalBottomSheet<List<Grocery>>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (c) => StatefulBuilder(
      builder: (c, set) {
        final list =
            all
                .where(
                  (g) =>
                      !hidden.contains(g.title) &&
                      (!stars || favs.contains(g.title)) &&
                      (filter.isEmpty || g.category == filter) &&
                      groceryKey('${g.title} ${g.alt}').contains(q),
                )
                .toList()
              ..sort((a, b) => score(b).compareTo(score(a)));
        return Padding(
          padding: EdgeInsets.fromLTRB(
            16,
            12,
            16,
            MediaQuery.viewInsetsOf(c).bottom + 12,
          ),
          child: SizedBox(
            height: MediaQuery.sizeOf(c).height * .82,
            child: SafeArea(
              child: Column(
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          onChanged: (s) => set(() => q = groceryKey(s)),
                          decoration: InputDecoration(
                            prefixIcon: const Icon(Icons.search),
                            hintText: fa ? 'جست‌وجوی کالا' : 'Find an item',
                          ),
                        ),
                      ),
                      IconButton(
                        onPressed: () => set(() => stars = !stars),
                        icon: Icon(stars ? Icons.star : Icons.star_border),
                      ),
                      PopupMenuButton<int>(
                        tooltip: fa ? 'سبدهای آماده' : 'Baskets',
                        icon: const Icon(Icons.shopping_basket_outlined),
                        itemBuilder: (_) => [
                          for (int i = 0; i < baskets.length; i++)
                            PopupMenuItem(value: i, child: Text(baskets[i])),
                        ],
                        onSelected: (i) => set(
                          () => selected.addAll(
                            presets[i].map((j) => all[j]).where((e) => !has(e)),
                          ),
                        ),
                      ),
                    ],
                  ),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (final group in {'', ...all.map((g) => g.category)})
                          Padding(
                            padding: const EdgeInsets.all(3),
                            child: ChoiceChip(
                              label: Text(
                                group.isEmpty ? (fa ? 'همه' : 'All') : group,
                              ),
                              selected: filter == group,
                              onSelected: (_) => set(() => filter = group),
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (hidden.isNotEmpty)
                    TextButton(
                      onPressed: () {
                        set(() => hidden.clear());
                        prefs.remove('shopping.catalog.hidden');
                      },
                      child: Text(
                        fa
                            ? 'بازگرداندن اقلام پنهان'
                            : 'Restore hidden products',
                      ),
                    ),
                  Expanded(
                    child: ListView.builder(
                      itemCount: list.length,
                      itemBuilder: (c, i) {
                        final g = list[i], locked = has(g);
                        return ListTile(
                          onLongPress: () async {
                            final yes = await showDialog<bool>(
                              context: c,
                              builder: (ctx) => AlertDialog(
                                title: Text(g.title),
                                content: Text(
                                  fa
                                      ? 'این قلم از بانک خرید پنهان شود؟ فهرست‌های قبلی دست‌نخورده می‌مانند.'
                                      : 'Hide from catalog? Existing lists are unaffected.',
                                ),
                                actions: [
                                  TextButton(
                                    onPressed: () => Navigator.pop(ctx, false),
                                    child: Text(fa ? 'لغو' : 'Cancel'),
                                  ),
                                  FilledButton(
                                    onPressed: () => Navigator.pop(ctx, true),
                                    child: Text(fa ? 'پنهان کردن' : 'Hide'),
                                  ),
                                ],
                              ),
                            );
                            if (yes == true && c.mounted) {
                              set(() {
                                hidden.add(g.title);
                                selected.remove(g);
                              });
                              await prefs.setStringList(
                                'shopping.catalog.hidden',
                                hidden,
                              );
                            }
                          },
                          leading: Icon(
                            icons[g.group],
                            color: Colors
                                .primaries[g.group % Colors.primaries.length],
                          ),
                          title: Text(g.title),
                          subtitle: Text(g.unit),
                          onTap: locked
                              ? null
                              : () => set(() {
                                  if (!selected.add(g)) {
                                    selected.remove(g);
                                  }
                                }),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                icon: Icon(
                                  favs.contains(g.title)
                                      ? Icons.star
                                      : Icons.star_border,
                                ),
                                onPressed: () {
                                  set(() {
                                    if (!favs.remove(g.title)) {
                                      favs.add(g.title);
                                    }
                                  });
                                  prefs.setStringList('shopping.star', favs);
                                },
                              ),
                              Icon(
                                locked
                                    ? Icons.done_all
                                    : selected.contains(g)
                                    ? Icons.check_box
                                    : Icons.check_box_outline_blank,
                                color: locked
                                    ? Theme.of(c).disabledColor
                                    : null,
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                  FilledButton(
                    onPressed: selected.isEmpty
                        ? null
                        : () => Navigator.pop(c, selected.toList()),
                    child: Text(
                      fa
                          ? 'افزودن ${localizeDigits(selected.length, const Locale('fa'))} قلم'
                          : 'Add ${selected.length} items',
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    ),
  );
}

Future<ShoppingItemData?> editItem(
  BuildContext context,
  ShoppingItemData item,
) async {
  final fa = Localizations.localeOf(context).languageCode == 'fa';
  final values = [
    item.title,
    (item.quantity ?? 1).toString(),
    item.unit ?? '',
    item.price?.toString() ?? '',
  ];
  final labels = fa
      ? ['نام کالا', 'مقدار', 'واحد', 'قیمت واحد']
      : ['Product', 'Quantity', 'Unit', 'Unit price'];
  final key = GlobalKey<FormState>();
  return showDialog<ShoppingItemData>(
    context: context,
    builder: (c) => AlertDialog(
      scrollable: true,
      title: Text(item.title),
      content: Form(
        key: key,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (int i = 0; i < 4; i++)
              TextFormField(
                initialValue: values[i],
                decoration: InputDecoration(labelText: labels[i]),
                onChanged: (v) =>
                    values[i] = toEnglishDigits(v.trim()).replaceAll('٫', '.'),
                validator: (_) {
                  if (i == 2 || (i == 3 && values[i].isEmpty)) return null;
                  final n = double.tryParse(values[i]);
                  if (i == 0
                      ? values[i].isEmpty
                      : n == null ||
                            !n.isFinite ||
                            n <= 0 ||
                            n > 1000000000000) {
                    return fa ? 'مقدار نامعتبر' : 'Invalid value';
                  }
                  return null;
                },
              ),
          ],
        ),
      ),
      actions: [
        FilledButton(
          onPressed: () {
            if (key.currentState!.validate()) {
              Navigator.pop(
                c,
                ShoppingItemData(
                  id: item.id,
                  title: values.first,
                  checked: item.checked,
                  quantity: double.parse(values[1]),
                  unit: values[2],
                  price: double.tryParse(values[3]),
                ),
              );
            }
          },
          child: Text(fa ? 'ذخیره' : 'Save'),
        ),
      ],
    ),
  );
}
