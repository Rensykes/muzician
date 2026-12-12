import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:muzician/features/fretboard/fretboard.dart';
import 'package:muzician/features/piano/piano_keyboard.dart';
import 'package:muzician/features/songwriter/songwriter_screen_sheet.dart';
import 'package:muzician/models/arrangement_content.dart';
import 'package:muzician/models/harmony_lane_instrument.dart';
import 'package:muzician/models/songwriter.dart';
import 'package:muzician/store/songwriter_playback_store.dart';
import 'package:muzician/store/songwriter_practice_store.dart';
import 'package:muzician/store/songwriter_store.dart';

/// Lets a test put the transport anywhere without running the clock.
class _FakeTransport extends SongwriterPlaybackNotifier {
  void put(SongwriterPlaybackState next) => state = next;
}

SongwriterProjectSnapshot _melodyProject(List<int> midis) =>
    SongwriterProjectSnapshot(
      config: const SongwriterConfig(tempo: 100, beatsPerBar: 4, beatUnit: 4),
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
                SongBlock(
                  id: 'mb',
                  startBar: 0,
                  spanBars: 2,
                  patternId: 'lead',
                ),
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

  testWidgets('Vista switches the Melody scene Piano, Fretboard, Piano roll', (
    tester,
  ) async {
    final (_, transport) = await _pump(
      tester,
      _melodyProject([60, 64, 67, 71]),
    );
    _play(tester, transport, 8);
    await tester.pump();

    await _chooseView(tester, 'fretboard');
    expect(find.byType(GuitarFretboard), findsOneWidget);
    expect(find.byType(PianoKeyboard), findsNothing);

    await _chooseView(tester, 'pianoRoll');
    expect(find.byKey(const Key('playAlongPianoRoll')), findsOneWidget);
    expect(find.byType(GuitarFretboard), findsNothing);

    await _chooseView(tester, 'piano');
    expect(find.byType(PianoKeyboard), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('fretboard wording counts only the sounding folded notes', (
    tester,
  ) async {
    final (_, transport) = await _pump(tester, _melodyProject([36, 64]));
    _play(tester, transport, 0);
    await tester.pump();

    await _chooseView(tester, 'fretboard');
    expect(_text(tester, 'playAlongTransposed'), contains('+1 ottava'));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a Harmony lane has no Vista selector and keeps its chords', (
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
}
