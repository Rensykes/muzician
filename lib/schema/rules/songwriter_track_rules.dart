/// Which lanes of a song are the same track.
///
/// Every section owns its lanes, with ids of their own; [SongLane.trackId] says
/// which of them are one track through the song. The rhythm and the voicings of
/// a chord track are part of it and follow its Harmony lane. A rhythm or a
/// voicing lane without a chord track is a track of its own.
///
/// At most one lane of a section plays a given track. Section operations keep
/// that true; see `songwriter_section_ops_rules.dart`.
library;

import '../../models/guitar_sound.dart';
import '../../models/harmony_lane_instrument.dart';
import '../../models/songwriter.dart';
import 'songwriter_rules.dart';

/// The Harmony lane [lane] is the rhythm or the voicings of, or null when it is
/// a track of its own.
///
/// A rhythm belongs to the chord track it names even where it stays silent
/// (see [guitarStrumAnchorLane]): it goes wherever that track goes.
SongLane? trackAnchor(SongSection section, SongLane lane) =>
    switch (lane.kind) {
      SongLaneKind.save => saveAnchorLane(section, lane),
      SongLaneKind.guitarStrum =>
        section.lanes
            .where(
              (candidate) =>
                  candidate.id == lane.anchorLaneId &&
                  candidate.kind == SongLaneKind.harmony,
            )
            .firstOrNull,
      _ => null,
    };

/// The track of the song [lane] plays in [section].
String laneTrackId(SongSection section, SongLane lane) {
  final owner = trackAnchor(section, lane) ?? lane;
  return owner.trackId ?? owner.id;
}

/// The lane that plays the track [trackId] in [section], or null when the
/// section does not have it. For a chord track, its Harmony lane.
SongLane? laneOfTrack(SongSection section, String trackId) => section.lanes
    .where(
      (lane) =>
          trackAnchor(section, lane) == null &&
          (lane.trackId ?? lane.id) == trackId,
    )
    .firstOrNull;

/// One track of the song and the sections it is in, in the song's order.
class SongTrackPlaces {
  SongTrackPlaces._(this.id, this.kind);

  final String id;
  final SongLaneKind kind;
  final List<({int sectionIndex, SongSection section, SongLane lane})> places =
      [];

  /// The place closest to the section at [sectionIndex]; of two as close, the
  /// one before it.
  ({int sectionIndex, SongSection section, SongLane lane}) nearestTo(
    int sectionIndex,
  ) {
    int distance(int index) => (index - sectionIndex).abs();
    return places.reduce(
      (best, place) =>
          distance(place.sectionIndex) < distance(best.sectionIndex)
          ? place
          : best,
    );
  }
}

/// The tracks of the song, each once, in the order they first appear.
List<SongTrackPlaces> songTracks(List<SongSection> sections) {
  final byId = <String, SongTrackPlaces>{};
  for (final (index, section) in sections.indexed) {
    for (final lane in section.lanes) {
      if (trackAnchor(section, lane) != null) continue;
      final id = lane.trackId ?? lane.id;
      final track = byId[id] ??= SongTrackPlaces._(id, lane.kind);
      if (track.places.lastOrNull?.sectionIndex == index) continue;
      track.places.add((sectionIndex: index, section: section, lane: lane));
    }
  }
  return byId.values.toList();
}

/// What tells tracks apart when nothing says which lanes are the same one.
typedef _TrackKey = (SongLaneKind, HarmonyLaneInstrument?, String);

_TrackKey _keyOf(SongLane lane, HarmonyLaneInstrument projectDefault) => (
  lane.kind,
  lane.kind == SongLaneKind.harmony
      ? effectiveHarmonyInstrument(lane, projectDefault)
      : null,
  _givenName(lane),
);

