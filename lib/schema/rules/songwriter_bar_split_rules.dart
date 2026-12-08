/// A Writer bar that holds several chords, as slots along its beats: what the
/// bar cell, the chord preview and play along draw so a split bar reads like a
/// lead sheet, each chord as wide as it lasts.
library;

import 'dart:math' as math;

import '../../models/songwriter.dart';

/// One stretch of a split bar, in block-local ticks. [segment] is null for a
/// stretch no chord covers (a gap before or between imported chords).
class BarChordSlot {
  const BarChordSlot({required this.start, required this.span, this.segment});

  final int start;
  final int span;
  final ChordSegment? segment;

  int get end => start + span;
}

/// The slots of [block] over its first [totalTicks]: its sub-bar chords in
/// start order, clipped to the visible length, with the uncovered stretches
/// as empty slots. Empty when the block holds fewer than two chords.
List<BarChordSlot> barChordSlots(SongBlock block, int totalTicks) {
  if (block.chordSegments.length < 2 || totalTicks <= 0) return const [];
  final segments = [...block.chordSegments]
    ..sort((a, b) => a.startTick.compareTo(b.startTick));
  final slots = <BarChordSlot>[];
  var cursor = 0;
  for (final segment in segments) {
    final start = segment.startTick.clamp(0, totalTicks);
    final end = (segment.startTick + segment.spanTicks).clamp(
      start,
      totalTicks,
    );
    if (start >= totalTicks || end <= cursor) continue;
    final from = start < cursor ? cursor : start;
    if (from > cursor) {
      slots.add(BarChordSlot(start: cursor, span: from - cursor));
    }
    slots.add(BarChordSlot(start: from, span: end - from, segment: segment));
    cursor = end;
  }
  if (cursor < totalTicks && slots.isNotEmpty) {
    slots.add(BarChordSlot(start: cursor, span: totalTicks - cursor));
  }
  return slots;
}

/// Index of the slot sounding at block-local [tick], or null outside them.
int? barChordSlotAt(List<BarChordSlot> slots, int tick) {
  for (var i = 0; i < slots.length; i++) {
    if (tick >= slots[i].start && tick < slots[i].end) return i;
  }
  return null;
}

/// The beat a block-local [tick] falls on within its bar, from 1: `3`, or
/// `2.5` for an off-beat start.
String barBeatLabel(
  int tick, {
  required int beatTicks,
  required int measureTicks,
}) {
  if (beatTicks <= 0 || measureTicks <= 0) return '1';
  final beat = (tick % measureTicks) / beatTicks + 1;
  return beat == beat.roundToDouble()
      ? beat.toInt().toString()
      : beat.toStringAsFixed(2).replaceFirst(RegExp(r'0+$'), '');
}

/// How long [ticks] last, in beats: `2 beats`, `1 beat`, `1.5 beats`.
String beatCountLabel(int ticks, {required int beatTicks}) {
  if (beatTicks <= 0) return '';
  final beats = ticks / beatTicks;
  final number = beats == beats.roundToDouble()
      ? beats.toInt().toString()
      : beats.toStringAsFixed(2).replaceFirst(RegExp(r'0+$'), '');
  return '$number ${beats == 1 ? 'beat' : 'beats'}';
}

/// Most groupings [barSplitPatterns] offers for one bar.
const int kMaxBarSplitPatterns = 8;

/// The ways a bar of [beatsPerBar] beats can be split into chords, as beats
/// per chord: an even split first, then fewer chords before more, longer
/// first chords before shorter. Up to four beats every grouping is offered
/// (4/4: 2+2, 3+1, 1+3, 2+1+1, 1+2+1, 1+1+2, 1+1+1+1); longer bars keep
/// parts of at least two beats and the first [kMaxBarSplitPatterns].
List<List<int>> barSplitPatterns(int beatsPerBar) {
  if (beatsPerBar < 2) return const [];
  final minPart = beatsPerBar <= 4 ? 1 : 2;
  final maxParts = beatsPerBar <= 4 ? beatsPerBar : 4;
  final out = <List<int>>[];
  void build(List<int> prefix, int left) {
    if (left == 0) {
      if (prefix.length >= 2) out.add(List.unmodifiable(prefix));
      return;
    }
    if (prefix.length == maxParts) return;
    for (var part = left; part >= minPart; part--) {
      build([...prefix, part], left - part);
    }
  }

  build(const [], beatsPerBar);
  bool even(List<int> parts) => parts.every((part) => part == parts.first);
  int compare(List<int> a, List<int> b) {
    if (a.length != b.length) return a.length.compareTo(b.length);
    if (even(a) != even(b)) return even(a) ? -1 : 1;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return b[i].compareTo(a[i]);
    }
    return 0;
  }

  out.sort(compare);
  return out.take(kMaxBarSplitPatterns).toList();
}

