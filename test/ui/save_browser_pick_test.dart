import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:muzician/ui/save_browser_panel.dart';
import 'package:muzician/ui/save_library_widgets.dart';
import 'package:muzician/store/settings_store.dart';
import 'package:muzician/store/save_system_store.dart';
import 'package:muzician/models/save_system.dart';
import 'package:muzician/models/fretboard.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('a card tap in palette mode invokes onPick, not load', (
    tester,
  ) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final settings = container.read(settingsProvider.notifier);
    await settings.hydrate();

    final ss = container.read(saveSystemProvider.notifier);
    final folderId = ss.createSaveFolder('MyFolder', null);
    ss.saveSnapshot(
      'Riff',
      folderId!,
      FretboardSnapshot(
        tuning: TuningName.standard,
        numFrets: 12,
        capo: 0,
        selectedCells: const [],
        selectedNotes: const ['C', 'E', 'G'],
        viewMode: FretboardViewMode.exact,
      ),
    );

    SaveEntry? picked;
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: Scaffold(
            body: SaveBrowserPanel(
              instrumentFilter: 'fretboard',
              onPick: (e) => picked = e,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Riff'));
    await tester.pumpAndSettle();
    expect(picked, isNotNull);
    expect(picked!.name, 'Riff');
    expect(find.byKey(const Key('libraryDeselect')), findsNothing);
  });

  testWidgets('a tap beside the name of a search result still invokes onPick', (
    tester,
  ) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final settings = container.read(settingsProvider.notifier);
    await settings.hydrate();

    final ss = container.read(saveSystemProvider.notifier);
    final folderId = ss.createSaveFolder('MyFolder', null);
    ss.saveSnapshot(
      'Riff',
      folderId!,
      FretboardSnapshot(
        tuning: TuningName.standard,
        numFrets: 12,
        capo: 0,
        selectedCells: const [],
        selectedNotes: const ['C', 'E', 'G'],
        viewMode: FretboardViewMode.exact,
      ),
    );

    SaveEntry? picked;
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: Scaffold(
            body: SaveBrowserPanel(
              instrumentFilter: 'fretboard',
              onPick: (e) => picked = e,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Most of a search result is empty space to the right of the short name.
    await tester.enterText(find.byKey(const Key('librarySearch')), 'riff');
    await tester.pumpAndSettle();
    final row = tester.getRect(find.byType(SaveRow));
    await tester.tapAt(row.centerRight - const Offset(20, 0));
    await tester.pumpAndSettle();
    expect(picked, isNotNull);
    expect(picked!.name, 'Riff');
  });
}
