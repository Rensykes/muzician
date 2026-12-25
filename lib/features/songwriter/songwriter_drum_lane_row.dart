/// A Drums track of a Writer section instance.
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/arrangement_content.dart';
import '../../models/songwriter.dart';
import '../../store/save_system_store.dart';
import '../../store/songwriter_store.dart';
import '../../theme/studio_theme.dart';
import 'songwriter_block_bars.dart';
import 'songwriter_block_sheet.dart';
import 'songwriter_flow_preview.dart';
import 'songwriter_lane_header.dart';
import 'songwriter_playhead.dart';
import 'songwriter_track.dart';

class DrumLaneRow extends ConsumerWidget {
  const DrumLaneRow({
    super.key,
    required this.track,
    required this.instanceIndex,
  });

  final SongTrack track;
  final int instanceIndex;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final section = track.section;
    final lane = track.lane;
    final project = ref.watch(songwriterProvider);
    final block = lane.blocks.length == 1 ? lane.blocks.single : null;
    final pattern = project.drumPatterns
        .where((p) => p.id == block?.patternId)
        .firstOrNull;
    // A lone beat over the whole section draws its hits. Anything else needs
    // the names and the free bars of the grid.
    final alone =
        StudioPalette.of(context).isStudio &&
        block != null &&
        block.startBar == 0 &&
        block.endBar == section.lengthBars &&
        pattern != null &&
        pattern.lengthTicks > 0 &&
        blockContent(
              project,
              ref.watch(saveSystemProvider),
              lane,
              block,
            ).problem ==
            null;
    final measureTicks = project.config.measureTicks;
    return TrackFrame(
      track: track,
      instanceIndex: instanceIndex,
      child: alone
          ? _LoneBeat(
              track: track,
              block: block,
              pattern: pattern,
              measureTicks: measureTicks,
              instanceIndex: instanceIndex,
            )
          : BlockBars(
              section: section,
              lane: lane,
              instanceIndex: instanceIndex,
              preview: (block, startBar, endBar) {
                final pattern = project.drumPatterns
                    .where((p) => p.id == block.patternId)
                    .firstOrNull;
                return pattern == null
                    ? null
                    : SizedBox(
                        height: 28,
                        child: _BeatPreview(
                          pattern: pattern,
                          sectionId: section.id,
                          instanceIndex: instanceIndex,
                          startBar: startBar,
                          endBar: endBar,
                          originBar: block.startBar,
                          measureTicks: measureTicks,
                          muted: lane.muted,
                        ),
                      );
              },
            ),
    );
  }
}

/// One beat over the whole section, on a single row.
class _LoneBeat extends ConsumerWidget {
  const _LoneBeat({
    required this.track,
    required this.block,
    required this.pattern,
    required this.measureTicks,
    required this.instanceIndex,
  });

  final SongTrack track;
  final SongBlock block;
  final DrumPattern pattern;
  final int measureTicks;
  final int instanceIndex;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = StudioPalette.of(context);
    final section = track.section;
    final lane = track.lane;
    return SongwriterPlayheadRow(
      sectionId: section.id,
      instanceIndex: instanceIndex,
      rowStartBar: 0,
      barsInRow: section.lengthBars,
      child: Semantics(
        button: true,
        label: 'Edit drum pattern ${pattern.name}',
        child: InkWell(
          key: Key('sheetDrumTile_${pattern.id}'),
          onTap: () => editBlock(
            context,
            ref,
            section: section,
            lane: lane,
            block: block,
          ),
          child: Container(
            height: flowPreviewHeight(context),
            padding: const EdgeInsets.symmetric(vertical: 6),
            decoration: BoxDecoration(
              color: palette.surface,
              borderRadius: BorderRadius.circular(7),
              border: isFollowed(ref, section, lane)
                  ? Border.all(color: palette.sky, width: 2)
                  : null,
            ),
            child: _BeatPreview(
              pattern: pattern,
              sectionId: section.id,
              instanceIndex: instanceIndex,
              startBar: block.startBar,
              endBar: block.endBar,
              originBar: block.startBar,
              measureTicks: measureTicks,
              muted: lane.muted,
            ),
          ),
        ),
      ),
    );
  }
}

/// The hits a placement plays between two bars of the section, lit as they
/// sound.
class _BeatPreview extends StatelessWidget {
  const _BeatPreview({
    required this.pattern,
    required this.sectionId,
    required this.instanceIndex,
    required this.startBar,
    required this.endBar,
    required this.originBar,
    required this.measureTicks,
    required this.muted,
  });

  final DrumPattern pattern;
  final String sectionId;
  final int instanceIndex;
  final int startBar;
  final int endBar;

  /// First bar of the placement.
  final int originBar;
  final int measureTicks;
  final bool muted;

  @override
  Widget build(BuildContext context) {
    final palette = StudioPalette.of(context);
    FlowDrumPainter painter({int? soundingTick}) => FlowDrumPainter(
      pattern: pattern,
      bars: endBar - originBar,
      measureTicks: measureTicks,
      palette: palette,
      soundingTick: soundingTick,
    );
    // The painter draws from the first bar of the placement: a row that
    // continues it shows only the end.
    return ClipRect(
      child: FractionallySizedBox(
        alignment: Alignment.centerRight,
        widthFactor: (endBar - originBar) / (endBar - startBar),
        child: Stack(
          fit: StackFit.expand,
          children: [
            CustomPaint(painter: painter()),
            // A muted lane keeps the playhead, but none of its hits sound.
            if (!muted)
              SongwriterPlayingTick(
                sectionId: sectionId,
                instanceIndex: instanceIndex,
                startBar: startBar,
                endBar: endBar,
                originBar: originBar,
                measureTicks: measureTicks,
                builder: (_, tick) =>
                    CustomPaint(painter: painter(soundingTick: tick)),
              ),
          ],
        ),
      ),
    );
  }
}
