/// The rhythm of a chord track, in one section.
///
/// A rhythm lives in a Guitar Strum lane anchored to the track's Harmony lane:
/// its blocks say which [GuitarStrumPattern] plays in which bars. The user
/// never sees that lane; they give a chord track a rhythm for the section or
/// for some of its bars, and take it off again. These operations write the lane
/// for them.
///
/// Bars outside the range an operation changes keep playing what they played,
/// also when the range starts or ends inside a pattern of more than one bar.
/// Only a stroke still ringing at the start of the range is cut there.
library;

import 'dart:math' as math;

import '../../models/harmony_lane_instrument.dart';
import '../../models/songwriter.dart';
import 'save_system_rules.dart' show generateId;
import 'songwriter_pattern_turn_rules.dart';
import 'songwriter_rules.dart';

// ── What sounds ──

/// Whether [pattern] has at least one stroke.
bool strumPatternHasStrokes(GuitarStrumPattern pattern) => pattern.events.any(
  (event) => event.tick >= 0 && event.tick < pattern.lengthTicks,
);

/// The bars of [section] in which the strokes of [lane], a Guitar Strum lane,
/// take the place of its chord track's hit. Empty when the rhythm plays along
/// with the hit or is muted; a pattern without strokes leaves the hit alone.
Set<int> barsWithoutChordHit(
  SongSection section,
  SongLane lane,
  Map<String, GuitarStrumPattern> patterns,
) {
  if (lane.kind != SongLaneKind.guitarStrum ||
      lane.rhythmReplacesHit != true ||
      lane.muted) {
    return const {};
  }
  return {
    for (final block in tileLaneBlocks(
      lane,
      sectionLengthBars: section.lengthBars,
    ))
      if (patterns[block.patternId] case final pattern?
          when strumPatternHasStrokes(pattern))
        for (
          var bar = block.startBar;
          bar < math.min(block.endBar, section.lengthBars);
          bar++
        )
          bar,
  };
}

// ── Starters ──

/// Rhythms to begin with, written for the meter of [config]. They belong to no
/// project until [assignRhythm] gives one to a track.
List<GuitarStrumPattern> starterRhythms(SongwriterConfig config) {
  final measure = config.measureTicks;
  final beat = config.ticksPerBeat;
  final half = beat ~/ 2;
  // 6/8, 9/8 and 12/8 are felt in groups of three eighths.
  final compound =
      config.beatUnit == 8 &&
      config.beatsPerBar > 3 &&
      config.beatsPerBar % 3 == 0;
  final pulse = compound ? beat * 3 : beat;
  final pulses = [for (var tick = 0; tick < measure; tick += pulse) tick];
  final eighth = config.beatUnit == 8 ? beat : half;

  GuitarStrumPattern starter(
    String id,
    String name,
    Iterable<(int, GuitarStrumDirection)> strokes,
  ) => GuitarStrumPattern(
    id: 'starter-$id',
    name: name,
    lengthTicks: measure,
    events: [
      for (final (tick, direction) in strokes)
        GuitarStrumEvent(tick: tick, direction: direction),
    ],
  );
  const down = GuitarStrumDirection.down;
  const up = GuitarStrumDirection.up;

  return [
    starter('every-beat', 'Every beat', [
      for (final tick in pulses) (tick, down),
    ]),
    starter('eighths', 'Eighths', [
      for (var tick = 0; tick < measure; tick += eighth)
        (tick, (tick ~/ eighth).isEven ? down : up),
    ]),
    starter('off-beat', 'Off-beat', [
      for (final tick in pulses) (tick + (compound ? beat * 2 : half), up),
    ]),
    starter(
      'folk',
      'Folk',
      compound
          ? [
              for (final tick in pulses) ...[
                (tick, down),
                (tick + beat * 2, up),
              ],
            ]
          : config.beatsPerBar == 4
          // Down, down-up, up-down-up: the third beat is left to ring.
          ? [
              (0, down),
              (beat, down),
              (beat + half, up),
              (beat * 2 + half, up),
              (beat * 3, down),
              (beat * 3 + half, up),
            ]
          : [
              (0, down),
              for (final tick in pulses.skip(1)) ...[
                (tick, down),
                (tick + half, up),
              ],
            ],
    ),
  ];
}

// ── Changes ──

