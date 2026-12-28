/// Pure rules for taking a whole Piano Roll to a Notes track of the Writer.
library;

import 'dart:math' as math;

import '../../models/piano_roll.dart';
import '../../models/save_system.dart';
import '../../models/songwriter.dart';
import 'piano_roll_rules.dart' as pr_rules;
import 'songwriter_rules.dart' show melodyMaxBars;

/// Whole bars from the start of [roll] to the end of its last note, whatever
/// their number. Zero when it has no notes.
int rollPhraseBars(PianoRollState roll) {
  final measureTicks = pr_rules.ticksPerMeasure(roll.config.timeSignature);
  final end = roll.notes.fold(
    0,
    (end, note) => math.max(end, note.startTick + note.durationTicks),
  );
  return (end + measureTicks - 1) ~/ measureTicks;
}

/// Why [roll] cannot go to any song, or null.
String? rollPhraseProblem(PianoRollState roll) {
  if (roll.notes.isEmpty) return 'Add notes to the Roll first.';
  final bars = rollPhraseBars(roll);
  return bars > melodyMaxBars
      ? 'A Writer melody holds up to $melodyMaxBars bars. '
            'This one ends in bar $bars.'
      : null;
}

/// The Writer sound of a track made for [sound], or null when the Writer does
/// not have it.
MelodyLaneSound? melodySoundForRoll(PianoRollSound sound) => switch (sound) {
  PianoRollSound.piano => MelodyLaneSound.piano,
  PianoRollSound.cleanGuitar => MelodyLaneSound.cleanGuitar,
  PianoRollSound.distortedGuitar => MelodyLaneSound.distortedGuitar,
  PianoRollSound.organ ||
  PianoRollSound.synthLead ||
  PianoRollSound.bell => null,
};

/// `4/4`.
String meterLabel(int beats, int unit) => '$beats/$unit';

/// Whether two states of the Roll hold the same notes in the same meter.
/// Tempo, scale, selection and view are not part of the phrase.
bool sameRollPhrase(PianoRollState first, PianoRollState second) {
  final a = first.config.timeSignature;
  final b = second.config.timeSignature;
  if (a.beatsPerMeasure != b.beatsPerMeasure || a.beatUnit != b.beatUnit) {
    return false;
  }
  if (first.notes.length != second.notes.length) return false;
  for (final (index, note) in first.notes.indexed) {
    final other = second.notes[index];
    if (note.midiNote != other.midiNote ||
        note.startTick != other.startTick ||
        note.durationTicks != other.durationTicks ||
        note.onsetOffsetMs != other.onsetOffsetMs ||
        note.durationOffsetMs != other.durationOffsetMs) {
      return false;
    }
  }
  return true;
}

/// The roll kept in [snapshot], in the meter it was saved in. Notes are read as
/// `PianoRollNotifier.loadSnapshot` reads them.
PianoRollState rollFromSnapshot(PianoRollSnapshot snapshot) => PianoRollState(
  config: PianoRollConfig(
    tempo: snapshot.tempo,
    key: snapshot.key,
    timeSignature: TimeSignature(
      beatsPerMeasure: snapshot.numerator,
      beatUnit: snapshot.denominator,
    ),
    totalMeasures: snapshot.totalMeasures,
  ),
  notes: [
    for (final (index, note) in snapshot.notes.indexed)
      _savedNote(
        'pr_$index',
        midi: note['midiNote'] as int? ?? 60,
        start: note['startTick'] as int? ?? 0,
        duration: note['durationTicks'] as int? ?? 480,
      ),
  ],
  pitchRangeStart: snapshot.pitchRangeStart,
  pitchRangeEnd: snapshot.pitchRangeEnd,
  snapTicks: snapshot.snapTicks,
  highlightedNotes: List.of(snapshot.highlightedNotes),
  sound: snapshot.sound,
);

PianoRollNote _savedNote(
  String id, {
  required int midi,
  required int start,
  required int duration,
}) => PianoRollNote(
  id: id,
  midiNote: midi,
  pitchClass: pr_rules.midiToPitchClass(midi),
  noteWithOctave: pr_rules.midiToNoteWithOctave(midi),
  startTick: start,
  durationTicks: duration,
);
