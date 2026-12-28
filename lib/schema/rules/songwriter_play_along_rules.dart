/// Play-along: which chord sounds at a tick and which comes next, plus the
/// practice-only transport adjustments (tempo, section loop, silenced chords).
/// Nothing here changes the project.
library;

import '../../models/arrangement_content.dart';
import '../../models/guitar_sound.dart' show GuitarTone;
import '../../models/harmony_lane_instrument.dart';
import '../../models/songwriter.dart';
import 'piano_roll_playback_rules.dart' as timing;
import 'songwriter_bar_split_rules.dart' show continuesPreviousChord;
import 'songwriter_name_rules.dart';
import 'songwriter_rhythm_rules.dart' show strumPatternHasStrokes;
import 'songwriter_rules.dart';
import 'songwriter_track_rules.dart';

/// Slowest and fastest practice tempo, in percent of the project tempo.
const int kPracticeTempoMinPercent = 50;
const int kPracticeTempoMaxPercent = 100;

/// One chord of the song as play-along follows it, in global ticks.
class PlayAlongChord {
  const PlayAlongChord({
    required this.startTick,
    required this.endTick,
    required this.sectionId,
    required this.repeatIndex,
    required this.lane,
    required this.block,
    this.segment,
    this.voicings = const [],
  });

  final int startTick;
  final int endTick;
  final String sectionId;
  final int repeatIndex;

  /// The Harmony lane followed in this section, whose instrument play-along
  /// draws on.
  final SongLane lane;
  final SongBlock block;

  /// The sub-bar chord of an imported bar; null for a whole-block chord.
  final ChordSegment? segment;

  /// The voicings attached to the chord's bar (from **Voicings** or the
  /// Library), whose shape play-along draws before the bar's own.
  final List<SongBlock> voicings;
}

/// The chord sounding at a tick, the one after it, and how far away it is.
class PlayAlongPosition {
  const PlayAlongPosition({this.current, this.next, this.ticksToNext});

  final PlayAlongChord? current;
  final PlayAlongChord? next;

  /// Ticks from the asked tick to [next]'s start; null without a next chord.
  final int? ticksToNext;
}

