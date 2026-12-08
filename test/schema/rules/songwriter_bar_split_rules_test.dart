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

  test('a block of several bars reads back the grouping all bars share', () {
    final block = _block([
      _segment('C', 0, 8),
      _segment('D', 8, 8),
      _segment('E', 16, 8),
      _segment('F', 24, 8),
    ], spanBars: 2);
    expect(blockSplitPatternOf(block, beatTicks: 4, measureTicks: 16), [2, 2]);
    final mixed = _block([
      _segment('C', 0, 8),
      _segment('D', 8, 8),
      _segment('E', 16, 16),
    ], spanBars: 2);
    // The second bar holds one chord: the bars are not split the same way.
    expect(blockSplitPatternOf(mixed, beatTicks: 4, measureTicks: 16), isNull);
    final crossing = _block([
      _segment('C', 0, 24),
      _segment('D', 24, 8),
    ], spanBars: 2);
    expect(
      blockSplitPatternOf(crossing, beatTicks: 4, measureTicks: 16),
      isNull,
    );
  });

  test('a repeated chord is held inside a bar and struck on a new one', () {
    const c1 = ChordSegment(
      id: '1',
      startTick: 0,
      spanTicks: 8,
      chordSymbol: 'C',
      midiNotes: [48, 52, 55],
    );
    final c2 = c1.copyWith(startTick: 8, spanTicks: 8);
    final c3 = c1.copyWith(startTick: 16, spanTicks: 8);
    final g = c1.copyWith(startTick: 8, chordSymbol: 'G', midiNotes: [43]);
    expect(continuesPreviousChord(null, c1, measureTicks: 16), isFalse);
    expect(continuesPreviousChord(c1, c2, measureTicks: 16), isTrue);
    expect(continuesPreviousChord(c2, c3, measureTicks: 16), isFalse);
    expect(continuesPreviousChord(c1, g, measureTicks: 16), isFalse);
    // Not back to back: a gap between them is struck again.
    expect(
      continuesPreviousChord(c1.copyWith(spanTicks: 4), c2, measureTicks: 16),
      isFalse,
    );
  });

  test('a new time signature keeps each part on its beat', () {
    List<(String?, int, int)> remap(
      List<ChordSegment> segments, {
      required int oldBeats,
      required int newBeats,
      int oldUnitTicks = 4,
      int newUnitTicks = 4,
    }) => [
      for (final s in remapSegmentsForMeter(
        segments,
        oldBeatTicks: oldUnitTicks,
        oldMeasureTicks: oldBeats * oldUnitTicks,
        newBeatTicks: newUnitTicks,
        newMeasureTicks: newBeats * newUnitTicks,
      ))
        (s.chordSymbol, s.startTick, s.spanTicks),
    ];
    final split = [
      _segment('C', 0, 8),
      _segment('D', 8, 4),
      _segment('E', 12, 4),
    ];
    // 4/4 to 3/4: the part on beat 4 is dropped, beat 3 ends the bar.
    expect(remap(split, oldBeats: 4, newBeats: 3), [('C', 0, 8), ('D', 8, 4)]);
    // 4/4 to 5/4: the last part grows to the new bar end.
    expect(remap(split, oldBeats: 4, newBeats: 5), [
      ('C', 0, 8),
      ('D', 8, 4),
      ('E', 12, 8),
    ]);
    // A chord that ends mid-bar (a silent tail) keeps its length.
    expect(remap([_segment('C', 0, 8)], oldBeats: 4, newBeats: 6), [
      ('C', 0, 8),
    ]);
    // Bars keep their own parts across a two-bar block.
    expect(
      remap(
        [_segment('C', 0, 8), _segment('D', 8, 8), _segment('E', 16, 16)],
        oldBeats: 4,
        newBeats: 3,
      ),
      [('C', 0, 8), ('D', 8, 4), ('E', 12, 12)],
    );
    // 4/4 to 6/8: beats stay beats, in eighth-note ticks.
    expect(remap(split, oldBeats: 4, newBeats: 6, newUnitTicks: 2), [
      ('C', 0, 4),
      ('D', 4, 2),
      ('E', 6, 6),
    ]);
  });
}
