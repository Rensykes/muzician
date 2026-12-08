import 'package:flutter_test/flutter_test.dart';
import 'package:muzician/models/songwriter.dart';
import 'package:muzician/schema/rules/songwriter_bar_split_rules.dart';

ChordSegment _segment(String id, int start, int span) =>
    ChordSegment(id: id, startTick: start, spanTicks: span, chordSymbol: id);

SongBlock _block(List<ChordSegment> segments, {int spanBars = 1}) => SongBlock(
  id: 'b',
  startBar: 0,
  spanBars: spanBars,
  chordSegments: segments,
);

void main() {
  test('a bar with one chord or none has no slots', () {
    expect(barChordSlots(_block(const []), 16), isEmpty);
    expect(barChordSlots(_block([_segment('C', 0, 16)]), 16), isEmpty);
  });

  test('slots follow start order and keep each chord length', () {
    final slots = barChordSlots(
      _block([_segment('E', 12, 4), _segment('C', 0, 8), _segment('D', 8, 4)]),
      16,
    );
    expect(
      [for (final s in slots) (s.segment?.id, s.start, s.span)],
      [('C', 0, 8), ('D', 8, 4), ('E', 12, 4)],
    );
  });

  test('uncovered stretches become empty slots', () {
    final slots = barChordSlots(
      _block([_segment('C', 4, 4), _segment('D', 10, 2)]),
      16,
    );
    expect(
      [for (final s in slots) (s.segment?.id, s.start, s.span)],
      [(null, 0, 4), ('C', 4, 4), (null, 8, 2), ('D', 10, 2), (null, 12, 4)],
    );
  });

  test('chords are clipped to the visible length and overlaps trimmed', () {
    final slots = barChordSlots(
      _block([
        _segment('C', 0, 10),
        _segment('D', 8, 8),
        _segment('E', 20, 4),
      ], spanBars: 2),
      16,
    );
    expect(
      [for (final s in slots) (s.segment?.id, s.start, s.span)],
      [('C', 0, 10), ('D', 10, 6)],
    );
  });

  test('the sounding slot is found by block-local tick', () {
    final slots = barChordSlots(
      _block([_segment('C', 0, 8), _segment('D', 8, 4), _segment('E', 12, 4)]),
      16,
    );
    expect(barChordSlotAt(slots, 0), 0);
    expect(barChordSlotAt(slots, 7), 0);
    expect(barChordSlotAt(slots, 8), 1);
    expect(barChordSlotAt(slots, 15), 2);
    expect(barChordSlotAt(slots, 16), isNull);
  });

  test('beat labels read like the bar', () {
    expect(barBeatLabel(0, beatTicks: 4, measureTicks: 16), '1');
    expect(barBeatLabel(8, beatTicks: 4, measureTicks: 16), '3');
    expect(barBeatLabel(6, beatTicks: 4, measureTicks: 16), '2.5');
    expect(barBeatLabel(20, beatTicks: 4, measureTicks: 16), '2');
    expect(beatCountLabel(8, beatTicks: 4), '2 beats');
    expect(beatCountLabel(4, beatTicks: 4), '1 beat');
    expect(beatCountLabel(6, beatTicks: 4), '1.5 beats');
  });

  test('a bar splits into the groupings of its time signature', () {
    expect(barSplitPatterns(4), [
      [2, 2],
      [3, 1],
      [1, 3],
      [2, 1, 1],
      [1, 2, 1],
      [1, 1, 2],
      [1, 1, 1, 1],
    ]);
    expect(barSplitPatterns(3), [
      [2, 1],
      [1, 2],
      [1, 1, 1],
    ]);
    expect(barSplitPatterns(2), [
      [1, 1],
    ]);
    // Longer bars keep parts of at least two beats (6/8: dotted quarters).
    expect(barSplitPatterns(6), [
      [3, 3],
      [4, 2],
      [2, 4],
      [2, 2, 2],
    ]);
    expect(barSplitPatterns(12), hasLength(kMaxBarSplitPatterns));
    expect(barSplitPatterns(1), isEmpty);
  });

  test('the grouping in use is read back in whole beats', () {
    final slots = barChordSlots(
      _block([_segment('C', 0, 8), _segment('D', 8, 4), _segment('E', 12, 4)]),
      16,
    );
    expect(barSplitPatternOf(slots, beatTicks: 4), [2, 1, 1]);
    final offBeat = barChordSlots(
      _block([_segment('C', 0, 6), _segment('D', 6, 10)]),
      16,
    );
    expect(barSplitPatternOf(offBeat, beatTicks: 4), isNull);
  });
}
