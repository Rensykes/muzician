/// The bars of a Drums or Rhythm lane: a tile for each block, and an empty
/// cell for each free bar.
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/songwriter.dart';
import '../../store/save_system_store.dart';
import '../../store/songwriter_store.dart';
import '../../theme/studio_theme.dart';
import 'songwriter_block_sheet.dart';
import 'songwriter_playhead.dart';

const _perRow = 4;

class BlockBars extends ConsumerWidget {
  const BlockBars({
    super.key,
    required this.section,
    required this.lane,
    required this.instanceIndex,
    this.preview,
  });

  final SongSection section;
  final SongLane lane;
  final int instanceIndex;

  /// Draws what a block plays between two bars of the section.
  final Widget? Function(SongBlock block, int startBar, int endBar)? preview;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final project = ref.watch(songwriterProvider);
    final saves = ref.watch(saveSystemProvider);
    final bars = section.lengthBars.clamp(1, 64);
    final rhythm = lane.kind == SongLaneKind.guitarStrum;
    final kind = rhythm ? 'rhythm' : 'drum';
    final ownerByBar = {
      for (final block in lane.blocks)
        for (var bar = block.startBar; bar < block.endBar; bar++) bar: block,
    };

    Widget tile(SongBlock block, int bar, int span, double width) {
      final content = blockContent(project, saves, lane, block);
      final starts = block.startBar == bar;
      final pattern = block.patternId ?? block.id;
      return _BlockTile(
        tapKey: Key(
          rhythm
              ? 'sheetGuitarStrumTile_${pattern}_${instanceIndex}_$bar'
              : starts
              ? 'sheetDrumTile_$pattern'
              : 'sheetDrumTile_${pattern}_$bar',
        ),
        nameKey: Key(
          rhythm || !starts
              ? 'writerBlockName_${block.id}_${instanceIndex}_$bar'
              : 'writerBlockName_${block.id}_$instanceIndex',
        ),
        name: starts ? content.name : '${content.name} · continued',
        semanticsLabel: starts
            ? 'Edit $kind pattern ${content.name}'
            : 'Continue $kind pattern ${content.name}, '
                  'bars ${block.startBar + 1} through ${block.endBar}',
        width: width,
        // Hits read against the bars above, so they keep the whole width.
        inline: rhythm,
        preview: preview?.call(block, bar, bar + span),
        actions: starts && BlockActionsButton.wanted(lane, content)
            ? BlockActionsButton(
                section: section,
                lane: lane,
                block: block,
                content: content,
                instanceIndex: instanceIndex,
              )
            : null,
        onTap: () =>
            editBlock(context, ref, section: section, lane: lane, block: block),
      );
    }

    List<Widget> cells(int start, double cellWidth) {
      final end = (start + _perRow).clamp(0, bars);
      final cells = <Widget>[];
      var bar = start;
      while (bar < end) {
        final first = bar;
        final block = ownerByBar[first];
        if (block == null) {
          cells.add(
            Expanded(
              child: EmptyBarCell(
                tapKey: Key(
                  'empty${rhythm ? 'GuitarStrum' : 'Drum'}Bar_${lane.id}_${instanceIndex}_$first',
                ),
                semanticsLabel: 'Create $kind pattern at bar ${first + 1}',
                onTap: () => addBlockAt(
                  context,
                  ref,
                  section: section,
                  lane: lane,
                  bar: first,
                ),
              ),
            ),
          );
          bar++;
          continue;
        }
        final span = block.endBar.clamp(first + 1, end) - first;
        cells.add(
          Expanded(
            flex: span,
            child: tile(block, first, span, cellWidth * span),
          ),
        );
        bar += span;
      }
      return cells;
    }

    return LayoutBuilder(
      builder: (context, constraints) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var start = 0; start < bars; start += _perRow)
            Padding(
              padding: EdgeInsets.only(top: start == 0 ? 0 : 6),
              child: SongwriterPlayheadRow(
                sectionId: section.id,
                instanceIndex: instanceIndex,
                rowStartBar: start,
                barsInRow: (bars - start).clamp(1, _perRow),
                // The free bars are as tall as the blocks beside them.
                child: IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: cells(
                      start,
                      constraints.maxWidth / (bars - start).clamp(1, _perRow),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// A free bar: tapping it adds something there.
class EmptyBarCell extends StatelessWidget {
  const EmptyBarCell({
    super.key,
    required this.tapKey,
    required this.semanticsLabel,
    required this.onTap,
  });

  final Key tapKey;
  final String semanticsLabel;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = StudioPalette.of(context);
    return Semantics(
      button: true,
      label: semanticsLabel,
      child: InkWell(
        key: tapKey,
        borderRadius: BorderRadius.circular(6),
        onTap: onTap,
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 2),
          constraints: const BoxConstraints(minHeight: 44),
          decoration: BoxDecoration(
            border: Border.all(color: palette.glassBorder),
            borderRadius: BorderRadius.circular(6),
          ),
          child: Icon(Icons.add_rounded, size: 18, color: palette.textMuted),
        ),
      ),
    );
  }
}

class _BlockTile extends StatelessWidget {
  const _BlockTile({
    required this.tapKey,
    required this.nameKey,
    required this.name,
    required this.semanticsLabel,
    required this.width,
    required this.inline,
    required this.preview,
    required this.actions,
    required this.onTap,
  });

  final Key tapKey;
  final Key nameKey;
  final String name;
  final String semanticsLabel;
  final double width;

  /// Whether the preview may sit beside the name rather than under it. One that
  /// may not is drawn to scale: it spans the tile, under the playhead.
  final bool inline;
  final Widget? preview;
  final Widget? actions;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = StudioPalette.of(context);
    final label = Text(
      name,
      key: nameKey,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(fontSize: 12, color: palette.textPrimary),
    );
    final padding = EdgeInsets.only(left: 8, right: actions == null ? 8 : 0);
    final Widget content;
    if (preview == null || inline && width >= 180) {
      content = Padding(
        padding: padding,
        child: Row(
          children: [
            if (preview == null)
              Expanded(child: label)
            else ...[
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: width * .36),
                child: label,
              ),
              const SizedBox(width: 8),
              Expanded(child: preview!),
            ],
            ?actions,
          ],
        ),
      );
    } else {
      // On a narrow tile the button would leave the name no room.
      final beside = width >= 120;
      content = Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (beside && actions != null)
            Padding(
              padding: padding,
              child: Row(
                children: [
                  Expanded(child: label),
                  actions!,
                ],
              ),
            )
          else
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 5, 8, 3),
              child: label,
            ),
          Padding(
            padding: inline ? padding : EdgeInsets.zero,
            child: Row(
              children: [
                Expanded(child: preview!),
                if (!beside) ?actions,
              ],
            ),
          ),
          const SizedBox(height: 4),
        ],
      );
    }
    return Semantics(
      button: true,
      explicitChildNodes: true,
      label: semanticsLabel,
      child: InkWell(
        key: tapKey,
        borderRadius: BorderRadius.circular(6),
        onTap: onTap,
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 2),
          constraints: const BoxConstraints(minHeight: 44),
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: palette.surface,
            border: Border.all(color: palette.glassBorder),
            borderRadius: BorderRadius.circular(6),
          ),
          child: content,
        ),
      ),
    );
  }
}
