/// A Writer bar that holds several chords, as slots along its beats: what the
/// bar cell, the chord preview and play along draw so a split bar reads like a
/// lead sheet, each chord as wide as it lasts.
library;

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
