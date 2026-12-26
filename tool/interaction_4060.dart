import 'package:raha_life/features/people/presentation/month_day.dart';
import 'package:raha_life/features/cycle/presentation/cycle_report.dart';
import 'package:raha_life/app/theme.dart';
import 'package:raha_life/core/settings/app_settings.dart';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/rendering.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:raha_life/features/cycle/presentation/day_journal.dart';
import 'package:raha_life/features/daily/daily_card.dart';
import 'package:raha_life/features/daily/observances.dart';
import 'package:raha_life/features/shopping/presentation/catalog.dart';
import 'package:raha_life/features/shopping/domain/shopping_list.dart';

Future<void> mount(WidgetTester t, Widget body) async {
  t.view.physicalSize = Size(360, body is DayJournal ? 1080 : 820);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
  await t.runAsync(() async {
    await rootBundle.loadString('assets/daily/poems.json');
    await rootBundle.loadString('assets/daily/sayings.json');
    await rootBundle.loadString('assets/daily/grocery.txt');
    final icons = FontLoader('MaterialIcons')
      ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
    await icons.load();
    for (final font in ['Vazirmatn', 'Marhey', 'Nastaliq']) {
      final loader = FontLoader(font)
        ..addFont(rootBundle.load('assets/fonts/$font.ttf'));
      await loader.load();
    }
  });
  // Copied to test/interactions_test.dart on an isolated test runner.
  // ignore: invalid_use_of_visible_for_testing_member
  SharedPreferences.setMockInitialValues({
    'sync.device.v1': 'interaction-check',
  });
  await t.pumpWidget(
    MaterialApp(
      locale: const Locale('fa'),
      supportedLocales: const [Locale('fa')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      theme: buildLightTheme(
        locale: const Locale('fa'),
        accent: AccentChoice.sage,
      ),
      home: RepaintBoundary(
        key: const ValueKey('capture'),
        child: Scaffold(
          body: SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(14),
              child: body,
            ),
          ),
        ),
      ),
    ),
  );
  await t.runAsync(() async {
    await Future<void>.delayed(const Duration(milliseconds: 150));
  });
  await t.pumpAndSettle();
  await t.pump(const Duration(milliseconds: 100));
}

