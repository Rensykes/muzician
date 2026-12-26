/// Moving one whole track to another existing section, and merging a section
/// with the next one. Pure counterparts of two Writer actions; both are
/// lossless or refused with a user-facing reason — never a silent cut,
/// rebind, or drop.
///
/// Track move (`moveLaneToExistingSection`): the lane keeps its id, blocks and
/// placements (`startBar`/`spanBars` unchanged) and is appended to the
/// destination section. A chord track moves whole: its Harmony lane with the
/// Guitar Strum lane that plays it and the Save lanes anchored to it, a null
/// Save anchor made explicit so that the voicings do not rebind to the
/// destination's first chord track. A block that would end past the
/// destination's length refuses the move (the destination is never extended
/// implicitly), and so does moving a rhythm or a voicing lane without the
/// chord track it belongs to. A Guitar Strum lane with a null anchor is
/// explicitly unassigned and travels as-is, as does a lane whose anchor id is
/// already stale (it stays unresolved either way). The track stays the same
/// track of the song, unless the destination already has it: then it becomes a
/// track of its own.
///
/// Merge (`mergeSectionIntoNext`): the next section's bars are appended to
/// this one (its blocks offset by this section's length, patterns, saves and
/// block lyrics untouched) and the next section is removed. The merged
/// section keeps this section's id, label, repeat and section lyrics. Two
/// lanes fuse into one only when they are the same lane by a strict test —
/// same kind, same label, same instrument and guitar sound (Harmony lanes),
/// same sound and source program (Melody lanes), same way of playing the hit
/// (Guitar Strum lanes), same volume/pan/mute, and compatible anchors (a fused
/// Save/Guitar Strum lane's anchors must themselves fuse, or both be
/// unassigned) — otherwise the second section's lane passes over as a
/// distinct lane. Two Harmony lanes whose rhythms could not fuse stay distinct
/// too, each with its own rhythm. Lanes of the same track of the song look for
/// each other first, and one that cannot fuse becomes a track of its own;
/// lanes of different tracks fuse only when neither track plays in the other
/// section and the absorbed one plays nowhere else in the song. Anything that
/// would change meaning refuses instead:
/// a repeating lane or a non-1 repeat on the absorbed section (stored blocks
/// describe one tile / one play), a block placed past its own section's end
/// (an audio clip included: it cannot be offset without leaving its bars),
/// an anchor-less Save lane that would silently gain or lose its implicit
/// primary anchor, and two Guitar Strum lanes that would end up assigned to
/// the same Harmony source (only a file can hold several on one).
///
/// The sentences are for the user, who knows tracks, their rhythm and their
/// voicings, not lanes.
library;

import '../../models/harmony_lane_instrument.dart';
import '../../models/songwriter.dart';
import 'save_system_rules.dart' show generateId;
import 'songwriter_name_rules.dart';
import 'songwriter_rules.dart';
import 'songwriter_track_rules.dart';

SongSection? _sectionById(SongwriterProjectSnapshot project, String id) =>
    project.sections.where((s) => s.id == id).firstOrNull;

/// [lane] with the rhythm and the voicings that belong to it, in the section's
/// order: what moves when the track moves.
List<SongLane> _trackLanes(SongSection section, SongLane lane) => [
  for (final candidate in section.lanes)
    if (candidate.id == lane.id ||
        trackAnchor(section, candidate)?.id == lane.id)
      candidate,
];

