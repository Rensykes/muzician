/// One pass of a Writer section: its ruler, its lanes and its foot.
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/songwriter.dart';
import '../../schema/rules/songwriter_rules.dart';
import '../../models/save_system.dart';
import '../../store/save_system_store.dart';
import '../../store/songwriter_playback_store.dart';
import '../../store/songwriter_store.dart';
import 'songwriter_block_preview.dart';
import '../../theme/studio_theme.dart';
import '../../ui/core/muzician_dialog.dart';
import 'songwriter_undo.dart';
import 'songwriter_audio_lane_row.dart';
import 'songwriter_section_ruler.dart';
import 'songwriter_bar_actions.dart';
import 'songwriter_add_lane.dart';
import 'songwriter_lane_header.dart';
import 'songwriter_drum_lane_row.dart';
import 'songwriter_pattern_lane_row.dart';
import 'songwriter_harmony_lane_row.dart';

class SectionInstance extends ConsumerWidget {
  const SectionInstance({
    super.key,
    required this.section,
    this.onEditInstrumentSave,
    this.onShowInstrumentSave,
    this.onEditMelodyPerformance,
    required this.harmonyLanes,
    required this.instanceIndex,
    required this.keyRoot,
    required this.keyScaleName,
    required this.onEnsureLane,
  });

  final SongSection section;
  final ValueChanged<SaveEntry>? onEditInstrumentSave;
  final ValueChanged<SaveEntry>? onShowInstrumentSave;
  final ValueChanged<String>? onEditMelodyPerformance;
  final List<SongLane> harmonyLanes;
  final int instanceIndex;
  final int? keyRoot;
  final String? keyScaleName;
  final VoidCallback onEnsureLane;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.listen(
      songwriterActivePositionProvider.select(
        (p) =>
            p != null &&
            p.sectionId == section.id &&
            p.instanceIndex == instanceIndex,
      ),
      (prev, next) {
        if (next && !(prev ?? false)) {
          Scrollable.ensureVisible(
            context,
            duration: const Duration(milliseconds: 300),
            alignment: 0.2,
          );
        }
      },
    );
    final flow = StudioPalette.of(context).isStudio;
    final short =
        flow &&
        MediaQuery.sizeOf(context).height < 500 &&
        MediaQuery.sizeOf(context).width >= 600;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (section.repeat > 1)
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: 6),
            child: Text(
              '\u2014 ${instanceIndex + 1} of ${section.repeat} \u2014',
              style: TextStyle(
                color: StudioPalette.of(context).textMuted,
                fontSize: 11,
                letterSpacing: 1.2,
              ),
            ),
          ),
        Padding(
          padding: EdgeInsets.only(
            left: short && harmonyLanes.isEmpty && section.lengthBars <= 4
                ? flowTrackInset(context)
                : 0,
          ),
          child: SongwriterSectionRuler(
            section: section,
            instanceIndex: instanceIndex,
          ),
        ),
        if (!flow) const SizedBox(height: 6),
        for (var li = 0; li < harmonyLanes.length; li++) ...[
          HarmonyLaneHeader(
            section: section,
            lane: harmonyLanes[li],
            laneIndex: li,
          ),
          Padding(
            padding: EdgeInsets.only(
              bottom: li == harmonyLanes.length - 1 ? 0 : 8,
            ),
            child: BarRow(
              section: section,
              onEditInstrumentSave: onEditInstrumentSave,
              onShowInstrumentSave: onShowInstrumentSave,
              lane: harmonyLanes[li],
              instanceIndex: instanceIndex,
              keyRoot: keyRoot,
              keyScaleName: keyScaleName,
              onEnsureLane: onEnsureLane,
              isPrimary: li == 0,
            ),
          ),
        ],
        for (final lane in section.lanes.where(
          (candidate) =>
              candidate.kind == SongLaneKind.save &&
              candidate.anchorLaneId != null &&
              saveAnchorLane(section, candidate) == null,
        )) ...[
          const SizedBox(height: 8),
          _UnresolvedSaveLaneRow(
            key: Key('unresolvedSaveLane_${lane.id}_$instanceIndex'),
            section: section,
            lane: lane,
            instanceIndex: instanceIndex,
            onEditInstrumentSave: onEditInstrumentSave,
          ),
        ],
        for (final kind
            in flow
                ? const [SongLaneKind.melody, SongLaneKind.drum]
                : const [SongLaneKind.drum, SongLaneKind.melody])
          for (final lane in section.lanes.where((l) => l.kind == kind)) ...[
            SizedBox(
              height: short
                  ? 6
                  : flow
                  ? 2
                  : 8,
            ),
            if (kind == SongLaneKind.drum)
              DrumLaneRow(
                key: Key('sheetDrumLane_${lane.id}_$instanceIndex'),
                section: section,
                lane: lane,
                instanceIndex: instanceIndex,
              )
            else
              PatternLaneRow(
                key: Key('sheetMelodyLane_${lane.id}_$instanceIndex'),
                section: section,
                lane: lane,
                instanceIndex: instanceIndex,
                isMelody: true,
                onEditMelodyPerformance: onEditMelodyPerformance,
              ),
          ],
        for (final lane in section.lanes.where(
          (l) => l.kind == SongLaneKind.guitarStrum,
        )) ...[
          const SizedBox(height: 8),
          PatternLaneRow(
            key: Key('sheetGuitarStrumLane_${lane.id}_$instanceIndex'),
            section: section,
            lane: lane,
            instanceIndex: instanceIndex,
            isMelody: false,
          ),
        ],
        // Audio lanes (one strip per audio lane on this section).
        for (final lane in section.lanes.where(
          (l) => l.kind == SongLaneKind.audio,
        ))
          Padding(
            key: Key('sheetAudioLane_${lane.id}_$instanceIndex'),
            padding: const EdgeInsets.only(top: 8),
            child: SongwriterAudioLaneRow(
              section: section,
              lane: lane,
              instanceIndex: instanceIndex,
              clipsById: {
                for (final c in ref.watch(
                  songwriterProvider.select((p) => p.audioClips),
                ))
                  c.id: c,
              },
              assetsById: {
                for (final a in ref.watch(
                  songwriterProvider.select((p) => p.audioAssets),
                ))
                  a.id: a,
              },
            ),
          ),
        SectionFooter(
          section: section,
          instanceIndex: instanceIndex,
          hasHarmonyRow: harmonyLanes.isNotEmpty,
        ),
      ],
    );
  }
}

