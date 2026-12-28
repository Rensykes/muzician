import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:muzician/features/instrument_shared/instrument_binding.dart';
import 'package:muzician/features/instrument_shared/writer_handoff.dart';
import 'package:muzician/models/app_theme_variant.dart';
import 'package:muzician/models/fretboard.dart';
import 'package:muzician/models/harmonic_analysis.dart';
import 'package:muzician/models/harmony_lane_instrument.dart';
import 'package:muzician/models/piano.dart';
import 'package:muzician/models/project_config.dart';
import 'package:muzician/models/save_system.dart';
import 'package:muzician/models/songwriter.dart';
import 'package:muzician/schema/rules/songwriter_rules.dart';
import 'package:muzician/store/fretboard_store.dart';
import 'package:muzician/store/piano_store.dart';
import 'package:muzician/store/save_system_store.dart';
import 'package:muzician/store/settings_store.dart';
import 'package:muzician/store/songwriter_sessions_store.dart';
import 'package:muzician/store/songwriter_store.dart';
import 'package:muzician/utils/note_utils.dart' show NoteSpelling;
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/studio_host.dart';

const _chord = ChordDetectionResult(root: 'C', quality: '');
final _confirm = find.byKey(const Key('confirmWriterImportName'));
final _nameField = find.byKey(const Key('writerImportNameField'));
final _note = find.byKey(const Key('writerHandoffNote'));

Future<ProviderContainer> _newContainer([
  AppThemeVariant variant = AppThemeVariant.flowMint,
]) async {
  SharedPreferences.setMockInitialValues({});
  final container = ProviderContainer();
  addTearDown(container.dispose);
  await container.read(settingsProvider.notifier).setThemeVariant(variant);
  await container.read(saveSystemProvider.notifier).hydrate();
  return container;
}

String _createProject(
  ProviderContainer container, {
  HarmonyLaneInstrument instrument = HarmonyLaneInstrument.fretboard,
  String name = 'Song project',
}) {
  final notifier = container.read(saveSystemProvider.notifier);
  final id = notifier.createProject(
    name,
    ProjectConfig(defaultHarmonyInstrument: instrument),
  )!;
  notifier.selectProject(id);
  return id;
}

SongSection _addSection(
  ProviderContainer container, {
  String label = 'Verse',
  int bars = 4,
}) {
  container
      .read(songwriterProvider.notifier)
      .addSection(label: label, lengthBars: bars);
  return container.read(songwriterProvider).sections.last;
}

void _addF(
  ProviderContainer container,
  SongSection section, {
  int bar = 0,
  int span = 1,
}) => container
    .read(songwriterProvider.notifier)
    .addHarmonyBlock(
      sectionId: section.id,
      laneId: section.lanes.first.id,
      block: makeHarmonyBlock(
        startBar: bar,
        spanBars: span,
        chordSymbol: 'F',
        chordQuality: '',
        chordRootPc: 5,
        chordNotes: const ['F', 'A', 'C'],
      ),
    );

void _selectNotes(
  ProviderContainer container, [
  List<String> notes = const ['C', 'E', 'G'],
  List<(int, int)> cells = const [(4, 3), (3, 2), (2, 0)],
]) {
  final fretboard = container.read(fretboardProvider.notifier)
    ..setInputMode(FretboardInputMode.chord)
    ..clearSelectedNotes();
  for (final (index, cell) in cells.indexed) {
    fretboard.toggleCell(cell.$1, cell.$2, notes[index]);
  }
}

Future<void> _mount(
  WidgetTester tester,
  ProviderContainer container, {
  InstrumentBinding? binding,
  VoidCallback? onAdded,
  SaveEntry? reuseSave,
  List<ChordDetectionResult> chords = const [_chord],
  double scale = 1,
}) => pumpStudio(
  tester,
  container,
  scale: scale,
  child: Consumer(
    builder: (context, ref, _) => Center(
      child: FilledButton(
        key: const Key('startHandoff'),
        onPressed: () => startWriterHandoff(
          context: context,
          ref: ref,
          binding: binding ?? fretboardBinding,
          chordResults: chords,
          onAdded: onAdded,
          reuseSave: reuseSave,
        ),
        child: const Text('Start handoff'),
      ),
    ),
  ),
);

Future<void> _open(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key('startHandoff')));
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Finder _choice(String label) =>
    find.widgetWithText(CheckedPopupMenuItem<String>, label);

Finder _bar(String? sectionId, int bar) =>
    find.byKey(Key('writerHandoffBar_${sectionId ?? 'new'}_$bar'));

