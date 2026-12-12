/// Play-along lane timelines and fretboard fingering for Writer lanes.
///
/// Read-only derivations from a [SongwriterProjectSnapshot]: the melody
/// notes and drum hits one lane sounds, in global expanded ticks, mirroring
/// the melody/drum branches of `flattenPlaybackEvents` without touching
/// playback; and a fingering fit that places a melody pattern on the current
/// fretboard, folding out-of-range notes by octaves instead of dropping
/// them. Nothing here changes the project.
library;

import 'dart:math' as math;

import '../../models/arrangement_content.dart';
import '../../models/fretboard.dart';
import '../../models/songwriter.dart';
import 'fretboard_rules.dart' show tunings;
import 'songwriter_melody_instrument_rules.dart';
import 'songwriter_rules.dart';

/// One melody note of the followed lane, in global expanded ticks.
class PlayAlongNote {
  const PlayAlongNote({
    required this.noteId,
    required this.patternId,
    required this.midiNote,
    required this.startTick,
    required this.endTick,
    required this.sectionId,
    required this.repeatIndex,
  });

  /// The originating pattern note's id.
  final String noteId;
  final String patternId;
  final int midiNote;

  /// Global, expanded start tick.
  final int startTick;

  /// Global, expanded end tick (exclusive), already clipped to the audible
  /// one-pass window.
  final int endTick;
  final String sectionId;

  /// Which pass of the section repeat this occurrence belongs to.
  final int repeatIndex;
}

/// One drum hit of the followed lane, in global expanded ticks.
class PlayAlongDrumHit {
  const PlayAlongDrumHit({
    required this.laneId,
    required this.tick,
    required this.patternId,
    required this.sectionId,
    required this.repeatIndex,
  });

  final DrumLaneId laneId;

  /// Global, expanded tick.
  final int tick;

  /// The originating block's drum pattern; the sequencer scene draws the
  /// grid of the block holding the current tick.
  final String patternId;
  final String sectionId;
  final int repeatIndex;
}

/// One note of a melody pattern fitted onto the current fretboard.
class FittedFretboardNote {
  const FittedFretboardNote({
    required this.noteId,
    required this.midiNote,
    required this.displayedMidiNote,
    required this.position,
  });

  final String noteId;

  /// The note's true pitch.
  final int midiNote;

  /// The pitch shown on the fretboard, after any octave fold.
  final int displayedMidiNote;

  /// The physical string/fret the note is shown at.
  final FretboardNotePosition position;

  /// Octaves folded to fit, in semitones: 0, ±12, ±24, …
  int get octaveShift => displayedMidiNote - midiNote;
}

/// The lane of [kind] at [laneIndex] among the kind's lanes in [section],
/// or the first of the kind when the index is out of range; null when the
/// section has no lane of that kind.
SongLane? _laneOfKind(SongSection section, SongLaneKind kind, int laneIndex) {
  final lanes = [
    for (final lane in section.lanes)
      if (lane.kind == kind) lane,
  ];
  if (lanes.isEmpty) return null;
  return laneIndex >= 0 && laneIndex < lanes.length
      ? lanes[laneIndex]
      : lanes.first;
}

/// Every note the melody lane at [laneIndex] (among the section's Melody
/// lanes) sounds, in global expanded ticks.
///
/// Sections expand by repeat and lane blocks tile by lane repeat, as
/// playback does. Each block is a one-pass window over its pattern:
/// `melodyBarCount(pattern, measureTicks) * measureTicks` ticks from the
/// block start, capped at the clipped block end — the pattern never loops
/// inside the block, notes past the window (silent tail, legacy notes)
/// never sound, and durations are clipped to the window (a zero duration
/// counts as one tick). A muted lane still contributes: the timeline
/// follows the lane the panel is meant to play along with. A missing
/// pattern or `lengthTicks <= 0` contributes nothing. Sorted by
/// `(startTick, noteId)`.
List<PlayAlongNote> playAlongMelodyNotes(
  SongwriterProjectSnapshot project, {
  int laneIndex = 0,
}) {
  final measureTicks = project.config.measureTicks;
  final byId = {for (final s in project.sections) s.id: s};
  final patterns = {for (final p in project.melodyPatterns) p.id: p};
  final out = <PlayAlongNote>[];
  for (final pass in expandSections(project.sections)) {
    final section = byId[pass.sectionId];
    if (section == null) continue;
    final lane = _laneOfKind(section, SongLaneKind.melody, laneIndex);
    if (lane == null) continue;
    for (final block in tileLaneBlocks(
      lane,
      sectionLengthBars: section.lengthBars,
    )) {
      final pattern = patterns[block.patternId];
      if (pattern == null || pattern.lengthTicks <= 0) continue;
      final clippedEnd = math.min(block.endBar, section.lengthBars);
      final startTick = (pass.globalStartBar + block.startBar) * measureTicks;
      final endTick = (pass.globalStartBar + clippedEnd) * measureTicks;
      final effectiveLengthTicks =
          melodyBarCount(pattern, measureTicks) * measureTicks;
      final playEndTick = math.min(endTick, startTick + effectiveLengthTicks);
      for (final note in pattern.notes) {
        if (note.startTick < 0 || note.startTick >= effectiveLengthTicks) {
          continue;
        }
        final tick = startTick + note.startTick;
        if (tick >= playEndTick) continue;
        out.add(
          PlayAlongNote(
            noteId: note.id,
            patternId: pattern.id,
            midiNote: note.midiNote,
            startTick: tick,
            endTick:
                tick +
                math.min(math.max(1, note.durationTicks), playEndTick - tick),
            sectionId: pass.sectionId,
            repeatIndex: pass.repeatIndex,
          ),
        );
      }
    }
  }
  out.sort((a, b) {
    final byTick = a.startTick.compareTo(b.startTick);
    return byTick != 0 ? byTick : a.noteId.compareTo(b.noteId);
  });
  return out;
}

