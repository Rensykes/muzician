import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/arrangement_content.dart' show AudioAsset;
import '../../models/songwriter.dart';
import '../../schema/rules/songwriter_rules.dart' show laneKindFallbackLabel;
import '../../store/save_system_store.dart';
import '../../store/settings_store.dart';
import '../../store/songwriter_store.dart';
import '../../store/songwriter_stretch_controller.dart';
import '../../theme/studio_theme.dart';
import '../../utils/note_utils.dart';
import 'songwriter_audio_clip_body.dart';
import 'songwriter_block_preview.dart';
import 'songwriter_audio_actions.dart';
import 'songwriter_audio_clip_sheet.dart';
import 'songwriter_playhead.dart';
import 'songwriter_lane_delete_control.dart';

IconData fitGlyph(AudioFitMode m) => switch (m) {
  AudioFitMode.loop => Icons.repeat,
  AudioFitMode.oneShot => Icons.play_arrow,
  AudioFitMode.stretch => Icons.swap_horiz,
};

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
    final saveState = ref.watch(saveSystemProvider);
    final spelling = ref.watch(
      settingsProvider.select((settings) => settings.noteSpelling),
    );
    final ownerByBar = <int, SongBlock>{};
    for (final b in lane.blocks) {
      for (var i = b.startBar; i < b.endBar; i++) {
        ownerByBar[i] = b;
      }
    }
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
        final saveEntry = writerSaveEntryForBlock(saveState, owner);
        final hasBrokenReference = owner.saveId != null && saveEntry == null;
        cells.add(
          Expanded(
            flex: span,
            child: Semantics(
              button: true,
              explicitChildNodes: true,
              label:
                  'Audio block ${saveEntry?.name ?? asset?.sourceLabel ?? 'clip'}${hasBrokenReference ? ', broken save reference' : ''}',
              hint: 'Open audio clip editor',
              child: GestureDetector(
                key: Key('sheetAudioTile_${owner.audioClipId ?? owner.id}'),
                behavior: HitTestBehavior.opaque,
                // A block with a null audioClipId (legacy/corrupt save) still
                // renders a placeholder tile; leave it un-tappable rather than
                // force-unwrapping into a crash — every other read here guards it.
                onTap: owner.audioClipId == null
                    ? null
                    : () => showSongwriterAudioClipSheet(
                        context: context,
                        sectionId: section.id,
                        laneId: lane.id,
                        clipId: owner.audioClipId!,
                      ),
                onLongPress: () => ref
                    .read(songwriterProvider.notifier)
                    .removeAudioBlock(
                      sectionId: section.id,
                      laneId: lane.id,
                      blockId: owner.id,
                    ),
                child: Container(
                  height: 44,
                  margin: const EdgeInsets.symmetric(horizontal: 2),
                  child: Stack(
                    children: [
                      Positioned.fill(
                        child: asset == null
                            ? Container(
                                color: StudioPalette.of(
                                  context,
                                ).sky.withValues(alpha: .14),
                              )
                            : AudioClipBody(
                                name: saveEntry?.name ?? asset.sourceLabel,
                                durationMs:
                                    (clip!.trimEndMs == 0
                                        ? asset.durationMs
                                        : clip.trimEndMs) -
                                    clip.trimStartMs,
                                format: asset.format,
                                peaks: asset.peaks,
                                isBroken: false,
                              ),
                      ),
                      if (clip != null || saveEntry != null)
                        Positioned(
                          right: 4,
                          top: 2,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (clip != null)
                                Icon(
                                  fitGlyph(clip.fitMode),
                                  size: 12,
                                  color: StudioPalette.of(context).textPrimary,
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
                            ],
                          ),
                        ),
                      if (hasBrokenReference)
                        Positioned(
                          right: 4,
                          top: 2,
                          child: writerBrokenReferenceAction(
                            context,
                            block: owner,
                            onDelete: () => ref
                                .read(songwriterProvider.notifier)
                                .removeAudioBlock(
                                  sectionId: section.id,
                                  laneId: lane.id,
                                  blockId: owner.id,
                                ),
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
                              color: StudioPalette.of(context).textPrimary,
                              fontSize: 9,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      if (ref
                          .watch(songwriterStretchProcessingProvider)
                          .contains(owner.audioClipId))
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
                              color: StudioPalette.of(context).textPrimary,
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
            child: GestureDetector(
              key: Key('sheetAudioEmpty_${lane.id}_$barIndex'),
              behavior: HitTestBehavior.opaque,
              onTap: () => showSongwriterAudioPicker(
                ref,
                context: context,
                sectionId: section.id,
                laneId: lane.id,
                startBar: barIndex,
                sectionLengthBars: bars,
              ),
              child: Container(
                height: 40,
                margin: const EdgeInsets.symmetric(horizontal: 2),
                decoration: BoxDecoration(
                  border: Border.all(
                    color: StudioPalette.of(context).glassBorder,
                  ),
                  borderRadius: BorderRadius.circular(6),
                ),
              ),
            ),
          ),
        );
        i++;
      }
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 4),
          child: Row(
            children: [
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
        Stack(
          children: [
            Row(children: cells),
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
      ],
    );
  }
}
