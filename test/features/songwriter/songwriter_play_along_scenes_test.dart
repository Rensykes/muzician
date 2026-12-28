import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:muzician/features/piano/piano_keyboard.dart';
import 'package:muzician/features/songwriter/songwriter_play_along.dart';
import 'package:muzician/features/songwriter/songwriter_screen_sheet.dart';
import 'package:muzician/models/app_theme_variant.dart';
import 'package:muzician/theme/studio_theme.dart';
import 'package:muzician/models/arrangement_content.dart';
import 'package:muzician/models/fretboard.dart';
import 'package:muzician/models/harmony_lane_instrument.dart';
import 'package:muzician/models/songwriter.dart';
import 'package:muzician/schema/rules/songwriter_play_along_rules.dart';
import 'package:muzician/store/fretboard_store.dart';
import 'package:muzician/store/piano_store.dart';
import 'package:muzician/store/settings_store.dart';
import 'package:muzician/store/songwriter_playback_store.dart';
import 'package:muzician/utils/note_utils.dart' show NoteSpelling;
import 'package:muzician/store/songwriter_practice_store.dart';
import 'package:muzician/store/songwriter_store.dart';

import '../../support/writer_tracks.dart';
import '../../support/writer_actions.dart';

/// Lets a test put the transport anywhere without running the clock.
class _FakeTransport extends SongwriterPlaybackNotifier {
  void put(SongwriterPlaybackState next) => state = next;
}

SongwriterProjectSnapshot _melodyProject(
  List<int> midis, {
  Map<String, WriterMelodyPerformance> performances = const {},
}) => SongwriterProjectSnapshot(
  config: const SongwriterConfig(tempo: 100, beatsPerBar: 4, beatUnit: 4),
  melodyPerformancesByPatternId: performances,
  sections: [
    SongSection(
      id: 'verse',
      label: 'Verse',
      lengthBars: 2,
      order: 0,
      lanes: const [
        SongLane(
          id: 'lead',
          kind: SongLaneKind.melody,
          order: 0,
          blocks: [
            SongBlock(id: 'mb', startBar: 0, spanBars: 2, patternId: 'lead'),
          ],
        ),
      ],
    ),
  ],
  melodyPatterns: [
    NotePattern(
      id: 'lead',
      name: 'Lead',
      lengthTicks: 32,
      notes: [
        for (var i = 0; i < midis.length; i++)
          NotePatternNote(
            id: 'n$i',
            midiNote: midis[i],
            startTick: i * 8,
            durationTicks: 8,
          ),
      ],
      pitchRangeStart: 0,
      pitchRangeEnd: 127,
      snapTicks: 1,
      highlightedNotes: const [],
    ),
  ],
);

SongwriterProjectSnapshot _drumProject() => SongwriterProjectSnapshot(
  config: const SongwriterConfig(tempo: 100, beatsPerBar: 4, beatUnit: 4),
  sections: const [
    SongSection(
      id: 'verse',
      label: 'Verse',
      lengthBars: 2,
      order: 0,
      lanes: [
        SongLane(
          id: 'drums',
          kind: SongLaneKind.drum,
          order: 0,
          blocks: [
            SongBlock(id: 'db', startBar: 0, spanBars: 1, patternId: 'beat'),
          ],
        ),
      ],
    ),
  ],
  drumPatterns: const [
    DrumPattern(
      id: 'beat',
      name: 'beat',
      lengthTicks: 16,
      lanes: [
        DrumLaneSequence(laneId: DrumLaneId.kick, activeTicks: [0, 8]),
        DrumLaneSequence(laneId: DrumLaneId.snare, activeTicks: [4]),
      ],
    ),
  ],
);

SongwriterProjectSnapshot _harmonyProject() => SongwriterProjectSnapshot(
  config: const SongwriterConfig(tempo: 100, beatsPerBar: 4, beatUnit: 4),
  sections: const [
    SongSection(
      id: 'verse',
      label: 'Verse',
      lengthBars: 1,
      order: 0,
      lanes: [
        SongLane(
          id: 'h',
          kind: SongLaneKind.harmony,
          order: 0,
          harmonyInstrument: HarmonyLaneInstrument.piano,
          blocks: [
            SongBlock(
              id: 'c',
              startBar: 0,
              spanBars: 1,
              chordSymbol: 'C',
              chordQuality: '',
              chordRootPc: 0,
              chordNotes: ['C', 'E', 'G'],
            ),
          ],
        ),
      ],
    ),
  ],
);

