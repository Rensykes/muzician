import 'package:flutter_test/flutter_test.dart';
import 'package:muzician/models/arrangement_content.dart';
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

  group('follow options, effective kind and views', () {
    SongSection rich(String id) => SongSection(
      id: id,
      lengthBars: 1,
      order: 0,
      lanes: [
        _harmony('$id-h', 0, 'C', instrument: HarmonyLaneInstrument.fretboard),
        SongLane(
          id: '$id-m',
          kind: SongLaneKind.melody,
          order: 1,
          label: 'Lead',
          blocks: const [SongBlock(id: 'mb', startBar: 0, spanBars: 1)],
        ),
        const SongLane(
          id: 'd',
          kind: SongLaneKind.drum,
          order: 2,
          blocks: [SongBlock(id: 'db', startBar: 0, spanBars: 1)],
        ),
        const SongLane(
          id: 's',
          kind: SongLaneKind.guitarStrum,
          order: 3,
          blocks: [SongBlock(id: 'sb', startBar: 0, spanBars: 1)],
        ),
        const SongLane(id: 'v', kind: SongLaneKind.save, order: 4),
        const SongLane(id: 'a', kind: SongLaneKind.audio, order: 5),
      ],
    );

    test('options cover melody, drum and harmony, never save or audio', () {
      final options = playAlongFollowOptions([
        rich('verse'),
      ], defaultInstrument: HarmonyLaneInstrument.fretboard);

      expect(
        [for (final o in options) (o.kind, o.index)],
        [
          (SongLaneKind.melody, 0),
          (SongLaneKind.drum, 0),
          (SongLaneKind.harmony, 0),
        ],
      );
      expect(options.first.label, 'Lead');
      expect(options.last.instrument, HarmonyLaneInstrument.fretboard);
    });

    test('a strum lane appears only when its anchor resolves', () {
      final anchored = SongSection(
        id: 'a',
        lengthBars: 1,
        order: 0,
        lanes: [
          _harmony('h', 0, 'C', instrument: HarmonyLaneInstrument.fretboard),
          const SongLane(
            id: 'strum',
            kind: SongLaneKind.guitarStrum,
            order: 1,
            anchorLaneId: 'h',
            blocks: [SongBlock(id: 'sb', startBar: 0, spanBars: 1)],
          ),
        ],
      );
      final options = playAlongFollowOptions([
        anchored,
      ], defaultInstrument: HarmonyLaneInstrument.fretboard);
      expect(options.map((o) => o.kind), contains(SongLaneKind.guitarStrum));

      final dangling = SongSection(
        id: 'b',
        lengthBars: 1,
        order: 0,
        lanes: const [
          SongLane(
            id: 'strum',
            kind: SongLaneKind.guitarStrum,
            order: 0,
            anchorLaneId: 'gone',
            blocks: [SongBlock(id: 'sb', startBar: 0, spanBars: 1)],
          ),
        ],
      );
      expect(
        playAlongFollowOptions([
          dangling,
        ], defaultInstrument: HarmonyLaneInstrument.fretboard),
        isEmpty,
      );
    });

    test('effective kind falls back Melody, Drum, Harmony, Strum', () {
      const melodyOnly = SongSection(
        id: 'm',
        lengthBars: 1,
        order: 0,
        lanes: [SongLane(id: 'm', kind: SongLaneKind.melody, order: 0)],
      );
      const drumOnly = SongSection(
        id: 'd',
        lengthBars: 1,
        order: 0,
        lanes: [SongLane(id: 'd', kind: SongLaneKind.drum, order: 0)],
      );
      HarmonyLaneInstrument inst = HarmonyLaneInstrument.fretboard;

      expect(
        effectivePlayAlongKind(
          [melodyOnly],
          SongLaneKind.harmony,
          defaultInstrument: inst,
        ),
        SongLaneKind.melody,
      );
      expect(
        effectivePlayAlongKind(
          [drumOnly],
          SongLaneKind.harmony,
          defaultInstrument: inst,
        ),
        SongLaneKind.drum,
      );
      // A stored kind that exists in the project still wins.
      expect(
        effectivePlayAlongKind(
          [rich('verse')],
          SongLaneKind.drum,
          defaultInstrument: inst,
        ),
        SongLaneKind.drum,
      );
      expect(
        effectivePlayAlongKind(
          const [],
          SongLaneKind.harmony,
          defaultInstrument: inst,
        ),
        isNull,
      );
    });

    test('views are filtered by lane kind', () {
      expect(playAlongViewsForKind(SongLaneKind.melody), [
        PlayAlongView.piano,
        PlayAlongView.fretboard,
        PlayAlongView.pianoRoll,
      ]);
      expect(playAlongViewsForKind(SongLaneKind.drum), [
        PlayAlongView.sequencer,
      ]);
      expect(playAlongViewsForKind(SongLaneKind.harmony), isEmpty);
      expect(playAlongViewsForKind(SongLaneKind.guitarStrum), isEmpty);
      expect(defaultPlayAlongView(SongLaneKind.melody), PlayAlongView.piano);
      expect(defaultPlayAlongView(SongLaneKind.drum), PlayAlongView.sequencer);
    });
  });

  group('strum and drum-at helpers', () {
    test('the strum timeline follows the anchor lane per section', () {
      final section = SongSection(
        id: 's',
        lengthBars: 2,
        order: 0,
        lanes: [
          SongLane(
            id: 'h',
            kind: SongLaneKind.harmony,
            order: 0,
            harmonyInstrument: HarmonyLaneInstrument.fretboard,
            blocks: const [
              SongBlock(
                id: 'c',
                startBar: 0,
                spanBars: 1,
                chordSymbol: 'C',
                chordNotes: ['C', 'E', 'G'],
              ),
              SongBlock(
                id: 'g',
                startBar: 1,
                spanBars: 1,
                chordSymbol: 'G',
                chordNotes: ['G', 'B', 'D'],
              ),
            ],
          ),
          const SongLane(
            id: 'strum',
            kind: SongLaneKind.guitarStrum,
            order: 1,
            anchorLaneId: 'h',
          ),
        ],
      );

      final timeline = playAlongStrumTimeline(
        [section],
        measureTicks: 16,
        defaultInstrument: HarmonyLaneInstrument.fretboard,
      );

      expect(timeline.map((c) => c.block.chordSymbol), ['C', 'G']);
      expect(timeline.map((c) => c.startTick), [0, 16]);
      expect(timeline.every((c) => c.lane.id == 'h'), isTrue);
    });

    SongwriterProjectSnapshot drumProject() => SongwriterProjectSnapshot(
      config: const SongwriterConfig(tempo: 120, beatsPerBar: 4, beatUnit: 4),
      sections: const [
        SongSection(
          id: 's',
          lengthBars: 4,
          order: 0,
          lanes: [
            SongLane(
              id: 'd',
              kind: SongLaneKind.drum,
              order: 0,
              blocks: [
                SongBlock(
                  id: 'db',
                  startBar: 0,
                  spanBars: 2,
                  patternId: 'beat',
                ),
              ],
            ),
          ],
        ),
      ],
      drumPatterns: [
        const DrumPattern(
          id: 'beat',
          name: 'beat',
          lengthTicks: 16,
          lanes: [
            DrumLaneSequence(laneId: DrumLaneId.kick, activeTicks: [0]),
          ],
        ),
      ],
    );

    test('drum sequencer resolves the block pattern and modulo column', () {
      final project = drumProject();

      final atZero = playAlongDrumSequencerAt(project, 0);
      expect(atZero?.pattern.id, 'beat');
      expect(atZero?.column, 0);

      // Tick 18 is inside the second pattern tile of the block.
      expect(playAlongDrumSequencerAt(project, 18)?.column, 2);

      // Past the block (which spans the first two bars) there is no grid.
      expect(playAlongDrumSequencerAt(project, 40), isNull);
    });
  });
}