/// Every chord of the followed chord track ([trackId], or each section's
/// Harmony lane at [harmonyLaneIndex]; see [playAlongLane]), in playback order:
/// sections expand by repeat and lane blocks tile by lane repeat, as playback
/// does. A block with sub-bar chords gives one entry per chord change (a part
/// of a split bar that holds the chord on lengthens the entry before it);
/// silent blocks and blocks without chord content give none.
List<PlayAlongChord> playAlongTimeline(
  List<SongSection> sections, {
  required int measureTicks,
  int harmonyLaneIndex = 0,
  String? trackId,
}) {
  final byId = {for (final section in sections) section.id: section};
  final out = <PlayAlongChord>[];
  for (final pass in expandSections(sections)) {
    final section = byId[pass.sectionId];
    final lane = section == null
        ? null
        : playAlongLane(
            section,
            SongLaneKind.harmony,
            harmonyLaneIndex,
            trackId: trackId,
          );
    if (section == null || lane == null) continue;
    final sectionEnd = pass.globalEndBar * measureTicks;
    final blocks = [
      ...tileLaneBlocks(lane, sectionLengthBars: section.lengthBars),
    ]..sort((a, b) => a.startBar.compareTo(b.startBar));
    final voicings = [
      for (final candidate in section.lanes)
        if (candidate.kind == SongLaneKind.save &&
            saveAnchorLane(section, candidate)?.id == lane.id)
          ...tileLaneBlocks(candidate, sectionLengthBars: section.lengthBars),
    ];
    List<SongBlock> voicingsAt(int bar) => [
      for (final voicing in voicings)
        if (bar >= voicing.startBar && bar < voicing.endBar) voicing,
    ];
    for (final block in blocks) {
      if (block.isSilent) continue;
      // A repeated chord keeps the voicing of the bar it repeats.
      final source = lane.blocks
          .where((candidate) => candidate.id == block.id)
          .firstOrNull;
      List<SongBlock> voicingsFrom(int localTick) {
        final offset = localTick ~/ measureTicks;
        final here = voicingsAt(block.startBar + offset);
        return here.isNotEmpty || source == null
            ? here
            : voicingsAt(source.startBar + offset);
      }

      final blockStart = (pass.globalStartBar + block.startBar) * measureTicks;
      final blockEnd = _min(
        (pass.globalStartBar + block.endBar) * measureTicks,
        sectionEnd,
      );
      if (block.chordSegments.isNotEmpty) {
        final segments = [...block.chordSegments]
          ..sort((a, b) => a.startTick.compareTo(b.startTick));
        ChordSegment? previous;
        for (final segment in segments) {
          final start = blockStart + segment.startTick;
          final held = continuesPreviousChord(
            previous,
            segment,
            measureTicks: measureTicks,
          );
          previous = segment;
          if (start < blockStart || start >= blockEnd) continue;
          // A part that only holds the chord on lengthens the entry before.
          if (held && out.isNotEmpty && out.last.block.id == block.id) {
            final last = out.removeLast();
            out.add(
              PlayAlongChord(
                startTick: last.startTick,
                endTick: _min(start + segment.spanTicks, blockEnd),
                sectionId: last.sectionId,
                repeatIndex: last.repeatIndex,
                lane: last.lane,
                block: last.block,
                segment: last.segment,
                voicings: last.voicings,
              ),
            );
            continue;
          }
          out.add(
            PlayAlongChord(
              startTick: start,
              endTick: _min(start + segment.spanTicks, blockEnd),
              sectionId: pass.sectionId,
              repeatIndex: pass.repeatIndex,
              lane: lane,
              block: block,
              segment: segment,
              voicings: voicingsFrom(segment.startTick),
            ),
          );
        }
        continue;
      }
      if (!hasHarmonyBlockContent(block) || blockStart >= blockEnd) continue;
      out.add(
        PlayAlongChord(
          startTick: blockStart,
          endTick: blockEnd,
          sectionId: pass.sectionId,
          repeatIndex: pass.repeatIndex,
          lane: lane,
          block: block,
          voicings: voicingsFrom(0),
        ),
      );
    }
  }
  return out;
}

/// The lane play along follows in [section]: the one that plays the track
/// [trackId], or null when the section does not have it. Without a track, the
/// section's lane of [kind] at [index], or its first one when it has fewer.
SongLane? playAlongLane(
  SongSection section,
  SongLaneKind kind,
  int index, {
  String? trackId,
}) {
  if (trackId != null) return laneOfTrack(section, trackId);
  final lanes = section.lanes.where((lane) => lane.kind == kind);
  return (index < 0 ? null : lanes.elementAtOrNull(index)) ?? lanes.firstOrNull;
}

/// How play along draws a followed lane that is not a chord lane: a Melody
/// lane as Piano, Fretboard or Piano roll, a Drum lane as a step sequencer.
/// Chord tracks have a fixed chord view and no choice.
enum PlayAlongView { piano, fretboard, pianoRoll, sequencer }

/// The views a lane of [kind] offers; empty for the fixed chord views.
List<PlayAlongView> playAlongViewsForKind(SongLaneKind kind) => switch (kind) {
  SongLaneKind.melody => const [
    PlayAlongView.piano,
    PlayAlongView.fretboard,
    PlayAlongView.pianoRoll,
  ],
  SongLaneKind.drum => const [PlayAlongView.sequencer],
  _ => const [],
};

/// The view assumed for a lane of [kind] when the session choice does not
/// apply to it.
PlayAlongView defaultPlayAlongView(SongLaneKind kind) => switch (kind) {
  SongLaneKind.drum => PlayAlongView.sequencer,
  _ => PlayAlongView.piano,
};

