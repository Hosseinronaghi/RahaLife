import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:raha_life/core/sync/backup/logical_drift_snapshot.dart';
import 'package:raha_life/features/sync/presentation/restore_preview_dialog.dart';
import 'package:raha_life/app/theme.dart';
import 'package:raha_life/core/settings/app_settings.dart';

void main() {
  for (final fa in [true, false]) {
    testWidgets('preview filters, dismiss and explicit confirmation fa=$fa', (
      tester,
    ) async {
      final locale = Locale(fa ? 'fa' : 'en');
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      bool? result;
      await tester.pumpWidget(
        MaterialApp(
          locale: locale,
          supportedLocales: const [Locale('fa'), Locale('en')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          theme: (fa ? buildLightTheme : buildDarkTheme)(
            locale: locale,
            accent: AccentChoice.sage,
          ),
          builder: (context, w) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: const TextScaler.linear(1.3)),
            child: w!,
          ),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async {
                  result = await showRestorePreview(context, (
                    date: null,
                    settings: 1,
                    plan: (
                      total: 2,
                      writes: 1,
                      conflicts: 1,
                      deletions: 0,
                      attachments: 1,
                      items: const <PreviewItem>[
                        (
                          type: 'rich_note',
                          id: 'a',
                          label: 'sample-note',
                          action: RestoreAction.conflict,
                          attachment: false,
                          size: null,
                        ),
                        (
                          type: 'attachment_blob',
                          id: 'b',
                          label: 'demo.pdf',
                          action: RestoreAction.insert,
                          attachment: true,
                          size: 10,
                        ),
                      ],
                    ),
                  ), source: 'device');
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      Future<void> open() async {
        await tester.tap(find.text('open'));
        await tester.pumpAndSettle();
      }

      await open();
      expect(result, isNull);
      for (final index in [1, 2]) {
        final chip = find.byKey(ValueKey('filter-$index'));
        await tester.ensureVisible(chip);
        await tester.pumpAndSettle();
        await tester.tap(chip);
        await tester.pumpAndSettle();
        expect(
          find.text(index == 1 ? 'demo.pdf' : 'sample-note'),
          findsOneWidget,
        );
        expect(
          find.text(index == 1 ? 'sample-note' : 'demo.pdf'),
          findsNothing,
        );
      }
      await tester.tap(find.text(fa ? 'انصراف' : 'Cancel'));
      await tester.pumpAndSettle();
      expect(result, isFalse);
      await open();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(result, isFalse);
      await open();
      await tester.tap(find.byKey(const ValueKey('accept-restore')));
      await tester.pumpAndSettle();
      expect(result, isTrue);
      expect(tester.takeException(), isNull);
    });
  }
}
