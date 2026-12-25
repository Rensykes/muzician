/// What a save sounds like when it is picked in the Library.
library;

import '../../models/arrangement_content.dart';
import '../../models/fretboard.dart';
import '../../models/piano_roll.dart';
import '../../models/save_system.dart';
import '../../models/songwriter.dart';
import '../../utils/note_utils.dart';
import 'fretboard_rules.dart';
import 'songwriter_playback_rules.dart' show snapshotMidiNotes;

/// Longest audition: enough to recognise a phrase, short enough to browse.
const int saveAuditionMaxMs = 4000;

/// Gap between the notes of a selection that is not a chord shape.
const int _arpeggioMs = 110;
const int _ticksPerQuarter = 4;

/// One sound of an audition.
sealed class SaveAuditionEvent {
  const SaveAuditionEvent(this.atMs);
  final int atMs;
}

/// A guitar downstroke over [midis], from the lowest string.
class StrumAudition extends SaveAuditionEvent {
  const StrumAudition(super.atMs, this.midis);
  final List<int> midis;
}

/// A single plucked guitar string.
class PluckAudition extends SaveAuditionEvent {
  const PluckAudition(super.atMs, this.midi);
  final int midi;
}

/// A note with a Piano Roll [sound].
class NoteAudition extends SaveAuditionEvent {
  const NoteAudition(
    super.atMs,
    this.midi, {
    this.sound = PianoRollSound.piano,
  });
  final int midi;
  final PianoRollSound sound;
}

class DrumAudition extends SaveAuditionEvent {
  const DrumAudition(super.atMs, this.lane);
  final DrumLaneId lane;
}

/// The sounds of [snapshot], in time order; empty when it has none to play
/// (Writer versions, audio clips, strum patterns without a chord).
List<SaveAuditionEvent> saveAuditionEvents(
  InstrumentSnapshot snapshot, {
  int tempo = 120,
}) {
  switch (snapshot) {
    case HarmonyChordSnapshot(:final instrumentState):
      return saveAuditionEvents(instrumentState, tempo: tempo);
    case FretboardSnapshot():
      return _fretboard(snapshot);
    case PianoSnapshot():
      final midis = snapshotMidiNotes(snapshot);
      final together = midis.length <= 6;
      return [
        for (final (i, midi) in midis.indexed)
          if (together || i * _arpeggioMs < saveAuditionMaxMs)
            NoteAudition(together ? 0 : i * _arpeggioMs, midi),
      ];
    case PianoRollSnapshot():
      return _phrase(
        [
          for (final note in snapshot.notes)
            if (note case {
              'midiNote': final int midi,
              'startTick': final int start,
            })
              (tick: start, midi: midi),
        ],
        snapshot.tempo,
        snapshot.sound,
      );
    case DrumLoopSnapshot(:final pattern):
      return _drums(pattern, tempo);
    case WriterBlockSnapshot():
      final drums = snapshot.drumPattern;
      if (drums != null) return _drums(drums, tempo);
      final melody = snapshot.melodyPattern;
      if (melody != null) {
        return _phrase(
          [
            for (final note in melody.notes)
              (tick: note.startTick, midi: note.midiNote),
          ],
          tempo,
          PianoRollSound.piano,
        );
      }
      return _chordTones(snapshot.chordNotes);
    default:
      return const [];
  }
}

List<SaveAuditionEvent> _fretboard(FretboardSnapshot snapshot) {
  final stroke = getFretboardStrumMidiNotes(
    FretboardState(
      currentTuning: snapshot.tuning,
      numFrets: snapshot.numFrets,
      capo: snapshot.capo,
      selectedCells: snapshot.selectedCells,
      selectedNotes: snapshot.selectedNotes,
      highlightedNotes: const [],
      viewMode: snapshot.viewMode,
      inputMode: snapshot.inputMode,
    ),
  );
  if (stroke != null) {
    return stroke.isEmpty ? const [] : [StrumAudition(0, stroke)];
  }
  // Several notes on one string: a scale or a lick, so one note at a time.
  final midis = snapshotMidiNotes(snapshot).toSet().toList();
  return [
    for (final (i, midi) in midis.indexed)
      if (i * _arpeggioMs < saveAuditionMaxMs)
        PluckAudition(i * _arpeggioMs, midi),
  ];
}

List<SaveAuditionEvent> _chordTones(List<String> notes) {
  final events = <SaveAuditionEvent>[];
  var midi = 59;
  for (final note in notes) {
    final pc = noteToPC[toSharp(note)];
    if (pc == null) continue;
    midi += 1 + (pc - midi - 1) % 12;
    events.add(NoteAudition(0, midi));
  }
  return events;
}

double _tickMs(int tempo) => 60000 / (tempo.clamp(20, 400) * _ticksPerQuarter);

/// Starts at the first note: a phrase saved from bar 5 must not begin silent.
List<SaveAuditionEvent> _phrase(
  List<({int tick, int midi})> notes,
  int tempo,
  PianoRollSound sound,
) {
  if (notes.isEmpty) return const [];
  final sorted = [...notes]..sort((a, b) => a.tick.compareTo(b.tick));
  final first = sorted.first.tick;
  final tickMs = _tickMs(tempo);
  return [
    for (final note in sorted)
      if ((note.tick - first) * tickMs < saveAuditionMaxMs)
        NoteAudition(
          ((note.tick - first) * tickMs).round(),
          note.midi,
          sound: sound,
        ),
  ];
}

List<SaveAuditionEvent> _drums(DrumPattern pattern, int tempo) {
  final tickMs = _tickMs(tempo);
  return [
    for (final lane in pattern.lanes)
      for (final tick in lane.activeTicks)
        if (tick >= 0 &&
            tick < pattern.lengthTicks &&
            tick * tickMs < saveAuditionMaxMs)
          DrumAudition((tick * tickMs).round(), lane.laneId),
  ]..sort((a, b) => a.atMs.compareTo(b.atMs));
}
