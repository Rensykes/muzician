import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:muzician/main.dart';
import 'package:muzician/models/app_theme_variant.dart';
import 'package:muzician/models/arrangement_content.dart';
import 'package:muzician/models/piano_roll.dart';
import 'package:muzician/models/project_config.dart';
import 'package:muzician/models/save_system.dart';
import 'package:muzician/models/songwriter.dart';
import 'package:muzician/schema/rules/pattern_bridge_rules.dart';
import 'package:muzician/store/piano_roll_store.dart';
import 'package:muzician/store/save_system_store.dart';
import 'package:muzician/store/settings_store.dart';
import 'package:muzician/store/songwriter_sessions_store.dart';
import 'package:muzician/store/songwriter_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/studio_host.dart';

Finder _byKey(String name) => find.byKey(Key(name));
final _button = _byKey('addRollToWriter');
final _confirm = _byKey('confirmWriterImportName');
final _note = _byKey('writerHandoffNote');
final _track = _byKey('writerHandoffTrack');

/// The app in a Studio theme on the Roll, with a project open unless
/// [project] is null.
Future<ProviderContainer> _openRoll(
  WidgetTester tester, {
  ProjectConfig? project = const ProjectConfig(),
  Size size = const Size(390, 844),
  double scale = 1,
  AppThemeVariant variant = AppThemeVariant.flowMint,
}) async {
  SharedPreferences.setMockInitialValues({});
  await tester.runAsync(loadAppFont);
  useWindow(tester, size);
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  final container = ProviderContainer();
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(container: container, child: const MuzicianApp()),
  );
  await tester.pumpAndSettle();
  await container.read(settingsProvider.notifier).setThemeVariant(variant);
  if (project != null) _createProject(container, project);
  await tester.pumpAndSettle();
  await _tap(tester, _byKey('nav_Roll'));
  return container;
}

void _createProject(
  ProviderContainer container,
  ProjectConfig config, {
  String name = 'Night song',
}) {
  final saves = container.read(saveSystemProvider.notifier);
  saves.selectProject(saves.createProject(name, config));
}

SongSection _addSection(
  ProviderContainer container, {
  String label = 'Part 1',
  int bars = 8,
}) {
  container
      .read(songwriterProvider.notifier)
      .addSection(label: label, lengthBars: bars);
  return container.read(songwriterProvider).sections.last;
}

/// Adds a Notes track holding [blocks], each `(start, bars)`.
String _addNotes(
  ProviderContainer container,
  SongSection section,
  List<(int, int)> blocks, {
  MelodyLaneSound sound = MelodyLaneSound.piano,
  String label = 'Vocals',
  int repeat = 1,
}) {
  final writer = container.read(songwriterProvider.notifier);
  final laneId = writer.addLane(
    sectionId: section.id,
    kind: SongLaneKind.melody,
    label: label,
  );
  writer.setMelodyLaneSound(
    sectionId: section.id,
    laneId: laneId,
    sound: sound,
  );
  for (final (start, span) in blocks) {
    final patternId = writer.addMelodyPattern(name: 'Take ${start + 1}');
    writer
      ..updateMelodyPattern(
        NotePattern(
          id: patternId,
          name: 'Take ${start + 1}',
          lengthTicks: span * 16,
          notes: [
            NotePatternNote(
              id: 'n',
              midiNote: 60,
              startTick: 0,
              durationTicks: span * 16,
            ),
          ],
          pitchRangeStart: 48,
          pitchRangeEnd: 84,
          snapTicks: 1,
          highlightedNotes: const [],
        ),
      )
      ..addMelodyBlock(
        sectionId: section.id,
        laneId: laneId,
        patternId: patternId,
        startBar: start,
        spanBars: span,
      );
  }
  if (repeat > 1) {
    writer.setLaneRepeat(sectionId: section.id, laneId: laneId, repeat: repeat);
  }
  return laneId;
}