class _UnresolvedSaveLaneRow extends ConsumerWidget {
  const _UnresolvedSaveLaneRow({
    super.key,
    required this.section,
    required this.lane,
    required this.instanceIndex,
    this.onEditInstrumentSave,
  });

  final SongSection section;
  final SongLane lane;
  final int instanceIndex;
  final ValueChanged<SaveEntry>? onEditInstrumentSave;

  void _showSaveBlockActions(
    BuildContext context,
    WidgetRef ref,
    SongBlock block,
  ) {
    final entry = writerSaveEntryForBlock(ref.read(saveSystemProvider), block);
    final canEditInstrumentSave =
        entry != null &&
        onEditInstrumentSave != null &&
        (entry.snapshot is FretboardSnapshot ||
            entry.snapshot is PianoSnapshot);
    showBarActionSheet(
      context: context,
      title: entry?.name ?? 'Missing Save',
      actions: [
        if (canEditInstrumentSave)
          BarAction(
            key: Key('unresolvedSaveEdit_${block.id}'),
            label: entry.snapshot is PianoSnapshot
                ? 'Edit in Piano'
                : 'Edit in Fretboard',
            icon: Icons.open_in_new,
            onTap: () => onEditInstrumentSave!(entry),
          ),
        BarAction(
          key: Key('unresolvedSaveRemove_${block.id}'),
          label: 'Remove save',
          icon: Icons.bookmark_remove,
          destructive: true,
          onTap: () => _removeSaveBlock(context, ref, block),
        ),
      ],
    );
  }

  void _removeSaveBlock(BuildContext context, WidgetRef ref, SongBlock block) {
    final notifier = ref.read(songwriterProvider.notifier);
    HapticFeedback.lightImpact();
    notifier.removeBlock(
      sectionId: section.id,
      laneId: lane.id,
      blockId: block.id,
    );
    final revision = notifier.historyRevision;
    showUndoSnack(
      context,
      'Save removed',
      historyRevision: notifier.historyRevisionListenable,
      expectedRevision: revision,
      onUndo: () => notifier.undo(ifRevision: revision),
    );
  }

