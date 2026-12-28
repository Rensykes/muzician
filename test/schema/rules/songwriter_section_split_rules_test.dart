import 'package:flutter_test/flutter_test.dart';
import 'package:muzician/models/arrangement_content.dart';
import 'package:muzician/models/guitar_sound.dart' show GuitarTone;
import 'package:muzician/models/harmony_lane_instrument.dart';
import 'package:muzician/models/songwriter.dart';
import 'package:muzician/schema/rules/songwriter_play_along_rules.dart';
import 'package:muzician/schema/rules/songwriter_playback_rules.dart';
import 'package:muzician/schema/rules/songwriter_section_split_rules.dart';

const _config = SongwriterConfig(
  tempo: 120,
  beatsPerBar: 4,
  beatUnit: 4,
  keyRoot: 0,
  keyScaleName: 'major',
);

SongwriterProjectSnapshot _project({
  required SongSection section,
  List<NotePattern> melodyPatterns = const [],
  List<DrumPattern> drumPatterns = const [],
  List<GuitarStrumPattern> strumPatterns = const [],
  Map<String, WriterMelodyPerformance> performances = const {},
}) => SongwriterProjectSnapshot(
  config: _config,
  sections: [section],
  melodyPatterns: melodyPatterns,
  drumPatterns: drumPatterns,
  guitarStrumPatterns: strumPatterns,
  melodyPerformancesByPatternId: performances,
);

/// What starts in each bar of [project], in the order the bars are played.
List<String> _bars(SongwriterProjectSnapshot project) {
  final measure = project.config.measureTicks;
  final bars = [
    for (final section in project.sections)
      for (var bar = 0; bar < section.lengthBars; bar++) <String>[],
  ];
  for (final event in flattenPlaybackEvents(
    project,
    const [],
    projectDefaultHarmonyInstrument: HarmonyLaneInstrument.fretboard,
  )) {
    bars[event.tick ~/ measure].addAll([
      for (final group in event.noteGroups)
        '${event.tick % measure} hit ${group.midiNotes}',
      for (final group in event.strokeGroups)
        '${event.tick % measure} stroke '
            '${[for (final note in group.notes) note.midiNote]}',
      for (final group in event.drumGroups)
        '${event.tick % measure} drums '
            '${group.drumLanes.map((lane) => lane.name).toList()..sort()}',
    ]);
  }
  return [for (final bar in bars) bar.join(', ')];
}

