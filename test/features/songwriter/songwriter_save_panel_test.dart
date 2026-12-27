import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:muzician/models/harmony_lane_instrument.dart';
import 'package:muzician/models/save_system.dart';
import 'package:muzician/models/songwriter.dart';
import 'package:muzician/models/project_config.dart';
import 'package:muzician/store/save_system_store.dart';
import 'package:muzician/store/songwriter_store.dart';
import 'package:muzician/features/songwriter/songwriter_save_panel.dart';
import 'package:muzician/features/_mockup_shell.dart';

import '../../support/library_actions.dart';
import '../../support/studio_host.dart';

const _testStrumPattern = GuitarStrumPattern(
  id: 'test-strum-pattern',
  name: 'Down-up pattern',
  lengthTicks: 16,
  events: [GuitarStrumEvent(tick: 0, direction: GuitarStrumDirection.down)],
);
const _testStrumSnapshot = WriterBlockSnapshot(
  laneKind: SongLaneKind.guitarStrum,
  guitarStrumPattern: _testStrumPattern,
);

const _confirmKey = Key('confirmWriterImportName');

/// An entry of an open menu, by the start of its label.
Finder _choice(String label) => find.ancestor(
  of: find.textContaining(label),
  matching: find.byType(CheckedPopupMenuItem<String>),
);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('save panel captures the current songwriter project', (
    tester,
  ) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    container
        .read(songwriterProvider.notifier)
        .addSection(label: 'V', lengthBars: 8);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: Scaffold(body: SongwriterSavePanel())),
      ),
    );
    await tester.pump(const Duration(milliseconds: 600)); // drain debounce
    await tester.pumpAndSettle();

    final snap = songwriterCaptureForTest(container);
    expect(snap.instrument, 'songwriter');
    expect(snap.sections.single.label, 'V');
  });

  testWidgets('Writer versions and section blocks use separate tabs', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final container = _writerPanelContainer();
    addTearDown(container.dispose);
    SaveEntry? usedEntry;
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: Scaffold(
            body: SongwriterSavePanel(
              onUseInWriter: (entry) {
                usedEntry = entry;
              },
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Versions'), findsOneWidget);
    expect(find.text('Section blocks'), findsOneWidget);
    expect(find.text('Saved song'), findsOneWidget);
    expect(find.text('Free strum'), findsNothing);

    await tester.tap(find.text('Section blocks'));
    await tester.pumpAndSettle();
    expect(find.text('Free strum'), findsOneWidget);
    expect(find.textContaining('Strum · '), findsOneWidget);
    expect(find.text('Saved song'), findsNothing);

    await tester.tap(find.text('Free strum'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('useWriterSaveButton')));
    await tester.tap(find.byKey(const Key('useWriterSaveButton')));
    await tester.pumpAndSettle();
    expect(usedEntry?.id, 'free-block');
    expect(tester.takeException(), isNull);
  });

  testWidgets('Writer save panel fits compact and wide viewports', (
    tester,
  ) async {
    final container = _writerPanelContainer();
    addTearDown(container.dispose);

    for (final size in [
      const Size(390, 844),
      const Size(800, 600),
      const Size(1180, 820),
    ]) {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(home: Scaffold(body: SongwriterSavePanel())),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  });

  testWidgets('Writer save sheet scrolls its save rows at short height', (
    tester,
  ) async {
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final container = ProviderContainer(
      overrides: [
        saveSystemProvider.overrideWith(
          () => _SeededSaveSystemNotifier(_manyWriterSavesState()),
        ),
      ],
    );
    addTearDown(container.dispose);

    for (final viewport in [
      const Size(390, 300),
      const Size(390, 844),
      const Size(800, 600),
      const Size(1180, 820),
    ]) {
      tester.view.physicalSize = viewport;
      tester.view.devicePixelRatio = 1;
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) => Center(
                  child: TextButton(
                    key: const Key('openWriterSaveSheet'),
                    onPressed: () => showWidgetSheet(
                      context: context,
                      title: 'Browse saves',
                      scrollBody: false,
                      child: const SongwriterSavePanel(initialTabIndex: 1),
                    ),
                    child: const Text('Open saves'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.byKey(const Key('openWriterSaveSheet')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'viewport $viewport');

      if (viewport.height == 300) {
        final sheet = find
            .ancestor(
              of: find.text('Browse saves'),
              matching: find.byType(ClipRRect),
            )
            .first;
        final sheetRect = tester.getRect(sheet);
        final browserViewport = tester.getRect(find.byType(TabBarView));
        final verticalScrollables = find.byWidgetPredicate(
          (widget) =>
              widget is Scrollable &&
              widget.axisDirection == AxisDirection.down,
        );
        expect(verticalScrollables, findsOneWidget);
        final scrollableState = tester.state<ScrollableState>(
          verticalScrollables,
        );
        final initialScrollOffset = scrollableState.position.pixels;
        await tester.dragUntilVisible(
          find.text('Save 19'),
          verticalScrollables,
          const Offset(0, -60),
          maxIteration: 60,
        );
        await tester.drag(verticalScrollables, const Offset(0, -300));
        await tester.pumpAndSettle();
        final lastSaveRect = tester.getRect(find.text('Save 19'));

        expect(
          scrollableState.position.pixels,
          greaterThan(initialScrollOffset),
          reason: 'the visible browser viewport should scroll its save rows',
        );
        expect(lastSaveRect.top, greaterThanOrEqualTo(sheetRect.top));
        expect(lastSaveRect.bottom, lessThanOrEqualTo(sheetRect.bottom));
        expect(lastSaveRect.top, greaterThanOrEqualTo(browserViewport.top));
        expect(lastSaveRect.bottom, lessThanOrEqualTo(browserViewport.bottom));
        await tester.tap(find.text('Save 19'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }

      await tester.pumpWidget(const SizedBox.shrink());
    }
  });

  testWidgets('root Writer block uses an explicit section and bar choice', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final saveSystem = container.read(saveSystemProvider.notifier);
    final projectId = saveSystem.createProject(
      'Project',
      const ProjectConfig(),
    )!;
    saveSystem.selectProject(projectId);
    container
        .read(songwriterProvider.notifier)
        .addSection(label: 'Verse', lengthBars: 4);
    final sectionId = container.read(songwriterProvider).sections.single.id;
    final saveId = saveSystem.saveSnapshot(
      'Free strum',
      projectId,
      _testStrumSnapshot,
    )!;

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: Scaffold(body: SongwriterSavePanel())),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Section blocks'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Free strum'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('useWriterSaveButton')));
    await tester.tap(find.byKey(const Key('useWriterSaveButton')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('writerHandoffSection')), findsOneWidget);
    expect(find.text('New Rhythm track'), findsOneWidget);
    // The block keeps its own name.
    expect(find.byKey(const Key('writerImportNameField')), findsNothing);
    await tester.tap(find.byKey(_confirmKey));
    await tester.pumpAndSettle();

    final section = container
        .read(songwriterProvider)
        .sections
        .singleWhere((section) => section.id == sectionId);
    final lane = section.lanes.singleWhere(
      (candidate) => candidate.kind == SongLaneKind.guitarStrum,
    );
    expect(
      lane.anchorLaneId,
      section.lanes
          .singleWhere((candidate) => candidate.kind == SongLaneKind.harmony)
          .id,
    );
    final block = lane.blocks.single;
    expect(block.startBar, 0);
    expect(block.saveId, saveId);
    expect(
      container.read(saveSystemProvider).writerLinks.single.saveId,
      saveId,
    );

    await renameSelectedSave(tester, 'Renamed free strum');
    expect(
      container
          .read(saveSystemProvider)
          .saves
          .singleWhere((save) => save.id == saveId)
          .name,
      'Renamed free strum',
    );
  });

  testWidgets('a saved roll goes from Section blocks to a Notes track', (
    tester,
  ) async {
    useWindow(tester, const Size(390, 844));
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final saveSystem = container.read(saveSystemProvider.notifier);
    final projectId = saveSystem.createProject('Song', const ProjectConfig())!;
    saveSystem.selectProject(projectId);
    final writer = container.read(songwriterProvider.notifier)
      ..addSection(label: 'Verse', lengthBars: 4);
    PianoRollSnapshot roll(List<Map<String, dynamic>> notes) =>
        PianoRollSnapshot(
          tempo: 120,
          key: null,
          numerator: 4,
          denominator: 4,
          totalMeasures: 4,
          notes: notes,
          pitchRangeStart: 48,
          pitchRangeEnd: 84,
          selectedColumnTick: null,
          snapTicks: 1,
          highlightedNotes: const [],
        );
    saveSystem
      ..saveSnapshot(
        'Two bar riff',
        projectId,
        roll(const [
          {'midiNote': 60, 'startTick': 0, 'durationTicks': 4},
          {'midiNote': 64, 'startTick': 20, 'durationTicks': 4},
        ]),
      )
      ..saveSnapshot('Blank roll', projectId, roll(const []));

    await pumpStudio(tester, container, child: const SongwriterSavePanel());
    await tester.tap(find.text('Section blocks'));
    await tester.pumpAndSettle();
    final add = find.byKey(const Key('useWriterSaveButton'));
    await tester.tap(find.text('Blank roll'));
    await tester.pumpAndSettle();
    expect(add, findsNothing);
    await tester.tap(find.text('Two bar riff'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(add);
    await tester.tap(add);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(_confirmKey));
    await tester.pumpAndSettle();

    final song = container.read(songwriterProvider);
    final lane = song.sections.single.lanes.singleWhere(
      (lane) => lane.kind == SongLaneKind.melody,
    );
    expect(lane.blocks.single.spanBars, 2);
    expect(song.melodyPatterns.single.name, 'Two bar riff');
    expect(find.textContaining('Added Two bar riff · Verse'), findsOneWidget);
    writer.undo();
    expect(container.read(songwriterProvider).melodyPatterns, isEmpty);
    await tester.pump(const Duration(milliseconds: 600));
  });

  testWidgets('a strum block with no chord track to play says what to add', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final saveSystem = container.read(saveSystemProvider.notifier);
    final projectId = saveSystem.createProject(
      'Project',
      const ProjectConfig(
        defaultHarmonyInstrument: HarmonyLaneInstrument.piano,
      ),
    )!;
    saveSystem.selectProject(projectId);
    container
        .read(songwriterProvider.notifier)
        .addSection(label: 'Verse', lengthBars: 4);
    final section = container.read(songwriterProvider).sections.single;
    container
        .read(songwriterProvider.notifier)
        .removeLane(sectionId: section.id, laneId: section.lanes.single.id);
    saveSystem.saveSnapshot('Free strum', projectId, _testStrumSnapshot);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: Scaffold(body: SongwriterSavePanel())),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Section blocks'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Free strum'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('useWriterSaveButton')));
    await tester.tap(find.byKey(const Key('useWriterSaveButton')));
    await tester.pumpAndSettle();

    // Said before confirming.
    const reason = 'no chords for the rhythm to play';
    expect(find.textContaining(reason), findsOneWidget);
    expect(
      tester.widget<FilledButton>(find.byKey(_confirmKey)).onPressed,
      isNull,
    );
    await tester.tap(find.byKey(const Key('writerHandoffSection')));
    await tester.pumpAndSettle();
    await tester.tap(_choice('New 8-bar section'));
    await tester.pumpAndSettle();
    // A new section has a chord track, here on Piano.
    expect(find.textContaining(reason), findsNothing);
    await tester.tap(find.byKey(_confirmKey));
    await tester.pumpAndSettle();
    final added = container.read(songwriterProvider).sections.last;
    expect(added.lanes.map((lane) => lane.kind), [
      SongLaneKind.harmony,
      SongLaneKind.guitarStrum,
    ]);
    expect(added.lanes.last.anchorLaneId, added.lanes.first.id);
    expect(added.lanes.last.rhythmReplacesHit, isTrue);
  });

  testWidgets('legacy raw Harmony saves cannot be used in Writer', (
    tester,
  ) async {
    final fixture = _writerUseFixture(includeLegacyHarmony: true);
    addTearDown(fixture.container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: fixture.container,
        child: const MaterialApp(home: Scaffold(body: SongwriterSavePanel())),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Section blocks'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Legacy chord'));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('useWriterSaveButton')), findsNothing);
    final project = fixture.container.read(songwriterProvider);
    expect(
      project.sections
          .expand((section) => section.lanes)
          .expand((lane) => lane.blocks),
      isEmpty,
    );
    expect(
      fixture.container
          .read(saveSystemProvider)
          .writerLinks
          .where((link) => link.saveId == 'legacy-harmony-block'),
      isEmpty,
    );
  });

  testWidgets('a section block never takes the bar of another one', (
    tester,
  ) async {
    for (final size in [const Size(390, 844), const Size(1180, 820)]) {
      useWindow(tester, size);
      final fixture = _writerUseFixture();
      addTearDown(fixture.container.dispose);
      await pumpStudio(
        tester,
        fixture.container,
        child: const SongwriterSavePanel(),
      );
      await tester.tap(find.text('Section blocks'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Free strum'));
      await tester.pumpAndSettle();
      Future<void> open() async {
        await tester.ensureVisible(
          find.byKey(const Key('useWriterSaveButton')),
        );
        await tester.tap(find.byKey(const Key('useWriterSaveButton')));
        await tester.pumpAndSettle();
      }

      Finder bar(int index) =>
          find.byKey(Key('writerHandoffBar_${fixture.verseSectionId}_$index'));
      await open();
      await tester.tap(bar(1));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(_confirmKey));
      await tester.pumpAndSettle();
      expect(find.text('Added Free strum · Verse, bar 2'), findsOneWidget);
      // The notice covers the button until it goes.
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();

      await open();
      expect(find.text('Add to bar 3'), findsOneWidget);
      await tester.tap(bar(1));
      await tester.pumpAndSettle();
      expect(find.textContaining('Choose a free bar.'), findsOneWidget);
      expect(
        tester.widget<FilledButton>(find.byKey(_confirmKey)).onPressed,
        isNull,
      );
      final blocks = fixture.container
          .read(songwriterProvider)
          .sections
          .expand((section) => section.lanes)
          .expand((lane) => lane.blocks);
      expect(blocks.single.startBar, 1);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    }
  });

  testWidgets(
    'a section Writer save can be reused in another section with one canonical save',
    (tester) async {
      for (final size in [const Size(390, 844), const Size(1180, 820)]) {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        final fixture = _sectionReuseFixture();
        addTearDown(fixture.container.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: fixture.container,
            child: const MaterialApp(
              home: Scaffold(body: SongwriterSavePanel()),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Section blocks'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Shared strum'));
        await tester.pumpAndSettle();
        await tester.ensureVisible(
          find.byKey(const Key('useWriterSaveButton')),
        );
        await tester.tap(find.byKey(const Key('useWriterSaveButton')));
        await tester.pumpAndSettle();

        final sectionField = find.byKey(const Key('writerHandoffSection'));
        await tester.tap(sectionField);
        await tester.pumpAndSettle();
        await tester.tap(_choice('Chorus'));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(_confirmKey));
        await tester.pumpAndSettle();

        final writer = fixture.container.read(songwriterProvider);
        final chorus = writer.sections.singleWhere(
          (section) => section.id == fixture.chorusSectionId,
        );
        final strumLane = chorus.lanes.singleWhere(
          (lane) => lane.id == fixture.chorusStrumLaneId,
        );
        expect(strumLane.blocks.single.saveId, fixture.saveId);

        final saveState = fixture.container.read(saveSystemProvider);
        final links = saveState.writerLinks
            .where((link) => link.saveId == fixture.saveId)
            .toList();
        expect(links, hasLength(2));
        expect(links.map((link) => link.sectionId).toSet(), {
          fixture.verseSectionId,
          fixture.chorusSectionId,
        });
        expect(
          saveState.saves.where((save) => save.id == fixture.saveId),
          hasLength(1),
        );

        await renameSelectedSave(tester, 'Shared strum renamed');
        expect(
          fixture.container
              .read(saveSystemProvider)
              .saves
              .singleWhere((save) => save.id == fixture.saveId)
              .name,
          'Shared strum renamed',
        );
        expect(
          fixture.container
              .read(saveSystemProvider)
              .writerLinks
              .where((link) => link.saveId == fixture.saveId),
          hasLength(2),
        );
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      }
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
    },
  );

  testWidgets(
    'Use in Writer preserves the selected strum lane harmony anchor',
    (tester) async {
      for (final size in [const Size(390, 844), const Size(1180, 820)]) {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        final fixture = _strumAnchorFixture();
        addTearDown(fixture.container.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: fixture.container,
            child: const MaterialApp(
              home: Scaffold(body: SongwriterSavePanel()),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Section blocks'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Strum idea'));
        await tester.pumpAndSettle();
        await tester.ensureVisible(
          find.byKey(const Key('useWriterSaveButton')),
        );
        await tester.tap(find.byKey(const Key('useWriterSaveButton')));
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('writerHandoffTrack')));
        await tester.pumpAndSettle();
        await tester.tap(_choice('Secondary strum'));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(_confirmKey));
        await tester.pumpAndSettle();

        final section = fixture.container
            .read(songwriterProvider)
            .sections
            .singleWhere((candidate) => candidate.id == fixture.sectionId);
        final lane = section.lanes.singleWhere(
          (candidate) => candidate.id == fixture.strumLaneId,
        );
        expect(lane.anchorLaneId, fixture.secondaryHarmonyLaneId);
        expect(lane.blocks.single.saveId, fixture.saveId);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      }
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
    },
  );

  testWidgets(
    'Use in Writer selects a same-kind lane and resets it when section changes',
    (tester) async {
      for (final size in [const Size(390, 844), const Size(1180, 820)]) {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        final fixture = _writerUseFixture();
        addTearDown(fixture.container.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: fixture.container,
            child: const MaterialApp(
              home: Scaffold(body: SongwriterSavePanel()),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Section blocks'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Free strum'));
        await tester.pumpAndSettle();
        await tester.ensureVisible(
          find.byKey(const Key('useWriterSaveButton')),
        );
        await tester.tap(find.byKey(const Key('useWriterSaveButton')));
        await tester.pumpAndSettle();

        final sectionField = find.byKey(const Key('writerHandoffSection'));
        final track = find.byKey(const Key('writerHandoffTrack'));
        Future<void> choose(Finder field, String label) async {
          await tester.tap(field);
          await tester.pumpAndSettle();
          await tester.tap(_choice(label));
          await tester.pumpAndSettle();
        }

        await choose(track, 'Verse overlay');
        expect(find.textContaining('Verse overlay'), findsOneWidget);
        await choose(sectionField, 'Chorus');
        // The only track of its kind is stated, not offered.
        expect(find.textContaining('Chorus lead'), findsOneWidget);
        expect(track, findsNothing);
        await choose(sectionField, 'Verse');
        expect(find.textContaining('Verse primary'), findsOneWidget);
        await choose(track, 'Verse overlay');
        await tester.tap(find.byKey(_confirmKey));
        await tester.pumpAndSettle();

        final verse = fixture.container
            .read(songwriterProvider)
            .sections
            .singleWhere((section) => section.id == fixture.verseSectionId);
        final strumLanes = verse.lanes
            .where((lane) => lane.kind == SongLaneKind.guitarStrum)
            .toList();
        expect(strumLanes[0].id, fixture.primaryLaneId);
        expect(strumLanes[0].blocks, isEmpty);
        expect(strumLanes[1].id, fixture.overlayLaneId);
        expect(strumLanes[1].blocks.single.saveId, fixture.saveId);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      }
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
    },
  );
}

