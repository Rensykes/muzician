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
      SongLane? at(SongSection section, int index) =>
          playAlongLane(section, SongLaneKind.harmony, index);
      expect(at(verse, 0)?.id, 'g');
      expect(at(verse, 1)?.id, 'k');
      expect(at(chorus, 1)?.id, 'g2');
      expect(
        at(const SongSection(id: 'x', lengthBars: 1, order: 2, lanes: []), 0),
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

  test('a followed track leaves the sections without it empty', () {
    expect(
      playAlongLane(verse, SongLaneKind.harmony, 0, trackId: 'k')?.id,
      'k',
    );
    expect(
      playAlongLane(chorus, SongLaneKind.harmony, 1, trackId: 'k'),
      isNull,
    );
    expect(
      [
        for (final chord in playAlongTimeline(
          [verse, chorus],
          measureTicks: 16,
          trackId: 'k',
        ))
          chord.block.chordSymbol,
      ],
      ['Am'],
    );
  });

  test('options are the tracks of the song, named and counted there', () {
    SongLane chords(
      String id,
      String trackId, {
      String? label,
      HarmonyLaneInstrument instrument = HarmonyLaneInstrument.fretboard,
    }) => _harmony(
      id,
      0,
      'C',
      label: label,
      instrument: instrument,
    ).copyWith(trackId: trackId);
    final options = playAlongFollowOptions([
      SongSection(
        id: 'a',
        lengthBars: 1,
        order: 0,
        lanes: [chords('a1', 'one'), chords('a2', 'two')],
      ),
      SongSection(
        id: 'b',
        lengthBars: 1,
        order: 1,
        lanes: [
          // Only the second of the two, then a third with a name.
          chords('b2', 'two', instrument: HarmonyLaneInstrument.piano),
          chords('b3', 'three', label: 'Keys'),
        ],
      ),
    ], defaultInstrument: HarmonyLaneInstrument.fretboard);
    expect(
      [for (final o in options) (o.index, o.trackId, o.label, o.instrument)],
      [
        (0, 'one', 'Chords', HarmonyLaneInstrument.fretboard),
        // Sections that play it on different instruments name none.
        (1, 'two', 'Chords 2', null),
        (2, 'three', 'Keys', HarmonyLaneInstrument.fretboard),
      ],
    );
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

    test('a rhythm is no entry of its own, with or without chords', () {
      SongSection section(List<SongLane> lanes) =>
          SongSection(id: 'a', lengthBars: 1, order: 0, lanes: lanes);
      SongLane strum(String anchor) => SongLane(
        id: 'strum',
        kind: SongLaneKind.guitarStrum,
        order: 1,
        anchorLaneId: anchor,
        blocks: const [SongBlock(id: 'sb', startBar: 0, spanBars: 1)],
      );
      List<SongLaneKind> kinds(List<SongLane> lanes) => [
        for (final option in playAlongFollowOptions([
          section(lanes),
        ], defaultInstrument: HarmonyLaneInstrument.fretboard))
          option.kind,
      ];
      expect(
        kinds([
          _harmony('h', 0, 'C', instrument: HarmonyLaneInstrument.fretboard),
          strum('h'),
        ]),
        [SongLaneKind.harmony],
      );
      expect(kinds([strum('gone')]), isEmpty);
    });

    test('what is followed falls back to Melody, Drum, then Harmony', () {
      PlayAlongFollowed? followed(
        List<SongSection> sections, {
        SongLaneKind kind = SongLaneKind.harmony,
        int index = 0,
        String? trackId,
      }) => playAlongFollowed(
        playAlongFollowOptions(
          sections,
          defaultInstrument: HarmonyLaneInstrument.fretboard,
        ),
        kind: kind,
        index: index,
        trackId: trackId,
      );
      SongSection of(String id, SongLaneKind kind) => SongSection(
        id: id,
        lengthBars: 1,
        order: 0,
        lanes: [SongLane(id: id, kind: kind, order: 0)],
      );
      final melody = of('m', SongLaneKind.melody);
      final drums = of('d', SongLaneKind.drum);

      expect(followed([melody, drums]), (
        kind: SongLaneKind.melody,
        index: 0,
        trackId: 'm',
      ));
      expect(followed([drums])?.trackId, 'd');
      expect(followed(const []), isNull);
      // Nothing chosen: the chords of each section, by position.
      expect(followed([rich('verse')]), (
        kind: SongLaneKind.harmony,
        index: 0,
        trackId: null,
      ));
      // A kind the song has wins, at its first track when there are fewer.
      expect(
        followed([rich('verse')], kind: SongLaneKind.drum, index: 4)?.kind,
        SongLaneKind.drum,
      );
      // The chosen track wins over kind and place; one the song lost does not.
      expect(followed([rich('verse'), melody], trackId: 'm')?.index, 1);
      expect(
        followed([melody], kind: SongLaneKind.melody, trackId: 'gone')?.trackId,
        'm',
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

  group('the drum pattern at a tick', () {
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

      // Another track of the song is not in this section.
      expect(playAlongDrumSequencerAt(project, 0, trackId: 'd')?.column, 0);
      expect(playAlongDrumSequencerAt(project, 0, trackId: 'other'), isNull);

      // Past the block (which spans the first two bars) there is no grid.
      expect(playAlongDrumSequencerAt(project, 40), isNull);
    });
  });
}