/// Why the track of [laneId] in [sourceSectionId] cannot move to
/// [targetSectionId], as a user-facing sentence, or null when the move is
/// allowed. [projectDefault] is the instrument of Harmony lanes that do not
/// name one, for the names in the sentence.
String? laneMoveProblem(
  SongwriterProjectSnapshot project, {
  required String sourceSectionId,
  required String laneId,
  required String targetSectionId,
  HarmonyLaneInstrument projectDefault = HarmonyLaneInstrument.fretboard,
}) {
  final source = _sectionById(project, sourceSectionId);
  final target = _sectionById(project, targetSectionId);
  if (source == null || target == null) {
    return 'That section is no longer available.';
  }
  if (source.id == target.id) return 'Choose a different section.';
  final lane = source.lanes.where((l) => l.id == laneId).firstOrNull;
  if (lane == null) return 'That track is no longer available.';
  String name(SongLane lane) =>
      laneDisplayName(project, source, lane, projectDefault: projectDefault);

  // A rhythm or a voicing lane has no chords without its chord track.
  final anchor = trackAnchor(source, lane);
  if (anchor != null) {
    return lane.kind == SongLaneKind.guitarStrum
        ? '"${name(lane)}" is the rhythm of "${name(anchor)}" in this '
              'section, and would be left without chords.'
        : '"${name(lane)}" plays the chords of "${name(anchor)}" in this '
              'section. Moving it alone would rebind it to another '
              'section\u2019s chords.';
  }

  for (final part in _trackLanes(source, lane)) {
    final what = part.id == lane.id
        ? '"${name(lane)}" has a block'
        : part.kind == SongLaneKind.guitarStrum
        ? 'The rhythm of "${name(lane)}" has a block'
        : '"${name(lane)}" has a voicing';
    for (final block in part.blocks) {
      if (block.endBar > target.lengthBars) {
        return '$what ending at bar ${block.endBar}, past the end of '
            '"${target.label ?? 'the destination section'}" '
            '(${target.lengthBars} bars). Shorten it or lengthen that '
            'section first.';
      }
    }
  }
  return null;
}

/// Returns [project] with the whole track of [laneId] moved from
/// [sourceSectionId] to the end of [targetSectionId], or null when
/// [laneMoveProblem] refuses it. Its lanes keep their ids and every placement;
/// both sections' lane orders are renumbered contiguously. [idFactory] mints
/// the track id of a track the destination already has.
SongwriterProjectSnapshot? moveLaneToExistingSection(
  SongwriterProjectSnapshot project, {
  required String sourceSectionId,
  required String laneId,
  required String targetSectionId,
  String Function()? idFactory,
}) {
  if (laneMoveProblem(
        project,
        sourceSectionId: sourceSectionId,
        laneId: laneId,
        targetSectionId: targetSectionId,
      ) !=
      null) {
    return null;
  }
  final source = _sectionById(project, sourceSectionId)!;
  final target = _sectionById(project, targetSectionId)!;
  final lane = source.lanes.firstWhere((l) => l.id == laneId);
  final trackId = laneTrackId(source, lane);
  final moved = [
    for (final part in _trackLanes(source, lane))
      if (part.id == lane.id)
        part.copyWith(
          trackId: laneOfTrack(target, trackId) == null
              ? trackId
              : (idFactory ?? generateId)(),
        )
      else
        part.copyWith(anchorLaneId: lane.id),
  ];
  final movedIds = {for (final part in moved) part.id};
  List<SongLane> renumbered(List<SongLane> lanes) => [
    for (var i = 0; i < lanes.length; i++) lanes[i].copyWith(order: i),
  ];
  return project.copyWith(
    sections: [
      for (final section in project.sections)
        if (section.id == sourceSectionId)
          section.copyWith(
            lanes: renumbered(
              section.lanes.where((l) => !movedIds.contains(l.id)).toList(),
            ),
          )
        else if (section.id == targetSectionId)
          section.copyWith(lanes: renumbered([...section.lanes, ...moved]))
        else
          section,
    ],
  );
}

/// The fields a kind does not use are null on both lanes.
bool _sameLaneForFusion(SongLane a, SongLane b) =>
    a.kind == b.kind &&
    a.label == b.label &&
    a.harmonyInstrument == b.harmonyInstrument &&
    a.guitarTone == b.guitarTone &&
    a.melodySound == b.melodySound &&
    a.sourceProgram == b.sourceProgram &&
    a.rhythmReplacesHit == b.rhythmReplacesHit &&
    a.volume == b.volume &&
    a.pan == b.pan &&
    a.muted == b.muted;