_WriterUseFixture _writerUseFixture({bool includeLegacyHarmony = false}) {
  const verseSectionId = 'verse';
  const chorusSectionId = 'chorus';
  const primaryLaneId = 'verse-primary';
  const overlayLaneId = 'verse-overlay';
  const saveId = 'free-block';
  const verseHarmonyLaneId = 'verse-harmony';
  const verseOverlayHarmonyLaneId = 'verse-overlay-harmony';
  const chorusHarmonyLaneId = 'chorus-harmony';
  const writerState = SongwriterProjectSnapshot(
    config: SongwriterConfig(tempo: 120, beatsPerBar: 4, beatUnit: 4),
    guitarStrumPatterns: [_testStrumPattern],
    sections: [
      SongSection(
        id: verseSectionId,
        label: 'Verse',
        lengthBars: 4,
        order: 0,
        lanes: [
          SongLane(
            id: verseHarmonyLaneId,
            kind: SongLaneKind.harmony,
            label: 'Verse harmony',
            order: 0,
          ),
          SongLane(
            id: verseOverlayHarmonyLaneId,
            kind: SongLaneKind.harmony,
            label: 'Verse overlay harmony',
            order: 1,
          ),
          SongLane(
            id: primaryLaneId,
            kind: SongLaneKind.guitarStrum,
            label: 'Verse primary',
            order: 2,
            anchorLaneId: verseHarmonyLaneId,
          ),
          SongLane(
            id: overlayLaneId,
            kind: SongLaneKind.guitarStrum,
            label: 'Verse overlay',
            order: 3,
            anchorLaneId: verseOverlayHarmonyLaneId,
          ),
        ],
      ),
      SongSection(
        id: chorusSectionId,
        label: 'Chorus',
        lengthBars: 4,
        order: 1,
        lanes: [
          SongLane(
            id: chorusHarmonyLaneId,
            kind: SongLaneKind.harmony,
            label: 'Chorus harmony',
            order: 0,
          ),
          SongLane(
            id: 'chorus-lead',
            kind: SongLaneKind.guitarStrum,
            label: 'Chorus lead',
            order: 1,
            anchorLaneId: chorusHarmonyLaneId,
          ),
        ],
      ),
    ],
  );
  final container = ProviderContainer(
    overrides: [
      saveSystemProvider.overrideWith(
        () => _SeededSaveSystemNotifier(
          _writerPanelSaveState(includeLegacyHarmony: includeLegacyHarmony),
        ),
      ),
      songwriterProvider.overrideWith(
        () => _SeededSongwriterNotifier(writerState),
      ),
    ],
  );

  return _WriterUseFixture(
    container: container,
    verseSectionId: verseSectionId,
    chorusSectionId: chorusSectionId,
    primaryLaneId: primaryLaneId,
    overlayLaneId: overlayLaneId,
    saveId: saveId,
  );
}