  void _confirmRemoveLane(BuildContext context, WidgetRef ref) {
    showStudioDialog<void>(
      context: context,
      builder: (context) => MuzicianDialog(
        title: 'Remove Save / Voicing lane?',
        content: Text(
          'This removes the lane and its placements. The saved ideas remain in the project.',
          style: TextStyle(color: StudioPalette.of(context).textSecondary),
        ),
        actions: [
          MuzicianDialogButton(
            'Cancel',
            onPressed: () => Navigator.of(context).pop(),
          ),
          MuzicianDialogButton(
            'Remove lane',
            key: Key('confirmRemoveUnresolvedSaveLane_${lane.id}'),
            emphasis: MuzicianDialogEmphasis.destructive,
            onPressed: () {
              Navigator.of(context).pop();
              HapticFeedback.mediumImpact();
              ref
                  .read(songwriterProvider.notifier)
                  .removeLane(sectionId: section.id, laneId: lane.id);
            },
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final notifier = ref.read(songwriterProvider.notifier);
    final saveState = ref.watch(saveSystemProvider);
    final allHarmonyLanes = section.lanes
        .where((candidate) => candidate.kind == SongLaneKind.harmony)
        .toList();
    final compatibleHarmonyLanes = allHarmonyLanes
        .where(
          (candidate) => notifier.canSetSaveLaneAnchorLane(
            sectionId: section.id,
            laneId: lane.id,
            harmonyLaneId: candidate.id,
          ),
        )
        .toList();

    return Container(
      padding: const EdgeInsets.fromLTRB(8, 6, 8, 8),
      decoration: BoxDecoration(
        color: StudioPalette.of(context).orange.withValues(alpha: 0.07),
        border: Border.all(
          color: StudioPalette.of(context).orange.withValues(alpha: 0.3),
        ),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                Icons.link_off,
                size: 13,
                color: StudioPalette.of(context).orange,
              ),
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  '${lane.label ?? 'Save / Voicing'} · Unresolved Harmony anchor',
                  key: Key('unresolvedSaveLaneLabel_${lane.id}_$instanceIndex'),
                  style: TextStyle(
                    color: StudioPalette.of(context).textMuted,
                    fontSize: 11,
                    letterSpacing: 0.6,
                  ),
                ),
              ),
              if (compatibleHarmonyLanes.isNotEmpty)
                DropdownButtonHideUnderline(
                  child: DropdownButton<String>(
                    key: Key('repairSaveAnchor_${lane.id}_$instanceIndex'),
                    value: null,
                    hint: const Text('Reanchor'),
                    isDense: true,
                    iconSize: 16,
                    dropdownColor: StudioPalette.of(context).surface,
                    style: TextStyle(
                      color: StudioPalette.of(context).textSecondary,
                      fontSize: 10,
                    ),
                    items: [
                      for (
                        var index = 0;
                        index < allHarmonyLanes.length;
                        index++
                      )
                        if (compatibleHarmonyLanes.contains(
                          allHarmonyLanes[index],
                        ))
                          DropdownMenuItem(
                            key: Key(
                              'repairSaveAnchorOption_${lane.id}_${allHarmonyLanes[index].id}_$instanceIndex',
                            ),
                            value: allHarmonyLanes[index].id,
                            child: Text(
                              allHarmonyLanes[index].label ??
                                  harmonyLaneFallbackLabel(index),
                            ),
                          ),
                    ],
                    onChanged: (value) {
                      if (value == null) return;
                      final primaryId = primaryHarmonyLane(section)?.id;
                      notifier.setLaneAnchorLane(
                        sectionId: section.id,
                        laneId: lane.id,
                        harmonyLaneId: value == primaryId ? null : value,
                      );
                    },
                  ),
                ),
            ],
          ),
          if (compatibleHarmonyLanes.isEmpty)
            Padding(
              padding: const EdgeInsets.only(left: 18, top: 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'No compatible Harmony lane',
                      style: TextStyle(
                        color: StudioPalette.of(context).textMuted,
                        fontSize: 10,
                      ),
                    ),
                  ),
                  TextButton.icon(
                    key: Key(
                      'removeUnresolvedSaveLane_${lane.id}_$instanceIndex',
                    ),
                    onPressed: () => _confirmRemoveLane(context, ref),
                    icon: const Icon(Icons.delete_outline, size: 14),
                    label: const Text('Remove lane'),
                    style: TextButton.styleFrom(
                      foregroundColor: StudioPalette.of(context).red,
                      visualDensity: VisualDensity.compact,
                    ),
                  ),
                ],
              ),
            ),
          if (lane.blocks.isEmpty)
            Padding(
              padding: EdgeInsets.only(left: 18, top: 4),
              child: Text(
                'No Save blocks',
                style: TextStyle(
                  color: StudioPalette.of(context).textMuted,
                  fontSize: 10,
                ),
              ),
            )
          else
            Padding(
              padding: const EdgeInsets.only(left: 18, top: 4),
              child: Wrap(
                spacing: 5,
                runSpacing: 5,
                children: [
                  for (final block in lane.blocks)
                    ActionChip(
                      key: Key(
                        'unresolvedSaveBlock_${block.id}_$instanceIndex',
                      ),
                      visualDensity: VisualDensity.compact,
                      onPressed: () =>
                          _showSaveBlockActions(context, ref, block),
                      label: Text(
                        'Bar ${block.startBar + 1} · ${writerSaveEntryForBlock(saveState, block)?.name ?? 'Missing Save'}',
                        style: const TextStyle(fontSize: 10),
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
