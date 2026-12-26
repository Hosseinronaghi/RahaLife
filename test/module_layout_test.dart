import 'package:raha_life/features/profile/presentation/profile_screen.dart';
import 'package:raha_life/features/sync/presentation/sync_center_screen.dart';
import 'package:raha_life/core/sync/providers/backup_target.dart';
import 'package:raha_life/core/persistence/drift_entity_repository.dart';
import 'package:raha_life/features/entertainment/entertainment_screen.dart';
import 'package:raha_life/core/localization/locale_formatters.dart';
import 'package:raha_life/core/widgets/action_grid.dart';
import 'package:raha_life/features/dashboard/presentation/today_screen.dart';
import 'package:raha_life/features/sync/presentation/sync_controller.dart';
import 'package:raha_life/features/mininote/desk.dart';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/rendering.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:raha_life/app/theme.dart';
import 'package:raha_life/core/settings/app_settings.dart';
import 'package:raha_life/core/notifications/agenda.dart';
import 'package:raha_life/l10n/generated/app_localizations.dart';

import 'package:raha_life/features/finance/presentation/finance_screen.dart';
import 'package:raha_life/features/finance/presentation/finance_controller.dart';
import 'package:raha_life/features/projects/presentation/projects_screen.dart';
import 'package:raha_life/features/projects/presentation/projects_controller.dart';
import 'package:raha_life/features/notes/presentation/notes_screen.dart';
import 'package:raha_life/features/notes/presentation/notes_controller.dart';
import 'package:raha_life/features/medication/presentation/medication_screen.dart';
import 'package:raha_life/features/medication/presentation/medication_controller.dart';
import 'package:raha_life/features/calendar/presentation/calendar_screen.dart';
import 'package:raha_life/features/finance/domain/finance_models.dart';
import 'package:raha_life/features/medication/domain/medication_plan.dart';
import 'package:raha_life/features/home/presentation/home_controller.dart';
import 'package:raha_life/core/widgets/module_band.dart';

