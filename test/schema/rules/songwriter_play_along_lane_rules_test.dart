import 'package:flutter_test/flutter_test.dart';
import 'package:muzician/models/harmony_lane_instrument.dart';
import 'package:muzician/models/songwriter.dart';
import 'package:muzician/schema/rules/songwriter_play_along_rules.dart';

SongBlock _chord(String id, String symbol) => SongBlock(
  id: id,
  startBar: 0,
  spanBars: 1,
  chordSymbol: symbol,
  chordNotes: const ['C', 'E', 'G'],
);

SongLane _harmony(
  String id,
  int order,
  String symbol, {
  String? label,
  HarmonyLaneInstrument? instrument,
}) => SongLane(
  id: id,
  kind: SongLaneKind.harmony,
  order: order,
  label: label,
  harmonyInstrument: instrument,
  blocks: [_chord('$id-b', symbol)],
);

void main() {
  final verse = SongSection(
    id: 'verse',
    lengthBars: 1,
    order: 0,
    lanes: [
      _harmony('g', 0, 'C', instrument: HarmonyLaneInstrument.fretboard),
      const SongLane(id: 'drums', kind: SongLaneKind.drum, order: 1),
      _harmony(
        'k',
        2,
        'Am',
        label: 'Keys',
        instrument: HarmonyLaneInstrument.piano,
      ),
    ],
  );
  final chorus = SongSection(
    id: 'chorus',
    lengthBars: 1,
    order: 1,
    lanes: [
      _harmony('g2', 0, 'G', instrument: HarmonyLaneInstrument.fretboard),
    ],
  );

  test(
    'each section follows its lane at the chosen position, or its primary',
    () {
      expect(playAlongLane(verse, 0)?.id, 'g');
      expect(playAlongLane(verse, 1)?.id, 'k');
      expect(playAlongLane(chorus, 1)?.id, 'g2');
      expect(
        playAlongLane(
          const SongSection(id: 'x', lengthBars: 1, order: 2, lanes: []),
          0,
        ),
        isNull,
      );

      final timeline = playAlongTimeline(
        [verse, chorus],
        measureTicks: 16,
        harmonyLaneIndex: 1,
      );
      expect(timeline.map((c) => c.block.chordSymbol), ['Am', 'G']);
      expect(timeline.map((c) => c.lane.id), ['k', 'g2']);
    },
  );

  test('lane options are named by position, with their instrument', () {
    final options = playAlongLaneOptions([
      verse,
      chorus,
    ], defaultInstrument: HarmonyLaneInstrument.fretboard);
    expect(
      [for (final o in options) (o.index, o.label, o.instrument)],
      [
        (0, 'Harmony', HarmonyLaneInstrument.fretboard),
        (1, 'Keys', HarmonyLaneInstrument.piano),
      ],
    );

    // Sections that name or voice the same position differently fall back.
    final bridge = SongSection(
      id: 'bridge',
      lengthBars: 1,
      order: 2,
      lanes: [
        _harmony('a', 0, 'F', instrument: HarmonyLaneInstrument.fretboard),
        _harmony(
          'b',
          1,
          'F',
          label: 'Pad',
          instrument: HarmonyLaneInstrument.fretboard,
        ),
      ],
    );
    final mixed = playAlongLaneOptions([
      verse,
      bridge,
    ], defaultInstrument: HarmonyLaneInstrument.fretboard);
    expect(mixed[1].label, 'Harmony 2');
    expect(mixed[1].instrument, isNull);
  });
}