void main() {
  final measure = _config.measureTicks;

  SongSection eightBarSection() => SongSection(
    id: 's1',
    label: 'Song',
    lengthBars: 8,
    order: 0,
    repeat: 2,
    lanes: [
      SongLane(
        id: 'h1',
        kind: SongLaneKind.harmony,
        order: 0,
        harmonyInstrument: HarmonyLaneInstrument.fretboard,
        blocks: [
          SongBlock(
            id: 'bC',
            startBar: 0,
            spanBars: 3,
            chordSymbol: 'C',
            lyrics: ['la'],
          ),
          SongBlock(
            id: 'bG',
            startBar: 3,
            spanBars: 2,
            chordSymbol: 'G',
            saveId: 'saveG',
          ),
          SongBlock(
            id: 'bD',
            startBar: 5,
            spanBars: 3,
            chordSymbol: 'D',
            lyrics: ['hey', 'hey2'],
          ),
        ],
      ),
      SongLane(
        id: 'sv1',
        kind: SongLaneKind.save,
        order: 1,
        anchorLaneId: 'h1',
        blocks: [
          SongBlock(id: 'bSave', startBar: 4, spanBars: 1, saveId: 'saveX'),
        ],
      ),
      SongLane(
        id: 'm1',
        kind: SongLaneKind.melody,
        order: 2,
        label: 'Lead',
        blocks: [
          SongBlock(id: 'bMel', startBar: 0, spanBars: 8, patternId: 'mel1'),
        ],
      ),
      SongLane(
        id: 'd1',
        kind: SongLaneKind.drum,
        order: 3,
        blocks: [
          SongBlock(id: 'bDrum', startBar: 0, spanBars: 8, patternId: 'drum1'),
        ],
      ),
      SongLane(
        id: 'st1',
        kind: SongLaneKind.guitarStrum,
        order: 4,
        anchorLaneId: 'h1',
        blocks: [
          SongBlock(id: 'bStrum', startBar: 1, spanBars: 4, patternId: 'str1'),
        ],
      ),
      SongLane(
        id: 'a1',
        kind: SongLaneKind.audio,
        order: 5,
        blocks: [
          SongBlock(id: 'bAudio', startBar: 3, spanBars: 2, audioClipId: 'c1'),
        ],
      ),
    ],
  );

  SongwriterProjectSnapshot fullProject() => _project(
    section: eightBarSection(),
    melodyPatterns: [
      NotePattern(
        id: 'mel1',
        name: 'Lead',
        lengthTicks: 8 * measure,
        notes: [
          NotePatternNote(
            id: 'a',
            midiNote: 60,
            startTick: 0,
            durationTicks: measure,
          ),
          NotePatternNote(
            id: 'b',
            midiNote: 62,
            startTick: measure,
            durationTicks: measure,
          ),
          // Crosses the bar-2 boundary: clipped on both sides.
          NotePatternNote(
            id: 'c',
            midiNote: 64,
            startTick: 2 * measure - 4,
            durationTicks: 8,
          ),
          NotePatternNote(
            id: 'e',
            midiNote: 67,
            startTick: 3 * measure,
            durationTicks: measure,
          ),
          NotePatternNote(
            id: 'd',
            midiNote: 69,
            startTick: 5 * measure,
            durationTicks: measure,
          ),
        ],
        pitchRangeStart: 48,
        pitchRangeEnd: 84,
        snapTicks: 1,
        highlightedNotes: const [],
      ),
    ],
    drumPatterns: [
      DrumPattern(
        id: 'drum1',
        name: 'Drums',
        lengthTicks: 8 * measure,
        lanes: [
          DrumLaneSequence(
            laneId: DrumLaneId.kick,
            activeTicks: [0, 2 * measure + 2, 6 * measure],
          ),
          DrumLaneSequence(
            laneId: DrumLaneId.snare,
            activeTicks: [3 * measure],
          ),
        ],
      ),
    ],
    strumPatterns: [
      GuitarStrumPattern(
        id: 'str1',
        name: 'Strum',
        lengthTicks: 4 * measure,
        events: [
          GuitarStrumEvent(tick: 0, direction: GuitarStrumDirection.down),
          GuitarStrumEvent(tick: measure, direction: GuitarStrumDirection.up),
        ],
      ),
    ],
    performances: {
      'mel1': WriterMelodyPerformance(
        instrument: HarmonyLaneInstrument.fretboard,
        fretboardPositionsByNoteId: {
          'a': FretboardNotePosition(stringIndex: 0, fret: 1),
          'c': FretboardNotePosition(stringIndex: 1, fret: 2),
          'e': FretboardNotePosition(stringIndex: 2, fret: 3),
        },
      ),
    },
  );

  test('moving bars 3–5 splits blocks and patterns without loss', () {
    var counter = 0;
    String nextId() => 'new${counter++}';
    final result = moveBarIntervalToNewSection(
      fullProject(),
      sectionId: 's1',
      fromBar: 2,
      toBarExclusive: 5,
      label: 'Chorus',
      idFactory: nextId,
    );
    expect(result, isNotNull);
    final project = result!;
    expect(project.sections, hasLength(2));
    final source = project.sections[0];
    final moved = project.sections[1];
    expect(source.lengthBars, 5);
    expect(source.repeat, 2, reason: 'the source keeps its repeat count');
    expect(moved.lengthBars, 3);
    expect(moved.repeat, 1);
    expect(moved.label, 'Chorus');
    expect(project.sections.map((s) => s.order), [0, 1]);

    SongLane laneOf(SongSection s, SongLaneKind kind) =>
        s.lanes.firstWhere((l) => l.kind == kind);

    // Harmony: C split at bar 2, G wholly inside, D shifted left.
    final sourceHarmony = laneOf(source, SongLaneKind.harmony).blocks;
    expect(sourceHarmony.map((b) => (b.startBar, b.spanBars, b.chordSymbol)), [
      (0, 2, 'C'),
      (2, 3, 'D'),
    ]);
    expect(sourceHarmony.last.lyrics, ['hey', 'hey2']);
    final movedHarmony = laneOf(moved, SongLaneKind.harmony).blocks;
    expect(movedHarmony.map((b) => (b.startBar, b.spanBars, b.chordSymbol)), [
      (0, 1, 'C'),
      (1, 2, 'G'),
    ]);
    expect(movedHarmony.first.lyrics, ['la']);

    // Anchors remap onto the cloned lanes; the source keeps its own.
    expect(laneOf(source, SongLaneKind.save).anchorLaneId, 'h1');
    expect(
      laneOf(moved, SongLaneKind.save).anchorLaneId,
      laneOf(moved, SongLaneKind.harmony).id,
    );
    expect(
      laneOf(moved, SongLaneKind.guitarStrum).anchorLaneId,
      laneOf(moved, SongLaneKind.harmony).id,
    );
    expect(laneOf(moved, SongLaneKind.harmony).id, isNot('h1'));

    // Melody pattern sliced at both cuts; the crossing note is clipped on
    // both sides, and the original shared pattern is untouched.
    final original = project.melodyPatterns.firstWhere((p) => p.id == 'mel1');
    expect(original.notes, hasLength(5));
    // The source keeps two pieces of the spanning melody block: the part
    // before the interval and the part after it, each with its own slice.
    final sourceMelodyBlocks = laneOf(source, SongLaneKind.melody).blocks;
    expect(sourceMelodyBlocks.map((b) => (b.startBar, b.spanBars)), [
      (0, 2),
      (2, 3),
    ]);
    final sourceMelodyBlock = sourceMelodyBlocks.first;
    final movedMelodyBlock = laneOf(moved, SongLaneKind.melody).blocks.single;
    expect(sourceMelodyBlock.patternId, isNot('mel1'));
    expect(movedMelodyBlock.patternId, isNot('mel1'));
    expect(sourceMelodyBlock.saveId, isNull);
    final sourcePattern = project.melodyPatterns.firstWhere(
      (p) => p.id == sourceMelodyBlock.patternId,
    );
    final movedPattern = project.melodyPatterns.firstWhere(
      (p) => p.id == movedMelodyBlock.patternId,
    );
    expect(sourcePattern.notes.map((n) => n.id), ['a', 'b', 'c']);
    expect(sourcePattern.notes.last.durationTicks, 4);
    expect(movedPattern.notes.map((n) => n.id), ['c', 'e']);
    expect(movedPattern.notes.first.startTick, 0);
    expect(movedPattern.notes.first.durationTicks, 4);
    expect(movedPattern.lengthTicks, 3 * measure);
    // Fretboard positions follow only the notes each slice kept.
    final movedPerformance =
        project.melodyPerformancesByPatternId[movedMelodyBlock.patternId];
    expect(movedPerformance?.fretboardPositionsByNoteId.keys, ['c', 'e']);
    final sourcePerformance =
        project.melodyPerformancesByPatternId[sourceMelodyBlock.patternId];
    expect(sourcePerformance?.fretboardPositionsByNoteId.keys, ['a', 'c']);

    // Drum steps partition at the cuts.
    final sourceDrum = project.drumPatterns.firstWhere(
      (p) => p.id == laneOf(source, SongLaneKind.drum).blocks.first.patternId,
    );
    final movedDrum = project.drumPatterns.firstWhere(
      (p) => p.id == laneOf(moved, SongLaneKind.drum).blocks.single.patternId,
    );
    Map<DrumLaneId, List<int>> ticksOf(DrumPattern p) => {
      for (final l in p.lanes) l.laneId: l.activeTicks,
    };
    expect(ticksOf(sourceDrum)[DrumLaneId.kick], [0]);
    expect(ticksOf(movedDrum)[DrumLaneId.kick], [2]);
    expect(ticksOf(movedDrum)[DrumLaneId.snare], [measure]);
    expect(
      ticksOf(sourceDrum)[DrumLaneId.kick],
      isNot(contains(2 * measure + 2)),
    );

    // The rhythm goes on from its second bar. It keeps its four bars: the
    // stroke of the first one is now past the three bars that were moved.
    final movedStrum = project.guitarStrumPatterns.firstWhere(
      (p) =>
          p.id ==
          laneOf(moved, SongLaneKind.guitarStrum).blocks.single.patternId,
    );
    expect(movedStrum.events.map((e) => e.tick), [0, 3 * measure]);
    expect(movedStrum.lengthTicks, 4 * measure);

    // The audio block wholly inside the interval moved as-is.
    final movedAudio = laneOf(moved, SongLaneKind.audio).blocks.single;
    expect(
      (movedAudio.startBar, movedAudio.spanBars, movedAudio.audioClipId),
      (1, 2, 'c1'),
    );
    expect(laneOf(source, SongLaneKind.audio).blocks, isEmpty);

    // Every block id in the project is still unique, and the result
    // survives a JSON round-trip (the persisted form).
    final blockIds = [
      for (final s in project.sections)
        for (final l in s.lanes)
          for (final b in l.blocks) b.id,
    ];
    expect(blockIds.toSet(), hasLength(blockIds.length));
    final roundTripped = SongwriterProjectSnapshot.fromJson(project.toJson());
    expect(roundTripped.sections.map((s) => s.lengthBars), [5, 3]);
  });

  test('a 200-bar section moves its middle interval intact', () {
    final measureTicks = measure;
    final project = _project(
      section: SongSection(
        id: 'long',
        lengthBars: 200,
        order: 0,
        lanes: [
          SongLane(
            id: 'm',
            kind: SongLaneKind.melody,
            order: 0,
            blocks: [
              SongBlock(id: 'bm', startBar: 0, spanBars: 200, patternId: 'p'),
            ],
          ),
        ],
      ),
      melodyPatterns: [
        NotePattern(
          id: 'p',
          name: 'Track',
          lengthTicks: 200 * measureTicks,
          notes: [
            for (final bar in [0, 63, 64, 127, 128, 199])
              NotePatternNote(
                id: 'n$bar',
                midiNote: 60,
                startTick: bar * measureTicks,
                durationTicks: measureTicks,
              ),
          ],
          pitchRangeStart: 48,
          pitchRangeEnd: 84,
          snapTicks: 1,
          highlightedNotes: const [],
        ),
      ],
    );
    final result = moveBarIntervalToNewSection(
      project,
      sectionId: 'long',
      fromBar: 64,
      toBarExclusive: 128,
    )!;
    expect(result.sections.map((s) => s.lengthBars), [136, 64]);
    final movedPatternId =
        result.sections[1].lanes.single.blocks.single.patternId;
    final movedPattern = result.melodyPatterns.firstWhere(
      (p) => p.id == movedPatternId,
    );
    expect(movedPattern.notes.map((n) => n.id), ['n64', 'n127']);
    expect(movedPattern.notes.map((n) => n.startTick), [0, 63 * measureTicks]);
    // The source melody emerges as two blocks (before and after the moved
    // interval); together their notes are exactly the unmoved ones, shifted.
    final sourceBlocks = result.sections[0].lanes.single.blocks;
    expect(sourceBlocks.map((b) => (b.startBar, b.spanBars)), [
      (0, 64),
      (64, 72),
    ]);
    final sourceNotes = [
      for (final block in sourceBlocks)
        ...result.melodyPatterns
            .firstWhere((p) => p.id == block.patternId)
            .notes,
    ];
    expect(sourceNotes.map((n) => n.id), ['n0', 'n63', 'n128', 'n199']);
    expect(sourceNotes.map((n) => n.startTick), [
      0,
      63 * measureTicks,
      0,
      71 * measureTicks,
    ]);
  });

  test('sub-bar chord segments partition at the cut', () {
    final project = _project(
      section: SongSection(
        id: 's',
        lengthBars: 6,
        order: 0,
        lanes: [
          SongLane(
            id: 'h',
            kind: SongLaneKind.harmony,
            order: 0,
            blocks: [
              SongBlock(
                id: 'seg',
                startBar: 0,
                spanBars: 4,
                chordSegments: [
                  ChordSegment(id: 'sa', startTick: 0, spanTicks: measure),
                  ChordSegment(
                    id: 'sb',
                    startTick: measure,
                    spanTicks: 2 * measure,
                  ),
                  ChordSegment(
                    id: 'sc',
                    startTick: 3 * measure,
                    spanTicks: measure,
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
    var counter = 0;
    final result = moveBarIntervalToNewSection(
      project,
      sectionId: 's',
      fromBar: 2,
      toBarExclusive: 6,
      idFactory: () => 'new${counter++}',
    )!;
    final sourceBlock = result.sections[0].lanes.single.blocks.single;
    final movedBlock = result.sections[1].lanes.single.blocks.single;
    expect(sourceBlock.chordSegments.map((s) => s.id), ['sa', 'sb']);
    expect(sourceBlock.chordSegments.last.spanTicks, measure);
    expect(movedBlock.chordSegments.map((s) => (s.startTick, s.spanTicks)), [
      (0, measure),
      (measure, measure),
    ]);
    expect(movedBlock.chordSegments.first.id, isNot('sb'));
  });

  test('empty lanes are not cloned; an anchor lane a moved lane needs is', () {
    final project = _project(
      section: SongSection(
        id: 's',
        lengthBars: 8,
        order: 0,
        lanes: [
          SongLane(
            id: 'h1',
            kind: SongLaneKind.harmony,
            order: 0,
            harmonyInstrument: HarmonyLaneInstrument.fretboard,
            blocks: [SongBlock(id: 'bh', startBar: 0, spanBars: 2)],
          ),
          SongLane(
            id: 'sv1',
            kind: SongLaneKind.save,
            order: 1,
            anchorLaneId: 'h1',
            blocks: [SongBlock(id: 'bsv', startBar: 4, spanBars: 1)],
          ),
          SongLane(
            id: 'm1',
            kind: SongLaneKind.melody,
            order: 2,
            label: 'Lead',
          ),
          SongLane(
            id: 'd1',
            kind: SongLaneKind.drum,
            order: 3,
            blocks: [SongBlock(id: 'bd', startBar: 6, spanBars: 2)],
          ),
        ],
      ),
    );
    var counter = 0;
    final result = moveBarIntervalToNewSection(
      project,
      sectionId: 's',
      fromBar: 3,
      toBarExclusive: 6,
      idFactory: () => 'new${counter++}',
    )!;
    final source = result.sections[0];
    final moved = result.sections[1];
    // The source keeps every lane, including the ones the move emptied.
    expect(source.lanes.map((l) => l.id), ['h1', 'sv1', 'm1', 'd1']);
    // The new section clones only the Save lane with a moved block, plus its
    // Harmony anchor (empty here, kept so the anchor still resolves).
    expect(moved.lanes.map((l) => l.kind), [
      SongLaneKind.harmony,
      SongLaneKind.save,
    ]);
    expect(moved.lanes.map((l) => l.order), [0, 1]);
    expect(moved.lanes.first.blocks, isEmpty);
    expect(moved.lanes.first.id, isNot('h1'));
    expect(moved.lanes.last.anchorLaneId, moved.lanes.first.id);
    expect(moved.lanes.last.blocks.single.startBar, 1);
    expect(source.lanes[1].anchorLaneId, 'h1');
  });

  test('an anchor-less Save lane keeps its primary through the clone', () {
    final project = _project(
      section: SongSection(
        id: 's',
        lengthBars: 8,
        order: 0,
        lanes: [
          SongLane(
            id: 'h1',
            kind: SongLaneKind.harmony,
            order: 0,
            harmonyInstrument: HarmonyLaneInstrument.fretboard,
            blocks: [SongBlock(id: 'bh1', startBar: 0, spanBars: 1)],
          ),
          SongLane(
            id: 'h2',
            kind: SongLaneKind.harmony,
            order: 1,
            label: 'Harmony 2',
            harmonyInstrument: HarmonyLaneInstrument.piano,
            blocks: [SongBlock(id: 'bh2', startBar: 3, spanBars: 2)],
          ),
          SongLane(
            id: 'sv1',
            kind: SongLaneKind.save,
            order: 2,
            blocks: [SongBlock(id: 'bsv', startBar: 4, spanBars: 1)],
          ),
        ],
      ),
    );
    var counter = 0;
    final result = moveBarIntervalToNewSection(
      project,
      sectionId: 's',
      fromBar: 3,
      toBarExclusive: 6,
      idFactory: () => 'x${counter++}',
    )!;
    final moved = result.sections[1];
    // The empty primary Harmony lane is cloned (as the Save lane's implicit
    // anchor) ahead of the second Harmony lane, so the anchor-less Save lane
    // still resolves to the clone of its own primary, not to Harmony 2.
    expect(moved.lanes.map((l) => l.kind), [
      SongLaneKind.harmony,
      SongLaneKind.harmony,
      SongLaneKind.save,
    ]);
    expect(moved.lanes.first.blocks, isEmpty);
    expect(moved.lanes.first.id, isNot('h1'));
    expect(moved.lanes[1].blocks.single.startBar, 0);
    expect(moved.lanes.last.anchorLaneId, isNull);
    expect(
      moved.lanes.where((l) => l.kind == SongLaneKind.harmony).first.id,
      moved.lanes.first.id,
    );
  });

  test('the moved bars stay on the tracks they were on', () {
    SongLane notes(String id, int order, String label, int bars) => SongLane(
      id: id,
      kind: SongLaneKind.melody,
      order: order,
      label: label,
      trackId: id,
      blocks: [SongBlock(id: '$id-b', startBar: 0, spanBars: bars)],
    );
    final project = moveBarIntervalToNewSection(
      _project(
        section: SongSection(
          id: 's1',
          lengthBars: 8,
          order: 0,
          lanes: [
            notes('vocals', 0, 'Vocals', 1),
            notes('gtr1', 1, 'Gtr 1', 8),
            notes('gtr2', 2, 'Gtr 2', 8),
          ],
        ),
      ),
      sectionId: 's1',
      fromBar: 4,
      toBarExclusive: 8,
    )!;
    // The vocals have nothing in those bars, and the guitars are still the
    // second and the third track of the song.
    expect(project.sections.last.lanes.map((l) => l.trackId), ['gtr1', 'gtr2']);
    expect(
      [
        for (final option in playAlongFollowOptions(
          project,
          defaultInstrument: HarmonyLaneInstrument.fretboard,
          preference: GuitarTone.clean,
        ))
          (option.label, option.trackId),
      ],
      [('Vocals', 'vocals'), ('Gtr 1', 'gtr1'), ('Gtr 2', 'gtr2')],
    );
    expect(
      playAlongLane(
        project.sections.last,
        SongLaneKind.melody,
        0,
        trackId: 'vocals',
      ),
      isNull,
    );
  });

  test('refusals explain themselves and leave the project alone', () {
    final project = fullProject();
    String? problem(int from, int to) => barIntervalMoveProblem(
      project,
      sectionId: 's1',
      fromBar: from,
      toBarExclusive: to,
    );
    expect(problem(0, 8), contains('empty'));
    expect(problem(3, 3), isNotNull);
    expect(problem(-1, 3), isNotNull);
    expect(problem(6, 9), isNotNull);
    expect(
      barIntervalMoveProblem(
        project,
        sectionId: 'missing',
        fromBar: 0,
        toBarExclusive: 1,
      ),
      isNotNull,
    );
    expect(
      moveBarIntervalToNewSection(
        project,
        sectionId: 's1',
        fromBar: 0,
        toBarExclusive: 8,
      ),
      isNull,
    );

    // An audio clip crossing a boundary refuses the move.
    final audioProject = _project(
      section: SongSection(
        id: 's',
        lengthBars: 8,
        order: 0,
        lanes: [
          SongLane(
            id: 'a',
            kind: SongLaneKind.audio,
            order: 0,
            blocks: [
              SongBlock(id: 'ba', startBar: 0, spanBars: 8, audioClipId: 'c'),
            ],
          ),
        ],
      ),
    );
    expect(
      barIntervalMoveProblem(
        audioProject,
        sectionId: 's',
        fromBar: 2,
        toBarExclusive: 5,
      ),
      contains('audio clip'),
    );

    // A pattern-repeating lane refuses: its stored blocks are one tile.
    final repeating = _project(
      section: SongSection(
        id: 's',
        lengthBars: 8,
        order: 0,
        lanes: [
          SongLane(
            id: 'm',
            kind: SongLaneKind.melody,
            order: 0,
            repeat: 4,
            blocks: [SongBlock(id: 'bm', startBar: 0, spanBars: 2)],
          ),
        ],
      ),
    );
    expect(
      barIntervalMoveProblem(
        repeating,
        sectionId: 's',
        fromBar: 2,
        toBarExclusive: 5,
      ),
      contains('repeats its pattern'),
    );
  });

  group('a pattern that repeats plays on after the cut', () {
    GuitarStrumPattern strum(int lengthTicks, List<int> ticks) =>
        GuitarStrumPattern(
          id: 'strum',
          name: 'Strum',
          lengthTicks: lengthTicks,
          events: [
            for (final (index, tick) in ticks.indexed)
              GuitarStrumEvent(
                tick: tick,
                direction: index.isEven
                    ? GuitarStrumDirection.down
                    : GuitarStrumDirection.up,
              ),
          ],
        );

    DrumPattern drums(int lengthTicks, List<int> kick, List<int> snare) =>
        DrumPattern(
          id: 'drums',
          name: 'Drums',
          lengthTicks: lengthTicks,
          lanes: [
            DrumLaneSequence(laneId: DrumLaneId.kick, activeTicks: kick),
            DrumLaneSequence(laneId: DrumLaneId.snare, activeTicks: snare),
          ],
        );

    SongwriterProjectSnapshot song({
      required SongLane lane,
      GuitarStrumPattern? strumPattern,
      DrumPattern? drumPattern,
    }) => _project(
      section: SongSection(
        id: 's',
        lengthBars: 8,
        order: 0,
        lanes: [
          const SongLane(
            id: 'chords',
            kind: SongLaneKind.harmony,
            order: 0,
            harmonyInstrument: HarmonyLaneInstrument.fretboard,
            blocks: [
              SongBlock(
                id: 'c',
                startBar: 0,
                spanBars: 8,
                chordRootPc: 0,
                chordQuality: '',
              ),
            ],
          ),
          lane,
        ],
      ),
      strumPatterns: [?strumPattern],
      drumPatterns: [?drumPattern],
    );

    SongwriterProjectSnapshot rhythmSong(
      GuitarStrumPattern pattern, {
      bool? replacesHit = true,
      int startBar = 0,
      int spanBars = 8,
    }) => song(
      strumPattern: pattern,
      lane: SongLane(
        id: 'rhythm',
        kind: SongLaneKind.guitarStrum,
        order: 1,
        anchorLaneId: 'chords',
        rhythmReplacesHit: replacesHit,
        blocks: [
          SongBlock(
            id: 'r',
            startBar: startBar,
            spanBars: spanBars,
            patternId: 'strum',
            saveId: 'strumSave',
          ),
        ],
      ),
    );

    SongwriterProjectSnapshot drumSong(
      DrumPattern pattern, {
      int startBar = 0,
      int spanBars = 8,
    }) => song(
      drumPattern: pattern,
      lane: SongLane(
        id: 'drumLane',
        kind: SongLaneKind.drum,
        order: 1,
        blocks: [
          SongBlock(
            id: 'd',
            startBar: startBar,
            spanBars: spanBars,
            patternId: 'drums',
            saveId: 'drumSave',
          ),
        ],
      ),
    );

    SongwriterProjectSnapshot move(
      SongwriterProjectSnapshot project,
      int fromBar,
      int toBar,
    ) {
      var counter = 0;
      return moveBarIntervalToNewSection(
        project,
        sectionId: 's',
        fromBar: fromBar,
        toBarExclusive: toBar,
        idFactory: () => 'new${counter++}',
      )!;
    }

    /// Every interval of the section: each bar must start what it started.
    void expectSameBars(SongwriterProjectSnapshot project) {
      final before = _bars(project);
      for (var from = 0; from < 8; from++) {
        for (var to = from + 1; to <= 8; to++) {
          if (from == 0 && to == 8) continue;
          expect(_bars(move(project, from, to)), [
            ...before.sublist(0, from),
            ...before.sublist(to),
            ...before.sublist(from, to),
          ], reason: 'bars ${from + 1}-$to');
        }
      }
    }

    final strums = {
      'one bar': strum(measure, [0, 6, 8]),
      'two bars, the second at rest': strum(2 * measure, [0, 4, 10]),
      'four bars': strum(4 * measure, [0, 18, 36, 52, 60]),
      // Three beats against bars of four.
      'another meter': strum(12, [0, 4, 10]),
    };
    for (final MapEntry(key: name, value: pattern) in strums.entries) {
      for (final replacesHit in [null, true]) {
        test('rhythm of $name, replaces the hit: $replacesHit', () {
          expectSameBars(rhythmSong(pattern, replacesHit: replacesHit));
          expectSameBars(
            rhythmSong(
              pattern,
              replacesHit: replacesHit,
              startBar: 1,
              spanBars: 6,
            ),
          );
        });
      }
    }

    final loops = {
      'one bar': drums(measure, [0, 8], [4, 12]),
      'two bars': drums(2 * measure, [0, 10, 16], [4, 28]),
      'four bars': drums(4 * measure, [0, 20, 40], [4, 36, 63]),
      'eight bars': drums(8 * measure, [0, 34, 96], [48, 127]),
      'another meter': drums(12, [0, 6], [9]),
    };
    for (final MapEntry(key: name, value: pattern) in loops.entries) {
      test('drums of $name', () {
        expectSameBars(drumSong(pattern));
        expectSameBars(drumSong(pattern, startBar: 1, spanBars: 6));
      });
    }

    List<(int, int, String?, String?)> blocksOf(
      SongwriterProjectSnapshot project,
      int section,
      SongLaneKind kind,
    ) => [
      for (final block
          in project.sections[section].lanes
              .firstWhere((lane) => lane.kind == kind)
              .blocks)
        (block.startBar, block.spanBars, block.patternId, block.saveId),
    ];

    test('a one-bar pattern stays one, with its save', () {
      final rhythm = move(rhythmSong(strums['one bar']!), 2, 4);
      expect(rhythm.guitarStrumPatterns, hasLength(1));
      expect(blocksOf(rhythm, 0, SongLaneKind.guitarStrum), [
        (0, 2, 'strum', 'strumSave'),
        (2, 4, 'strum', 'strumSave'),
      ]);
      expect(blocksOf(rhythm, 1, SongLaneKind.guitarStrum), [
        (0, 2, 'strum', 'strumSave'),
      ]);

      final drum = move(drumSong(loops['one bar']!), 2, 4);
      expect(drum.drumPatterns, hasLength(1));
      expect(blocksOf(drum, 0, SongLaneKind.drum), [
        (0, 2, 'drums', 'drumSave'),
        (2, 4, 'drums', 'drumSave'),
      ]);
      expect(blocksOf(drum, 1, SongLaneKind.drum), [
        (0, 2, 'drums', 'drumSave'),
      ]);
    });

    test('a longer rhythm finishes its pass on a turned copy', () {
      final moved = move(rhythmSong(strums['four bars']!), 1, 2);
      final turned = {
        for (final pattern in moved.guitarStrumPatterns)
          pattern.id: (pattern.name, pattern.lengthTicks ~/ measure),
      };
      expect(turned.values, [
        ('Strum', 4),
        ('Strum from bar 2', 4),
        ('Strum from bar 3', 4),
      ]);
      final source = blocksOf(moved, 0, SongLaneKind.guitarStrum);
      expect(
        [for (final block in source) (block.$1, block.$2, block.$4)],
        [(0, 1, 'strumSave'), (1, 2, null), (3, 4, 'strumSave')],
      );
      expect(source.first.$3, 'strum');
      expect(turned[source[1].$3]?.$1, 'Strum from bar 3');
      expect(source.last.$3, 'strum');
      final ids = [
        for (final section in moved.sections)
          for (final lane in section.lanes)
            for (final block in lane.blocks) block.id,
      ];
      expect(ids.toSet(), hasLength(ids.length));
    });

    test('drums longer than their bars keep only what they play', () {
      final moved = move(drumSong(loops['eight bars']!), 2, 5);
      expect(
        [for (final pattern in moved.drumPatterns) pattern.lengthTicks],
        [8 * measure, 2 * measure, 3 * measure, 3 * measure],
      );
      expect(blocksOf(moved, 1, SongLaneKind.drum).single.$4, isNull);
    });
  });
}