/// Prefer saved guitar fingerings when first following a melody. The view
/// selector can subsequently change the display without changing the sound.
PlayAlongView initialLaneView(
  SongwriterProjectSnapshot project,
  SongLaneKind kind,
  String trackId,
) {
  if (kind == SongLaneKind.melody) {
    for (final section in project.sections) {
      final lane = laneOfTrack(section, trackId);
      if (lane == null) continue;
      for (final block in lane.blocks) {
        final performance =
            project.melodyPerformancesByPatternId[block.patternId];
        if (performance?.fretboardPositionsByNoteId.isNotEmpty ?? false) {
          return PlayAlongView.fretboard;
        }
      }
    }
  }
  return defaultPlayAlongView(kind);
}

/// One track of the song play along can follow: its place among the tracks of
/// its kind, its name, what it sounds with, and its instrument when it is a
/// chord or Notes track that has the same one in every section.
class PlayAlongFollowOption {
  const PlayAlongFollowOption({
    required this.kind,
    required this.index,
    required this.trackId,
    required this.label,
    required this.sound,
    this.instrument,
  });

  final SongLaneKind kind;
  final int index;
  final String trackId;
  final String label;

  /// `Clean`, `Piano`, `Drum kit`; `Guitar`, or `Guitar and piano`, for a track
  /// that changes its sound along the song.
  final String sound;
  final HarmonyLaneInstrument? instrument;

  /// `Chords · Clean`: what it is, under its name.
  String get detail => switch (kind) {
    SongLaneKind.harmony => 'Chords · $sound',
    SongLaneKind.melody => 'Notes · $sound',
    _ => sound,
  };
}

/// The tracks play along can follow: Notes, Drums and Chords, in that order,
/// each kind in the order the song brings its tracks in. A chord track is one
/// entry, its rhythm and voicings included. A rhythm or voicings without chords
/// have none to show and Audio has no view, so they are left out.
///
/// Each goes by its [songTrackName]. [preference] is the app's guitar sound,
/// which tracks without a choice of their own follow.
List<PlayAlongFollowOption> playAlongFollowOptions(
  SongwriterProjectSnapshot project, {
  required HarmonyLaneInstrument defaultInstrument,
  required GuitarTone preference,
}) {
  final tracks = songTracks(project.sections);
  return [
    for (final kind in const [
      SongLaneKind.melody,
      SongLaneKind.drum,
      SongLaneKind.harmony,
    ])
      for (final (index, track)
          in tracks.where((track) => track.kind == kind).indexed)
        () {
          final lanes = track.places.map((place) => place.lane);
          final instruments = {
            for (final lane in lanes)
              ?laneInstrument(project, lane, projectDefault: defaultInstrument),
          };
          final sounds = {
            for (final lane in lanes)
              laneSoundName(
                project,
                lane,
                projectDefault: defaultInstrument,
                preference: preference,
              ),
          };
          return PlayAlongFollowOption(
            kind: kind,
            index: index,
            trackId: track.id,
            label: songTrackName(
              project,
              track,
              projectDefault: defaultInstrument,
            ),
            sound: sounds.length == 1
                ? sounds.single
                : instruments.length == 1
                ? 'Guitar'
                : 'Guitar and piano',
            instrument: instruments.length == 1 ? instruments.single : null,
          );
        }(),
  ];
}

/// What play along follows, once the session's choice meets the song.
///
/// With a [trackId], that track: a section without it stays empty. Without one,
/// each section's first chord track, for a song where nothing was chosen yet.
typedef PlayAlongFollowed = ({SongLaneKind kind, int index, String? trackId});