/// The Guitar Strum lanes assigned to [harmonyLaneId], silent ones included.
/// The app makes one at most; a file could hold more.
List<SongLane> _rhythmLanes(SongSection section, String harmonyLaneId) => [
  for (final lane in section.lanes)
    if (lane.kind == SongLaneKind.guitarStrum &&
        lane.anchorLaneId == harmonyLaneId)
      lane,
];

SongSection? _sectionOf(SongwriterProjectSnapshot project, String sectionId) =>
    project.sections.where((section) => section.id == sectionId).firstOrNull;

/// Why the rhythm of the chord track [harmonyLaneId] cannot change in bars
/// `[fromBar, toBarExclusive)` of [sectionId], as a user-facing sentence, or
/// null when it can. Without bars, the change is to the whole section.
String? rhythmChangeProblem(
  SongwriterProjectSnapshot project, {
  required String sectionId,
  required String harmonyLaneId,
  int fromBar = 0,
  int? toBarExclusive,
}) {
  final section = _sectionOf(project, sectionId);
  if (section == null) return 'That section is no longer available.';
  if (!section.lanes.any(
    (lane) => lane.id == harmonyLaneId && lane.kind == SongLaneKind.harmony,
  )) {
    return 'That chord track is no longer available.';
  }
  final length = section.lengthBars;
  final toBar = toBarExclusive ?? length;
  if (fromBar < 0 || toBar > length || fromBar >= toBar) {
    return 'Choose bars between 1 and $length.';
  }
  if (fromBar == 0 && toBar == length) return null;
  // The blocks of a repeating lane say what its first pass plays: a change to
  // some bars of the section would come back in every pass.
  if (_rhythmLanes(section, harmonyLaneId).any((lane) => lane.repeat != 1)) {
    return 'The rhythm of this track repeats over the section, so it cannot '
        'change in some bars only. Choose a rhythm for the whole section.';
  }
  return null;
}

/// Gives the chord track [harmonyLaneId] the rhythm [pattern] in bars
/// `[fromBar, toBarExclusive)` of [sectionId], the whole section without them;
/// null when [rhythmChangeProblem] refuses. A [pattern] the project does not
/// have, such as one of [starterRhythms], is added to it.
///
/// [replacesHit] says whether the strokes take the place of the once-a-bar
/// hit. Null keeps what the track already does, and gives a track that had no
/// rhythm, or a silent one, strokes that replace it. [idFactory] mints the new
/// ids; tests pass a deterministic one.
SongwriterProjectSnapshot? assignRhythm(
  SongwriterProjectSnapshot project, {
  required String sectionId,
  required String harmonyLaneId,
  required GuitarStrumPattern pattern,
  required HarmonyLaneInstrument projectDefault,
  int fromBar = 0,
  int? toBarExclusive,
  bool? replacesHit,
  String Function()? idFactory,
}) {
  if (rhythmChangeProblem(
        project,
        sectionId: sectionId,
        harmonyLaneId: harmonyLaneId,
        fromBar: fromBar,
        toBarExclusive: toBarExclusive,
      ) !=
      null) {
    return null;
  }
  final edit = _RhythmEdit(project, idFactory ?? generateId);
  final section = _sectionOf(project, sectionId)!;
  final toBar = toBarExclusive ?? section.lengthBars;
  final block = SongBlock(
    id: edit.id(),
    startBar: fromBar,
    spanBars: toBar - fromBar,
    patternId: edit.patternIdOf(pattern),
  );
  final rhythm = _rhythmLanes(section, harmonyLaneId).firstOrNull;
  if (rhythm == null) {
    final harmony = section.lanes.firstWhere((l) => l.id == harmonyLaneId);
    return edit.apply(section, [
      ...section.lanes,
      SongLane(
        id: edit.id(),
        kind: SongLaneKind.guitarStrum,
        order: section.lanes.length,
        anchorLaneId: harmonyLaneId,
        // The strokes sound where the hits did.
        volume: harmony.volume,
        pan: harmony.pan,
        muted: harmony.muted,
        rhythmReplacesHit: replacesHit ?? true,
        blocks: [block],
      ),
    ]);
  }

  final wasSilent =
      rhythm.blocks.isEmpty ||
      guitarStrumAnchorLane(section, rhythm, projectDefault: projectDefault) ==
          null;
  return edit.apply(section, [
    for (final lane in section.lanes)
      if (lane.id == rhythm.id)
        lane.copyWith(
          repeat: 1,
          blocks: [...edit.blocksOutside(lane, section, fromBar, toBar), block]
            ..sort((a, b) => a.startBar.compareTo(b.startBar)),
          rhythmReplacesHit:
              replacesHit ??
              lane.rhythmReplacesHit ??
              (wasSilent ? true : null),
        )
      else if (lane.kind == SongLaneKind.guitarStrum &&
          lane.anchorLaneId == harmonyLaneId)
        ...edit.laneOutside(lane, section, fromBar, toBar)
      else
        lane,
  ]);
}

