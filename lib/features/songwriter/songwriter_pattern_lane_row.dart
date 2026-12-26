/// A Notes track of a Writer section instance, and the rhythm of a chord track.
library;

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/songwriter.dart';
import '../../schema/rules/songwriter_rhythm_rules.dart' show ringingStroke;
import '../../store/save_system_store.dart';
import '../../store/songwriter_playback_store.dart';
import '../../store/songwriter_store.dart';
import '../../theme/studio_theme.dart';
import 'songwriter_block_bars.dart';
import 'songwriter_block_sheet.dart';
import 'songwriter_lane_header.dart';
import 'songwriter_melody_timeline.dart';
import 'songwriter_playhead.dart';
import 'songwriter_strokes.dart';
import 'songwriter_track.dart';

/// A track made of patterns: Notes, or a rhythm that has no chord track.
class PatternLaneRow extends StatelessWidget {
  const PatternLaneRow({
    super.key,
    required this.track,
    required this.instanceIndex,
    this.onEditMelodyPerformance,
  });

  final SongTrack track;
  final int instanceIndex;
  final ValueChanged<String>? onEditMelodyPerformance;

  @override
  Widget build(BuildContext context) {
    final notes = track.kind == SongLaneKind.melody;
    return TrackFrame(
      track: track,
      instanceIndex: instanceIndex,
      note: notes ? null : 'Silent: no chord track',
      onEditMelodyPerformance: onEditMelodyPerformance,
      child: notes
          ? _MelodyBars(
              section: track.section,
              lane: track.lane,
              instanceIndex: instanceIndex,
              onEditMelodyPerformance: onEditMelodyPerformance,
            )
          : RhythmBars(
              section: track.section,
              lane: track.lane,
              instanceIndex: instanceIndex,
            ),
    );
  }
}

class _MelodyBars extends ConsumerWidget {
  const _MelodyBars({
    required this.section,
    required this.lane,
    required this.instanceIndex,
    required this.onEditMelodyPerformance,
  });

  final SongSection section;
  final SongLane lane;
  final int instanceIndex;
  final ValueChanged<String>? onEditMelodyPerformance;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final project = ref.watch(songwriterProvider);
    final saves = ref.watch(saveSystemProvider);
    final patterns = {
      for (final pattern in project.melodyPatterns) pattern.id: pattern,
    };
    final contents = {
      for (final block in lane.blocks)
        block.id: blockContent(project, saves, lane, block),
    };
    final single = lane.blocks.length == 1 ? lane.blocks.single : null;
    // A lone melody draws its notes over the whole row. Empty, repeated or
    // unresolved ones need the bars, names and marks of the full timeline.
    final compact =
        StudioPalette.of(context).isStudio &&
        single != null &&
        single.startBar >= 0 &&
        single.endBar <= section.lengthBars &&
        single.spanBars > 0 &&
        lane.repeat == 1 &&
        contents[single.id]!.problem == null &&
        patterns[single.patternId]!.notes.isNotEmpty;
    final marked = [
      for (final block in lane.blocks)
        if (BlockActionsButton.wanted(lane, contents[block.id]!)) block,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SongwriterMelodyTimeline(
          section: section,
          lane: lane,
          instanceIndex: instanceIndex,
          compactTrack: compact,
          followed: compact && isFollowed(ref, section, lane),
          patternNames: {
            for (final pattern in project.melodyPatterns)
              pattern.id: pattern.name,
          },
          patterns: patterns,
          measureTicks: project.config.measureTicks,
          onEdit: (block) => editBlock(
            context,
            ref,
            section: section,
            lane: lane,
            block: block,
          ),
          onCreate: (bar) =>
              addBlockAt(context, ref, section: section, lane: lane, bar: bar),
          canEdit: (block) => contents[block.id]?.problem == null,
        ),
        if (marked.isNotEmpty)
          Wrap(
            spacing: 6,
            children: [
              for (final block in marked)
                _MelodyBlockChip(
                  key: Key(
                    contents[block.id]!.problem == null
                        ? 'melodyBlockActions_${block.id}_$instanceIndex'
                        : 'writerBrokenReference_${block.id}',
                  ),
                  content: contents[block.id]!,
                  bars: blockBars(block),
                  onPressed: () => showBlockSheet(
                    context,
                    ref,
                    section: section,
                    lane: lane,
                    block: block,
                    instanceIndex: instanceIndex,
                    onEditMelodyPerformance: onEditMelodyPerformance,
                  ),
                ),
            ],
          ),
      ],
    );
  }
}

/// Names one melody of several and opens its sheet. The tile above edits it
/// and has its resize handle, so there is no room for `•••` on it.
class _MelodyBlockChip extends StatelessWidget {
  const _MelodyBlockChip({
    super.key,
    required this.content,
    required this.bars,
    required this.onPressed,
  });