/// The name the user or a file gave [lane], or an empty string. Older projects
/// wrote the names the app came up with as labels.
String _givenName(SongLane lane) {
  final name = (lane.label ?? '')
      .trim()
      .replaceAll(RegExp(r'\s+'), ' ')
      .toLowerCase();
  final generated = switch (lane.kind) {
    SongLaneKind.harmony => const ['harmony', 'chords'],
    SongLaneKind.melody => const ['melody'],
    SongLaneKind.drum => const ['beat', 'drums'],
    SongLaneKind.audio => const ['sample', 'audio'],
    SongLaneKind.guitarStrum => const ['guitar strum', 'rhythm'],
    SongLaneKind.save => const ['save', 'voicing'],
  };
  return generated.contains(name) ? '' : name;
}

/// Gives a track to every lane of [project] that has none, and changes nothing
/// else.
///
/// Section after section, the lanes of the same kind, instrument and name are
/// matched in order: the second "Guitar" of a section is the second "Guitar" of
/// the song. A track takes the id of its first lane, so reading a project twice
/// gives the same tracks. [projectDefault] is the instrument of Harmony lanes
/// that do not name one.
///
/// It runs when a project is read and after every edit, so a lane made for a
/// section continues the track the song already has, unless its maker gave it a
/// track. Returns [project] itself when there is nothing to do.
SongwriterProjectSnapshot assignTrackIds(
  SongwriterProjectSnapshot project, {
  required HarmonyLaneInstrument projectDefault,
}) {
  bool unplaced(SongSection section, SongLane lane) =>
      lane.trackId == null && trackAnchor(section, lane) == null;

  if (!project.sections.any(
    (section) => section.lanes.any((lane) => unplaced(section, lane)),
  )) {
    return project.laneTrackVersion >= laneTrackCurrentVersion
        ? project
        : project.copyWith(laneTrackVersion: laneTrackCurrentVersion);
  }

  final known = <String>{};
  final tracksByKey = <_TrackKey, List<String>>{};
  void remember(SongLane lane, String trackId) {
    known.add(trackId);
    final tracks = tracksByKey[_keyOf(lane, projectDefault)] ??= [];
    if (!tracks.contains(trackId)) tracks.add(trackId);
  }

  for (final section in project.sections) {
    for (final lane in section.lanes) {
      if (lane.trackId != null && trackAnchor(section, lane) == null) {
        remember(lane, lane.trackId!);
      }
    }
  }

  SongSection placed(SongSection section) {
    if (!section.lanes.any((lane) => unplaced(section, lane))) return section;
    final taken = {
      for (final lane in section.lanes)
        if (lane.trackId != null && trackAnchor(section, lane) == null)
          lane.trackId!,
    };
    String trackFor(SongLane lane) {
      // Lanes copied from this one already carry its id.
      if (known.contains(lane.id) && !taken.contains(lane.id)) return lane.id;
      final sameKey = tracksByKey[_keyOf(lane, projectDefault)] ?? const [];
      return sameKey.where((id) => !taken.contains(id)).firstOrNull ?? lane.id;
    }

    return section.copyWith(
      lanes: [
        for (final lane in section.lanes)
          if (unplaced(section, lane))
            () {
              final trackId = trackFor(lane);
              taken.add(trackId);
              remember(lane, trackId);
              return lane.copyWith(trackId: trackId);
            }()
          else
            lane,
      ],
    );
  }

  return project.copyWith(
    sections: [for (final section in project.sections) placed(section)],
    laneTrackVersion: laneTrackCurrentVersion,
  );
}

/// [lane]'s track as it starts in another section: its name, instrument, sound,
/// level and pan, without anything to play.
SongLane trackContinuation(
  SongSection section,
  SongLane lane, {
  required String id,
  required int order,
}) => SongLane(
  id: id,
  kind: lane.kind,
  order: order,
  label: lane.label,
  volume: lane.volume,
  pan: lane.pan,
  harmonyInstrument: lane.harmonyInstrument,
  melodySound: lane.melodySound,
  guitarTone: lane.guitarTone,
  sourceProgram: lane.sourceProgram,
  trackId: laneTrackId(section, lane),
);