/// Takes the rhythm off the chord track [harmonyLaneId] in bars
/// `[fromBar, toBarExclusive)` of [sectionId], the whole section without them:
/// its chords play once per bar there. The patterns stay in the project, which
/// comes back as it is when those bars have no rhythm. Null when
/// [rhythmChangeProblem] refuses.
SongwriterProjectSnapshot? removeRhythm(
  SongwriterProjectSnapshot project, {
  required String sectionId,
  required String harmonyLaneId,
  int fromBar = 0,
  int? toBarExclusive,
  String Function()? idFactory,
}) {
  if (rhythmChangeProblem(
        project,
        sectionId: sectionId,
        harmonyLaneId: harmonyLaneId,
        fromBar: fromBar,
        toBarExclusive: toBarExclusive,
      ) !=
      null) {
    return null;
  }
  final edit = _RhythmEdit(project, idFactory ?? generateId);
  final section = _sectionOf(project, sectionId)!;
  final toBar = toBarExclusive ?? section.lengthBars;
  if (!_rhythmLanes(section, harmonyLaneId).any(
    (lane) =>
        lane.blocks.isEmpty ||
        lane.blocks.any((b) => b.startBar < toBar && b.endBar > fromBar),
  )) {
    return project;
  }
  return edit.apply(section, [
    for (final lane in section.lanes)
      if (lane.kind == SongLaneKind.guitarStrum &&
          lane.anchorLaneId == harmonyLaneId)
        ...edit.laneOutside(lane, section, fromBar, toBar)
      else
        lane,
  ]);
}

/// Lets the strokes of the chord track [harmonyLaneId] take the place of its
/// once-a-bar hit in [sectionId], or play along with it; [project] itself when
/// they already do. Null when the track has no rhythm there.
SongwriterProjectSnapshot? setRhythmReplacesHit(
  SongwriterProjectSnapshot project, {
  required String sectionId,
  required String harmonyLaneId,
  required bool replacesHit,
}) {
  final section = _sectionOf(project, sectionId);
  if (section == null) return null;
  final rhythmIds = {
    for (final lane in _rhythmLanes(section, harmonyLaneId)) lane.id,
  };
  if (rhythmIds.isEmpty) return null;
  if (section.lanes.every(
    (lane) =>
        !rhythmIds.contains(lane.id) || lane.rhythmReplacesHit == replacesHit,
  )) {
    return project;
  }
  return _RhythmEdit(project, generateId).apply(section, [
    for (final lane in section.lanes)
      if (rhythmIds.contains(lane.id))
        lane.copyWith(rhythmReplacesHit: replacesHit)
      else
        lane,
  ]);
}

/// Gives the chord track [harmonyLaneId] a copy of the pattern [patternId] to
/// edit, in every block of [sectionId] where the track plays it; the other
/// places that use the pattern keep the original. Null when the track does not
/// play that pattern.
({SongwriterProjectSnapshot project, String patternId})? copyRhythmPattern(
  SongwriterProjectSnapshot project, {
  required String sectionId,
  required String harmonyLaneId,
  required String patternId,
  String Function()? idFactory,
}) {
  final section = _sectionOf(project, sectionId);
  final pattern = project.guitarStrumPatterns
      .where((candidate) => candidate.id == patternId)
      .firstOrNull;
  if (section == null || pattern == null) return null;
  final rhythmIds = {
    for (final lane in _rhythmLanes(section, harmonyLaneId))
      if (lane.blocks.any((block) => block.patternId == patternId)) lane.id,
  };
  if (rhythmIds.isEmpty) return null;
  final edit = _RhythmEdit(project, idFactory ?? generateId);
  final copyId = edit.add(
    pattern.copyWith(name: _copyName(project, pattern.name)),
  );
  return (
    project: edit.apply(section, [
      for (final lane in section.lanes)
        if (rhythmIds.contains(lane.id))
          lane.copyWith(
            blocks: [
              for (final block in lane.blocks)
                if (block.patternId == patternId)
                  blockWithOwnPattern(block, copyId)
                else
                  block,
            ],
          )
        else
          lane,
    ]),
    patternId: copyId,
  );
}

