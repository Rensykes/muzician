import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:muzician/features/fretboard/chord_diagram.dart';
import 'package:muzician/features/piano/piano_chord_diagram.dart';
import 'package:muzician/features/songwriter/songwriter_screen_sheet.dart';
import 'package:muzician/models/fretboard.dart';
import 'package:muzician/models/harmony_lane_instrument.dart';
import 'package:muzician/models/save_system.dart';
import 'package:muzician/models/songwriter.dart';
import 'package:muzician/store/settings_store.dart';
import 'package:muzician/store/songwriter_playback_store.dart';
import 'package:muzician/store/songwriter_practice_store.dart';
import 'package:muzician/store/songwriter_store.dart';
import 'package:muzician/utils/note_utils.dart' show chromaticNotes;

import '../../support/studio_host.dart';

/// Lets a test put the transport anywhere without running the clock.
class _FakeTransport extends SongwriterPlaybackNotifier {
  void put(SongwriterPlaybackState next) => state = next;
}

SongSection _section(
  String id,
  int order,
  String label,
  SongBlock chord,
  HarmonyLaneInstrument instrument,
) => SongSection(
  id: id,
  label: label,
  lengthBars: 1,
  order: order,
  lanes: [
    SongLane(
      id: '$id-h',
      kind: SongLaneKind.harmony,
      order: 0,
      harmonyInstrument: instrument,
      blocks: [chord],
    ),
  ],
);

SongwriterProjectSnapshot _project(HarmonyLaneInstrument instrument) =>
    SongwriterProjectSnapshot(
      config: const SongwriterConfig(tempo: 100, beatsPerBar: 4, beatUnit: 4),
      sections: [
        _section(
          'verse',
          0,
          'Verse',
          const SongBlock(
            id: 'c',
            startBar: 0,
            spanBars: 1,
            chordSymbol: 'C',
            chordQuality: '',
            chordRootPc: 0,
            chordNotes: ['C', 'E', 'G'],
          ),
          instrument,
        ),
        _section(
          'chorus',
          1,
          'Chorus',
          const SongBlock(
            id: 'g',
            startBar: 0,
            spanBars: 1,
            chordSymbol: 'G',
            chordQuality: '',
            chordRootPc: 7,
            chordNotes: ['G', 'B', 'D'],
          ),
          instrument,
        ),
      ],
    );

Future<(ProviderContainer, _FakeTransport)> _pump(
  WidgetTester tester, {
  HarmonyLaneInstrument instrument = HarmonyLaneInstrument.piano,
  Size size = const Size(390, 844),
  bool tutorialSeen = true,
  bool studio = false,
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
  await container
      .read(songwriterProvider.notifier)
      .loadProject(_project(instrument));
  if (tutorialSeen) {
    // Keep the first-opening coach tour out of unrelated widget tests.
    await container
        .read(settingsProvider.notifier)
        .setPlayAlongTutorialSeen(true);
  }
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: studio
          ? const StudioHost(child: SongwriterScreenSheet())
          : const MaterialApp(home: Scaffold(body: SongwriterScreenSheet())),
    ),
  );
  await tester.pump(const Duration(milliseconds: 600));
  container.read(songwriterPlaybackProvider);
  return (container, transport);
}

String _text(WidgetTester tester, String key) =>
    tester.widget<Text>(find.byKey(Key(key))).data!;

/// A C on six strings at the 8th fret, high string first: never the first
/// shape Writer would pick.
const _barreC = [8, 8, 9, 10, 10, 8];

FretboardSnapshot _shape(List<int> frets) => FretboardSnapshot(
  tuning: TuningName.standard,
  numFrets: 15,
  capo: 0,
  selectedCells: [
    for (final (string, fret) in frets.indexed)
      FretCoordinate(
        stringIndex: string,
        fret: fret,
        noteName:
            chromaticNotes[(const [64, 59, 55, 50, 45, 40][string] + fret) %
                12],
      ),
  ],
  selectedNotes: const ['C', 'E', 'G'],
  viewMode: FretboardViewMode.exact,
  inputMode: FretboardInputMode.chord,
);

