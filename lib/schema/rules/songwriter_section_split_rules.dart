/// Moving a bar interval out of a section into a new section.
///
/// Pure counterpart of the Writer's "Move bars to new section" action. The
/// interval is in section-local bars, `[fromBar, toBarExclusive)`. Only lanes
/// that carry a block inside the interval are cloned into the new section
/// (new lane ids, anchors remapped onto the clones); a lane with nothing in
/// the interval stays only in the source, so the new section never gains
/// empty cloned lanes. The one exception is an anchor lane: when a moved
/// Save/Guitar Strum lane anchors to a Harmony lane that has no block in the
/// interval (explicitly, or — for a Save lane — implicitly through the
/// section's primary Harmony lane), that Harmony lane is cloned too, empty,
/// so the moved lane keeps resolving to the same harmony instead of silently
/// rebinding or dangling. The blocks that fall inside the interval are
/// re-based to bar 0, crossing blocks are split at the interval boundaries,
/// and blocks after the interval shift left in the source. Harmony blocks
/// keep their chord
/// (sub-bar [ChordSegment]s are partitioned at the cut). A melody block that
/// is cut gets a sliced copy of its pattern (notes clipped at the cut, as an
/// import cut does), and so does a drum block where it plays less than a whole
/// pass; shared patterns and the placements still referencing them are
/// untouched. Drums and rhythms repeat their pattern over the block, so each
/// piece goes on from the bar the pattern had reached: on the pattern itself
/// when that is its first bar, and otherwise on a copy until the pass ends. A
/// rhythm's copy is turned, not sliced: it keeps its length and its strokes,
/// so a bar of rest stays silent instead of getting the chord's hit back. Audio
/// blocks cannot be cut without losing clip audio, so an interval that
/// crosses one is refused instead. Lanes that tile a repeating pattern
/// (`repeat != 1`) are refused for the same reason: their stored blocks
/// describe only the first tile, so a timeline interval has no stored
/// content to move. The new section plays once (`repeat` 1); the source
/// keeps its repeat count and its per-verse lyrics, and the moved blocks
/// keep their own lyrics.
///
/// Every cloned lane stays the track it was cut from (see
/// `songwriter_track_rules.dart`), so the tracks the new section lacks can be
/// told from those it has.
library;

import '../../models/arrangement_content.dart';
import '../../models/harmony_lane_instrument.dart';
import '../../models/songwriter.dart';
import 'save_system_rules.dart' show generateId;
import 'songwriter_name_rules.dart' show laneDisplayName;
import 'songwriter_pattern_turn_rules.dart';
import 'songwriter_track_rules.dart';

/// Why bars `[fromBar, toBarExclusive)` cannot move out of [sectionId], as a
/// user-facing sentence, or null when the move is allowed.
String? barIntervalMoveProblem(
  SongwriterProjectSnapshot project, {
  required String sectionId,
  required int fromBar,
  required int toBarExclusive,
  HarmonyLaneInstrument projectDefault = HarmonyLaneInstrument.fretboard,
}) {
  final section = project.sections
      .where((candidate) => candidate.id == sectionId)
      .firstOrNull;
  if (section == null) return 'That section is no longer available.';
  final length = section.lengthBars;
  if (fromBar < 0 || toBarExclusive > length || fromBar >= toBarExclusive) {
    return 'Choose bars between 1 and $length.';
  }
  if (fromBar == 0 && toBarExclusive == length) {
    return 'Moving every bar would leave this section empty. '
        'Choose a smaller interval, or rename the section.';
  }
  for (final lane in section.lanes) {
    if (lane.repeat != 1) {
      final name = laneDisplayName(
        project,
        section,
        lane,
        projectDefault: projectDefault,
      );
      return '"$name" repeats its pattern '
          '${lane.repeat} times, so its bars cannot be cut. '
          'Set its repeat to 1 first.';
    }
    if (lane.kind != SongLaneKind.audio) continue;
    for (final block in lane.blocks) {
      for (final boundary in [fromBar, toBarExclusive]) {
        if (block.startBar < boundary && block.endBar > boundary) {
          return 'An audio clip crosses bar ${boundary + 1}, so the interval '
              'cannot move without cutting the clip. '
              'Choose boundaries outside it.';
        }
      }
    }
  }
  return null;
}

