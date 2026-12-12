import 'package:flutter_test/flutter_test.dart';

import 'package:muzician/models/songwriter.dart';
import 'package:muzician/schema/rules/piano_roll_playback_rules.dart' as timing;
import 'package:muzician/schema/rules/songwriter_play_along_rules.dart';

SongBlock _chord(String id, int startBar, int spanBars, String symbol) =>
    SongBlock(
      id: id,
      startBar: startBar,
      spanBars: spanBars,
      chordSymbol: symbol,
      chordQuality: '',
      chordRootPc: 0,
      chordNotes: const ['C', 'E', 'G'],
    );

SongSection _section(
  String id,
  int order,
  int lengthBars,
  List<SongBlock> blocks, {
  int repeat = 1,
  List<SongLane> extraLanes = const [],
}) => SongSection(
  id: id,
  lengthBars: lengthBars,
  order: order,
  repeat: repeat,
  lanes: [
    SongLane(id: '$id-h', kind: SongLaneKind.harmony, order: 0, blocks: blocks),
    ...extraLanes,
  ],
);

const _m = 16; // 4/4 at four ticks per quarter

void main() {
  group('playAlongTimeline', () {
    test('follows section repeats and skips silent bars', () {
      final timeline = playAlongTimeline([
        _section('verse', 0, 4, [
          _chord('c', 0, 2, 'C'),
          const SongBlock(id: 'rest', startBar: 2, spanBars: 1, isSilent: true),
          _chord('g', 3, 1, 'G'),
        ], repeat: 2),
        _section('chorus', 1, 1, [_chord('f', 0, 1, 'F')]),
      ], measureTicks: _m);

      expect(
        timeline.map(
          (c) => (c.block.chordSymbol, c.startTick, c.endTick, c.repeatIndex),
        ),
        [
          ('C', 0, 2 * _m, 0),
          ('G', 3 * _m, 4 * _m, 0),
          ('C', 4 * _m, 6 * _m, 1),
          ('G', 7 * _m, 8 * _m, 1),
          ('F', 8 * _m, 9 * _m, 0),
        ],
      );
    });

    test('sub-bar chords of an imported bar change on their own beats', () {
      final timeline = playAlongTimeline([
        _section('s', 0, 1, [
          const SongBlock(
            id: 'imported',
            startBar: 0,
            spanBars: 1,
            chordSegments: [
              ChordSegment(
                id: 'b',
                startTick: 8,
                spanTicks: 8,
                chordSymbol: 'G',
              ),
              ChordSegment(
                id: 'a',
                startTick: 0,
                spanTicks: 8,
                chordSymbol: 'C',
              ),
            ],
          ),
        ]),
      ], measureTicks: _m);

      expect(
        timeline.map((c) => (c.segment?.chordSymbol, c.startTick, c.endTick)),
        [('C', 0, 8), ('G', 8, 16)],
      );
    });

    test('follows only the primary Harmony lane', () {
      final timeline = playAlongTimeline([
        _section(
          's',
          0,
          1,
          [_chord('c', 0, 1, 'C')],
          extraLanes: [
            SongLane(
              id: 'second',
              kind: SongLaneKind.harmony,
              order: 1,
              blocks: [_chord('x', 0, 1, 'Bb')],
            ),
          ],
        ),
      ], measureTicks: _m);

      expect(timeline.single.block.chordSymbol, 'C');
      expect(timeline.single.lane.id, 's-h');
    });
  });

  test('playAlongAt gives the current chord, the next and the distance', () {
    final timeline = playAlongTimeline([
      _section('s', 0, 4, [_chord('c', 0, 1, 'C'), _chord('g', 2, 2, 'G')]),
    ], measureTicks: _m);

    final first = playAlongAt(timeline, 4);
    expect(first.current?.block.chordSymbol, 'C');
    expect(first.next?.block.chordSymbol, 'G');
    expect(first.ticksToNext, 2 * _m - 4);

    // The empty second bar: nothing sounds, G is coming.
    final gap = playAlongAt(timeline, _m + 2);
    expect(gap.current, isNull);
    expect(gap.next?.block.chordSymbol, 'G');

    final last = playAlongAt(timeline, 3 * _m);
    expect(last.current?.block.chordSymbol, 'G');
    expect(last.next, isNull);
    expect(last.ticksToNext, isNull);
  });

  test('practiceLoopJumps maps each section pass end to its start', () {
    expect(
      practiceLoopJumps([
        _section('a', 0, 2, const [], repeat: 2),
        _section('b', 1, 1, const []),
      ], measureTicks: _m),
      {2 * _m: 0, 4 * _m: 2 * _m, 5 * _m: 4 * _m},
    );
  });

  group('loop zone', () {
    final sections = [
      _section('a', 0, 2, const [], repeat: 2),
      _section('b', 1, 1, const []),
    ];

    test('options list sections with first-occurrence bar ranges', () {
      expect(practiceLoopZoneOptions(sections), [
        isA<PracticeLoopZoneOption>()
            .having((o) => o.sectionId, 'id', 'a')
            .having((o) => o.startBar, 'start', 0)
            .having((o) => o.endBar, 'end', 2)
            .having((o) => o.rangeLabel, 'range', 'bars 1–2'),
        isA<PracticeLoopZoneOption>()
            .having((o) => o.sectionId, 'id', 'b')
            .having((o) => o.startBar, 'start', 4)
            .having((o) => o.endBar, 'end', 5),
      ]);
    });

    test('resolves the occurrence containing the playhead', () {
      // Section a plays bars 0-2 and again 2-4 (repeat).
      expect(
        resolvePracticeLoopZone(
          sections,
          sectionId: 'a',
          atTick: 3 * _m,
          measureTicks: _m,
        ),
        (startTick: 2 * _m, endTick: 4 * _m),
      );
      expect(
        resolvePracticeLoopZone(
          sections,
          sectionId: 'b',
          atTick: 0,
          measureTicks: _m,
        ),
        (startTick: 4 * _m, endTick: 5 * _m),
      );
    });

    test('falls back to the first occurrence, then the whole song', () {
      expect(
        resolvePracticeLoopZone(
          sections,
          sectionId: 'a',
          atTick: 4 * _m,
          measureTicks: _m,
        ),
        (startTick: 0, endTick: 2 * _m),
      );
      for (final id in [null, 'missing']) {
        expect(
          resolvePracticeLoopZone(
            sections,
            sectionId: id,
            atTick: 0,
            measureTicks: _m,
          ),
          (startTick: 0, endTick: 5 * _m),
        );
      }
      expect(
        resolvePracticeLoopZone(
          const [],
          sectionId: 'a',
          atTick: 0,
          measureTicks: _m,
        ),
        (startTick: 0, endTick: 0),
      );
    });
  });

  test('practiceTickDuration slows the tick and clamps the percent', () {
    final full = timing.tickDuration(120);
    expect(practiceTickDuration(120, 100), full);
    expect(
      practiceTickDuration(120, 50).inMicroseconds,
      closeTo(full.inMicroseconds * 2, 1),
    );
    expect(practiceTickDuration(120, 10), practiceTickDuration(120, 50));
    expect(practiceTickDuration(120, 150), full);
  });

  test('withChordLanesMuted silences only the lanes that play chords', () {
    const project = SongwriterProjectSnapshot(
      config: SongwriterConfig(tempo: 100, beatsPerBar: 4, beatUnit: 4),
      sections: [
        SongSection(
          id: 's',
          lengthBars: 1,
          order: 0,
          lanes: [
            SongLane(id: 'h', kind: SongLaneKind.harmony, order: 0),
            SongLane(id: 'v', kind: SongLaneKind.save, order: 1),
            SongLane(id: 'g', kind: SongLaneKind.guitarStrum, order: 2),
            SongLane(id: 'd', kind: SongLaneKind.drum, order: 3),
            SongLane(id: 'm', kind: SongLaneKind.melody, order: 4),
          ],
        ),
      ],
    );

    final muted = withChordLanesMuted(project);

    expect(
      {for (final lane in muted.sections.single.lanes) lane.id: lane.muted},
      {'h': true, 'v': true, 'g': true, 'd': false, 'm': false},
    );
    expect(project.sections.single.lanes.every((l) => !l.muted), isTrue);
  });
}
