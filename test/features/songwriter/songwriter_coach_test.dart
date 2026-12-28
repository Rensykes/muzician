import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:muzician/features/songwriter/songwriter_screen_sheet.dart';
import 'package:muzician/store/songwriter_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/studio_host.dart';
import '../../support/writer_actions.dart';

void main() {
  setUpAll(loadAppFont);
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('the menu starts the Writer tour', (tester) async {
    useWindow(tester, const Size(390, 844));
    final container = ProviderContainer();
    addTearDown(container.dispose);
    container
        .read(songwriterProvider.notifier)
        .addSection(label: 'Verse', lengthBars: 4);
    await pumpStudio(tester, container, child: const SongwriterScreenSheet());

    await tapWriterMenu(tester, 'tour');
    for (final step in [
      'Project and versions',
      'Play and tempo',
      'Sections and tracks',
    ]) {
      expect(find.text(step), findsOneWidget);
      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();
    }
    expect(find.text('Build the song'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the tour of an empty song skips what is not there', (
    tester,
  ) async {
    useWindow(tester, const Size(390, 844));
    final container = ProviderContainer();
    addTearDown(container.dispose);
    await pumpStudio(tester, container, child: const SongwriterScreenSheet());

    await tapWriterMenu(tester, 'tour');
    expect(find.text('Project and versions'), findsOneWidget);
    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    expect(find.text('Play and tempo'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the tour runs to its end on every window and text size', (
    tester,
  ) async {
    for (final (size, scale) in const [
      (Size(320, 568), 1.0),
      (Size(320, 568), 1.5),
      (Size(390, 844), 1.5),
      (Size(844, 390), 1.0),
      (Size(844, 390), 1.5),
      (Size(1024, 768), 1.5),
    ]) {
      final reason = '$size × $scale';
      useWindow(tester, size);
      final container = ProviderContainer();
      container
          .read(songwriterProvider.notifier)
          .addSection(label: 'Verse', lengthBars: 4);
      await pumpStudio(
        tester,
        container,
        scale: scale,
        child: const SongwriterScreenSheet(),
      );
      await tapWriterMenu(tester, 'tour');
      while (find.text('Next').evaluate().isNotEmpty) {
        final card = tester.getRect(find.text('Next'));
        expect(
          (Offset.zero & size).contains(card.center),
          isTrue,
          reason: 'Next at $card, $reason',
        );
        await tester.tap(find.text('Next'));
        await tester.pumpAndSettle();
      }
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      expect(find.text('Done'), findsNothing, reason: reason);
      expect(tester.takeException(), isNull, reason: reason);
      await tester.pumpWidget(const SizedBox.shrink());
      container.dispose();
    }
  });
}
