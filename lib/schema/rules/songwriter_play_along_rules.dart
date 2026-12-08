/// Play-along: which chord sounds at a tick and which comes next, plus the
/// practice-only transport adjustments (tempo, section loop, silenced chords).
/// Nothing here changes the project.
library;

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
