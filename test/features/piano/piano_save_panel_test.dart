import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:muzician/features/piano/piano_save_panel.dart';
import 'package:muzician/models/fretboard.dart';
import 'package:muzician/models/harmony_lane_instrument.dart';
import 'package:muzician/models/piano.dart';
import 'package:muzician/models/save_system.dart';
import 'package:muzician/models/songwriter.dart';
import 'package:muzician/store/piano_store.dart';
import 'package:muzician/store/save_system_store.dart';
import 'package:muzician/store/songwriter_store.dart';
import 'package:muzician/store/songwriter_sessions_store.dart';
import 'package:muzician/schema/rules/songwriter_rules.dart'
    show makeHarmonyBlock;
import 'package:muzician/models/project_config.dart';
import 'package:shared_preferences/shared_preferences.dart';

Widget _wrap(ProviderContainer container, {String? linkedEditSaveId}) {
  return UncontrolledProviderScope(
    container: container,
    child: MaterialApp(
      home: Scaffold(body: PianoSavePanel(linkedEditSaveId: linkedEditSaveId)),
    ),
  );
}

Future<void> _loadSave(
  WidgetTester tester, {
  required String folderName,
  required String saveName,
}) async {
  await tester.tap(find.text(folderName));
  await tester.pumpAndSettle();
  await tester.tap(find.text(saveName));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Load'));
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'loading a snapshot with a scale syncs pending and active scale',
    (tester) async {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final saveSystem = container.read(saveSystemProvider.notifier);
      final dumpId = saveSystem.ensureDumpFolder();
      saveSystem.selectProject(dumpId);
      final folderId = container
          .read(saveSystemProvider.notifier)
          .createSaveFolder('Piano Saves', dumpId);
      expect(folderId, isNotNull);

      final saveId = container
          .read(saveSystemProvider.notifier)
          .saveSnapshot(
            'With Scale',
            folderId!,
            PianoSnapshot(
              currentRange: PianoRangeName.key61,
              selectedKeys: const [],
              selectedNotes: const [],
              viewMode: PianoViewMode.exact,
              pendingScale: const PendingScale(root: 'D', scaleName: 'dorian'),
            ),
          );
      expect(saveId, isNotNull);

      await tester.pumpWidget(_wrap(container));
      await tester.pumpAndSettle();

      await _loadSave(
        tester,
        folderName: 'Piano Saves',
        saveName: 'With Scale',
      );

      expect(container.read(pianoPendingScaleProvider), (
        root: 'D',
        scaleName: 'dorian',
      ));
      expect(container.read(pianoActiveScaleProvider), (
        root: 'D',
        scaleName: 'dorian',
      ));
    },
  );

  testWidgets(
    'Harmony piano saves are filtered, selectable, and load native state',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final saveSystem = container.read(saveSystemProvider.notifier);
      await saveSystem.hydrate();
      final projectId = saveSystem.createProject(
        'Piano project',
        const ProjectConfig(
          defaultHarmonyInstrument: HarmonyLaneInstrument.piano,
        ),
      )!;
      saveSystem.selectProject(projectId);

      saveSystem.saveSnapshot(
        'Piano Harmony',
        projectId,
        _pianoHarmonySnapshot(
          currentRange: PianoRangeName.key88,
          selectedNotes: const ['C', 'E', 'G'],
          pendingChord: const PendingChord(
            root: 'C',
            quality: 'major',
            symbol: 'C',
          ),
          pendingScale: const PendingScale(root: 'D', scaleName: 'dorian'),
        ),
      );
      saveSystem.saveSnapshot(
        'Fretboard Harmony',
        projectId,
        _fretboardHarmonySnapshot(),
      );

      await tester.pumpWidget(_wrap(container));
      await tester.pumpAndSettle();
      expect(find.text('Piano Harmony'), findsOneWidget);
      expect(find.text('Fretboard Harmony'), findsNothing);

      await tester.tap(find.text('Piano Harmony'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('useWriterSaveButton')), findsOneWidget);
      await tester.tap(find.text('Load'));
      await tester.pumpAndSettle();

      expect(container.read(pianoProvider).currentRange, PianoRangeName.key88);
      expect(container.read(pianoProvider).selectedNotes, ['C', 'E', 'G']);
      expect(container.read(pianoPendingChordProvider), (
        root: 'C',
        quality: 'major',
      ));
      expect(container.read(pianoPendingScaleProvider), isNull);
      expect(container.read(pianoActiveScaleProvider), isNull);
    },
  );

  testWidgets('shared Harmony piano edits can create a standalone Save', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final saveSystem = container.read(saveSystemProvider.notifier);
    await saveSystem.hydrate();
    final projectId = saveSystem.createProject(
      'Piano project',
      const ProjectConfig(
        defaultHarmonyInstrument: HarmonyLaneInstrument.piano,
      ),
    )!;
    saveSystem.selectProject(projectId);
    final saveId = _addHarmonyChordSave(container, addSecondPlacement: true);
    container.read(pianoProvider.notifier).loadExactMidis([60, 64, 67]);
    container.read(pianoProvider.notifier).setRange(PianoRangeName.key88);

    await tester.pumpWidget(_wrap(container, linkedEditSaveId: saveId));
    await tester.pumpAndSettle();
    expect(
      container
          .read(saveSystemProvider)
          .writerLinks
          .where((link) => link.saveId == saveId),
      hasLength(2),
    );
    expect(find.byKey(const Key('updateLinkedSaveButton')), findsOneWidget);
    await tester.tap(find.byKey(const Key('updateLinkedSaveButton')));
    await tester.pumpAndSettle();
    expect(find.text('This chord is used in multiple places'), findsOneWidget);
    await tester.tap(find.byKey(const Key('createStandaloneHarmonySave')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('standaloneHarmonySaveNameField')),
      'C independent',
    );
    await tester.tap(find.byKey(const Key('confirmStandaloneHarmonySave')));
    await tester.pumpAndSettle();

    final saveState = container.read(saveSystemProvider);
    final canonical = saveState.saves.singleWhere((save) => save.id == saveId);
    expect(canonical.snapshot, isA<HarmonyChordSnapshot>());
    final updated = canonical.snapshot as HarmonyChordSnapshot;
    expect(updated.instrumentState, isA<PianoSnapshot>());
    expect(
      (updated.instrumentState as PianoSnapshot).currentRange,
      PianoRangeName.key61,
    );
    expect(updated.writerBlock.laneKind, SongLaneKind.harmony);
    final standalone = saveState.saves.singleWhere(
      (save) => save.name == 'C independent',
    );
    expect(standalone.origin, SaveOrigin.manual);
    expect(standalone.folderId, projectId);
    expect(standalone.snapshot, isA<HarmonyChordSnapshot>());
    final standaloneHarmony = standalone.snapshot as HarmonyChordSnapshot;
    expect(standaloneHarmony.writerBlock.laneKind, SongLaneKind.harmony);
    expect(standaloneHarmony.instrumentState, isA<PianoSnapshot>());
    expect(
      (standaloneHarmony.instrumentState as PianoSnapshot).currentRange,
      PianoRangeName.key88,
    );
    expect(
      saveState.writerLinks.where((link) => link.saveId == saveId),
      hasLength(2),
    );
    expect(saveState.saves, hasLength(2));
    await container.read(songwriterSessionsProvider.notifier).flush();
  });

  testWidgets('Dump root ideas do not offer Use in Writer', (tester) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final saveSystem = container.read(saveSystemProvider.notifier);
    final dumpId = saveSystem.ensureDumpFolder();
    saveSystem.selectProject(dumpId);
    saveSystem.saveSnapshot(
      'Dump piano',
      dumpId,
      PianoSnapshot(
        currentRange: PianoRangeName.key61,
        selectedKeys: const [],
        selectedNotes: const [],
        viewMode: PianoViewMode.exact,
      ),
    );

    await tester.pumpWidget(_wrap(container));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Dump piano'));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('useWriterSaveButton')), findsNothing);
    expect(find.byKey(const Key('useWriterSaveAction')), findsNothing);
    await tester.tap(find.byKey(const Key('saveBrowserGridToggle')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('useWriterSaveButton')), findsNothing);
    expect(find.byKey(const Key('useWriterSaveAction')), findsNothing);
  });

  testWidgets('removing the final Writer link clears the edit target', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final saveSystem = container.read(saveSystemProvider.notifier);
    await saveSystem.hydrate();
    final projectId = saveSystem.createProject(
      'Piano project',
      const ProjectConfig(
        defaultHarmonyInstrument: HarmonyLaneInstrument.piano,
      ),
    )!;
    saveSystem.selectProject(projectId);
    final writer = container.read(songwriterProvider.notifier);
    writer.addSection(label: 'Verse', lengthBars: 4);
    final section = container.read(songwriterProvider).sections.single;
    final snapshot = _eligiblePianoSnapshot();
    container.read(pianoProvider.notifier).loadSnapshot(snapshot);
    final saveId = saveSystem.saveSnapshot(
      'Linked piano',
      projectId,
      snapshot,
    )!;
    expect(
      writer.insertInstrumentSelectionAtBar(
        sectionId: section.id,
        startBar: 0,
        snapshot: snapshot,
        asExactHarmony: true,
        chordSymbol: 'Linked piano',
        saveName: 'Linked piano',
        reuseSaveId: saveId,
      ),
      isTrue,
    );
    final lane = container
        .read(songwriterProvider)
        .sections
        .single
        .lanes
        .singleWhere((candidate) => candidate.kind == SongLaneKind.harmony);
    final block = lane.blocks.single;

    await tester.pumpWidget(_wrap(container, linkedEditSaveId: saveId));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('updateLinkedSaveButton')), findsOneWidget);

    writer.removeBlock(
      sectionId: section.id,
      laneId: lane.id,
      blockId: block.id,
    );
    await tester.pumpAndSettle();

    expect(container.read(saveSystemProvider).writerLinks, isEmpty);
    expect(find.byKey(const Key('updateLinkedSaveButton')), findsNothing);
  });

  testWidgets('Use in Writer reuses a root Piano save and can update it', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(800, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    SharedPreferences.setMockInitialValues({});
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final saveSystem = container.read(saveSystemProvider.notifier);
    await saveSystem.hydrate();
    final projectId = saveSystem.createProject(
      'Piano project',
      const ProjectConfig(
        defaultHarmonyInstrument: HarmonyLaneInstrument.piano,
      ),
    )!;
    saveSystem.selectProject(projectId);
    container
        .read(songwriterProvider.notifier)
        .addSection(label: 'Verse', lengthBars: 4);
    final snapshot = _eligiblePianoSnapshot();
    final saveId = saveSystem.saveSnapshot('Piano idea', projectId, snapshot)!;

    await tester.pumpWidget(_wrap(container));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Piano idea'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('useWriterSaveButton')));
    await tester.pumpAndSettle();
    final sectionId = container.read(songwriterProvider).sections.single.id;
    await tester.tap(find.byKey(Key('writerHandoffBar_${sectionId}_0')));
    await tester.pumpAndSettle();
    final block = container
        .read(songwriterProvider)
        .sections
        .single
        .lanes
        .singleWhere((candidate) => candidate.kind == SongLaneKind.harmony)
        .blocks
        .single;
    expect(block.saveId, saveId);
    expect(container.read(saveSystemProvider).saves, hasLength(1));

    await tester.tap(find.text('Edit'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Piano idea'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Renamed piano idea');
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();

    expect(
      container
          .read(saveSystemProvider)
          .saves
          .singleWhere((save) => save.id == saveId)
          .name,
      'Renamed piano idea',
    );
    expect(
      container
          .read(songwriterProvider)
          .sections
          .single
          .lanes
          .singleWhere((candidate) => candidate.kind == SongLaneKind.harmony)
          .blocks
          .single
          .saveId,
      saveId,
    );

    container.read(pianoProvider.notifier).loadSnapshot(snapshot);
    container.read(pianoProvider.notifier).setRange(PianoRangeName.key88);
    await tester.pumpWidget(_wrap(container, linkedEditSaveId: saveId));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('updateLinkedSaveButton')));
    await tester.pumpAndSettle();
    final canonical = container
        .read(saveSystemProvider)
        .saves
        .singleWhere((save) => save.id == saveId);
    expect(
      ((canonical.snapshot as HarmonyChordSnapshot).instrumentState
              as PianoSnapshot)
          .currentRange,
      PianoRangeName.key88,
    );
    await container.read(songwriterSessionsProvider.notifier).flush();
  });

  testWidgets('save reuse and linked update fit compact and wide layouts', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    for (final viewport in [const Size(390, 844), const Size(1180, 820)]) {
      tester.view.physicalSize = viewport;
      SharedPreferences.setMockInitialValues({});
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final saveSystem = container.read(saveSystemProvider.notifier);
      await saveSystem.hydrate();
      final projectId = saveSystem.createProject(
        'Piano project',
        const ProjectConfig(
          defaultHarmonyInstrument: HarmonyLaneInstrument.piano,
        ),
      )!;
      saveSystem.selectProject(projectId);
      container
          .read(songwriterProvider.notifier)
          .addSection(label: 'Verse', lengthBars: 4);
      final snapshot = _eligiblePianoSnapshot();
      final saveId = saveSystem.saveSnapshot('Root idea', projectId, snapshot)!;

      await tester.pumpWidget(_wrap(container));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Root idea'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('useWriterSaveButton')));
      await tester.pumpAndSettle();
      final sectionId = container.read(songwriterProvider).sections.single.id;
      await tester.tap(find.byKey(Key('writerHandoffBar_${sectionId}_0')));
      await tester.pumpAndSettle();

      final block = container
          .read(songwriterProvider)
          .sections
          .single
          .lanes
          .singleWhere((candidate) => candidate.kind == SongLaneKind.harmony)
          .blocks
          .single;
      expect(block.saveId, saveId);
      expect(container.read(saveSystemProvider).saves, hasLength(1));

      container.read(pianoProvider.notifier).loadSnapshot(snapshot);
      container.read(pianoProvider.notifier).setRange(PianoRangeName.key88);
      await tester.pumpWidget(_wrap(container, linkedEditSaveId: saveId));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('updateLinkedSaveButton')), findsOneWidget);
      await tester.tap(find.byKey(const Key('updateLinkedSaveButton')));
      await tester.pumpAndSettle();

      final canonical = container
          .read(saveSystemProvider)
          .saves
          .singleWhere((save) => save.id == saveId);
      expect(
        ((canonical.snapshot as HarmonyChordSnapshot).instrumentState
                as PianoSnapshot)
            .currentRange,
        PianoRangeName.key88,
      );
      await container.read(songwriterSessionsProvider.notifier).flush();
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    }
  });
}