/// Every hit the drum lane at [laneIndex] (among the section's Drum lanes)
/// sounds, in global expanded ticks.
///
/// As [playAlongMelodyNotes] for section/lane repeats, except that each
/// block tiles its drum pattern across the clipped block span, repeating
/// every `pattern.lengthTicks`, exactly as playback does. A muted lane
/// still contributes. A missing pattern or `lengthTicks <= 0` contributes
/// nothing. Sorted by `(tick, laneId)`.
List<PlayAlongDrumHit> playAlongDrumHits(
  SongwriterProjectSnapshot project, {
  int laneIndex = 0,
}) {
  final measureTicks = project.config.measureTicks;
  final byId = {for (final s in project.sections) s.id: s};
  final patterns = {for (final p in project.drumPatterns) p.id: p};
  // One hit per (tick, lane), as playback merges them into a set per tick.
  final byTickLane = <(int, DrumLaneId), PlayAlongDrumHit>{};
  for (final pass in expandSections(project.sections)) {
    final section = byId[pass.sectionId];
    if (section == null) continue;
    final lane = _laneOfKind(section, SongLaneKind.drum, laneIndex);
    if (lane == null) continue;
    for (final block in tileLaneBlocks(
      lane,
      sectionLengthBars: section.lengthBars,
    )) {
      final pattern = patterns[block.patternId];
      if (pattern == null || pattern.lengthTicks <= 0) continue;
      final clippedEnd = math.min(block.endBar, section.lengthBars);
      final startTick = (pass.globalStartBar + block.startBar) * measureTicks;
      final endTick = (pass.globalStartBar + clippedEnd) * measureTicks;
      for (
        var origin = 0;
        startTick + origin < endTick;
        origin += pattern.lengthTicks
      ) {
        for (final seq in pattern.lanes) {
          for (final t in seq.activeTicks) {
            final tick = startTick + origin + t;
            if (tick >= endTick) continue;
            byTickLane.putIfAbsent(
              (tick, seq.laneId),
              () => PlayAlongDrumHit(
                laneId: seq.laneId,
                tick: tick,
                patternId: pattern.id,
                sectionId: pass.sectionId,
                repeatIndex: pass.repeatIndex,
              ),
            );
          }
        }
      }
    }
  }
  final out = byTickLane.values.toList()
    ..sort((a, b) {
      final byTick = a.tick.compareTo(b.tick);
      return byTick != 0 ? byTick : a.laneId.index.compareTo(b.laneId.index);
    });
  return out;
}