Future<void> capture(WidgetTester t, String name) async {
  await t.pumpAndSettle();
  final boundary = t.renderObject<RenderRepaintBoundary>(
    find.byKey(const ValueKey('capture')),
  );
  await t.runAsync(() async {
    final picture = await boundary.toImage(pixelRatio: 1.5);
    final bytes = await picture.toByteData(format: ui.ImageByteFormat.png);
    File('build/view-$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
    picture.dispose();
  });
}

Future<void> tap(WidgetTester t, Finder f) async {
  await t.ensureVisible(f);
  await t.pumpAndSettle();
  await t.tap(f);
  await t.pumpAndSettle();
}

void main() {
  testWidgets('Local Persian summary PDF excludes private text', (
    tester,
  ) async {
    await mount(tester, const SizedBox());
    await tester.runAsync(() async {
      final document = await cyclePdf([
        {'id': '2026-12-26', 'pain': 5, 'flow': 2, 'notes': 'private-note'},
      ], const Locale('fa'));
      expect(document.length, greaterThan(1000));
      expect(String.fromCharCodes(document), isNot(contains('private-note')));
      File('build/sample.pdf').writeAsBytesSync(document);
    });
  });

  testWidgets('four daily readings, saved favorite, persistent limit', (
    t,
  ) async {
    final card = DailyCard(today: DateTime(2026, 12, 26));
    await mount(t, card);
    expect(find.text('سخن روز'), findsOneWidget);
    await capture(t, 'reading');
    await tap(t, find.byTooltip('علاقه‌مندی'));
    expect(
      (await SharedPreferences.getInstance()).getStringList('words.favs'),
      hasLength(1),
    );
    for (int i = 0; i < 3; i++) {
      await tap(t, find.byIcon(Icons.refresh));
    }
    expect(
      t
          .widget<IconButton>(find.widgetWithIcon(IconButton, Icons.refresh))
          .onPressed,
      isNull,
    );
    expect(
      (await SharedPreferences.getInstance()).getInt('saying.2026-12-26'),
      3,
    );
    await t.pumpWidget(const SizedBox.shrink());
    await t.pumpAndSettle();
    await mount(t, DailyCard(today: DateTime(2026, 12, 28)));
    await tap(t, find.byType(PopupMenuButton<int>));
    await tap(t, find.text('جست‌وجو در گنجینه'));
    await tap(t, find.text('سخن'));
    await t.enterText(find.byType(TextField), 'سعدی');
    await t.pumpAndSettle();
    expect(find.byIcon(Icons.copy_outlined), findsWidgets);
    await capture(t, 'search');
  });
  testWidgets('Persian catalog bilingual search and basket duplicate guard', (
    t,
  ) async {
    const list = ShoppingListData(
      id: 'id',
      title: 'title',
      items: [ShoppingItemData(id: 'bread', title: 'Sangak')],
    );
    List<Grocery>? result;
    await mount(
      t,
      Builder(
        builder: (c) => TextButton(
          onPressed: () async {
            result = await catalog(c, [list], list);
          },
          child: const Text('خرید'),
        ),
      ),
    );
    await tap(t, find.text('خرید'));
    await t.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'Milk');
    await t.pumpAndSettle();
    expect(find.text('شیر'), findsOneWidget);
    await capture(t, 'groceries');
    await tap(t, find.byTooltip('سبدهای آماده'));
    await tap(t, find.text('روزانه'));
    await tap(t, find.byType(FilledButton));
    expect(result, hasLength(3));
    expect(result!.any((g) => g.alt == 'Sangak'), false);
  });
  testWidgets('Iranian and global events plus converter', (t) async {
    final d = DateTime(2026, 3, 21);
    await mount(
      t,
      Column(
        children: [
          Observances(d),
          Builder(
            builder: (c) => TextButton(
              onPressed: () => convertDate(c, d),
              child: const Text('تبدیل'),
            ),
          ),
        ],
      ),
    );
    expect(find.text('نوروز'), findsOneWidget);
    expect(find.text('روز جهانی شعر'), findsOneWidget);
    await tap(t, find.text('تبدیل'));
    expect(find.text('۱ فروردین ۱۴۰۵'), findsOneWidget);
    expect(find.text('۲۱ مارس ۲۰۲۶'), findsOneWidget);
    await capture(t, 'convert');
    expect(find.byIcon(Icons.copy), findsNWidgets(3));
  });
  testWidgets('ten same-size daily controls and record, reopen, clear flow', (
    t,
  ) async {
    Widget journal() => DayJournal(logs: const [], add: () {}, private: false);
    await mount(t, journal());
    final sizes = <Size>{};
    for (final f in fields) {
      final b = find.ancestor(
        of: find.text(f.$2),
        matching: find.byType(FilledButton),
      );
      expect(b, findsOneWidget);
      sizes.add(t.getSize(b));
    }
    expect(sizes, hasLength(1));
    await capture(t, 'cycle');
    await tap(t, find.text('شدت خونریزی'));
    await tap(t, find.text('متوسط'));
    await tap(t, find.text('ذخیره'));
    expect(find.text('متوسط'), findsOneWidget);
    await t.pumpWidget(const SizedBox.shrink());
    await t.pumpAndSettle();
    await mount(t, journal());
    expect(find.text('متوسط'), findsOneWidget);
    await tap(t, find.text('شدت خونریزی'));
    await tap(t, find.text('پاک کردن'));
    expect(find.text('متوسط'), findsNothing);
  });
  testWidgets('pain areas and selected tracking mode survive navigation', (
    t,
  ) async {
    Widget journal() =>
        DayJournal(logs: const [], add: () {}, private: false, mode: 1);
    await mount(t, journal());
    expect(find.textContaining('متوقف است'), findsOneWidget);
    await tap(t, find.text('وضعیت امروز · بارداری'));
    await tap(t, find.text('تهوع'));
    await tap(t, find.text('ذخیره'));
    expect(find.text('تهوع'), findsOneWidget);
    await tap(t, find.text('شدت درد'));
    await tap(t, find.byType(Slider));
    await tap(t, find.byType(FilterChip).first);
    await capture(t, 'map');
    await tap(t, find.text('ذخیره'));
    await t.pumpWidget(const SizedBox.shrink());
    await t.pumpAndSettle();
    await mount(t, journal());
    expect(find.text('تهوع'), findsOneWidget);
    await tap(t, find.text('شدت درد'));
    expect(
      t.widget<FilterChip>(find.byType(FilterChip).first).selected,
      isTrue,
    );
    await tap(t, find.text('پاک کردن'));
    expect(find.text('تهوع'), findsOneWidget);
  });
  testWidgets('catalog edits unit and icon before adding', (t) async {
    const list = ShoppingListData(id: 'x', title: 'title', items: []);
    await mount(
      t,
      Builder(
        builder: (c) => TextButton(
          onPressed: () => catalog(c, [list], list),
          child: const Text('خرید'),
        ),
      ),
    );
    await tap(t, find.text('خرید'));
    await t.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'Milk');
    await t.pumpAndSettle();
    await tap(t, find.byTooltip('ویرایش کالا').first);
    await t.enterText(find.byType(TextFormField).last, 'پاکت');
    await tap(
      t,
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byIcon(Icons.eco),
      ),
    );
    await tap(t, find.text('ذخیره'));
    expect(find.text('پاکت'), findsWidgets);
    expect(find.byIcon(Icons.eco), findsWidgets);
  });
  testWidgets('Persian date picker without year preserves leap day', (t) async {
    DateTime? picked;
    final leap = DateTime(2021, 3, 20);
    await mount(
      t,
      Builder(
        builder: (c) => TextButton(
          onPressed: () async {
            picked = await pickMonthDay(c, 'jalali', leap);
          },
          child: const Text('تولد'),
        ),
      ),
    );
    await tap(t, find.text('تولد'));
    await tap(t, find.text('انتخاب'));
    expect(picked, leap);
    expect(monthDayLabel(picked!, 'jalali', const Locale('fa')), '۳۰ اسفند');
  });
}