/// The track play along follows for a session that chose [trackId], or a kind
/// and a place among its tracks. The choice itself is session state and is
/// never rewritten here.
///
/// A choice the song does not have falls back to the first track of the kind,
/// then to the first of Notes, Drums and Chords. Null when the song has nothing
/// to follow.
PlayAlongFollowed? playAlongFollowed(
  List<PlayAlongFollowOption> options, {
  required SongLaneKind kind,
  required int index,
  String? trackId,
}) {
  final chosen = options
      .where((option) => trackId != null && option.trackId == trackId)
      .firstOrNull;
  if (chosen != null) {
    return (kind: chosen.kind, index: chosen.index, trackId: chosen.trackId);
  }
  final ofKind = options.where((option) => option.kind == kind).toList();
  if (ofKind.isNotEmpty && kind == SongLaneKind.harmony) {
    return (kind: kind, index: index, trackId: null);
  }
  final option =
      ofKind.elementAtOrNull(index) ??
      ofKind.firstOrNull ??
      options.firstOrNull;
  return option == null
      ? null
      : option.kind == SongLaneKind.harmony
      ? (kind: option.kind, index: 0, trackId: null)
      : (kind: option.kind, index: option.index, trackId: option.trackId);
}

/// The drum pattern sounding at [tick] in the followed Drum lane and the
/// pattern-local column the tick falls on: the pattern of the tiled block
/// holding the tick, column `(tick - block start) % pattern.lengthTicks`.
/// Null in a section without the lane, outside every block of it (or when that block's pattern is
/// missing or empty): the sequencer shows no inherited grid.
({DrumPattern pattern, int column})? playAlongDrumSequencerAt(
  SongwriterProjectSnapshot project,
  int tick, {
  int laneIndex = 0,
  String? trackId,
}) {
  final measureTicks = project.config.measureTicks;
  if (measureTicks <= 0) return null;
  final byId = {for (final s in project.sections) s.id: s};
  final patterns = {for (final p in project.drumPatterns) p.id: p};
  for (final pass in expandSections(project.sections)) {
    final passStart = pass.globalStartBar * measureTicks;
    final passEnd = pass.globalEndBar * measureTicks;
    if (tick < passStart || tick >= passEnd) continue;
    final section = byId[pass.sectionId];
    if (section == null) return null;
    final lane = playAlongLane(
      section,
      SongLaneKind.drum,
      laneIndex,
      trackId: trackId,
    );
    if (lane == null) return null;
    for (final block in tileLaneBlocks(
      lane,
      sectionLengthBars: section.lengthBars,
    )) {
      final clippedEnd = _min(block.endBar, section.lengthBars);
      final start = (pass.globalStartBar + block.startBar) * measureTicks;
      final end = (pass.globalStartBar + clippedEnd) * measureTicks;
      if (tick < start || tick >= end) continue;
      final pattern = patterns[block.patternId];
      if (pattern == null || pattern.lengthTicks <= 0) return null;
      return (pattern: pattern, column: (tick - start) % pattern.lengthTicks);
    }
    return null;
  }
  return null;
}

/// The strokes of one bar of a chord track: [strokes] count from its start.
typedef PlayAlongStrokes = ({
  List<GuitarStrumEvent> strokes,

  /// Each one lasts until the next, instead of half a beat at most.
  bool rings,
  bool onGuitar,
});

/// The rhythm of [chords], a Harmony lane of [section], as a player reads it.
/// One muted alone is left out, for its chords play once per bar; one muted
/// with the whole track is what the player plays in its place.
Iterable<SongLane> _playedRhythms(
  SongSection section,
  SongLane chords,
  HarmonyLaneInstrument projectDefault,
) => section.lanes.where(
  (lane) =>
      guitarStrumAnchorLane(
            section,
            lane,
            projectDefault: projectDefault,
          )?.id ==
          chords.id &&
      (!lane.muted || chords.muted),
);

/// Whether the followed chord track has a rhythm anywhere in the song.
bool playAlongHasRhythm(
  SongwriterProjectSnapshot project, {
  required HarmonyLaneInstrument projectDefault,
  int laneIndex = 0,
  String? trackId,
}) => project.sections.any((section) {
  final chords = playAlongLane(
    section,
    SongLaneKind.harmony,
    laneIndex,
    trackId: trackId,
  );
  return chords != null &&
      _playedRhythms(
        section,
        chords,
        projectDefault,
      ).any((lane) => lane.blocks.isNotEmpty);
});