HarmonyChordSnapshot _pianoHarmonySnapshot({
  PianoRangeName currentRange = PianoRangeName.key61,
  List<String> selectedNotes = const [],
  PendingChord? pendingChord,
  PendingScale? pendingScale,
}) => HarmonyChordSnapshot(
  harmonyInstrument: HarmonyLaneInstrument.piano,
  writerBlock: WriterBlockSnapshot(
    laneKind: SongLaneKind.harmony,
    chordSymbol: 'C',
    chordQuality: '',
    chordRootPc: 0,
    chordNotes: selectedNotes,
  ),
  instrumentState: PianoSnapshot(
    currentRange: currentRange,
    selectedKeys: selectedNotes.isEmpty
        ? const []
        : const [
            PianoCoordinate(keyIndex: 0, midiNote: 60, noteName: 'C'),
            PianoCoordinate(keyIndex: 1, midiNote: 64, noteName: 'E'),
            PianoCoordinate(keyIndex: 2, midiNote: 67, noteName: 'G'),
          ],
    selectedNotes: selectedNotes,
    viewMode: PianoViewMode.exact,
    pendingChord: pendingChord,
    pendingScale: pendingScale,
  ),
);

PianoSnapshot _eligiblePianoSnapshot({
  PianoRangeName range = PianoRangeName.key61,
}) => PianoSnapshot(
  currentRange: range,
  selectedKeys: const [
    PianoCoordinate(keyIndex: 0, midiNote: 60, noteName: 'C'),
    PianoCoordinate(keyIndex: 1, midiNote: 64, noteName: 'E'),
    PianoCoordinate(keyIndex: 2, midiNote: 67, noteName: 'G'),
  ],
  selectedNotes: const ['C', 'E', 'G'],
  viewMode: PianoViewMode.exact,
);

