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
}
