import 'package:flutter_test/flutter_test.dart';
import 'package:muzician/models/arrangement_content.dart';
import 'package:muzician/models/fretboard.dart';
import 'package:muzician/models/piano.dart';
import 'package:muzician/models/piano_roll.dart';
import 'package:muzician/models/save_system.dart';
import 'package:muzician/models/songwriter.dart';
import 'package:muzician/schema/rules/save_audition_rules.dart';

FretboardSnapshot _shape(List<(int, int)> cells) => FretboardSnapshot(
  tuning: TuningName.standard,
  numFrets: 12,
  capo: 0,
  selectedCells: [
    for (final (string, fret) in cells)
      FretCoordinate(stringIndex: string, fret: fret, noteName: 'C'),
  ],
  selectedNotes: const [],
  viewMode: FretboardViewMode.exact,
);

PianoRollSnapshot _roll(List<int> starts, {int tempo = 120}) =>
    PianoRollSnapshot(
      tempo: tempo,
      numerator: 4,
      denominator: 4,
      totalMeasures: 32,
      notes: [
        for (final start in starts)
          {'midiNote': 60, 'startTick': start, 'durationTicks': 4},
      ],
      pitchRangeStart: 48,
      pitchRangeEnd: 72,
      snapTicks: 1,
      highlightedNotes: const [],
      sound: PianoRollSound.cleanGuitar,
    );

void main() {
  test('a chord shape is one downstroke from the lowest string', () {
    final events = saveAuditionEvents(_shape([(0, 0), (1, 1), (4, 3)]));
    expect(events, hasLength(1));
    expect((events.single as StrumAudition).midis, [48, 60, 64]);
  });

  test('several notes on a string are played one after the other', () {
    final events = saveAuditionEvents(_shape([(0, 3), (0, 0), (1, 0)]));
    expect(events.map((e) => (e as PluckAudition).midi), [59, 64, 67]);
    expect(events.map((e) => e.atMs), [0, 110, 220]);
  });

  test('piano notes sound together up to a handful', () {
    PianoSnapshot keys(int count) => PianoSnapshot(
      currentRange: PianoRangeName.key88,
      selectedKeys: [
        for (var i = 0; i < count; i++)
          PianoCoordinate(keyIndex: i, midiNote: 60 + i, noteName: 'C'),
      ],
      selectedNotes: const [],
      viewMode: PianoViewMode.exact,
    );
    expect(saveAuditionEvents(keys(4)).map((e) => e.atMs), [0, 0, 0, 0]);
    expect(saveAuditionEvents(keys(8)).last.atMs, 770);
  });

  test('a phrase starts at its first note and stops after a few seconds', () {
    // 120 BPM: a quarter note is four ticks and lasts half a second.
    final events = saveAuditionEvents(_roll([64, 68, 72, 400]));
    expect(events.map((e) => e.atMs), [0, 500, 1000]);
    expect(
      events.every(
        (e) => (e as NoteAudition).sound == PianoRollSound.cleanGuitar,
      ),
      isTrue,
    );
    expect(saveAuditionEvents(_roll([0, 4], tempo: 60)).last.atMs, 1000);
  });

  test('a drum loop keeps its silence and follows the project tempo', () {
    const loop = DrumLoopSnapshot(
      pattern: DrumPattern(
        id: 'd',
        name: 'Beat',
        lengthTicks: 16,
        lanes: [
          DrumLaneSequence(laneId: DrumLaneId.kick, activeTicks: [4, 12, 20]),
          DrumLaneSequence(laneId: DrumLaneId.snare, activeTicks: [8]),
        ],
      ),
    );
    final events = saveAuditionEvents(loop, tempo: 60);
    expect(events.map((e) => e.atMs), [1000, 2000, 3000]);
    expect((events[1] as DrumAudition).lane, DrumLaneId.snare);
  });

  test('versions and silent blocks have nothing to play', () {
    expect(
      saveAuditionEvents(
        const SongwriterProjectSnapshot(
          config: SongwriterConfig(tempo: 120, beatsPerBar: 4, beatUnit: 4),
        ),
      ),
      isEmpty,
    );
    expect(
      saveAuditionEvents(
        const WriterBlockSnapshot(laneKind: SongLaneKind.audio),
      ),
      isEmpty,
    );
  });
}