const _plainC = SongBlock(
  id: 'c',
  startBar: 0,
  spanBars: 1,
  chordSymbol: 'C',
  chordQuality: '',
  chordRootPc: 0,
  chordNotes: ['C', 'E', 'G'],
);

SongBlock _shapedC(List<int> frets) => _plainC.copyWith(
  embedded: HarmonyChordSnapshot(
    harmonyInstrument: HarmonyLaneInstrument.fretboard,
    writerBlock: const WriterBlockSnapshot(
      laneKind: SongLaneKind.harmony,
      chordSymbol: 'C',
      chordQuality: '',
      chordRootPc: 0,
      chordNotes: ['C', 'E', 'G'],
    ),
    instrumentState: _shape(frets),
  ),
);

/// Two bars of [chord] on a guitar track, with [voicings] attached to it.
SongwriterProjectSnapshot _guitarSong(
  SongBlock chord, {
  List<SongBlock> voicings = const [],
  int repeat = 1,
}) => SongwriterProjectSnapshot(
  config: const SongwriterConfig(tempo: 100, beatsPerBar: 4, beatUnit: 4),
  sections: [
    SongSection(
      id: 's',
      label: 'Verse',
      lengthBars: 2,
      order: 0,
      lanes: [
        SongLane(
          id: 'h',
          kind: SongLaneKind.harmony,
          order: 0,
          repeat: repeat,
          harmonyInstrument: HarmonyLaneInstrument.fretboard,
          blocks: [chord],
        ),
        SongLane(
          id: 'v',
          kind: SongLaneKind.save,
          order: 1,
          anchorLaneId: 'h',
          blocks: voicings,
        ),
      ],
    ),
  ],
);

/// The frets of every diagram play along shows, Now first.
List<List<int?>> _frets(WidgetTester tester) => [
  for (final diagram in tester.widgetList<ChordDiagram>(
    find.byType(ChordDiagram),
  ))
    diagram.voicing.positions,
];

