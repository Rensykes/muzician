import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:muzician/models/guitar_sound.dart' show GuitarTone;
import 'package:muzician/models/harmony_lane_instrument.dart';
import 'package:muzician/models/songwriter.dart';
import 'package:muzician/store/playback_voice_prepare_sink.dart';
import 'package:muzician/store/songwriter_playback_store.dart';
import 'package:muzician/store/songwriter_rhythm_preview_store.dart';
import 'package:muzician/store/songwriter_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _pattern = GuitarStrumPattern(
  id: 'p',
  name: 'P',
  lengthTicks: 16,
  events: [
    GuitarStrumEvent(tick: 0, direction: GuitarStrumDirection.down),
    GuitarStrumEvent(tick: 8, direction: GuitarStrumDirection.up),
  ],
);

/// One bar at 120 bpm lasts two seconds.
SongwriterProjectSnapshot _song(HarmonyLaneInstrument instrument) =>
    SongwriterProjectSnapshot(
      config: const SongwriterConfig(tempo: 120, beatsPerBar: 4, beatUnit: 4),
      sections: [
        SongSection(
          id: 'verse',
          lengthBars: 4,
          order: 0,
          lanes: [
            SongLane(
              id: 'chords',
              kind: SongLaneKind.harmony,
              order: 0,
              harmonyInstrument: instrument,
              guitarTone: GuitarTone.distorted,
              blocks: const [
                SongBlock(
                  id: 'c',
                  startBar: 0,
                  spanBars: 4,
                  chordRootPc: 0,
                  chordQuality: '',
                ),
              ],
            ),
          ],
        ),
      ],
      guitarStrumPatterns: const [_pattern],
    );

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  late List<String> heard;
  late ProviderContainer container;
  // What keeps the preview alive, as an open sheet does.
  late ProviderSubscription<String?> sheet;

  Future<void> open(
    WidgetTester tester, {
    HarmonyLaneInstrument instrument = HarmonyLaneInstrument.fretboard,
  }) async {
    heard = [];
    container = ProviderContainer(
      overrides: [
        playbackVoicePrepareSinkProvider.overrideWithValue(
          (voices, {int? sequencedPlayers}) async {},
        ),
        songwriterGuitarStrokeSinkProvider.overrideWithValue(
          ({required strings, required volume, required pan, guitarTone}) =>
              heard.add('stroke ${guitarTone?.name}'),
        ),
        songwriterGuitarNoteSinkProvider.overrideWithValue(
          (notes, volume, pan, {duration, guitarTone}) =>
              heard.add('hit ${guitarTone?.name}'),
        ),
        songwriterNoteSinkProvider.overrideWithValue(
          (notes, volume, pan, {duration}) =>
              heard.add('piano ${notes.length} notes'),
        ),
        songwriterSequencedNoteStopSinkProvider.overrideWithValue(
          () => heard.add('stop'),
        ),
      ],
    );
    addTearDown(container.dispose);
    await container
        .read(songwriterProvider.notifier)
        .loadProject(_song(instrument));
    await tester.pump(const Duration(seconds: 1));
    heard.clear();
    sheet = container.listen(rhythmPreviewProvider, (_, _) {});
  }

  void play({GuitarStrumPattern? pattern = _pattern, bool replaces = true}) =>
      container
          .read(rhythmPreviewProvider.notifier)
          .play(
            id: 'row',
            sectionId: 'verse',
            harmonyLaneId: 'chords',
            pattern: pattern,
            replacesHit: replaces,
          );

  testWidgets('one bar on the track, then silence, and the song is as it was', (
    tester,
  ) async {
    await open(tester);
    final before = container.read(songwriterProvider);
    final steps = container.read(songwriterProvider.notifier).undoCount;
    play();
    expect(container.read(rhythmPreviewProvider), 'row');
    await tester.pump();
    expect(heard, ['stroke distorted']);
    await tester.pump(const Duration(milliseconds: 1100));
    expect(heard, ['stroke distorted', 'stroke distorted']);
    await tester.pump(const Duration(seconds: 1));
    expect(container.read(rhythmPreviewProvider), isNull);
    await tester.pump(const Duration(seconds: 4));
    expect(heard, hasLength(2));

    expect(container.read(songwriterProvider), same(before));
    expect(container.read(songwriterProvider.notifier).undoCount, steps);
  });

  testWidgets('stopping cuts the notes and the strokes still to come', (
    tester,
  ) async {
    await open(tester);
    play();
    await tester.pump();
    container.read(rhythmPreviewProvider.notifier).stop();
    expect(container.read(rhythmPreviewProvider), isNull);
    await tester.pump(const Duration(seconds: 3));
    expect(heard, ['stroke distorted', 'stop']);
    // With nothing playing there is nothing to cut.
    container.read(rhythmPreviewProvider.notifier).stop();
    expect(heard, hasLength(2));
  });

  testWidgets('another rhythm takes the place of the one playing', (
    tester,
  ) async {
    await open(tester);
    play();
    await tester.pump();
    play(pattern: null);
    await tester.pump();
    await tester.pump(const Duration(seconds: 3));
    expect(heard, ['stroke distorted', 'stop', 'hit distorted']);
  });

  testWidgets('a piano plays full chords', (tester) async {
    await open(tester, instrument: HarmonyLaneInstrument.piano);
    play();
    await tester.pump(const Duration(seconds: 3));
    expect(heard, ['piano 3 notes', 'piano 3 notes']);
  });

  testWidgets('the transport and the preview never sound together', (
    tester,
  ) async {
    await open(tester);
    final transport = container.read(songwriterPlaybackProvider.notifier);
    play();
    await tester.pump();
    transport.startPlayback();
    expect(container.read(rhythmPreviewProvider), isNull);
    await tester.pump(const Duration(milliseconds: 500));
    expect(
      container.read(songwriterPlaybackProvider).status,
      SongwriterPlaybackStatus.playing,
    );

    play();
    expect(
      container.read(songwriterPlaybackProvider).status,
      isNot(SongwriterPlaybackStatus.playing),
    );
    expect(container.read(rhythmPreviewProvider), 'row');
    await tester.pump(const Duration(seconds: 3));
    expect(container.read(rhythmPreviewProvider), isNull);
  });

  testWidgets('closing the sheet that listens to it stops it', (tester) async {
    await open(tester);
    play();
    await tester.pump();
    sheet.close();
    await tester.pump(const Duration(seconds: 3));
    expect(heard, ['stroke distorted', 'stop']);
  });
}