/// Returns [project] with bars `[fromBar, toBarExclusive)` of [sectionId]
/// moved into a new section inserted right after it, or null when
/// [barIntervalMoveProblem] refuses the move. [idFactory] mints the new
/// section, lane, split-block, split-pattern and split-segment ids; tests
/// pass a deterministic one.
SongwriterProjectSnapshot? moveBarIntervalToNewSection(
  SongwriterProjectSnapshot project, {
  required String sectionId,
  required int fromBar,
  required int toBarExclusive,
  String? label,
  String? newSectionId,
  String Function()? idFactory,
}) {
  if (barIntervalMoveProblem(
        project,
        sectionId: sectionId,
        fromBar: fromBar,
        toBarExclusive: toBarExclusive,
      ) !=
      null) {
    return null;
  }
  final id = idFactory ?? generateId;
  final sectionIndex = project.sections.indexWhere((s) => s.id == sectionId);
  final section = project.sections[sectionIndex];
  final measureTicks = project.config.measureTicks;
  final movedBars = toBarExclusive - fromBar;

  final newMelodyPatterns = <NotePattern>[];
  final newDrumPatterns = <DrumPattern>[];
  final newStrumPatterns = <GuitarStrumPattern>[];
  final newPerformances = <String, WriterMelodyPerformance>{};

  String? slicedMelodyPatternId(String patternId, int fromTick, int toTick) {
    final pattern = project.melodyPatterns
        .where((candidate) => candidate.id == patternId)
        .firstOrNull;
    if (pattern == null) return null;
    final notes = <NotePatternNote>[];
    for (final note in pattern.notes) {
      final end = note.startTick + note.durationTicks;
      if (note.startTick >= toTick || end <= fromTick) continue;
      final start =
          (note.startTick > fromTick ? note.startTick : fromTick) - fromTick;
      final clippedEnd = (end < toTick ? end : toTick) - fromTick;
      notes.add(
        note.copyWith(startTick: start, durationTicks: clippedEnd - start),
      );
    }
    final sliced = pattern.copyWith(
      id: id(),
      lengthTicks: toTick - fromTick,
      notes: notes,
    );
    newMelodyPatterns.add(sliced);
    final performance = project.melodyPerformancesByPatternId[patternId];
    if (performance != null) {
      final noteIds = {for (final note in notes) note.id};
      newPerformances[sliced.id] = performance.copyWith(
        fretboardPositionsByNoteId: {
          for (final entry in performance.fretboardPositionsByNoteId.entries)
            if (noteIds.contains(entry.key)) entry.key: entry.value,
        },
      );
    }
    return sliced.id;
  }

  /// The hits [pattern] plays, repeating, in `[fromTick, toTick)` of a block.
  String slicedDrumPatternId(DrumPattern pattern, int fromTick, int toTick) {
    final sliced = pattern.copyWith(
      id: id(),
      lengthTicks: toTick - fromTick,
      lanes: [
        for (final lane in pattern.lanes)
          lane.copyWith(
            activeTicks: {
              for (final hit in lane.activeTicks)
                for (var tick = hit; tick < toTick; tick += pattern.lengthTicks)
                  if (tick >= fromTick) tick - fromTick,
            }.toList()..sort(),
          ),
      ],
    );
    newDrumPatterns.add(sliced);
    return sliced.id;
  }

  String turnedStrumPatternId(GuitarStrumPattern pattern, int offset) {
    final turned = turnedStrumPattern(
      pattern,
      offset,
      measureTicks: measureTicks,
    );
    for (final known in project.guitarStrumPatterns.followedBy(
      newStrumPatterns,
    )) {
      if (sameStrumPattern(known, turned)) return known.id;
    }
    newStrumPatterns.add(turned.copyWith(id: id()));
    return newStrumPatterns.last.id;
  }

  /// Bars `[start, end)` of [block], a drum or rhythm block that is cut, as the
  /// blocks that play them, still in the bars of the section. Null when its
  /// pattern is not in the project.
  List<SongBlock>? repeatingPieces(
    SongLane lane,
    SongBlock block,
    int start,
    int end,
  ) {
    final drums = lane.kind == SongLaneKind.drum
        ? project.drumPatterns
              .where((pattern) => pattern.id == block.patternId)
              .firstOrNull
        : null;
    final strum = lane.kind == SongLaneKind.guitarStrum
        ? project.guitarStrumPatterns
              .where((pattern) => pattern.id == block.patternId)
              .firstOrNull
        : null;
    final lengthTicks = drums?.lengthTicks ?? strum?.lengthTicks ?? 0;
    if (lengthTicks <= 0) return null;

    SongBlock placed(PatternPart part) {
      final piece = block.copyWith(
        id: part.startBar == block.startBar ? block.id : id(),
        startBar: part.startBar,
        spanBars: part.endBar - part.startBar,
      );
      final ticks = piece.spanBars * measureTicks;
      if (part.offset == 0 && (drums == null || ticks >= lengthTicks)) {
        return piece;
      }
      final fromTick = (part.startBar - block.startBar) * measureTicks;
      return blockWithOwnPattern(
        piece,
        drums != null
            ? slicedDrumPatternId(drums, fromTick, fromTick + ticks)
            : turnedStrumPatternId(strum!, part.offset),
      );
    }

    return [
      for (final part in patternPartsFrom(
        start,
        blockStartBar: block.startBar,
        endBar: end,
        lengthTicks: lengthTicks,
        measureTicks: measureTicks,
      ))
        placed(part),
    ];
  }

  List<ChordSegment> slicedSegments(
    SongBlock block,
    int relativeFromTick,
    int relativeToTick,
    bool keepSegmentIds,
  ) {
    if (block.chordSegments.isEmpty) return block.chordSegments;
    return [
      for (final segment in block.chordSegments)
        if (segment.startTick < relativeToTick &&
            segment.startTick + segment.spanTicks > relativeFromTick)
          segment.copyWith(
            id: keepSegmentIds && segment.startTick >= relativeFromTick
                ? segment.id
                : id(),
            startTick:
                (segment.startTick > relativeFromTick
                    ? segment.startTick
                    : relativeFromTick) -
                relativeFromTick,
            spanTicks:
                ((segment.startTick + segment.spanTicks) < relativeToTick
                    ? segment.startTick + segment.spanTicks
                    : relativeToTick) -
                (segment.startTick > relativeFromTick
                    ? segment.startTick
                    : relativeFromTick),
          ),
    ];
  }

  final sourceLanes = <SongLane>[];
  final movedBlocksByLane = <int, List<SongBlock>>{};
  for (var laneIndex = 0; laneIndex < section.lanes.length; laneIndex++) {
    final lane = section.lanes[laneIndex];
    final sourceBlocks = <SongBlock>[];
    final movedBlocks = <SongBlock>[];
    for (final block in lane.blocks) {
      // The block's intersections with before / inside / after, in the
      // section's own bar coordinates.
      final pieces = <({int start, int end, bool moved})>[
        if (block.startBar < fromBar)
          (
            start: block.startBar,
            end: block.endBar < fromBar ? block.endBar : fromBar,
            moved: false,
          ),
        if (block.startBar < toBarExclusive && block.endBar > fromBar)
          (
            start: block.startBar > fromBar ? block.startBar : fromBar,
            end: block.endBar < toBarExclusive ? block.endBar : toBarExclusive,
            moved: true,
          ),
        if (block.endBar > toBarExclusive)
          (
            start: block.startBar > toBarExclusive
                ? block.startBar
                : toBarExclusive,
            end: block.endBar,
            moved: false,
          ),
      ];
      for (var pieceIndex = 0; pieceIndex < pieces.length; pieceIndex++) {
        final piece = pieces[pieceIndex];
        final isWholeBlock =
            piece.start == block.startBar && piece.end == block.endBar;
        int shifted(int bar) => piece.moved
            ? bar - fromBar
            : (bar >= toBarExclusive ? bar - movedBars : bar);
        final target = piece.moved ? movedBlocks : sourceBlocks;
        if (!isWholeBlock) {
          final pieceBlocks = repeatingPieces(
            lane,
            block,
            piece.start,
            piece.end,
          );
          if (pieceBlocks != null) {
            target.addAll([
              for (final part in pieceBlocks)
                part.copyWith(startBar: shifted(part.startBar)),
            ]);
            continue;
          }
        }
        final relativeFrom = (piece.start - block.startBar) * measureTicks;
        final relativeTo = (piece.end - block.startBar) * measureTicks;
        var patternId = block.patternId;
        var clearSaveId = false;
        if (!isWholeBlock &&
            block.patternId != null &&
            lane.kind == SongLaneKind.melody) {
          final slicedId = slicedMelodyPatternId(
            block.patternId!,
            relativeFrom,
            relativeTo,
          );
          if (slicedId != null) {
            patternId = slicedId;
            // A sliced pattern is this placement's own content now; keeping
            // the old canonical link would rewrite shared saves.
            clearSaveId = true;
          }
        }
        final placed = block.copyWith(
          id: piece.start == block.startBar ? block.id : id(),
          startBar: shifted(piece.start),
          spanBars: piece.end - piece.start,
          patternId: patternId,
          clearSaveId: clearSaveId,
          chordSegments: isWholeBlock
              ? block.chordSegments
              : slicedSegments(
                  block,
                  relativeFrom,
                  relativeTo,
                  pieceIndex == 0,
                ),
        );
        target.add(placed);
      }
    }
    sourceBlocks.sort((a, b) => a.startBar.compareTo(b.startBar));
    movedBlocks.sort((a, b) => a.startBar.compareTo(b.startBar));
    sourceLanes.add(lane.copyWith(blocks: sourceBlocks));
    movedBlocksByLane[laneIndex] = movedBlocks;
  }

  // Which lanes travel: every lane with a moved block, plus the anchor lane
  // of a travelling Save/Guitar Strum lane even when that anchor has no moved
  // block of its own (see the header). A Save lane with a null anchor resolves
  // to the section's primary Harmony lane, so that lane is its dependency;
  // a Guitar Strum lane with a null anchor is unassigned and depends on
  // nothing. Anchor lanes keep their source relative order, and a null Save
  // anchor stays null: the cloned primary precedes every other cloned
  // Harmony lane, exactly as in the source, so it stays primary.
  int? anchorLaneIndexOf(SongLane lane) {
    if (lane.kind == SongLaneKind.save && lane.anchorLaneId == null) {
      for (var i = 0; i < section.lanes.length; i++) {
        if (section.lanes[i].kind == SongLaneKind.harmony) return i;
      }
      return null;
    }
    if (lane.anchorLaneId == null) return null;
    for (var i = 0; i < section.lanes.length; i++) {
      if (section.lanes[i].id == lane.anchorLaneId) return i;
    }
    return null;
  }

  final travelled = <int>{
    for (var i = 0; i < section.lanes.length; i++)
      if (movedBlocksByLane[i]!.isNotEmpty) i,
  };
  var grew = true;
  while (grew) {
    grew = false;
    for (final index in travelled.toList()) {
      final anchor = anchorLaneIndexOf(section.lanes[index]);
      if (anchor != null && travelled.add(anchor)) grew = true;
    }
  }
  final laneIdMap = {
    for (final index in travelled) section.lanes[index].id: id(),
  };
  String? remappedAnchor(String? anchorLaneId) =>
      anchorLaneId == null ? null : (laneIdMap[anchorLaneId] ?? anchorLaneId);
  final movedLanes = <SongLane>[
    for (var i = 0; i < section.lanes.length; i++)
      if (travelled.contains(i))
        section.lanes[i].copyWith(
          id: laneIdMap[section.lanes[i].id],
          order: travelled.where((j) => j <= i).length - 1,
          blocks: movedBlocksByLane[i],
          repeat: 1,
          anchorLaneId: remappedAnchor(section.lanes[i].anchorLaneId),
          clearAnchorLaneId: section.lanes[i].anchorLaneId == null,
          trackId: trackAnchor(section, section.lanes[i]) == null
              ? laneTrackId(section, section.lanes[i])
              : null,
        ),
  ];

  final trimmedLabel = label?.trim();
  final newSection = SongSection(
    id: newSectionId ?? id(),
    label: trimmedLabel == null || trimmedLabel.isEmpty ? null : trimmedLabel,
    lengthBars: movedBars,
    order: sectionIndex + 1,
    lanes: movedLanes,
  );
  final sections = [
    for (var i = 0; i < project.sections.length; i++)
      if (i == sectionIndex)
        section.copyWith(
          lengthBars: section.lengthBars - movedBars,
          lanes: sourceLanes,
        )
      else
        project.sections[i],
    // Inserted below by position; order is renumbered afterwards.
  ];
  sections.insert(sectionIndex + 1, newSection);
  return project.copyWith(
    sections: [
      for (var i = 0; i < sections.length; i++) sections[i].copyWith(order: i),
    ],
    melodyPatterns: [...project.melodyPatterns, ...newMelodyPatterns],
    drumPatterns: [...project.drumPatterns, ...newDrumPatterns],
    guitarStrumPatterns: [...project.guitarStrumPatterns, ...newStrumPatterns],
    melodyPerformancesByPatternId: {
      ...project.melodyPerformancesByPatternId,
      ...newPerformances,
    },
  );
}
