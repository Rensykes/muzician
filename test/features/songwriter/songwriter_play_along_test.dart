import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:muzician/features/fretboard/chord_diagram.dart';
import 'package:muzician/features/piano/piano_chord_diagram.dart';
import 'package:muzician/features/songwriter/songwriter_screen_sheet.dart';
import 'package:muzician/models/harmony_lane_instrument.dart';
import 'package:muzician/models/songwriter.dart';
import 'package:muzician/store/settings_store.dart';
import 'package:muzician/store/songwriter_playback_store.dart';
import 'package:muzician/store/songwriter_practice_store.dart';
import 'package:muzician/store/songwriter_store.dart';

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
      child: const MaterialApp(home: Scaffold(body: SongwriterScreenSheet())),
    ),
  );
  await tester.pump(const Duration(milliseconds: 600));
  container.read(songwriterPlaybackProvider);
  return (container, transport);
}

String _text(WidgetTester tester, String key) =>
    tester.widget<Text>(find.byKey(Key(key))).data!;

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('on a phone the Writer menu opens play along straight into '
      'full screen', (tester) async {
    final (container, _) = await _pump(tester);
    expect(find.byKey(const Key('playAlongPanel')), findsNothing);
    // A narrow header has no room for the button: play along is in the menu.
    expect(find.byKey(const Key('songwriterPlayAlong')), findsNothing);

    await tester.tap(find.byKey(const Key('writerMenuButton')).first);
    await tester.pumpAndSettle();
    await tester.ensureVisible(
      find.byKey(const Key('writerMenuTile_play_along')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('writerMenuTile_play_along')));
    await tester.pumpAndSettle();

    // Below 600 wide the opening lands directly in the in-app full screen.
    expect(find.byKey(const Key('playAlongFullScreenView')), findsOneWidget);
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

    // Leaving full screen returns to the Writer with play along still open
    // as the inline panel; closing that ends play along.
    await tester.tap(find.byKey(const Key('playAlongFullScreenClose')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('playAlongFullScreenView')), findsNothing);
    expect(find.byKey(const Key('playAlongPanel')), findsOneWidget);
    expect(_text(tester, 'playAlongCurrent'), 'C');

    await tester.tap(find.byKey(const Key('playAlongClose')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('playAlongPanel')), findsNothing);
    expect(container.read(songwriterPracticeProvider).open, isFalse);
  });

  testWidgets('the first play-along opening on a phone shows the coach '
      'tour once only', (tester) async {
    final (container, _) = await _pump(tester, tutorialSeen: false);
    expect(container.read(settingsProvider).playAlongTutorialSeen, isFalse);

    Future<void> openViaMenu() async {
      await tester.tap(find.byKey(const Key('writerMenuButton')).first);
      await tester.pumpAndSettle();
      await tester.ensureVisible(
        find.byKey(const Key('writerMenuTile_play_along')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('writerMenuTile_play_along')));
      await tester.pumpAndSettle();
    }

    await openViaMenu();
    expect(find.byKey(const Key('playAlongFullScreenView')), findsOneWidget);
    expect(find.text('Practice controls'), findsOneWidget);
    expect(container.read(settingsProvider).playAlongTutorialSeen, isTrue);

    await tester.tap(find.text('Skip'));
    await tester.pumpAndSettle();
    expect(find.text('Practice controls'), findsNothing);

    await tester.tap(find.byKey(const Key('playAlongFullScreenClose')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('playAlongClose')));
    await tester.pumpAndSettle();
    expect(container.read(songwriterPracticeProvider).open, isFalse);

    // Second opening: full screen again, but no automatic tour.
    await openViaMenu();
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
    await tester.ensureVisible(find.byKey(const Key('practiceTempo')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('practiceTempo')));
    await tester.pumpAndSettle();
    // The current tempo (100%) is the checked item.
    expect(find.byIcon(Icons.check), findsOneWidget);
    await tester.tap(find.byKey(const Key('practiceTempo_75')));
    await tester.pumpAndSettle();

    final practice = container.read(songwriterPracticeProvider);
    expect(practice.countIn, isTrue);
    expect(practice.loopSection, isTrue);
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
    expect(_text(tester, 'playAlongLaneLabel'), 'Harmony · Fretboard');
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
    expect(_text(tester, 'playAlongLaneLabel'), 'Keys · Piano');
    expect(_text(tester, 'playAlongCurrent'), 'Am');
    expect(find.byType(PianoChordDiagram), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