/// Places every note of [pattern] on the fretboard described by [state],
/// in `(startTick, id)` order; the output always has `pattern.notes.length`
/// entries.
///
/// A saved position in [savedPositions] (the pattern's Guitar Pro
/// fingerings) wins when it is still valid for the note's true pitch under
/// [state]; an invalid one is discarded and recomputed, never shown at a
/// wrong pitch. Otherwise the choice is greedy over
/// `fretboardPositionsForMidi`, minimizing lexicographically: a string
/// already held by a simultaneous note, then a hand span over 4 frets
/// (open strings excluded) among simultaneous notes, then fret distance
/// from the previous note, then string distance from it; ties keep the
/// enumeration order of `fretboardPositionsForMidi`. Simultaneous notes
/// reuse a string only when every string is taken. A note outside the
/// playable range folds by the smallest octave shift that lands on the
/// board (ties toward the instrument's centre), reported through
/// [FittedFretboardNote.octaveShift]; no note is ever dropped.
List<FittedFretboardNote> fitFretboardPositions({
  required NotePattern pattern,
  required Map<String, FretboardNotePosition> savedPositions,
  required FretboardState state,
}) {
  final notes = [...pattern.notes]
    ..sort((a, b) {
      final byStart = a.startTick.compareTo(b.startTick);
      return byStart != 0 ? byStart : a.id.compareTo(b.id);
    });
  final placed = <({NotePatternNote note, FittedFretboardNote fitted})>[];
  for (final note in notes) {
    final saved = savedPositions[note.id];
    final FittedFretboardNote fitted;
    if (saved != null &&
        isValidFretboardNotePosition(
          midiNote: note.midiNote,
          position: saved,
          state: state,
        )) {
      fitted = FittedFretboardNote(
        noteId: note.id,
        midiNote: note.midiNote,
        displayedMidiNote: note.midiNote,
        position: saved,
      );
    } else {
      fitted = _fitNote(note, placed, state);
    }
    placed.add((note: note, fitted: fitted));
  }
  return [for (final entry in placed) entry.fitted];
}

/// The fitted note for [note]: candidates at the true pitch, else at the
/// smallest octave fold that has candidates, chosen by the greedy cost
/// over [placed] (earlier notes in `(startTick, id)` order).
FittedFretboardNote _fitNote(
  NotePatternNote note,
  List<({NotePatternNote note, FittedFretboardNote fitted})> placed,
  FretboardState state,
) {
  // The smallest fold magnitude with candidates wins; ±12k at the same
  // magnitude tie-breaks toward the centre of the instrument.
  int? chosenShift;
  List<FretboardNotePosition> candidates = const [];
  for (var k = 0; k <= 20 && chosenShift == null; k++) {
    final shifts = k == 0 ? const [0] : [-12 * k, 12 * k];
    final options = [
      for (final shift in shifts)
        (
          shift: shift,
          positions: fretboardPositionsForMidi(
            midiNote: note.midiNote + shift,
            state: state,
          ),
        ),
    ]..retainWhere((option) => option.positions.isNotEmpty);
    if (options.isEmpty) continue;
    var pick = options.first;
    if (options.length > 1) {
      final centre2 = _instrumentCentre2(state, note.midiNote);
      int distance(int displayed) => (2 * displayed - centre2).abs();
      if (distance(note.midiNote + options.last.shift) <
          distance(note.midiNote + pick.shift)) {
        pick = options.last;
      }
    }
    chosenShift = pick.shift;
    candidates = pick.positions;
  }

  if (chosenShift == null) {
    // No octave of this pitch class lands on the board (a fret count so
    // small that some pitch classes are unplayable at any octave). Show
    // the nearest playable position rather than dropping the note; its
    // displayed pitch is the one the position actually produces.
    final nearest = _nearestPosition(note.midiNote, state);
    return FittedFretboardNote(
      noteId: note.id,
      midiNote: note.midiNote,
      displayedMidiNote: nearest.displayedMidiNote,
      position: nearest.position,
    );
  }

  final start = note.startTick;
  final end = start + math.max(1, note.durationTicks);
  bool overlaps(NotePatternNote other) {
    final otherEnd = other.startTick + math.max(1, other.durationTicks);
    return other.startTick < end && start < otherEnd;
  }

  final simultaneous = [
    for (final entry in placed)
      if (overlaps(entry.note)) entry.fitted,
  ];
  final occupiedStrings = {
    for (final fitted in simultaneous) fitted.position.stringIndex,
  };
  final simultaneousFrets = [
    for (final fitted in simultaneous)
      if (fitted.position.fret != state.capo) fitted.position.fret,
  ];
  final previous = placed.isEmpty ? null : placed.last.fitted.position;

  var bestIndex = 0;
  (int, int, int, int) bestCost = (0, 0, 0, 0);
  for (var i = 0; i < candidates.length; i++) {
    final position = candidates[i];
    var spanExcess = 0;
    if (position.fret != state.capo && simultaneousFrets.isNotEmpty) {
      var low = position.fret;
      var high = position.fret;
      for (final fret in simultaneousFrets) {
        low = math.min(low, fret);
        high = math.max(high, fret);
      }
      spanExcess = math.max(0, high - low - 4);
    }
    final cost = (
      occupiedStrings.contains(position.stringIndex) ? 1 : 0,
      spanExcess,
      previous == null ? 0 : (position.fret - previous.fret).abs(),
      previous == null
          ? 0
          : (position.stringIndex - previous.stringIndex).abs(),
    );
    if (i == 0 || _compareCost(cost, bestCost) < 0) {
      bestCost = cost;
      bestIndex = i;
    }
  }
  return FittedFretboardNote(
    noteId: note.id,
    midiNote: note.midiNote,
    displayedMidiNote: note.midiNote + chosenShift,
    position: candidates[bestIndex],
  );
}