class _MediaFixture extends Fake implements DriftEntityRepository {
  @override
  Future<List<Map<String, Object?>>> loadAll(
      String type, {bool includeArchived = false}) async => [
    {'id': 'demo', 'kind': 'series', 'title': 'سفر در طبیعت', 'season': 1,
      'total': 10, 'progress': 3, 'status': 'doing', 'url': 'https://example.org/'},
  ];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  for (final dark in [false, true]) {
    for (final page in [
      EntertainmentScreen(repository: _MediaFixture()),
      const TodayScreen(),
      const SyncCenterScreen(),
      const DeskScreen(),
      const CalendarScreen(),
      const NotesScreen(),
      const ProjectsScreen(),
      const MedicationScreen(),
      const FinanceScreen(),
    ]) {
      testWidgets('${page.runtimeType} large text, dark=$dark', (tester) async {
        await tester.runAsync(() async {
          final loader = FontLoader('Vazirmatn')
            ..addFont(rootBundle.load('assets/fonts/Vazirmatn.ttf'));
          await loader.load();
          final icons = FontLoader('MaterialIcons')
            ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
          await icons.load();
        });
        SharedPreferences.setMockInitialValues({});
        tester.view.physicalSize = const Size(360, 850);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        const locale = Locale('fa');
        const capture = bool.fromEnvironment('CAPTURE_MODULES');
        final boundary = GlobalKey();
        await tester.pumpWidget(
          RepaintBoundary(
            key: boundary,
            child: ProviderScope(
              overrides: [
                displayProfileProvider.overrideWith(
                  (ref) => Stream.value(<String, dynamic>{'name': 'حسین'}),
                ),
                syncSettingsProvider.overrideWith(
                  (ref) => SyncSettingsNotifier(boot: false),
                ),
                homeEntriesProvider.overrideWith(
                  (ref) => HomeEntriesNotifier(persistenceEnabled: false),
                ),
                effectiveHomeEntriesProvider.overrideWith((ref) => []),
                agendaProvider.overrideWith((ref) => Stream.value([])),
                notesProvider.overrideWith(
                  (ref) => NotesNotifier(persistenceEnabled: false)
                    ..save(
                      title: 'برنامه هفته',
                      deltaJson: '[]',
                      plainText: 'مرور جلسه و کارهای امروز',
                    ),
                ),
                projectsProvider.overrideWith(
                  (ref) =>
                      ProjectsNotifier(persistenceEnabled: false)
                        ..add(title: 'برنامه‌ریزی سفر'),
                ),
                medicationProvider.overrideWith(
                  (ref) => MedicationNotifier(persistenceEnabled: false)
                    ..add(
                      name: 'نمونه آزمایشی',
                      form: MedicationForm.tablet,
                      dosage: 'نمونه',
                      time: '10:00',
                    ),
                ),
                financeProvider.overrideWith(
                  (ref) => FinanceNotifier(persistenceEnabled: false)
                    ..addAccount('حساب آزمایشی', id: 'a')
                    ..addTransaction(
                      type: FinanceTransactionType.expense,
                      amount: 125000,
                      dateTime: DateTime.now(),
                      accountId: 'a',
                    ),
                ),
              ],
              child: MaterialApp(
                debugShowCheckedModeBanner: false,
                locale: locale,
                theme: (dark ? buildDarkTheme : buildLightTheme)(
                  locale: locale,
                  accent: AccentChoice.sage,
                ),
                supportedLocales: AppLocalizations.supportedLocales,
                localizationsDelegates: const [
                  AppLocalizations.delegate,
                  GlobalMaterialLocalizations.delegate,
                  GlobalWidgetsLocalizations.delegate,
                  GlobalCupertinoLocalizations.delegate,
                ],
                builder: (c, w) => MediaQuery(
                  data: MediaQuery.of(c).copyWith(
                    textScaler: const TextScaler.linear(capture ? 1 : 1.4),
                  ),
                  child: w!,
                ),
                home: page,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        if (page is TodayScreen) {
          expect(find.text('مسیر روز'), findsNothing);
          expect(find.text('باقی‌مانده'), findsNothing);
          expect(find.byType(FilterChip), findsNothing);
        } else if (page is SyncCenterScreen) {
          expect(find.text('همگام‌سازی خودکار'), findsOneWidget);
        } else if (page is DeskScreen) {
          expect(find.text('ثبت سریع'), findsOneWidget);
        } else if (page is! CalendarScreen && page is! EntertainmentScreen) {
          expect(find.byType(ModuleBand), findsOneWidget);
        }
        Future<void> snapshot(String name) async {
          if (!capture) return;
          await tester.runAsync(() async {
            final image =
                await (boundary.currentContext!.findRenderObject()!
                        as RenderRepaintBoundary)
                    .toImage();
            final bytes = await image.toByteData(
              format: ui.ImageByteFormat.png,
            );
            await File(
              'build/$name-$dark.png',
            ).writeAsBytes(bytes!.buffer.asUint8List());
            image.dispose();
          });
        }
        await snapshot(page.runtimeType.toString());
        if (page is TodayScreen) {
          final today = find.byKey(const ValueKey('home-day-0'));
          final tomorrow = find.byKey(const ValueKey('home-day-1'));
          expect(tester.getTopLeft(today).dy, lessThan(tester.getTopLeft(find.text('برنامهٔ روز')).dy));
          expect(tester.getSize(today), tester.getSize(tomorrow));
          expect(tester.getTopLeft(today).dy, greaterThan(tester.getTopLeft(find.byKey(const ValueKey('home-date'))).dy));
          final date = find.byKey(const ValueKey('home-date'));
          final original = tester.widget<Text>(date).data;
          await tester.tap(tomorrow);
          await tester.pumpAndSettle();
          expect(tester.widget<Text>(date).data, isNot(original));
          await tester.tap(today);
          await tester.pumpAndSettle();
          expect(tester.widget<Text>(date).data, original);
          final footer = find.text('ساخت اولین پشتیبان');
          await tester.scrollUntilVisible(footer, 370,
              scrollable: find.byType(Scrollable).first);
          await tester.pumpAndSettle();
          expect(find.text('مرکز همگام‌سازی'), findsOneWidget);
          final grid = find.ancestor(of: footer, matching: find.byType(ActionGrid));
          final buttons = find.descendant(of: grid, matching: find.byType(OutlinedButton));
          expect(buttons, findsNWidgets(2));
          expect(tester.getSize(buttons.first), tester.getSize(buttons.last));
          await snapshot('HomeFooterScreen');
        } else if (page is SyncCenterScreen) {
          final first = find.text('فضای ابری شخصی');
          await tester.scrollUntilVisible(first, 200, scrollable: find.byType(Scrollable).first);
          await tester.ensureVisible(first);
          await tester.pumpAndSettle();
          await snapshot('CloudScreen');
          for (final kind in [SyncProviderKind.googleDrive, SyncProviderKind.dropbox, SyncProviderKind.oneDrive]) {
            final button = find.byKey(ValueKey(kind));
            await tester.ensureVisible(button);
            await tester.pumpAndSettle();
            await tester.tap(button);
            await tester.pumpAndSettle();
            expect(find.text('پیش‌نمایش فایل پشتیبان'), findsOneWidget);
            expect(find.text('انتخاب محل ذخیره'), findsOneWidget);
            Navigator.pop(tester.element(find.byType(BottomSheet)));
            await tester.pumpAndSettle();
          }
        } else if (page is DeskScreen) {
          await tester.tap(find.text('چک‌لیست'));
          await tester.pumpAndSettle();
          await tester.enterText(find.byType(TextField), 'برنامه هفته\nطراحی\nاجرا');
          await tester.tap(find.text('ثبت سریع'));
          await tester.pumpAndSettle();
          final scope = ProviderScope.containerOf(tester.element(find.byType(DeskScreen)), listen: false);
          expect(scope.read(projectsProvider).last.checklist, hasLength(2));
          expect(tester.takeException(), isNull);
        } else if (page is EntertainmentScreen) {
          expect(find.text('سفر در طبیعت'), findsOneWidget);
          await tester.tap(find.text('پادکست'));
          await tester.pumpAndSettle();
          expect(find.text('سفر در طبیعت'), findsNothing);
          await tester.tap(find.text('همه'));
          await tester.pumpAndSettle();
          expect(find.text('سفر در طبیعت'), findsOneWidget);
        } else if (page is CalendarScreen) {
          String title() => tester.widget<Text>(find.byKey(const ValueKey('calendar-date'))).data!;
          Future<void> tap(Finder f) async {
            await tester.tap(f);
            await tester.pumpAndSettle();
          }
          final initial = title();
          await tap(find.text('میلادی'));
          final gregorian = title();
          expect(gregorian, isNot(initial));
          await tap(find.text('هفتگی'));
          await tap(find.text('قمری'));
          expect(title(), isNot(gregorian));
          await tap(find.text('روزانه'));
          await tap(find.text('شمسی'));
          expect(title(), initial);
          await tap(find.text('میلادی'));
          await tap(find.byKey(const ValueKey('calendar-month')));
          expect(find.text('انتخاب ماه'), findsOneWidget);
          await tap(find.descendant(of: find.byType(AlertDialog), matching: find.text('فوریه')));
          expect(title(), contains('فوریه'));
          await tap(find.byKey(const ValueKey('calendar-year')));
          expect(find.text('انتخاب سال'), findsOneWidget);
          final nextYear = localizeDigits(DateTime.now().year + 1, locale);
          await tap(find.descendant(of: find.byType(AlertDialog), matching: find.text(nextYear)));
          expect(title(), contains(nextYear));
          await tap(find.byKey(const ValueKey('calendar-year')));
          await tap(find.text('لغو'));
          expect(title(), contains(nextYear));
          await tap(find.text('ماهانه'));
          expect(title(), contains('فوریه'));
          expect((await SharedPreferences.getInstance()).getString('calendar.display.system'), 'gregorian');
          final add = find.ancestor(of: find.byIcon(Icons.add_rounded), matching: find.byType(IconButton));
          expect(tester.widget<IconButton>(add).color,
              Theme.of(tester.element(add)).colorScheme.onPrimary);
          await tap(add);
          expect(find.byType(BottomSheet), findsOneWidget);
          expect(find.descendant(of: find.byType(BottomSheet), matching: find.byType(ActionGrid)), findsOneWidget);
          Navigator.pop(tester.element(find.byType(BottomSheet)));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        } else if (page is! FinanceScreen) {
          await tester.ensureVisible(find.byType(ModuleBand));
          await tester.pumpAndSettle();
          await tester.tap(find.byType(ModuleBand));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        }
        await tester.pumpWidget(const SizedBox.shrink());
      });
    }
  }
}