Future<(ProviderContainer, _FakeTransport)> _pump(
  WidgetTester tester,
  SongwriterProjectSnapshot project, {
  Size size = const Size(390, 844),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  late _FakeTransport transport;
  final container = ProviderContainer(
    overrides: [
      songwriterPlaybackProvider.overrideWith(
        () => transport = _FakeTransport(),
      ),
    ],
  );
  addTearDown(container.dispose);
  await container.read(songwriterProvider.notifier).loadProject(project);
  // Keep the first-opening coach tour out of unrelated scene tests.
  await container
      .read(settingsProvider.notifier)
      .setPlayAlongTutorialSeen(true);
  container.read(songwriterPracticeProvider.notifier).setOpen(true);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(home: Scaffold(body: SongwriterScreenSheet())),
    ),
  );
  await tester.pump(const Duration(milliseconds: 600));
  await tester.pumpAndSettle();
  container.read(songwriterPlaybackProvider);
  return (container, transport);
}

void _play(WidgetTester tester, _FakeTransport transport, int tick) {
  transport.put(
    SongwriterPlaybackState(
      status: SongwriterPlaybackStatus.playing,
      currentTick: tick,
      totalTicks: 64,
      measureTicks: 16,
    ),
  );
}

String _text(WidgetTester tester, String key) =>
    tester.widget<Text>(find.byKey(Key(key))).data!;