/// The strokes the followed chord track plays in the bar that holds [tick], as
/// playback does: placements tile by lane repeat, a pattern starts over inside
/// each of them, and a bar without a chord has none to strum. Null where the
/// chords play once per bar.
PlayAlongStrokes? playAlongStrokesAt(
  SongwriterProjectSnapshot project,
  int tick, {
  required HarmonyLaneInstrument projectDefault,
  int laneIndex = 0,
  String? trackId,
}) {
  final measureTicks = project.config.measureTicks;
  if (measureTicks <= 0 || tick < 0) return null;
  final bar = tick ~/ measureTicks;
  final pass = expandSections(project.sections)
      .where((pass) => pass.globalStartBar <= bar && bar < pass.globalEndBar)
      .firstOrNull;
  final section = project.sections
      .where((section) => section.id == pass?.sectionId)
      .firstOrNull;
  final chords = section == null
      ? null
      : playAlongLane(
          section,
          SongLaneKind.harmony,
          laneIndex,
          trackId: trackId,
        );
  if (section == null || chords == null) return null;
  final localBar = bar - pass!.globalStartBar;
  List<SongBlock> here(SongLane lane) => [
    for (final block in tileLaneBlocks(
      lane,
      sectionLengthBars: section.lengthBars,
    ))
      if (block.startBar <= localBar && localBar < block.endBar) block,
  ];

  final patterns = {for (final p in project.guitarStrumPatterns) p.id: p};
  final strokes = <int, GuitarStrumEvent>{};
  var found = false;
  var rings = true;
  for (final lane in _playedRhythms(section, chords, projectDefault)) {
    for (final block in here(lane)) {
      final pattern = patterns[block.patternId];
      if (pattern == null || !strumPatternHasStrokes(pattern)) continue;
      found = true;
      rings = rings && lane.rhythmReplacesHit == true;
      final from = (localBar - block.startBar) * measureTicks;
      for (final event in pattern.events) {
        if (event.tick < 0 || event.tick >= pattern.lengthTicks) continue;
        for (
          var at = event.tick;
          at < from + measureTicks;
          at += pattern.lengthTicks
        ) {
          if (at < from) continue;
          strokes[at - from] = GuitarStrumEvent(
            tick: at - from,
            direction: event.direction,
          );
        }
      }
    }
  }
  if (!found) return null;
  final sounds = here(chords).any(
    (block) =>
        !block.isSilent &&
        (block.chordSegments.isNotEmpty || hasHarmonyBlockContent(block)),
  );
  return (
    strokes: [
      if (sounds)
        for (final tick in strokes.keys.toList()..sort()) strokes[tick]!,
    ],
    rings: rings,
    onGuitar:
        effectiveHarmonyInstrument(chords, projectDefault) ==
        HarmonyLaneInstrument.fretboard,
  );
}

/// The chord sounding at [tick] in [timeline] and the next one to start after
/// it. Between chords (a silent bar) there is no current chord but there can
/// be a next one.
PlayAlongPosition playAlongAt(List<PlayAlongChord> timeline, int tick) {
  PlayAlongChord? current;
  for (final chord in timeline) {
    if (chord.startTick > tick) {
      return PlayAlongPosition(
        current: current,
        next: chord,
        ticksToNext: chord.startTick - tick,
      );
    }
    current = tick < chord.endTick ? chord : null;
  }
  return PlayAlongPosition(current: current);
}

/// Where a looping practice run jumps: for each section pass, the tick it
/// ends on mapped to the tick it starts on. Reaching an end key while looping
/// restarts that pass.
Map<int, int> practiceLoopJumps(
  List<SongSection> sections, {
  required int measureTicks,
}) => {
  for (final pass in expandSections(sections))
    if (pass.lengthBars > 0)
      pass.globalEndBar * measureTicks: pass.globalStartBar * measureTicks,
};

