/// Going on with a pattern from the middle of it.
///
/// A rhythm or drum block repeats its pattern from its own first bar. When an
/// operation cuts the block, what follows the cut becomes a block of its own,
/// and has to go on from the bar the pattern had reached.
library;

import '../../models/songwriter.dart';

/// Bars `[startBar, endBar)` of a block that was cut. [offset] is the tick of
/// the pattern they start on; at 0 they can play the pattern as it is.
typedef PatternPart = ({int startBar, int endBar, int offset});

/// How the bars `[fromBar, endBar)` of a block that starts at [blockStartBar]
/// play on by themselves: first the rest of the pass [fromBar] falls in, then
/// the pattern from its start again.
List<PatternPart> patternPartsFrom(
  int fromBar, {
  required int blockStartBar,
  required int endBar,
  required int lengthTicks,
  required int measureTicks,
}) {
  final offset = lengthTicks <= 0
      ? 0
      : (fromBar - blockStartBar) * measureTicks % lengthTicks;
  if (offset == 0) return [(startBar: fromBar, endBar: endBar, offset: 0)];
  final leftTicks = lengthTicks - offset;
  final nextPass = fromBar + leftTicks ~/ measureTicks;
  // A pattern from another meter can end inside a bar, where no block can
  // start; the first part then plays on.
  if (leftTicks % measureTicks != 0 || nextPass >= endBar) {
    return [(startBar: fromBar, endBar: endBar, offset: offset)];
  }
  return [
    (startBar: fromBar, endBar: nextPass, offset: offset),
    (startBar: nextPass, endBar: endBar, offset: 0),
  ];
}

/// [pattern] turned to start [offset] ticks later, with the strokes before
/// that at its end. It keeps its length and has no id yet.
GuitarStrumPattern turnedStrumPattern(
  GuitarStrumPattern pattern,
  int offset, {
  required int measureTicks,
}) {
  final length = pattern.lengthTicks;
  return pattern.copyWith(
    id: '',
    name: _turnedName(pattern, offset, measureTicks),
    events: [
      for (final event in pattern.events)
        if (event.tick >= 0 && event.tick < length)
          event.copyWith(tick: (event.tick - offset) % length),
    ]..sort((a, b) => a.tick.compareTo(b.tick)),
  );
}

/// `Folk from bar 2`; turning that one back to its first bar gives `Folk`.
String _turnedName(GuitarStrumPattern pattern, int offset, int measureTicks) {
  if (offset % measureTicks != 0 || pattern.lengthTicks % measureTicks != 0) {
    return '${pattern.name} (shifted)';
  }
  final turned = RegExp(r'^(.+) from bar (\d+)$').firstMatch(pattern.name);
  final name = turned?[1] ?? pattern.name;
  final startBar = int.parse(turned?[2] ?? '1') - 1;
  final bar =
      (startBar + offset ~/ measureTicks) %
      (pattern.lengthTicks ~/ measureTicks);
  return bar == 0 ? name : '$name from bar ${bar + 1}';
}

/// Whether [a] and [b] have the same name, length and strokes.
bool sameStrumPattern(GuitarStrumPattern a, GuitarStrumPattern b) {
  if (a.name != b.name ||
      a.lengthTicks != b.lengthTicks ||
      a.events.length != b.events.length) {
    return false;
  }
  List<(int, GuitarStrumDirection)> strokes(GuitarStrumPattern pattern) =>
      [for (final event in pattern.events) (event.tick, event.direction)]
        ..sort((x, y) => x.$1.compareTo(y.$1));
  final (left, right) = (strokes(a), strokes(b));
  return left.indexed.every((entry) => entry.$2 == right[entry.$1]);
}

/// [block] with [patternId] as content of its own: the save it was linked to
/// holds the pattern it had, and other placements may share it.
SongBlock blockWithOwnPattern(SongBlock block, String patternId) => block
    .copyWith(patternId: patternId, clearSaveId: true, clearEmbedded: true);