/// The lanes that play in the song what [lane] plays in [section], in the
/// song's order: its track in every section that has it, or, for the rhythm or
/// a voicing of a chord track, that part of the track.
List<({SongSection section, SongLane lane})> trackLanes(
  List<SongSection> sections,
  SongSection section,
  SongLane lane,
) {
  final isPart = trackAnchor(section, lane) != null;
  final trackId = laneTrackId(section, lane);
  return [
    for (final place in sections)
      if (laneOfTrack(place, trackId) case final owner?)
        if (!isPart)
          (section: place, lane: owner)
        else
          for (final candidate in place.lanes)
            if (candidate.kind == lane.kind &&
                trackAnchor(place, candidate)?.id == owner.id)
              (section: place, lane: candidate),
  ];
}

/// [project] with [change] made to every one of the [trackLanes] of [laneId].
SongwriterProjectSnapshot changeTrackLanes(
  SongwriterProjectSnapshot project, {
  required String sectionId,
  required String laneId,
  required SongLane Function(SongLane lane) change,
}) {
  final section = project.sections.where((s) => s.id == sectionId).firstOrNull;
  final lane = section?.lanes.where((l) => l.id == laneId).firstOrNull;
  if (section == null || lane == null) return project;
  final changed = <String, Map<String, SongLane>>{};
  for (final place in trackLanes(project.sections, section, lane)) {
    final next = change(place.lane);
    if (identical(next, place.lane)) continue;
    (changed[place.section.id] ??= {})[place.lane.id] = next;
  }
  if (changed.isEmpty) return project;
  return project.copyWith(
    sections: [
      for (final section in project.sections)
        if (changed[section.id] case final lanes?)
          section.copyWith(
            lanes: [for (final lane in section.lanes) lanes[lane.id] ?? lane],
          )
        else
          section,
    ],
  );
}

/// [lane], a Harmony lane that is about to join [section], with the sound it
/// starts with. On Guitar it takes that of the track it goes on with, which can
/// be none; a new track takes [preference], the app's sound of the moment, and
/// keeps it when the preference changes.
SongLane bornWithGuitarTone(
  SongwriterProjectSnapshot project,
  SongSection section,
  SongLane lane, {
  required HarmonyLaneInstrument projectDefault,
  required GuitarTone preference,
}) {
  bool onGuitar(SongLane lane) =>
      lane.kind == SongLaneKind.harmony &&
      effectiveHarmonyInstrument(lane, projectDefault) ==
          HarmonyLaneInstrument.fretboard;
  if (!onGuitar(lane) || lane.guitarTone != null) return lane;
  final joined = section.copyWith(
    lanes: [
      for (final other in section.lanes)
        if (other.id != lane.id) other,
      lane,
    ],
  );
  final known = project.sections.any((s) => s.id == section.id);
  final placed = assignTrackIds(
    project.copyWith(
      sections: [
        for (final candidate in project.sections)
          if (candidate.id == section.id) joined else candidate,
        if (!known) joined,
      ],
    ),
    projectDefault: projectDefault,
  );
  final index = placed.sections.indexWhere((s) => s.id == section.id);
  final trackId = laneTrackId(
    placed.sections[index],
    placed.sections[index].lanes.last,
  );
  final others = [
    for (final (at, candidate) in placed.sections.indexed)
      if (at != index)
        if (laneOfTrack(candidate, trackId) case final other?
            when onGuitar(other))
          (distance: (at - index).abs(), lane: other),
  ];
  final tone = others.isEmpty
      ? preference
      : others
            .reduce((a, b) => b.distance < a.distance ? b : a)
            .lane
            .guitarTone;
  return tone == null ? lane : lane.copyWith(guitarTone: tone);
}

/// The rhythm of the chord track [lane] of [section] and the first pattern it
/// plays, or null when it has none.
({SongLane lane, String patternId})? trackRhythmPattern(
  SongSection section,
  SongLane lane,
) {
  for (final rhythm in section.lanes) {
    if (rhythm.kind != SongLaneKind.guitarStrum ||
        trackAnchor(section, rhythm)?.id != lane.id) {
      continue;
    }
    final blocks = [
      for (final block in rhythm.blocks)
        if (block.patternId != null) block,
    ]..sort((a, b) => a.startBar.compareTo(b.startBar));
    if (blocks.isNotEmpty) {
      return (lane: rhythm, patternId: blocks.first.patternId!);
    }
  }
  return null;
}
