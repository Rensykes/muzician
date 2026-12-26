import 'package:flutter_test/flutter_test.dart';
import 'package:muzician/models/arrangement_content.dart';
import 'package:muzician/models/guitar_sound.dart' show GuitarTone;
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

List<PlayAlongFollowOption> _options(
  List<SongSection> sections, {
  List<NotePattern> melodyPatterns = const [],
  GuitarTone preference = GuitarTone.clean,
}) => playAlongFollowOptions(
  SongwriterProjectSnapshot(
    config: const SongwriterConfig(tempo: 120, beatsPerBar: 4, beatUnit: 4),
    sections: sections,
    melodyPatterns: melodyPatterns,
  ),
  defaultInstrument: HarmonyLaneInstrument.fretboard,
  preference: preference,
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
    final options = _options([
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
    ]);
    expect(
      [for (final o in options) (o.index, o.trackId, o.label, o.instrument)],
      [
        (0, 'one', 'Guitar chords', HarmonyLaneInstrument.fretboard),
        // Sections that play it on different instruments name none.
        (1, 'two', 'Guitar chords 2', null),
        (2, 'three', 'Keys', HarmonyLaneInstrument.fretboard),
      ],
    );
    expect(
      [for (final o in options) o.detail],
      ['Chords · Clean', 'Chords · Guitar and piano', 'Chords · Clean'],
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
      final options = _options([rich('verse')]);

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
        for (final option in _options([section(lanes)])) option.kind,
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
        _options(sections),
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

  group('the strokes of a bar', () {
    const down = GuitarStrumDirection.down;
    const up = GuitarStrumDirection.up;
    GuitarStrumPattern pattern(String id, int length, List<int> ticks) =>
        GuitarStrumPattern(
          id: id,
          name: id,
          lengthTicks: length,
          events: [
            for (final (index, tick) in ticks.indexed)
              GuitarStrumEvent(tick: tick, direction: index.isEven ? down : up),
          ],
        );
    SongLane chords({
      HarmonyLaneInstrument instrument = HarmonyLaneInstrument.fretboard,
      bool muted = false,
    }) => SongLane(
      id: 'h',
      trackId: 'guitar',
      kind: SongLaneKind.harmony,
      order: 0,
      harmonyInstrument: instrument,
      muted: muted,
      blocks: [_chord('c', 'C').copyWith(spanBars: 3)],
    );
    SongLane rhythm(
      List<(int, int, String)> blocks, {
      bool? replaces = true,
      bool muted = false,
      int repeat = 1,
    }) => SongLane(
      id: 'r',
      kind: SongLaneKind.guitarStrum,
      order: 1,
      anchorLaneId: 'h',
      rhythmReplacesHit: replaces,
      muted: muted,
      repeat: repeat,
      blocks: [
        for (final (start, span, id) in blocks)
          SongBlock(
            id: 'r$start',
            startBar: start,
            spanBars: span,
            patternId: id,
          ),
      ],
    );
    // Four bars with a chord in the first three, played twice.
    SongwriterProjectSnapshot song(
      List<SongLane> lanes,
    ) => SongwriterProjectSnapshot(
      config: const SongwriterConfig(tempo: 120, beatsPerBar: 4, beatUnit: 4),
      sections: [
        SongSection(id: 'a', lengthBars: 4, order: 0, repeat: 2, lanes: lanes),
      ],
      guitarStrumPatterns: [
        pattern('two', 32, [0, 4, 20]),
        pattern('half', 8, [0, 6]),
        pattern('none', 16, const []),
      ],
    );
    PlayAlongStrokes? at(List<SongLane> lanes, int bar, {String? track}) =>
        playAlongStrokesAt(
          song(lanes),
          bar * 16 + 5,
          projectDefault: HarmonyLaneInstrument.fretboard,
          trackId: track,
        );
    List<(int, GuitarStrumDirection)>? strokes(List<SongLane> lanes, int bar) =>
        at(lanes, bar)?.strokes.map((s) => (s.tick, s.direction)).toList();

    test('come from where the pattern is in that bar', () {
      final lanes = [
        chords(),
        rhythm([(1, 2, 'two')]),
      ];
      expect(at(lanes, 0), isNull);
      expect(strokes(lanes, 1), [(0, down), (4, up)]);
      expect(strokes(lanes, 2), [(4, down)]);
      expect(at(lanes, 3), isNull);
      // The second pass of the section, and past the end of the song.
      expect(strokes(lanes, 5), strokes(lanes, 1));
      expect(at(lanes, 8), isNull);
    });

    test('a pattern shorter than a bar starts over inside it', () {
      expect(
        strokes([
          chords(),
          rhythm([(0, 4, 'half')]),
        ], 0),
        [(0, down), (6, up), (8, down), (14, up)],
      );
    });

    test(
      'a bar without a chord has none; one without strokes has no rhythm',
      () {
        final lanes = [
          chords(),
          rhythm([(0, 1, 'none'), (1, 3, 'half')]),
        ];
        expect(at(lanes, 0), isNull);
        expect(strokes(lanes, 3), isEmpty);
      },
    );

    test('say how they last and on what', () {
      final own = at([
        chords(),
        rhythm([(0, 4, 'half')]),
      ], 0)!;
      expect((own.rings, own.onGuitar), (true, true));
      final old = at([
        chords(),
        rhythm([(0, 4, 'half')], replaces: null),
      ], 0)!;
      expect((old.rings, old.onGuitar), (false, true));
      final piano = chords(instrument: HarmonyLaneInstrument.piano);
      expect(
        at([
          piano,
          rhythm([(0, 4, 'half')]),
        ], 0)!.onGuitar,
        isFalse,
      );
      // An old rhythm on Piano is silent.
      expect(
        at([
          piano,
          rhythm([(0, 4, 'half')], replaces: null),
        ], 0),
        isNull,
      );
    });

    test('muted with its chords they stay, muted alone they go', () {
      final blocks = [(0, 4, 'half')];
      expect(at([chords(), rhythm(blocks, muted: true)], 0), isNull);
      expect(
        at([chords(muted: true), rhythm(blocks, muted: true)], 0),
        isNotNull,
      );
    });

    test('repeats tile as in playback, and other tracks have none', () {
      final lanes = [
        chords(),
        rhythm([(0, 2, 'two')], repeat: 2),
      ];
      expect(strokes(lanes, 2), strokes(lanes, 0));
      expect(at(lanes, 0, track: 'guitar'), isNotNull);
      expect(at(lanes, 0, track: 'gone'), isNull);
      expect(
        playAlongHasRhythm(
          song(lanes),
          projectDefault: HarmonyLaneInstrument.fretboard,
        ),
        isTrue,
      );
      expect(
        playAlongHasRhythm(
          song([chords()]),
          projectDefault: HarmonyLaneInstrument.fretboard,
        ),
        isFalse,
      );
    });
  });
}