int _compareCost((int, int, int, int) a, (int, int, int, int) b) {
  var c = a.$1.compareTo(b.$1);
  if (c != 0) return c;
  c = a.$2.compareTo(b.$2);
  if (c != 0) return c;
  c = a.$3.compareTo(b.$3);
  if (c != 0) return c;
  return a.$4.compareTo(b.$4);
}

/// Twice the centre pitch of the playable range under [state], for
/// comparing fold distances; the note's own pitch when the tuning is
/// unknown (an equidistant tie then keeps the lower fold).
int _instrumentCentre2(FretboardState state, int midiNote) {
  final tuning = tunings[state.currentTuning];
  if (tuning == null || tuning.strings.isEmpty) return 2 * midiNote;
  var low = tuning.strings.first.midiNote;
  var high = low;
  for (final string in tuning.strings) {
    low = math.min(low, string.midiNote);
    high = math.max(high, string.midiNote);
  }
  return (low + state.capo) + (high + state.numFrets);
}

/// The playable position closest in pitch to [midiNote] (ties keep the
/// enumeration order: string, then fret).
({int displayedMidiNote, FretboardNotePosition position}) _nearestPosition(
  int midiNote,
  FretboardState state,
) {
  final tuning = tunings[state.currentTuning];
  if (tuning == null || tuning.strings.isEmpty) {
    return (
      displayedMidiNote: midiNote,
      position: FretboardNotePosition(stringIndex: 0, fret: state.capo),
    );
  }
  ({int displayedMidiNote, FretboardNotePosition position})? best;
  for (var s = 0; s < tuning.strings.length; s++) {
    for (var fret = state.capo; fret <= state.numFrets; fret++) {
      final displayed = tuning.strings[s].midiNote + fret;
      if (best == null ||
          (displayed - midiNote).abs() <
              (best.displayedMidiNote - midiNote).abs()) {
        best = (
          displayedMidiNote: displayed,
          position: FretboardNotePosition(stringIndex: s, fret: fret),
        );
      }
    }
  }
  if (best != null) return best;
  // Capo beyond the last fret: no playable cell exists to show.
  return (
    displayedMidiNote: tuning.strings.first.midiNote + state.capo,
    position: FretboardNotePosition(stringIndex: 0, fret: state.capo),
  );
}

/// The fret window a fretboard diagram shows for the fretted notes
/// sounding now: the first column is fret `capo + 1` (immediately right of
/// the nut at the capo), never the capo fret itself, so counting columns
/// from the nut always lands on the physical fret. [previous] is kept
/// while every sounding fret stays inside it and it is still valid under
/// [capo]/[numFrets]; otherwise the window re-forms around the sounding
/// frets (±3, at least five columns wide, widened toward higher frets
/// first and only then back toward `capo + 1`). A window that grew for a
/// wide chord is not shrunk again when the chord passes.
({int start, int end}) playAlongFretboardWindow({
  required int capo,
  required int numFrets,
  required Iterable<int> frettedFrets,
  ({int start, int end})? previous,
}) {
  final firstFret = capo + 1;
  final frets = [
    for (final fret in frettedFrets)
      if (fret > capo) fret,
  ];
  if (previous != null &&
      previous.start > capo &&
      previous.end <= numFrets &&
      frets.every((fret) => fret >= previous.start && fret <= previous.end)) {
    return previous;
  }
  final lo = frets.isEmpty ? firstFret : frets.reduce(math.min);
  final hi = frets.isEmpty ? firstFret : frets.reduce(math.max);
  var start = math.max(firstFret, lo - 3);
  var end = math.min(numFrets, hi + 3);
  while (end - start + 1 < 5 && end < numFrets) {
    end++;
  }
  while (end - start + 1 < 5 && start > firstFret) {
    start--;
  }
  if (end < start) end = start;
  return (start: start, end: end);
}

/// The 0-based column of [fret] in a window starting at [windowStart]:
/// column 0 is the first fret right of the nut, so a note at fret
/// `windowStart` sits immediately right of the nut.
int playAlongFretboardColumn({required int fret, required int windowStart}) =>
    fret - windowStart;
