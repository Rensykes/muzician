import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:muzician/models/piano_roll.dart';
import 'package:muzician/models/save_system.dart';
import 'package:muzician/models/songwriter.dart';
import 'package:muzician/schema/rules/roll_handoff_rules.dart';
import 'package:muzician/store/piano_roll_store.dart';

PianoRollState _roll(
  List<(int, int)> notes, {
  int beats = 4,
  int unit = 4,
  int tempo = 120,
}) => PianoRollState(
  config: PianoRollConfig(
    tempo: tempo,
    timeSignature: TimeSignature(beatsPerMeasure: beats, beatUnit: unit),
    totalMeasures: 4,
  ),
  notes: [
    for (final (index, (start, length)) in notes.indexed)
      PianoRollNote(
        id: '$index',
        midiNote: 60,
        pitchClass: 'C',
        noteWithOctave: 'C4',
        startTick: start,
        durationTicks: length,
      ),
  ],
  pitchRangeStart: 48,
  pitchRangeEnd: 84,
);

void main() {
  test('a phrase runs from bar 1 to the bar its last note ends in', () {
    expect(rollPhraseBars(_roll(const [])), 0);
    expect(rollPhraseBars(_roll(const [(0, 1)])), 1);
    expect(rollPhraseBars(_roll(const [(0, 16)])), 1);
    expect(rollPhraseBars(_roll(const [(0, 17)])), 2);
    // The rest before the first note is part of it.
    expect(rollPhraseBars(_roll(const [(40, 2)])), 3);
    // The note that ends last is not always the one that starts last.
    expect(rollPhraseBars(_roll(const [(0, 40), (16, 2)])), 3);
    expect(rollPhraseBars(_roll(const [(0, 13)], beats: 3)), 2);
    expect(rollPhraseBars(_roll(const [(0, 12)], beats: 6, unit: 8)), 1);
  });

  test('a phrase can be up to 32 bars long', () {
    expect(rollPhraseProblem(_roll(const [])), 'Add notes to the Roll first.');
    expect(rollPhraseProblem(_roll(const [(0, 32 * 16)])), isNull);
    expect(
      rollPhraseProblem(_roll(const [(0, 32 * 16 + 1)])),
      'A Writer melody holds up to 32 bars. This one ends in bar 33.',
    );
  });

  test('only the sounds the Writer has are carried over', () {
    expect(
      {for (final s in PianoRollSound.values) s: melodySoundForRoll(s)},
      {
        PianoRollSound.piano: MelodyLaneSound.piano,
        PianoRollSound.cleanGuitar: MelodyLaneSound.cleanGuitar,
        PianoRollSound.distortedGuitar: MelodyLaneSound.distortedGuitar,
        PianoRollSound.organ: null,
        PianoRollSound.synthLead: null,
        PianoRollSound.bell: null,
      },
    );
  });

  test('the same phrase is the same notes in the same meter', () {
    final roll = _roll(const [(0, 4), (8, 4)]);
    expect(sameRollPhrase(roll, _roll(const [(0, 4), (8, 4)])), isTrue);
    expect(
      sameRollPhrase(roll, _roll(const [(0, 4), (8, 4)], tempo: 90)),
      isTrue,
    );
    expect(sameRollPhrase(roll, _roll(const [(0, 4)])), isFalse);
    expect(sameRollPhrase(roll, _roll(const [(0, 4), (8, 3)])), isFalse);
    expect(
      sameRollPhrase(roll, _roll(const [(0, 4), (8, 4)], beats: 3)),
      isFalse,
    );
    final late = roll.copyWith(
      notes: [roll.notes.first, roll.notes.last.copyWith(onsetOffsetMs: 5)],
    );
    expect(sameRollPhrase(roll, late), isFalse);
  });

  test('a saved roll is read as the Roll loads it', () {
    final snapshot = PianoRollSnapshot(
      tempo: 96,
      key: 'G',
      numerator: 3,
      denominator: 4,
      totalMeasures: 6,
      notes: const [
        {'midiNote': 61, 'startTick': 3, 'durationTicks': 5},
        {'midiNote': 74, 'startTick': 24, 'durationTicks': 2},
        // Without a place or a length.
        {'midiNote': 60},
      ],
      pitchRangeStart: 40,
      pitchRangeEnd: 80,
      snapTicks: 2,
      highlightedNotes: const ['G'],
      sound: PianoRollSound.organ,
    );
    final container = ProviderContainer();
    addTearDown(container.dispose);
    container.read(pianoRollProvider.notifier).loadSnapshot(snapshot);
    final loaded = container.read(pianoRollProvider);
    final read = rollFromSnapshot(snapshot);
    expect(sameRollPhrase(read, loaded), isTrue);
    expect(
      [for (final note in read.notes) (note.pitchClass, note.noteWithOctave)],
      [for (final note in loaded.notes) (note.pitchClass, note.noteWithOctave)],
    );
    expect(read.sound, PianoRollSound.organ);
    expect(
      (read.pitchRangeStart, read.pitchRangeEnd, read.snapTicks),
      (40, 80, 2),
    );
  });
}
