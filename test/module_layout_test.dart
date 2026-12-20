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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  for (final dark in [false, true]) {
    for (final page in const [
      TodayScreen(),
      DeskScreen(),
      CalendarScreen(),
      NotesScreen(),
      ProjectsScreen(),
      MedicationScreen(),
      FinanceScreen(),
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
          expect(find.text('مسیر روز'), findsOneWidget);
        } else if (page is DeskScreen) {
          expect(find.text('ثبت سریع'), findsOneWidget);
        } else if (page is! CalendarScreen) {
          expect(find.byType(ModuleBand), findsOneWidget);
        }
        if (capture) {
          await tester.runAsync(() async {
            final image =
                await (boundary.currentContext!.findRenderObject()!
                        as RenderRepaintBoundary)
                    .toImage();
            final bytes = await image.toByteData(
              format: ui.ImageByteFormat.png,
            );
            await File(
              'build/${page.runtimeType}-$dark.png',
            ).writeAsBytes(bytes!.buffer.asUint8List());
            image.dispose();
          });
        }
        if (page is DeskScreen) {
          await tester.tap(find.text('چک‌لیست'));
          await tester.pumpAndSettle();
          await tester.enterText(find.byType(TextField), 'برنامه هفته\nطراحی\nاجرا');
          await tester.tap(find.text('ثبت سریع'));
          await tester.pumpAndSettle();
          final scope = ProviderScope.containerOf(tester.element(find.byType(DeskScreen)), listen: false);
          expect(scope.read(projectsProvider).last.checklist, hasLength(2));
          expect(tester.takeException(), isNull);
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
          await tap(find.text('لغو'));
          await tap(find.text('ماهانه'));
          expect(title(), contains('فوریه'));
          expect((await SharedPreferences.getInstance()).getString('calendar.display.system'), 'gregorian');
          expect(tester.takeException(), isNull);
        } else if (page is! FinanceScreen && page is! TodayScreen) {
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