class _WriterUseFixture {
  final ProviderContainer container;
  final String verseSectionId;
  final String chorusSectionId;
  final String primaryLaneId;
  final String overlayLaneId;
  final String saveId;

  const _WriterUseFixture({
    required this.container,
    required this.verseSectionId,
    required this.chorusSectionId,
    required this.primaryLaneId,
    required this.overlayLaneId,
    required this.saveId,
  });
}

_SectionReuseFixture _sectionReuseFixture() {
  const verseSectionId = 'verse';
  const chorusSectionId = 'chorus';
  const saveId = 'shared-writer-strum';
  const strumLaneId = 'verse-strum';
  const chorusStrumLaneId = 'chorus-strum';
  const writerPattern = GuitarStrumPattern(
    id: 'shared-strum-pattern',
    name: 'Down-up groove',
    lengthTicks: 16,
    events: [GuitarStrumEvent(tick: 0, direction: GuitarStrumDirection.down)],
  );
  const writerSnapshot = WriterBlockSnapshot(
    laneKind: SongLaneKind.guitarStrum,
    guitarStrumPattern: writerPattern,
  );
  const writerState = SongwriterProjectSnapshot(
    config: SongwriterConfig(tempo: 120, beatsPerBar: 4, beatUnit: 4),
    guitarStrumPatterns: [writerPattern],
    sections: [
      SongSection(
        id: verseSectionId,
        label: 'Verse',
        lengthBars: 4,
        order: 0,
        lanes: [
          SongLane(
            id: 'verse-harmony',
            kind: SongLaneKind.harmony,
            label: 'Verse harmony',
            order: 0,
          ),
          SongLane(
            id: strumLaneId,
            kind: SongLaneKind.guitarStrum,
            label: 'Verse strum',
            order: 1,
            anchorLaneId: 'verse-harmony',
            blocks: [
              SongBlock(
                id: 'verse-strum-block',
                startBar: 0,
                spanBars: 1,
                saveId: saveId,
                embedded: writerSnapshot,
                patternId: 'shared-strum-pattern',
              ),
            ],
          ),
        ],
      ),
      SongSection(
        id: chorusSectionId,
        label: 'Chorus',
        lengthBars: 4,
        order: 1,
        lanes: [
          SongLane(
            id: 'chorus-harmony',
            kind: SongLaneKind.harmony,
            label: 'Chorus harmony',
            order: 0,
          ),
          SongLane(
            id: chorusStrumLaneId,
            kind: SongLaneKind.guitarStrum,
            label: 'Chorus strum',
            order: 1,
            anchorLaneId: 'chorus-harmony',
          ),
        ],
      ),
    ],
  );
  const project = SaveFolder(
    id: 'project',
    name: 'Project',
    createdAt: 1,
    order: 0,
    kind: SaveFolderKind.project,
  );
  const verseFolder = SaveFolder(
    id: 'verse-folder',
    name: 'Verse',
    parentId: 'project',
    createdAt: 2,
    order: 0,
    writerSectionId: verseSectionId,
  );
  const chorusFolder = SaveFolder(
    id: 'chorus-folder',
    name: 'Chorus',
    parentId: 'project',
    createdAt: 3,
    order: 1,
    writerSectionId: chorusSectionId,
  );
  const save = SaveEntry(
    id: saveId,
    name: 'Shared strum',
    folderId: 'verse-folder',
    snapshot: writerSnapshot,
    createdAt: 4,
    updatedAt: 4,
    order: 0,
    origin: SaveOrigin.writer,
  );
  final container = ProviderContainer(
    overrides: [
      saveSystemProvider.overrideWith(
        () => _SeededSaveSystemNotifier(
          const SaveSystemState(
            folders: [project, verseFolder, chorusFolder],
            saves: [save],
            writerLinks: [
              WriterSaveLink(
                blockId: 'verse-strum-block',
                sectionId: verseSectionId,
                folderId: 'verse-folder',
                saveId: saveId,
                laneKind: SongLaneKind.guitarStrum,
              ),
            ],
            hydrated: true,
            selectedProjectId: 'project',
          ),
        ),
      ),
      songwriterProvider.overrideWith(
        () => _SeededSongwriterNotifier(writerState),
      ),
    ],
  );
  return _SectionReuseFixture(
    container: container,
    verseSectionId: verseSectionId,
    chorusSectionId: chorusSectionId,
    chorusStrumLaneId: chorusStrumLaneId,
    saveId: saveId,
  );
}

