import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/arrangement_content.dart' show AudioAsset;
import '../../models/save_system.dart' show SaveSystemState;
import '../../models/songwriter.dart';
import '../../store/save_system_store.dart';
import '../../store/settings_store.dart';
import '../../store/songwriter_store.dart';
import '../../store/songwriter_stretch_controller.dart';
import '../../theme/studio_theme.dart';
import '../../utils/note_utils.dart';
import 'songwriter_audio_clip_body.dart';
import 'songwriter_audio_actions.dart';
import 'songwriter_block_bars.dart';
import 'songwriter_block_sheet.dart';
import 'songwriter_playhead.dart';

IconData fitGlyph(AudioFitMode m) => switch (m) {
  AudioFitMode.loop => Icons.repeat,
  AudioFitMode.oneShot => Icons.play_arrow,
  AudioFitMode.stretch => Icons.swap_horiz,
};

/// The clips of an Audio track, on one row across the section.
class SongwriterAudioLaneRow extends ConsumerWidget {
  const SongwriterAudioLaneRow({
    super.key,
    required this.section,
    required this.lane,
    required this.instanceIndex,
    required this.clipsById,
    required this.assetsById,
  });

  final SongSection section;
  final SongLane lane;
  final int instanceIndex;
  final Map<String, AudioClip> clipsById;
  final Map<String, AudioAsset> assetsById;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bars = section.lengthBars < 1 ? 1 : section.lengthBars;
    final project = ref.watch(songwriterProvider);
    final saves = ref.watch(saveSystemProvider);
    final spelling = ref.watch(
      settingsProvider.select((settings) => settings.noteSpelling),
    );
    final stretching = ref.watch(songwriterStretchProcessingProvider);
    return LayoutBuilder(
      builder: (context, constraints) => Stack(
        children: [
          Row(
            children: _cells(
              context,
              ref,
              project: project,
              saves: saves,
              spelling: spelling,
              stretching: stretching,
              barWidth: constraints.maxWidth / bars,
            ),
          ),
          // Single flat row across the whole section — playhead spans all bars.
          Positioned.fill(
            child: SongwriterRowPlayhead(
              sectionId: section.id,
              instanceIndex: instanceIndex,
              rowStartBar: 0,
              barsInRow: bars,
              highlightActiveBar: true,
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _cells(
    BuildContext context,
    WidgetRef ref, {
    required SongwriterProjectSnapshot project,
    required SaveSystemState saves,
    required NoteSpelling spelling,
    required Set<String> stretching,
    required double barWidth,
  }) {
    final palette = StudioPalette.of(context);
    final bars = section.lengthBars < 1 ? 1 : section.lengthBars;
    final ownerByBar = {
      for (final block in lane.blocks)
        for (var bar = block.startBar; bar < block.endBar; bar++) bar: block,
    };
    final cells = <Widget>[];
    var i = 0;
    while (i < bars) {
      final owner = ownerByBar[i];
      if (owner != null && owner.startBar == i) {
        final span = owner.spanBars.clamp(1, bars - i);
        final clip = owner.audioClipId == null
            ? null
            : clipsById[owner.audioClipId];
        final asset = clip == null ? null : assetsById[clip.assetId];
        final content = blockContent(project, saves, lane, owner);
        final saveEntry = content.entry;
        final width = barWidth * span - 4;
        // On a tile this narrow the button would leave nothing to tap for the
        // editor; the track's sheet lists the block.
        final hasActions =
            BlockActionsButton.wanted(lane, content) &&
            (width >= 84 || content.problem != null);
        // The clip's length and format need more room than its name.
        final roomy =
            !hasActions &&
            width - 16 >= MediaQuery.textScalerOf(context).scale(90);
        final showsFit = clip != null && (roomy || hasActions && width >= 120);
        cells.add(
          Expanded(
            flex: span,
            child: Semantics(
              button: true,
              explicitChildNodes: true,
              label: [
                'Audio block ${saveEntry?.name ?? asset?.sourceLabel ?? 'clip'}',
                ?content.problem,
              ].join(', '),
              hint: 'Open audio clip editor',
              child: GestureDetector(
                key: Key('sheetAudioTile_${owner.audioClipId ?? owner.id}'),
                behavior: HitTestBehavior.opaque,
                // A block with a null audioClipId (legacy/corrupt save) still
                // renders a placeholder tile; leave it un-tappable rather than
                // force-unwrapping into a crash — every other read here guards it.
                onTap: owner.audioClipId == null
                    ? null
                    : () => editBlock(
                        context,
                        ref,
                        section: section,
                        lane: lane,
                        block: owner,
                      ),
                onLongPress: () => deleteBlock(
                  context,
                  ref,
                  section: section,
                  lane: lane,
                  block: owner,
                ),
                child: Container(
                  height: 44,
                  margin: const EdgeInsets.symmetric(horizontal: 2),
                  child: Stack(
                    children: [
                      Positioned.fill(
                        child: asset == null
                            ? ColoredBox(
                                color: palette.sky.withValues(alpha: .14),
                              )
                            : roomy
                            ? AudioClipBody(
                                name: saveEntry?.name ?? asset.sourceLabel,
                                durationMs:
                                    (clip!.trimEndMs == 0
                                        ? asset.durationMs
                                        : clip.trimEndMs) -
                                    clip.trimStartMs,
                                format: asset.format,
                                peaks: asset.peaks,
                                isBroken: false,
                              )
                            : _NarrowClip(
                                name: saveEntry?.name ?? asset.sourceLabel,
                                peaks: asset.peaks,
                                palette: palette,
                                right: showsFit
                                    ? 60
                                    : hasActions
                                    ? 44
                                    : 4,
                              ),
                      ),
                      if (showsFit)
                        Positioned(
                          right: hasActions ? 44 : 6,
                          top: 4,
                          child: Icon(
                            fitGlyph(clip.fitMode),
                            size: 12,
                            color: palette.textPrimary,
                          ),
                        ),
                      if (hasActions)
                        Positioned(
                          right: 0,
                          top: 0,
                          child: BlockActionsButton(
                            section: section,
                            lane: lane,
                            block: owner,
                            content: content,
                            instanceIndex: instanceIndex,
                          ),
                        ),
                      if (saveEntry != null && asset == null)
                        Positioned(
                          left: 4,
                          bottom: 2,
                          child: Text(
                            saveEntry.name,
                            key: Key(
                              'writerBlockName_${owner.id}_$instanceIndex',
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: palette.textPrimary,
                              fontSize: 9,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      if (stretching.contains(owner.audioClipId))
                        const Positioned(
                          left: 4,
                          top: 2,
                          child: SizedBox(
                            width: 12,
                            height: 12,
                            child: CircularProgressIndicator(strokeWidth: 1.6),
                          ),
                        ),
                      if (clip != null && clip.segments.isNotEmpty)
                        Positioned(
                          left: 4,
                          right: 4,
                          bottom: 2,
                          child: Text(
                            clip.segments
                                .map(
                                  (s) => s.chordSymbol == null
                                      ? '◆'
                                      : s.chordRootPc == null ||
                                            s.chordQuality == null
                                      ? s.chordSymbol!
                                      : formatRecognizedChordLabel(
                                          symbol: s.chordSymbol!,
                                          rootPc: s.chordRootPc!,
                                          quality: s.chordQuality!,
                                          spelling: spelling,
                                        ),
                                )
                                .join('  '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: palette.textPrimary,
                              fontSize: 9,
                            ),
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
        final barIndex = i;
        cells.add(
          Expanded(
            flex: 1,
            child: EmptyBarCell(
              tapKey: Key('sheetAudioEmpty_${lane.id}_$barIndex'),
              semanticsLabel: 'Record or import audio at bar ${barIndex + 1}',
              onTap: () => showSongwriterAudioPicker(
                ref,
                context: context,
                sectionId: section.id,
                laneId: lane.id,
                startBar: barIndex,
                sectionLengthBars: bars,
              ),
            ),
          ),
        );
        i++;
      }
    }
    return cells;
  }
}

/// A clip without the room for its length: its name over its waveform.
class _NarrowClip extends StatelessWidget {
  const _NarrowClip({
    required this.name,
    required this.peaks,
    required this.palette,
    required this.right,
  });

  final String name;
  final List<int> peaks;
  final StudioPalette palette;

  /// Room left free for the button at the end.
  final double right;

  @override
  Widget build(BuildContext context) => Container(
    padding: EdgeInsets.fromLTRB(4, 3, right, 3),
    decoration: BoxDecoration(
      color: palette.surface,
      borderRadius: BorderRadius.circular(6),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: palette.textPrimary,
            fontSize: 11,
            height: 1.2,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 2),
        Expanded(
          child: ClipRect(
            child: CustomPaint(
              painter: AudioWaveformPainter(peaks: peaks, palette: palette),
            ),
          ),
        ),
      ],
    ),
  );
}