/// One section the play-along loop can repeat, by its stable section id.
/// Bars are the global expanded bars of its first occurrence (0-based,
/// end exclusive); the label falls back to `Section N` like elsewhere.
class PracticeLoopZoneOption {
  const PracticeLoopZoneOption({
    required this.sectionId,
    required this.label,
    required this.startBar,
    required this.endBar,
  });

  final String sectionId;
  final String label;
  final int startBar;
  final int endBar;

  /// Human range, 1-based inclusive: `bars 5–8`.
  String get rangeLabel => 'bars ${startBar + 1}–$endBar';
}

/// The sections a loop zone can be picked from, in timeline order: one
/// option per section that occupies at least one expanded bar, whatever
/// lanes or source file the section came from.
List<PracticeLoopZoneOption> practiceLoopZoneOptions(
  List<SongSection> sections,
) {
  final firstById = <String, ExpandedSection>{};
  for (final pass in expandSections(sections)) {
    if (pass.lengthBars > 0) firstById.putIfAbsent(pass.sectionId, () => pass);
  }
  return [
    for (var i = 0; i < sections.length; i++)
      if (firstById[sections[i].id] case final pass?)
        PracticeLoopZoneOption(
          sectionId: sections[i].id,
          label: sections[i].label?.trim().isNotEmpty == true
              ? sections[i].label!.trim()
              : 'Section ${i + 1}',
          startBar: pass.globalStartBar,
          endBar: pass.globalEndBar,
        ),
  ];
}

/// The tick range of the loop zone for [sectionId] (null or unknown means
/// the whole song). When the section occurs several times in the expanded
/// timeline (repeats), the occurrence containing [atTick] wins; when the
/// playhead is outside every occurrence, the first occurrence is used, so
/// the zone is always well-defined and never crashes on an empty timeline.
({int startTick, int endTick}) resolvePracticeLoopZone(
  List<SongSection> sections, {
  required String? sectionId,
  required int atTick,
  required int measureTicks,
}) {
  final whole = (
    startTick: 0,
    endTick: measureTicks <= 0 ? 0 : flattenedBarCount(sections) * measureTicks,
  );
  if (sectionId == null || measureTicks <= 0) return whole;
  for (final pass in expandSections(sections)) {
    if (pass.sectionId != sectionId || pass.lengthBars <= 0) continue;
    final zone = (
      startTick: pass.globalStartBar * measureTicks,
      endTick: pass.globalEndBar * measureTicks,
    );
    if (atTick >= zone.startTick && atTick < zone.endTick) return zone;
  }
  for (final pass in expandSections(sections)) {
    if (pass.sectionId != sectionId || pass.lengthBars <= 0) continue;
    return (
      startTick: pass.globalStartBar * measureTicks,
      endTick: pass.globalEndBar * measureTicks,
    );
  }
  return whole;
}

/// The tick length at [percent] of [tempo], clamped to the practice range.
Duration practiceTickDuration(int tempo, int percent) {
  final clamped = percent.clamp(
    kPracticeTempoMinPercent,
    kPracticeTempoMaxPercent,
  );
  return Duration(
    microseconds: (timing.millisecondsPerTick(tempo) * 1000 * 100 / clamped)
        .round(),
  );
}

/// [project] with every lane that plays chords silenced — Harmony,
/// Save/Voicing and Guitar Strum — so the player supplies them. A copy for
/// one playback; the project itself is untouched.
SongwriterProjectSnapshot withChordLanesMuted(
  SongwriterProjectSnapshot project,
) => project.copyWith(
  sections: [
    for (final section in project.sections)
      section.copyWith(
        lanes: [
          for (final lane in section.lanes)
            switch (lane.kind) {
              SongLaneKind.harmony ||
              SongLaneKind.save ||
              SongLaneKind.guitarStrum => lane.copyWith(muted: true),
              _ => lane,
            },
        ],
      ),
  ],
);

int _min(int a, int b) => a < b ? a : b;
