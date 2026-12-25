/// Play-along: which chord sounds at a tick and which comes next, plus the
/// practice-only transport adjustments (tempo, section loop, silenced chords).
/// Nothing here changes the project.
library;

import '../../models/arrangement_content.dart';
import '../../models/harmony_lane_instrument.dart';
import '../../models/songwriter.dart';
import 'piano_roll_playback_rules.dart' as timing;
import 'songwriter_bar_split_rules.dart' show continuesPreviousChord;
import 'songwriter_rules.dart';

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
}

/// The chord sounding at a tick, the one after it, and how far away it is.
class PlayAlongPosition {
  const PlayAlongPosition({this.current, this.next, this.ticksToNext});

  final PlayAlongChord? current;
  final PlayAlongChord? next;

  /// Ticks from the asked tick to [next]'s start; null without a next chord.
  final int? ticksToNext;
}

/// Every chord of each section's primary Harmony lane, in playback order:
/// sections expand by repeat and lane blocks tile by lane repeat, as playback
/// does. A block with sub-bar chords gives one entry per chord change (a part
/// of a split bar that holds the chord on lengthens the entry before it);
/// silent blocks and blocks without chord content give none.
List<PlayAlongChord> playAlongTimeline(
  List<SongSection> sections, {
  required int measureTicks,
  int harmonyLaneIndex = 0,
}) {
  final byId = {for (final section in sections) section.id: section};
  final out = <PlayAlongChord>[];
  for (final pass in expandSections(sections)) {
    final section = byId[pass.sectionId];
    final lane = section == null
        ? null
        : playAlongLane(section, harmonyLaneIndex);
    if (section == null || lane == null) continue;
    final sectionEnd = pass.globalEndBar * measureTicks;
    final blocks = [
      ...tileLaneBlocks(lane, sectionLengthBars: section.lengthBars),
    ]..sort((a, b) => a.startBar.compareTo(b.startBar));
    for (final block in blocks) {
      if (block.isSilent) continue;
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
        ),
      );
    }
  }
  return out;
}

/// The Harmony lane play along follows in [section]: its lane at
/// [harmonyLaneIndex] among its Harmony lanes, or its primary one when it has
/// fewer; null without a Harmony lane.
SongLane? playAlongLane(SongSection section, int harmonyLaneIndex) {
  final lanes = [
    for (final lane in section.lanes)
      if (lane.kind == SongLaneKind.harmony) lane,
  ];
  if (lanes.isEmpty) return null;
  return harmonyLaneIndex >= 0 && harmonyLaneIndex < lanes.length
      ? lanes[harmonyLaneIndex]
      : lanes.first;
}

/// One Harmony lane play along can follow: its position among each section's
/// Harmony lanes, its name, and its instrument when every section agrees.
class PlayAlongLaneOption {
  const PlayAlongLaneOption({
    required this.index,
    required this.label,
    this.instrument,
  });

  final int index;
  final String label;
  final HarmonyLaneInstrument? instrument;
}

/// The Harmony lanes play along can follow, by position: one option per
/// position some section has. A position keeps its lanes' shared name, or
/// `Harmony 2` when sections name it differently; [defaultInstrument] stands
/// for lanes without one of their own.
List<PlayAlongLaneOption> playAlongLaneOptions(
  List<SongSection> sections, {
  required HarmonyLaneInstrument defaultInstrument,
}) {
  final byIndex = <int, List<SongLane>>{};
  for (final section in sections) {
    var index = 0;
    for (final lane in section.lanes) {
      if (lane.kind != SongLaneKind.harmony) continue;
      (byIndex[index++] ??= []).add(lane);
    }
  }
  return [
    for (final index in byIndex.keys.toList()..sort())
      () {
        final lanes = byIndex[index]!;
        final labels = {
          for (final lane in lanes)
            (lane.label?.trim().isNotEmpty ?? false)
                ? lane.label!.trim()
                : harmonyLaneFallbackLabel(index),
        };
        final instruments = {
          for (final lane in lanes)
            effectiveHarmonyInstrument(lane, defaultInstrument),
        };
        return PlayAlongLaneOption(
          index: index,
          label: labels.length == 1
              ? labels.single
              : harmonyLaneFallbackLabel(index),
          instrument: instruments.length == 1 ? instruments.single : null,
        );
      }(),
  ];
}

