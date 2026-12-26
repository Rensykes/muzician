import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:muzician/models/arrangement_content.dart';
import 'package:muzician/models/guitar_sound.dart' show GuitarTone;
import 'package:muzician/models/harmony_lane_instrument.dart';
import 'package:muzician/models/songwriter.dart';
import 'package:muzician/schema/rules/songwriter_playback_rules.dart'
    show songwriterChordGate;
import 'package:muzician/store/drum_pattern_playback_store.dart';
import 'package:muzician/store/playback_voice_prepare_sink.dart';
import 'package:muzician/store/settings_store.dart';
import 'package:muzician/store/songwriter_playback_store.dart';
import 'package:muzician/store/songwriter_practice_store.dart';
import 'package:muzician/store/songwriter_store.dart';

const _tick = Duration(milliseconds: 1);

/// Two one-bar sections, each a C chord on a Piano Harmony lane: one chord
/// stab per bar.
const _project = SongwriterProjectSnapshot(
  config: SongwriterConfig(tempo: 120, beatsPerBar: 4, beatUnit: 4),
  sections: [
    SongSection(
      id: 'a',
      lengthBars: 1,
      order: 0,
      lanes: [
        SongLane(
          id: 'ha',
          kind: SongLaneKind.harmony,
          order: 0,
          harmonyInstrument: HarmonyLaneInstrument.piano,
          blocks: [
            SongBlock(
              id: 'ca',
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
    SongSection(
      id: 'b',
      lengthBars: 1,
      order: 1,
      lanes: [
        SongLane(
          id: 'hb',
          kind: SongLaneKind.harmony,
          order: 0,
          harmonyInstrument: HarmonyLaneInstrument.piano,
          blocks: [
            SongBlock(
              id: 'cb',
              startBar: 0,
              spanBars: 1,
              chordSymbol: 'G',
              chordQuality: '',
              chordRootPc: 7,
              chordNotes: ['G', 'B', 'D'],
            ),
          ],
        ),
      ],
    ),
  ],
);

/// Records metronome clicks ('m+' accented, 'm' plain) and chord stabs (the
/// chord's lowest pitch class) in the order they reach the sinks.
(ProviderContainer, List<String>) _setUp({SongwriterProjectSnapshot? project}) {
  final log = <String>[];
  void add(String entry) => log.add(entry);

  final container = ProviderContainer(
    overrides: [
      playbackVoicePrepareSinkProvider.overrideWithValue(
        (voices, {sequencedPlayers = 0}) async {},
      ),
      songwriterMetronomeSinkProvider.overrideWithValue(
        ({required bool accent}) async => add(accent ? 'm+' : 'm'),
      ),
      songwriterNoteSinkProvider.overrideWithValue(
        (notes, volume, pan, {duration}) =>
            add(['C', '', '', '', '', '', '', 'G'][notes.first % 12]),
      ),
      songwriterGuitarNoteSinkProvider.overrideWithValue(
        (notes, volume, pan, {duration, guitarTone}) => add('guitar'),
      ),
      songwriterSequencedNoteSinkProvider.overrideWithValue(
        ({
          required midiNote,
          required duration,
          required onsetDelay,
          required volume,
          required pan,
        }) => add('n$midiNote'),
      ),
      drumPatternPlaybackSinkProvider.overrideWithValue(
        (lanes, volume, pan) async => add('d${lanes.first.name}'),
      ),
    ],
  );
  container.read(songwriterProvider.notifier).loadProject(project ?? _project);
  // The metronome is on by default; keep it off so only count-in clicks.
  unawaited(
    container.read(settingsProvider.notifier).setMetronomeEnabled(false),
  );
  return (container, log);
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('practice options do nothing while play-along is closed', () async {
    final (container, log) = _setUp();
    addTearDown(container.dispose);
    container.read(songwriterPracticeProvider.notifier)
      ..setCountIn(true)
      ..setMuteChords(true)
      ..setLoopSection(true);

    await container
        .read(songwriterPlaybackProvider.notifier)
        .startPlayback(tickDurationOverride: _tick);

    expect(log, ['C', 'G']);
  });

  test('count-in clicks one bar before the first chord', () async {
    final (container, log) = _setUp();
    addTearDown(container.dispose);
    container.read(songwriterPracticeProvider.notifier)
      ..setOpen(true)
      ..setCountIn(true);
    final countdown = <int>[];
    container.listen(
      songwriterPlaybackProvider.select((s) => s.countInBeatsLeft),
      (_, beats) {
        if (beats != null) countdown.add(beats);
      },
    );

    await container
        .read(songwriterPlaybackProvider.notifier)
        .startPlayback(tickDurationOverride: _tick);

    // The metronome setting is off: only the count-in clicks.
    expect(log, ['m+', 'm', 'm', 'm', 'C', 'G']);
    expect(countdown, [4, 3, 2, 1]);
    expect(container.read(songwriterPlaybackProvider).countInBeatsLeft, isNull);
  });

  test('muting chords mid-run silences subsequent chord stabs', () async {
    final (container, log) = _setUp();
    addTearDown(container.dispose);
    final practice = container.read(songwriterPracticeProvider.notifier)
      ..setOpen(true);
    container.listen(songwriterPlaybackProvider.select((s) => s.currentTick), (
      _,
      tick,
    ) {
      if (tick == 8) practice.setMuteChords(true);
    });

    await container
        .read(songwriterPlaybackProvider.notifier)
        .startPlayback(tickDurationOverride: _tick);

    // C sounded at tick 0; G at tick 16 is silenced by the mid-run mute.
    expect(log, ['C']);
  });

  test('unmuting chords mid-run resumes chord stabs', () async {
    final (container, log) = _setUp();
    addTearDown(container.dispose);
    final practice = container.read(songwriterPracticeProvider.notifier)
      ..setOpen(true)
      ..setMuteChords(true);
    container.listen(songwriterPlaybackProvider.select((s) => s.currentTick), (
      _,
      tick,
    ) {
      if (tick == 8) practice.setMuteChords(false);
    });

    await container
        .read(songwriterPlaybackProvider.notifier)
        .startPlayback(tickDurationOverride: _tick);

    // C was muted at tick 0; G sounds after the mid-run unmute.
    expect(log, ['G']);
  });

  test('practice tempo changed mid-run applies to subsequent ticks', () async {
    // 1200 BPM: one tick is 12.5ms at 100%, 25ms at the starting 50%.
    // Switching to 100% at tick 16 lands the 32-tick run near 600ms;
    // staying at 50% would take ~800ms.
    final (container, log) = _setUp(
      project: SongwriterProjectSnapshot(
        config: const SongwriterConfig(
          tempo: 1200,
          beatsPerBar: 4,
          beatUnit: 4,
        ),
        sections: _project.sections,
      ),
    );
    addTearDown(container.dispose);
    final practice = container.read(songwriterPracticeProvider.notifier)
      ..setOpen(true)
      ..setTempoPercent(50);
    var switched = false;
    container.listen(songwriterPlaybackProvider.select((s) => s.currentTick), (
      _,
      tick,
    ) {
      if (!switched && tick != null && tick >= 16) {
        switched = true;
        practice.setTempoPercent(100);
      }
    });

    final watch = Stopwatch()..start();
    await container.read(songwriterPlaybackProvider.notifier).startPlayback();
    watch.stop();

    expect(switched, isTrue);
    expect(log, ['C', 'G']);
    expect(
      watch.elapsedMilliseconds,
      lessThan(760),
      reason:
          'mid-run tempo change did not re-price ticks: '
          '${watch.elapsedMilliseconds}ms (50% throughout would be ~800ms)',
    );
    expect(watch.elapsedMilliseconds, greaterThan(450));
  });

  test('mute chords silences the Harmony lanes for that run only', () async {
    final (container, log) = _setUp();
    addTearDown(container.dispose);
    container.read(songwriterPracticeProvider.notifier)
      ..setOpen(true)
      ..setMuteChords(true);

    await container
        .read(songwriterPlaybackProvider.notifier)
        .startPlayback(tickDurationOverride: _tick);

    expect(log, isEmpty);
    // The project's lanes are untouched.
    for (final section in container.read(songwriterProvider).sections) {
      expect(section.lanes.single.muted, isFalse);
    }
  });

  test('each guitar plays its own sound; mute chords silences every rhythm, '
      'piano too', () async {
    SongLane chords(String id, HarmonyLaneInstrument instrument) => SongLane(
      id: id,
      kind: SongLaneKind.harmony,
      order: 0,
      harmonyInstrument: instrument,
      guitarTone: switch (id) {
        'clean' => GuitarTone.clean,
        'distorted' => GuitarTone.distorted,
        _ => null,
      },
      blocks: [
        SongBlock(
          id: '$id-chord',
          startBar: 0,
          spanBars: 2,
          chordRootPc: 0,
          chordQuality: '',
        ),
      ],
    );
    // One stroke in bar 1; bar 2 keeps the hit.
    SongLane rhythm(String anchor) => SongLane(
      id: '$anchor-rhythm',
      kind: SongLaneKind.guitarStrum,
      order: 1,
      anchorLaneId: anchor,
      rhythmReplacesHit: true,
      blocks: [
        SongBlock(
          id: '$anchor-strum',
          startBar: 0,
          spanBars: 1,
          patternId: 'one',
        ),
      ],
    );
    final project = SongwriterProjectSnapshot(
      config: _project.config,
      sections: [
        SongSection(
          id: 's',
          lengthBars: 2,
          order: 0,
          lanes: [
            for (final id in ['clean', 'distorted']) ...[
              chords(id, HarmonyLaneInstrument.fretboard),
              rhythm(id),
            ],
            chords('piano', HarmonyLaneInstrument.piano),
            rhythm('piano'),
          ],
        ),
      ],
      guitarStrumPatterns: const [
        GuitarStrumPattern(
          id: 'one',
          name: 'One',
          lengthTicks: 16,
          events: [
            GuitarStrumEvent(tick: 0, direction: GuitarStrumDirection.down),
          ],
        ),
      ],
    );

    for (final muted in [false, true]) {
      final log = <(String, GuitarTone?, Duration?)>[];
      final container = ProviderContainer(
        overrides: [
          playbackVoicePrepareSinkProvider.overrideWithValue(
            (voices, {sequencedPlayers = 0}) async {},
          ),
          songwriterMetronomeSinkProvider.overrideWithValue(
            ({required bool accent}) async {},
          ),
          songwriterNoteSinkProvider.overrideWithValue(
            (notes, volume, pan, {duration}) =>
                log.add(('piano', null, duration)),
          ),
          songwriterGuitarNoteSinkProvider.overrideWithValue(
            (notes, volume, pan, {duration, guitarTone}) =>
                log.add(('hit', guitarTone, null)),
          ),
          songwriterGuitarStrokeSinkProvider.overrideWithValue(
            ({required strings, required volume, required pan, guitarTone}) =>
                log.add(('stroke', guitarTone, null)),
          ),
        ],
      );
      addTearDown(container.dispose);
      container.read(songwriterProvider.notifier).loadProject(project);
      container.read(songwriterPracticeProvider.notifier)
        ..setOpen(true)
        ..setMuteChords(muted);

      await container
          .read(songwriterPlaybackProvider.notifier)
          .startPlayback(tickDurationOverride: _tick);

      expect(
        log,
        muted
            ? isEmpty
            : [
                ('stroke', GuitarTone.clean, null),
                ('stroke', GuitarTone.distorted, null),
                // Held for its whole bar.
                ('piano', null, _tick * 16),
                ('hit', GuitarTone.clean, null),
                ('hit', GuitarTone.distorted, null),
                ('piano', null, songwriterChordGate(_tick, 16)),
              ],
      );
    }
  });

  test('loop repeats the section pass being played until stop', () async {
    late ProviderContainer container;
    final done = Completer<void>();
    // Stops once section B has sounded three times.
    final (c, log) = _setUp();
    container = c;
    addTearDown(container.dispose);
    container.read(songwriterPracticeProvider.notifier)
      ..setOpen(true)
      ..setLoopSection(true)
      ..setLoopSectionId('b');
    container.listen(songwriterPlaybackProvider.select((s) => s.currentTick), (
      _,
      tick,
    ) {
      if (log.where((entry) => entry == 'G').length >= 3 && !done.isCompleted) {
        done.complete();
        container.read(songwriterPlaybackProvider.notifier).stopPlayback();
      }
    });

    // Start in section B (bar 2 of 2): it should loop, never reaching A.
    await container
        .read(songwriterPlaybackProvider.notifier)
        .startPlayback(startTick: 16, tickDurationOverride: _tick);

    expect(done.isCompleted, isTrue);
    expect(log.take(3), ['G', 'G', 'G']);
    expect(log, isNot(contains('C')));
  });

  test('turning the loop off mid-run plays on to the end', () async {
    final (container, log) = _setUp();
    addTearDown(container.dispose);
    final practice = container.read(songwriterPracticeProvider.notifier)
      ..setOpen(true)
      ..setLoopSection(true)
      ..setLoopSectionId('a');
    container.listen(songwriterPlaybackProvider.select((s) => s.currentTick), (
      _,
      tick,
    ) {
      if (log.where((entry) => entry == 'C').length >= 2) {
        practice.setLoopSection(false);
      }
    });

    await container
        .read(songwriterPlaybackProvider.notifier)
        .startPlayback(tickDurationOverride: _tick);

    expect(log, ['C', 'C', 'G']);
    expect(
      container.read(songwriterPlaybackProvider).status,
      SongwriterPlaybackStatus.completed,
    );
  });

  test(
    'loop zone repeats the chosen section for melody and drum lanes',
    () async {
      // GP-style multi-section timeline: section A melody C, section B
      // melody E plus a kick. Looping zone B must repeat B's melody/drum
      // events, never A's — the zone is a transport range, lane-independent.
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
      final project = SongwriterProjectSnapshot(
        config: const SongwriterConfig(tempo: 120, beatsPerBar: 4, beatUnit: 4),
        sections: [
          SongSection(
            id: 'a',
            lengthBars: 1,
            order: 0,
            lanes: [
              SongLane(
                id: 'ma',
                kind: SongLaneKind.melody,
                order: 0,
                blocks: const [
                  SongBlock(
                    id: 'ba',
                    startBar: 0,
                    spanBars: 1,
                    patternId: 'pa',
                  ),
                ],
              ),
            ],
          ),
          SongSection(
            id: 'b',
            lengthBars: 1,
            order: 1,
            lanes: [
              SongLane(
                id: 'mb',
                kind: SongLaneKind.melody,
                order: 0,
                blocks: const [
                  SongBlock(
                    id: 'bb',
                    startBar: 0,
                    spanBars: 1,
                    patternId: 'pb',
                  ),
                ],
              ),
              SongLane(
                id: 'db',
                kind: SongLaneKind.drum,
                order: 1,
                blocks: const [
                  SongBlock(
                    id: 'bd',
                    startBar: 0,
                    spanBars: 1,
                    patternId: 'dr',
                  ),
                ],
              ),
            ],
          ),
        ],
        melodyPatterns: [pattern('pa', 60), pattern('pb', 64)],
        drumPatterns: const [
          DrumPattern(
            id: 'dr',
            name: 'dr',
            lengthTicks: 16,
            lanes: [
              DrumLaneSequence(laneId: DrumLaneId.kick, activeTicks: [0]),
            ],
          ),
        ],
      );
      final (container, log) = _setUp(project: project);
      addTearDown(container.dispose);
      container.read(songwriterPracticeProvider.notifier)
        ..setOpen(true)
        ..setLoopSection(true)
        ..setLoopSectionId('b');
      container.listen(
        songwriterPlaybackProvider.select((s) => s.currentTick),
        (_, tick) {
          if (log.where((e) => e == 'n64').length >= 3) {
            container.read(songwriterPlaybackProvider.notifier).stopPlayback();
          }
        },
      );

      await container
          .read(songwriterPlaybackProvider.notifier)
          .startPlayback(startTick: 16, tickDurationOverride: _tick);

      expect(log.where((e) => e == 'n60'), isEmpty);
      expect(log.where((e) => e == 'n64').length, 3);
      expect(log.where((e) => e == 'dkick').length, 3);
    },
  );

  test(
    'changing the loop zone mid-run applies from the next boundary',
    () async {
      final (container, log) = _setUp();
      addTearDown(container.dispose);
      final practice = container.read(songwriterPracticeProvider.notifier)
        ..setOpen(true)
        ..setLoopSection(true);
      container.listen(
        songwriterPlaybackProvider.select((s) => s.currentTick),
        (_, tick) {
          if (tick == 8) practice.setLoopSectionId('b');
          if (log.where((e) => e == 'G').length >= 3) {
            container.read(songwriterPlaybackProvider.notifier).stopPlayback();
          }
        },
      );

      await container
          .read(songwriterPlaybackProvider.notifier)
          .startPlayback(tickDurationOverride: _tick);

      // Whole song until the change at tick 8, then zone b (G) from tick 16.
      expect(log, ['C', 'G', 'G', 'G']);
    },
  );

  test('loop with an unknown zone falls back to the whole song', () async {
    final (container, log) = _setUp();
    addTearDown(container.dispose);
    container.read(songwriterPracticeProvider.notifier)
      ..setOpen(true)
      ..setLoopSection(true)
      ..setLoopSectionId('missing');
    container.listen(songwriterPlaybackProvider.select((s) => s.currentTick), (
      _,
      tick,
    ) {
      if (log.contains('C')) {
        container.read(songwriterPlaybackProvider.notifier).stopPlayback();
      }
    });

    await container
        .read(songwriterPlaybackProvider.notifier)
        .startPlayback(startTick: 16, tickDurationOverride: _tick);

    expect(log, ['G', 'C']);
  });

  Future<void> untilTick(ProviderContainer container, int tick) {
    final done = Completer<void>();
    container.listen(songwriterPlaybackProvider.select((s) => s.currentTick), (
      _,
      current,
    ) {
      if (current != null && current >= tick && !done.isCompleted) {
        done.complete();
      }
    });
    return done.future;
  }

  test('pause freezes the tick; resume continues; stop resets', () async {
    final (container, log) = _setUp();
    addTearDown(container.dispose);
    final transport = container.read(songwriterPlaybackProvider.notifier);
    final run = transport.startPlayback(tickDurationOverride: _tick);
    await untilTick(container, 4);

    transport.pausePlayback();
    expect(
      container.read(songwriterPlaybackProvider).status,
      SongwriterPlaybackStatus.paused,
    );
    final frozenTick = container.read(songwriterPlaybackProvider).currentTick;
    await Future<void>.delayed(const Duration(milliseconds: 40));
    expect(container.read(songwriterPlaybackProvider).currentTick, frozenTick);
    expect(log, ['C']);
    // The sheet keeps its playhead while paused.
    expect(container.read(songwriterActivePositionProvider), isNotNull);

    transport.resumePlayback();
    await run;
    expect(log, ['C', 'G']);
    expect(
      container.read(songwriterPlaybackProvider).status,
      SongwriterPlaybackStatus.completed,
    );

    final run2 = transport.startPlayback(tickDurationOverride: _tick);
    await untilTick(container, 4);
    transport.pausePlayback();
    transport.stopPlayback();
    await run2;
    final stopped = container.read(songwriterPlaybackProvider);
    expect(stopped.status, SongwriterPlaybackStatus.idle);
    expect(stopped.currentTick, isNull);
    expect(stopped.countInBeatsLeft, isNull);
    expect(container.read(songwriterActivePositionProvider), isNull);
  });

  test('pause during count-in freezes the countdown', () async {
    final (container, log) = _setUp();
    addTearDown(container.dispose);
    container.read(songwriterPracticeProvider.notifier)
      ..setOpen(true)
      ..setCountIn(true);
    final countdown = <int>[];
    final firstBeat = Completer<void>();
    container.listen(
      songwriterPlaybackProvider.select((s) => s.countInBeatsLeft),
      (_, beats) {
        if (beats != null) {
          countdown.add(beats);
          if (!firstBeat.isCompleted) firstBeat.complete();
        }
      },
    );
    final transport = container.read(songwriterPlaybackProvider.notifier);
    final run = transport.startPlayback(tickDurationOverride: _tick);
    await firstBeat.future;
    transport.pausePlayback();
    await Future<void>.delayed(const Duration(milliseconds: 40));
    expect(countdown, [4]);
    expect(log, ['m+']);

    transport.resumePlayback();
    await run;
    expect(countdown, [4, 3, 2, 1]);
    expect(log, ['m+', 'm', 'm', 'm', 'C', 'G']);
  });
}
