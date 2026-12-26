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
  final aliases = <Grocery, String>{};
  final prefsKey = 'shopping.custom.${fa ? 'fa' : 'en'}';
  final custom = prefs.getStringList(prefsKey) ?? [];
  final original = List<Grocery>.of(all);
  for (final n in custom) {
    original.add((
      title: n,
      alt: n,
      unit: '',
      category: fa ? 'شخصی' : 'Custom',
      group: 20,
    ));
  }
  final art = <Grocery, int>{};
  void apply(int i) {
    final g = original[i];
    final spec = prefs.getStringList('$prefsKey.${g.title}');
    final row = spec == null || spec.length != 3
        ? g
        : (
            title: spec[0],
            alt: g.alt,
            unit: spec[1],
            category: g.category,
            group: g.group,
          );
    if (i < all.length) {
      all[i] = row;
    } else {
      all.add(row);
    }
    aliases[row] = g.title;
    art[row] = (spec?.length == 3 ? int.tryParse(spec![2]) : null) ?? g.group;
  }

  for (int i = 0; i < original.length; i++) {
    apply(i);
  }
  final names = all.expand((g) => [g.title, g.alt]).map(groceryKey).toSet()
    ..addAll(aliases.values.map(groceryKey));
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
  original.addAll(all.skip(original.length));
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
  final existing = current.items.map((e) => groceryKey(e.title)).toSet();
  bool has(Grocery g) =>
      existing.contains(groceryKey(g.title)) ||
      existing.contains(groceryKey(g.alt)) ||
      existing.contains(groceryKey(aliases[g] ?? g.title));
  final selected = <Grocery>{};
  Future<void> edit(BuildContext c, StateSetter set, Grocery? old) async {
    final index = old == null ? -1 : all.indexOf(old);
    final source = index >= 0 && index < original.length
        ? original[index]
        : old;
    var name = old?.title ?? '',
        unit = old?.unit ?? '',
        icon = art[old] ?? old?.group ?? 20;
    final result = await showDialog<int>(
      context: c,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, rebuild) {
          final key = groceryKey(name);
          final ok =
              key.isNotEmpty &&
              !all.any(
                (row) =>
                    row != old &&
                    [
                      row.title,
                      row.alt,
                      aliases[row] ?? '',
                    ].map(groceryKey).contains(key),
              );
          return AlertDialog(
            scrollable: true,
            title: Text(fa ? 'ویرایش بانک خرید' : 'Edit catalog'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  initialValue: name,
                  maxLength: 60,
                  onChanged: (s) => rebuild(() => name = s.trim()),
                  decoration: InputDecoration(
                    labelText: fa ? 'نام کالا' : 'Item',
                    errorText: key.isNotEmpty && !ok
                        ? (fa ? 'تکراری' : 'Duplicate')
                        : null,
                  ),
                ),
                TextFormField(
                  initialValue: unit,
                  maxLength: 20,
                  onChanged: (s) => unit = s.trim(),
                  decoration: InputDecoration(labelText: fa ? 'واحد' : 'Unit'),
                ),
                Wrap(
                  children: [
                    for (int i = 0; i < icons.length; i++)
                      IconButton(
                        isSelected: i == icon,
                        style: i == icon
                            ? IconButton.styleFrom(
                                backgroundColor: Theme.of(
                                  ctx,
                                ).colorScheme.secondaryContainer,
                              )
                            : null,
                        onPressed: () => rebuild(() => icon = i),
                        icon: Icon(icons[i]),
                      ),
                  ],
                ),
              ],
            ),
            actions: [
              if (source != null && index < original.length)
                TextButton(
                  onPressed: () => Navigator.pop(ctx, 0),
                  child: Text(fa ? 'بازنشانی' : 'Reset'),
                ),
              FilledButton(
                onPressed: ok ? () => Navigator.pop(ctx, 1) : null,
                child: Text(fa ? 'ذخیره' : 'Save'),
              ),
            ],
          );
        },
      ),
    );
    if (result == null || !c.mounted) return;
    final base =
        source ??
        (
          title: name,
          alt: name,
          unit: '',
          category: fa ? 'شخصی' : 'Custom',
          group: 20,
        );
    final id = '$prefsKey.${base.title}';
    if (result == 0) {
      await prefs.remove(id);
    } else {
      await prefs.setStringList(id, [name, unit, '$icon']);
    }
    if (source == null || index >= 300 && !custom.contains(base.title)) {
      custom.add(base.title);
      await prefs.setStringList(prefsKey, custom);
    }
    if (!c.mounted) return;
    set(() {
      var i = index;
      if (i < 0) {
        i = all.length;
      }
      if (i >= original.length) {
        while (original.length < i) {
          original.add(all[original.length]);
        }
        original.add(base);
      }
      apply(i);
      if (old != null && selected.remove(old) && !has(all[i])) {
        selected.add(all[i]);
      }
      if (old != null && favs.remove(old.title)) {
        favs.add(all[i].title);
        prefs.setStringList('shopping.star', favs);
      }
    });
  }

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
                            prefixIcon: IconButton(
                              icon: const Icon(Icons.add_circle_outline),
                              tooltip: fa ? 'کالای شخصی' : 'Custom item',
                              onPressed: () => edit(c, set, null),
                            ),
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
                            presets[i]
                                .map((j) => all[j])
                                .where(
                                  (e) => !has(e) && !hidden.contains(e.title),
                                ),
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
                          leading: IconButton(
                            tooltip: fa ? 'ویرایش کالا' : 'Edit item',
                            onPressed: () => edit(c, set, g),
                            icon: Icon(
                              icons[(art[g] ?? g.group).clamp(
                                0,
                                icons.length - 1,
                              )],
                              color: Colors
                                  .primaries[g.group % Colors.primaries.length],
                            ),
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
