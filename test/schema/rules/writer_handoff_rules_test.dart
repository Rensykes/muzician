import 'package:flutter_test/flutter_test.dart';
import 'package:muzician/models/harmony_lane_instrument.dart';
import 'package:muzician/models/songwriter.dart';
import 'package:muzician/schema/rules/writer_handoff_rules.dart';

SongSection _section(List<SongLane> lanes, {int bars = 4}) =>
    SongSection(id: 'section', lengthBars: bars, order: 0, lanes: lanes);

SongLane _lane(
  List<(int, int)> blocks, {
  int repeat = 1,
  HarmonyLaneInstrument? instrument,
  SongLaneKind kind = SongLaneKind.harmony,
}) => SongLane(
  id: 'lane',
  kind: kind,
  order: 0,
  repeat: repeat,
  harmonyInstrument: instrument,
  blocks: [
    for (final (start, span) in blocks)
      SongBlock(id: 'b$start', startBar: start, spanBars: span),
  ],
);

void main() {
  test('a bar is taken by the block over it, repeats included', () {
    final lane = _lane([(0, 1), (1, 1)], repeat: 2);
    final section = _section([lane], bars: 6);
    expect(placementAtBar(section, lane, 1)?.id, 'b1');
    final copy = placementAtBar(section, lane, 3)!;
    expect((copy.id, copy.startBar), ('b1', 3));
    expect(placementAtBar(section, lane, 4), isNull);
    expect(placementAtBar(section, null, 0), isNull);
  });

  test('the first free bar is looked for onwards, then from the start', () {
    final lane = _lane([(1, 2)]);
    final section = _section([lane]);
    expect(firstFreeBar(section, lane), 0);
    expect(firstFreeBar(section, lane, from: 1), 3);
    // A section made shorter since then.
    expect(firstFreeBar(section, lane, from: 9), 3);
    final last = _lane([(2, 2)]);
    expect(firstFreeBar(_section([last]), last, from: 2), 0);
    final full = _lane([(0, 4)]);
    expect(firstFreeBar(_section([full]), full), isNull);
    expect(firstFreeBar(section, null, from: 2), 2);
  });

  test('an idea of several bars needs them all free, in a row', () {
    final lane = _lane([(2, 1), (5, 1)]);
    final section = _section([lane], bars: 10);
    expect(firstFreeBar(section, lane, spanBars: 2), 0);
    expect(firstFreeBar(section, lane, spanBars: 3), 6);
    expect(firstFreeBar(section, lane, from: 1, spanBars: 2), 3);
    // Bars at the end and at the start are not in a row.
    expect(firstFreeBar(section, lane, from: 9, spanBars: 2), 0);
    expect(firstFreeBar(section, lane, spanBars: 5), isNull);
    expect(firstFreeBar(section, null, spanBars: 10), 0);
    expect(firstFreeBar(section, null, spanBars: 11), isNull);
    // The first block in the way is the one to name.
    expect(placementAtBar(section, lane, 1, spanBars: 5)?.id, 'b2');
    expect(placementAtBar(section, lane, 3, spanBars: 2), isNull);
    expect(canPlaceAt(section, lane, 6, spanBars: 4), isTrue);
    expect(canPlaceAt(section, lane, 7, spanBars: 4), isFalse);
  });

  test('a melody cannot move the copies of a track that repeats', () {
    final lane = _lane([(0, 2)], repeat: 2, kind: SongLaneKind.melody);
    final section = _section([lane], bars: 8);
    expect(placementAtBar(section, lane, 4, spanBars: 2), isNull);
    expect(canPlaceAt(section, lane, 4, spanBars: 2), isFalse);
    expect(firstFreeBar(section, lane, spanBars: 2), isNull);
    final once = _lane([(0, 2)], kind: SongLaneKind.melody);
    expect(firstFreeBar(_section([once], bars: 8), once, spanBars: 2), 2);
  });

  test('a rhythm needs guitar chords to play', () {
    const guitar = HarmonyLaneInstrument.fretboard;
    const piano = HarmonyLaneInstrument.piano;
    expect(canStartGuitarStrumLane(null, projectDefault: guitar), isTrue);
    expect(canStartGuitarStrumLane(null, projectDefault: piano), isFalse);
    final guitars = _section([_lane(const [], instrument: guitar)]);
    final pianos = _section([_lane(const [], instrument: piano)]);
    expect(canStartGuitarStrumLane(guitars, projectDefault: piano), isTrue);
    expect(canStartGuitarStrumLane(pianos, projectDefault: guitar), isFalse);
    expect(
      canStartGuitarStrumLane(_section(const []), projectDefault: guitar),
      isFalse,
    );
  });
}
