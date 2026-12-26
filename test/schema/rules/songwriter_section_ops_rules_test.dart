import 'package:flutter_test/flutter_test.dart';
import 'package:muzician/models/arrangement_content.dart';
import 'package:muzician/models/guitar_sound.dart' show GuitarTone;
import 'package:muzician/models/harmony_lane_instrument.dart';
import 'package:muzician/models/songwriter.dart';
import 'package:muzician/schema/rules/songwriter_section_ops_rules.dart';

const _config = SongwriterConfig(
  tempo: 120,
  beatsPerBar: 4,
  beatUnit: 4,
  keyRoot: 0,
  keyScaleName: 'major',
);

SongwriterProjectSnapshot _project(List<SongSection> sections) =>
    SongwriterProjectSnapshot(
      config: _config,
      sections: sections,
      melodyPatterns: [
        NotePattern(
          id: 'p1',
          name: 'Lead',
          lengthTicks: 16,
          notes: const [],
          pitchRangeStart: 48,
          pitchRangeEnd: 84,
          snapTicks: 1,
          highlightedNotes: const [],
        ),
      ],
      drumPatterns: [
        DrumPattern(id: 'dr1', name: 'Beat', lengthTicks: 16, lanes: const []),
      ],
    );

SongSection _section(
  String id,
  int index, {
  int length = 4,
  int repeat = 1,
  List<String> lyrics = const [],
  required List<SongLane> lanes,
}) => SongSection(
  id: id,
  label: id,
  lengthBars: length,
  order: index,
  repeat: repeat,
  lyrics: lyrics,
  lanes: lanes,
);