HarmonyChordSnapshot _fretboardHarmonySnapshot() => HarmonyChordSnapshot(
  harmonyInstrument: HarmonyLaneInstrument.fretboard,
  writerBlock: const WriterBlockSnapshot(laneKind: SongLaneKind.harmony),
  instrumentState: FretboardSnapshot(
    tuning: TuningName.standard,
    numFrets: 12,
    capo: 0,
    selectedCells: const [],
    selectedNotes: const [],
    viewMode: FretboardViewMode.exact,
  ),
);

String _addHarmonyChordSave(
  ProviderContainer container, {
  bool addSecondPlacement = false,
}) {
  final writer = container.read(songwriterProvider.notifier);
  writer.addSection(label: 'Verse', lengthBars: 4);
  final section = container.read(songwriterProvider).sections.single;
  final lane = section.lanes.singleWhere(
    (candidate) => candidate.kind == SongLaneKind.harmony,
  );
  final result = writer.addHarmonyChord(
    sectionId: section.id,
    laneId: lane.id,
    saveName: 'C major',
    block: makeHarmonyBlock(
      startBar: 0,
      spanBars: 1,
      chordSymbol: 'C',
      chordQuality: '',
      chordRootPc: 0,
      chordNotes: const ['C', 'E', 'G'],
    ),
  );
  if (!result.success || result.blockId == null) {
    throw StateError(result.errorMessage ?? 'Could not add the test chord.');
  }
  final block = container
      .read(songwriterProvider)
      .sections
      .single
      .lanes
      .singleWhere((candidate) => candidate.id == lane.id)
      .blocks
      .singleWhere((candidate) => candidate.id == result.blockId);
  final saveId = block.saveId;
  if (saveId == null) throw StateError('The test chord has no canonical Save.');
  if (addSecondPlacement &&
      !writer.insertWriterBlockFromSave(
        saveId: saveId,
        sectionId: section.id,
        laneKind: SongLaneKind.harmony,
        startBar: 1,
        laneId: lane.id,
      )) {
    throw StateError('Could not add the second test placement.');
  }
  return saveId;
}
