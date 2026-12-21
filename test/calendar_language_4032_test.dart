import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:raha_life/core/notifications/agenda.dart';
import 'package:raha_life/features/calendar/presentation/calendar_screen.dart';
import 'package:raha_life/features/home/presentation/home_controller.dart';
import 'package:raha_life/l10n/generated/app_localizations.dart';
import 'package:raha_life/core/localization/locale_formatters.dart';
import 'package:raha_life/features/calendar/domain/calendar_system.dart';

void main() {
  testWidgets('locale replaces old manual calendar without moving the date', (tester) async {
    SharedPreferences.setMockInitialValues({'calendar.display.system': 'lunar'});
    final locale = ValueNotifier(const Locale('fa'));
    addTearDown(locale.dispose);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        effectiveHomeEntriesProvider.overrideWith((ref) => []),
        agendaProvider.overrideWith((ref) => Stream.value([])),
      ],
      child: ValueListenableBuilder<Locale>(
        valueListenable: locale,
        builder: (_, language, child) => MaterialApp(
          locale: language,
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: const CalendarScreen(),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    String title() => tester.widget<Text>(find.byKey(const ValueKey('calendar-date'))).data!;
    final solar = title();
    expect(solar, contains(localizeDigits(CalendarSystem.solar.parts(DateTime.now()).year, locale.value)));
    await tester.tap(find.text('قمری'));
    await tester.pumpAndSettle();
    expect(title(), isNot(solar));
    locale.value = const Locale('en');
    await tester.pumpAndSettle();
    expect(title(), contains(DateTime.now().year.toString()));
    await tester.tap(find.text('Hijri'));
    await tester.pumpAndSettle();
    expect(title(), contains(CalendarSystem.lunar.parts(DateTime.now()).year.toString()));
    locale.value = const Locale('fa');
    await tester.pumpAndSettle();
    expect(title(), solar);
  });
}