void main() {
  group('moveLaneToExistingSection', () {
    SongwriterProjectSnapshot twoSections({int span = 2, int targetBars = 4}) =>
        _project([
          _section(
            'a',
            0,
            length: 8,
            lanes: [
              SongLane(
                id: 'h1',
                kind: SongLaneKind.harmony,
                order: 0,
                harmonyInstrument: HarmonyLaneInstrument.fretboard,
              ),
              SongLane(
                id: 'm1',
                kind: SongLaneKind.melody,
                order: 1,
                label: 'Lead',
                blocks: [
                  SongBlock(
                    id: 'bm',
                    startBar: 1,
                    spanBars: span,
                    patternId: 'p1',
                  ),
                ],
              ),
            ],
          ),
          _section(
            'b',
            1,
            length: targetBars,
            lanes: [
              SongLane(
                id: 'h2',
                kind: SongLaneKind.harmony,
                order: 0,
                harmonyInstrument: HarmonyLaneInstrument.fretboard,
              ),
            ],
          ),
        ]);

    test('moves the whole lane with placements unchanged', () {
      final project = twoSections();
      final result = moveLaneToExistingSection(
        project,
        sourceSectionId: 'a',
        laneId: 'm1',
        targetSectionId: 'b',
      )!;
      expect(result.sections[0].lanes.map((l) => l.id), ['h1']);
      expect(result.sections[1].lanes.map((l) => l.id), ['h2', 'm1']);
      expect(result.sections[1].lanes.map((l) => l.order), [0, 1]);
      final moved = result.sections[1].lanes.last;
      expect(
        (moved.blocks.single.startBar, moved.blocks.single.spanBars),
        (1, 2),
      );
      expect(result.melodyPatterns.map((p) => p.id), ['p1']);
      final roundTripped = SongwriterProjectSnapshot.fromJson(result.toJson());
      expect(roundTripped.sections[1].lanes.last.id, 'm1');
    });

    test('refuses a placement past the destination length', () {
      final project = twoSections(span: 5, targetBars: 4);
      expect(
        laneMoveProblem(
          project,
          sourceSectionId: 'a',
          laneId: 'm1',
          targetSectionId: 'b',
        ),
        contains('past the end'),
      );
      expect(
        moveLaneToExistingSection(
          project,
          sourceSectionId: 'a',
          laneId: 'm1',
          targetSectionId: 'b',
        ),
        isNull,
      );
      expect(project.sections[0].lanes.map((l) => l.id), ['h1', 'm1']);
    });

    test('refuses crossing anchors in both directions', () {
      final project = _project([
        _section(
          'a',
          0,
          lanes: [
            SongLane(
              id: 'h1',
              kind: SongLaneKind.harmony,
              order: 0,
              harmonyInstrument: HarmonyLaneInstrument.fretboard,
            ),
            SongLane(
              id: 'sv1',
              kind: SongLaneKind.save,
              order: 1,
              anchorLaneId: 'h1',
              blocks: [SongBlock(id: 'bsv', startBar: 0, spanBars: 1)],
            ),
            SongLane(
              id: 'st1',
              kind: SongLaneKind.guitarStrum,
              order: 2,
              anchorLaneId: 'h1',
            ),
          ],
        ),
        _section('b', 1, lanes: const []),
      ]);
      // The anchored Save lane cannot leave its Harmony lane behind…
      expect(
        laneMoveProblem(
          project,
          sourceSectionId: 'a',
          laneId: 'sv1',
          targetSectionId: 'b',
        ),
        contains('chords'),
      );
      // …and the Harmony lane cannot leave its anchored lanes behind (the
      // Save lane is named first, in lane order).
      expect(
        laneMoveProblem(
          project,
          sourceSectionId: 'a',
          laneId: 'h1',
          targetSectionId: 'b',
        ),
        contains('chords'),
      );
      expect(
        laneMoveProblem(
          project,
          sourceSectionId: 'a',
          laneId: 'st1',
          targetSectionId: 'b',
        ),
        contains('without chords'),
      );
    });

    test('an unassigned Guitar Strum lane travels as-is', () {
      final project = _project([
        _section(
          'a',
          0,
          lanes: [
            SongLane(
              id: 'st1',
              kind: SongLaneKind.guitarStrum,
              order: 0,
              label: 'Strum',
              blocks: [SongBlock(id: 'bst', startBar: 0, spanBars: 2)],
            ),
          ],
        ),
        _section('b', 1, lanes: const []),
      ]);
      final result = moveLaneToExistingSection(
        project,
        sourceSectionId: 'a',
        laneId: 'st1',
        targetSectionId: 'b',
      )!;
      expect(result.sections[0].lanes, isEmpty);
      expect(result.sections[1].lanes.single.anchorLaneId, isNull);
    });

    test('refuses the same section', () {
      expect(
        laneMoveProblem(
          twoSections(),
          sourceSectionId: 'a',
          laneId: 'm1',
          targetSectionId: 'a',
        ),
        contains('different section'),
      );
    });
  });

  group('mergeSectionIntoNext', () {
    SongwriterProjectSnapshot mergedFixture() => _project([
      _section(
        'a',
        0,
        repeat: 2,
        lyrics: ['verse one'],
        lanes: [
          SongLane(
            id: 'h1',
            kind: SongLaneKind.harmony,
            order: 0,
            label: 'Harmony',
            harmonyInstrument: HarmonyLaneInstrument.fretboard,
            blocks: [
              SongBlock(id: 'bh1', startBar: 0, spanBars: 2, chordSymbol: 'C'),
            ],
          ),
          SongLane(
            id: 'm1',
            kind: SongLaneKind.melody,
            order: 1,
            label: 'Lead',
            blocks: [
              SongBlock(id: 'bm1', startBar: 0, spanBars: 2, patternId: 'p1'),
            ],
          ),
        ],
      ),
      _section(
        'b',
        1,
        lyrics: ['second section words'],
        lanes: [
          SongLane(
            id: 'h2',
            kind: SongLaneKind.harmony,
            order: 0,
            label: 'Harmony',
            harmonyInstrument: HarmonyLaneInstrument.fretboard,
            blocks: [
              SongBlock(id: 'bh2', startBar: 1, spanBars: 1, chordSymbol: 'G'),
            ],
          ),
          SongLane(
            id: 'sv2',
            kind: SongLaneKind.save,
            order: 1,
            label: 'Voicing',
            anchorLaneId: 'h2',
            blocks: [SongBlock(id: 'bsv2', startBar: 2, spanBars: 1)],
          ),
          SongLane(
            id: 'm2',
            kind: SongLaneKind.melody,
            order: 2,
            label: 'Lead',
            blocks: [
              SongBlock(id: 'bm2', startBar: 2, spanBars: 1, patternId: 'p1'),
            ],
          ),
          SongLane(
            id: 'au2',
            kind: SongLaneKind.audio,
            order: 3,
            label: 'Sample',
            blocks: [
              SongBlock(
                id: 'bau2',
                startBar: 0,
                spanBars: 2,
                audioClipId: 'c1',
              ),
            ],
          ),
        ],
      ),
      _section('c', 2, lanes: const []),
    ]);

    test('offsets blocks, fuses identical lanes, keeps the rest distinct', () {
      final project = mergedFixture();
      expect(sectionMergeProblem(project, 'a'), isNull);
      final result = mergeSectionIntoNext(project, 'a')!;
      expect(result.sections.map((s) => s.id), ['a', 'c']);
      expect(result.sections.map((s) => s.order), [0, 1]);
      final merged = result.sections.first;
      expect(merged.lengthBars, 8);
      expect(merged.repeat, 2, reason: 'the first section\u2019s repeat wins');
      expect(merged.lyrics, ['verse one']);

      SongLane laneById(String id) =>
          merged.lanes.firstWhere((l) => l.id == id);
      // Harmony + Melody fuse (same kind, label, instrument/sound, mix).
      expect(merged.lanes.map((l) => l.id), ['h1', 'm1', 'sv2', 'au2']);
      expect(merged.lanes.map((l) => l.order), [0, 1, 2, 3]);
      expect(
        laneById('h1').blocks
            .map((b) => (b.startBar, b.spanBars, b.chordSymbol)),
        [(0, 2, 'C'), (5, 1, 'G')],
      );
      expect(laneById('m1').blocks.map((b) => (b.startBar, b.patternId)), [
        (0, 'p1'),
        (6, 'p1'),
      ], reason: 'shared patterns stay shared after the offset');
      expect(result.melodyPatterns.map((p) => p.id), ['p1']);
      // The distinct Save lane passes over with its anchor remapped onto the
      // fused Harmony lane; the Audio lane passes over offset untouched.
      expect(laneById('sv2').anchorLaneId, 'h1');
      expect(laneById('sv2').blocks.single.startBar, 6);
      expect(laneById('au2').blocks.single.startBar, 4);

      final roundTripped = SongwriterProjectSnapshot.fromJson(result.toJson());
      expect(roundTripped.sections.first.lengthBars, 8);
      expect(roundTripped.sections.first.lanes, hasLength(4));
    });

    test('a different label or instrument keeps lanes distinct', () {
      final project = _project([
        _section(
          'a',
          0,
          lanes: [
            SongLane(
              id: 'h1',
              kind: SongLaneKind.harmony,
              order: 0,
              label: 'Harmony',
              harmonyInstrument: HarmonyLaneInstrument.fretboard,
            ),
            SongLane(
              id: 'm1',
              kind: SongLaneKind.melody,
              order: 1,
              label: 'Lead',
            ),
          ],
        ),
        _section(
          'b',
          1,
          lanes: [
            SongLane(
              id: 'h2',
              kind: SongLaneKind.harmony,
              order: 0,
              label: 'Harmony',
              harmonyInstrument: HarmonyLaneInstrument.piano,
            ),
            SongLane(
              id: 'm2',
              kind: SongLaneKind.melody,
              order: 1,
              label: 'Lead 2',
            ),
          ],
        ),
      ]);
      final result = mergeSectionIntoNext(project, 'a')!;
      expect(result.sections.single.lanes.map((l) => l.id), [
        'h1',
        'm1',
        'h2',
        'm2',
      ]);
    });

    test('refuses when the absorbed section repeats or a lane tiles', () {
      final repeatingSection = _project([
        _section('a', 0, lanes: const []),
        _section('b', 1, repeat: 3, lanes: const []),
      ]);
      expect(sectionMergeProblem(repeatingSection, 'a'), contains('plays 3'));
      expect(mergeSectionIntoNext(repeatingSection, 'a'), isNull);

      final tilingLane = _project([
        _section('a', 0, lanes: const []),
        _section(
          'b',
          1,
          lanes: [
            SongLane(
              id: 'm2',
              kind: SongLaneKind.melody,
              order: 0,
              label: 'Lead',
              repeat: 4,
              blocks: [SongBlock(id: 'bm', startBar: 0, spanBars: 1)],
            ),
          ],
        ),
      ]);
      expect(sectionMergeProblem(tilingLane, 'a'), contains('repeats'));
      expect(mergeSectionIntoNext(tilingLane, 'a'), isNull);
    });

    test('refuses a block placed past its section end (audio included)', () {
      final project = _project([
        _section('a', 0, lanes: const []),
        _section(
          'b',
          1,
          lanes: [
            SongLane(
              id: 'au2',
              kind: SongLaneKind.audio,
              order: 0,
              label: 'Sample',
              blocks: [
                SongBlock(
                  id: 'bau',
                  startBar: 3,
                  spanBars: 2,
                  audioClipId: 'c',
                ),
              ],
            ),
          ],
        ),
      ]);
      expect(sectionMergeProblem(project, 'a'), contains('outside'));
      expect(mergeSectionIntoNext(project, 'a'), isNull);
    });

    group('chord tracks and their rhythms', () {
      SongLane chords(String id, {GuitarTone? tone}) => SongLane(
        id: id,
        kind: SongLaneKind.harmony,
        order: 0,
        harmonyInstrument: HarmonyLaneInstrument.fretboard,
        guitarTone: tone,
        blocks: [SongBlock(id: '$id-block', startBar: 0, spanBars: 4)],
      );
      SongLane rhythm(
        String id,
        String anchor, {
        bool? replaces,
        String? label,
      }) => SongLane(
        id: id,
        kind: SongLaneKind.guitarStrum,
        order: 1,
        label: label,
        anchorLaneId: anchor,
        rhythmReplacesHit: replaces,
        blocks: [
          SongBlock(id: '$id-block', startBar: 0, spanBars: 4, patternId: 'st'),
        ],
      );

      List<SongLane> merge(List<SongLane> first, List<SongLane> second) {
        final project = _project([
          _section('a', 0, lanes: first),
          _section('b', 1, lanes: second),
        ]);
        expect(sectionMergeProblem(project, 'a'), isNull);
        return mergeSectionIntoNext(project, 'a')!.sections.single.lanes;
      }

      List<(int, int)> bars(SongLane lane) => [
        for (final block in lane.blocks) (block.startBar, block.endBar),
      ];

      test('become one track when they sound the same', () {
        for (final (tone, replaces) in [
          (null, null),
          (GuitarTone.distorted, true),
        ]) {
          final merged = merge(
            [chords('h1', tone: tone), rhythm('r1', 'h1', replaces: replaces)],
            [chords('h2', tone: tone), rhythm('r2', 'h2', replaces: replaces)],
          );
          expect(merged.map((lane) => lane.id), ['h1', 'r1']);
          expect(bars(merged.first), [(0, 4), (4, 8)]);
          expect(bars(merged.last), [(0, 4), (4, 8)]);
        }
      });

      test('a track without a rhythm takes the one of the other', () {
        final after = merge(
          [chords('h1')],
          [chords('h2'), rhythm('r2', 'h2', replaces: true)],
        );
        expect(after.map((lane) => lane.id), ['h1', 'r2']);
        expect(after.last.anchorLaneId, 'h1');
        expect(bars(after.last), [(4, 8)]);
        final before = merge(
          [chords('h1'), rhythm('r1', 'h1', replaces: true)],
          [chords('h2')],
        );
        expect(before.map((lane) => lane.id), ['h1', 'r1']);
        expect(bars(before.last), [(0, 4)]);
      });

      test('stay two tracks when the guitars sound different', () {
        final merged = merge(
          [chords('h1', tone: GuitarTone.clean), rhythm('r1', 'h1')],
          [chords('h2', tone: GuitarTone.distorted), rhythm('r2', 'h2')],
        );
        expect(merged.map((lane) => lane.id), ['h1', 'r1', 'h2', 'r2']);
        expect(merged[2].guitarTone, GuitarTone.distorted);
        expect(merged[3].anchorLaneId, 'h2');
        expect(bars(merged[3]), [(4, 8)]);
      });

      test('stay two tracks when their rhythms play differently', () {
        for (final (first, second) in [
          (rhythm('r1', 'h1'), rhythm('r2', 'h2', replaces: true)),
          (rhythm('r1', 'h1', label: 'A'), rhythm('r2', 'h2', label: 'B')),
        ]) {
          final merged = merge([chords('h1'), first], [chords('h2'), second]);
          expect(merged.map((lane) => lane.id), ['h1', 'r1', 'h2', 'r2']);
          expect(merged[3].anchorLaneId, 'h2');
        }
      });

      test('refuses a file with two rhythms on one track', () {
        final project = _project([
          _section(
            'a',
            0,
            lanes: [chords('h1'), rhythm('r1', 'h1'), rhythm('r1b', 'h1')],
          ),
          _section('b', 1, lanes: const []),
        ]);
        expect(
          sectionMergeProblem(project, 'a'),
          contains('rhythm for the same chord track'),
        );
        expect(mergeSectionIntoNext(project, 'a'), isNull);
      });
    });

    test('the last section has nothing to merge with', () {
      final project = _project([_section('a', 0, lanes: const [])]);
      expect(sectionMergeProblem(project, 'a'), contains('last section'));
    });
  });
}