/// The grouping a split bar uses now, in whole beats, or null when a chord
/// starts or ends off the beat.
List<int>? barSplitPatternOf(
  List<BarChordSlot> slots, {
  required int beatTicks,
}) {
  if (slots.length < 2 || beatTicks <= 0) return null;
  final beats = <int>[];
  for (final slot in slots) {
    if (slot.span % beatTicks != 0 || slot.start % beatTicks != 0) return null;
    beats.add(slot.span ~/ beatTicks);
  }
  return beats;
}

/// The grouping every bar of [block] uses, in whole beats, when all its bars
/// are split the same way and no chord crosses a bar line; else null.
List<int>? blockSplitPatternOf(
  SongBlock block, {
  required int beatTicks,
  required int measureTicks,
}) {
  if (measureTicks <= 0 || block.spanBars < 1) return null;
  final slots = barChordSlots(block, block.spanBars * measureTicks);
  if (slots.isEmpty) return null;
  List<int>? pattern;
  for (var bar = 0; bar < block.spanBars; bar++) {
    final from = bar * measureTicks;
    final to = from + measureTicks;
    final inBar = [
      for (final slot in slots)
        if (slot.start >= from && slot.start < to) slot,
    ];
    if (inBar.any((slot) => slot.end > to)) return null;
    final beats = barSplitPatternOf([
      for (final slot in inBar)
        BarChordSlot(start: slot.start - from, span: slot.span),
    ], beatTicks: beatTicks);
    if (beats == null) return null;
    if (pattern != null && !_sameInts(pattern, beats)) return null;
    pattern = beats;
  }
  return pattern;
}

bool _sameInts(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// True when [segment] only holds the chord of [previous] on: back to back
/// inside one bar, with the same chord and pitches. Playback does not strike
/// it again and play along does not announce it, so splitting a bar changes
/// nothing until a part's chord changes. A chord repeated on a new bar is
/// struck again, as a whole-bar chord is.
bool continuesPreviousChord(
  ChordSegment? previous,
  ChordSegment segment, {
  required int measureTicks,
}) {
  if (previous == null) return false;
  if (previous.startTick + previous.spanTicks != segment.startTick) {
    return false;
  }
  if (measureTicks > 0 && segment.startTick % measureTicks == 0) return false;
  return previous.chordSymbol == segment.chordSymbol &&
      previous.chordRootPc == segment.chordRootPc &&
      previous.chordQuality == segment.chordQuality &&
      _sameInts(previous.midiNotes, segment.midiNotes);
}

/// [segments] after a time-signature change: each keeps its bar and the beat
/// it starts on, a part ending on a bar line still ends on it (so the last
/// part of a bar grows or shrinks with the bar), and a part that would start
/// past the new bar end is dropped. A part ending mid-bar, such as an imported
/// chord before a silent tail, keeps its length in beats.
List<ChordSegment> remapSegmentsForMeter(
  List<ChordSegment> segments, {
  required int oldBeatTicks,
  required int oldMeasureTicks,
  required int newBeatTicks,
  required int newMeasureTicks,
}) {
  if (oldBeatTicks <= 0 ||
      oldMeasureTicks <= 0 ||
      newBeatTicks <= 0 ||
      newMeasureTicks <= 0) {
    return segments;
  }
  int map(int tick) {
    final bar = tick ~/ oldMeasureTicks;
    final within = tick % oldMeasureTicks;
    final scaled = within * newBeatTicks ~/ oldBeatTicks;
    return bar * newMeasureTicks + math.min(scaled, newMeasureTicks);
  }

  final sorted = [...segments]
    ..sort((a, b) => a.startTick.compareTo(b.startTick));
  final out = <ChordSegment>[];
  for (final segment in sorted) {
    final start = map(segment.startTick);
    final end = map(segment.startTick + segment.spanTicks);
    // A start clamped to the bar end belongs to no beat of the new bar.
    if (end <= start ||
        start % newMeasureTicks == 0 &&
            segment.startTick % oldMeasureTicks != 0) {
      continue;
    }
    out.add(segment.copyWith(startTick: start, spanTicks: end - start));
  }
  return out;
}
