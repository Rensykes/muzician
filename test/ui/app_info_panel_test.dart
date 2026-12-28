import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:muzician/features/songwriter/songwriter_melody_pattern_editor.dart';
import 'package:muzician/main.dart';
import 'package:muzician/store/songwriter_store.dart';
import 'package:muzician/ui/core/app_info_panel.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/studio_host.dart';

final _startTour = find.byKey(const Key('helpStartWriterTour'));

Future<void> _openHelp(WidgetTester tester) async {
  await tester.tap(find.text('Open'));
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(loadAppFont);
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('the Writer page of the help opens the Writer on its tour', (
    tester,
  ) async {
    useWindow(tester, const Size(390, 844));
    await tester.pumpWidget(const ProviderScope(child: MuzicianApp()));
    for (var i = 0; i < 30; i++) {
      if (find.byType(IndexedStack).evaluate().isNotEmpty) break;
      await tester.pump(const Duration(milliseconds: 100));
    }
    IndexedStack stack() =>
        tester.widget<IndexedStack>(find.byType(IndexedStack).first);
    await tester.tap(find.byKey(const ValueKey('nav_Fretboard')));
    await tester.pumpAndSettle();
    expect(stack().index, 0);

    await tester.tap(find.byIcon(Icons.help_outline_rounded).first);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.widgetWithText(Tab, 'Writer'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(Tab, 'Writer'));
    await tester.pumpAndSettle();
    await tester.tap(_startTour);
    await tester.pumpAndSettle();

    expect(stack().index, 3);
    expect(_startTour, findsNothing);
    expect(find.text('Project and versions'), findsOneWidget);
    expect(find.text('Next'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the note editor of the Writer keeps the tour for later, and '
      'says why', (tester) async {
    useWindow(tester, const Size(1024, 768));
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final id = container
        .read(songwriterProvider.notifier)
        .addMelodyPattern(name: 'Tune', lengthTicks: 16);
    await pumpStudio(
      tester,
      container,
      child: Builder(
        builder: (context) => TextButton(
          onPressed: () => showSongwriterMelodyPatternEditor(
            context: context,
            patternId: id,
          ),
          child: const Text('Open'),
        ),
      ),
    );
    await _openHelp(tester);
    await tester.tap(find.byIcon(Icons.help_outline_rounded).first);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(Tab, 'Writer'));
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(_startTour).onPressed, isNull);
    expect(find.text('Close the note editor first.'), findsOneWidget);
  });

  testWidgets('every page fits every window and text size', (tester) async {
    for (final size in const [
      Size(390, 844),
      Size(844, 390),
      Size(1024, 768),
      Size(320, 568),
    ]) {
      for (final scale in const [1.0, 1.5]) {
        useWindow(tester, size);
        final container = ProviderContainer();
        for (var page = 0; page < 4; page++) {
          await pumpStudio(
            tester,
            container,
            scale: scale,
            child: Builder(
              builder: (context) => TextButton(
                onPressed: () => showAppInfoPanel(context, initialTab: page),
                child: const Text('Open'),
              ),
            ),
          );
          await _openHelp(tester);
          expect(
            tester.takeException(),
            isNull,
            reason: 'page $page, $size × $scale',
          );
          await tester.tap(find.byTooltip('Close'));
          await tester.pumpAndSettle();
          expect(find.byType(TabBar), findsNothing);
        }
        await tester.pumpWidget(const SizedBox.shrink());
        container.dispose();
      }
    }
  });
}