String _action(WidgetTester tester) => tester
    .widget<Text>(find.descendant(of: _confirm, matching: find.byType(Text)))
    .data!;

bool _canConfirm(WidgetTester tester) =>
    tester.widget<FilledButton>(_confirm).onPressed != null;

List<SongBlock> _blocks(ProviderContainer container, [int section = 0]) =>
    container.read(songwriterProvider).sections[section].lanes.first.blocks;

SaveEntry _saveOf(ProviderContainer container, SongBlock block) => container
    .read(saveSystemProvider)
    .saves
    .singleWhere((save) => save.id == block.saveId);

/// Lets the drafts be written before the container goes.
Future<void> _flush(ProviderContainer container) =>
    container.read(songwriterSessionsProvider.notifier).flush();

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('two taps add the best chord to the first free bar', (
    tester,
  ) async {
    final container = await _newContainer();
    _createProject(container);
    final section = _addSection(container);
    _addF(container, section);
    _selectNotes(container);
    var added = 0;
    await _mount(tester, container, onAdded: () => added++);

    await _open(tester);
    expect(_action(tester), 'Add to bar 2');
    expect(tester.widget<TextField>(_nameField).controller!.text, 'C');
    await _tap(tester, _confirm);

    final block = _blocks(container).last;
    expect((block.startBar, block.spanBars), (1, 1));
    expect(block.chordSymbol, 'C');
    expect(block.chordNotes, ['C', 'E', 'G']);
    expect(_saveOf(container, block).name, 'C');
    // Played as it was on the neck, not with a shape Writer picks.
    final native =
        (_saveOf(container, block).snapshot as HarmonyChordSnapshot)
                .instrumentState
            as FretboardSnapshot;
    expect(
      {for (final cell in native.selectedCells) (cell.stringIndex, cell.fret)},
      {(4, 3), (3, 2), (2, 0)},
    );
    expect(added, 1);
    expect(find.text('Add to Writer'), findsNothing);
    expect(find.text('Added C · Verse, bar 2'), findsOneWidget);
    expect(find.widgetWithText(SnackBarAction, 'Open Writer'), findsOneWidget);
    await _flush(container);
  });

  testWidgets('the next idea follows the last one, across sections', (
    tester,
  ) async {
    final container = await _newContainer();
    _createProject(container);
    final verse = _addSection(container, bars: 2);
    final chorus = _addSection(container, label: 'Chorus', bars: 2);
    _selectNotes(container);
    await _mount(tester, container);

    await _open(tester);
    await _tap(tester, _bar(verse.id, 1));
    await _tap(tester, _confirm);
    // Nothing is free after bar 2: the bar left behind comes first.
    await _open(tester);
    expect(_action(tester), 'Add to bar 1');
    await _tap(tester, _confirm);
    await _open(tester);
    expect(_bar(chorus.id, 0), findsOneWidget);
    await _tap(tester, _confirm);
    expect(find.text('Added C · Chorus, bar 1'), findsOneWidget);
    expect(_blocks(container, 1).single.startBar, 0);

    // An addition taken back is offered again.
    container.read(songwriterProvider.notifier).undo();
    await tester.pumpAndSettle();
    await _open(tester);
    expect(_bar(chorus.id, 0), findsOneWidget);
    expect(_action(tester), 'Add to bar 1');
    await _flush(container);
  });

  testWidgets('a full song asks for a bar to replace instead of taking one', (
    tester,
  ) async {
    final container = await _newContainer();
    _createProject(container);
    final section = _addSection(container, bars: 1);
    _addF(container, section);
    _selectNotes(container);
    await _mount(tester, container);

    await _open(tester);
    expect(_action(tester), 'Choose a bar');
    expect(_canConfirm(tester), isFalse);
    expect(
      find.textContaining('Every bar of this track is taken.'),
      findsOneWidget,
    );
    await _tap(tester, _bar(section.id, 0));
    expect(_action(tester), 'Replace bar 1');
    expect(_canConfirm(tester), isTrue);
    await _flush(container);
  });

  testWidgets('slash chords stay canonical whatever spelling names them', (
    tester,
  ) async {
    final container = await _newContainer();
    _createProject(container);
    _addSection(container);
    final settings = container.read(settingsProvider.notifier);
    _selectNotes(
      container,
      const ['A#', 'D#', 'F#'],
      const [(4, 1), (3, 1), (1, 7)],
    );
    await _mount(
      tester,
      container,
      chords: const [
        ChordDetectionResult(root: 'D#', quality: 'm', bass: 'A#'),
      ],
    );

    for (final (spelling, label) in const [
      (NoteSpelling.flats, 'Ebm/Bb'),
      (NoteSpelling.sharps, 'D#m/A#'),
    ]) {
      await settings.setNoteSpelling(spelling);
      await tester.pumpAndSettle();
      await _open(tester);
      expect(find.text(label), findsWidgets);
      await tester.enterText(_nameField, 'D# idea');
      await tester.pumpAndSettle();
      await _tap(tester, _confirm);
      expect(find.textContaining('Added $label'), findsOneWidget);
    }

    final blocks = _blocks(container);
    expect(blocks.map((block) => block.startBar), [0, 1]);
    for (final block in blocks) {
      expect(block.chordSymbol, 'D#m/A#');
      expect(block.chordRootPc, 3);
      expect(block.chordQuality, 'm');
      expect(block.chordNotes.toSet(), {'D#', 'F#', 'A#'});
      final save = _saveOf(container, block);
      expect(save.name, 'D# idea');
      expect(
        (save.snapshot as HarmonyChordSnapshot).writerBlock.chordSymbol,
        'D#m/A#',
      );
    }
    await _flush(container);
  });

  testWidgets('Exact notes keeps the chosen name and the native shape', (
    tester,
  ) async {
    final container = await _newContainer();
    _createProject(container);
    final writer = container.read(songwriterProvider.notifier);
    final section = _addSection(container);
    final pianoLaneId = writer.addLane(
      sectionId: section.id,
      kind: SongLaneKind.harmony,
      harmonyInstrument: HarmonyLaneInstrument.piano,
    );
    _selectNotes(container);
    await _mount(tester, container);

    await _open(tester);
    // The only track offered is the one of this instrument.
    expect(find.byKey(const Key('writerHandoffTrack')), findsNothing);
    await _tap(tester, find.text('Exact notes'));
    expect(
      tester.widget<TextField>(_nameField).controller!.text,
      'Fretboard harmony',
    );
    await tester.enterText(_nameField, 'Fretboard C');
    await tester.pumpAndSettle();
    await _tap(tester, _confirm);
    expect(find.text('Added Fretboard C · Verse, bar 1'), findsOneWidget);

    final lanes = container.read(songwriterProvider).sections.single.lanes;
    expect(lanes.singleWhere((lane) => lane.id == pianoLaneId).blocks, isEmpty);
    final block = _blocks(container).single;
    expect(block.startBar, 0);
    expect(block.chordSymbol, 'Fretboard C');
    expect(block.chordRootPc, isNull);
    expect(block.chordQuality, isNull);
    final save = _saveOf(container, block);
    expect(save.name, 'Fretboard C');
    final harmony = save.snapshot as HarmonyChordSnapshot;
    expect(harmony.writerBlock.chordSymbol, 'Fretboard C');
    expect(harmony.writerBlock.chordRootPc, isNull);
    final native = harmony.instrumentState as FretboardSnapshot;
    expect(native.inputMode, FretboardInputMode.chord);
    expect(native.selectedCells, hasLength(3));
    await _flush(container);
  });

  testWidgets('a recognized chord replaces another with its own shape', (
    tester,
  ) async {
    final container = await _newContainer();
    _createProject(container);
    final section = _addSection(container, bars: 1);
    _addF(container, section);
    _selectNotes(container);
    await _mount(tester, container);

    await _open(tester);
    await _tap(tester, _bar(section.id, 0));
    await _tap(tester, _confirm);

    final harmony =
        _saveOf(container, _blocks(container).single).snapshot
            as HarmonyChordSnapshot;
    expect(harmony.writerBlock.chordSymbol, 'C');
    expect(
      {
        for (final cell
            in (harmony.instrumentState as FretboardSnapshot).selectedCells)
          (cell.stringIndex, cell.fret),
      },
      {(4, 3), (3, 2), (2, 0)},
    );
    await _flush(container);
  });

  testWidgets('a recognized piano chord keeps its keys', (tester) async {
    final container = await _newContainer();
    _createProject(container, instrument: HarmonyLaneInstrument.piano);
    _addSection(container);
    container.read(pianoProvider.notifier).loadExactMidis(const [52, 55, 72]);
    await _mount(tester, container, binding: pianoBinding);

    await _open(tester);
    await _tap(tester, _confirm);

    final harmony =
        _saveOf(container, _blocks(container).single).snapshot
            as HarmonyChordSnapshot;
    expect(harmony.writerBlock.chordRootPc, 0);
    expect(
      (harmony.instrumentState as PianoSnapshot).selectedKeys.map(
        (key) => key.midiNote,
      ),
      unorderedEquals([52, 55, 72]),
    );
    await _flush(container);
  });

  testWidgets('Piano notes go to the piano track with their keys', (
    tester,
  ) async {
    final container = await _newContainer();
    _createProject(container);
    final section = _addSection(container);
    container
        .read(songwriterProvider.notifier)
        .addHarmonyLane(
          sectionId: section.id,
          harmonyInstrument: HarmonyLaneInstrument.piano,
        );
    container.read(pianoProvider.notifier).loadExactMidis(const [60, 64, 67]);
    await _mount(tester, container, binding: pianoBinding);

    await _open(tester);
    await _tap(tester, find.text('Exact notes'));
    await tester.enterText(_nameField, 'Piano cluster');
    await tester.pumpAndSettle();
    await _tap(tester, _confirm);

    final lane = container
        .read(songwriterProvider)
        .sections
        .single
        .lanes
        .singleWhere(
          (lane) => lane.harmonyInstrument == HarmonyLaneInstrument.piano,
        );
    final block = lane.blocks.single;
    expect(block.chordSymbol, 'Piano cluster');
    expect(block.chordRootPc, isNull);
    final harmony = _saveOf(container, block).snapshot as HarmonyChordSnapshot;
    expect(harmony.harmonyInstrument, HarmonyLaneInstrument.piano);
    expect(harmony.writerBlock.chordNotes.toSet(), {'C', 'E', 'G'});
    expect(
      (harmony.instrumentState as PianoSnapshot).selectedKeys,
      hasLength(3),
    );
    await _flush(container);
  });

  testWidgets('a missing track is announced, then made', (tester) async {
    final container = await _newContainer();
    _createProject(container);
    _addSection(container);
    container.read(pianoProvider.notifier).loadExactMidis(const [60, 64, 67]);
    await _mount(tester, container, binding: pianoBinding);

    await _open(tester);
    expect(find.text('New Chords track'), findsOneWidget);
    await _tap(tester, _confirm);
    final lanes = container.read(songwriterProvider).sections.single.lanes;
    expect(lanes, hasLength(2));
    expect(lanes.last.harmonyInstrument, HarmonyLaneInstrument.piano);
    expect(lanes.last.blocks.single.chordSymbol, 'C');

    // The track it made is the one used next.
    await _open(tester);
    expect(find.text('New Chords track'), findsNothing);
    expect(_action(tester), 'Add to bar 2');
    await _flush(container);
  });

  testWidgets('rejected Piano Harmony Save explains its eligibility issue', (
    tester,
  ) async {
    final container = await _newContainer();
    final projectId = _createProject(container);
    final saveId = container
        .read(saveSystemProvider.notifier)
        .saveSnapshot(
          'Mismatched Piano Harmony',
          projectId,
          HarmonyChordSnapshot(
            harmonyInstrument: HarmonyLaneInstrument.piano,
            writerBlock: const WriterBlockSnapshot(
              laneKind: SongLaneKind.harmony,
              chordSymbol: 'C',
              chordQuality: '',
              chordRootPc: 0,
              chordNotes: ['C', 'E', 'G'],
            ),
            instrumentState: PianoSnapshot(
              currentRange: PianoRangeName.key88,
              selectedKeys: const [
                PianoCoordinate(keyIndex: 39, midiNote: 60, noteName: 'C'),
                PianoCoordinate(keyIndex: 41, midiNote: 62, noteName: 'D'),
                PianoCoordinate(keyIndex: 44, midiNote: 65, noteName: 'F'),
              ],
              selectedNotes: const ['C', 'D', 'F'],
              viewMode: PianoViewMode.exact,
            ),
          ),
        );
    await _mount(
      tester,
      container,
      binding: pianoBinding,
      reuseSave: container
          .read(saveSystemProvider)
          .saves
          .singleWhere((save) => save.id == saveId),
    );

    await _open(tester);
    expect(
      find.text(
        'A saved piano chord needs valid keys that match its notes to enter '
        'Writer.',
      ),
      findsOneWidget,
    );
    expect(find.text('Add to Writer'), findsNothing);
    await _flush(container);
  });

  testWidgets('without a project one is chosen inside the sheet', (
    tester,
  ) async {
    final container = await _newContainer();
    final projectId = _createProject(container, name: 'Night song');
    container.read(saveSystemProvider.notifier).selectProject(null);
    _selectNotes(container);
    await _mount(tester, container);

    await _open(tester);
    expect(_canConfirm(tester), isFalse);
    expect(_bar(null, 0), findsNothing);
    await _tap(tester, find.byKey(const Key('writerHandoffChooseProject')));
    await _tap(tester, find.text('Night song'));
    expect(container.read(saveSystemProvider).selectedProjectId, projectId);

    // A project with no sections starts with a new one.
    expect(find.text('New 8-bar section'), findsOneWidget);
    expect(_bar(null, 7), findsOneWidget);
    expect(container.read(songwriterProvider).sections, isEmpty);
    await tester.enterText(_nameField, 'Verse entry');
    await tester.pumpAndSettle();
    await _tap(tester, _confirm);

    final section = container.read(songwriterProvider).sections.single;
    expect(section.lengthBars, 8);
    final block = section.lanes.single.blocks.single;
    expect((block.startBar, block.chordSymbol), (0, 'C'));
    expect(_saveOf(container, block).name, 'Verse entry');
    await _flush(container);
  });

  testWidgets('a song without a project is not replaced by the choice', (
    tester,
  ) async {
    final container = await _newContainer();
    _addSection(container, label: 'Existing');
    final before = container.read(songwriterProvider);
    _selectNotes(container);
    await _mount(tester, container);

    await _open(tester);
    await _tap(tester, find.byKey(const Key('writerHandoffChooseProject')));
    // Keeping the song comes before opening a project over it.
    expect(find.byKey(const Key('writerGateKeepSong')), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(container.read(saveSystemProvider).selectedProjectId, isNull);
    expect(identical(container.read(songwriterProvider), before), isTrue);
    expect(_canConfirm(tester), isFalse);
    await _flush(container);
  });

  testWidgets('closing the sheet leaves no section, block or save', (
    tester,
  ) async {
    final container = await _newContainer();
    _createProject(container);
    _selectNotes(container);
    await _mount(tester, container);

    await _open(tester);
    await _tap(tester, _bar(null, 3));
    await tester.enterText(_nameField, 'Never placed');
    await tester.pumpAndSettle();
    await _tap(tester, find.bySemanticsLabel('Close').last);

    expect(find.text('Add to Writer'), findsNothing);
    expect(container.read(songwriterProvider).sections, isEmpty);
    expect(container.read(saveSystemProvider).writerLinks, isEmpty);
    expect(container.read(saveSystemProvider).saves, isEmpty);
    await _flush(container);
  });

  testWidgets('a section can be added beside the ones there are', (
    tester,
  ) async {
    final container = await _newContainer();
    _createProject(container);
    _addSection(container);
    _selectNotes(container);
    await _mount(tester, container);

    await _open(tester);
    await _tap(tester, find.byKey(const Key('writerHandoffSection')));
    await _tap(tester, _choice('New 8-bar section'));
    await _tap(tester, _bar(null, 2));
    await _tap(tester, _confirm);

    final sections = container.read(songwriterProvider).sections;
    expect(sections, hasLength(2));
    expect(sections.first.lanes.single.blocks, isEmpty);
    expect(sections.last.lengthBars, 8);
    expect(sections.last.lanes.single.blocks.single.startBar, 2);
    await _flush(container);
  });

  testWidgets('a saved chord goes to the chosen track without a second save', (
    tester,
  ) async {
    final container = await _newContainer();
    final projectId = _createProject(container);
    final writer = container.read(songwriterProvider.notifier);
    final section = _addSection(container);
    expect(
      writer
          .addHarmonyChord(
            sectionId: section.id,
            laneId: section.lanes.single.id,
            block: makeHarmonyBlock(
              startBar: 0,
              spanBars: 1,
              chordSymbol: 'C',
              chordQuality: '',
              chordRootPc: 0,
              chordNotes: const ['C', 'E', 'G'],
            ),
            saveName: 'C major',
          )
          .success,
      isTrue,
    );
    final source = _saveOf(container, _blocks(container).single);
    expect(source.folderId, isNot(projectId));
    final laneId = writer.addLane(
      sectionId: section.id,
      kind: SongLaneKind.harmony,
      label: 'Second guitar',
      harmonyInstrument: HarmonyLaneInstrument.fretboard,
    );
    await _mount(tester, container, reuseSave: source);

    await _open(tester);
    expect(_nameField, findsNothing);
    await _tap(tester, find.byKey(const Key('writerHandoffTrack')));
    await _tap(tester, _choice('Second guitar'));
    await _tap(tester, _bar(section.id, 1));
    await _tap(tester, _confirm);

    final placed = container
        .read(songwriterProvider)
        .sections
        .single
        .lanes
        .singleWhere((lane) => lane.id == laneId)
        .blocks
        .single;
    expect(placed.startBar, 1);
    expect(placed.saveId, source.id);
    expect(container.read(saveSystemProvider).saves, hasLength(1));
    await _flush(container);
  });

  testWidgets('a taken bar is announced and replaced only on its own button', (
    tester,
  ) async {
    final container = await _newContainer();
    _createProject(container);
    final section = _addSection(container);
    _addF(container, section);
    final before = container.read(songwriterProvider);
    _selectNotes(container);
    await _mount(tester, container);

    await _open(tester);
    final semantics = tester.ensureSemantics();
    expect(
      find.bySemanticsLabel('Verse, bar 1, Occupied by F'),
      findsOneWidget,
    );
    expect(find.bySemanticsLabel('Verse, bar 2, Available'), findsOneWidget);
    semantics.dispose();
    await _tap(tester, _bar(section.id, 0));
    expect(_action(tester), 'Replace bar 1');
    expect(find.text('Replaces F.'), findsOneWidget);
    expect(identical(container.read(songwriterProvider), before), isTrue);

    // Another bar takes the replacement back.
    await _tap(tester, _bar(section.id, 2));
    expect(_action(tester), 'Add to bar 3');
    expect(_note, findsNothing);

    await _tap(tester, _bar(section.id, 0));
    await _tap(tester, _confirm);
    final block = _blocks(container).single;
    expect(block.id, before.sections.single.lanes.first.blocks.single.id);
    expect(block.chordSymbol, 'C');
    expect(block.chordNotes, ['C', 'E', 'G']);
    expect(find.text('C replaced F · Verse, bar 1'), findsOneWidget);
    await _flush(container);
  });

  testWidgets('replacing one bar of a longer block names all its bars', (
    tester,
  ) async {
    final container = await _newContainer();
    _createProject(container);
    final section = _addSection(container);
    _addF(container, section, bar: 1, span: 2);
    _selectNotes(container);
    await _mount(tester, container);

    await _open(tester);
    await _tap(tester, _bar(section.id, 2));
    expect(_action(tester), 'Replace bars 2–3');
    await _tap(tester, _confirm);
    final block = _blocks(container).single;
    expect((block.startBar, block.spanBars), (1, 2));
    expect(block.chordSymbol, 'C');
    await _flush(container);
  });

  testWidgets('Exact notes replace an exact chord once', (tester) async {
    final container = await _newContainer();
    final projectId = _createProject(
      container,
      instrument: HarmonyLaneInstrument.piano,
    );
    final writer = container.read(songwriterProvider.notifier);
    await writer.reconcileCurrentProject();
    final section = _addSection(container);
    expect(
      writer.insertInstrumentSelectionAtBar(
        sectionId: section.id,
        laneId: section.lanes.single.id,
        startBar: 0,
        snapshot: PianoSnapshot(
          currentRange: PianoRangeName.key88,
          selectedKeys: const [
            PianoCoordinate(keyIndex: 42, midiNote: 63, noteName: 'D#'),
          ],
          selectedNotes: const ['D#'],
          viewMode: PianoViewMode.exact,
        ),
        asExactHarmony: true,
        chordSymbol: 'D sharp four',
        saveName: 'D sharp four',
        harmonyInstrument: HarmonyLaneInstrument.piano,
        expectedProjectId: projectId,
      ),
      isTrue,
    );
    await writer.reconcileCurrentProject();
    final original = _blocks(container).single;
    container.read(pianoProvider.notifier).loadExactMidis(const [62]);
    var added = 0;
    await _mount(
      tester,
      container,
      binding: pianoBinding,
      onAdded: () => added++,
    );

    await _open(tester);
    await _tap(tester, find.text('Exact notes'));
    await tester.enterText(_nameField, 'D4 exact');
    await tester.pumpAndSettle();
    await _tap(tester, _bar(section.id, 0));
    await _tap(tester, _confirm);

    final replaced = _blocks(container).single;
    expect(replaced.id, original.id);
    expect(replaced.chordSymbol, 'D4 exact');
    expect(replaced.chordRootPc, isNull);
    expect(replaced.chordNotes, ['D']);
    final native = (replaced.embedded as HarmonyChordSnapshot).instrumentState;
    expect((native as PianoSnapshot).selectedKeys.single.midiNote, 62);
    expect(added, 1);
    await _flush(container);
  });

  testWidgets('every copy of a repeated chord changes, and the sheet says so', (
    tester,
  ) async {
    final container = await _newContainer();
    _createProject(container);
    final section = _addSection(container, bars: 6);
    _addF(container, section);
    final writer = container.read(songwriterProvider.notifier);
    final source = _blocks(container).single;
    writer.setLaneRepeat(
      sectionId: section.id,
      laneId: section.lanes.first.id,
      repeat: 3,
    );
    _selectNotes(container);
    await _mount(tester, container);

    await _open(tester);
    expect(_action(tester), 'Add to bar 4');
    await _tap(tester, _bar(section.id, 2));
    expect(find.textContaining('every copy changes'), findsOneWidget);
    await _tap(tester, _confirm);

    final updated = container.read(songwriterProvider).sections.single;
    final lane = updated.lanes.first;
    expect(lane.blocks.single.id, source.id);
    expect(lane.blocks.single.startBar, 0);
    expect(lane.repeat, 3);
    expect(
      tileLaneBlocks(
        lane,
        sectionLengthBars: updated.lengthBars,
      ).map((block) => (block.startBar, block.chordSymbol)),
      [(0, 'C'), (1, 'C'), (2, 'C')],
    );
    await _flush(container);
  });

  testWidgets('a split bar says why the selection cannot replace it', (
    tester,
  ) async {
    final container = await _newContainer();
    _createProject(container);
    final section = _addSection(container);
    _addF(container, section);
    final writer = container.read(songwriterProvider.notifier);
    expect(
      writer.splitHarmonyBar(
        sectionId: section.id,
        laneId: section.lanes.first.id,
        blockId: _blocks(container).single.id,
        beats: const [2, 2],
      ),
      isTrue,
    );
    _selectNotes(container);
    await _mount(tester, container);

    await _open(tester);
    await _tap(tester, _bar(section.id, 0));
    expect(_canConfirm(tester), isFalse);
    expect(find.textContaining('Use Merge bar in Writer'), findsOneWidget);
    await _tap(tester, _bar(section.id, 1));
    expect(_canConfirm(tester), isTrue);
    await _flush(container);
  });

  testWidgets('a bar read from a file plays the new chord once replaced', (
    tester,
  ) async {
    final container = await _newContainer();
    _createProject(container);
    final section = _addSection(container);
    final ticks = container.read(songwriterProvider).config.beatsPerBar * 480;
    container
        .read(songwriterProvider.notifier)
        .addHarmonyBlock(
          sectionId: section.id,
          laneId: section.lanes.first.id,
          block:
              makeHarmonyBlock(
                startBar: 0,
                spanBars: 1,
                chordSymbol: 'F',
                chordQuality: '',
                chordRootPc: 5,
                chordNotes: const ['F', 'A', 'C'],
              ).copyWith(
                chordSegments: [
                  ChordSegment(
                    id: 'lone',
                    startTick: 0,
                    spanTicks: ticks,
                    chordSymbol: 'F',
                    chordQuality: '',
                    chordRootPc: 5,
                    chordNotes: const ['F', 'A', 'C'],
                  ),
                ],
              ),
        );
    expect(_blocks(container).single.chordSegments, hasLength(1));
    _selectNotes(container);
    await _mount(tester, container);

    await _open(tester);
    await _tap(tester, _bar(section.id, 0));
    await _tap(tester, _confirm);
    expect(_blocks(container).single.chordSymbol, 'C');
    expect(_blocks(container).single.chordNotes, ['C', 'E', 'G']);
    expect(_blocks(container).single.chordSegments, isEmpty);
    expect(_saveOf(container, _blocks(container).single).name, 'C');

    // One step takes it all back.
    container.read(songwriterProvider.notifier).undo();
    expect(_blocks(container).single.chordSymbol, 'F');
    expect(_blocks(container).single.chordSegments, hasLength(1));
    await _flush(container);
  });

  testWidgets('a block removed under the sheet leaves its bar free', (
    tester,
  ) async {
    final container = await _newContainer();
    _createProject(container);
    final section = _addSection(container);
    _addF(container, section);
    _selectNotes(container);
    await _mount(tester, container);

    await _open(tester);
    await _tap(tester, _bar(section.id, 0));
    container
        .read(songwriterProvider.notifier)
        .removeBlock(
          sectionId: section.id,
          laneId: section.lanes.first.id,
          blockId: _blocks(container).single.id,
        );
    await tester.pumpAndSettle();
    expect(_action(tester), 'Add to bar 1');
    await _tap(tester, _confirm);
    expect(_blocks(container).single.chordSymbol, 'C');
    await _flush(container);
  });

  testWidgets('a selection changed under the sheet adds nothing', (
    tester,
  ) async {
    final container = await _newContainer();
    _createProject(container);
    _addSection(container);
    _selectNotes(container);
    var added = 0;
    await _mount(tester, container, onAdded: () => added++);

    await _open(tester);
    container.read(fretboardProvider.notifier).toggleCell(2, 0, 'G');
    await tester.pumpAndSettle();
    await _tap(tester, _confirm);
    expect(
      find.text('The instrument selection changed. Start the transfer again.'),
      findsOneWidget,
    );
    expect(_blocks(container), isEmpty);
    expect(container.read(saveSystemProvider).saves, isEmpty);
    expect(added, 0);
    await _flush(container);
  });

  testWidgets('another project becoming active stops the transfer', (
    tester,
  ) async {
    final container = await _newContainer();
    _createProject(container, name: 'First');
    _addSection(container, label: 'First section');
    _selectNotes(container);
    await _mount(tester, container);

    await _open(tester);
    _createProject(container, name: 'Second');
    _addSection(container, label: 'Second section');
    await tester.pumpAndSettle();
    expect(find.textContaining('The active project changed'), findsOneWidget);
    expect(_canConfirm(tester), isFalse);
    expect(_blocks(container), isEmpty);
    await _flush(container);
  });

  testWidgets('an empty name keeps the idea in the sheet', (tester) async {
    final container = await _newContainer();
    _createProject(container);
    _addSection(container);
    _selectNotes(container);
    await _mount(tester, container);

    await _open(tester);
    await tester.enterText(_nameField, '  ');
    await tester.pumpAndSettle();
    expect(find.text('Give it a name.'), findsOneWidget);
    expect(_canConfirm(tester), isFalse);
    await _flush(container);
  });

  testWidgets('a typed name survives another choice of chord', (tester) async {
    final container = await _newContainer();
    _createProject(container);
    _addSection(container);
    _selectNotes(container);
    await _mount(
      tester,
      container,
      chords: const [
        _chord,
        ChordDetectionResult(root: 'A', quality: 'm7'),
      ],
    );

    await _open(tester);
    String name() => tester.widget<TextField>(_nameField).controller!.text;
    await _tap(tester, find.text('Am7'));
    expect(name(), 'Am7');
    await tester.enterText(_nameField, 'Intro');
    await tester.pumpAndSettle();
    await _tap(tester, find.text('Exact notes'));
    expect(name(), 'Intro');
    await _flush(container);
  });

  for (final (size, scale) in const [
    (Size(390, 844), 1.0),
    (Size(390, 844), 1.5),
    (Size(844, 390), 1.0),
    (Size(844, 390), 1.5),
    (Size(1024, 768), 1.0),
    (Size(1024, 768), 1.5),
    (Size(320, 844), 1.0),
    (Size(320, 844), 1.5),
  ]) {
    testWidgets('the sheet fits $size at text scale $scale', (tester) async {
      await tester.runAsync(loadAppFont);
      useWindow(tester, size);
      final container = await _newContainer(
        scale == 1 ? AppThemeVariant.flowMint : AppThemeVariant.flowLime,
      );
      _createProject(container);
      final section = _addSection(container, label: 'Part 1', bars: 8);
      _addF(container, section, bar: 1, span: 2);
      _selectNotes(container);
      await _mount(
        tester,
        container,
        scale: scale,
        chords: const [
          _chord,
          ChordDetectionResult(root: 'A', quality: 'm7'),
          ChordDetectionResult(root: 'F', quality: 'maj7'),
        ],
      );

      await _open(tester);
      expect(tester.takeException(), isNull);
      for (var bar = 0; bar < 8; bar++) {
        final cell = tester.getSize(
          find
              .ancestor(
                of: _bar(section.id, bar),
                matching: find.byType(SizedBox),
              )
              .first,
        );
        expect(cell.shortestSide, greaterThanOrEqualTo(44), reason: '$bar');
      }
      expect(tester.getSize(_confirm).height, greaterThanOrEqualTo(40));
      expect(tester.getRect(_confirm).bottom, lessThanOrEqualTo(size.height));

      // The keyboard must leave the name reachable.
      tester.view.viewInsets = FakeViewPadding(
        bottom: size.height < 500 ? 200 : 300,
      );
      addTearDown(tester.view.resetViewInsets);
      await tester.pumpAndSettle();
      await tester.ensureVisible(_nameField);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(_nameField.hitTestable(), findsOneWidget);
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();

      await _tap(tester, _bar(section.id, 2));
      expect(_action(tester), 'Replace bars 2–3');
      expect(tester.takeException(), isNull);
      await _flush(container);
    });
  }
}
