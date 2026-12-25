/// A Drum lane of a Writer section instance.
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/songwriter.dart';
import '../../schema/rules/songwriter_rules.dart';
import '../../store/save_system_store.dart';
import '../../store/songwriter_store.dart';
import 'songwriter_block_preview.dart';
import 'songwriter_playhead.dart';
import '../../theme/studio_theme.dart';
import 'drum_pattern_sheet.dart';
import 'songwriter_lane_delete_control.dart';
import 'songwriter_flow_preview.dart';
import 'songwriter_lane_header.dart';

class DrumLaneRow extends ConsumerWidget {
  const DrumLaneRow({
    super.key,
    required this.section,
    required this.lane,
    required this.instanceIndex,
  });

  final SongSection section;
  final SongLane lane;
  final int instanceIndex;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bars = section.lengthBars < 1 ? 1 : section.lengthBars;
    final saveState = ref.watch(saveSystemProvider);
    final ownerByBar = <int, SongBlock>{};
    for (final b in lane.blocks) {
      for (var i = b.startBar; i < b.endBar; i++) {
        ownerByBar[i] = b;
      }
    }
    final patternsById = {
      for (final p in ref.read(songwriterProvider).drumPatterns) p.id: p,
    };
    final block = lane.blocks.length == 1 ? lane.blocks.single : null;
    final pattern = patternsById[block?.patternId];
    final palette = StudioPalette.of(context);
    if (palette.isStudio &&
        block != null &&
        block.startBar >= 0 &&
        block.spanBars > 0 &&
        block.endBar <= bars &&
        pattern != null &&
        pattern.lengthTicks > 0) {
      final entry = writerSaveEntryForBlock(saveState, block);
      if (entry != null || block.saveId == null) {
        final followed = isFollowed(ref, section, lane);
        final measureTicks = ref.watch(
          songwriterProvider.select((p) => p.config.measureTicks),
        );
        FlowDrumPainter drumPainter({int? soundingTick}) => FlowDrumPainter(
          pattern: pattern,
          bars: block.spanBars,
          measureTicks: measureTicks,
          palette: palette,
          soundingTick: soundingTick,
        );
        return FlowTrack(
          section: section,
          lane: lane,
          instance: instanceIndex,
          name: entry?.name ?? pattern.name,
          actions: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (entry != null)
                writerLinkedBlockActionsMenu(
                  context,
                  ref,
                  section: section,
                  lane: lane,
                  block: block,
                  entry: entry,
                  onDeleteLane: () => SongwriterLaneDeleteControl.confirm(
                    context,
                    ref,
                    section,
                    lane,
                  ),
                )
              else
                SongwriterLaneDeleteControl(
                  section: section,
                  lane: lane,
                  instanceIndex: instanceIndex,
                ),
            ],
          ),
          child: SongwriterPlayheadRow(
            sectionId: section.id,
            instanceIndex: instanceIndex,
            rowStartBar: 0,
            barsInRow: bars,
            child: FractionallySizedBox(
              widthFactor: block.spanBars / bars,
              alignment: block.spanBars == bars
                  ? Alignment.center
                  : Alignment(
                      2 * block.startBar / (bars - block.spanBars) - 1,
                      0,
                    ),
              child: Semantics(
                button: true,
                label: 'Edit drum pattern ${pattern.name}',
                child: InkWell(
                  key: Key('sheetDrumTile_${pattern.id}'),
                  onTap: () => showSongwriterDrumPatternSheet(
                    context: context,
                    patternId: pattern.id,
                    sectionId: section.id,
                  ),
                  child: Container(
                    height: flowPreviewHeight(context),
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    decoration: BoxDecoration(
                      color: palette.surface,
                      borderRadius: BorderRadius.circular(7),
                      border: followed
                          ? Border.all(color: palette.sky, width: 2)
                          : null,
                    ),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        CustomPaint(painter: drumPainter()),
                        // A muted lane keeps the playhead, but none of its hits
                        // sound.
                        if (!lane.muted)
                          SongwriterPlayingTick(
                            sectionId: section.id,
                            instanceIndex: instanceIndex,
                            startBar: block.startBar,
                            endBar: block.endBar,
                            originBar: block.startBar,
                            measureTicks: measureTicks,
                            builder: (_, tick) => CustomPaint(
                              painter: drumPainter(soundingTick: tick),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      }
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        const perRow = 4;
        final narrowCells = constraints.maxWidth / perRow < 90;
        final rows = <List<Widget>>[];
        for (var start = 0; start < bars; start += perRow) {
          final end = (start + perRow).clamp(0, bars);
          final cells = <Widget>[];
          var i = start;
          while (i < end) {
            final owner = ownerByBar[i];
            if (owner != null && owner.startBar == i) {
              final span = owner.spanBars.clamp(1, end - i);
              final pattern = owner.patternId == null
                  ? null
                  : patternsById[owner.patternId];
              final saveEntry = writerSaveEntryForBlock(saveState, owner);
              final displayName =
                  saveEntry?.name ?? pattern?.name ?? 'pattern?';
              final hasBrokenReference =
                  owner.saveId != null && saveEntry == null;
              cells.add(
                Expanded(
                  flex: span,
                  child: Semantics(
                    button: true,
                    explicitChildNodes: true,
                    label: 'Edit drum pattern $displayName',
                    hint: 'Open block actions',
                    child: GestureDetector(
                      key: Key('sheetDrumTile_${owner.patternId ?? owner.id}'),
                      behavior: HitTestBehavior.opaque,
                      onTap: () {
                        if (owner.patternId == null) return;
                        showSongwriterDrumPatternSheet(
                          context: context,
                          patternId: owner.patternId!,
                          sectionId: section.id,
                        );
                      },
                      child: Container(
                        margin: const EdgeInsets.symmetric(horizontal: 2),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: StudioPalette.of(context).orange
                              .withValues(alpha: 0.18),
                          border: Border.all(
                            color: StudioPalette.of(context).orange
                                .withValues(alpha: 0.5),
                          ),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (!narrowCells) ...[
                              Icon(
                                Icons.graphic_eq,
                                size: 14,
                                color: StudioPalette.of(context).textPrimary,
                              ),
                              const SizedBox(width: 6),
                            ],
                            Flexible(
                              child: Text(
                                displayName,
                                key: Key(
                                  'writerBlockName_${owner.id}_$instanceIndex',
                                ),
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: StudioPalette.of(context).textPrimary,
                                ),
                              ),
                            ),
                            if (saveEntry != null)
                              writerLinkedBlockActionsMenu(
                                context,
                                ref,
                                section: section,
                                lane: lane,
                                block: owner,
                                entry: saveEntry,
                              ),
                            if (hasBrokenReference)
                              writerBrokenReferenceAction(
                                context,
                                block: owner,
                                onDelete: () => ref
                                    .read(songwriterProvider.notifier)
                                    .removeBlock(
                                      sectionId: section.id,
                                      laneId: lane.id,
                                      blockId: owner.id,
                                    ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              );
              i += span;
            } else if (owner != null) {
              i++;
            } else {
              cells.add(
                Expanded(
                  flex: 1,
                  child: Container(
                    margin: const EdgeInsets.symmetric(horizontal: 2),
                    height: 28,
                    decoration: BoxDecoration(
                      border: Border.all(
                        color: StudioPalette.of(context).glassBorder,
                        style: BorderStyle.solid,
                      ),
                      borderRadius: BorderRadius.circular(6),
                    ),
                  ),
                ),
              );
              i++;
            }
          }
          rows.add(cells);
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.only(left: 4, bottom: 4),
              child: Row(
                children: [
                  FollowPart(section, lane, instanceIndex),
                  Expanded(
                    child: Text(
                      lane.label ?? laneKindFallbackLabel(lane.kind),
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: StudioPalette.of(context).textMuted,
                        fontSize: 11,
                        letterSpacing: 1.2,
                      ),
                    ),
                  ),
                  SongwriterLaneDeleteControl(
                    section: section,
                    lane: lane,
                    instanceIndex: instanceIndex,
                  ),
                ],
              ),
            ),
            for (var r = 0; r < rows.length; r++)
              Padding(
                padding: EdgeInsets.only(bottom: r == rows.length - 1 ? 0 : 6),
                child: SongwriterPlayheadRow(
                  sectionId: section.id,
                  instanceIndex: instanceIndex,
                  rowStartBar: r * perRow,
                  barsInRow: (bars - r * perRow).clamp(1, perRow),
                  child: Row(children: rows[r]),
                ),
              ),
          ],
        );
      },
    );
  }
}