/// Whether the rhythms of two chord tracks can become the rhythm of one. A
/// track without a rhythm takes the other's.
bool _rhythmsCanFuse(
  SongSection first,
  SongLane a,
  SongSection second,
  SongLane b,
) {
  Iterable<SongLane> rhythms(SongSection section, SongLane chords) =>
      section.lanes.where(
        (lane) =>
            lane.kind == SongLaneKind.guitarStrum &&
            lane.anchorLaneId == chords.id,
      );
  return rhythms(first, a).every(
    (own) =>
        rhythms(second, b).every((other) => _sameLaneForFusion(own, other)),
  );
}

bool _blocksOverlap(SongBlock a, SongBlock b) =>
    a.startBar < b.endBar && b.startBar < a.endBar;

/// Builds the merged project or the refusal reason; shared by
/// [sectionMergeProblem] and [mergeSectionIntoNext] so the dialog and the
/// store can never disagree.
({SongwriterProjectSnapshot? project, String? problem}) _mergeWithNext(
  SongwriterProjectSnapshot project,
  String sectionId, {
  HarmonyLaneInstrument projectDefault = HarmonyLaneInstrument.fretboard,
}) {
  String name(SongSection section, SongLane lane) =>
      laneDisplayName(project, section, lane, projectDefault: projectDefault);
  final index = project.sections.indexWhere((s) => s.id == sectionId);
  if (index < 0) {
    return (project: null, problem: 'That section is no longer available.');
  }
  if (index + 1 >= project.sections.length) {
    return (
      project: null,
      problem: 'This is the last section; there is no next section to merge.',
    );
  }
  final first = project.sections[index];
  final second = project.sections[index + 1];

  if (second.repeat != 1) {
    return (
      project: null,
      problem:
          '"${second.label ?? 'The next section'}" plays '
          '${second.repeat} times. Merging it into '
          '"${first.label ?? 'this section'}" would lose that repeat, '
          'so set its repeat to 1 first.',
    );
  }
  for (final section in [first, second]) {
    for (final lane in section.lanes) {
      if (lane.repeat != 1) {
        return (
          project: null,
          problem:
              '"${name(section, lane)}" repeats its pattern '
              '${lane.repeat} times; merging would change what it tiles over. '
              'Set its repeat to 1 first.',
        );
      }
      for (final block in lane.blocks) {
        if (block.endBar > section.lengthBars || block.startBar < 0) {
          return (
            project: null,
            problem:
                '"${name(section, lane)}" has a block outside '
                '"${section.label ?? 'its section'}" (bars '
                '${section.lengthBars}); merging cannot place it. '
                'Move it inside first.',
          );
        }
      }
    }
  }

  // Fuse(second lane) -> first lane, matched in order. Harmony lanes fuse
  // first so Save/Guitar Strum anchor compatibility can be judged against
  // the fusion map.
  final fusedInto = <String, SongLane>{};
  final usedFirstIds = <String>{};
  // A rhythm or a voicing lane goes where its chord track goes, which its
  // anchor decides below.
  bool tracksCanFuse(SongLane other, SongLane candidate) {
    if (trackAnchor(first, other) != null ||
        trackAnchor(second, candidate) != null) {
      return true;
    }
    final track = laneTrackId(first, other);
    final absorbed = laneTrackId(second, candidate);
    return track == absorbed ||
        (laneOfTrack(second, track) == null &&
            project.sections.every(
              (section) =>
                  section.id == second.id ||
                  laneOfTrack(section, absorbed) == null,
            ));
  }

  SongLane? fuseTargetFor(SongLane candidate) {
    for (final other in first.lanes) {
      if (usedFirstIds.contains(other.id)) continue;
      if (!tracksCanFuse(other, candidate)) continue;
      if (!_sameLaneForFusion(other, candidate)) continue;
      if (candidate.kind == SongLaneKind.harmony &&
          !_rhythmsCanFuse(first, other, second, candidate)) {
        continue;
      }
      if (candidate.kind == SongLaneKind.save ||
          candidate.kind == SongLaneKind.guitarStrum) {
        // Anchors must land on the same lane: both unassigned, the same
        // stale id, or anchors that fuse into one another (judged once
        // Harmony fusion is known; Harmony lanes are matched first below).
        final otherAnchor = other.anchorLaneId;
        final candidateAnchor = candidate.anchorLaneId;
        if (candidate.kind == SongLaneKind.guitarStrum &&
            otherAnchor == null &&
            candidateAnchor == null) {
          return other;
        }
        if (otherAnchor != null &&
            candidateAnchor != null &&
            otherAnchor == candidateAnchor) {
          return other;
        }
        final mapped = candidateAnchor == null
            ? null
            : fusedInto[candidateAnchor]?.id;
        if (candidateAnchor != null &&
            mapped != null &&
            mapped == otherAnchor) {
          return other;
        }
        if (candidate.kind == SongLaneKind.save &&
            otherAnchor == null &&
            candidateAnchor == null) {
          // Both resolve to their section's primary; fusible only when the
          // primaries fuse into each other (checked by the caller via the
          // Harmony map, which is complete before Save lanes are matched).
          final secondPrimary = primaryHarmonyLane(second);
          final firstPrimary = primaryHarmonyLane(first);
          if (secondPrimary != null &&
              firstPrimary != null &&
              fusedInto[secondPrimary.id]?.id == firstPrimary.id) {
            return other;
          }
        }
        continue;
      }
      return other;
    }
    return null;
  }

  // Harmony lanes first, in the second section's lane order.
  for (final lane in second.lanes.where(
    (l) => l.kind == SongLaneKind.harmony,
  )) {
    final target = fuseTargetFor(lane);
    if (target != null) {
      fusedInto[lane.id] = target;
      usedFirstIds.add(target.id);
    }
  }
  for (final lane in second.lanes.where(
    (l) => l.kind != SongLaneKind.harmony,
  )) {
    final target = fuseTargetFor(lane);
    if (target != null) {
      // A fused lane must not gain overlapping blocks; with every block
      // inside its own section this cannot happen across the seam, but a
      // pre-existing overlap inside one section stays visible rather than
      // being baked in silently by keeping the lanes distinct.
      final combined = [
        ...target.blocks,
        for (final b in lane.blocks)
          b.copyWith(startBar: b.startBar + first.lengthBars),
      ];
      var overlaps = false;
      for (var i = 0; i < combined.length && !overlaps; i++) {
        for (var j = i + 1; j < combined.length; j++) {
          if (_blocksOverlap(combined[i], combined[j])) overlaps = true;
        }
      }
      if (!overlaps) {
        fusedInto[lane.id] = target;
        usedFirstIds.add(target.id);
      }
    }
  }

  // An anchor-less Save lane in either section resolves to its primary. It
  // may only merge when that primary survives as the merged primary (first
  // section's lanes are untouched, so first's are fine unless first has no
  // Harmony lane and the merged section gains one) or when its primary fuses
  // into the merged primary; otherwise it would silently gain/lose chords.
  final mergedPrimary = primaryHarmonyLane(first);
  for (final lane in [...first.lanes, ...second.lanes]) {
    if (lane.kind != SongLaneKind.save || lane.anchorLaneId != null) continue;
    final own = first.lanes.contains(lane) ? first : second;
    if (primaryHarmonyLane(own) != null) continue; // resolved before merge
    final gainsPrimary =
        mergedPrimary != null ||
        second.lanes.any((l) => l.kind == SongLaneKind.harmony);
    if (gainsPrimary) {
      return (
        project: null,
        problem:
            '"${name(own, lane)}" has no chord track to play in '
            'its section; merging would silently give it one. '
            'Add a chord track for it, or remove it first.',
      );
    }
  }

  List<SongBlock> offsetBlocks(List<SongBlock> blocks) => [
    for (final b in blocks) b.copyWith(startBar: b.startBar + first.lengthBars),
  ];

  final mergedLanes = <SongLane>[];
  for (final lane in first.lanes) {
    final fused = second.lanes.where((l) => fusedInto[l.id]?.id == lane.id);
    var blocks = lane.blocks;
    for (final extra in fused) {
      blocks = [...blocks, ...offsetBlocks(extra.blocks)];
    }
    blocks = [...blocks]..sort((a, b) => a.startBar.compareTo(b.startBar));
    mergedLanes.add(lane.copyWith(blocks: blocks));
  }
  for (final lane in second.lanes) {
    if (fusedInto.containsKey(lane.id)) continue;
    // Distinct lane passes over keeping its id; only its anchor is remapped
    // when the anchor lane fused into a first-section lane. A null Save
    // anchor becomes explicit pointing at the (possibly fused) primary, so
    // it keeps playing the same chords rather than the merged primary.
    var anchorLaneId = lane.anchorLaneId;
    var clearAnchor = false;
    if (lane.kind == SongLaneKind.save && lane.anchorLaneId == null) {
      final primary = primaryHarmonyLane(second);
      if (primary != null) {
        anchorLaneId = fusedInto[primary.id]?.id ?? primary.id;
        clearAnchor = false;
      }
    } else if (anchorLaneId != null && fusedInto.containsKey(anchorLaneId)) {
      anchorLaneId = fusedInto[anchorLaneId]!.id;
    }
    final sameTrackStays =
        trackAnchor(second, lane) == null &&
        laneOfTrack(first, laneTrackId(second, lane)) != null;
    mergedLanes.add(
      lane.copyWith(
        blocks: offsetBlocks(lane.blocks),
        anchorLaneId: anchorLaneId,
        clearAnchorLaneId: clearAnchor,
        trackId: sameTrackStays ? generateId() : null,
      ),
    );
  }

  // A merged section keeps the one-strum-per-Harmony-source rule.
  final strumAnchors = <String>{};
  for (final lane in mergedLanes) {
    if (lane.kind != SongLaneKind.guitarStrum || lane.anchorLaneId == null) {
      continue;
    }
    if (!strumAnchors.add(lane.anchorLaneId!)) {
      return (
        project: null,
        problem:
            'Both sections have a rhythm for the same chord track, and the '
            'rhythms play differently. Remove one of them first.',
      );
    }
  }

  final merged = first.copyWith(
    lengthBars: first.lengthBars + second.lengthBars,
    lanes: [
      for (var i = 0; i < mergedLanes.length; i++)
        mergedLanes[i].copyWith(order: i),
    ],
  );
  return (
    project: project.copyWith(
      sections: [
        for (var i = 0; i < project.sections.length; i++)
          if (i == index) merged else if (i != index + 1) project.sections[i],
      ].asMap().entries.map((e) => e.value.copyWith(order: e.key)).toList(),
    ),
    problem: null,
  );
}

/// Why [sectionId] cannot merge with the next section, as a user-facing
/// sentence, or null when the merge is allowed.
String? sectionMergeProblem(
  SongwriterProjectSnapshot project,
  String sectionId, {
  HarmonyLaneInstrument projectDefault = HarmonyLaneInstrument.fretboard,
}) =>
    _mergeWithNext(project, sectionId, projectDefault: projectDefault).problem;

/// Returns [project] with [sectionId] merged with the section right after
/// it (see the library header for the exact semantics), or null when
/// [sectionMergeProblem] refuses the merge.
SongwriterProjectSnapshot? mergeSectionIntoNext(
  SongwriterProjectSnapshot project,
  String sectionId,
) => _mergeWithNext(project, sectionId).project;