Future<ProviderContainer> _openWith(
  WidgetTester tester,
  SongwriterProjectSnapshot song,
) async {
  final (container, _) = await _pump(tester, size: const Size(1200, 900));
  await container.read(songwriterProvider.notifier).loadProject(song);
  await tester.pump();
  await tester.tap(find.byKey(const Key('songwriterPlayAlong')));
  await tester.pump(const Duration(milliseconds: 400));
  return container;
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('Now shows the shape saved in the bar', (tester) async {
    await _openWith(tester, _guitarSong(_shapedC(_barreC)));
    expect(_frets(tester).first, _barreC);
  });

  testWidgets('a voicing chosen for the chord is the shape shown, also when '
      'the chord repeats', (tester) async {
    await _openWith(
      tester,
      _guitarSong(
        _plainC,
        repeat: 2,
        voicings: [
          SongBlock(
            id: 'v1',
            startBar: 0,
            spanBars: 1,
            embedded: _shape(_barreC),
          ),
        ],
      ),
    );
    expect(_frets(tester), [_barreC, _barreC]);
  });

  testWidgets('a voicing of other notes is not drawn as the chord', (
    tester,
  ) async {
    await _openWith(
      tester,
      _guitarSong(
        _shapedC(_barreC),
        voicings: [
          SongBlock(
            id: 'v1',
            startBar: 0,
            spanBars: 1,
            embedded: _shape(const [10, 10, 11, 12, 12, 10]),
          ),
        ],
      ),
    );
    expect(_frets(tester).first, _barreC);
  });

  testWidgets('splitting the bar keeps its shape until a part changes', (
    tester,
  ) async {
    final container = await _openWith(tester, _guitarSong(_shapedC(_barreC)));
    final writer = container.read(songwriterProvider.notifier);
    expect(
      writer.splitHarmonyBar(
        sectionId: 's',
        laneId: 'h',
        blockId: 'c',
        beats: const [2, 2],
      ),
      isTrue,
    );
    await tester.pump();
    expect(_frets(tester).first, _barreC);

    final parts = container
        .read(songwriterProvider)
        .sections
        .single
        .lanes
        .first
        .blocks
        .single
        .chordSegments;
    writer.updateHarmonySegment(
      sectionId: 's',
      laneId: 'h',
      blockId: 'c',
      segmentId: parts.last.id,
      content: _plainC.copyWith(
        chordSymbol: 'G',
        chordRootPc: 7,
        chordNotes: const ['G', 'B', 'D'],
      ),
    );
    await tester.pump();
    expect(_frets(tester), hasLength(2));
    expect(_frets(tester).first, _barreC);
    expect(_frets(tester).last, isNot(_barreC));
  });

  testWidgets('on a phone the header opens play along straight into '
      'full screen', (tester) async {
    final (container, transport) = await _pump(tester);
    final orientationCalls = <MethodCall>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        orientationCalls.add(call);
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    expect(find.byKey(const Key('playAlongPanel')), findsNothing);

    await tester.tap(find.byKey(const Key('songwriterPlayAlong')));
    await tester.pumpAndSettle();

    // The full-screen route must not force rotation of a phone on a stand.
    expect(find.byKey(const Key('playAlongFullScreenView')), findsOneWidget);
    expect(
      orientationCalls.where(
        (c) => c.method == 'SystemChrome.setPreferredOrientations',
      ),
      isEmpty,
    );
    expect(container.read(songwriterPracticeProvider).open, isTrue);
    final fullScreen = find.byKey(const Key('playAlongFullScreenView'));
    String scoped(String key) => tester
        .widget<Text>(
          find.descendant(of: fullScreen, matching: find.byKey(Key(key))),
        )
        .data!;
    expect(scoped('playAlongCurrent'), 'C');
    expect(scoped('playAlongNext'), 'G');
    expect(scoped('playAlongNextLabel'), 'Next · in 4 beats');
    expect(
      find.descendant(of: fullScreen, matching: find.byType(PianoChordDiagram)),
      findsNWidgets(2),
    );
    expect(tester.takeException(), isNull);

    // Stop playback but leave Writer at the bar the musician was practising.
    transport.put(
      const SongwriterPlaybackState(
        status: SongwriterPlaybackStatus.playing,
        currentTick: 20,
        totalTicks: 32,
        measureTicks: 16,
      ),
    );
    await tester.pump();
    await tester.tap(find.byKey(const Key('playAlongFullScreenClose')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('playAlongFullScreenView')), findsNothing);
    expect(find.byKey(const Key('playAlongPanel')), findsNothing);
    expect(container.read(songwriterPracticeProvider).open, isFalse);
    expect(
      container.read(songwriterPlaybackProvider).status,
      SongwriterPlaybackStatus.idle,
    );
    expect(container.read(songwriterStartTickProvider), 16);
    expect(
      orientationCalls.where(
        (c) => c.method == 'SystemChrome.setPreferredOrientations',
      ),
      isEmpty,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('the first play-along opening on a phone shows the coach '
      'tour once only', (tester) async {
    final (container, _) = await _pump(tester, tutorialSeen: false);
    expect(container.read(settingsProvider).playAlongTutorialSeen, isFalse);

    Future<void> open() async {
      await tester.tap(find.byKey(const Key('songwriterPlayAlong')));
      await tester.pumpAndSettle();
    }

    await open();
    expect(find.byKey(const Key('playAlongFullScreenView')), findsOneWidget);
    expect(find.text('Practice controls'), findsOneWidget);
    expect(container.read(settingsProvider).playAlongTutorialSeen, isTrue);

    await tester.tap(find.text('Skip'));
    await tester.pumpAndSettle();
    expect(find.text('Practice controls'), findsNothing);

    // Closing the mobile full screen closes play along (and stops).
    await tester.tap(find.byKey(const Key('playAlongFullScreenClose')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('playAlongPanel')), findsNothing);
    expect(container.read(songwriterPracticeProvider).open, isFalse);

    // Second opening: full screen again, but no automatic tour.
    await open();
    expect(find.byKey(const Key('playAlongFullScreenView')), findsOneWidget);
    expect(find.text('Practice controls'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the panel follows the playhead and the count-in', (
    tester,
  ) async {
    final (container, transport) = await _pump(
      tester,
      instrument: HarmonyLaneInstrument.fretboard,
    );
    container.read(songwriterPracticeProvider.notifier).setOpen(true);
    await tester.pumpAndSettle();

    transport.put(
      const SongwriterPlaybackState(
        status: SongwriterPlaybackStatus.playing,
        currentTick: 0,
        totalTicks: 32,
        measureTicks: 16,
        countInBeatsLeft: 3,
      ),
    );
    await tester.pump();
    expect(find.byKey(const Key('playAlongCountIn')), findsOneWidget);
    expect(find.text('3'), findsOneWidget);

    transport.put(
      const SongwriterPlaybackState(
        status: SongwriterPlaybackStatus.playing,
        currentTick: 9,
        totalTicks: 32,
        measureTicks: 16,
      ),
    );
    await tester.pump();
    expect(find.byKey(const Key('playAlongCountIn')), findsNothing);
    expect(_text(tester, 'playAlongCurrent'), 'C');
    expect(_text(tester, 'playAlongNextLabel'), 'Next · in 2 beats');
    expect(find.byType(ChordDiagram), findsNWidgets(2));
    // The bar's beats sit under the chord being played.
    expect(find.byKey(const Key('playAlongBeats')), findsOneWidget);

    transport.put(
      const SongwriterPlaybackState(
        status: SongwriterPlaybackStatus.playing,
        currentTick: 20,
        totalTicks: 32,
        measureTicks: 16,
      ),
    );
    await tester.pump();
    expect(_text(tester, 'playAlongTitle'), 'Play along · Chorus');
    expect(_text(tester, 'playAlongCurrent'), 'G');
    expect(_text(tester, 'playAlongNextLabel'), 'End');
    expect(tester.takeException(), isNull);
  });

  testWidgets('practice controls set the session options', (tester) async {
    final (container, _) = await _pump(tester);
    container.read(songwriterPracticeProvider.notifier).setOpen(true);
    await tester.pumpAndSettle();

    // On a phone the controls are one row of four equal toggles.
    for (final key in [
      'practiceCountIn',
      'practiceLoop',
      'practiceMuteChords',
    ]) {
      await tester.ensureVisible(find.byKey(Key(key)));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(Key(key)));
      await tester.pumpAndSettle();
    }
    // Tempo steps down the presets: 100 -> 90 -> 80 -> 75.
    await tester.ensureVisible(find.byKey(const Key('practiceTempoMinus')));
    await tester.pumpAndSettle();
    for (var i = 0; i < 3; i++) {
      await tester.tap(find.byKey(const Key('practiceTempoMinus')));
      await tester.pump();
    }
    expect(container.read(songwriterPracticeProvider).tempoPercent, 75);

    // The loop-zone selector appears under the toggles once loop is on;
    // picking a section makes it the loop zone (whole song is checked
    // until then).
    await tester.ensureVisible(find.byKey(const Key('practiceLoopSection')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('practiceLoopSection')));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.check), findsOneWidget);
    await tester.tap(find.byKey(Key('practiceLoopSection_chorus')));
    await tester.pumpAndSettle();

    final practice = container.read(songwriterPracticeProvider);
    expect(practice.countIn, isTrue);
    expect(practice.loopSection, isTrue);
    expect(practice.loopSectionId, 'chorus');
    expect(practice.muteChords, isTrue);
    expect(practice.tempoPercent, 75);
    expect(find.text('75%'), findsOneWidget);
    // Nothing reaches the project.
    final sections = container.read(songwriterProvider).sections;
    expect(sections.every((s) => s.lanes.every((l) => !l.muted)), isTrue);
    expect(container.read(songwriterProvider).config.tempo, 100);
  });

  testWidgets('full screen shows the same chords and closes to the Writer', (
    tester,
  ) async {
    final (container, transport) = await _pump(
      tester,
      size: const Size(1280, 800),
    );
    // A wide header has the play-along button.
    await tester.tap(find.byKey(const Key('songwriterPlayAlong')));
    await tester.pumpAndSettle();
    expect(container.read(songwriterPracticeProvider).open, isTrue);
    // On a wide surface the button opens the inline panel, not full screen.
    expect(find.byKey(const Key('playAlongPanel')), findsOneWidget);
    expect(find.byKey(const Key('playAlongFullScreenView')), findsNothing);

    await tester.tap(find.byKey(const Key('playAlongFullScreen')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('playAlongFullScreenView')), findsOneWidget);
    expect(_text(tester, 'playAlongBarPosition'), 'Bar 1 of 2');

    transport.put(
      const SongwriterPlaybackState(
        status: SongwriterPlaybackStatus.playing,
        currentTick: 17,
        totalTicks: 32,
        measureTicks: 16,
      ),
    );
    await tester.pump();
    expect(_text(tester, 'playAlongBarPosition'), 'Bar 2 of 2');

    // Pause is enabled while playing and freezes the transport; the
    // Play/Stop button then resumes.
    OutlinedButton pauseButton() =>
        tester.widget<OutlinedButton>(find.byKey(const Key('practicePause')));
    expect(pauseButton().onPressed, isNotNull);
    await tester.tap(find.byKey(const Key('practicePause')));
    await tester.pump();
    expect(
      container.read(songwriterPlaybackProvider).status,
      SongwriterPlaybackStatus.paused,
    );
    expect(find.text('Resume'), findsOneWidget);
    await tester.tap(find.byKey(const Key('playAlongPlay')));
    await tester.pump();
    expect(
      container.read(songwriterPlaybackProvider).status,
      SongwriterPlaybackStatus.playing,
    );
    expect(tester.takeException(), isNull);

    await tester.tap(find.byKey(const Key('playAlongFullScreenClose')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('playAlongFullScreenView')), findsNothing);
    expect(find.byKey(const Key('playAlongPanel')), findsOneWidget);
    // Closing full screen leaves playback alone.
    expect(
      container.read(songwriterPlaybackProvider).status,
      SongwriterPlaybackStatus.playing,
    );
  });

  testWidgets('menu triggers are text-only with icon, value and chevron', (
    tester,
  ) async {
    final (container, _) = await _pump(tester);
    container.read(songwriterPracticeProvider.notifier).setOpen(true);
    await tester.pumpAndSettle();

    void checkTrigger(String key) {
      final finder = find.byKey(Key(key));
      expect(finder, findsOneWidget, reason: key);
      // Hit area stays >= 44px even though nothing is drawn around it.
      expect(
        tester.getSize(finder).height,
        greaterThanOrEqualTo(44),
        reason: key,
      );
      // Variant A: no boxed surface on the trigger at all.
      expect(
        find.descendant(of: finder, matching: find.byType(Material)),
        findsNothing,
        reason: '$key must not carry a Material surface',
      );
      expect(
        find.descendant(of: finder, matching: find.byType(Container)),
        findsNothing,
        reason: '$key must not carry a decorated container',
      );
      expect(
        find.descendant(
          of: finder,
          matching: find.byIcon(Icons.arrow_drop_down),
        ),
        findsOneWidget,
        reason: key,
      );
    }

    // Tempo is the bordered stepper, not a text trigger: same 44px box
    // language as the toggles (border + radius 8), −/value/+ segments.
    final tempo = find.byKey(const Key('practiceTempo'));
    expect(tempo, findsOneWidget);
    expect(tester.getSize(tempo).height, 44);
    final box = tester.widget<Container>(tempo).decoration as BoxDecoration?;
    expect(box, isNotNull);
    expect(box!.border, isNotNull);
    expect(box.borderRadius, BorderRadius.circular(8));
    expect(
      find.descendant(of: tempo, matching: find.byIcon(Icons.remove)),
      findsOneWidget,
    );
    expect(
      find.descendant(of: tempo, matching: find.byIcon(Icons.add)),
      findsOneWidget,
    );
    expect(
      find.descendant(of: tempo, matching: find.text('100%')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: tempo, matching: find.byIcon(Icons.arrow_drop_down)),
      findsNothing,
    );
    InkWell tempoButton(String key) =>
        tester.widget<InkWell>(find.byKey(Key(key)));

    // At 100% plus is clamped off; minus steps down the presets to 50%,
    // where minus clamps off, and plus climbs back.
    expect(tempoButton('practiceTempoPlus').onTap, isNull);
    expect(tempoButton('practiceTempoMinus').onTap, isNotNull);
    Future<void> tapTempo(String key, int times) async {
      for (var i = 0; i < times; i++) {
        await tester.tap(find.byKey(Key(key)));
        await tester.pump();
      }
    }

    await tapTempo('practiceTempoMinus', 1);
    expect(container.read(songwriterPracticeProvider).tempoPercent, 90);
    expect(find.text('90%'), findsOneWidget);
    await tapTempo('practiceTempoMinus', 5);
    expect(container.read(songwriterPracticeProvider).tempoPercent, 50);
    expect(tempoButton('practiceTempoMinus').onTap, isNull);
    await tapTempo('practiceTempoPlus', 1);
    expect(container.read(songwriterPracticeProvider).tempoPercent, 60);

    // Turning loop on reveals the same trigger style for the loop zone.
    await tester.ensureVisible(find.byKey(const Key('practiceLoop')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('practiceLoop')));
    await tester.pumpAndSettle();
    checkTrigger('practiceLoopSection');
    expect(
      find.descendant(
        of: find.byKey(const Key('practiceLoopSection')),
        matching: find.byIcon(Icons.repeat),
      ),
      findsOneWidget,
    );
    // The full zone text is on the tooltip (the trigger may ellipsize).
    expect(
      find.descendant(
        of: find.byKey(const Key('practiceLoopSection')),
        matching: find.byWidgetPredicate(
          (w) => w is Tooltip && (w.message?.contains('Whole song') ?? false),
        ),
      ),
      findsOneWidget,
    );

    expect(tester.takeException(), isNull);
  });

  testWidgets('a project with two Harmony lanes chooses the one to follow', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final container = ProviderContainer();
    addTearDown(container.dispose);
    const chordC = SongBlock(
      id: 'c',
      startBar: 0,
      spanBars: 1,
      chordSymbol: 'C',
      chordQuality: '',
      chordRootPc: 0,
      chordNotes: ['C', 'E', 'G'],
    );
    const chordAm = SongBlock(
      id: 'am',
      startBar: 0,
      spanBars: 1,
      chordSymbol: 'Am',
      chordQuality: 'm',
      chordRootPc: 9,
      chordNotes: ['A', 'C', 'E'],
    );
    await container
        .read(songwriterProvider.notifier)
        .loadProject(
          const SongwriterProjectSnapshot(
            config: SongwriterConfig(tempo: 100, beatsPerBar: 4, beatUnit: 4),
            sections: [
              SongSection(
                id: 'verse',
                label: 'Verse',
                lengthBars: 1,
                order: 0,
                lanes: [
                  SongLane(
                    id: 'guitar',
                    kind: SongLaneKind.harmony,
                    order: 0,
                    harmonyInstrument: HarmonyLaneInstrument.fretboard,
                    blocks: [chordC],
                  ),
                  SongLane(
                    id: 'keys',
                    kind: SongLaneKind.harmony,
                    order: 1,
                    label: 'Keys',
                    harmonyInstrument: HarmonyLaneInstrument.piano,
                    blocks: [chordAm],
                  ),
                ],
              ),
            ],
          ),
        );
    container.read(songwriterPracticeProvider.notifier).setOpen(true);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: Scaffold(body: SongwriterScreenSheet())),
      ),
    );
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pumpAndSettle();

    // The primary lane first: its chord on the Fretboard.
    expect(_text(tester, 'playAlongLaneLabel'), 'Guitar chords');
    expect(find.text('Chords · Clean'), findsOneWidget);
    expect(_text(tester, 'playAlongCurrent'), 'C');
    expect(find.byType(ChordDiagram), findsOneWidget);

    await tester.tap(find.byKey(const Key('playAlongLane')));
    await tester.pumpAndSettle();
    // The followed lane is the checked item.
    expect(find.byIcon(Icons.check), findsOneWidget);
    await tester.tap(find.byKey(const Key('playAlongLane_harmony_1')).last);
    await tester.pumpAndSettle();

    expect(
      container.read(songwriterPracticeProvider).followedLaneKind,
      SongLaneKind.harmony,
    );
    expect(container.read(songwriterPracticeProvider).followedLaneIndex, 1);
    expect(_text(tester, 'playAlongLaneLabel'), 'Keys');
    expect(find.text('Chords · Piano'), findsOneWidget);
    expect(_text(tester, 'playAlongCurrent'), 'Am');
    expect(find.byType(PianoChordDiagram), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the strokes of the bar follow the playhead, and nothing else '
      'is drawn again', (tester) async {
    final (container, transport) = await _pump(
      tester,
      instrument: HarmonyLaneInstrument.fretboard,
      size: const Size(1024, 768),
      studio: true,
    );
    final project = container.read(songwriterProvider);
    await container
        .read(songwriterProvider.notifier)
        .loadProject(
          project.copyWith(
            guitarStrumPatterns: const [
              GuitarStrumPattern(
                id: 'p',
                name: 'P',
                lengthTicks: 16,
                events: [
                  GuitarStrumEvent(
                    tick: 0,
                    direction: GuitarStrumDirection.down,
                  ),
                  GuitarStrumEvent(tick: 2, direction: GuitarStrumDirection.up),
                ],
              ),
            ],
            sections: [
              project.sections.first.copyWith(
                lanes: [
                  ...project.sections.first.lanes,
                  const SongLane(
                    id: 'r',
                    kind: SongLaneKind.guitarStrum,
                    order: 1,
                    anchorLaneId: 'verse-h',
                    rhythmReplacesHit: true,
                    blocks: [
                      SongBlock(
                        id: 'rb',
                        startBar: 0,
                        spanBars: 1,
                        patternId: 'p',
                      ),
                    ],
                  ),
                ],
              ),
              ...project.sections.skip(1),
            ],
          ),
        );
    container.read(songwriterPracticeProvider.notifier).setOpen(true);
    await tester.pumpAndSettle();

    final strip = find.byKey(const Key('playAlongStrokes'));
    double size(IconData icon) => tester
        .widget<Icon>(find.descendant(of: strip, matching: find.byIcon(icon)))
        .size!;
    const down = Icons.arrow_downward_rounded;
    const up = Icons.arrow_upward_rounded;
    // In sight, not under the edge of the panel.
    final panel = find.byKey(const Key('playAlongPanel'));
    expect(
      tester.getRect(strip).bottom,
      lessThanOrEqualTo(
        tester
            .getRect(
              find
                  .ancestor(of: panel, matching: find.byType(ConstrainedBox))
                  .first,
            )
            .bottom,
      ),
    );
    // Parked: the strokes are there, and none sounds.
    expect(size(down), size(up));

    void at(int tick) => transport.put(
      SongwriterPlaybackState(
        status: SongwriterPlaybackStatus.playing,
        currentTick: tick,
      ),
    );
    at(0);
    await tester.pumpAndSettle();
    expect(size(down), greaterThan(size(up)));
    // A widget that is not built again is the same object.
    final chord = tester.widget(find.byKey(const Key('playAlongCurrent')));
    final beats = tester.widget(find.byKey(const Key('playAlongBeats')));
    at(2);
    await tester.pumpAndSettle();
    expect(size(up), greaterThan(size(down)));
    expect(
      tester.widget(find.byKey(const Key('playAlongCurrent'))),
      same(chord),
    );
    expect(tester.widget(find.byKey(const Key('playAlongBeats'))), same(beats));

    // The chorus has no rhythm: the strip keeps its place and says so.
    at(16);
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: strip, matching: find.byIcon(down)),
      findsNothing,
    );
    expect(
      find.descendant(of: strip, matching: find.text('Once per bar')),
      findsOneWidget,
    );
    transport.put(const SongwriterPlaybackState());
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('without a rhythm there are no strokes to show', (tester) async {
    final (container, _) = await _pump(
      tester,
      size: const Size(1024, 768),
      studio: true,
    );
    container.read(songwriterPracticeProvider.notifier).setOpen(true);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('playAlongCurrent')), findsOneWidget);
    expect(find.byKey(const Key('playAlongStrokes')), findsNothing);
  });
}