/// `Folk copy`, then `Folk copy 2`.
String _copyName(SongwriterProjectSnapshot project, String name) {
  final taken = {for (final p in project.guitarStrumPatterns) p.name};
  final base = '$name copy';
  if (!taken.contains(base)) return base;
  var number = 2;
  while (taken.contains('$base $number')) {
    number++;
  }
  return '$base $number';
}

/// One change to a section's rhythms, with the patterns it adds.
class _RhythmEdit {
  _RhythmEdit(this.project, this.id);

  final SongwriterProjectSnapshot project;
  final String Function() id;
  final _added = <GuitarStrumPattern>[];

  Iterable<GuitarStrumPattern> get _patterns =>
      project.guitarStrumPatterns.followedBy(_added);

  String add(GuitarStrumPattern pattern) {
    final added = pattern.copyWith(id: id());
    _added.add(added);
    return added.id;
  }

  /// The id of [pattern] in the project: its own, that of one just like it, or
  /// that of a copy added now.
  String patternIdOf(GuitarStrumPattern pattern) {
    for (final candidate in _patterns) {
      if (candidate.id == pattern.id) return candidate.id;
    }
    for (final candidate in _patterns) {
      if (sameStrumPattern(candidate, pattern)) return candidate.id;
    }
    return add(pattern);
  }

  /// [lane]'s blocks with bars `[fromBar, toBar)` of [section] left free.
  List<SongBlock> blocksOutside(
    SongLane lane,
    SongSection section,
    int fromBar,
    int toBar,
  ) => [
    for (final block in lane.blocks) ...[
      if (block.startBar < fromBar)
        // The first part starts where the block did, so its pattern does too.
        block.copyWith(
          spanBars: math.min(block.endBar, fromBar) - block.startBar,
        ),
      if (block.startBar >= section.lengthBars && toBar == section.lengthBars)
        // Past the end of a section made shorter: not part of any choice.
        block
      else if (toBar < section.lengthBars && block.endBar > toBar)
        ..._from(block, toBar),
    ],
  ];

  /// [lane] with bars `[fromBar, toBar)` of [section] left free, or nothing
  /// when no block is left.
  List<SongLane> laneOutside(
    SongLane lane,
    SongSection section,
    int fromBar,
    int toBar,
  ) {
    final blocks = blocksOutside(lane, section, fromBar, toBar);
    return [if (blocks.isNotEmpty) lane.copyWith(repeat: 1, blocks: blocks)];
  }

  /// What [block] plays from [bar] on. A pattern longer than a bar can be on
  /// any of its bars there: the first block finishes that pass on a pattern
  /// that starts from that bar, and the second one takes up the original.
  List<SongBlock> _from(SongBlock block, int bar) {
    if (bar <= block.startBar) return [block];
    final pattern = _patterns
        .where((candidate) => candidate.id == block.patternId)
        .firstOrNull;
    return [
      for (final part in patternPartsFrom(
        bar,
        blockStartBar: block.startBar,
        endBar: block.endBar,
        lengthTicks: pattern?.lengthTicks ?? 0,
        measureTicks: project.config.measureTicks,
      ))
        _part(block, part, pattern),
    ];
  }

  SongBlock _part(
    SongBlock block,
    PatternPart part,
    GuitarStrumPattern? pattern,
  ) {
    final placed = block.copyWith(
      id: id(),
      startBar: part.startBar,
      spanBars: part.endBar - part.startBar,
    );
    if (pattern == null || part.offset == 0) return placed;
    return blockWithOwnPattern(
      placed,
      patternIdOf(
        turnedStrumPattern(
          pattern,
          part.offset,
          measureTicks: project.config.measureTicks,
        ),
      ),
    );
  }

  SongwriterProjectSnapshot apply(SongSection section, List<SongLane> lanes) =>
      project.copyWith(
        guitarStrumPatterns: [...project.guitarStrumPatterns, ..._added],
        sections: [
          for (final candidate in project.sections)
            if (candidate.id == section.id)
              candidate.copyWith(lanes: lanes)
            else
              candidate,
        ],
      );
}