/// Writes a phrase of [bars] bars on the Roll, its last note ending mid-bar.
Future<void> _play(
  WidgetTester tester,
  ProviderContainer container, {
  int bars = 1,
}) async {
  final roll = container.read(pianoRollProvider.notifier);
  if (bars > container.read(pianoRollProvider).config.totalMeasures) {
    roll.setTotalMeasures(bars);
  }
  final measure = container
      .read(pianoRollProvider)
      .config
      .timeSignature
      .beatsPerMeasure;
  final ticks =
      measure *
      container.read(pianoRollProvider).config.timeSignature.ticksPerBeat;
  roll
    ..addNote(60, 0, 3)
    ..addNote(67, (bars - 1) * ticks + 5, 4);
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Finder _bar(String? sectionId, int bar) =>
    _byKey('writerHandoffBar_${sectionId ?? 'new'}_$bar');

Finder _choice(String label) =>
    find.widgetWithText(CheckedPopupMenuItem<String>, label);

String _action(WidgetTester tester) => tester
    .widget<Text>(find.descendant(of: _confirm, matching: find.byType(Text)))
    .data!;

String _said(WidgetTester tester) => tester.widget<Text>(_note).data!;

bool _on(WidgetTester tester, Finder button) =>
    tester.widget<ButtonStyleButton>(button).onPressed != null;

SongwriterProjectSnapshot _song(ProviderContainer container) =>
    container.read(songwriterProvider);

List<SongLane> _notesTracks(ProviderContainer container, [int section = 0]) => [
  for (final lane in _song(container).sections[section].lanes)
    if (lane.kind == SongLaneKind.melody) lane,
];

NotePattern _pattern(ProviderContainer container, SongBlock block) =>
    _song(container).melodyPatterns
        .singleWhere((pattern) => pattern.id == block.patternId);

/// Lets the drafts be written before the container goes.
Future<void> _flush(ProviderContainer container) =>
    container.read(songwriterSessionsProvider.notifier).flush();

void main() {
  testWidgets('two taps take the phrase to the first free bars, as played', (
    tester,
  ) async {
    final container = await _openRoll(tester);
    _addSection(container);
    // Micro-timing reaches the Roll with a phrase opened from elsewhere.
    container
        .read(pianoRollProvider.notifier)
        .state = pianoRollStateFromNotePattern(
      const NotePattern(
        id: 'played',
        name: 'Played',
        lengthTicks: 32,
        notes: [
          NotePatternNote(
            id: 'a',
            midiNote: 40,
            startTick: 2,
            durationTicks: 5,
            onsetOffsetMs: -12,
            durationOffsetMs: 7,
          ),
          NotePatternNote(
            id: 'b',
            midiNote: 71,
            startTick: 19,
            durationTicks: 3,
            onsetOffsetMs: 4,
          ),
        ],
        pitchRangeStart: 36,
        pitchRangeEnd: 72,
        snapTicks: 2,
        highlightedNotes: [],
      ),
      tempo: 120,
      timeSignature: const TimeSignature(beatsPerMeasure: 4, beatUnit: 4),
    );
    await tester.pumpAndSettle();
    final roll = container.read(pianoRollProvider);

    await _tap(tester, _button);
    expect(find.text('2 bars · 2 notes'), findsOneWidget);
    expect(find.text('New Notes track'), findsOneWidget);
    expect(_action(tester), 'Add to bars 1–2');
    await _tap(tester, _confirm);

    final lane = _notesTracks(container).single;
    expect(lane.label, isNull);
    expect(lane.melodySound, MelodyLaneSound.piano);
    final block = lane.blocks.single;
    expect((block.startBar, block.spanBars), (0, 2));
    final pattern = _pattern(container, block);
    expect(pattern.name, 'Roll phrase');
    expect(pattern.lengthTicks, 32);
    expect(
      [
        for (final note in pattern.notes)
          (
            note.midiNote,
            note.startTick,
            note.durationTicks,
            note.onsetOffsetMs,
            note.durationOffsetMs,
          ),
      ],
      [(40, 2, 5, -12, 7), (71, 19, 3, 4, 0)],
    );
    expect(
      container
          .read(saveSystemProvider)
          .saves
          .singleWhere((save) => save.id == block.saveId)
          .name,
      'Roll phrase',
    );

    // The Roll is as it was, and still on screen.
    expect(container.read(pianoRollProvider), same(roll));
    expect(_button, findsOneWidget);
    expect(find.text('Added Roll phrase · Part 1, bars 1–2'), findsOneWidget);
    await _tap(tester, find.widgetWithText(SnackBarAction, 'Open Writer'));
    expect(
      tester.widget<IndexedStack>(find.byType(IndexedStack).first).index,
      3,
    );
    await _flush(container);
  });

  testWidgets('phrases follow one another on the same track', (tester) async {
    final container = await _openRoll(tester);
    final section = _addSection(container);
    await _play(tester, container, bars: 3);

    for (final bars in ['1–3', '4–6']) {
      await _tap(tester, _button);
      expect(_action(tester), 'Add to bars $bars');
      await _tap(tester, _confirm);
    }
    // Two bars are left: too few, so the next one starts a track of its own.
    await _tap(tester, _button);
    expect(find.text('New Notes track'), findsOneWidget);
    expect(_action(tester), 'Add to bars 1–3');
    await _tap(tester, _bar(section.id, 5));
    expect(_action(tester), 'Add to bars 6–8');
    await _tap(tester, _confirm);

    final tracks = _notesTracks(container);
    expect(
      [
        for (final lane in tracks)
          [for (final block in lane.blocks) (block.startBar, block.spanBars)],
      ],
      [
        [(0, 3), (3, 3)],
        [(5, 3)],
      ],
    );
    // The new track is the one to go on with, not the first at that bar.
    await _tap(tester, _button);
    expect(_action(tester), 'Add to bars 1–3');
    await _tap(tester, _confirm);
    expect(_notesTracks(container).last.blocks, hasLength(2));
    await _flush(container);
  });

  testWidgets('the sheet keeps what was confirmed while it closes', (
    tester,
  ) async {
    final container = await _openRoll(tester);
    _addSection(container);
    _addSection(container, label: 'Part 2');
    await _play(tester, container, bars: 3);

    await _tap(tester, _button);
    await _tap(tester, _confirm);
    await _tap(tester, _button);
    expect(_action(tester), 'Add to bars 4–6');
    await tester.tap(_confirm);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    // The next free place is on a new track by now.
    expect(_notesTracks(container).single.blocks, hasLength(2));
    expect(_action(tester), 'Add to bars 4–6');
    expect(find.text('New Notes track'), findsNothing);
    await tester.pumpAndSettle();
    expect(_confirm, findsNothing);
    await _flush(container);
  });

  testWidgets('two quick taps add the phrase once', (tester) async {
    final container = await _openRoll(tester);
    _addSection(container);
    await _play(tester, container);

    await _tap(tester, _button);
    // Both land before the sheet starts to close.
    await tester.tap(_confirm);
    await tester.tap(_confirm);
    await tester.pumpAndSettle();
    expect(_notesTracks(container).single.blocks, hasLength(1));
    expect(_song(container).melodyPatterns, hasLength(1));
    expect(_button, findsOneWidget);
    await _flush(container);
  });

  testWidgets('one Undo takes back the section, the track and the melody', (
    tester,
  ) async {
    final container = await _openRoll(tester);
    await _play(tester, container, bars: 10);
    final writer = container.read(songwriterProvider.notifier);
    final before = _song(container);
    expect(writer.canUndo, isFalse);

    await _tap(tester, _button);
    expect(find.text('New 10-bar section'), findsOneWidget);
    expect(_action(tester), 'Add to bars 1–10');
    await _tap(tester, _confirm);
    expect(_song(container).sections.single.lengthBars, 10);
    expect(_notesTracks(container).single.blocks.single.spanBars, 10);

    expect(writer.undo(), isTrue);
    await tester.pumpAndSettle();
    expect(_song(container).toJson(), before.toJson());
    expect(writer.canUndo, isFalse);
    writer.redo();
    await tester.pumpAndSettle();
    expect(_notesTracks(container).single.blocks.single.spanBars, 10);
    await _flush(container);
  });

  testWidgets('an empty or endless phrase says why it cannot go', (
    tester,
  ) async {
    final container = await _openRoll(tester);
    _addSection(container);
    await tester.pumpAndSettle();

    expect(_on(tester, _button), isFalse);
    await tester.tap(_button);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Add notes to the Roll first.'), findsOneWidget);
    expect(_confirm, findsNothing);
    await tester.pumpAndSettle(const Duration(seconds: 5));

    await _play(tester, container);
    expect(_on(tester, _button), isTrue);
    // As when a roll saved in 4/4 is loaded in a song in 3/4.
    final roll = container.read(pianoRollProvider.notifier);
    roll.state = roll.state.copyWith(
      notes: [
        for (final note in roll.state.notes)
          note.copyWith(startTick: note.startTick + 32 * 16),
      ],
    );
    await tester.pumpAndSettle();
    expect(_on(tester, _button), isFalse);
    await tester.tap(_button);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('holds up to 32 bars'), findsOneWidget);
    await tester.pumpAndSettle(const Duration(seconds: 5));
    await _flush(container);
  });

  testWidgets('another meter is refused with both named', (tester) async {
    final container = await _openRoll(tester);
    _addSection(container);
    await _play(tester, container);
    container
        .read(pianoRollProvider.notifier)
        // Six eighths are as long as three quarters, and still not the same.
        .setTimeSignature(const TimeSignature(beatsPerMeasure: 6, beatUnit: 8));
    await tester.pumpAndSettle();
    final before = _song(container);

    await _tap(tester, _button);
    expect(_on(tester, _confirm), isFalse);
    expect(
      _said(tester),
      'This phrase is in 6/8 and the song in 4/4. '
      'Its bars would not line up.',
    );
    expect(_song(container), same(before));
    await _flush(container);
  });

  testWidgets(
    'a project opened from the sheet that changes the Roll stops it',
    (tester) async {
      final container = await _openRoll(tester, project: null);
      _createProject(
        container,
        const ProjectConfig(beatsPerBar: 3),
        name: 'Waltz',
      );
      container.read(saveSystemProvider.notifier).selectProject(null);
      await tester.pumpAndSettle();
      container
          .read(pianoRollProvider.notifier)
          .setTimeSignature(
            const TimeSignature(beatsPerMeasure: 4, beatUnit: 4),
          );
      await _play(tester, container);

      await _tap(tester, _button);
      expect(_on(tester, _confirm), isFalse);
      await _tap(tester, _byKey('writerHandoffChooseProject'));
      await _tap(tester, find.text('Waltz').last);
      expect(_said(tester), startsWith('The Roll changed.'));
      expect(_on(tester, _confirm), isFalse);

      // Started again, it goes in with the meter of the song.
      await _tap(tester, find.byIcon(Icons.close_rounded).last);
      await _tap(tester, _button);
      expect(_on(tester, _confirm), isTrue);
      await _tap(tester, _confirm);
      expect(_notesTracks(container).single.blocks, hasLength(1));
      await _flush(container);
    },
  );

  testWidgets('a place that is too short or taken says so', (tester) async {
    final container = await _openRoll(tester);
    final short = _addSection(container, label: 'Break', bars: 2);
    final verse = _addSection(container, label: 'Verse');
    _addNotes(container, verse, [(4, 2)]);
    await _play(tester, container, bars: 3);

    // The break has no room, so the verse is offered.
    await _tap(tester, _button);
    expect(_bar(verse.id, 0), findsOneWidget);
    expect(_action(tester), 'Add to bars 1–3');

    await _tap(tester, _bar(verse.id, 2));
    expect(_said(tester), 'Bars 5–6 hold Take 5. Choose 3 free bars in a row.');
    expect(_on(tester, _confirm), isFalse);
    await _tap(tester, _bar(verse.id, 6));
    expect(_said(tester), contains('run past the end of the section'));
    expect(_on(tester, _confirm), isFalse);

    // A track of its own has room at the same bar.
    await _tap(tester, _track);
    await _tap(tester, _choice('New Notes track'));
    await _tap(tester, _bar(verse.id, 2));
    expect(_action(tester), 'Add to bars 3–5');
    expect(_on(tester, _confirm), isTrue);

    await _tap(tester, _byKey('writerHandoffSection'));
    await _tap(tester, _choice('Break'));
    expect(
      _said(tester),
      'Break has 2 bars and this needs 3. Choose a longer section or a new '
      'one.',
    );
    expect(_on(tester, _confirm), isFalse);
    expect(_song(container).sections.first.id, short.id);
    await _flush(container);
  });

  testWidgets('a phrase never moves the copies of a repeated track', (
    tester,
  ) async {
    final container = await _openRoll(tester);
    final section = _addSection(container);
    final laneId = _addNotes(container, section, [(0, 2)], repeat: 2);
    await _play(tester, container, bars: 2);

    await _tap(tester, _button);
    // Bars 5–8 look free, but a block there makes the repeated part longer.
    await _tap(tester, _track);
    await _tap(tester, _choice('Vocals').last);
    expect(_said(tester), contains('no 2 free bars in a row'));
    await _tap(tester, _bar(section.id, 4));
    expect(_said(tester), contains('would move its copies'));
    expect(_on(tester, _confirm), isFalse);
    expect(
      _notesTracks(container).singleWhere((lane) => lane.id == laneId).blocks,
      hasLength(1),
    );
    await _flush(container);
  });

  testWidgets('a new track takes the sound of the Roll, or says it cannot', (
    tester,
  ) async {
    final container = await _openRoll(tester);
    final section = _addSection(container);
    await _play(tester, container);
    final roll = container.read(pianoRollProvider.notifier)
      ..setSound(PianoRollSound.distortedGuitar);

    await _tap(tester, _button);
    expect(_note, findsNothing);
    await _tap(tester, _confirm);
    expect(
      _notesTracks(container).single.melodySound,
      MelodyLaneSound.distortedGuitar,
    );

    roll.setSound(PianoRollSound.organ);
    await _tap(tester, _button);
    expect(_said(tester), 'This track plays Distorted guitar, not Organ.');
    expect(_on(tester, _confirm), isTrue);
    await _tap(tester, _track);
    await _tap(tester, _choice('New Notes track'));
    expect(
      _said(tester),
      'Writer has no Organ sound: the new track plays Piano.',
    );
    await _tap(tester, _bar(section.id, 1));
    await _tap(tester, _confirm);
    expect(_notesTracks(container).last.melodySound, MelodyLaneSound.piano);
    await _flush(container);
  });

  testWidgets('New Notes track does not continue another section\'s track', (
    tester,
  ) async {
    final container = await _openRoll(tester);
    final verse = _addSection(container);
    _addNotes(container, verse, [(0, 2)], label: 'Melody');
    _addSection(container, label: 'Bridge');
    await _play(tester, container, bars: 2);

    await _tap(tester, _button);
    await _tap(tester, _byKey('writerHandoffSection'));
    await _tap(tester, _choice('Bridge'));
    // Bridge has no Notes track, so the sheet already offers a new one.
    expect(find.text('New Notes track'), findsOneWidget);
    await _tap(tester, _confirm);

    final tracks = [
      for (final section in [0, 1])
        for (final lane in _notesTracks(container, section)) lane.trackId,
    ];
    expect(tracks, hasLength(2));
    expect(tracks.toSet(), hasLength(2));
    await _flush(container);
  });

  for (final (size, scale) in const [
    (Size(390, 844), 1.0),
    (Size(390, 844), 1.5),
    (Size(320, 844), 1.0),
    (Size(320, 844), 1.5),
    (Size(320, 568), 1.5),
    (Size(390, 450), 1.5),
    (Size(844, 390), 1.0),
    (Size(844, 390), 1.5),
    (Size(1024, 768), 1.0),
    (Size(1024, 768), 1.5),
  ]) {
    testWidgets('the button and its sheet fit $size at $scale', (tester) async {
      final container = await _openRoll(
        tester,
        size: size,
        scale: scale,
        variant: AppThemeVariant.flowLime,
      );
      _addSection(container);
      await _play(tester, container, bars: 4);

      final button = tester.getRect(_button);
      expect(button.left, greaterThanOrEqualTo(0));
      expect(button.right, lessThanOrEqualTo(size.width));
      expect(button.shortestSide, greaterThanOrEqualTo(44));
      expect(
        tester
            .getSize(find.byKey(const ValueKey('studio-roll-workspace')))
            .height,
        greaterThan(100),
      );
      await tester.tap(_button);
      await tester.pumpAndSettle();
      await _tap(tester, _confirm);
      expect(_notesTracks(container).single.blocks.single.spanBars, 4);
      expect(tester.takeException(), isNull);
      await _flush(container);
    });
  }

  testWidgets('a phrase of the Library goes in without being loaded', (
    tester,
  ) async {
    final container = await _openRoll(tester);
    _addSection(container);
    await _play(tester, container);
    final saves = container.read(saveSystemProvider.notifier);
    final saveId = saves.saveSnapshot(
      'Old riff',
      container.read(saveSystemProvider).selectedProjectId!,
      PianoRollSnapshot(
        tempo: 90,
        numerator: 4,
        denominator: 4,
        totalMeasures: 4,
        notes: const [
          {'midiNote': 50, 'startTick': 18, 'durationTicks': 3},
        ],
        pitchRangeStart: 48,
        pitchRangeEnd: 84,
        snapTicks: 1,
        highlightedNotes: const [],
        sound: PianoRollSound.cleanGuitar,
      ),
    )!;
    await tester.pumpAndSettle();
    final roll = container.read(pianoRollProvider);

    await _tap(tester, find.text('Library'));
    await _tap(tester, _byKey('librarySave-$saveId'));
    await _tap(tester, _byKey('useWriterSaveButton'));
    expect(find.text('Old riff'), findsWidgets);
    expect(_action(tester), 'Add to bars 1–2');
    await _tap(tester, _confirm);

    final lane = _notesTracks(container).single;
    expect(lane.melodySound, MelodyLaneSound.cleanGuitar);
    final pattern = _pattern(container, lane.blocks.single);
    expect(pattern.name, 'Old riff');
    expect(
      [
        for (final note in pattern.notes)
          (note.midiNote, note.startTick, note.durationTicks),
      ],
      [(50, 18, 3)],
    );
    // The Library closed, so the notice is on the Roll, which kept its notes.
    expect(_byKey('librarySave-$saveId'), findsNothing);
    expect(find.text('Added Old riff · Part 1, bars 1–2'), findsOneWidget);
    expect(container.read(pianoRollProvider), same(roll));
    // It is a copy: the phrase in the Library is still there, untouched.
    expect(lane.blocks.single.saveId, isNot(saveId));
    expect(
      container.read(saveSystemProvider).saves.any((s) => s.id == saveId),
      isTrue,
    );
    await _flush(container);
  });
}