/// How play along draws a followed lane that is not a chord lane: a Melody
/// lane as Piano, Fretboard or Piano roll, a Drum lane as a step sequencer.
/// Harmony and Guitar Strum lanes have a fixed chord view and no choice.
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
  int index,
) {
  if (kind == SongLaneKind.melody) {
    for (final section in project.sections) {
      final lane = section.lanes
          .where((l) => l.kind == kind)
          .elementAtOrNull(index);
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

/// One lane play along can follow: its kind, its position among its kind's
/// lanes in each section, its name, and its Harmony instrument when every
/// section agrees. [index] is the position among *all* lanes of the kind
/// in the section, anchored or not, so it always matches the index the
/// per-kind timelines apply.
class PlayAlongFollowOption {
  const PlayAlongFollowOption({
    required this.kind,
    required this.index,
    required this.label,
    this.instrument,
  });

  final SongLaneKind kind;
  final int index;
  final String label;
  final HarmonyLaneInstrument? instrument;
}

/// The lanes play along can follow, by kind and position: Melody, Drum,
/// Harmony and anchored Guitar Strum lanes, in that order. Save lanes are
/// never followed on their own and Audio lanes have no view, so neither
/// appears. A Guitar Strum position appears only when its anchor resolves
/// in at least one section. Labels follow [playAlongLaneOptions]: a shared
/// lane name, or the kind's fallback name when sections disagree.
List<PlayAlongFollowOption> playAlongFollowOptions(
  List<SongSection> sections, {
  required HarmonyLaneInstrument defaultInstrument,
}) {
  final out = <PlayAlongFollowOption>[];
  for (final kind in const [
    SongLaneKind.melody,
    SongLaneKind.drum,
    SongLaneKind.harmony,
    SongLaneKind.guitarStrum,
  ]) {
    final byIndex = <int, List<SongLane>>{};
    for (final section in sections) {
      var index = 0;
      for (final lane in section.lanes) {
        if (lane.kind != kind) continue;
        // The position counts every lane of the kind, offered or not, so an
        // anchored strum behind an unanchored one keeps its timeline index
        // and the unanchored one itself is simply never offered (following
        // its would-be index stays empty, as designed).
        final position = index++;
        if (kind == SongLaneKind.guitarStrum &&
            guitarStrumAnchorLane(
                  section,
                  lane,
                  projectDefault: defaultInstrument,
                ) ==
                null) {
          continue;
        }
        (byIndex[position] ??= []).add(lane);
      }
    }
    for (final index in byIndex.keys.toList()..sort()) {
      final lanes = byIndex[index]!;
      String fallback() => kind == SongLaneKind.harmony
          ? harmonyLaneFallbackLabel(index)
          : index == 0
          ? laneKindFallbackLabel(kind)
          : '${laneKindFallbackLabel(kind)} ${index + 1}';
      final labels = {
        for (final lane in lanes)
          (lane.label?.trim().isNotEmpty ?? false)
              ? lane.label!.trim()
              : fallback(),
      };
      final instruments = kind == SongLaneKind.harmony
          ? {
              for (final lane in lanes)
                effectiveHarmonyInstrument(lane, defaultInstrument),
            }
          : const <HarmonyLaneInstrument>{};
      out.add(
        PlayAlongFollowOption(
          kind: kind,
          index: index,
          label: labels.length == 1 ? labels.single : fallback(),
          instrument: instruments.length == 1 ? instruments.single : null,
        ),
      );
    }
  }
  return out;
}

/// The lane kind play along effectively follows: [storedKind] when some
/// section has a followable lane of that kind, otherwise the first
/// available in the order Melody, Drum, Harmony, Guitar Strum. The stored
/// choice itself is session state and is never rewritten here; null when
/// the project has no followable lane.
SongLaneKind? effectivePlayAlongKind(
  List<SongSection> sections,
  SongLaneKind storedKind, {
  required HarmonyLaneInstrument defaultInstrument,
}) {
  final options = playAlongFollowOptions(
    sections,
    defaultInstrument: defaultInstrument,
  );
  if (options.any((option) => option.kind == storedKind)) return storedKind;
  for (final kind in const [
    SongLaneKind.melody,
    SongLaneKind.drum,
    SongLaneKind.harmony,
    SongLaneKind.guitarStrum,
  ]) {
    if (options.any((option) => option.kind == kind)) return kind;
  }
  return null;
}

/// Every chord of each section's followed Guitar Strum lane's anchor, in
/// playback order: the section's strum lane at [strumLaneIndex] (or its
/// first), resolved through `guitarStrumAnchorLane`; a section whose anchor
/// does not resolve contributes nothing and never borrows another lane.
List<PlayAlongChord> playAlongStrumTimeline(
  List<SongSection> sections, {
  required int measureTicks,
  required HarmonyLaneInstrument defaultInstrument,
  int strumLaneIndex = 0,
}) {
  final byId = {for (final section in sections) section.id: section};
  final out = <PlayAlongChord>[];
  for (final pass in expandSections(sections)) {
    final section = byId[pass.sectionId];
    if (section == null) continue;
    final strums = [
      for (final lane in section.lanes)
        if (lane.kind == SongLaneKind.guitarStrum) lane,
    ];
    if (strums.isEmpty) continue;
    final lane = strumLaneIndex >= 0 && strumLaneIndex < strums.length
        ? strums[strumLaneIndex]
        : strums.first;
    final anchor = guitarStrumAnchorLane(
      section,
      lane,
      projectDefault: defaultInstrument,
    );
    if (anchor == null) continue;
    final harmony = [
      for (final candidate in section.lanes)
        if (candidate.kind == SongLaneKind.harmony) candidate,
    ];
    final anchorIndex = harmony.indexOf(anchor);
    if (anchorIndex < 0) continue;
    final offset = pass.globalStartBar * measureTicks;
    for (final chord in playAlongTimeline(
      [section.copyWith(repeat: 1)],
      measureTicks: measureTicks,
      harmonyLaneIndex: anchorIndex,
    )) {
      out.add(
        PlayAlongChord(
          startTick: chord.startTick + offset,
          endTick: chord.endTick + offset,
          sectionId: pass.sectionId,
          repeatIndex: pass.repeatIndex,
          lane: chord.lane,
          block: chord.block,
          segment: chord.segment,
        ),
      );
    }
  }
  return out;
}

/// The drum pattern sounding at [tick] in the followed Drum lane and the
/// pattern-local column the tick falls on: the pattern of the tiled block
/// holding the tick, column `(tick - block start) % pattern.lengthTicks`.
/// Null outside every block of the lane (or when that block's pattern is
/// missing or empty): the sequencer shows no inherited grid.
({DrumPattern pattern, int column})? playAlongDrumSequencerAt(
  SongwriterProjectSnapshot project,
  int tick, {
  int laneIndex = 0,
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
    final lanes = [
      for (final lane in section.lanes)
        if (lane.kind == SongLaneKind.drum) lane,
    ];
    if (lanes.isEmpty) return null;
    final lane = laneIndex >= 0 && laneIndex < lanes.length
        ? lanes[laneIndex]
        : lanes.first;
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