  final BlockContent content;
  final String bars;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final palette = StudioPalette.of(context);
    final problem = content.problem;
    return Semantics(
      label:
          'Actions for ${content.name}, $bars${problem == null ? '' : '. $problem'}',
      button: true,
      excludeSemantics: true,
      onTap: onPressed,
      child: TextButton(
        onPressed: onPressed,
        style: TextButton.styleFrom(
          minimumSize: const Size(44, 44),
          padding: const EdgeInsets.symmetric(horizontal: 8),
          foregroundColor: palette.textPrimary,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (problem != null) ...[
              Icon(Icons.link_off, size: 16, color: palette.orange),
              const SizedBox(width: 6),
            ],
            Flexible(
              child: Text(
                '${content.name} · $bars',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, color: palette.textSecondary),
              ),
            ),
            const SizedBox(width: 6),
            Icon(Icons.more_horiz, size: 18, color: palette.textPrimary),
          ],
        ),
      ),
    );
  }
}

/// How a chord track is strummed, bar by bar under its chords.
class RhythmBars extends ConsumerWidget {
  const RhythmBars({
    super.key,
    required this.section,
    required this.lane,
    required this.instanceIndex,
    this.onGuitar = true,
  });

  final SongSection section;
  final SongLane lane;
  final int instanceIndex;

  /// The chords play on a guitar, which strums them down and up.
  final bool onGuitar;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final patterns = ref.watch(
      songwriterProvider.select((p) => p.guitarStrumPatterns),
    );
    final config = ref.watch(songwriterProvider.select((p) => p.config));
    return BlockBars(
      section: section,
      lane: lane,
      instanceIndex: instanceIndex,
      preview: (block, startBar, endBar) {
        final pattern = patterns
            .where((candidate) => candidate.id == block.patternId)
            .firstOrNull;
        return pattern == null
            ? null
            : _StrumPatternTimelinePreview(
                pattern: pattern,
                beatTicks: config.ticksPerBeat,
                measureTicks: config.measureTicks,
                sectionId: section.id,
                instanceIndex: instanceIndex,
                startBar: startBar,
                endBar: endBar,
                originBar: block.startBar,
                muted: lane.muted,
                rings: lane.rhythmReplacesHit ?? false,
                onGuitar: onGuitar,
              );
      },
    );
  }
}

class _StrumPatternTimelinePreview extends ConsumerWidget {
  const _StrumPatternTimelinePreview({
    required this.pattern,
    required this.beatTicks,
    required this.measureTicks,
    required this.sectionId,
    required this.instanceIndex,
    required this.startBar,
    required this.endBar,
    required this.originBar,
    required this.muted,
    required this.rings,
    required this.onGuitar,
  });

  final GuitarStrumPattern pattern;
  final int beatTicks;
  final int measureTicks;
  final String sectionId;
  final int instanceIndex;

  /// Section bars this tile covers, and the bar its placement starts on.
  final int startBar;
  final int endBar;
  final int originBar;
  final bool muted;

  /// A stroke lasts until the next one, instead of half a beat at most.
  final bool rings;
  final bool onGuitar;

  /// Tick of the stroke ringing now, or null. The preview shows one pass of the
  /// pattern, so the playing tick wraps into it.
  int? _ringingStroke(WidgetRef ref) {
    if (muted || pattern.lengthTicks <= 0) return null;
    final localBar = ref.watch(
      songwriterActivePositionProvider.select(
        (p) => songwriterBarInRow(
          p,
          sectionId: sectionId,
          instanceIndex: instanceIndex,
          startBar: startBar,
          endBar: endBar,
        ),
      ),
    );
    if (localBar == null) return null;
    return ref.watch(
      songwriterTickInBarProvider.select(
        (tickInBar) => ringingStroke(
          pattern.events,
          ((localBar - originBar) * measureTicks + tickInBar) %
              pattern.lengthTicks,
          gate: rings ? measureTicks : math.max(1, beatTicks ~/ 2),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = StudioPalette.of(context);
    final strokes = [...pattern.events]
      ..sort((a, b) => a.tick.compareTo(b.tick));
    return Semantics(
      key: Key('strumPatternPreview_${pattern.id}'),
      label:
          'Strokes: ${strokes.isEmpty ? 'none' : [for (final stroke in strokes) '${onGuitar ? stroke.direction.name : 'chord'} at tick ${stroke.tick}'].join(', ')}',
      child: StrokeStrip(
        strokes: strokes,
        lengthTicks: pattern.lengthTicks,
        beatTicks: beatTicks,
        onGuitar: onGuitar,
        current: _ringingStroke(ref),
        color: palette.isStudio ? palette.sky : palette.emerald,
      ),
    );
  }
}
