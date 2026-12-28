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
import '../../theme/studio_theme.dart';
import 'songwriter_audio_lane_row.dart';
import 'songwriter_section_ruler.dart';
import 'songwriter_add_lane.dart';
import 'songwriter_bar_actions.dart';
import 'songwriter_block_preview.dart';
import 'songwriter_lane_header.dart';
import 'songwriter_drum_lane_row.dart';
import 'songwriter_pattern_lane_row.dart';
import 'songwriter_harmony_lane_row.dart';
import 'songwriter_track.dart';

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
    final defaultInstrument = watchDefaultHarmonyInstrument(ref);
    final project = watchTrackNames(ref, section, defaultInstrument);
    SongTrack trackOf(SongLane lane) => SongTrack(
      project: project,
      section: section,
      lane: lane,
      defaultInstrument: defaultInstrument,
    );
    final beside = trackHeadersBeside(context, section);
    final gap = SizedBox(height: beside ? 6 : 2);
    final content = Column(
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
          padding: EdgeInsets.only(left: beside ? flowTrackInset(context) : 0),
          child: SongwriterSectionRuler(
            section: section,
            instanceIndex: instanceIndex,
          ),
        ),
        for (final (index, lane) in harmonyLanes.indexed) ...[
          if (index > 0) gap,
          _chordTrack(trackOf(lane), isPrimary: index == 0),
        ],
        for (final lane in section.lanes.where(
          (candidate) =>
              candidate.kind == SongLaneKind.save &&
              candidate.anchorLaneId != null &&
              saveAnchorLane(section, candidate) == null,
        )) ...[
          const SizedBox(height: 8),
          _UnresolvedVoicingRow(
            key: Key('unresolvedSaveLane_${lane.id}_$instanceIndex'),
            section: section,
            lane: lane,
            instanceIndex: instanceIndex,
            onEditInstrumentSave: onEditInstrumentSave,
          ),
        ],
        for (final track in sectionTracks(
          project,
          section,
          defaultInstrument,
        ).where((track) => track.kind != SongLaneKind.harmony)) ...[
          gap,
          _track(ref, track),
        ],
        SectionFooter(section: section, instanceIndex: instanceIndex),
      ],
    );
    return _KeepWhileCovered(child: content);
  }

  /// The chords with their voicings, and the rhythm under them.
  Widget _chordTrack(SongTrack track, {required bool isPrimary}) => TrackFrame(
    track: track,
    instanceIndex: instanceIndex,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        BarRow(
          section: section,
          onEditInstrumentSave: onEditInstrumentSave,
          onShowInstrumentSave: onShowInstrumentSave,
          lane: track.lane,
          instanceIndex: instanceIndex,
          keyRoot: keyRoot,
          keyScaleName: keyScaleName,
          onEnsureLane: onEnsureLane,
          isPrimary: isPrimary,
        ),
        for (final rhythm in track.rhythms)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: RhythmBars(
              key: Key('sheetGuitarStrumLane_${rhythm.id}_$instanceIndex'),
              section: section,
              lane: rhythm,
              instanceIndex: instanceIndex,
              onGuitar: track.isGuitarChords,
            ),
          ),
      ],
    ),
  );

  Widget _track(WidgetRef ref, SongTrack track) {
    final id = '${track.lane.id}_$instanceIndex';
    return switch (track.kind) {
      SongLaneKind.drum => DrumLaneRow(
        key: Key('sheetDrumLane_$id'),
        track: track,
        instanceIndex: instanceIndex,
      ),
      SongLaneKind.audio => TrackFrame(
        key: Key('sheetAudioLane_$id'),
        track: track,
        instanceIndex: instanceIndex,
        child: SongwriterAudioLaneRow(
          section: section,
          lane: track.lane,
          instanceIndex: instanceIndex,
          clipsById: {
            for (final clip in ref.watch(
              songwriterProvider.select((p) => p.audioClips),
            ))
              clip.id: clip,
          },
          assetsById: {
            for (final asset in ref.watch(
              songwriterProvider.select((p) => p.audioAssets),
            ))
              asset.id: asset,
          },
        ),
      ),
      _ => PatternLaneRow(
        key: Key(
          track.kind == SongLaneKind.melody
              ? 'sheetMelodyLane_$id'
              : 'sheetGuitarStrumLane_$id',
        ),
        track: track,
        instanceIndex: instanceIndex,
        onEditMelodyPerformance: onEditMelodyPerformance,
      ),
    };
  }
}

/// Keeps a section's rows mounted while a sheet, a dialog or an editor covers
/// the Writer. Those act through the row that opened them, and playback can
/// scroll it out of the list meanwhile.
class _KeepWhileCovered extends StatefulWidget {
  const _KeepWhileCovered({required this.child});

  final Widget child;

  @override
  State<_KeepWhileCovered> createState() => _KeepWhileCoveredState();
}

class _KeepWhileCoveredState extends State<_KeepWhileCovered>
    with AutomaticKeepAliveClientMixin {
  bool _covered = false;

  @override
  bool get wantKeepAlive => _covered;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final covered = !(ModalRoute.of(context)?.isCurrent ?? true);
    if (covered == _covered) return;
    _covered = covered;
    updateKeepAlive();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.child;
  }
}

/// Voicings whose chord track is gone, until they get another one.
class _UnresolvedVoicingRow extends ConsumerWidget {
  const _UnresolvedVoicingRow({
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
      title: entry?.name ?? 'Missing voicing',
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
          label: 'Delete voicing',
          icon: Icons.delete_outline,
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
    showTrackUndoSnack(context, ref, 'Voicing deleted');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final notifier = ref.read(songwriterProvider.notifier);
    final saveState = ref.watch(saveSystemProvider);
    final defaultInstrument = watchDefaultHarmonyInstrument(ref);
    final project = watchTrackNames(ref, section, defaultInstrument);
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
                  '${laneNameNow(ref, section, lane)} · No chord track',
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
                    hint: const Text('Plays with…'),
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
                              laneNameNow(ref, section, allHarmonyLanes[index]),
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
                      'No chord track on the same instrument',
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
                    onPressed: () => deleteTrack(
                      context,
                      ref,
                      SongTrack(
                        project: project,
                        section: section,
                        lane: lane,
                        defaultInstrument: defaultInstrument,
                      ),
                    ),
                    icon: const Icon(Icons.delete_outline, size: 14),
                    label: const Text('Delete track'),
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
                'No voicings',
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
                        'Bar ${block.startBar + 1} · ${writerSaveEntryForBlock(saveState, block)?.name ?? 'Missing voicing'}',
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