Future<void> _chooseView(WidgetTester tester, String view) async {
  await tester.tap(find.byKey(const Key('playAlongView')));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(Key('playAlongView_$view')).last);
  await tester.pumpAndSettle();
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('Flow keeps the transport and three imported parts in view', (
    tester,
  ) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final song = _melodyProject([60, 64, 67, 71]);
    final drums = _drumProject();
    final section = song.sections.single;
    final guitar = section.lanes.single.copyWith(
      label: 'Lead',
      melodySound: MelodyLaneSound.cleanGuitar,
    );
    final keys = guitar.copyWith(
      id: 'keys',
      label: 'Piano',
      melodySound: MelodyLaneSound.piano,
      blocks: [guitar.blocks.single.copyWith(id: 'keys1', patternId: 'piano')],
    );
    await container
        .read(songwriterProvider.notifier)
        .loadProject(
          song.copyWith(
            sections: [
              section.copyWith(
                lanes: [guitar, keys, drums.sections.single.lanes.single],
              ),
            ],
            melodyPatterns: [
              ...song.melodyPatterns,
              song.melodyPatterns.single.copyWith(id: 'piano', name: 'Piano'),
            ],
            drumPatterns: drums.drumPatterns,
          ),
        );
    for (final variant in [
      AppThemeVariant.flowMint,
      AppThemeVariant.flowLime,
    ]) {
      for (final size in [
        const Size(390, 760),
        const Size(764, 370),
        const Size(1200, 800),
      ]) {
        tester.view.physicalSize = size;
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: StudioTheme.data(variant),
              home: const Scaffold(body: SongwriterScreenSheet()),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Play along').hitTestable(), findsOneWidget);
        for (final key in [
          'sheetMelodyTile_lead_0_0',
          'sheetMelodyTile_piano_0_0',
          'sheetDrumTile_beat',
        ]) {
          final tile = find.byKey(Key(key));
          expect(
            tester.getBottomRight(tile).dy,
            lessThanOrEqualTo(size.height),
            reason: '$key at $size',
          );
          expect(
            tester.getSize(tile).height,
            greaterThanOrEqualTo(44),
            reason: '$key at $size',
          );
        }
        expect(tester.takeException(), isNull);
      }
    }
    await addTrack(
      tester,
      container.read(songwriterProvider).sections.single.id,
      'addMelodyLaneSheetAction_piano',
    );
    expect(
      container.read(songwriterProvider).sections.single.lanes,
      hasLength(4),
    );
    await tapWriterKey(tester, 'melodySound_lead_0');
    await tester.tap(find.text('Distorted guitar').last);
    await tester.pumpAndSettle();
    expect(find.text('Distorted').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Writer can follow a guitar phrase without editing its target', (
    tester,
  ) async {
    final (container, _) = await _pump(
      tester,
      _melodyProject(
        [60, 64],
        performances: const {
          'lead': WriterMelodyPerformance(
            instrument: HarmonyLaneInstrument.fretboard,
            fretboardPositionsByNoteId: {
              'n0': FretboardNotePosition(stringIndex: 2, fret: 5),
            },
          ),
        },
      ),
    );
    container.read(songwriterPracticeProvider.notifier).setOpen(false);
    await tester.pumpAndSettle();
    final before = container.read(songwriterProvider);
    final follow = find.byKey(const Key('followLane_lead_0'));
    await tester.ensureVisible(follow);
    await tester.tap(follow);
    await tester.pumpAndSettle();
    final practice = container.read(songwriterPracticeProvider);
    expect(practice.followedView, PlayAlongView.fretboard);
    expect(practice.followedLaneKind, SongLaneKind.melody);
    expect(container.read(songwriterProvider), same(before));
  });

  testWidgets('a note-only section offers chords after its actual phrases', (
    tester,
  ) async {
    final (container, _) = await _pump(tester, _melodyProject([60, 64, 67]));
    container.read(songwriterPracticeProvider.notifier).setOpen(false);
    await tester.pumpAndSettle();
    final sectionId = container.read(songwriterProvider).sections.single.id;
    final add = find.byKey(Key('addTrack_$sectionId'));
    expect(
      tester.getTopLeft(add).dy,
      greaterThan(
        tester.getTopLeft(find.byKey(const Key('trackName_lead_0'))).dy,
      ),
    );
    await addTrack(tester, sectionId, 'addHarmonyLaneSheetAction_piano');
    final lanes = container.read(songwriterProvider).sections.single.lanes;
    expect(
      lanes
          .singleWhere((l) => l.kind == SongLaneKind.harmony)
          .harmonyInstrument,
      HarmonyLaneInstrument.piano,
    );
    expect(add, findsOneWidget);
  });

  testWidgets(
    'a MIDI-style project without Harmony follows its Melody lane on Piano',
    (tester) async {
      final (_, transport) = await _pump(
        tester,
        _melodyProject([60, 64, 67, 71]),
      );
      _play(tester, transport, 0);
      await tester.pump();

      expect(find.byKey(const Key('playAlongPanel')), findsOneWidget);
      expect(_text(tester, 'playAlongTitle'), 'Play along · Verse');
      expect(find.byType(PianoKeyboard), findsOneWidget);
      final piano = tester.widget<PianoKeyboard>(find.byType(PianoKeyboard));
      expect(piano.controlledMidiNotes, {60});
      expect(piano.controlledRangeStartMidi, lessThanOrEqualTo(60));
      expect(piano.controlledRangeEndMidi, greaterThanOrEqualTo(71));
      expect(find.byKey(const Key('playAlongView')), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('View switches the Melody scene Piano, Fretboard, Piano roll', (
    tester,
  ) async {
    final (_, transport) = await _pump(
      tester,
      _melodyProject([60, 64, 67, 71]),
    );
    _play(tester, transport, 8);
    await tester.pump();

    await _chooseView(tester, 'fretboard');
    expect(find.byKey(const Key('playAlongFretboardScene')), findsOneWidget);
    expect(find.byType(PianoKeyboard), findsNothing);

    await _chooseView(tester, 'pianoRoll');
    expect(find.byKey(const Key('playAlongPianoRoll')), findsOneWidget);
    expect(find.byKey(const Key('playAlongFretboardScene')), findsNothing);

    await _chooseView(tester, 'piano');
    expect(find.byType(PianoKeyboard), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the Piano roll highlights the sounding note only', (
    tester,
  ) async {
    final (_, transport) = await _pump(
      tester,
      _melodyProject([60, 64, 67, 71]),
    );
    await _chooseView(tester, 'pianoRoll');
    expect(find.byKey(const Key('playAlongPianoRoll')), findsOneWidget);

    Set<String> activeIds() {
      // The notes painter is the first CustomPaint under the roll scene
      // (the playhead painter follows it in tree order).
      final paints = tester
          .widgetList<CustomPaint>(
            find.descendant(
              of: find.byKey(const Key('playAlongPianoRoll')),
              matching: find.byType(CustomPaint),
            ),
          )
          .toList();
      final painter = paints.first.painter as dynamic;
      return (painter.activeNoteIds as Set).cast<String>();
    }

    // Notes are 8 ticks long back to back from tick 0.
    _play(tester, transport, 4);
    await tester.pump();
    expect(activeIds(), {'n0'});

    _play(tester, transport, 12);
    await tester.pump();
    expect(activeIds(), {'n1'});
  });

  testWidgets('fretboard wording counts only the sounding folded notes', (
    tester,
  ) async {
    // Both notes fold, but only the first sounds at tick 0: counting the
    // whole pattern would wrongly say 2 notes.
    final (_, transport) = await _pump(tester, _melodyProject([36, 30]));
    _play(tester, transport, 0);
    await tester.pump();

    await _chooseView(tester, 'fretboard');
    expect(_text(tester, 'playAlongTransposed'), '1 note +1 octave');
    expect(tester.takeException(), isNull);
  });

  testWidgets('a Harmony lane has no View selector and keeps its chords', (
    tester,
  ) async {
    await _pump(tester, _harmonyProject());

    expect(find.byKey(const Key('playAlongView')), findsNothing);
    expect(_text(tester, 'playAlongCurrent'), 'C');
    expect(find.byType(PianoKeyboard), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a Drum lane shows the read-only sequencer of its block', (
    tester,
  ) async {
    final (_, transport) = await _pump(tester, _drumProject());
    _play(tester, transport, 4);
    await tester.pump();

    expect(find.byKey(const Key('playAlongDrumSequencer')), findsOneWidget);
    expect(find.byKey(const Key('playAlongDrumColumn')), findsOneWidget);
    expect(find.byKey(const Key('playAlongView')), findsNothing);

    // The second bar is outside the drum block: empty sequencer state.
    _play(tester, transport, 20);
    await tester.pump();
    expect(find.byKey(const Key('playAlongDrumEmpty')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the panel lays out on a wide viewport too', (tester) async {
    final (_, transport) = await _pump(
      tester,
      _melodyProject([60, 64, 67, 71]),
      size: const Size(1280, 800),
    );
    _play(tester, transport, 0);
    await tester.pump();

    expect(find.byKey(const Key('playAlongPanel')), findsOneWidget);
    expect(find.byType(PianoKeyboard), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the stored lane kind is not rewritten by a fallback', (
    tester,
  ) async {
    final (container, _) = await _pump(
      tester,
      _melodyProject([60, 64, 67, 71]),
    );

    // The panel follows the Melody lane (no Harmony in the project)…
    expect(find.byType(PianoKeyboard), findsOneWidget);
    // …but the stored session choice stays Harmony.
    expect(
      container.read(songwriterPracticeProvider).followedLaneKind,
      SongLaneKind.harmony,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('the count-in overlay covers a Melody scene too', (tester) async {
    final (_, transport) = await _pump(tester, _melodyProject([60, 64]));
    transport.put(
      const SongwriterPlaybackState(
        status: SongwriterPlaybackStatus.playing,
        currentTick: 0,
        totalTicks: 64,
        measureTicks: 16,
        countInBeatsLeft: 2,
      ),
    );
    await tester.pump();

    expect(find.byType(PianoKeyboard), findsOneWidget);
    expect(find.byKey(const Key('playAlongCountIn')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the Piano roll follows a lane switch at a standstill', (
    tester,
  ) async {
    SongwriterProjectSnapshot twoLanes() => SongwriterProjectSnapshot(
      config: const SongwriterConfig(tempo: 100, beatsPerBar: 4, beatUnit: 4),
      sections: [
        SongSection(
          id: 'verse',
          label: 'Verse',
          lengthBars: 2,
          order: 0,
          lanes: [
            for (final (id, pattern) in [('a', 'pa'), ('b', 'pb')])
              SongLane(
                id: id,
                kind: SongLaneKind.melody,
                order: 0,
                blocks: [
                  SongBlock(
                    id: '$id-b',
                    startBar: 0,
                    spanBars: 2,
                    patternId: pattern,
                  ),
                ],
              ),
          ],
        ),
      ],
      melodyPatterns: [
        for (final (id, midi) in [('pa', 60), ('pb', 80)])
          NotePattern(
            id: id,
            name: id,
            lengthTicks: 32,
            notes: [
              NotePatternNote(
                id: '$id-n',
                midiNote: midi,
                startTick: 0,
                durationTicks: 8,
              ),
            ],
            pitchRangeStart: 0,
            pitchRangeEnd: 127,
            snapTicks: 1,
            highlightedNotes: const [],
          ),
      ],
    );
    Set<int> rollMidis() {
      final paint =
          tester
                  .widget<CustomPaint>(
                    find
                        .descendant(
                          of: find.byKey(const Key('playAlongPianoRoll')),
                          matching: find.byType(CustomPaint),
                        )
                        .first,
                  )
                  .painter
              as dynamic;
      return {for (final note in (paint.notes as List)) note.midiNote as int};
    }

    final (container, _) = await _pump(tester, twoLanes());
    container
        .read(songwriterPracticeProvider.notifier)
        .setFollowedView(PlayAlongView.pianoRoll);
    await tester.pumpAndSettle();
    expect(rollMidis(), {60});

    container
        .read(songwriterPracticeProvider.notifier)
        .setFollowedLane(SongLaneKind.melody, 1);
    await tester.pump();

    expect(rollMidis(), {80});
    expect(tester.takeException(), isNull);
  });

  testWidgets('a followed track stays itself where a section lacks it', (
    tester,
  ) async {
    NotePattern pattern(String id, int midi) => NotePattern(
      id: id,
      name: id,
      lengthTicks: 16,
      notes: [
        NotePatternNote(
          id: '$id-n',
          midiNote: midi,
          startTick: 0,
          durationTicks: 16,
        ),
      ],
      pitchRangeStart: 0,
      pitchRangeEnd: 127,
      snapTicks: 1,
      highlightedNotes: const [],
    );
    SongLane lane(String label, int order, String patternId, int bars) =>
        SongLane(
          id: patternId,
          kind: SongLaneKind.melody,
          order: order,
          label: label,
          blocks: [
            for (var bar = 0; bar < bars; bar++)
              SongBlock(
                id: '$patternId-$bar',
                startBar: bar,
                spanBars: 1,
                patternId: patternId,
              ),
          ],
        );
    // The vocals only play in bar 1; then bars 5–8 become a section.
    final (container, transport) = await _pump(
      tester,
      SongwriterProjectSnapshot(
        config: const SongwriterConfig(tempo: 100, beatsPerBar: 4, beatUnit: 4),
        sections: [
          SongSection(
            id: 'song',
            label: 'Song',
            lengthBars: 8,
            order: 0,
            lanes: [
              lane('Vocals', 0, 'vocals', 1),
              lane('Gtr 1', 1, 'gtr1', 8),
              lane('Gtr 2', 2, 'gtr2', 8),
            ],
          ),
        ],
        melodyPatterns: [
          pattern('vocals', 72),
          pattern('gtr1', 60),
          pattern('gtr2', 64),
        ],
      ),
    );
    expect(
      container
          .read(songwriterProvider.notifier)
          .moveBarsToNewSection(
            sectionId: 'song',
            fromBar: 4,
            toBarExclusive: 8,
          ),
      isTrue,
    );
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pumpAndSettle();
    List<int> midis() => [
      for (final note in container.read(playAlongMelodyTimelineProvider))
        note.midiNote,
    ];

    // Vocals before anything is chosen, and nothing of the guitars.
    expect(_text(tester, 'playAlongLaneLabel'), 'Vocals');
    expect(midis(), [72]);
    await tester.tap(find.byKey(const Key('playAlongLane')));
    await tester.pumpAndSettle();
    for (final (index, name) in ['Vocals', 'Gtr 1', 'Gtr 2'].indexed) {
      expect(
        find.descendant(
          of: find.byKey(Key('playAlongLane_melody_$index')),
          matching: find.text(name),
        ),
        findsOneWidget,
      );
    }
    expect(find.byKey(const Key('playAlongLane_melody_3')), findsNothing);

    // Gtr 2 is the same track on both sides of the cut.
    await tester.tap(find.byKey(const Key('playAlongLane_melody_2')).last);
    await tester.pumpAndSettle();
    expect(midis(), List.filled(8, 64));

    await tester.tap(find.byKey(const Key('playAlongLane')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('playAlongLane_melody_0')).last);
    await tester.pumpAndSettle();
    _play(tester, transport, 4 * 16);
    await tester.pump();
    expect(_text(tester, 'playAlongLaneLabel'), 'Vocals');
    expect(midis(), [72]);
    expect(
      container.read(songwriterPracticeProvider).followedTrackId,
      'vocals',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('chords and their rhythm are followed as one track', (
    tester,
  ) async {
    SongBlock chordBlock(String id, String symbol) => SongBlock(
      id: id,
      startBar: 0,
      spanBars: 1,
      chordSymbol: symbol,
      chordQuality: '',
      chordRootPc: 0,
      chordNotes: const ['C', 'E', 'G'],
    );
    SongSection section(String id, int order, String symbol) => SongSection(
      id: id,
      label: id,
      lengthBars: 1,
      order: order,
      lanes: [
        const SongLane(
          id: 'free',
          kind: SongLaneKind.guitarStrum,
          order: 0,
        ).copyWith(id: '$id-free'),
        SongLane(
          id: '$id-h',
          kind: SongLaneKind.harmony,
          order: 1,
          harmonyInstrument: HarmonyLaneInstrument.fretboard,
          blocks: [chordBlock('$id-c', symbol)],
        ),
        SongLane(
          id: '$id-r',
          kind: SongLaneKind.guitarStrum,
          order: 2,
          anchorLaneId: '$id-h',
        ),
      ],
    );
    final (container, transport) = await _pump(
      tester,
      SongwriterProjectSnapshot(
        config: const SongwriterConfig(tempo: 100, beatsPerBar: 4, beatUnit: 4),
        sections: [section('verse', 0, 'C'), section('chorus', 1, 'G')],
      ),
    );
    final option = container.read(playAlongFollowOptionsProvider).single;
    expect((option.kind, option.trackId), (SongLaneKind.harmony, 'verse-h'));
    // One track: there is nothing to choose.
    expect(find.byKey(const Key('playAlongLane')), findsNothing);
    container.read(songwriterPracticeProvider.notifier).followTrack(option);
    await tester.pumpAndSettle();

    for (final (tick, chord) in [(0, 'C'), (20, 'G')]) {
      _play(tester, transport, tick);
      await tester.pump();
      expect(_text(tester, 'playAlongCurrent'), chord);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('the Piano local range is stable per pass and never global', (
    tester,
  ) async {
    NotePattern pattern(String id, List<int> notes) => NotePattern(
      id: id,
      name: id,
      lengthTicks: 32,
      notes: [
        for (final (i, midi) in notes.indexed)
          NotePatternNote(
            id: '$id-n$i',
            midiNote: midi,
            startTick: i * 24,
            durationTicks: 8,
          ),
      ],
      pitchRangeStart: 0,
      pitchRangeEnd: 127,
      snapTicks: 1,
      highlightedNotes: const [],
    );
    SongLane lane(String id, String patternId) => SongLane(
      id: id,
      kind: SongLaneKind.melody,
      order: 0,
      blocks: [
        SongBlock(id: '$id-b', startBar: 0, spanBars: 2, patternId: patternId),
      ],
    );
    final project = SongwriterProjectSnapshot(
      config: const SongwriterConfig(tempo: 100, beatsPerBar: 4, beatUnit: 4),
      sections: [
        SongSection(
          id: 'verse',
          label: 'Verse',
          lengthBars: 2,
          order: 0,
          lanes: [lane('a', 'pa')],
        ),
        SongSection(
          id: 'chorus',
          label: 'Chorus',
          lengthBars: 2,
          order: 1,
          lanes: [lane('b', 'pb')],
        ),
      ],
      melodyPatterns: [
        pattern('pa', [60, 71]),
        pattern('pb', [48, 55]),
      ],
    );
    final (container, transport) = await _pump(tester, project);
    final globalRange = container.read(pianoProvider).currentRange;

    (int, int)? range() {
      final piano = tester.widget<PianoKeyboard>(find.byType(PianoKeyboard));
      return (piano.controlledRangeStartMidi!, piano.controlledRangeEndMidi!);
    }

    _play(tester, transport, 0);
    await tester.pump();
    final first = range();
    // Verse notes 60..71 padded ±2 (58..73) widened to white keys.
    expect(first, (57, 74));
    final keyboardScroll = tester.widget<SingleChildScrollView>(
      find.descendant(
        of: find.byType(PianoKeyboard),
        matching: find.byType(SingleChildScrollView),
      ),
    );
    expect(
      keyboardScroll.controller!.position.maxScrollExtent,
      0,
      reason: 'The last keys must be visible without panning in Play along.',
    );

    _play(tester, transport, 24);
    await tester.pump();
    expect(range(), first);

    _play(tester, transport, 32);
    await tester.pump();
    expect(range(), isNot(first));
    expect(range(), (45, 57));

    expect(container.read(pianoProvider).currentRange, globalRange);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a 32-bar drum pattern keeps its column on screen', (
    tester,
  ) async {
    final project = SongwriterProjectSnapshot(
      config: const SongwriterConfig(tempo: 100, beatsPerBar: 4, beatUnit: 4),
      sections: const [
        SongSection(
          id: 'verse',
          label: 'Verse',
          lengthBars: 32,
          order: 0,
          lanes: [
            SongLane(
              id: 'drums',
              kind: SongLaneKind.drum,
              order: 0,
              blocks: [
                SongBlock(
                  id: 'db',
                  startBar: 0,
                  spanBars: 32,
                  patternId: 'long',
                ),
              ],
            ),
          ],
        ),
      ],
      drumPatterns: const [
        DrumPattern(
          id: 'long',
          name: 'long',
          lengthTicks: 512,
          lanes: [
            DrumLaneSequence(laneId: DrumLaneId.kick, activeTicks: [0, 324]),
          ],
        ),
      ],
    );
    final (_, transport) = await _pump(tester, project);
    _play(tester, transport, 324);
    await tester.pump();

    expect(find.byKey(const Key('playAlongDrumSequencer')), findsOneWidget);
    final panelRect = tester.getRect(find.byKey(const Key('playAlongPanel')));
    final columnRect = tester.getRect(
      find.byKey(const Key('playAlongDrumColumn')),
    );
    expect(
      columnRect.center.dx,
      inInclusiveRange(panelRect.left, panelRect.right),
    );
    // Only the current bar's steps are built: step 325 exists, step 1 not.
    expect(find.bySemanticsLabel('kick step 325, on'), findsOneWidget);
    expect(find.bySemanticsLabel('kick step 1, on'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('switching Drum lane changes the sequencer grid', (tester) async {
    final project = SongwriterProjectSnapshot(
      config: const SongwriterConfig(tempo: 100, beatsPerBar: 4, beatUnit: 4),
      sections: const [
        SongSection(
          id: 'verse',
          label: 'Verse',
          lengthBars: 1,
          order: 0,
          lanes: [
            SongLane(
              id: 'da',
              kind: SongLaneKind.drum,
              order: 0,
              blocks: [
                SongBlock(
                  id: 'db-a',
                  startBar: 0,
                  spanBars: 1,
                  patternId: 'pa',
                ),
              ],
            ),
            SongLane(
              id: 'db',
              kind: SongLaneKind.drum,
              order: 1,
              blocks: [
                SongBlock(
                  id: 'db-b',
                  startBar: 0,
                  spanBars: 1,
                  patternId: 'pb',
                ),
              ],
            ),
          ],
        ),
      ],
      drumPatterns: const [
        DrumPattern(
          id: 'pa',
          name: 'pa',
          lengthTicks: 16,
          lanes: [
            DrumLaneSequence(laneId: DrumLaneId.kick, activeTicks: [0]),
          ],
        ),
        DrumPattern(
          id: 'pb',
          name: 'pb',
          lengthTicks: 16,
          lanes: [
            DrumLaneSequence(laneId: DrumLaneId.snare, activeTicks: [4]),
          ],
        ),
      ],
    );
    final (container, transport) = await _pump(tester, project);
    _play(tester, transport, 0);
    await tester.pump();
    expect(find.text('Kick'), findsOneWidget);
    expect(find.text('Snr'), findsNothing);

    container
        .read(songwriterPracticeProvider.notifier)
        .setFollowedLane(SongLaneKind.drum, 1);
    await tester.pump();

    expect(find.text('Snr'), findsOneWidget);
    expect(find.text('Kick'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  dynamic fretboardPainter(WidgetTester tester) =>
      tester
              .widget<CustomPaint>(
                find
                    .descendant(
                      of: find.byKey(const Key('playAlongFretboardScene')),
                      matching: find.byType(CustomPaint),
                    )
                    .first,
              )
              .painter
          as dynamic;

  testWidgets('string labels follow the spelling preference', (tester) async {
    final (container, _) = await _pump(tester, _melodyProject([60, 64]));
    container
        .read(songwriterPracticeProvider.notifier)
        .setFollowedView(PlayAlongView.fretboard);
    await tester.pumpAndSettle();

    await container
        .read(settingsProvider.notifier)
        .setNoteSpelling(NoteSpelling.sharps);
    container.read(fretboardProvider.notifier).setTuning(TuningName.ebStandard);
    await tester.pump();
    expect((fretboardPainter(tester).stringNotes as List).cast<String>(), [
      'D#',
      'A#',
      'F#',
      'C#',
      'G#',
      'D#',
    ]);

    await container
        .read(settingsProvider.notifier)
        .setNoteSpelling(NoteSpelling.flats);
    container.read(fretboardProvider.notifier).setTuning(TuningName.openD);
    await tester.pump();
    expect((fretboardPainter(tester).stringNotes as List).cast<String>(), [
      'D',
      'A',
      'Gb',
      'D',
      'A',
      'D',
    ]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the window re-forms at a standstill when the capo rises', (
    tester,
  ) async {
    final (container, transport) = await _pump(tester, _melodyProject([41]));
    container
        .read(songwriterPracticeProvider.notifier)
        .setFollowedView(PlayAlongView.fretboard);
    _play(tester, transport, 0);
    await tester.pumpAndSettle();

    // F2 on the low E string at fret 1: first column right of the nut.
    expect(fretboardPainter(tester).windowStart, 1);
    expect(fretboardPainter(tester).fitted.single.position.fret, 1);

    // The tick does not move; raising the capo to 2 must still re-form
    // the window (its old start is at or below the capo).
    container.read(fretboardProvider.notifier).setCapo(2);
    await tester.pump();
    expect(fretboardPainter(tester).windowStart, 3);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a tuning change moves the sounding marker', (tester) async {
    final (container, transport) = await _pump(tester, _melodyProject([40]));
    container
        .read(songwriterPracticeProvider.notifier)
        .setFollowedView(PlayAlongView.fretboard);
    _play(tester, transport, 0);
    await tester.pumpAndSettle();
    expect(fretboardPainter(tester).fitted.single.position.fret, 0);

    container.read(fretboardProvider.notifier).setTuning(TuningName.dropD);
    await tester.pump();
    expect(fretboardPainter(tester).fitted.single.position.fret, 2);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a changed saved position redraws at the same pitch', (
    tester,
  ) async {
    SongwriterProjectSnapshot withSaved(int stringIndex, int fret) =>
        _melodyProject(
          [67, 64],
          performances: {
            'lead': WriterMelodyPerformance(
              instrument: HarmonyLaneInstrument.fretboard,
              fretboardPositionsByNoteId: {
                'n0': FretboardNotePosition(
                  stringIndex: stringIndex,
                  fret: fret,
                ),
              },
            ),
          },
        );
    final (container, transport) = await _pump(tester, withSaved(0, 3));
    container
        .read(songwriterPracticeProvider.notifier)
        .setFollowedView(PlayAlongView.fretboard);
    _play(tester, transport, 0);
    await tester.pumpAndSettle();

    var fitted = fretboardPainter(tester).fitted.single;
    expect((fitted.position.stringIndex, fitted.position.fret), (0, 3));

    await container
        .read(songwriterProvider.notifier)
        .loadProject(withSaved(1, 8));
    _play(tester, transport, 0);
    await tester.pumpAndSettle();

    fitted = fretboardPainter(tester).fitted.single;
    expect(fitted.midiNote, 67);
    expect((fitted.position.stringIndex, fitted.position.fret), (1, 8));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a 6/8 drum pattern windows by its own bar length', (
    tester,
  ) async {
    final project = SongwriterProjectSnapshot(
      config: const SongwriterConfig(tempo: 100, beatsPerBar: 6, beatUnit: 8),
      sections: const [
        SongSection(
          id: 'verse',
          label: 'Verse',
          lengthBars: 2,
          order: 0,
          lanes: [
            SongLane(
              id: 'drums',
              kind: SongLaneKind.drum,
              order: 0,
              blocks: [
                SongBlock(
                  id: 'db',
                  startBar: 0,
                  spanBars: 2,
                  patternId: 'beat',
                ),
              ],
            ),
          ],
        ),
      ],
      drumPatterns: const [
        DrumPattern(
          id: 'beat',
          name: 'beat',
          lengthTicks: 24,
          lanes: [
            DrumLaneSequence(laneId: DrumLaneId.kick, activeTicks: [0, 13]),
          ],
        ),
      ],
    );
    final (_, transport) = await _pump(tester, project);
    // 6/8 bar = 12 ticks; tick 13 is the second step of the second bar.
    _play(tester, transport, 13);
    await tester.pump();

    expect(find.byKey(const Key('playAlongDrumSequencer')), findsOneWidget);
    final panelRect = tester.getRect(find.byKey(const Key('playAlongPanel')));
    final columnRect = tester.getRect(
      find.byKey(const Key('playAlongDrumColumn')),
    );
    expect(
      columnRect.center.dx,
      inInclusiveRange(panelRect.left, panelRect.right),
    );
    expect(find.bySemanticsLabel('kick step 14, on'), findsOneWidget);
    expect(find.bySemanticsLabel('kick step 1, on'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