class _SectionReuseFixture {
  final ProviderContainer container;
  final String verseSectionId;
  final String chorusSectionId;
  final String chorusStrumLaneId;
  final String saveId;

  const _SectionReuseFixture({
    required this.container,
    required this.verseSectionId,
    required this.chorusSectionId,
    required this.chorusStrumLaneId,
    required this.saveId,
  });
}

_StrumAnchorFixture _strumAnchorFixture() {
  const sectionId = 'verse';
  const secondaryHarmonyLaneId = 'harmony-secondary';
  const strumLaneId = 'strum-secondary';
  const saveId = 'strum-save';
  const pattern = GuitarStrumPattern(
    id: 'strum-pattern',
    name: 'Down-up pattern',
    lengthTicks: 16,
    events: [GuitarStrumEvent(tick: 0, direction: GuitarStrumDirection.down)],
  );
  const writerSnapshot = WriterBlockSnapshot(
    laneKind: SongLaneKind.guitarStrum,
    guitarStrumPattern: pattern,
  );
  const project = SaveFolder(
    id: 'project',
    name: 'Project',
    createdAt: 1,
    order: 0,
    kind: SaveFolderKind.project,
  );
  const writerState = SongwriterProjectSnapshot(
    config: SongwriterConfig(tempo: 120, beatsPerBar: 4, beatUnit: 4),
    sections: [
      SongSection(
        id: sectionId,
        label: 'Verse',
        lengthBars: 4,
        order: 0,
        lanes: [
          SongLane(
            id: 'harmony-primary',
            kind: SongLaneKind.harmony,
            label: 'Primary harmony',
            order: 0,
          ),
          SongLane(
            id: secondaryHarmonyLaneId,
            kind: SongLaneKind.harmony,
            label: 'Secondary harmony',
            order: 1,
          ),
          SongLane(
            id: 'strum-primary',
            kind: SongLaneKind.guitarStrum,
            label: 'Primary strum',
            order: 2,
          ),
          SongLane(
            id: strumLaneId,
            kind: SongLaneKind.guitarStrum,
            label: 'Secondary strum',
            order: 3,
            anchorLaneId: secondaryHarmonyLaneId,
          ),
        ],
      ),
    ],
  );
  const save = SaveEntry(
    id: saveId,
    name: 'Strum idea',
    folderId: 'project',
    snapshot: writerSnapshot,
    createdAt: 2,
    updatedAt: 2,
    order: 0,
  );
  final container = ProviderContainer(
    overrides: [
      saveSystemProvider.overrideWith(
        () => _SeededSaveSystemNotifier(
          const SaveSystemState(
            folders: [project],
            saves: [save],
            hydrated: true,
            selectedProjectId: 'project',
          ),
        ),
      ),
      songwriterProvider.overrideWith(
        () => _SeededSongwriterNotifier(writerState),
      ),
    ],
  );
  return _StrumAnchorFixture(
    container: container,
    sectionId: sectionId,
    secondaryHarmonyLaneId: secondaryHarmonyLaneId,
    strumLaneId: strumLaneId,
    saveId: saveId,
  );
}

