import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:muzician/models/project_config.dart';
import 'package:muzician/models/arrangement_content.dart';
import 'package:muzician/models/songwriter.dart';
import 'package:muzician/schema/rules/songwriter_rules.dart'
    show makeHarmonyBlock;
import 'package:muzician/store/save_system_store.dart';
import 'package:muzician/store/songwriter_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('lyric edits undo and redo as one committed text change', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final notifier = container.read(songwriterProvider.notifier);
    notifier.addSection(label: 'Verse', lengthBars: 4);
    final sectionId = container.read(songwriterProvider).sections.single.id;

    notifier.setSectionLyric(
      sectionId: sectionId,
      verseIndex: 0,
      text: 'A line to remember',
    );
    expect(container.read(songwriterProvider).sections.single.lyrics, [
      'A line to remember',
    ]);
    expect(notifier.undo(), isTrue);
    expect(container.read(songwriterProvider).sections.single.lyrics, isEmpty);
    expect(notifier.redo(), isTrue);
    expect(container.read(songwriterProvider).sections.single.lyrics, [
      'A line to remember',
    ]);
  });

  test('a level for the whole song is one step, an equal one is none', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final notifier = container.read(songwriterProvider.notifier);
    for (var i = 0; i < 8; i++) {
      notifier.addSection(label: 'Part $i', lengthBars: 4);
    }
    List<SongLane> chords() => [
      for (final section in container.read(songwriterProvider).sections)
        section.lanes.first,
    ];
    void level(double volume) => notifier.setLaneVolume(
      sectionId: container.read(songwriterProvider).sections[3].id,
      laneId: chords()[3].id,
      volume: volume,
      wholeSong: true,
    );
    final steps = notifier.undoCount;

    level(0.5);
    expect(chords().map((lane) => lane.volume).toSet(), {0.5});
    expect(notifier.undoCount, steps + 1);
    level(0.5);
    expect(notifier.undoCount, steps + 1);
    expect(notifier.undo(), isTrue);
    expect(chords().map((lane) => lane.volume).toSet(), {1.0});
    expect(notifier.redo(), isTrue);
    expect(chords().map((lane) => lane.volume).toSet(), {0.5});
  });

  test('melody-note and strum-event edits undo and redo', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final notifier = container.read(songwriterProvider.notifier);

    final melodyId = notifier.addMelodyPattern(name: 'Lead', lengthTicks: 16);
    final melody = container.read(songwriterProvider).melodyPatterns.single;
    notifier.updateMelodyPattern(
      melody.copyWith(
        notes: const [
          NotePatternNote(
            id: 'melody-note',
            midiNote: 67,
            startTick: 4,
            durationTicks: 3,
          ),
        ],
      ),
    );

    expect(
      container
          .read(songwriterProvider)
          .melodyPatterns
          .singleWhere((pattern) => pattern.id == melodyId)
          .notes,
      hasLength(1),
    );
    expect(notifier.undo(), isTrue);
    expect(
      container
          .read(songwriterProvider)
          .melodyPatterns
          .singleWhere((pattern) => pattern.id == melodyId)
          .notes,
      isEmpty,
    );
    expect(notifier.redo(), isTrue);
    expect(
      container
          .read(songwriterProvider)
          .melodyPatterns
          .singleWhere((pattern) => pattern.id == melodyId)
          .notes
          .single
          .midiNote,
      67,
    );

    final strumId = notifier.addGuitarStrumPattern(
      name: 'Downstroke',
      lengthTicks: 16,
    );
    final strum = container.read(songwriterProvider).guitarStrumPatterns.single;
    notifier.updateGuitarStrumPattern(
      strum.copyWith(
        events: const [
          GuitarStrumEvent(tick: 0, direction: GuitarStrumDirection.down),
        ],
      ),
    );

    expect(
      container
          .read(songwriterProvider)
          .guitarStrumPatterns
          .singleWhere((pattern) => pattern.id == strumId)
          .events,
      hasLength(1),
    );
    expect(notifier.undo(), isTrue);
    expect(
      container
          .read(songwriterProvider)
          .guitarStrumPatterns
          .singleWhere((pattern) => pattern.id == strumId)
          .events,
      equals(strum.events),
    );
    expect(notifier.redo(), isTrue);
    expect(
      container
          .read(songwriterProvider)
          .guitarStrumPatterns
          .singleWhere((pattern) => pattern.id == strumId)
          .events
          .single
          .direction,
      GuitarStrumDirection.down,
    );
  });

  test('Undo and Redo keep the current tempo, key and name', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final notifier = container.read(songwriterProvider.notifier);
    notifier.addSection(label: 'Verse', lengthBars: 4);
    final section = container.read(songwriterProvider).sections.single;
    notifier.addHarmonyBlock(
      sectionId: section.id,
      laneId: section.lanes.single.id,
      block: makeHarmonyBlock(
        startBar: 0,
        spanBars: 1,
        chordSymbol: 'C',
        chordQuality: '',
        chordRootPc: 0,
        chordNotes: const ['C', 'E', 'G'],
        romanNumeral: 'I',
      ),
    );
    notifier.renameSection(section.id, 'Chorus');
    final steps = notifier.undoCount;

    notifier.setTempo(159);
    notifier.setKey(7, 'major');
    notifier.setProjectName('Song B');
    expect(notifier.undoCount, steps, reason: 'properties are not undo steps');

    void expectProperties() {
      final project = container.read(songwriterProvider);
      expect(project.config.tempo, 159);
      expect(project.config.keyRoot, 7);
      expect(project.name, 'Song B');
      expect(
        project.sections.single.lanes.single.blocks.single.romanNumeral,
        'IV',
        reason: 'numerals follow the current key',
      );
    }

    expect(notifier.undo(), isTrue);
    expect(container.read(songwriterProvider).sections.single.label, 'Verse');
    expectProperties();
    // Changing a property after Undo does not drop Redo.
    notifier.setTempo(90);
    notifier.setTempo(159);
    expect(notifier.redo(), isTrue);
    expect(container.read(songwriterProvider).sections.single.label, 'Chorus');
    expectProperties();
  });

  test('a meter change clears Writer history, an equal one does not', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final notifier = container.read(songwriterProvider.notifier);
    notifier.addSection(label: 'Verse', lengthBars: 4);

    notifier.setMeter(beatsPerBar: 4, beatUnit: 4);
    expect(notifier.canUndo, isTrue);
    notifier.setMeter(beatsPerBar: 3, beatUnit: 4);
    expect(notifier.canUndo, isFalse);
    expect(container.read(songwriterProvider).config.beatsPerBar, 3);
  });

  test('first edit after project selection remains undoable', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final notifier = container.read(songwriterProvider.notifier);
    final saveSystem = container.read(saveSystemProvider.notifier);
    final projectId = saveSystem.createProject(
      'Selected project',
      const ProjectConfig(),
    )!;

    saveSystem.selectProject(projectId);
    notifier.addSection(label: 'Verse', lengthBars: 4);

    expect(notifier.canUndo, isTrue);
  });

  test('project switch, New, and named load clear Writer history', () async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final notifier = container.read(songwriterProvider.notifier);
    final saveSystem = container.read(saveSystemProvider.notifier);
    final firstProjectId = saveSystem.createProject(
      'First',
      const ProjectConfig(),
    )!;
    final secondProjectId = saveSystem.createProject(
      'Second',
      const ProjectConfig(),
    )!;

    saveSystem.selectProject(firstProjectId);
    notifier.addSection(label: 'Verse', lengthBars: 4);
    expect(notifier.canUndo, isTrue);

    saveSystem.selectProject(secondProjectId);
    expect(notifier.canUndo, isFalse);
    expect(notifier.canRedo, isFalse);

    notifier.addSection(label: 'Chorus', lengthBars: 4);
    await notifier.newProject();
    expect(notifier.canUndo, isFalse);
    expect(container.read(songwriterProvider).sections, isEmpty);

    notifier.addSection(label: 'Bridge', lengthBars: 4);
    notifier.loadProject(
      const SongwriterProjectSnapshot(
        name: 'Named snapshot',
        config: SongwriterConfig(
          tempo: 96,
          beatsPerBar: 3,
          beatUnit: 4,
          keyRoot: null,
          keyScaleName: 'major',
        ),
      ),
    );
    expect(notifier.canUndo, isFalse);
    expect(
      container.read(songwriterProvider).name,
      'Second',
      reason: 'the project keeps its own name',
    );
  });
}
