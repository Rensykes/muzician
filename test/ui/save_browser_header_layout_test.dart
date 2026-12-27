import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:muzician/features/fretboard/fretboard_save_panel.dart';
import 'package:muzician/models/fretboard.dart';
import 'package:muzician/models/harmony_lane_instrument.dart';
import 'package:muzician/models/piano.dart';
import 'package:muzician/models/project_config.dart';
import 'package:muzician/models/save_system.dart';
import 'package:muzician/store/save_system_store.dart';
import 'package:muzician/store/songwriter_store.dart';
import 'package:muzician/features/piano/piano_save_panel.dart';
import 'package:muzician/ui/library_sheet.dart';
import 'package:muzician/ui/save_browser_panel.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/studio_host.dart';

void main() {
  setUpAll(loadAppFont);
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('titles and Organise actions are whole at 320 px, large text', (
    tester,
  ) async {
    useWindow(tester, const Size(320, 568));
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final saves = container.read(saveSystemProvider.notifier);
    saves.selectProject(saves.createProject('Song', const ProjectConfig())!);
    void expectWhole(String text) => expect(
      tester
          .renderObject<RenderParagraph>(
            find.textContaining(text, findRichText: true).first,
          )
          .didExceedMaxLines,
      isFalse,
      reason: text,
    );

    await pumpStudio(
      tester,
      container,
      scale: 1.5,
      child: LibrarySheetScope(
        close: () {},
        child: SaveBrowserPanel(title: 'Add from Library', onPick: (_) {}),
      ),
    );
    expectWhole('Add from Library');

    await pumpStudio(
      tester,
      container,
      scale: 1.5,
      child: SaveBrowserPanel(
        key: const Key('library'),
        rootFolderId: container.read(saveSystemProvider).selectedProjectId,
        onLoad: (_) {},
      ),
    );
    await tester.tap(find.byKey(const Key('libraryOrganise')));
    await tester.pumpAndSettle();
    for (final action in ['Move', 'Rename', 'Delete']) {
      expectWhole(action);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'the Library fits with a linked banner at compact and wide sizes',
    (tester) async {
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      for (final instrument in HarmonyLaneInstrument.values) {
        final container = ProviderContainer();
        await container.read(saveSystemProvider.notifier).hydrate();
        final saves = container.read(saveSystemProvider.notifier);
        final projectId = saves.createProject(
          'Toolbar project',
          ProjectConfig(defaultHarmonyInstrument: instrument),
        )!;
        saves.selectProject(projectId);
        final writer = container.read(songwriterProvider.notifier);
        await writer.reconcileCurrentProject();
        writer.addSection(label: 'Verse', lengthBars: 4);
        final section = container.read(songwriterProvider).sections.single;
        expect(
          writer.insertInstrumentSelectionAtBar(
            sectionId: section.id,
            startBar: 0,
            snapshot: _nativeSnapshot(instrument),
            asExactHarmony: true,
            chordSymbol: '$instrument cluster',
            saveName: '$instrument cluster',
            expectedProjectId: projectId,
          ),
          isTrue,
        );
        await writer.reconcileCurrentProject();
        final saveId = container
            .read(songwriterProvider)
            .sections
            .single
            .lanes
            .single
            .blocks
            .single
            .saveId!;

        for (final viewport in [
          (size: const Size(390, 844), scale: 1.0),
          (size: const Size(390, 844), scale: 1.6),
          (size: const Size(1180, 820), scale: 1.0),
          (size: const Size(1180, 820), scale: 1.6),
        ]) {
          tester.view.physicalSize = viewport.size;
          tester.view.devicePixelRatio = 1;
          final panel = switch (instrument) {
            HarmonyLaneInstrument.fretboard => FretboardSavePanel(
              linkedEditSaveId: saveId,
            ),
            HarmonyLaneInstrument.piano => PianoSavePanel(
              linkedEditSaveId: saveId,
            ),
          };
          await tester.pumpWidget(
            UncontrolledProviderScope(
              container: container,
              child: MaterialApp(
                builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(context)
                      .copyWith(textScaler: TextScaler.linear(viewport.scale)),
                  child: child!,
                ),
                home: Scaffold(body: panel),
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(find.text('Verse'), findsWidgets);
          final linkedUpdate = find.byKey(const Key('updateLinkedSaveButton'));
          expect(linkedUpdate, findsOneWidget);
          final bannerRect = tester.getRect(linkedUpdate);
          expect(
            bannerRect.width,
            greaterThan(viewport.size.width * 0.8),
            reason: 'the linked update banner should remain full width',
          );
          expect(bannerRect.width, greaterThanOrEqualTo(44));
          expect(bannerRect.height, greaterThanOrEqualTo(44));
          expect(bannerRect.left, greaterThanOrEqualTo(0));
          expect(bannerRect.right, lessThanOrEqualTo(viewport.size.width));

          for (final key in ['libraryOrganise', 'saveBrowserSaveHere']) {
            _expectOnScreenTarget(tester, key, viewport.size);
          }
          await tester.tap(find.byKey(const Key('libraryOrganise')));
          await tester.pumpAndSettle();
          for (final key in [
            'libraryOrganiseDone',
            'saveBrowserNewFolder',
            'libraryOrganise-Move',
            'libraryOrganise-Rename',
            'libraryOrganise-Delete',
          ]) {
            _expectOnScreenTarget(tester, key, viewport.size);
          }
          await tester.tap(find.byKey(const Key('libraryOrganiseDone')));
          await tester.pumpAndSettle();
          expect(find.byKey(const Key('libraryOrganise')), findsOneWidget);
          expect(tester.takeException(), isNull);
        }
        await tester.pumpWidget(const SizedBox.shrink());
        container.dispose();
      }
    },
  );
}

void _expectOnScreenTarget(WidgetTester tester, String key, Size screen) {
  final rect = tester.getRect(find.byKey(Key(key)));
  expect(rect.width, greaterThanOrEqualTo(44), reason: key);
  expect(rect.height, greaterThanOrEqualTo(44), reason: key);
  expect(rect.left, greaterThanOrEqualTo(0), reason: key);
  expect(rect.right, lessThanOrEqualTo(screen.width), reason: key);
  expect(rect.bottom, lessThanOrEqualTo(screen.height), reason: key);
}

FretboardSnapshot _cMajorFretboard() => FretboardSnapshot(
  tuning: TuningName.standard,
  numFrets: 12,
  capo: 0,
  selectedCells: const [
    FretCoordinate(stringIndex: 0, fret: 0, noteName: 'E'),
    FretCoordinate(stringIndex: 1, fret: 1, noteName: 'C'),
    FretCoordinate(stringIndex: 2, fret: 0, noteName: 'G'),
  ],
  selectedNotes: const ['C', 'E', 'G'],
  viewMode: FretboardViewMode.exact,
  inputMode: FretboardInputMode.chord,
);

InstrumentSnapshot _nativeSnapshot(HarmonyLaneInstrument instrument) =>
    switch (instrument) {
      HarmonyLaneInstrument.fretboard => _cMajorFretboard(),
      HarmonyLaneInstrument.piano => PianoSnapshot(
        currentRange: PianoRangeName.key88,
        selectedKeys: const [
          PianoCoordinate(keyIndex: 39, midiNote: 60, noteName: 'C'),
          PianoCoordinate(keyIndex: 43, midiNote: 64, noteName: 'E'),
          PianoCoordinate(keyIndex: 46, midiNote: 67, noteName: 'G'),
        ],
        selectedNotes: const ['C', 'E', 'G'],
        viewMode: PianoViewMode.exact,
      ),
    };