class _StrumAnchorFixture {
  final ProviderContainer container;
  final String sectionId;
  final String secondaryHarmonyLaneId;
  final String strumLaneId;
  final String saveId;

  const _StrumAnchorFixture({
    required this.container,
    required this.sectionId,
    required this.secondaryHarmonyLaneId,
    required this.strumLaneId,
    required this.saveId,
  });
}

ProviderContainer _writerPanelContainer() {
  return ProviderContainer(
    overrides: [
      saveSystemProvider.overrideWith(
        () => _SeededSaveSystemNotifier(_writerPanelSaveState()),
      ),
    ],
  );
}

SaveSystemState _writerPanelSaveState({bool includeLegacyHarmony = false}) {
  const project = SaveFolder(
    id: 'project',
    name: 'Project',
    createdAt: 1,
    order: 0,
    kind: SaveFolderKind.project,
  );
  const version = SaveEntry(
    id: 'song-version',
    name: 'Saved song',
    folderId: 'project',
    snapshot: SongwriterProjectSnapshot(
      config: SongwriterConfig(tempo: 120, beatsPerBar: 4, beatUnit: 4),
    ),
    createdAt: 2,
    updatedAt: 2,
    order: 0,
  );
  const freeBlock = SaveEntry(
    id: 'free-block',
    name: 'Free strum',
    folderId: 'project',
    snapshot: _testStrumSnapshot,
    createdAt: 3,
    updatedAt: 3,
    order: 1,
  );
  const legacyHarmonyBlock = SaveEntry(
    id: 'legacy-harmony-block',
    name: 'Legacy chord',
    folderId: 'project',
    snapshot: WriterBlockSnapshot(
      laneKind: SongLaneKind.harmony,
      chordSymbol: 'C',
      chordQuality: '',
      chordRootPc: 0,
      chordNotes: ['C', 'E', 'G'],
    ),
    createdAt: 4,
    updatedAt: 4,
    order: 2,
  );
  return SaveSystemState(
    folders: const [project],
    saves: [
      version,
      if (!includeLegacyHarmony) freeBlock,
      if (includeLegacyHarmony) legacyHarmonyBlock,
    ],
    hydrated: true,
    selectedProjectId: 'project',
  );
}

SaveSystemState _manyWriterSavesState() {
  const project = SaveFolder(
    id: 'project',
    name: 'Project',
    createdAt: 1,
    order: 0,
    kind: SaveFolderKind.project,
  );
  return SaveSystemState(
    folders: const [project],
    saves: List.generate(
      20,
      (index) => SaveEntry(
        id: 'save-${index.toString().padLeft(2, '0')}',
        name: 'Save ${index.toString().padLeft(2, '0')}',
        folderId: 'project',
        snapshot: const WriterBlockSnapshot(
          laneKind: SongLaneKind.harmony,
          chordSymbol: 'Am7',
        ),
        createdAt: index + 2,
        updatedAt: index + 2,
        order: index,
      ),
    ),
    hydrated: true,
    selectedProjectId: 'project',
  );
}

class _SeededSaveSystemNotifier extends SaveSystemNotifier {
  final SaveSystemState seed;

  _SeededSaveSystemNotifier(this.seed);

  @override
  SaveSystemState build() => seed;
}

class _SeededSongwriterNotifier extends SongwriterNotifier {
  final SongwriterProjectSnapshot seed;

  _SeededSongwriterNotifier(this.seed);

  @override
  SongwriterProjectSnapshot build() => seed;
}
