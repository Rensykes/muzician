/// Notation-Sheet (lead-sheet inspired) — the sole Writer layout.
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/songwriter.dart';
import '../../models/guitar_sound.dart' show GuitarTone;
import '../../models/harmony_lane_instrument.dart';
import '../../schema/rules/save_system_rules.dart' show resolveSaveInProject;
import '../../schema/rules/songwriter_library_match_rules.dart';
import '../../schema/rules/songwriter_playback_rules.dart';
import '../../schema/rules/songwriter_play_along_rules.dart'
    show initialLaneView;
import '../../schema/rules/songwriter_rules.dart';
import '../../schema/rules/songwriter_third_above_rules.dart';
import '../../schema/rules/songwriter_voicing_rules.dart';
import '../../models/save_system.dart';
import '../../store/save_system_store.dart';
import '../../store/writer_save_binding_store.dart';
import '../../ui/library_sheet.dart';
import '../../ui/save_card_label.dart';
import '../../store/songwriter_playback_store.dart';
import '../../store/songwriter_stretch_controller.dart';
import 'writer_save_choice_dialog.dart';
import '../../store/songwriter_store.dart';
import '../../store/settings_store.dart';
import '../../ui/core/coach_overlay.dart';
import '../../ui/glass_snackbar.dart';
import '../../utils/note_utils.dart';
import 'songwriter_block_preview.dart';
import 'songwriter_coach_steps.dart';
import 'songwriter_playhead.dart';
import '../../theme/studio_theme.dart';
import '../../ui/core/muzician_dialog.dart';
import 'drum_pattern_sheet.dart';
import 'guitar_strum_pattern_sheet.dart';
import 'harmony_chord_sheet.dart';
import 'songwriter_header.dart';
import 'songwriter_import_flow.dart';
import 'songwriter_mixer_sheet.dart';
import 'songwriter_save_panel.dart';
import 'songwriter_structure_editor.dart';
import 'songwriter_undo.dart';
import '../_mockup_shell.dart';
import 'songwriter_audio_lane_row.dart';
import 'songwriter_chord_preview.dart';
import 'songwriter_play_along.dart';
import 'songwriter_split_bar.dart';
import '../../schema/rules/songwriter_bar_split_rules.dart'
    show barBeatLabel, barSplitPatterns, beatCountLabel, blockSplitPatternOf;
import '../../store/songwriter_practice_store.dart';
import '../../store/fretboard_store.dart';
import 'songwriter_lane_delete_control.dart';
import 'songwriter_section_ruler.dart';
import 'songwriter_melody_pattern_editor.dart';
import 'songwriter_melody_timeline.dart';
import 'songwriter_flow_preview.dart';
import 'songwriter_move_bars_dialog.dart';
import 'songwriter_section_ops_dialogs.dart';
import '../../store/songwriter_view_store.dart';

class SongwriterScreenSheet extends ConsumerStatefulWidget {
  const SongwriterScreenSheet({
    super.key,
    this.onEditInstrumentSave,
    this.onShowInstrumentSave,
    this.onEditMelodyPerformance,
  });

  final ValueChanged<SaveEntry>? onEditInstrumentSave;

  /// Shows a Harmony save's shape in its instrument without a linked edit,
  /// e.g. a sub-bar chord of an imported bar.
  final ValueChanged<SaveEntry>? onShowInstrumentSave;
  final ValueChanged<String>? onEditMelodyPerformance;

  @override
  ConsumerState<SongwriterScreenSheet> createState() =>
      _SongwriterScreenSheetState();
}

class _SongwriterScreenSheetState extends ConsumerState<SongwriterScreenSheet> {
  final _coachKeys = WriterCoachKeys();

  void _openSaveLoad(BuildContext context, {int initialTabIndex = 0}) {
    showLibrarySheet(
      context: context,
      child: SongwriterSavePanel(initialTabIndex: initialTabIndex),
    );
  }

  Future<void> _saveProject(BuildContext ctx) async {
    final projectId = ref.read(saveSystemProvider).selectedProjectId;
    if (projectId == null) return;
    final binding = ref.read(writerSaveBindingProvider)[projectId];
    final id = binding?.activeSaveId;
    SaveEntry? entry;
    if (id != null) {
      for (final s in ref.read(saveSystemProvider).saves) {
        if (s.id == id) {
          entry = s;
          break;
        }
      }
    }
    if (entry == null) {
      _openSaveLoad(ctx);
      return;
    }
    if (binding!.alwaysOverwrite) {
      await _overwrite(entry);
      return;
    }
    final choice = await showWriterSaveChoiceDialog(ctx, saveName: entry.name);
    if (!mounted) return;
    if (choice == null) return;
    if (choice.action == WriterSaveAction.saveAsNew) {
      // ignore: use_build_context_synchronously
      _openSaveLoad(context);
      return;
    }
    if (choice.dontAskAgain) {
      ref
          .read(writerSaveBindingProvider.notifier)
          .setAlwaysOverwrite(projectId, true);
    }
    await _overwrite(entry);
  }

  Future<void> _overwrite(SaveEntry entry) async {
    final saved = await ref
        .read(songwriterProvider.notifier)
        .overwriteNamedSave(entry.id);
    if (!mounted) return;
    if (!saved) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        const SnackBar(content: Text('Could not save this Writer version.')),
      );
      return;
    }
    HapticFeedback.mediumImpact();
    final messenger = ScaffoldMessenger.maybeOf(context);
    messenger?.showSnackBar(
      const SnackBar(content: Text('Saved'), duration: Duration(seconds: 1)),
    );
  }

  void _openStructure(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: StudioRouteTheme.builder(
          context,
          (_) => const SongwriterStructureEditor(),
        ),
        fullscreenDialog: true,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(songwriterStretchTempoWatcherProvider);
    final project = ref.watch(songwriterProvider);
    final notifier = ref.read(songwriterProvider.notifier);
    final flow = StudioPalette.of(context).isStudio;
    final selectedProjectId = ref.watch(
      saveSystemProvider.select((saveState) => saveState.selectedProjectId),
    );
    final playAlongOpen = ref.watch(
      songwriterPracticeProvider.select((practice) => practice.open),
    );
    final reconciliationConflicts = ref
        .watch(writerReconciliationConflictsProvider)
        .where((conflict) => conflict.projectId == selectedProjectId)
        .toList();
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: StudioPalette.of(context).gradientColors,
        ),
      ),
      child: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            KeyedSubtree(
              key: _coachKeys.header,
              child: SongwriterHeader(
                onOpenSaveLoad: () => _openSaveLoad(context),
                onOpenStructure: () => _openStructure(context),
                onStartTour: () =>
                    startCoachTour(context, writerCoachSteps(_coachKeys)),
                onSave: () => _saveProject(context),
                onImport: () => showWriterImportFlow(context, ref),
              ),
            ),
            if (reconciliationConflicts.isNotEmpty && selectedProjectId != null)
              MaterialBanner(
                key: const Key('writerReconciliationConflictBanner'),
                backgroundColor: StudioPalette.of(context).orange
                    .withValues(alpha: 0.10),
                forceActionsBelow: true,
                content: Text(
                  reconciliationConflicts.length == 1
                      ? 'A Writer block had two saved versions. Both were kept, and the arrangement uses the recovered version.'
                      : '${reconciliationConflicts.length} Writer blocks had two saved versions. Both were kept, and the arrangement uses the recovered versions.',
                  style: TextStyle(
                    color: StudioPalette.of(context).textPrimary,
                  ),
                ),
                actions: [
                  TextButton(
                    key: const Key('writerReconciliationReviewSaves'),
                    onPressed: () async {
                      await notifier.acknowledgeWriterReconciliationConflicts(
                        selectedProjectId,
                      );
                      if (!context.mounted) return;
                      _openSaveLoad(context, initialTabIndex: 1);
                    },
                    child: const Text('Review both versions'),
                  ),
                ],
              ),
            if (playAlongOpen) const SongwriterPlayAlongPanel(),
            Expanded(
              child: KeyedSubtree(
                key: _coachKeys.body,
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final twoColumns =
                        constraints.maxWidth >= 1100 &&
                        project.sections.length > 1;
                    final wide = flow && constraints.maxWidth >= 1000;
                    final inset = wide
                        ? 32.0
                        : (constraints.maxWidth < 700 ? 16.0 : 24.0);
                    final columnWidth = twoColumns
                        ? (constraints.maxWidth - 2 * inset - 24) / 2
                        : null;
                    if (flow && project.sections.isEmpty) {
                      return _FlowStart(
                        key: _coachKeys.addSection,
                        onAdd: () =>
                            notifier.addSection(label: null, lengthBars: 8),
                        onImport: () => showWriterImportFlow(context, ref),
                      );
                    }
                    return ListView(
                      padding: EdgeInsets.fromLTRB(
                        inset,
                        wide ? 20 : 4,
                        inset,
                        80,
                      ),
                      children: [
                        if (project.sections.isEmpty)
                          _EmptyState(
                            key: const Key('songwriterEmptyHint'),
                            onImport: () => showWriterImportFlow(context, ref),
                            onAddSection: () =>
                                notifier.addSection(label: null, lengthBars: 8),
                          ),
                        if (project.sections.length > 1 && !flow)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: Wrap(
                              children: [
                                TextButton.icon(
                                  key: const Key('writerCollapseAllSections'),
                                  style: TextButton.styleFrom(
                                    minimumSize: const Size(44, 44),
                                    foregroundColor: StudioPalette.of(context)
                                        .textSecondary,
                                  ),
                                  icon: const Icon(Icons.unfold_less, size: 18),
                                  label: const Text('Collapse all'),
                                  onPressed: () => ref
                                      .read(
                                        writerCollapsedSectionsProvider
                                            .notifier,
                                      )
                                      .collapseAll(
                                        project.sections.map((s) => s.id),
                                      ),
                                ),
                                TextButton.icon(
                                  key: const Key('writerExpandAllSections'),
                                  style: TextButton.styleFrom(
                                    minimumSize: const Size(44, 44),
                                    foregroundColor: StudioPalette.of(context)
                                        .textSecondary,
                                  ),
                                  icon: const Icon(Icons.unfold_more, size: 18),
                                  label: const Text('Expand all'),
                                  onPressed: () => ref
                                      .read(
                                        writerCollapsedSectionsProvider
                                            .notifier,
                                      )
                                      .expandAll(),
                                ),
                              ],
                            ),
                          ),
                        if (twoColumns)
                          // Wide layout: sections flow in two columns.
                          Wrap(
                            spacing: 24,
                            runSpacing: 24,
                            children: [
                              for (final section in project.sections)
                                SizedBox(
                                  width: columnWidth,
                                  child: _SectionSheet(
                                    sectionId: section.id,
                                    onEditInstrumentSave:
                                        widget.onEditInstrumentSave,
                                    onShowInstrumentSave:
                                        widget.onShowInstrumentSave,
                                    onEditMelodyPerformance:
                                        widget.onEditMelodyPerformance,
                                  ),
                                ),
                            ],
                          )
                        else
                          for (final section in project.sections)
                            Padding(
                              padding: EdgeInsets.only(bottom: flow ? 10 : 24),
                              child: _SectionSheet(
                                sectionId: section.id,
                                onEditInstrumentSave:
                                    widget.onEditInstrumentSave,
                                onShowInstrumentSave:
                                    widget.onShowInstrumentSave,
                                onEditMelodyPerformance:
                                    widget.onEditMelodyPerformance,
                              ),
                            ),
                        Padding(
                          padding: const EdgeInsets.only(top: 12),
                          child: KeyedSubtree(
                            key: _coachKeys.addSection,
                            child: _AddSectionRule(
                              key: const Key('songwriterAddSection'),
                              onTap: () {
                                HapticFeedback.lightImpact();
                                notifier.addSection(label: null, lengthBars: 8);
                              },
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SectionSheet extends ConsumerWidget {
  const _SectionSheet({
    required this.sectionId,
    this.onEditInstrumentSave,
    this.onShowInstrumentSave,
    this.onEditMelodyPerformance,
  });
  final String sectionId;
  final ValueChanged<SaveEntry>? onEditInstrumentSave;
  final ValueChanged<SaveEntry>? onShowInstrumentSave;
  final ValueChanged<String>? onEditMelodyPerformance;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final section = ref.watch(
      songwriterProvider.select(
        (p) => p.sections.firstWhere(
          (s) => s.id == sectionId,
          orElse: () => const SongSection(id: '', lengthBars: 0, order: 0),
        ),
      ),
    );
    if (section.id.isEmpty) return const SizedBox.shrink();
    final notifier = ref.read(songwriterProvider.notifier);
    final config = ref.watch(songwriterProvider.select((p) => p.config));
    final collapsed = ref.watch(
      writerCollapsedSectionsProvider.select((ids) => ids.contains(sectionId)),
    );
    // Playback entering a folded section unfolds it, so the playhead never
    // runs inside a hidden section.
    ref.listen(
      songwriterActivePositionProvider.select(
        (p) => p != null && p.sectionId == sectionId,
      ),
      (prev, next) {
        if (next && collapsed) {
          ref.read(writerCollapsedSectionsProvider.notifier).expand(sectionId);
        }
      },
    );

    var harmonyLanes = section.lanes
        .where((l) => l.kind == SongLaneKind.harmony)
        .toList();
    // Voicings without an anchor are drawn on the first Harmony row, so they
    // need the placeholder even beside a Melody or Drum lane.
    final hasUnanchoredVoicings = section.lanes.any(
      (lane) =>
          lane.kind == SongLaneKind.save &&
          lane.anchorLaneId == null &&
          lane.blocks.isNotEmpty,
    );
    if (harmonyLanes.isEmpty &&
        (hasUnanchoredVoicings ||
            !section.lanes.any(
              (lane) =>
                  lane.kind == SongLaneKind.melody ||
                  lane.kind == SongLaneKind.drum,
            ))) {
      // Placeholder so the empty bar grid still renders; the first chord tap
      // creates the real lane via onEnsureLane.
      harmonyLanes = const [
        SongLane(id: '', kind: SongLaneKind.harmony, order: 0),
      ];
    }

    if (collapsed) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _SectionHeading(section: section),
          const SizedBox(height: 4),
          GestureDetector(
            key: Key('writerSectionCollapsedSummary_${section.id}'),
            behavior: HitTestBehavior.opaque,
            onTap: () => ref
                .read(writerCollapsedSectionsProvider.notifier)
                .expand(section.id),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 44),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  '${section.lengthBars} bars'
                  '${section.repeat > 1 ? ' ×${section.repeat}' : ''}'
                  ' · ${section.lanes.length} '
                  '${section.lanes.length == 1 ? 'lane' : 'lanes'}'
                  ' — tap to expand',
                  style: TextStyle(
                    color: StudioPalette.of(context).textMuted,
                    fontSize: 12,
                  ),
                ),
              ),
            ),
          ),
        ],
      );
    }

    final flow = StudioPalette.of(context).isStudio;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SectionHeading(section: section),
        SizedBox(height: flow ? 0 : 8),
        for (var i = 0; i < section.repeat.clamp(1, 32); i++)
          Padding(
            padding: EdgeInsets.only(bottom: i == section.repeat - 1 ? 0 : 18),
            child: _SectionInstance(
              key: Key('sectionInstance_${section.id}_$i'),
              section: section,
              onEditInstrumentSave: onEditInstrumentSave,
              onShowInstrumentSave: onShowInstrumentSave,
              onEditMelodyPerformance: onEditMelodyPerformance,
              harmonyLanes: harmonyLanes,
              instanceIndex: i,
              keyRoot: config.keyRoot,
              keyScaleName: config.keyScaleName,
              onEnsureLane: () => notifier.addLane(
                sectionId: sectionId,
                kind: SongLaneKind.harmony,
                label: 'Harmony',
              ),
            ),
          ),
        if (harmonyLanes.isEmpty && !flow)
          TextButton.icon(
            icon: const Icon(Icons.add),
            label: const Text('Add Harmony'),
            onPressed: () => _addHarmonyLane(context, ref, sectionId),
          ),
        // Save-lane blocks are rendered inline on the bar grid (badge over a
        // chord, or a standalone save cell), so no separate lane summary here.
      ],
    );
  }
}

class _SectionInstance extends ConsumerWidget {
  const _SectionInstance({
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
    final emptyLyrics =
        instanceIndex >= section.lyrics.length ||
        section.lyrics[instanceIndex].isEmpty;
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
                ? _flowTrackInset(context)
                : 0,
          ),
          child: SongwriterSectionRuler(
            section: section,
            instanceIndex: instanceIndex,
          ),
        ),
        if (!flow) const SizedBox(height: 6),
        for (var li = 0; li < harmonyLanes.length; li++) ...[
          _HarmonyLaneHeader(
            section: section,
            lane: harmonyLanes[li],
            laneIndex: li,
          ),
          Padding(
            padding: EdgeInsets.only(
              bottom: li == harmonyLanes.length - 1 ? 0 : 8,
            ),
            child: _BarRow(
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
              _DrumLaneRow(
                key: Key('sheetDrumLane_${lane.id}_$instanceIndex'),
                section: section,
                lane: lane,
                instanceIndex: instanceIndex,
              )
            else
              _PatternLaneRow(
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
          _PatternLaneRow(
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
        // Free-text lyrics for this verse — decoupled from bars.
        if (flow && harmonyLanes.isEmpty)
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(
                child: TextButton.icon(
                  style: TextButton.styleFrom(padding: EdgeInsets.zero),
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('Add Harmony'),
                  onPressed: () => _addHarmonyLane(context, ref, section.id),
                ),
              ),
              Flexible(
                child: PopupMenuButton<String>(
                  tooltip: 'Add lane',
                  onSelected: (value) {
                    if (value == 'lyrics') {
                      _SectionLyrics(
                        section: section,
                        instanceIndex: instanceIndex,
                      )._edit(context, ref, '');
                    } else {
                      _addPatternLane(ref, section, value);
                    }
                  },
                  itemBuilder: (_) => [
                    ..._laneChoices(includeStrum: false),
                    if (emptyLyrics)
                      PopupMenuItem(
                        key: Key('sectionLyrics_${section.id}_$instanceIndex'),
                        value: 'lyrics',
                        child: const ListTile(
                          leading: Icon(Icons.lyrics_outlined),
                          title: Text('Add lyrics'),
                        ),
                      ),
                  ],
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 44),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.add, size: 17),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            'Add lane',
                            style: TextStyle(
                              color: StudioPalette.of(context).textSecondary,
                              fontSize: 14,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        if (!(flow && harmonyLanes.isEmpty && emptyLyrics)) ...[
          const SizedBox(height: 8),
          _SectionLyrics(section: section, instanceIndex: instanceIndex),
        ],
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

/// Free-text lyrics block for one verse (repeat instance) of a section.
/// Tapping opens a multi-line editor; the text is stored on the section, not
/// on any bar.
class _SectionLyrics extends ConsumerWidget {
  const _SectionLyrics({required this.section, required this.instanceIndex});

  final SongSection section;
  final int instanceIndex;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = instanceIndex < section.lyrics.length
        ? section.lyrics[instanceIndex]
        : '';
    final palette = StudioPalette.of(context);
    if (palette.isStudio && text.isEmpty) {
      return Align(
        alignment: Alignment.centerRight,
        child: TextButton.icon(
          key: Key('sectionLyrics_${section.id}_$instanceIndex'),
          style: TextButton.styleFrom(foregroundColor: palette.textSecondary),
          onPressed: () => _edit(context, ref, text),
          icon: const Icon(Icons.add, size: 18),
          label: const Text('Add lyrics'),
        ),
      );
    }
    return GestureDetector(
      key: Key('sectionLyrics_${section.id}_$instanceIndex'),
      behavior: HitTestBehavior.opaque,
      onTap: () => _edit(context, ref, text),
      child: Container(
        width: double.infinity,
        constraints: const BoxConstraints(minHeight: 44),
        margin: const EdgeInsets.only(left: 4, right: 4),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: StudioPalette.of(context).sky.withValues(alpha: 0.10),
          border: Border.all(
            color: StudioPalette.of(context).sky.withValues(alpha: 0.35),
          ),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: EdgeInsets.only(top: 1, right: 8),
              child: Icon(
                Icons.lyrics_outlined,
                size: 14,
                color: StudioPalette.of(context).textMuted,
              ),
            ),
            Expanded(
              child: Text(
                text.isEmpty ? 'Add lyrics…' : text,
                style: TextStyle(
                  fontSize: 13,
                  height: 1.35,
                  color: text.isEmpty
                      ? StudioPalette.of(context).textMuted
                      : StudioPalette.of(context).textPrimary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _edit(BuildContext context, WidgetRef ref, String current) {
    showStudioDialog<void>(
      context: context,
      builder: (context) => _SectionLyricsDialog(
        initialText: current,
        onSave: (text) => ref
            .read(songwriterProvider.notifier)
            .setSectionLyric(
              sectionId: section.id,
              verseIndex: instanceIndex,
              text: text,
            ),
      ),
    );
  }
}

class _SectionLyricsDialog extends StatefulWidget {
  const _SectionLyricsDialog({required this.initialText, required this.onSave});
  final String initialText;
  final ValueChanged<String> onSave;

  @override
  State<_SectionLyricsDialog> createState() => _SectionLyricsDialogState();
}

class _SectionLyricsDialogState extends State<_SectionLyricsDialog> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initialText,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MuzicianDialog(
      title: 'Lyrics',
      content: TextField(
        key: const Key('sectionLyricsField'),
        controller: _controller,
        autofocus: true,
        maxLines: null,
        minLines: 3,
        style: TextStyle(color: StudioPalette.of(context).textPrimary),
        decoration: const InputDecoration(hintText: 'Type the lyrics…'),
      ),
      actions: [
        MuzicianDialogButton('Cancel', onPressed: () => Navigator.pop(context)),
        MuzicianDialogButton(
          'Save',
          buttonKey: const Key('sectionLyricsSave'),
          emphasis: MuzicianDialogEmphasis.primary,
          onPressed: () {
            widget.onSave(_controller.text);
            Navigator.pop(context);
          },
        ),
      ],
    );
  }
}

class _VerseLyricDialog extends StatefulWidget {
  const _VerseLyricDialog({
    required this.verseNumber,
    required this.initialText,
    required this.onSave,
  });
  final int verseNumber;
  final String initialText;
  final ValueChanged<String> onSave;

  @override
  State<_VerseLyricDialog> createState() => _VerseLyricDialogState();
}

class _VerseLyricDialogState extends State<_VerseLyricDialog> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initialText,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MuzicianDialog(
      title: 'Lyrics — Verse ${widget.verseNumber}',
      content: TextField(
        key: const Key('verseLyricField'),
        controller: _controller,
        autofocus: true,
        maxLines: null,
        minLines: 2,
        style: TextStyle(color: StudioPalette.of(context).textPrimary),
        decoration: const InputDecoration(hintText: 'Words for this verse…'),
      ),
      actions: [
        MuzicianDialogButton('Cancel', onPressed: () => Navigator.pop(context)),
        MuzicianDialogButton(
          'Save',
          buttonKey: const Key('verseLyricSave'),
          emphasis: MuzicianDialogEmphasis.primary,
          onPressed: () {
            widget.onSave(_controller.text);
            Navigator.pop(context);
          },
        ),
      ],
    );
  }
}

/// Whether [section] has two lanes of one kind, so **Reorder lanes…** has
/// something to move (the sheet renders fixed kind groups).
bool _sectionHasReorderableLanes(SongSection section) {
  final counts = <SongLaneKind, int>{};
  for (final lane in section.lanes) {
    final next = (counts[lane.kind] ?? 0) + 1;
    if (next >= 2) return true;
    counts[lane.kind] = next;
  }
  return false;
}

class _SectionHeading extends ConsumerWidget {
  const _SectionHeading({required this.section});
  final SongSection section;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final notifier = ref.read(songwriterProvider.notifier);
    final collapsed = ref.watch(
      writerCollapsedSectionsProvider.select((ids) => ids.contains(section.id)),
    );
    final canAddGuitarStrumLane = notifier.canAddGuitarStrumLane(section.id);
    final flow = StudioPalette.of(context).isStudio;
    final size = MediaQuery.sizeOf(context);
    final short = size.height < 500;
    final disclosureStyle = TextButton.styleFrom(
      minimumSize: const Size(44, 44),
      padding: EdgeInsets.symmetric(horizontal: flow ? 4 : 8),
      foregroundColor: StudioPalette.of(context).textSecondary,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
      textStyle: TextStyle(
        fontFamily: StudioPalette.of(context).fontFamily,
        fontSize: flow ? 14 : 12,
        fontWeight: FontWeight.w600,
      ),
    );
    final title = (section.label?.isNotEmpty ?? false)
        ? (flow ? section.label! : section.label!.toUpperCase())
        : (flow ? 'Section' : 'SECTION');
    return Column(
      crossAxisAlignment: flow
          ? CrossAxisAlignment.stretch
          : CrossAxisAlignment.start,
      children: [
        Wrap(
          alignment: flow ? WrapAlignment.spaceBetween : WrapAlignment.start,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: flow ? 0 : 4,
          children: [
            if (!flow)
              IconButton(
                key: Key('writerSectionFold_${section.id}'),
                tooltip: collapsed ? 'Expand section' : 'Collapse section',
                constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                padding: EdgeInsets.zero,
                icon: Icon(
                  collapsed ? Icons.expand_more : Icons.expand_less,
                  size: 20,
                  color: StudioPalette.of(context).textSecondary,
                ),
                onPressed: () => ref
                    .read(writerCollapsedSectionsProvider.notifier)
                    .toggle(section.id),
              ),
            SizedBox(
              width: flow
                  ? (size.width < 360
                        ? 78
                        : size.width < 600
                        ? 98
                        : 146)
                  : double.infinity,
              child: GestureDetector(
                onTap: flow
                    ? () => ref
                          .read(writerCollapsedSectionsProvider.notifier)
                          .toggle(section.id)
                    : () => _editName(context, notifier),
                key: flow ? Key('writerSectionFold_${section.id}') : null,
                behavior: HitTestBehavior.opaque,
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    minHeight: flow && !short ? 56 : 44,
                  ),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: StudioPalette.of(context).textPrimary,
                              fontSize: 20,
                              fontWeight: flow
                                  ? FontWeight.w800
                                  : FontWeight.w700,
                              letterSpacing: flow ? -.6 : 0.2,
                            ),
                          ),
                        ),
                        if (flow)
                          Icon(
                            collapsed ? Icons.expand_more : Icons.expand_less,
                            size: 17,
                            semanticLabel: collapsed
                                ? 'Expand section'
                                : 'Collapse section',
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            if (!flow) const SizedBox(width: 8),
            if (flow)
              TextButton(
                key: Key('barsPill_${section.id}'),
                style: disclosureStyle,
                child: Text('${section.lengthBars} bars'),
                onPressed: () => _openStepper(
                  context,
                  title: 'Bars',
                  value: section.lengthBars,
                  min: 1,
                  onChanged: (v) => notifier.setSectionLength(section.id, v),
                ),
              )
            else
              GestureDetector(
                key: Key('barsPill_${section.id}'),
                onTap: () => _openStepper(
                  context,
                  title: 'Bars',
                  value: section.lengthBars,
                  min: 1,
                  onChanged: (v) => notifier.setSectionLength(section.id, v),
                ),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    minWidth: 44,
                    minHeight: 44,
                  ),
                  child: Center(
                    widthFactor: 1,
                    child: Text(
                      '${section.lengthBars} bars',
                      style: TextStyle(
                        color: StudioPalette.of(context).textMuted,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 0.5,
                      ),
                    ),
                  ),
                ),
              ),
            if (!flow) const SizedBox(width: 10),
            // Always-visible repeat control: \u00d7N tiles the section into N verses.
            // Muted at \u00d71 so it stays discoverable; accented once repeated.
            if (flow)
              TextButton(
                key: Key('repeatPill_${section.id}'),
                style: disclosureStyle,
                child: Text('×${section.repeat}'),
                onPressed: () => _openStepper(
                  context,
                  title: 'Verses',
                  value: section.repeat,
                  min: 1,
                  onChanged: (v) => notifier.setSectionRepeat(section.id, v),
                ),
              )
            else
              GestureDetector(
                key: Key('repeatPill_${section.id}'),
                behavior: HitTestBehavior.opaque,
                onTap: () => _openStepper(
                  context,
                  title: 'Verses',
                  value: section.repeat,
                  min: 1,
                  onChanged: (v) => notifier.setSectionRepeat(section.id, v),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 14,
                  ),
                  child: Text(
                    '\u00d7${section.repeat}',
                    style: TextStyle(
                      color: section.repeat > 1
                          ? StudioPalette.of(context).sky
                          : StudioPalette.of(context).textMuted,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            if (flow && size.width < 360)
              IconButton(
                key: Key('sectionMixer_${section.id}'),
                tooltip: 'Mixer',
                icon: const Icon(Icons.tune, size: 19),
                onPressed: () => showSongwriterMixerSheet(
                  context,
                  sectionId: section.id,
                  title: 'Mixer — ${section.label ?? 'Section'}',
                ),
              )
            else
              TextButton.icon(
                key: Key('sectionMixer_${section.id}'),
                style: flow ? disclosureStyle : null,
                icon: flow
                    ? null
                    : Icon(
                        Icons.tune,
                        size: 18,
                        color: StudioPalette.of(context).textPrimary,
                      ),
                label: const Text('Mixer'),
                onPressed: () => showSongwriterMixerSheet(
                  context,
                  sectionId: section.id,
                  title: 'Mixer — ${section.label ?? 'Section'}',
                ),
              ),
            PopupMenuButton<String>(
              key: Key('sheetSectionMenu_${section.id}'),
              icon: Icon(
                flow ? Icons.more_horiz : Icons.more_vert,
                color: StudioPalette.of(context).textPrimary,
              ),
              onSelected: (value) async {
                if (value == 'renameSection') {
                  _editName(context, notifier);
                }
                if (value == 'removeSection') {
                  _removeSection(context, ref, notifier);
                }
                if (value == 'moveBars') {
                  await showMoveBarsToNewSectionDialog(
                    context,
                    ref,
                    sectionId: section.id,
                  );
                }
                if (value == 'reorderLanes') {
                  if (!context.mounted) return;
                  await showReorderLanesDialog(
                    context,
                    ref,
                    sectionId: section.id,
                  );
                }
                if (value == 'moveLane') {
                  if (!context.mounted) return;
                  await showMoveLaneToSectionDialog(
                    context,
                    ref,
                    sectionId: section.id,
                  );
                }
                if (value == 'mergeNext') {
                  if (!context.mounted) return;
                  await showMergeSectionWithNextDialog(
                    context,
                    ref,
                    sectionId: section.id,
                  );
                }
                if (value == 'addHarmonyLane') {
                  if (!context.mounted) return;
                  await _addHarmonyLane(context, ref, section.id);
                }
                if (value == 'addDrumLane' ||
                    value == 'addAudioLane' ||
                    value == 'addMelodyLane' ||
                    value == 'addGuitarStrumLane') {
                  _addPatternLane(ref, section, value);
                }
              },
              tooltip: 'Section actions',
              itemBuilder: (_) => [
                if (flow)
                  PopupMenuItem(
                    key: Key('removeSection_${section.id}'),
                    value: 'removeSection',
                    child: const ListTile(
                      leading: Icon(Icons.close_rounded),
                      title: Text('Remove section'),
                      dense: true,
                    ),
                  ),
                if (section.lengthBars >= 2)
                  PopupMenuItem(
                    key: Key('moveBarsToNewSection_${section.id}'),
                    value: 'moveBars',
                    child: const ListTile(
                      leading: Icon(Icons.call_split),
                      title: Text('Move bars to new section…'),
                      dense: true,
                    ),
                  ),
                if (_sectionHasReorderableLanes(section))
                  PopupMenuItem(
                    key: Key('reorderLanes_${section.id}'),
                    value: 'reorderLanes',
                    child: const ListTile(
                      leading: Icon(Icons.swap_vert),
                      title: Text('Reorder lanes…'),
                      dense: true,
                    ),
                  ),
                if (ref.read(songwriterProvider).sections.length > 1) ...[
                  PopupMenuItem(
                    key: Key('moveLaneToSection_${section.id}'),
                    value: 'moveLane',
                    child: const ListTile(
                      leading: Icon(Icons.drive_file_move_outline),
                      title: Text('Move lane to section…'),
                      dense: true,
                    ),
                  ),
                  if (ref
                              .read(songwriterProvider)
                              .sections
                              .indexWhere((s) => s.id == section.id) +
                          1 <
                      ref.read(songwriterProvider).sections.length)
                    PopupMenuItem(
                      key: Key('mergeSectionWithNext_${section.id}'),
                      value: 'mergeNext',
                      child: const ListTile(
                        leading: Icon(Icons.merge_type),
                        title: Text('Merge with next section…'),
                        dense: true,
                      ),
                    ),
                ],
                if (flow)
                  const PopupMenuItem(
                    value: 'renameSection',
                    child: ListTile(
                      leading: Icon(Icons.edit_outlined),
                      title: Text('Rename section'),
                    ),
                  ),
                const PopupMenuItem(
                  key: Key('addHarmonyLaneSheetAction'),
                  value: 'addHarmonyLane',
                  child: ListTile(
                    leading: Icon(Icons.piano),
                    title: Text('Add harmony lane'),
                    dense: true,
                  ),
                ),
                ..._laneChoices(includeStrum: canAddGuitarStrumLane),
              ],
            ),
            if (!flow) const SizedBox(width: 4),
            if (!flow)
              IconButton(
                key: Key('removeSection_${section.id}'),
                onPressed: () => _removeSection(context, ref, notifier),
                icon: Icon(
                  Icons.close_rounded,
                  size: 18,
                  color: StudioPalette.of(context).textMuted,
                ),
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                splashRadius: 16,
              ),
          ],
        ),
        if (!flow) ...[
          const SizedBox(height: 6),
          Container(height: 1, color: StudioPalette.of(context).glassBorder),
        ],
      ],
    );
  }

  void _removeSection(
    BuildContext context,
    WidgetRef ref,
    SongwriterNotifier notifier,
  ) {
    if (!ref.read(songwriterProvider).sections.any((s) => s.id == section.id)) {
      return;
    }
    HapticFeedback.mediumImpact();
    notifier.removeSection(section.id);
    final revision = notifier.historyRevision;
    showUndoSnack(
      context,
      'Section deleted',
      historyRevision: notifier.historyRevisionListenable,
      expectedRevision: revision,
      onUndo: () => notifier.undo(ifRevision: revision),
    );
  }

  void _editName(BuildContext context, SongwriterNotifier notifier) {
    final controller = TextEditingController(text: section.label ?? '');
    showStudioDialog<void>(
      context: context,
      builder: (context) => MuzicianDialog(
        title: 'Section name',
        content: TextField(
          key: Key('sectionLabel_${section.id}'),
          controller: controller,
          autofocus: true,
          style: TextStyle(color: StudioPalette.of(context).textPrimary),
          decoration: const InputDecoration(hintText: 'Verse, Chorus\u2026'),
        ),
        actions: [
          MuzicianDialogButton(
            'Cancel',
            onPressed: () => Navigator.pop(context),
          ),
          MuzicianDialogButton(
            'Save',
            emphasis: MuzicianDialogEmphasis.primary,
            onPressed: () {
              notifier.renameSection(
                section.id,
                controller.text.isEmpty ? null : controller.text,
              );
              Navigator.pop(context);
            },
          ),
        ],
      ),
    );
  }
}

/// One row in the unified bar action sheet. [onTap] runs after the sheet has
/// closed.
class BarAction {
  const BarAction({
    required this.label,
    required this.icon,
    required this.onTap,
    this.key,
    this.destructive = false,
    this.semanticsLabel,
  });
  final String label;
  final IconData icon;
  final VoidCallback onTap;
  final Key? key;
  final bool destructive;

  /// What a screen reader says instead of [label], when the label alone
  /// leaves out what the action applies to.
  final String? semanticsLabel;
}

/// One chord of a split bar in the bar action sheet: its name, where it
/// starts and how long it lasts, and the instruments it opens in ([links],
/// labelled with the instrument name).
class BarChordLinks {
  const BarChordLinks({
    required this.label,
    required this.detail,
    this.numeral,
    required this.links,
  });
  final String label;
  final String detail;
  final String? numeral;
  final List<BarAction> links;
}

/// Single, non-destructive entrypoint for a bar: a bottom sheet listing
/// [actions]. Tapping a row closes the sheet, then invokes its callback. A
/// split bar's [chords] sit under the frequent actions, one row per chord.
Future<void> showBarActionSheet({
  required BuildContext context,
  required String title,
  required List<BarAction> actions,
  List<BarChordLinks> chords = const [],
}) {
  return showWidgetSheet(
    context: context,
    title: title,
    child: Builder(
      builder: (context) {
        final palette = StudioPalette.of(context);
        final common = palette.isStudio
            ? actions
                  .where(
                    (a) => const [
                      'barActionPlayFromHere',
                      'barActionPreviewChord',
                      'barActionChangeChord',
                      'barActionSplitBar',
                      'barActionLyrics',
                      'barActionAddChord',
                    ].any((key) => a.key == Key(key)),
                  )
                  .toList()
            : <BarAction>[];
        void run(BarAction action) {
          Navigator.of(context).pop();
          action.onTap();
        }

        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (common.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    for (final action in common)
                      OutlinedButton.icon(
                        key: action.key,
                        onPressed: () => run(action),
                        icon: Icon(action.icon, size: 18),
                        label: Text(action.label),
                      ),
                  ],
                ),
              ),
            if (chords.isNotEmpty)
              _BarChordLinksGroup(chords: chords, onRun: run),
            for (final action in actions.where(
              (action) => !common.contains(action),
            ))
              ListTile(
                key: action.key,
                leading: Icon(
                  action.icon,
                  color: action.destructive ? palette.red : palette.textPrimary,
                ),
                title: Text(
                  action.label,
                  style: TextStyle(
                    color: action.destructive
                        ? palette.red
                        : palette.textPrimary,
                  ),
                ),
                onTap: () => run(action),
              ),
          ],
        );
      },
    ),
  );
}

/// The beat groupings a bar can be split into, each drawn as a small bar of
/// parts as wide as they last, the one in use marked.
class _SplitPatternPicker extends StatelessWidget {
  const _SplitPatternPicker({
    required this.patterns,
    required this.current,
    required this.explanation,
    required this.onPick,
  });

  final List<List<int>> patterns;
  final List<int>? current;
  final String explanation;
  final ValueChanged<List<int>> onPick;

  bool _isCurrent(List<int> beats) =>
      current != null &&
      current!.length == beats.length &&
      Iterable<int>.generate(beats.length)
          .every((i) => current![i] == beats[i]);

  @override
  Widget build(BuildContext context) {
    final palette = StudioPalette.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            explanation,
            style: TextStyle(color: palette.textSecondary, fontSize: 13),
          ),
          const SizedBox(height: 12),
          LayoutBuilder(
            builder: (context, constraints) {
              final columns = constraints.maxWidth >= 480 ? 3 : 2;
              final width =
                  (constraints.maxWidth - 8 * (columns - 1)) / columns;
              return Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final beats in patterns)
                    SizedBox(
                      width: width,
                      child: _SplitPatternTile(
                        beats: beats,
                        selected: _isCurrent(beats),
                        onTap: () => onPick(beats),
                      ),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _SplitPatternTile extends StatelessWidget {
  const _SplitPatternTile({
    required this.beats,
    required this.selected,
    required this.onTap,
  });

  final List<int> beats;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = StudioPalette.of(context);
    final label = beats.join(' + ');
    return Semantics(
      button: true,
      selected: selected,
      label:
          'Split into ${beats.map((b) => b == 1 ? '1 beat' : '$b beats').join(', ')}'
          '${selected ? ', current split' : ''}',
      excludeSemantics: true,
      child: Material(
        color: selected ? palette.sky.withValues(alpha: 0.12) : palette.surface,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          key: Key('splitPattern_${beats.join('-')}'),
          onTap: onTap,
          borderRadius: BorderRadius.circular(8),
          child: Container(
            constraints: const BoxConstraints(minHeight: 64),
            padding: const EdgeInsets.fromLTRB(10, 10, 10, 8),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: selected ? palette.sky : palette.glassBorder,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  height: 18,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (var i = 0; i < beats.length; i++) ...[
                        if (i > 0) const SizedBox(width: 4),
                        Expanded(
                          flex: beats[i],
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: selected
                                  ? palette.sky.withValues(alpha: 0.55)
                                  : palette.glassBorder,
                              borderRadius: BorderRadius.circular(4),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        label,
                        style: TextStyle(
                          color: selected ? palette.sky : palette.textPrimary,
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                    if (selected)
                      Text(
                        'Current',
                        style: TextStyle(
                          color: palette.sky,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The chords of a split bar in the bar action sheet, each with a button per
/// instrument it opens in.
class _BarChordLinksGroup extends StatelessWidget {
  const _BarChordLinksGroup({required this.chords, required this.onRun});

  final List<BarChordLinks> chords;
  final ValueChanged<BarAction> onRun;

  @override
  Widget build(BuildContext context) {
    final palette = StudioPalette.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Chords in this bar',
            style: TextStyle(
              color: palette.textMuted,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 4),
          for (var i = 0; i < chords.length; i++)
            Container(
              padding: const EdgeInsets.symmetric(vertical: 6),
              decoration: BoxDecoration(
                border: i == 0
                    ? null
                    : Border(top: BorderSide(color: palette.glassBorder)),
              ),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final info = _info(palette, chords[i]);
                  final buttons = [
                    for (final link in chords[i].links)
                      Semantics(
                        label:
                            link.semanticsLabel ??
                            'Open ${chords[i].label} in ${link.label}',
                        excludeSemantics: true,
                        button: true,
                        child: OutlinedButton.icon(
                          key: link.key,
                          onPressed: () => onRun(link),
                          icon: Icon(link.icon, size: 16),
                          label: Text(link.label),
                        ),
                      ),
                  ];
                  // About 110px a button: three of them go under the name on
                  // a phone instead of pushing it off the sheet.
                  final beside =
                      constraints.maxWidth - buttons.length * 116 >= 120;
                  if (beside) {
                    return Row(
                      children: [
                        Expanded(child: info),
                        for (final button in buttons)
                          Padding(
                            padding: const EdgeInsets.only(left: 6),
                            child: button,
                          ),
                      ],
                    );
                  }
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      info,
                      const SizedBox(height: 6),
                      Wrap(spacing: 6, runSpacing: 6, children: buttons),
                    ],
                  );
                },
              ),
            ),
        ],
      ),
    );
  }

  Widget _info(StudioPalette palette, BarChordLinks chord) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        chord.label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: palette.textPrimary,
          fontSize: 15,
          fontWeight: FontWeight.w700,
        ),
      ),
      Text.rich(
        TextSpan(
          children: [
            TextSpan(text: chord.detail),
            if ((chord.numeral ?? '').isNotEmpty)
              TextSpan(
                text: '  ${chord.numeral}',
                style: TextStyle(
                  color: palette.violet,
                  fontWeight: FontWeight.w600,
                ),
              ),
          ],
        ),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: palette.textSecondary,
          fontSize: 12,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    ],
  );
}

/// Source and playback controls above each harmony lane's bar grid.
/// Secondary lanes also get a delete action.
class _HarmonyLaneHeader extends ConsumerWidget {
  const _HarmonyLaneHeader({
    required this.section,
    required this.lane,
    required this.laneIndex,
  });
  final SongSection section;
  final SongLane lane;
  final int laneIndex;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final label = lane.label ?? harmonyLaneFallbackLabel(laneIndex);
    final instrument = lane.id.isEmpty
        ? ref
              .read(songwriterProvider.notifier)
              .projectDefaultHarmonyInstrumentForSelectedProject
        : lane.harmonyInstrument;
    final instrumentLabel = switch (instrument) {
      HarmonyLaneInstrument.fretboard => 'Fretboard',
      HarmonyLaneInstrument.piano => 'Piano',
      null => 'Instrument needed',
    };
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 2),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final compact = constraints.maxWidth < 280;
          return Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 6,
            children: [
              if (!compact) ...[
                Icon(
                  switch (instrument) {
                    HarmonyLaneInstrument.piano => Icons.piano,
                    HarmonyLaneInstrument.fretboard => Icons.music_note,
                    null => Icons.help_outline,
                  },
                  size: 12,
                  color: StudioPalette.of(context).textMuted,
                ),
                const SizedBox(width: 5),
              ],
              GestureDetector(
                key: Key('renameHarmonyLane_${lane.id}'),
                behavior: HitTestBehavior.opaque,
                onTap: lane.id.isEmpty
                    ? null
                    : () => showLaneRenameDialog(
                        context,
                        ref,
                        sectionId: section.id,
                        lane: lane,
                      ),
                child: Text(
                  label,
                  style: TextStyle(
                    color: StudioPalette.of(context).textMuted,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.6,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Semantics(
                key: Key('harmonyLaneInstrument_${lane.id}'),
                label: '$instrumentLabel Harmony instrument',
                child: Text(
                  instrumentLabel,
                  style: TextStyle(
                    color: StudioPalette.of(context).textSecondary,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (instrument == HarmonyLaneInstrument.fretboard)
                _HarmonyGuitarSound(laneId: lane.id),
              if (lane.id.isNotEmpty &&
                  ref
                      .read(songwriterProvider.notifier)
                      .canChangeHarmonyLaneInstrument(
                        sectionId: section.id,
                        laneId: lane.id,
                      ))
                IconButton(
                  key: Key('changeHarmonyLaneInstrument_${lane.id}'),
                  tooltip: 'Change Harmony instrument',
                  visualDensity: VisualDensity.compact,
                  iconSize: 15,
                  icon: Icon(
                    Icons.swap_horiz,
                    color: StudioPalette.of(context).textMuted,
                  ),
                  onPressed: () async {
                    final instrument = await _promptHarmonyLaneInstrument(
                      context,
                    );
                    if (instrument == null || !context.mounted) return;
                    final changed = ref
                        .read(songwriterProvider.notifier)
                        .setHarmonyLaneInstrument(
                          sectionId: section.id,
                          laneId: lane.id,
                          instrument: instrument,
                        );
                    if (!changed) {
                      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                        const SnackBar(
                          content: Text(
                            'This lane or one of its linked voicings changed.',
                          ),
                        ),
                      );
                    }
                  },
                ),
              if (lane.id.isNotEmpty)
                IconButton(
                  key: Key('duplicateHarmonyLane_${lane.id}'),
                  tooltip: 'Duplicate Harmony lane',
                  visualDensity: VisualDensity.compact,
                  iconSize: 15,
                  icon: Icon(
                    Icons.copy_all_outlined,
                    color: StudioPalette.of(context).textMuted,
                  ),
                  onPressed: () => ref
                      .read(songwriterProvider.notifier)
                      .duplicateHarmonyLane(
                        sectionId: section.id,
                        laneId: lane.id,
                      ),
                ),
              if (lane.id.isNotEmpty && laneIndex > 0)
                IconButton(
                  key: Key('deleteHarmonyLane_${lane.id}'),
                  tooltip: 'Delete Harmony lane',
                  visualDensity: VisualDensity.compact,
                  iconSize: 15,
                  icon: Icon(
                    Icons.delete_outline,
                    color: StudioPalette.of(context).textMuted,
                  ),
                  onPressed: () => _confirmDelete(context, ref, label),
                ),
            ],
          );
        },
      ),
    );
  }

  void _confirmDelete(BuildContext context, WidgetRef ref, String label) {
    showStudioDialog<void>(
      context: context,
      builder: (context) => MuzicianDialog(
        title: 'Delete $label?',
        content: Text(
          'The chords in this lane and any Save / Voicing lanes anchored to it are removed.',
          key: Key('deleteHarmonyLaneImpact'),
          style: TextStyle(color: StudioPalette.of(context).textSecondary),
        ),
        actions: [
          MuzicianDialogButton(
            'Cancel',
            onPressed: () => Navigator.of(context).pop(),
          ),
          MuzicianDialogButton(
            'Delete',
            key: const Key('confirmDeleteHarmonyLane'),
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
}

class _HarmonyGuitarSound extends ConsumerWidget {
  const _HarmonyGuitarSound({required this.laneId});
  final String laneId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tone = ref.watch(settingsProvider.select((s) => s.guitarTone));
    final palette = StudioPalette.of(context);
    final label = tone == GuitarTone.clean ? 'Clean' : 'Distorted';
    return PopupMenuButton<GuitarTone>(
      key: Key('harmonyGuitarSound_$laneId'),
      tooltip: 'Guitar sound, shared with Fretboard and Writer',
      initialValue: tone,
      onSelected: (value) =>
          ref.read(settingsProvider.notifier).setGuitarTone(value),
      itemBuilder: (_) => [
        for (final value in GuitarTone.values)
          CheckedPopupMenuItem(
            value: value,
            checked: value == tone,
            child: Text(value == GuitarTone.clean ? 'Clean' : 'Distorted'),
          ),
      ],
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44, minWidth: 44),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  'Sound: $label',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: palette.textSecondary, fontSize: 12),
                ),
              ),
              Icon(
                Icons.keyboard_arrow_down_rounded,
                color: palette.textMuted,
                size: 16,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

List<PopupMenuItem<String>> _laneChoices({required bool includeStrum}) => [
  for (final (value, icon, label) in [
    ('addDrumLane', Icons.graphic_eq, 'Add drum lane'),
    ('addAudioLane', Icons.mic, 'Add audio lane'),
    ('addMelodyLane', Icons.music_note, 'Add melody lane'),
    if (includeStrum)
      (
        'addGuitarStrumLane',
        Icons.music_note_outlined,
        'Add guitar strum lane',
      ),
  ])
    PopupMenuItem(
      key: Key('${value}SheetAction'),
      value: value,
      child: ListTile(leading: Icon(icon), title: Text(label), dense: true),
    ),
];

void _addPatternLane(WidgetRef ref, SongSection section, String value) {
  final notifier = ref.read(songwriterProvider.notifier);
  final (kind, label) = switch (value) {
    'addDrumLane' => (SongLaneKind.drum, 'Beat'),
    'addAudioLane' => (SongLaneKind.audio, 'Sample'),
    'addMelodyLane' => (SongLaneKind.melody, 'Melody'),
    'addGuitarStrumLane' => (SongLaneKind.guitarStrum, 'Guitar Strum'),
    _ => throw ArgumentError.value(value, 'value'),
  };
  notifier.runHistoryGroup(() {
    final id = notifier.addLane(
      sectionId: section.id,
      kind: kind,
      label: label,
    );
    if (id.isEmpty || kind == SongLaneKind.audio) return;
    final ticks = ref.read(songwriterProvider).config.measureTicks;
    if (kind == SongLaneKind.drum) {
      notifier.addDrumBlock(
        sectionId: section.id,
        laneId: id,
        patternId: notifier.addDrumPattern(name: 'Pattern'),
        startBar: 0,
        spanBars: section.lengthBars,
      );
    } else if (kind == SongLaneKind.melody) {
      notifier.addMelodyBlock(
        sectionId: section.id,
        laneId: id,
        patternId: notifier.addMelodyPattern(
          name: 'Melody',
          lengthTicks: ticks,
        ),
        startBar: 0,
        spanBars: 1,
      );
    } else {
      notifier.addGuitarStrumBlock(
        sectionId: section.id,
        laneId: id,
        patternId: notifier.addGuitarStrumPattern(
          name: 'Strum',
          lengthTicks: ticks,
        ),
        startBar: 0,
        spanBars: section.lengthBars,
      );
    }
  });
}

Future<void> _addHarmonyLane(
  BuildContext context,
  WidgetRef ref,
  String sectionId,
) async {
  final instrument = await _promptHarmonyLaneInstrument(context);
  if (instrument == null || !context.mounted) return;
  final section = ref
      .read(songwriterProvider)
      .sections
      .where((s) => s.id == sectionId)
      .firstOrNull;
  if (section == null) return;
  final count = section.lanes
      .where((l) => l.kind == SongLaneKind.harmony)
      .length;
  ref
      .read(songwriterProvider.notifier)
      .addLane(
        sectionId: sectionId,
        kind: SongLaneKind.harmony,
        harmonyInstrument: instrument,
        label: harmonyLaneFallbackLabel(count),
      );
}

Future<HarmonyLaneInstrument?> _promptHarmonyLaneInstrument(
  BuildContext context,
) => showStudioModalBottomSheet<HarmonyLaneInstrument>(
  context: context,
  isScrollControlled: true,
  builder: (context) => SafeArea(
    child: SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 28),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Choose a Harmony instrument',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          Text(
            'All chords in this lane will use the selected instrument.',
            style: TextStyle(
              color: StudioPalette.of(context).textMuted,
              fontSize: 12,
            ),
          ),
          const SizedBox(height: 8),
          for (final instrument in HarmonyLaneInstrument.values)
            ListTile(
              key: Key('harmonyInstrumentOption_${instrument.name}'),
              leading: Icon(
                instrument == HarmonyLaneInstrument.piano
                    ? Icons.piano
                    : Icons.music_note,
                color: StudioPalette.of(context).sky,
              ),
              title: Text(
                instrument == HarmonyLaneInstrument.piano
                    ? 'Piano'
                    : 'Fretboard',
              ),
              onTap: () => Navigator.of(context).pop(instrument),
            ),
          TextButton(
            key: const Key('harmonyInstrumentCancel'),
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
        ],
      ),
    ),
  ),
);

class _BarRow extends ConsumerWidget {
  const _BarRow({
    required this.section,
    this.onEditInstrumentSave,
    this.onShowInstrumentSave,
    required this.lane,
    required this.instanceIndex,
    required this.keyRoot,
    required this.keyScaleName,
    required this.onEnsureLane,
    this.isPrimary = true,
  });
  final SongSection section;
  final ValueChanged<SaveEntry>? onEditInstrumentSave;
  final ValueChanged<SaveEntry>? onShowInstrumentSave;
  final SongLane lane;
  final int instanceIndex;
  final int? keyRoot;
  final String? keyScaleName;
  final VoidCallback onEnsureLane;

  /// True for the section's first harmony lane. Lyric affordances and inline
  /// save badges render only on the primary lane; extra harmony lanes are
  /// pure chord layers.
  final bool isPrimary;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final notifier = ref.read(songwriterProvider.notifier);
    final saveState = ref.watch(saveSystemProvider);
    final spelling = ref.watch(
      settingsProvider.select((settings) => settings.noteSpelling),
    );
    final bars = section.lengthBars < 1 ? 1 : section.lengthBars;
    final activeBar = ref.watch(
      songwriterActivePositionProvider.select(
        (p) =>
            p != null &&
                p.sectionId == section.id &&
                p.instanceIndex == instanceIndex
            ? p.localBar
            : null,
      ),
    );
    final (beatTicks, measureTicks) = ref.watch(
      songwriterProvider.select(
        (p) => (p.config.ticksPerBeat, p.config.measureTicks),
      ),
    );
    bool isActiveCell(int startBar, int span) =>
        activeBar != null &&
        activeBar >= startBar &&
        activeBar < startBar + span;
    Key? activeKey(int startBar, int span) => isActiveCell(startBar, span)
        ? Key('activeBarCell_${section.id}_${instanceIndex}_$startBar')
        : null;
    final blockByStart = <int, SongBlock>{};
    final blockSpan = <int, SongBlock>{};
    for (final b in lane.blocks) {
      blockByStart[b.startBar] = b;
      for (var i = b.startBar; i < b.endBar; i++) {
        blockSpan[i] = b;
      }
    }
    // Save-lane blocks are surfaced inline on the bar grid: as a badge over the
    // chord that shares the bar, or as a standalone save cell on an empty bar.
    // Each save lane renders on its anchor harmony lane's row (legacy
    // anchor-less save lanes resolve to the primary lane).
    final saveBySpan = <int, SongBlock>{};
    for (final l in _anchoredSaveLanes()) {
      for (final b in l.blocks) {
        for (var i = b.startBar; i < b.endBar; i++) {
          saveBySpan[i] = b;
        }
      }
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final perRow = constraints.maxWidth >= 360 ? 4 : 4;
        final rows = <List<Widget>>[];
        for (var start = 0; start < bars; start += perRow) {
          final cells = <Widget>[];
          final end = (start + perRow).clamp(0, bars);
          var i = start;
          while (i < end) {
            final owner = blockSpan[i];
            if (owner != null && owner.startBar == i) {
              final span = owner.spanBars.clamp(1, end - i);
              final save = saveBySpan[i];
              cells.add(
                _BarCell(
                  key:
                      activeKey(i, span) ??
                      Key('writerHarmonyCell_${lane.id}_${instanceIndex}_$i'),
                  flex: span,
                  block: owner,
                  // A lone segment is what the bar plays: show it.
                  displayChordSymbol: owner.chordSegments.length == 1
                      ? SplitBarChords.segmentLabel(
                          owner.chordSegments.single,
                          spelling,
                        )
                      : displayChordSymbol(
                          owner.chordSymbol,
                          owner.chordRootPc,
                          owner.chordQuality,
                          spelling,
                        ),
                  blockName: writerSaveEntryForBlock(saveState, owner)?.name,
                  brokenReference:
                      owner.saveId != null &&
                      writerSaveEntryForBlock(saveState, owner) == null,
                  semanticsLabel: _barCellSemanticsLabel(
                    owner,
                    writerSaveEntryForBlock(saveState, owner)?.name,
                    i,
                    spelling,
                    beatTicks: beatTicks,
                  ),
                  onBrokenDelete: () => notifier.removeBlock(
                    sectionId: section.id,
                    laneId: lane.id,
                    blockId: owner.id,
                  ),
                  saveBlock: save,
                  saveName: save == null
                      ? null
                      : writerSaveEntryForBlock(saveState, save)?.name,
                  saveIcon: save == null
                      ? Icons.bookmark
                      : _saveIcon(ref, save),
                  instanceIndex: instanceIndex,
                  isActive: isActiveCell(i, span),
                  beatTicks: beatTicks,
                  measureTicks: measureTicks,
                  activeBarOffset: activeBar == null ? null : activeBar - i,
                  onTap: () => _onTapBlock(context, ref, owner),
                  onSaveTap: save == null
                      ? null
                      : () => _onTapSave(
                          context,
                          ref,
                          save,
                          onEditInstrumentSave: onEditInstrumentSave,
                        ),
                  onLongPress: () => _removeBlock(context, notifier, owner),
                ),
              );
              i += span;
            } else if (owner != null) {
              i++;
            } else if (saveBySpan[i] != null) {
              // Standalone save (placed on a bar with no chord). Render it as a
              // save cell spanning its bars; tap removes it (with undo).
              final save = saveBySpan[i]!;
              if (save.startBar == i) {
                final span = save.spanBars.clamp(1, end - i);
                cells.add(
                  _BarCell(
                    key: Key('saveCell_${save.id}_$instanceIndex'),
                    flex: span,
                    block: null,
                    saveBlock: save,
                    saveName:
                        writerSaveEntryForBlock(saveState, save)?.name ??
                        _saveName(ref, save),
                    brokenReference:
                        save.saveId != null &&
                        writerSaveEntryForBlock(saveState, save) == null,
                    semanticsLabel: _barCellSemanticsLabel(
                      save,
                      writerSaveEntryForBlock(saveState, save)?.name,
                      i,
                      spelling,
                    ),
                    onBrokenDelete: () => _removeSave(context, ref, save),
                    saveIcon: _saveIcon(ref, save),
                    saveRoman: _saveRoman(ref, save),
                    instanceIndex: instanceIndex,
                    isActive: isActiveCell(i, span),
                    onTap: () => _onTapSave(
                      context,
                      ref,
                      save,
                      onEditInstrumentSave: onEditInstrumentSave,
                    ),
                    onLongPress: () => _removeSave(context, ref, save),
                  ),
                );
                i += span;
              } else {
                i++; // covered by a spanning save that started earlier
              }
            } else {
              // Snapshot `i` — it is mutated by this while-loop, so a closure
              // capturing it directly would read its post-loop value (`end`),
              // landing every empty-cell tap on the start of the next row.
              final bar = i;
              cells.add(
                _BarCell(
                  key:
                      activeKey(bar, 1) ??
                      Key('writerHarmonyCell_${lane.id}_${instanceIndex}_$bar'),
                  flex: 1,
                  block: null,
                  instanceIndex: instanceIndex,
                  isActive: isActiveCell(bar, 1),
                  semanticsLabel: 'Empty bar ${bar + 1}',
                  onTap: () => _onTapEmpty(context, ref, bar),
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
            for (var r = 0; r < rows.length; r++)
              Padding(
                padding: EdgeInsets.only(bottom: r == rows.length - 1 ? 0 : 8),
                child: Stack(
                  children: [
                    SizedBox(
                      height: StudioPalette.of(context).isStudio
                          ? rows[r].whereType<_BarCell>().fold<double>(
                                  44,
                                  (height, cell) => cell._studioHeight > height
                                      ? cell._studioHeight
                                      : height,
                                ) *
                                MediaQuery.textScalerOf(context).scale(1)
                          : null,
                      child: Row(
                        crossAxisAlignment: StudioPalette.of(context).isStudio
                            ? CrossAxisAlignment.stretch
                            : CrossAxisAlignment.center,
                        children: rows[r],
                      ),
                    ),
                    Positioned.fill(
                      child: SongwriterRowPlayhead(
                        sectionId: section.id,
                        instanceIndex: instanceIndex,
                        rowStartBar: r * perRow,
                        barsInRow: (bars - r * perRow).clamp(1, perRow),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        );
      },
    );
  }

  /// Save lanes whose voicings belong to this row's harmony lane. Anchor-less
  /// save lanes follow the primary lane; stale explicit anchors stay in their
  /// own unresolved row instead of falling back to primary.
  List<SongLane> _anchoredSaveLanes() {
    final out = <SongLane>[];
    for (final l in section.lanes) {
      if (l.kind != SongLaneKind.save) continue;
      final anchor = saveAnchorLane(section, l);
      if (l.anchorLaneId != null && anchor == null) continue;
      final belongsHere = anchor == null ? isPrimary : anchor.id == lane.id;
      if (belongsHere) out.add(l);
    }
    return out;
  }

  void _playFromBar(WidgetRef ref, int bar) {
    final project = ref.read(songwriterProvider);
    final tick = sectionBarGlobalTick(
      project.sections,
      project.config,
      section.id,
      bar,
      instanceIndex: instanceIndex,
    );
    final pb = ref.read(songwriterPlaybackProvider.notifier);
    pb.stopPlayback();
    unawaited(pb.startPlayback(startTick: tick));
  }

  void _onTapEmpty(BuildContext context, WidgetRef ref, int bar) {
    showBarActionSheet(
      context: context,
      title: 'Bar ${bar + 1}',
      actions: [
        BarAction(
          key: const Key('barActionPlayFromHere'),
          label: 'Play from here',
          icon: Icons.play_arrow,
          onTap: () => _playFromBar(ref, bar),
        ),
        BarAction(
          key: const Key('barActionAddChord'),
          label: 'Add chord',
          icon: Icons.piano,
          onTap: () => _addAt(context, ref, bar),
        ),
        BarAction(
          key: const Key('barActionAddLibrary'),
          label: 'Add from library',
          icon: Icons.library_music,
          onTap: () => _pickFromLibrary(context, ref, bar),
        ),
        if (ref.read(songwriterProvider).config.beatsPerBar >= 2)
          BarAction(
            key: const Key('barActionSplitBar'),
            label: 'Split bar',
            icon: Icons.view_week_outlined,
            onTap: () => _splitEmptyBar(context, ref, bar),
          ),
      ],
    );
  }

  Future<void> _addAt(BuildContext context, WidgetRef ref, int bar) async {
    final block = await showHarmonyChordSheet(
      context,
      startBar: bar,
      spanBars: 1,
      keyRoot: keyRoot,
      keyScaleName: keyScaleName,
      instanceIndex: instanceIndex,
      currentLyric: '',
      showLyrics: isPrimary,
      onPickFromLibrary: () => _pickFromLibrary(context, ref, bar),
    );
    if (block == null) return;
    HapticFeedback.selectionClick();
    final notifier = ref.read(songwriterProvider.notifier);
    notifier.runHistoryGroup(() {
      if (block.isSilent && lane.id.isEmpty) onEnsureLane();
      final laneId = lane.id.isNotEmpty
          ? lane.id
          : ref
                .read(songwriterProvider)
                .sections
                .where((s) => s.id == section.id)
                .expand((s) => s.lanes)
                .where((l) => l.kind == SongLaneKind.harmony)
                .firstOrNull
                ?.id;
      if (block.isSilent) {
        if (laneId == null || laneId.isEmpty) return;
        notifier.addSilentBlock(
          sectionId: section.id,
          laneId: laneId,
          startBar: bar,
          spanBars: 1,
          verseCount: section.repeat.clamp(1, 16),
        );
        final newBlockId = ref
            .read(songwriterProvider)
            .sections
            .where((s) => s.id == section.id)
            .expand((s) => s.lanes)
            .where((l) => l.id == laneId)
            .expand((l) => l.blocks)
            .where((b) => b.startBar == bar)
            .lastOrNull
            ?.id;
        if (isPrimary && block.lyrics.isNotEmpty && newBlockId != null) {
          notifier.setBlockLyric(
            sectionId: section.id,
            laneId: laneId,
            blockId: newBlockId,
            verseIndex: instanceIndex,
            text: block.lyrics.first,
          );
        }
      } else {
        final result = notifier.addHarmonyChord(
          sectionId: section.id,
          laneId: lane.id.isEmpty ? null : lane.id,
          block: block,
          saveName: block.chordSymbol,
        );
        if (!result.success) {
          ScaffoldMessenger.maybeOf(context)?.showSnackBar(
            SnackBar(
              content: Text(
                result.errorMessage ?? 'Could not add this Harmony chord.',
              ),
            ),
          );
          return;
        }
        if (isPrimary && block.lyrics.isNotEmpty) {
          final placedLaneId = ref
              .read(songwriterProvider)
              .sections
              .where((candidate) => candidate.id == section.id)
              .expand((candidate) => candidate.lanes)
              .where((candidate) => candidate.kind == SongLaneKind.harmony)
              .firstWhere(
                (candidate) => candidate.blocks.any(
                  (candidateBlock) => candidateBlock.id == result.blockId,
                ),
              )
              .id;
          notifier.setBlockLyric(
            sectionId: section.id,
            laneId: placedLaneId,
            blockId: result.blockId!,
            verseIndex: instanceIndex,
            text: block.lyrics.first,
          );
        }
      }
    });
  }

  /// Tap on a placed block → unified, non-destructive action sheet.
  void _onTapBlock(BuildContext context, WidgetRef ref, SongBlock block) {
    final notifier = ref.read(songwriterProvider.notifier);
    final entry = writerSaveEntryForBlock(ref.read(saveSystemProvider), block);
    final isHarmony = !block.isSilent && hasHarmonyBlockContent(block);
    final isRecognizedChord =
        isHarmony && block.chordRootPc != null && block.chordQuality != null;
    final harmonySave = entry?.snapshot;
    final save = _anchoredSaveLanes()
        .expand((l) => l.blocks)
        .where((b) => b.startBar < block.endBar && block.startBar < b.endBar)
        .firstOrNull;
    final config = ref.read(songwriterProvider).config;
    final spelling = ref.read(settingsProvider).noteSpelling;
    final isSplit = block.chordSegments.length > 1;
    final canSplit = notifier.canSplitHarmonyBlock(block);
    final chordLinks = [
      if (isSplit)
        for (final segment in [
          ...block.chordSegments,
        ]..sort((a, b) => a.startTick.compareTo(b.startTick)))
          BarChordLinks(
            label: SplitBarChords.segmentLabel(segment, spelling),
            detail: _segmentDetail(block, segment, config),
            numeral: segment.romanNumeral,
            links: [
              BarAction(
                key: Key('barActionChangeSegment_${segment.id}'),
                label: 'Change',
                semanticsLabel:
                    'Change ${SplitBarChords.segmentLabel(segment, spelling)}',
                icon: Icons.edit,
                onTap: () => _editSegment(context, ref, block, segment),
              ),
              if (onShowInstrumentSave != null)
                for (final (:instrument, :entry) in librarySavesForSegment(
                  ref.read(saveSystemProvider),
                  segment,
                ))
                  BarAction(
                    key: Key(
                      'barActionShowSegment_${segment.id}_${instrument.name}',
                    ),
                    label: instrument == HarmonyLaneInstrument.piano
                        ? 'Piano'
                        : 'Fretboard',
                    icon: instrument == HarmonyLaneInstrument.piano
                        ? Icons.piano
                        : Icons.music_note,
                    onTap: () => onShowInstrumentSave!(entry),
                  ),
            ],
          ),
    ];

    showBarActionSheet(
      context: context,
      chords: chordLinks,
      title: isSplit
          ? 'Bar ${block.startBar + 1}'
          : isHarmony
          ? displayChordSymbol(
                  block.chordSymbol,
                  block.chordRootPc,
                  block.chordQuality,
                  spelling,
                ) ??
                'Harmony'
          : 'Bar',
      actions: [
        BarAction(
          key: const Key('barActionPlayFromHere'),
          label: 'Play from here',
          icon: Icons.play_arrow,
          onTap: () => _playFromBar(ref, block.startBar),
        ),
        if (isHarmony || (!block.isSilent && block.chordSegments.isNotEmpty))
          BarAction(
            key: const Key('barActionPreviewChord'),
            label:
                _previewInstrument(ref, harmonySave) ==
                    HarmonyLaneInstrument.piano
                ? 'Preview on Piano'
                : 'Preview on Fretboard',
            icon: Icons.visibility_outlined,
            onTap: () => _previewChord(context, ref, block),
          ),
        // Whole-bar chord actions would drop a split silently: a split bar
        // changes its chords one by one and merges back explicitly.
        if (isHarmony && !isSplit)
          BarAction(
            key: const Key('barActionChangeChord'),
            label: 'Change chord',
            icon: Icons.edit,
            onTap: () => _editBlock(context, ref, block),
          ),
        if (canSplit)
          BarAction(
            key: const Key('barActionSplitBar'),
            label: isSplit ? 'Change split' : 'Split bar',
            icon: Icons.view_week_outlined,
            onTap: () => _splitBar(context, ref, block),
          ),
        if (isRecognizedChord && !isSplit)
          BarAction(
            key: const Key('barActionVoicings'),
            label: 'Voicings & library',
            icon: Icons.library_music,
            onTap: () => _openHarmonyTools(context, ref, block),
          ),
        if (isHarmony && !isSplit)
          BarAction(
            key: const Key('barActionReplaceChord'),
            label: 'Replace chord',
            icon: Icons.swap_horiz,
            onTap: () => _replaceChord(context, ref, block),
          ),
        if (isSplit)
          BarAction(
            key: const Key('barActionMergeBar'),
            label: 'Merge bar',
            icon: Icons.merge_type,
            onTap: () => _mergeBar(context, ref, block),
          ),
        if (harmonySave is HarmonyChordSnapshot &&
            onEditInstrumentSave != null &&
            !isSplit)
          BarAction(
            key: const Key('barActionEditInstrument'),
            label: harmonySave.harmonyInstrument == HarmonyLaneInstrument.piano
                ? 'Edit in Piano'
                : 'Edit in Fretboard',
            icon: Icons.open_in_new,
            onTap: () => onEditInstrumentSave!(entry!),
          ),
        if (isPrimary)
          BarAction(
            key: const Key('barActionLyrics'),
            label: 'Lyrics — Verse ${instanceIndex + 1}',
            icon: Icons.lyrics_outlined,
            onTap: () => _editVerseLyric(context, ref, block),
          ),
        if (entry != null) ...[
          BarAction(
            key: const Key('barActionRenameBlock'),
            label: 'Rename',
            icon: Icons.drive_file_rename_outline,
            onTap: () => renameWriterBlockSave(context, ref, entry),
          ),
          if (harmonySave is HarmonyChordSnapshot && !isSplit)
            BarAction(
              key: const Key('barActionCreateStandaloneSave'),
              label: 'Create standalone Save',
              icon: Icons.copy_all_outlined,
              onTap: () =>
                  createStandaloneHarmonySaveFromBlock(context, ref, entry),
            )
          else if (lane.kind != SongLaneKind.harmony)
            BarAction(
              key: const Key('barActionMakeBlockUnique'),
              label: 'Make Unique',
              icon: Icons.copy_all_outlined,
              onTap: () => makeWriterBlockUnique(
                context,
                ref,
                section: section,
                lane: lane,
                block: block,
                entry: entry,
              ),
            ),
        ],
        if (block.saveId != null && entry == null)
          BarAction(
            key: const Key('barActionBrokenReference'),
            label: 'Broken save reference',
            icon: Icons.link_off,
            onTap: () => showBrokenReferenceSheet(
              context,
              onDelete: () => notifier.removeBlock(
                sectionId: section.id,
                laneId: lane.id,
                blockId: block.id,
              ),
            ),
          ),
        if (save != null)
          BarAction(
            key: const Key('barActionRemoveSave'),
            label: 'Remove save',
            icon: Icons.bookmark_remove,
            destructive: true,
            onTap: () => _removeSave(context, ref, save),
          ),
        BarAction(
          key: const Key('barActionRemove'),
          label: isSplit
              ? 'Remove bar'
              : isHarmony
              ? 'Remove chord'
              : 'Remove',
          icon: Icons.delete_outline,
          destructive: true,
          onTap: () => _removeBlock(context, notifier, block),
        ),
      ],
    );
  }

  /// The instrument a bar's chord preview draws on: the Harmony lane's, then
  /// the bar's own Harmony save's, then Fretboard.
  HarmonyLaneInstrument _previewInstrument(
    WidgetRef ref,
    InstrumentSnapshot? harmonySave,
  ) =>
      ref
          .read(songwriterProvider.notifier)
          .harmonyInstrumentForLane(sectionId: section.id, laneId: lane.id) ??
      (harmonySave is HarmonyChordSnapshot
          ? harmonySave.harmonyInstrument
          : HarmonyLaneInstrument.fretboard);

  /// Shows the bar's chords on its lane's instrument, read-only: one chord
  /// per sub-bar segment of an imported bar, else the bar's chord.
  void _previewChord(BuildContext context, WidgetRef ref, SongBlock block) {
    final saveState = ref.read(saveSystemProvider);
    final spelling = ref.read(settingsProvider).noteSpelling;
    final config = ref.read(songwriterProvider).config;
    final fretboard = ref.read(fretboardProvider);
    final instrument = _previewInstrument(
      ref,
      writerSaveEntryForBlock(saveState, block)?.snapshot,
    );
    final chords = block.chordSegments.isEmpty
        ? [
            previewChordForBlock(
              block: block,
              saveState: saveState,
              instrument: instrument,
              spelling: spelling,
              onEdit: onEditInstrumentSave,
            ),
          ]
        : [
            for (final segment in block.chordSegments)
              previewChordForSegment(
                block: block,
                segment: segment,
                saveState: saveState,
                instrument: instrument,
                spelling: spelling,
                config: config,
                onShow: onShowInstrumentSave,
              ),
          ];

    showChordPreview(
      context: context,
      instrument: instrument,
      chords: chords,
      spelling: spelling,
      tuning: fretboard.currentTuning,
      capo: fretboard.capo,
      numFrets: fretboard.numFrets,
    );
  }

  /// Opens the voicings / harmony / library sheet for a chord block (with an
  /// "Edit chord & lyrics" escape hatch).
  void _openHarmonyTools(BuildContext context, WidgetRef ref, SongBlock block) {
    final cfg = ref.read(songwriterProvider).config;
    final notifier = ref.read(songwriterProvider.notifier);
    final harmonyInstrument = notifier.harmonyInstrumentForLane(
      sectionId: section.id,
      laneId: lane.id,
    );
    final voicings = harmonyInstrument == HarmonyLaneInstrument.fretboard
        ? suggestVoicings(
            chordRootPc: block.chordRootPc!,
            quality: block.chordQuality!,
          )
        : const <VoicingSuggestion>[];
    final thirdAbove = suggestThirdAbove(
      chordRootPc: block.chordRootPc!,
      chordQuality: block.chordQuality!,
      chordTonePcs: _chordPcs(block),
      keyRootPc: cfg.keyRoot,
      keyScaleName: cfg.keyScaleName,
    );
    final compatibleThirdAbove =
        harmonyInstrument == HarmonyLaneInstrument.piano ? thirdAbove : null;
    final matches = matchLibrary(
      harmonyBlock: block,
      searchableSaves: notifier
          .searchableSavesForLibraryMatch()
          .where(
            (save) =>
                save.snapshot is! HarmonyChordSnapshot &&
                save.snapshot.instrument == harmonyInstrument?.name,
          )
          .toList(),
      keyRootPc: cfg.keyRoot,
      keyScaleName: cfg.keyScaleName,
    );

    showHarmonyBlockSheet(
      context,
      block: block,
      spelling: ref.read(settingsProvider).noteSpelling,
      voicings: voicings,
      thirdAbove: compatibleThirdAbove,
      chordMatches: matches.chordMatches,
      onAcceptVoicing: (v) => notifier.acceptVoicingSuggestion(
        sectionId: section.id,
        harmonyBlockId: block.id,
        suggestion: v,
      ),
      onAcceptThirdAbove: (s) => notifier.acceptThirdAboveSuggestion(
        sectionId: section.id,
        harmonyBlockId: block.id,
        suggestion: s,
      ),
      onAcceptLibrary: (saveId) => notifier.acceptLibraryMatch(
        sectionId: section.id,
        harmonyBlockId: block.id,
        saveId: saveId,
      ),
      onEditChord: () => _editBlock(context, ref, block),
      editChordLabel: isPrimary ? 'Edit chord & lyrics' : 'Edit chord',
    );
  }

  List<int> _chordPcs(SongBlock block) {
    final out = <int>[];
    for (final name in block.chordNotes) {
      final pc = noteToPC[name];
      if (pc != null && !out.contains(pc)) out.add(pc);
    }
    return out;
  }

  /// Opens the project save browser (piano / fretboard / piano-roll voicings)
  /// and drops the chosen save as a save-lane block at [bar] — no chord wheel.
  void _pickFromLibrary(BuildContext context, WidgetRef ref, int bar) {
    final selId = ref.read(saveSystemProvider).selectedProjectId;
    if (selId == null) {
      showGlassSnackbar(
        context,
        title: 'No project',
        message: 'Select a project to browse its library.',
        contentType: ContentType.warning,
      );
      return;
    }
    final harmonyInstrument = ref
        .read(songwriterProvider.notifier)
        .harmonyInstrumentForLane(
          sectionId: section.id,
          laneId: lane.id.isEmpty ? null : lane.id,
        );
    if (harmonyInstrument == null) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        const SnackBar(content: Text('Choose an instrument for this lane.')),
      );
      return;
    }
    _showCompatibleHarmonySaves(
      context: context,
      ref: ref,
      title: 'Harmony library',
      instrument: harmonyInstrument,
      onPick: (entry) {
        HapticFeedback.selectionClick();
        final inserted = ref
            .read(songwriterProvider.notifier)
            .insertWriterBlockFromSave(
              saveId: entry.id,
              sectionId: section.id,
              laneKind: SongLaneKind.harmony,
              laneId: lane.id.isEmpty ? null : lane.id,
              startBar: bar,
            );
        if (!inserted) {
          ScaffoldMessenger.maybeOf(context)?.showSnackBar(
            const SnackBar(content: Text('Could not add this Harmony save.')),
          );
        }
      },
    );
  }

  void _replaceChord(BuildContext context, WidgetRef ref, SongBlock block) {
    final instrument = ref
        .read(songwriterProvider.notifier)
        .harmonyInstrumentForLane(sectionId: section.id, laneId: lane.id);
    if (instrument == null) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        const SnackBar(content: Text('Choose an instrument for this lane.')),
      );
      return;
    }
    _showCompatibleHarmonySaves(
      context: context,
      ref: ref,
      title: 'Replace chord',
      instrument: instrument,
      onPick: (entry) {
        final replaced = ref
            .read(songwriterProvider.notifier)
            .replaceHarmonyBlockWithSave(
              sectionId: section.id,
              laneId: lane.id,
              blockId: block.id,
              saveId: entry.id,
            );
        if (!replaced) {
          ScaffoldMessenger.maybeOf(context)?.showSnackBar(
            const SnackBar(
              content: Text('Choose a Harmony save made for this instrument.'),
            ),
          );
        }
      },
    );
  }

  void _showCompatibleHarmonySaves({
    required BuildContext context,
    required WidgetRef ref,
    required String title,
    required HarmonyLaneInstrument instrument,
    required ValueChanged<SaveEntry> onPick,
  }) {
    final saveState = ref.read(saveSystemProvider);
    final projectId = saveState.selectedProjectId;
    if (projectId == null) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        const SnackBar(
          content: Text('Select a project to browse Harmony saves.'),
        ),
      );
      return;
    }
    final entries =
        saveState.saves
            .where(
              (entry) =>
                  entry.snapshot is HarmonyChordSnapshot &&
                  hasHarmonyContent(
                    (entry.snapshot as HarmonyChordSnapshot).writerBlock,
                  ) &&
                  isWriterEligibleHarmonySnapshot(
                    entry.snapshot as HarmonyChordSnapshot,
                  ) &&
                  (entry.snapshot as HarmonyChordSnapshot).harmonyInstrument ==
                      instrument &&
                  resolveSaveInProject(saveState, projectId, entry.id) != null,
            )
            .toList()
          ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    final spelling = ref.read(settingsProvider).noteSpelling;
    showWidgetSheet(
      context: context,
      title: title,
      child: Builder(
        builder: (context) => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (entries.isEmpty)
              Padding(
                padding: const EdgeInsets.all(20),
                child: Text(
                  'No ${instrument.name == 'piano' ? 'Piano' : 'Fretboard'} Harmony saves yet.',
                  style: TextStyle(
                    color: StudioPalette.of(context).textSecondary,
                  ),
                  textAlign: TextAlign.center,
                ),
              )
            else
              for (final entry in entries)
                ListTile(
                  key: Key('harmonyLibrarySave_${entry.id}'),
                  leading: Icon(
                    instrument == HarmonyLaneInstrument.piano
                        ? Icons.piano
                        : Icons.music_note,
                    color: StudioPalette.of(context).violet,
                  ),
                  title: Text(entry.name),
                  subtitle: Text(
                    displayChordSymbol(
                          (entry.snapshot as HarmonyChordSnapshot)
                              .writerBlock
                              .chordSymbol,
                          (entry.snapshot as HarmonyChordSnapshot)
                              .writerBlock
                              .chordRootPc,
                          (entry.snapshot as HarmonyChordSnapshot)
                              .writerBlock
                              .chordQuality,
                          spelling,
                        ) ??
                        'Harmony chord',
                  ),
                  onTap: () {
                    Navigator.of(context).pop();
                    onPick(entry);
                  },
                ),
          ],
        ),
      ),
    );
  }

  Future<void> _editBlock(
    BuildContext context,
    WidgetRef ref,
    SongBlock block,
  ) async {
    final currentLyric = instanceIndex < block.lyrics.length
        ? block.lyrics[instanceIndex]
        : '';
    final next = await showHarmonyChordSheet(
      context,
      startBar: block.startBar,
      spanBars: block.spanBars,
      keyRoot: keyRoot,
      keyScaleName: keyScaleName,
      existing: block,
      instanceIndex: instanceIndex,
      currentLyric: currentLyric,
      showLyrics: isPrimary,
    );
    if (next == null) return;
    HapticFeedback.selectionClick();
    final notifier = ref.read(songwriterProvider.notifier);
    final updated = notifier.updateHarmonyBlock(
      sectionId: section.id,
      laneId: lane.id,
      blockId: block.id,
      content: next,
      lyricVerseIndex: isPrimary ? instanceIndex : null,
    );
    if (!updated && context.mounted) {
      showGlassSnackbar(
        context,
        title: 'Chord not updated',
        message: notifier.lastHarmonyMutationError ?? 'Could not update this chord. Change the Fretboard tuning, capo, or fret range and try again.',
        contentType: ContentType.warning,
      );
    }
  }

  /// Offers the beat groupings of the time signature for [block] and splits
  /// every bar of it the same way (or regroups a block already split). A
  /// fresh split then asks for the chord of each part after the first.
  void _splitBar(BuildContext context, WidgetRef ref, SongBlock block) {
    final config = ref.read(songwriterProvider).config;
    final regroup = block.chordSegments.length > 1;
    final current = blockSplitPatternOf(
      block,
      beatTicks: config.ticksPerBeat,
      measureTicks: config.measureTicks,
    );
    final bars = block.spanBars > 1
        ? 'bars ${block.startBar + 1}–${block.endBar}'
        : 'bar ${block.startBar + 1}';
    showWidgetSheet(
      context: context,
      title: regroup ? 'Change split · $bars' : 'Split $bars',
      child: Builder(
        builder: (sheetContext) => _SplitPatternPicker(
          patterns: barSplitPatterns(config.beatsPerBar),
          current: current,
          explanation: [
            if (block.spanBars > 1)
              'Every bar of this chord is split the same way.',
            regroup
                ? 'Each new part keeps the chord that sounds where it starts.'
                : 'Each part starts as the bar\'s chord; then you choose the '
                      'others one by one. Close a chord sheet to keep the '
                      'rest as they are.',
          ].join(' '),
          onPick: (beats) async {
            Navigator.of(sheetContext).pop();
            final notifier = ref.read(songwriterProvider.notifier);
            final split = notifier.splitHarmonyBar(
              sectionId: section.id,
              laneId: lane.id,
              blockId: block.id,
              beats: beats,
            );
            if (!context.mounted) return;
            if (!split) {
              showGlassSnackbar(
                context,
                title: 'Bar not split',
                message:
                    notifier.lastHarmonyMutationError ??
                    'Could not split this bar.',
                contentType: ContentType.warning,
              );
              return;
            }
            HapticFeedback.selectionClick();
            final revision = notifier.historyRevision;
            showUndoSnack(
              context,
              regroup ? 'Split changed' : 'Bar split',
              historyRevision: notifier.historyRevisionListenable,
              expectedRevision: revision,
              onUndo: () => notifier.undo(ifRevision: revision),
            );
            if (!regroup) {
              await _promptParts(context, ref, lane.id, block.id, from: 1);
            }
          },
        ),
      ),
    );
  }

  /// Splits an empty bar: the grouping first, then the chord of each part,
  /// the first one required (closing its sheet leaves the bar empty).
  void _splitEmptyBar(BuildContext context, WidgetRef ref, int bar) {
    final config = ref.read(songwriterProvider).config;
    showWidgetSheet(
      context: context,
      title: 'Split bar ${bar + 1}',
      child: Builder(
        builder: (sheetContext) => _SplitPatternPicker(
          patterns: barSplitPatterns(config.beatsPerBar),
          current: null,
          explanation:
              'Next you choose the chord of each part, one by one. Close a '
              'chord sheet after the first to repeat the chord before it.',
          onPick: (beats) async {
            Navigator.of(sheetContext).pop();
            final first = await showHarmonyChordSheet(
              context,
              startBar: bar,
              spanBars: 1,
              keyRoot: keyRoot,
              keyScaleName: keyScaleName,
              showLyrics: false,
              title: _partTitle(bar, 0, beats),
            );
            if (first == null || first.isSilent || !context.mounted) return;
            final notifier = ref.read(songwriterProvider.notifier);
            String? laneId;
            String? blockId;
            notifier.runHistoryGroup(() {
              final added = notifier.addHarmonyChord(
                sectionId: section.id,
                laneId: lane.id.isEmpty ? null : lane.id,
                block: first.copyWith(startBar: bar, spanBars: 1),
              );
              if (!added.success) return;
              blockId = added.blockId;
              laneId = ref
                  .read(songwriterProvider)
                  .sections
                  .where((s) => s.id == section.id)
                  .expand((s) => s.lanes)
                  .where((l) => l.blocks.any((b) => b.id == added.blockId))
                  .firstOrNull
                  ?.id;
              if (laneId == null) return;
              notifier.splitHarmonyBar(
                sectionId: section.id,
                laneId: laneId!,
                blockId: blockId!,
                beats: beats,
              );
            });
            if (!context.mounted) return;
            if (blockId == null || laneId == null) {
              showGlassSnackbar(
                context,
                title: 'Chord not added',
                message:
                    notifier.lastHarmonyMutationError ??
                    'Could not add this chord.',
                contentType: ContentType.warning,
              );
              return;
            }
            HapticFeedback.selectionClick();
            await _promptParts(context, ref, laneId!, blockId!, from: 1);
          },
        ),
      ),
    );
  }

  /// `Bar 2 · beat 3 · part 2 of 3` for part [index] of a bar split into
  /// [beats].
  String _partTitle(int bar, int index, List<int> beats) {
    final startBeat = beats.take(index).fold<int>(0, (sum, b) => sum + b) + 1;
    return 'Bar ${bar + 1} · beat $startBeat · part ${index + 1} of '
        '${beats.length}';
  }

  /// Asks for the chord of each part of a split block, in order, from part
  /// [from]; closing a sheet keeps that part and the rest as they are.
  Future<void> _promptParts(
    BuildContext context,
    WidgetRef ref,
    String laneId,
    String blockId, {
    required int from,
  }) async {
    final notifier = ref.read(songwriterProvider.notifier);
    for (var index = from; ; index++) {
      if (!context.mounted) return;
      final project = ref.read(songwriterProvider);
      final block = project.sections
          .where((s) => s.id == section.id)
          .expand((s) => s.lanes)
          .where((l) => l.id == laneId)
          .expand((l) => l.blocks)
          .where((b) => b.id == blockId)
          .firstOrNull;
      if (block == null) return;
      final parts = [...block.chordSegments]
        ..sort((a, b) => a.startTick.compareTo(b.startTick));
      if (index >= parts.length) return;
      final part = parts[index];
      final config = project.config;
      final bar = block.startBar + part.startTick ~/ config.measureTicks;
      final next = await showHarmonyChordSheet(
        context,
        startBar: bar,
        spanBars: 1,
        keyRoot: keyRoot,
        keyScaleName: keyScaleName,
        existing: _segmentAsBlock(block, part),
        showLyrics: false,
        title:
            'Bar ${bar + 1} · beat ${barBeatLabel(part.startTick, beatTicks: config.ticksPerBeat, measureTicks: config.measureTicks)}'
            ' · part ${index + 1} of ${parts.length}',
      );
      if (next == null || !context.mounted) return;
      final updated = notifier.updateHarmonySegment(
        sectionId: section.id,
        laneId: laneId,
        blockId: blockId,
        segmentId: part.id,
        content: next,
      );
      if (!updated) {
        showGlassSnackbar(
          context,
          title: 'Chord not updated',
          message:
              notifier.lastHarmonyMutationError ??
              'Could not update this chord.',
          contentType: ContentType.warning,
        );
        return;
      }
    }
  }

  SongBlock _segmentAsBlock(SongBlock block, ChordSegment segment) => SongBlock(
    id: segment.id,
    startBar: block.startBar,
    spanBars: 1,
    chordSymbol: segment.chordSymbol,
    chordQuality: segment.chordQuality,
    chordRootPc: segment.chordRootPc,
    chordNotes: segment.chordNotes,
    romanNumeral: segment.romanNumeral,
  );

  /// Changes the chord of one part of a bar split in the Writer.
  Future<void> _editSegment(
    BuildContext context,
    WidgetRef ref,
    SongBlock block,
    ChordSegment segment,
  ) async {
    final next = await showHarmonyChordSheet(
      context,
      startBar: block.startBar,
      spanBars: 1,
      keyRoot: keyRoot,
      keyScaleName: keyScaleName,
      existing: _segmentAsBlock(block, segment),
      showLyrics: false,
      title: _segmentDetail(
        block,
        segment,
        ref.read(songwriterProvider).config,
      ),
    );
    if (next == null) return;
    final notifier = ref.read(songwriterProvider.notifier);
    final updated = notifier.updateHarmonySegment(
      sectionId: section.id,
      laneId: lane.id,
      blockId: block.id,
      segmentId: segment.id,
      content: next,
    );
    if (!context.mounted) return;
    if (!updated) {
      showGlassSnackbar(
        context,
        title: 'Chord not updated',
        message:
            notifier.lastHarmonyMutationError ?? 'Could not update this chord.',
        contentType: ContentType.warning,
      );
      return;
    }
    HapticFeedback.selectionClick();
  }

  /// Turns a bar split in the Writer back into one chord, with undo.
  void _mergeBar(BuildContext context, WidgetRef ref, SongBlock block) {
    final notifier = ref.read(songwriterProvider.notifier);
    final merged = notifier.mergeHarmonyBar(
      sectionId: section.id,
      laneId: lane.id,
      blockId: block.id,
    );
    if (!merged) {
      showGlassSnackbar(
        context,
        title: 'Bar not merged',
        message:
            notifier.lastHarmonyMutationError ?? 'Could not merge this bar.',
        contentType: ContentType.warning,
      );
      return;
    }
    final revision = notifier.historyRevision;
    showUndoSnack(
      context,
      'Bar merged',
      historyRevision: notifier.historyRevisionListenable,
      expectedRevision: revision,
      onUndo: () => notifier.undo(ifRevision: revision),
    );
  }

  /// Edits the per-verse lyric of [block]. [laneId] defaults to this row's
  /// harmony lane, but a save block lives in its own save lane, so callers pass
  /// that lane's id explicitly.
  void _editVerseLyric(
    BuildContext context,
    WidgetRef ref,
    SongBlock block, {
    String? laneId,
  }) {
    final targetLaneId = laneId ?? lane.id;
    final current = instanceIndex < block.lyrics.length
        ? block.lyrics[instanceIndex]
        : '';
    showStudioDialog<void>(
      context: context,
      builder: (context) => _VerseLyricDialog(
        verseNumber: instanceIndex + 1,
        initialText: current,
        onSave: (text) => ref
            .read(songwriterProvider.notifier)
            .setBlockLyric(
              sectionId: section.id,
              laneId: targetLaneId,
              blockId: block.id,
              verseIndex: instanceIndex,
              text: text,
            ),
      ),
    );
  }

  /// Resolves the save lane that owns [save], or empty id if none.
  String _saveLaneId(SongBlock save) => section.lanes
      .firstWhere(
        (l) =>
            l.kind == SongLaneKind.save && l.blocks.any((b) => b.id == save.id),
        orElse: () => const SongLane(id: '', kind: SongLaneKind.save, order: 0),
      )
      .id;

  void _removeBlock(
    BuildContext context,
    SongwriterNotifier notifier,
    SongBlock block,
  ) {
    HapticFeedback.lightImpact();
    notifier.removeBlock(
      sectionId: section.id,
      laneId: lane.id,
      blockId: block.id,
    );
    final revision = notifier.historyRevision;
    showUndoSnack(
      context,
      'Block removed',
      historyRevision: notifier.historyRevisionListenable,
      expectedRevision: revision,
      onUndo: () => notifier.undo(ifRevision: revision),
    );
  }

  /// Display name for a save block, resolved from the save system; falls back
  /// to 'Save' when the referenced entry is missing.
  String _saveName(WidgetRef ref, SongBlock save) {
    return writerSaveEntryForBlock(ref.read(saveSystemProvider), save)?.name ??
        'Save';
  }

  SongLane? _saveLane(SongBlock save) => section.lanes
      .where(
        (candidate) =>
            candidate.kind == SongLaneKind.save &&
            candidate.blocks.any((block) => block.id == save.id),
      )
      .firstOrNull;

  /// Instrument icon for a save block: piano for a piano save, guitar
  /// (music note) for a fretboard save. Falls back to a bookmark when the
  /// referenced save can't be resolved.
  IconData _saveIcon(WidgetRef ref, SongBlock save) {
    final saveState = ref.read(saveSystemProvider);
    final snapshot = resolveBlockSnapshot(
      save,
      saveState.saves,
      projectId: saveState.selectedProjectId,
      folders: saveState.folders,
    );
    if (snapshot == null) return Icons.bookmark;
    return saveInstrumentIcon(snapshot.instrument);
  }

  /// Roman numeral for a save block: resolves the save's snapshot to a chord
  /// (explicit pending chord or detected from its notes) and maps it to the
  /// project key. Null when no chord resolves or it is non-diatonic.
  String? _saveRoman(WidgetRef ref, SongBlock save) {
    final saveState = ref.read(saveSystemProvider);
    final snapshot = resolveBlockSnapshot(
      save,
      saveState.saves,
      projectId: saveState.selectedProjectId,
      folders: saveState.folders,
    );
    return saveBlockRomanNumeral(snapshot, keyRoot, keyScaleName);
  }

  void _onTapSave(
    BuildContext context,
    WidgetRef ref,
    SongBlock save, {
    ValueChanged<SaveEntry>? onEditInstrumentSave,
  }) {
    final entry = writerSaveEntryForBlock(ref.read(saveSystemProvider), save);
    final saveLane = _saveLane(save);
    // Replace-from-library is intentionally omitted for now: addLibraryBlockAt
    // rejects a placement that overlaps the existing save, so a "replace" would
    // silently no-op. It belongs with the upcoming forced-save flow. Tap stays
    // non-destructive (menu); removal is an explicit item or a long-press.
    showBarActionSheet(
      context: context,
      title: _saveName(ref, save),
      actions: [
        BarAction(
          key: const Key('barActionLyrics'),
          label: 'Lyrics — Verse ${instanceIndex + 1}',
          icon: Icons.lyrics_outlined,
          onTap: () =>
              _editVerseLyric(context, ref, save, laneId: _saveLaneId(save)),
        ),
        if (entry != null &&
            (entry.snapshot is FretboardSnapshot ||
                entry.snapshot is PianoSnapshot) &&
            onEditInstrumentSave != null)
          BarAction(
            key: const Key('barActionEditInstrument'),
            label: entry.snapshot is PianoSnapshot
                ? 'Edit in Piano'
                : 'Edit in Fretboard',
            icon: Icons.open_in_new,
            onTap: () => onEditInstrumentSave(entry),
          ),
        if (entry != null)
          BarAction(
            key: const Key('barActionRenameBlock'),
            label: 'Rename',
            icon: Icons.drive_file_rename_outline,
            onTap: () => renameWriterBlockSave(context, ref, entry),
          ),
        if (entry != null && saveLane != null)
          BarAction(
            key: const Key('barActionMakeBlockUnique'),
            label: 'Make Unique',
            icon: Icons.copy_all_outlined,
            onTap: () => makeWriterBlockUnique(
              context,
              ref,
              section: section,
              lane: saveLane,
              block: save,
              entry: entry,
            ),
          ),
        if (save.saveId != null && entry == null)
          BarAction(
            key: const Key('barActionBrokenReference'),
            label: 'Broken save reference',
            icon: Icons.link_off,
            onTap: () => showBrokenReferenceSheet(
              context,
              onDelete: () => _removeSave(context, ref, save),
            ),
          ),
        BarAction(
          key: const Key('barActionRemoveSave'),
          label: 'Remove save',
          icon: Icons.bookmark_remove,
          destructive: true,
          onTap: () => _removeSave(context, ref, save),
        ),
      ],
    );
  }

  /// Removes a save block (its badge on a chord, or a standalone save cell)
  /// from the save lane, with an undo affordance.
  void _removeSave(BuildContext context, WidgetRef ref, SongBlock save) {
    final notifier = ref.read(songwriterProvider.notifier);
    final saveLaneId = _saveLaneId(save);
    if (saveLaneId.isEmpty) return;
    HapticFeedback.lightImpact();
    notifier.removeBlock(
      sectionId: section.id,
      laneId: saveLaneId,
      blockId: save.id,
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
}

class _BarCell extends StatelessWidget {
  const _BarCell({
    super.key,
    required this.flex,
    required this.block,
    this.displayChordSymbol,
    required this.instanceIndex,
    required this.onTap,
    required this.semanticsLabel,
    this.blockName,
    this.brokenReference = false,
    this.onBrokenDelete,
    this.saveBlock,
    this.saveName,
    this.saveIcon = Icons.bookmark,
    this.saveRoman,
    this.onSaveTap,
    this.onLongPress,
    this.isActive = false,
    this.beatTicks = 4,
    this.measureTicks = 16,
    this.activeBarOffset,
  });
  final int flex;
  final SongBlock? block;
  final String? displayChordSymbol;
  final String? blockName;
  final bool brokenReference;
  final VoidCallback? onBrokenDelete;
  final SongBlock? saveBlock;
  final String? saveName;
  final IconData saveIcon;
  final String? saveRoman;
  final int instanceIndex;
  final VoidCallback onTap;
  final String semanticsLabel;
  final VoidCallback? onSaveTap;
  final VoidCallback? onLongPress;
  final bool isActive;

  /// Ticks per beat and per bar, for a split bar's beat strip.
  final int beatTicks;
  final int measureTicks;

  /// The playing bar within [block] while this cell is active, so a split bar
  /// can light the chord that sounds.
  final int? activeBarOffset;

  bool get _isSaveOnly => block == null && saveBlock != null;

  bool get _isSplit => (block?.chordSegments.length ?? 0) > 1;

  /// The numeral a single-chord cell shows: a lone segment's, as it is what
  /// the bar plays, else the block's.
  String? get _singleNumeral {
    final current = block;
    if (current == null) return null;
    return current.chordSegments.length == 1
        ? current.chordSegments.single.romanNumeral
        : current.romanNumeral;
  }

  /// A split bar lays its chords side by side in the usual height; when they
  /// stack on a narrow cell, chords beyond the third need a row each.
  int get _extraSegments {
    final count = block?.chordSegments.length ?? 0;
    return count > 3 ? count - 3 : 0;
  }

  /// Extra rows for a single chord's Roman numeral long enough to wrap onto a
  /// second line. A split bar keeps each numeral on one line.
  int get _wrappedNumeralRows {
    final current = block;
    if (current == null || _isSplit) return 0;
    return (_singleNumeral?.length ?? 0) > 14 ? 1 : 0;
  }

  double get _studioHeight {
    if (block == null && saveBlock == null) return 44;
    final content = block ?? saveBlock!;
    final hasLyrics =
        instanceIndex < content.lyrics.length &&
        content.lyrics[instanceIndex].isNotEmpty;
    final hasSaveName =
        block != null &&
        blockName != null &&
        blockName!.isNotEmpty &&
        blockName != block!.chordSymbol;
    return 64 +
        (hasLyrics ? 16 : 0) +
        (hasSaveName ? 14 : 0) +
        _extraSegments * 15 +
        _wrappedNumeralRows * 14;
  }

  double _cellHeight(BuildContext context) {
    final palette = StudioPalette.of(context);
    if (!palette.isStudio) {
      return 64 + _extraSegments * 15 + _wrappedNumeralRows * 14;
    }
    return _studioHeight * MediaQuery.textScalerOf(context).scale(1);
  }

  @override
  Widget build(BuildContext context) {
    return Expanded(
      flex: flex,
      child: Semantics(
        button: true,
        explicitChildNodes: true,
        label: semanticsLabel,
        hint: 'Open block actions',
        child: GestureDetector(
          onTap: onTap,
          onLongPress: onLongPress,
          behavior: HitTestBehavior.opaque,
          child: Container(
            height: _cellHeight(context),
            margin: const EdgeInsets.symmetric(horizontal: 2),
            decoration: StudioPalette.of(context).isStudio
                ? BoxDecoration(
                    color: isActive
                        ? StudioPalette.of(context).violet
                              .withValues(alpha: .20)
                        : StudioPalette.of(context).surface,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: isActive
                          ? StudioPalette.of(context).violet
                          : StudioPalette.of(context).glassBorder,
                      width: isActive ? 2 : 1,
                    ),
                  )
                : BoxDecoration(
                    color: isActive
                        ? StudioPalette.of(context).violet
                              .withValues(alpha: 0.34)
                        : (block != null
                              ? StudioPalette.of(context).violet
                                    .withValues(alpha: 0.18)
                              : _isSaveOnly
                              ? StudioPalette.of(context).sky
                                    .withValues(alpha: 0.14)
                              : Colors.transparent),
                    border: Border(
                      left: BorderSide(
                        color: isActive
                            ? StudioPalette.of(context).violet
                            : _isSaveOnly
                            ? StudioPalette.of(context).sky
                                  .withValues(alpha: 0.5)
                            : StudioPalette.of(context).textMuted
                                  .withValues(alpha: 0.4),
                        width: 1.5,
                      ),
                      right: BorderSide(
                        color: isActive
                            ? StudioPalette.of(context).violet
                            : _isSaveOnly
                            ? StudioPalette.of(context).sky
                                  .withValues(alpha: 0.5)
                            : StudioPalette.of(context).textMuted
                                  .withValues(alpha: 0.4),
                        width: 1.5,
                      ),
                    ),
                  ),
            child: Stack(
              children: [
                Positioned.fill(child: _content(context)),
                // Badge marking a save that shares the bar with a chord. Its own
                // tap target so it opens the save action menu directly, instead of
                // the chord's menu.
                if (block != null && saveBlock != null)
                  Positioned(
                    top: 2,
                    right: 2,
                    child: IconButton(
                      key: Key('saveBadge_${saveBlock!.id}_$instanceIndex'),
                      tooltip:
                          'Open actions for ${saveName ?? 'attached save'}',
                      constraints: const BoxConstraints.tightFor(
                        width: 44,
                        height: 44,
                      ),
                      padding: EdgeInsets.zero,
                      onPressed: onSaveTap,
                      icon: Icon(
                        saveIcon,
                        size: 16,
                        color: StudioPalette.of(context).sky,
                      ),
                    ),
                  ),
                if (brokenReference && block != null)
                  Positioned(
                    top: 2,
                    left: 2,
                    child: writerBrokenReferenceAction(
                      context,
                      block: block!,
                      onDelete: onBrokenDelete ?? onTap,
                    ),
                  ),
                if (brokenReference && block == null && saveBlock != null)
                  Positioned(
                    top: 2,
                    left: 2,
                    child: writerBrokenReferenceAction(
                      context,
                      block: saveBlock!,
                      onDelete: onBrokenDelete ?? onTap,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _content(BuildContext context) {
    if (_isSplit && !block!.isSilent) {
      final lyric = instanceIndex < block!.lyrics.length
          ? block!.lyrics[instanceIndex]
          : '';
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: SplitBarChords(
              block: block!,
              visibleBars: flex,
              beatTicks: beatTicks,
              measureTicks: measureTicks,
              instanceIndex: instanceIndex,
              activeBarOffset: isActive ? activeBarOffset : null,
            ),
          ),
          if (lyric.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 0, 4, 5),
              child: Text(
                lyric,
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: StudioPalette.of(context).textSecondary,
                  fontSize: 12,
                  height: 1.25,
                ),
              ),
            ),
        ],
      );
    }
    if (_isSaveOnly) {
      return Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Icon(saveIcon, size: 16, color: StudioPalette.of(context).sky),
          const SizedBox(height: 2),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2),
            child: Text(
              saveName ?? 'Save',
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: StudioPalette.of(context).textPrimary,
                fontSize: StudioPalette.of(context).isStudio ? 12 : 11,
                fontWeight: FontWeight.w600,
                height: 1.1,
              ),
            ),
          ),
          if ((saveRoman ?? '').isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(
              saveRoman!,
              key: Key('saveRoman_${saveBlock!.id}_$instanceIndex'),
              style: TextStyle(
                color: StudioPalette.of(context).violet,
                fontSize: StudioPalette.of(context).isStudio ? 12 : 11,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.5,
              ),
            ),
          ],
          if (instanceIndex < saveBlock!.lyrics.length &&
              saveBlock!.lyrics[instanceIndex].isNotEmpty) ...[
            const SizedBox(height: 2),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: Text(
                saveBlock!.lyrics[instanceIndex],
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: StudioPalette.of(context).textSecondary,
                  fontSize: StudioPalette.of(context).isStudio ? 12 : 11,
                  height: 1.1,
                ),
              ),
            ),
          ],
        ],
      );
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        if (block == null)
          Padding(
            padding: EdgeInsets.only(top: 8),
            child: Text(
              StudioPalette.of(context).isStudio ? '+' : '\u00b7',
              style: TextStyle(
                color: StudioPalette.of(context).textMuted,
                fontSize: 18,
              ),
            ),
          )
        else if (block!.isSilent)
          Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                key: Key('silentCell_${block!.id}_$instanceIndex'),
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: StudioPalette.of(context).textMuted,
                ),
              ),
              if (blockName != null && blockName!.isNotEmpty) ...[
                const SizedBox(height: 3),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 2),
                  child: Text(
                    blockName!,
                    key: Key('writerBlockName_${block!.id}_$instanceIndex'),
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: StudioPalette.of(context).textSecondary,
                      fontSize: StudioPalette.of(context).isStudio ? 12 : 9,
                    ),
                  ),
                ),
              ],
            ],
          )
        else ...[
          const Spacer(),
          Text(
            displayChordSymbol ?? block!.chordSymbol ?? '?',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: StudioPalette.of(context).textPrimary,
              fontWeight: FontWeight.w700,
              fontSize: 18,
            ),
          ),
          if (blockName != null &&
              blockName!.isNotEmpty &&
              blockName != block!.chordSymbol) ...[
            const SizedBox(height: 1),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: Text(
                blockName!,
                key: Key('writerBlockName_${block!.id}_$instanceIndex'),
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: StudioPalette.of(context).textSecondary,
                  fontSize: StudioPalette.of(context).isStudio ? 12 : 9,
                  height: 1.1,
                ),
              ),
            ),
          ],
          if ((_singleNumeral ?? '').isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(
              _singleNumeral!,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: StudioPalette.of(context).violet,
                fontSize: StudioPalette.of(context).isStudio ? 12 : 11,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.5,
              ),
            ),
          ],
        ],
        if (block != null &&
            instanceIndex < block!.lyrics.length &&
            block!.lyrics[instanceIndex].isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(
            instanceIndex < block!.lyrics.length
                ? block!.lyrics[instanceIndex]
                : '',
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: StudioPalette.of(context).textSecondary,
              fontSize: 12,
              height: 1.25,
            ),
          ),
        ],
        if (block != null) const Spacer(),
      ],
    );
  }
}

/// Where a sub-bar chord starts and how long it lasts, for the bar sheet:
/// `Beat 3 · 1 beat`, with the bar too when the block spans several.
String _segmentDetail(
  SongBlock block,
  ChordSegment segment,
  SongwriterConfig config,
) {
  final where = block.spanBars > 1
      ? segmentPositionLabel(block, segment, config)
      : 'beat ${barBeatLabel(segment.startTick, beatTicks: config.ticksPerBeat, measureTicks: config.measureTicks)}';
  final length = beatCountLabel(
    segment.spanTicks,
    beatTicks: config.ticksPerBeat,
  );
  return '${where[0].toUpperCase()}${where.substring(1)} · $length';
}

String _barCellSemanticsLabel(
  SongBlock block,
  String? name,
  int startBar,
  NoteSpelling spelling, {
  int beatTicks = 4,
}) {
  if (block.chordSegments.length > 1) {
    final symbols = block.chordSegments
        .map(
          (segment) =>
              '${SplitBarChords.segmentLabel(segment, spelling)} for '
              '${beatCountLabel(segment.spanTicks, beatTicks: beatTicks)}',
        )
        .join(', ');
    return '$symbols, bar ${startBar + 1}';
  }
  final label =
      name ??
      displayChordSymbol(
        block.chordSymbol,
        block.chordRootPc,
        block.chordQuality,
        spelling,
      ) ??
      (block.isSilent ? 'Silence' : 'Block');
  final broken = block.saveId != null && name == null
      ? ', broken save reference'
      : '';
  return '$label, bar ${startBar + 1}$broken';
}

double _flowTrackInset(BuildContext context) =>
    (MediaQuery.sizeOf(context).width * .34).clamp(246.0, 300.0);

class _FlowTrack extends ConsumerWidget {
  const _FlowTrack({
    required this.section,
    required this.lane,
    required this.instance,
    required this.name,
    required this.actions,
    required this.child,
  });

  final SongSection section;
  final SongLane lane;
  final int instance;
  final String name;
  final Widget actions;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = StudioPalette.of(context);
    final drum = lane.kind == SongLaneKind.drum;
    final followed = _isFollowed(ref, section, lane);
    final accent = followed ? palette.sky : palette.textPrimary;
    final sound = drum
        ? 'Drum kit'
        : switch (lane.melodySound) {
            MelodyLaneSound.cleanGuitar => 'Clean guitar',
            MelodyLaneSound.distortedGuitar => 'Distorted guitar',
            MelodyLaneSound.piano => 'Piano',
            null => 'Pattern sound',
          };
    final title = lane.label ?? name;
    final size = MediaQuery.sizeOf(context);
    final inline =
        size.height < 500 && size.width >= 600 && section.lengthBars <= 4;
    final header = Row(
      children: [
        _FollowPart(section, lane, instance),
        if (lane.muted)
          Tooltip(
            message: 'Muted · Use Mixer to unmute',
            child: Icon(
              Icons.volume_off_outlined,
              size: 17,
              color: palette.orange,
            ),
          ),
        Expanded(
          flex: 3,
          child: Tooltip(
            message: {title, name, sound}.join(' · '),
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: accent,
                fontWeight: FontWeight.w700,
                fontSize: 15,
              ),
            ),
          ),
        ),
        const SizedBox(width: 4),
        if (!inline || size.width >= 790)
          Flexible(
            flex: 2,
            fit: FlexFit.tight,
            child: Text(
              inline && sound == 'Clean guitar'
                  ? 'Clean'
                  : inline && sound == 'Distorted guitar'
                  ? 'Distorted'
                  : sound,
              textAlign: TextAlign.right,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 13, color: palette.textSecondary),
            ),
          ),
        actions,
      ],
    );
    if (inline) {
      return Row(
        children: [
          SizedBox(width: _flowTrackInset(context), child: header),
          Expanded(child: child),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [header, child],
    );
  }
}

int _partIndex(SongSection section, SongLane lane) => section.lanes
    .takeWhile((candidate) => candidate.id != lane.id)
    .where((candidate) => candidate.kind == lane.kind)
    .length;

bool _isFollowed(WidgetRef ref, SongSection section, SongLane lane) {
  final index = _partIndex(section, lane);
  return ref.watch(
    songwriterPracticeProvider.select(
      (p) => p.followedLaneKind == lane.kind && p.followedLaneIndex == index,
    ),
  );
}

class _FollowPart extends ConsumerWidget {
  const _FollowPart(this.section, this.lane, this.instanceIndex);

  final SongSection section;
  final SongLane lane;
  final int instanceIndex;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final index = _partIndex(section, lane);
    final followed = _isFollowed(ref, section, lane);
    final palette = StudioPalette.of(context);
    final partIcon = lane.kind == SongLaneKind.drum
        ? Icons.graphic_eq
        : lane.melodySound == MelodyLaneSound.piano
        ? Icons.piano_outlined
        : Icons.grid_on_outlined;
    Widget indicator(bool active) {
      final color = active ? palette.sky : palette.textPrimary;
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            active ? Icons.radio_button_checked : Icons.radio_button_unchecked,
            color: color,
            size: 16,
          ),
          const SizedBox(width: 6),
          Icon(partIcon, size: 17, color: color),
        ],
      );
    }

    return IconButton(
      key: Key('followLane_${lane.id}_$instanceIndex'),
      tooltip:
          'Follow ${lane.label ?? laneKindFallbackLabel(lane.kind)} in Play along',
      isSelected: followed,
      alignment: StudioPalette.of(context).isStudio
          ? Alignment.centerLeft
          : Alignment.center,
      padding: StudioPalette.of(context).isStudio ? EdgeInsets.zero : null,
      selectedIcon: palette.isStudio
          ? indicator(true)
          : Icon(
              Icons.radio_button_checked,
              color: StudioPalette.of(context).sky,
            ),
      icon: palette.isStudio
          ? indicator(false)
          : const Icon(Icons.radio_button_unchecked),
      iconSize: 18,
      onPressed: () {
        final project = ref.read(songwriterProvider);
        final practice = ref.read(songwriterPracticeProvider.notifier);
        if (!followed) {
          practice
            ..setFollowedLane(lane.kind, index)
            ..setFollowedView(initialLaneView(project, lane.kind, index));
        }
        if (ref.read(songwriterPlaybackProvider).status ==
            SongwriterPlaybackStatus.idle) {
          ref
              .read(songwriterStartTickProvider.notifier)
              .setTick(
                sectionBarGlobalTick(
                  project.sections,
                  project.config,
                  section.id,
                  0,
                  instanceIndex: instanceIndex,
                ),
              );
        }
      },
    );
  }
}

class _DrumLaneRow extends ConsumerWidget {
  const _DrumLaneRow({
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
        final followed = _isFollowed(ref, section, lane);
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
        return _FlowTrack(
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
                  _FollowPart(section, lane, instanceIndex),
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

class _PatternLaneRow extends ConsumerWidget {
  const _PatternLaneRow({
    super.key,
    required this.section,
    required this.lane,
    required this.instanceIndex,
    required this.isMelody,
    this.onEditMelodyPerformance,
  });

  final SongSection section;
  final SongLane lane;
  final int instanceIndex;
  final bool isMelody;
  final ValueChanged<String>? onEditMelodyPerformance;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final project = ref.watch(songwriterProvider);
    final saveState = ref.watch(saveSystemProvider);
    final notifier = ref.read(songwriterProvider.notifier);
    final settingsFallback = ref.watch(
      settingsProvider.select(
        (settings) => settings.defaultNewProjectHarmonyInstrument,
      ),
    );
    final selectedProject = saveState.folders
        .where((folder) => folder.id == saveState.selectedProjectId)
        .firstOrNull;
    final projectDefault =
        selectedProject?.projectConfig?.defaultHarmonyInstrument ??
        settingsFallback ??
        HarmonyLaneInstrument.fretboard;
    final patternNames = isMelody
        ? {
            for (final pattern in project.melodyPatterns)
              pattern.id: pattern.name,
          }
        : {
            for (final pattern in project.guitarStrumPatterns)
              pattern.id: pattern.name,
          };
    final allFretboardHarmonyLanes = section.lanes
        .where(
          (candidate) =>
              candidate.kind == SongLaneKind.harmony &&
              effectiveHarmonyInstrument(candidate, projectDefault) ==
                  HarmonyLaneInstrument.fretboard,
        )
        .toList();
    final harmonyLanes = isMelody
        ? const <SongLane>[]
        : availableGuitarStrumHarmonyLanes(
            section,
            projectDefault: projectDefault,
            excludingLaneId: lane.id,
          );
    final fallbackHarmonyLaneLabels = {
      for (var index = 0; index < allFretboardHarmonyLanes.length; index++)
        allFretboardHarmonyLanes[index].id: index == 0
            ? 'Primary Fretboard'
            : 'Fretboard ${index + 1}',
    };
    final resolvedAnchor = isMelody
        ? null
        : guitarStrumAnchorLane(
            section,
            lane,
            projectDefault: projectDefault,
          )?.id;
    final hasUnresolvedStrumAnchor =
        !isMelody && lane.anchorLaneId != null && resolvedAnchor == null;
    final ownerByBar = <int, SongBlock>{};
    for (final block in lane.blocks) {
      for (var bar = block.startBar; bar < block.endBar; bar++) {
        ownerByBar[bar] = block;
      }
    }
    if (isMelody) {
      for (final occurrence in melodyOccurrences(
        lane: lane,
        sectionLengthBars: section.lengthBars,
      )) {
        for (var bar = occurrence.startBar; bar < occurrence.endBar; bar++) {
          ownerByBar[bar] = occurrence.source;
        }
      }
    }

    void openPattern(SongBlock block) {
      final patternId = block.patternId;
      if (patternId == null || !patternNames.containsKey(patternId)) return;
      if (isMelody) {
        if (block.saveId != null &&
            !isCanonicalMelodyForBlock(
              writerSaveEntryForBlock(
                ref.read(saveSystemProvider),
                block,
              )?.snapshot,
              block,
            )) {
          return;
        }
        // The store owns the first-authored-save rule: an empty melody that
        // gains notes expands its eligible one-bar placements, whichever route
        // opened this editor (tile or Edit performance).
        showSongwriterMelodyPatternEditor(
          context: context,
          patternId: patternId,
          source: (sectionId: section.id, laneId: lane.id, blockId: block.id),
        );
      } else {
        showGuitarStrumPatternSheet(context: context, patternId: patternId);
      }
    }

    int availableBarsAt(int bar) {
      var available = 0;
      while (bar + available < section.lengthBars &&
          !ownerByBar.containsKey(bar + available)) {
        available++;
      }
      return available;
    }

    int spanForPatternAt(int lengthTicks, int bar, {int? melodyBars}) {
      final measureTicks = project.config.measureTicks;
      final requiredBars =
          melodyBars ?? (lengthTicks + measureTicks - 1) ~/ measureTicks;
      final maximum = requiredBars.clamp(1, availableBarsAt(bar));
      if (!isMelody) return maximum;
      for (var span = maximum; span >= 1; span--) {
        if (isValidMelodyPlacement(
          section: section,
          lane: lane,
          candidate: SongBlock(
            id: '__new_melody__',
            startBar: bar,
            spanBars: span,
          ),
        )) {
          return span;
        }
      }
      return 1;
    }

    Future<void> createPatternAt(int bar) async {
      if (isMelody) {
        final currentSection = ref
            .read(songwriterProvider)
            .sections
            .where((s) => s.id == section.id)
            .firstOrNull;
        final currentLane = currentSection?.lanes
            .where((l) => l.id == lane.id)
            .firstOrNull;
        if (currentSection == null ||
            currentLane == null ||
            !isValidMelodyPlacement(
              section: currentSection,
              lane: currentLane,
              candidate: SongBlock(
                id: '__new_melody__',
                startBar: bar,
                spanBars: 1,
              ),
            )) {
          ScaffoldMessenger.maybeOf(context)?.showSnackBar(
            const SnackBar(
              content: Text(
                'This placement conflicts with automatic repeats. Adjust the lane repeat first.',
              ),
            ),
          );
          return;
        }
      }
      final patternId = await showStudioModalBottomSheet<String>(
        context: context,
        builder: (context) => SafeArea(
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            children: [
              Padding(
                padding: EdgeInsets.fromLTRB(12, 0, 12, 8),
                child: Text(
                  'Use existing pattern',
                  style: TextStyle(
                    color: StudioPalette.of(context).textPrimary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (patternNames.isEmpty)
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  child: Text(
                    'No existing patterns yet.',
                    style: TextStyle(
                      color: StudioPalette.of(context).textSecondary,
                    ),
                  ),
                ),
              for (final entry in patternNames.entries)
                ListTile(
                  key: Key('reuseWriterPattern_${entry.key}'),
                  minTileHeight: 48,
                  leading: Icon(
                    isMelody ? Icons.music_note : Icons.music_note_outlined,
                    color: isMelody
                        ? StudioPalette.of(context).sky
                        : StudioPalette.of(context).emerald,
                  ),
                  title: Text(entry.value),
                  onTap: () => Navigator.of(context).pop(entry.key),
                ),
              const Divider(height: 16),
              ListTile(
                key: const Key('createWriterPattern'),
                minTileHeight: 48,
                leading: Icon(Icons.add, color: StudioPalette.of(context).sky),
                title: const Text('Create new pattern'),
                onTap: () => Navigator.of(context).pop('__create__'),
              ),
            ],
          ),
        ),
      );
      if (!context.mounted || patternId == null) return;

      if (patternId == '__create__') {
        String createdId = '';
        notifier.runHistoryGroup(() {
          if (isMelody) {
            createdId = notifier.addMelodyPattern(
              lengthTicks: project.config.measureTicks,
            );
            notifier.addMelodyBlock(
              sectionId: section.id,
              laneId: lane.id,
              patternId: createdId,
              startBar: bar,
              spanBars: 1,
            );
          } else {
            createdId = notifier.addGuitarStrumPattern(
              lengthTicks: project.config.measureTicks,
            );
            notifier.addGuitarStrumBlock(
              sectionId: section.id,
              laneId: lane.id,
              patternId: createdId,
              startBar: bar,
              spanBars: 1,
            );
          }
        });
        if (createdId.isEmpty || !context.mounted) return;
        if (isMelody) {
          final createdBlock = ref
              .read(songwriterProvider)
              .sections
              .firstWhere((candidate) => candidate.id == section.id)
              .lanes
              .firstWhere((candidate) => candidate.id == lane.id)
              .blocks
              .firstWhere(
                (candidate) =>
                    candidate.patternId == createdId &&
                    candidate.startBar == bar,
              );
          showSongwriterMelodyPatternEditor(
            context: context,
            patternId: createdId,
            initialPlacement: SongwriterMelodyInitialPlacement(
              sectionId: section.id,
              laneId: lane.id,
              blockId: createdBlock.id,
            ),
          );
        } else {
          showGuitarStrumPatternSheet(context: context, patternId: createdId);
        }
        return;
      }

      notifier.runHistoryGroup(() {
        if (isMelody) {
          final pattern = ref
              .read(songwriterProvider)
              .melodyPatterns
              .where((candidate) => candidate.id == patternId)
              .firstOrNull;
          if (pattern == null) return;
          notifier.addMelodyBlock(
            sectionId: section.id,
            laneId: lane.id,
            patternId: patternId,
            startBar: bar,
            spanBars: spanForPatternAt(
              pattern.lengthTicks,
              bar,
              melodyBars: melodyPlacementBarLimit(
                pattern,
                project.config.measureTicks,
              ),
            ),
          );
        } else {
          final pattern = ref
              .read(songwriterProvider)
              .guitarStrumPatterns
              .where((candidate) => candidate.id == patternId)
              .firstOrNull;
          if (pattern == null) return;
          notifier.addGuitarStrumBlock(
            sectionId: section.id,
            laneId: lane.id,
            patternId: patternId,
            startBar: bar,
            spanBars: spanForPatternAt(pattern.lengthTicks, bar),
          );
        }
      });
    }

    Future<void> repeatPattern(SongBlock block) async {
      final start = await showStudioDialog<int>(
        context: context,
        builder: (dialogContext) => Consumer(
          builder: (context, ref, _) {
            final currentProject = ref.watch(songwriterProvider);
            final currentSection = currentProject.sections
                .where((s) => s.id == section.id)
                .firstOrNull;
            final currentLane = currentSection?.lanes
                .where((l) => l.id == lane.id)
                .firstOrNull;
            final source = currentLane?.blocks
                .where((b) => b.id == block.id)
                .firstOrNull;
            final canRepeat =
                source != null &&
                currentProject.melodyPatterns.any(
                  (p) => p.id == source.patternId,
                ) &&
                isCanonicalMelodyForBlock(
                  writerSaveEntryForBlock(
                    ref.watch(saveSystemProvider),
                    source,
                  )?.snapshot,
                  source,
                );
            return MuzicianDialog(
              title: 'Repeat / reuse',
              content: SingleChildScrollView(
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (
                      var bar = 0;
                      bar < (currentSection?.lengthBars ?? 0);
                      bar++
                    )
                      Builder(
                        builder: (context) {
                          final occupied =
                              currentLane != null &&
                              melodyOccurrences(
                                lane: currentLane,
                                sectionLengthBars: currentSection!.lengthBars,
                              ).any((o) => o.startBar <= bar && o.endBar > bar);
                          final valid =
                              canRepeat &&
                              isValidMelodyPlacement(
                                section: currentSection!,
                                lane: currentLane!,
                                candidate: SongBlock(
                                  id: '__repeat_melody__',
                                  startBar: bar,
                                  spanBars: 1,
                                ),
                              );
                          return OutlinedButton(
                            key: Key('repeatMelodyBar_$bar'),
                            onPressed: valid
                                ? () => Navigator.of(dialogContext).pop(bar)
                                : null,
                            child: Text(
                              'Bar ${bar + 1}\n${valid
                                  ? 'Free'
                                  : occupied
                                  ? 'Occupied'
                                  : 'Unavailable'}',
                              textAlign: TextAlign.center,
                            ),
                          );
                        },
                      ),
                  ],
                ),
              ),
              actions: [
                MuzicianDialogButton(
                  'Cancel',
                  onPressed: () => Navigator.of(dialogContext).pop(),
                ),
              ],
            );
          },
        ),
      );
      if (start == null || !context.mounted) return;
      notifier.repeatMelodyBlock(
        sectionId: section.id,
        laneId: lane.id,
        blockId: block.id,
        startBar: start,
      );
    }

    final block = lane.blocks.length == 1 ? lane.blocks.single : null;
    final flow =
        StudioPalette.of(context).isStudio &&
        isMelody &&
        block != null &&
        block.startBar >= 0 &&
        block.endBar <= section.lengthBars &&
        block.spanBars > 0 &&
        project.melodyPatterns.any(
          (p) => p.id == block.patternId && p.notes.isNotEmpty,
        ) &&
        lane.repeat == 1 &&
        (block.saveId == null ||
            isCanonicalMelodyForBlock(
              writerSaveEntryForBlock(saveState, block)?.snapshot,
              block,
            ));
    Widget laneControls({SongLane? current}) => Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 4),
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 6,
        children: [
          if (isMelody && !flow)
            _FollowPart(section, lane, instanceIndex)
          else if (!isMelody)
            Icon(
              Icons.music_note_outlined,
              size: 13,
              color: StudioPalette.of(context).isStudio
                  ? StudioPalette.of(context).sky
                  : StudioPalette.of(context).emerald,
            ),
          if (lane.muted)
            Tooltip(
              message: 'Muted · Use Mixer to unmute',
              child: Icon(
                Icons.volume_off_outlined,
                size: 18,
                color: StudioPalette.of(context).orange,
              ),
            ),
          ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: StudioPalette.of(context).isStudio ? 112 : 240,
            ),
            child: Text(
              lane.label ?? laneKindFallbackLabel(lane.kind),
              style: TextStyle(
                color: StudioPalette.of(context).textMuted,
                fontSize: 13,
                letterSpacing: 0.3,
              ),
            ),
          ),
          if (isMelody)
            PopupMenuButton<int>(
              key: Key('melodyLaneRepeat_${lane.id}_$instanceIndex'),
              tooltip: 'Melody lane repeats',
              onSelected: (repeat) => notifier.setLaneRepeat(
                sectionId: section.id,
                laneId: lane.id,
                repeat: repeat,
              ),
              itemBuilder: (_) => [
                for (
                  var count = 1;
                  count <= section.lengthBars.clamp(1, 64);
                  count++
                )
                  PopupMenuItem(value: count, child: Text('$count repeats')),
              ],
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Text(
                  'Repeat: ${current?.repeat ?? lane.repeat}',
                  style: TextStyle(
                    color: StudioPalette.of(context).textSecondary,
                  ),
                ),
              ),
            ),
          if (isMelody)
            SizedBox(
              width: 180,
              child: Semantics(
                label: 'Sound for ${lane.label ?? 'Melody'}',
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<MelodyLaneSound>(
                    key: Key('melodySound_${lane.id}_$instanceIndex'),
                    value: (current ?? lane).melodySound,
                    hint: const Text('Sound: Pattern sounds'),
                    isExpanded: true,
                    dropdownColor: StudioPalette.of(context).surface,
                    style: TextStyle(
                      color: StudioPalette.of(context).textSecondary,
                      fontSize: 12,
                    ),
                    selectedItemBuilder: (_) => [
                      for (final label in [
                        'Piano',
                        'Clean guitar',
                        'Distorted guitar',
                      ])
                        Align(
                          alignment: Alignment.centerLeft,
                          child: Text(
                            'Sound: $label',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    items: const [
                      DropdownMenuItem(
                        value: MelodyLaneSound.piano,
                        child: Text('Piano'),
                      ),
                      DropdownMenuItem(
                        value: MelodyLaneSound.cleanGuitar,
                        child: Text('Clean guitar'),
                      ),
                      DropdownMenuItem(
                        value: MelodyLaneSound.distortedGuitar,
                        child: Text('Distorted guitar'),
                      ),
                    ],
                    onChanged: (sound) {
                      if (sound != null) {
                        notifier.setMelodyLaneSound(
                          sectionId: section.id,
                          laneId: lane.id,
                          sound: sound,
                        );
                      }
                    },
                  ),
                ),
              ),
            ),
          if (!isMelody && !StudioPalette.of(context).isStudio)
            Text(
              'Source',
              style: TextStyle(
                color: StudioPalette.of(context).textMuted,
                fontSize: 12,
              ),
            ),
          if (!isMelody)
            SizedBox(
              width: StudioPalette.of(context).isStudio ? 132 : 220,
              child: Semantics(
                label:
                    'Select Fretboard Harmony source for ${lane.label ?? 'Guitar Strum'}',
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<String>(
                    key: Key('strumAnchor_${lane.id}_$instanceIndex'),
                    value: hasUnresolvedStrumAnchor
                        ? null
                        : resolvedAnchor ?? '',
                    hint: hasUnresolvedStrumAnchor
                        ? const Text('Unresolved')
                        : null,
                    selectedItemBuilder: StudioPalette.of(context).isStudio
                        ? (_) =>
                              [
                                    'Unassigned',
                                    for (final source in harmonyLanes)
                                      source.label ??
                                          fallbackHarmonyLaneLabels[source.id]!,
                                  ]
                                  .map(
                                    (label) => Align(
                                      alignment: Alignment.centerLeft,
                                      child: Text(
                                        'Source: $label',
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  )
                                  .toList()
                        : null,
                    isDense: false,
                    isExpanded: true,
                    iconSize: 16,
                    dropdownColor: StudioPalette.of(context).surface,
                    style: TextStyle(
                      color: StudioPalette.of(context).textSecondary,
                      fontSize: 12,
                    ),
                    items: [
                      const DropdownMenuItem(
                        value: '',
                        child: Text('Unassigned'),
                      ),
                      for (var index = 0; index < harmonyLanes.length; index++)
                        DropdownMenuItem(
                          value: harmonyLanes[index].id,
                          child: Text(
                            harmonyLanes[index].label ??
                                fallbackHarmonyLaneLabels[harmonyLanes[index]
                                    .id]!,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: (value) {
                      notifier.setLaneAnchorLane(
                        sectionId: section.id,
                        laneId: lane.id,
                        harmonyLaneId: value == null || value.isEmpty
                            ? null
                            : value,
                      );
                    },
                  ),
                ),
              ),
            ),
          if (!flow)
            SongwriterLaneDeleteControl(
              section: section,
              lane: lane,
              instanceIndex: instanceIndex,
            ),
        ],
      ),
    );
    final followed = flow && _isFollowed(ref, section, lane);
    Widget timeline() => SongwriterMelodyTimeline(
      section: section,
      lane: lane,
      instanceIndex: instanceIndex,
      compactTrack: flow,
      followed: followed,
      patternNames: patternNames,
      patterns: {
        for (final pattern in project.melodyPatterns) pattern.id: pattern,
      },
      measureTicks: project.config.measureTicks,
      onEdit: openPattern,
      onCreate: createPatternAt,
      canEdit: (block) =>
          patternNames.containsKey(block.patternId) &&
          (block.saveId == null ||
              isCanonicalMelodyForBlock(
                writerSaveEntryForBlock(saveState, block)?.snapshot,
                block,
              )),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!flow) laneControls(),
        if (isMelody) ...[
          if (!flow) timeline(),
          for (final block in lane.blocks)
            Builder(
              builder: (context) {
                final pattern = project.melodyPatterns
                    .where((p) => p.id == block.patternId)
                    .firstOrNull;
                final entry = writerSaveEntryForBlock(saveState, block);
                final safeContent =
                    block.saveId == null ||
                    isCanonicalMelodyForBlock(entry?.snapshot, block);
                final name = pattern?.name ?? 'Missing pattern';
                final duration = pattern == null || !safeContent
                    ? null
                    : _formatMusicDuration(pattern.lengthTicks, project.config);
                final summary = pattern == null || !safeContent
                    ? null
                    : _melodyPlacementPlaybackSummary(
                        melodyBarCount(pattern, project.config.measureTicks),
                        block.spanBars,
                        project.config,
                      );
                final controls = Semantics(
                  label: pattern != null && !safeContent
                      ? 'Unresolved melody content for $name. Placed bars ${block.startBar + 1} through ${block.endBar}.'
                      : 'Edit melody pattern $name. Pattern duration $duration. Placed bars ${block.startBar + 1} through ${block.endBar}. $summary.',
                  explicitChildNodes: true,
                  child: Row(
                    mainAxisSize: flow ? MainAxisSize.min : MainAxisSize.max,
                    children: [
                      if (!flow)
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                name,
                                style: TextStyle(
                                  color: StudioPalette.of(context).textPrimary,
                                ),
                              ),
                              if (pattern != null && !safeContent)
                                Text(
                                  'Unresolved melody content',
                                  style: TextStyle(
                                    color: StudioPalette.of(context).orange,
                                    fontSize: 10,
                                  ),
                                ),
                              if (duration != null)
                                Text(
                                  'Duration: $duration',
                                  style: TextStyle(
                                    color: StudioPalette.of(context)
                                        .textSecondary,
                                    fontSize: 10,
                                  ),
                                ),
                              if (summary != null)
                                Text(
                                  'Placement: bars ${block.startBar + 1}–${block.endBar} · $summary',
                                  style: TextStyle(
                                    color: StudioPalette.of(context)
                                        .textSecondary,
                                    fontSize: 10,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      if (pattern != null &&
                          (flow ||
                              MediaQuery.textScalerOf(context).scale(14) > 18))
                        IconButton(
                          key: Key(
                            'editMelodyBlock_${block.id}_$instanceIndex',
                          ),
                          tooltip: 'Edit $name in Piano Roll',
                          onPressed: safeContent
                              ? () => openPattern(block)
                              : null,
                          icon: const Icon(Icons.edit_note),
                        )
                      else if (pattern != null)
                        Tooltip(
                          message: 'Edit melody $name',
                          child: TextButton.icon(
                            key: Key(
                              'editMelodyBlock_${block.id}_$instanceIndex',
                            ),
                            onPressed: safeContent
                                ? () => openPattern(block)
                                : null,
                            icon: const Icon(Icons.edit_note, size: 18),
                            label: const Text('Piano Roll'),
                          ),
                        ),
                      Semantics(
                        key: entry == null
                            ? null
                            : Key('writerBlockActions_${block.id}'),
                        label: entry == null
                            ? 'Melody block actions'
                            : 'Actions for ${entry.name}',
                        explicitChildNodes: true,
                        child: PopupMenuButton<String>(
                          key: Key(
                            'melodyBlockActions_${block.id}_$instanceIndex',
                          ),
                          icon: flow
                              ? const Icon(Icons.more_horiz, size: 20)
                              : null,
                          tooltip: entry == null
                              ? 'Melody block actions'
                              : 'Actions for ${entry.name}',
                          onSelected: (action) {
                            if (action == 'deleteLane') {
                              SongwriterLaneDeleteControl.confirm(
                                context,
                                ref,
                                section,
                                lane,
                              );
                            }
                            if (action == 'lane') {
                              showStudioModalBottomSheet<void>(
                                context: context,
                                isScrollControlled: true,
                                builder: (_) => SafeArea(
                                  child: SingleChildScrollView(
                                    padding: const EdgeInsets.all(16),
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          name,
                                          style: Theme.of(context)
                                              .textTheme
                                              .titleMedium,
                                        ),
                                        Text('$duration · $summary'),
                                        Consumer(
                                          builder: (context, ref, _) {
                                            final current = ref.watch(
                                              songwriterProvider.select(
                                                (song) => song.sections
                                                    .where(
                                                      (s) => s.id == section.id,
                                                    )
                                                    .expand((s) => s.lanes)
                                                    .where(
                                                      (l) => l.id == lane.id,
                                                    )
                                                    .firstOrNull,
                                              ),
                                            );
                                            if (current == null) {
                                              return const Text(
                                                'Lane no longer available.',
                                              );
                                            }
                                            return laneControls(
                                              current: current,
                                            );
                                          },
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              );
                            }
                            if (action == 'placement') {
                              _showPatternPlacementDialog(
                                context,
                                ref,
                                section,
                                lane,
                                block,
                              );
                            }
                            if (action == 'repeat') repeatPattern(block);
                            if (action == 'delete') {
                              notifier.removeBlock(
                                sectionId: section.id,
                                laneId: lane.id,
                                blockId: block.id,
                              );
                              final current = ref
                                  .read(songwriterProvider)
                                  .sections
                                  .where((s) => s.id == section.id)
                                  .firstOrNull
                                  ?.lanes
                                  .where((l) => l.id == lane.id)
                                  .firstOrNull;
                              if (current?.blocks.any(
                                    (b) => b.id == block.id,
                                  ) ??
                                  false) {
                                ScaffoldMessenger.maybeOf(context)
                                    ?.showSnackBar(
                                      const SnackBar(
                                        content: Text(
                                          'This deletion conflicts with automatic repeats. Adjust the lane repeat first.',
                                        ),
                                      ),
                                    );
                              }
                            }
                            if (action == 'performance' &&
                                safeContent &&
                                block.patternId != null) {
                              onEditMelodyPerformance?.call(block.patternId!);
                            }
                            if (action == 'rename' &&
                                entry != null &&
                                safeContent) {
                              renameWriterBlockSave(context, ref, entry);
                            }
                            if (action == 'unique' &&
                                entry != null &&
                                safeContent) {
                              makeWriterBlockUnique(
                                context,
                                ref,
                                section: section,
                                lane: lane,
                                block: block,
                                entry: entry,
                              );
                            }
                          },
                          itemBuilder: (_) => [
                            if (flow)
                              const PopupMenuItem(
                                value: 'lane',
                                child: Text('Sound & repeats'),
                              ),
                            const PopupMenuItem(
                              value: 'placement',
                              child: Text('Adjust placement'),
                            ),
                            const PopupMenuItem(
                              value: 'delete',
                              child: Text('Delete placement'),
                            ),
                            PopupMenuItem(
                              value: 'repeat',
                              enabled:
                                  pattern != null &&
                                  isCanonicalMelodyForBlock(
                                    entry?.snapshot,
                                    block,
                                  ),
                              child: const Text('Repeat / reuse'),
                            ),
                            if (onEditMelodyPerformance != null &&
                                pattern != null)
                              PopupMenuItem(
                                value: 'performance',
                                enabled: safeContent,
                                child: const Text('Edit performance'),
                              ),
                            if (entry != null) ...[
                              PopupMenuItem(
                                key: Key('writerRename_${block.id}'),
                                value: 'rename',
                                enabled: safeContent,
                                child: const Text('Rename'),
                              ),
                              PopupMenuItem(
                                key: Key('writerMakeUnique_${block.id}'),
                                value: 'unique',
                                enabled: safeContent,
                                child: const Text('Make Unique'),
                              ),
                            ],
                            if (flow)
                              const PopupMenuItem(
                                value: 'deleteLane',
                                child: Text('Delete lane'),
                              ),
                          ],
                        ),
                      ),
                      if (pattern == null)
                        IconButton(
                          key: Key('writerBrokenReference_${block.id}'),
                          tooltip: 'Missing melody pattern',
                          icon: const Icon(Icons.link_off),
                          onPressed: () => showBarActionSheet(
                            context: context,
                            title: 'Missing melody pattern',
                            actions: [
                              BarAction(
                                label: 'Delete block',
                                icon: Icons.delete_outline,
                                destructive: true,
                                onTap: () => notifier.removeBlock(
                                  sectionId: section.id,
                                  laneId: lane.id,
                                  blockId: block.id,
                                ),
                              ),
                            ],
                          ),
                        )
                      else if (block.saveId != null && entry == null)
                        writerBrokenReferenceAction(
                          context,
                          block: block,
                          onDelete: () => notifier.removeBlock(
                            sectionId: section.id,
                            laneId: lane.id,
                            blockId: block.id,
                          ),
                        ),
                    ],
                  ),
                );
                if (!flow) return controls;
                return _FlowTrack(
                  section: section,
                  lane: lane,
                  instance: instanceIndex,
                  name: name,
                  actions: controls,
                  child: timeline(),
                );
              },
            ),
        ],
        if (!isMelody)
          LayoutBuilder(
            builder: (context, constraints) {
              final perRow = StudioPalette.of(context).isStudio
                  ? 4
                  : (constraints.maxWidth < 360 ? 2 : 4);
              final narrowCells = constraints.maxWidth / perRow < 90;
              final rows = <List<Widget>>[];
              final bars = section.lengthBars.clamp(1, 64);
              for (var start = 0; start < bars; start += perRow) {
                final end = (start + perRow).clamp(0, bars);
                final cells = <Widget>[];
                var bar = start;
                while (bar < end) {
                  final owner = ownerByBar[bar];
                  if (owner != null) {
                    final span = (owner.endBar.clamp(bar + 1, end)) - bar;
                    final isContinuation = owner.startBar < bar;
                    final patternName = owner.patternId == null
                        ? null
                        : patternNames[owner.patternId];
                    final displayName = patternName ?? 'pattern?';
                    final melodyPattern = isMelody
                        ? project.melodyPatterns
                              .where((pattern) => pattern.id == owner.patternId)
                              .firstOrNull
                        : null;
                    final strumPattern = isMelody
                        ? null
                        : project.guitarStrumPatterns
                              .where((pattern) => pattern.id == owner.patternId)
                              .firstOrNull;
                    final saveEntry = writerSaveEntryForBlock(saveState, owner);
                    final hasBrokenReference =
                        owner.saveId != null && saveEntry == null;
                    final patternDuration = melodyPattern == null
                        ? null
                        : _formatMusicDuration(
                            melodyPattern.lengthTicks,
                            project.config,
                          );
                    final playbackSummary = melodyPattern == null
                        ? null
                        : _melodyPlacementPlaybackSummary(
                            melodyBarCount(
                              melodyPattern,
                              project.config.measureTicks,
                            ),
                            owner.spanBars,
                            project.config,
                          );
                    final tileLabel = isContinuation
                        ? 'Continue ${isMelody ? 'melody' : 'guitar strum'} pattern $displayName, bars ${owner.startBar + 1} through ${owner.endBar}'
                        : isMelody
                        ? 'Edit melody pattern $displayName. Pattern duration $patternDuration. Placed bars ${owner.startBar + 1} through ${owner.endBar}. $playbackSummary.'
                        : 'Edit guitar strum pattern $displayName';
                    Widget? melodyActions;
                    if (isMelody && !isContinuation) {
                      final menu = PopupMenuButton<String>(
                        key: Key(
                          'melodyBlockActions_${owner.id}_$instanceIndex',
                        ),
                        tooltip: saveEntry == null
                            ? 'Melody block actions'
                            : 'Actions for ${saveEntry.name}',
                        padding: EdgeInsets.zero,
                        child: SizedBox(
                          width: 44,
                          height: 44,
                          child: Icon(
                            Icons.more_vert,
                            size: 18,
                            color: StudioPalette.of(context).textSecondary,
                          ),
                        ),
                        onSelected: (action) {
                          if (action == 'placement') {
                            _showPatternPlacementDialog(
                              context,
                              ref,
                              section,
                              lane,
                              owner,
                            );
                          } else if (action == 'performance' &&
                              owner.patternId != null) {
                            onEditMelodyPerformance?.call(owner.patternId!);
                          } else if (action == 'rename' && saveEntry != null) {
                            renameWriterBlockSave(context, ref, saveEntry);
                          } else if (action == 'unique' && saveEntry != null) {
                            makeWriterBlockUnique(
                              context,
                              ref,
                              section: section,
                              lane: lane,
                              block: owner,
                              entry: saveEntry,
                            );
                          }
                        },
                        itemBuilder: (_) => [
                          const PopupMenuItem(
                            value: 'placement',
                            child: ListTile(
                              leading: Icon(Icons.open_with),
                              title: Text('Adjust placement'),
                              dense: true,
                            ),
                          ),
                          if (onEditMelodyPerformance != null)
                            const PopupMenuItem(
                              value: 'performance',
                              child: ListTile(
                                leading: Icon(Icons.piano),
                                title: Text('Edit performance'),
                                dense: true,
                              ),
                            ),
                          if (saveEntry != null) ...[
                            const PopupMenuDivider(height: 8),
                            PopupMenuItem(
                              key: Key('writerRename_${owner.id}'),
                              value: 'rename',
                              child: const Text('Rename'),
                            ),
                            PopupMenuItem(
                              key: Key('writerMakeUnique_${owner.id}'),
                              value: 'unique',
                              child: const Text('Make Unique'),
                            ),
                          ],
                        ],
                      );
                      melodyActions = saveEntry == null
                          ? menu
                          : Semantics(
                              key: Key('writerBlockActions_${owner.id}'),
                              label: 'Actions for ${saveEntry.name}',
                              explicitChildNodes: true,
                              child: menu,
                            );
                    }
                    final strumPreview = strumPattern == null
                        ? null
                        : _StrumPatternTimelinePreview(
                            pattern: strumPattern,
                            beatTicks: project.config.ticksPerBeat,
                            measureTicks: project.config.measureTicks,
                            sectionId: section.id,
                            instanceIndex: instanceIndex,
                            startBar: bar,
                            endBar: bar + span,
                            originBar: owner.startBar,
                            muted: lane.muted,
                          );
                    final inlineStrum =
                        StudioPalette.of(context).isStudio &&
                        !isMelody &&
                        constraints.maxWidth * span / perRow >= 180;
                    cells.add(
                      Expanded(
                        flex: span,
                        child: Semantics(
                          button: true,
                          explicitChildNodes: true,
                          label: tileLabel,
                          child: Material(
                            color: Colors.transparent,
                            child: InkWell(
                              key: Key(
                                '${isMelody ? 'sheetMelodyTile' : 'sheetGuitarStrumTile'}_${owner.patternId ?? owner.id}_${instanceIndex}_$bar',
                              ),
                              borderRadius: BorderRadius.circular(6),
                              onTap: () => openPattern(owner),
                              child: Container(
                                margin: const EdgeInsets.symmetric(
                                  horizontal: 2,
                                ),
                                constraints: BoxConstraints(
                                  minHeight: inlineStrum ? 44 : 48,
                                ),
                                padding: EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: inlineStrum ? 0 : 5,
                                ),
                                decoration: BoxDecoration(
                                  color:
                                      StudioPalette.of(context).isStudio &&
                                          !isMelody
                                      ? StudioPalette.of(context).surface
                                      : (isMelody
                                                ? StudioPalette.of(context).sky
                                                : StudioPalette.of(context)
                                                      .emerald)
                                            .withValues(alpha: .14),
                                  border: Border.all(
                                    color:
                                        StudioPalette.of(context).isStudio &&
                                            !isMelody
                                        ? StudioPalette.of(context).glassBorder
                                        : (isMelody
                                                  ? StudioPalette.of(context)
                                                        .sky
                                                  : StudioPalette.of(context)
                                                        .emerald)
                                              .withValues(alpha: .45),
                                  ),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: inlineStrum
                                    ? Row(
                                        children: [
                                          ConstrainedBox(
                                            constraints: const BoxConstraints(
                                              maxWidth: 104,
                                            ),
                                            child: Text(
                                              isContinuation
                                                  ? '$displayName · continued'
                                                  : displayName,
                                              key: Key(
                                                'writerBlockName_${owner.id}_${instanceIndex}_$bar',
                                              ),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontSize: 12,
                                                color: StudioPalette.of(context)
                                                    .textSecondary,
                                              ),
                                            ),
                                          ),
                                          if (strumPreview != null)
                                            Expanded(
                                              child: Padding(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                      horizontal: 8,
                                                    ),
                                                child: strumPreview,
                                              ),
                                            ),
                                          if (!isContinuation &&
                                              saveEntry != null)
                                            writerLinkedBlockActionsMenu(
                                              context,
                                              ref,
                                              section: section,
                                              lane: lane,
                                              block: owner,
                                              entry: saveEntry,
                                            ),
                                          if (!isContinuation &&
                                              hasBrokenReference)
                                            writerBrokenReferenceAction(
                                              context,
                                              block: owner,
                                              onDelete: () =>
                                                  notifier.removeBlock(
                                                    sectionId: section.id,
                                                    laneId: lane.id,
                                                    blockId: owner.id,
                                                  ),
                                            ),
                                        ],
                                      )
                                    : Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.stretch,
                                        children: [
                                          Row(
                                            children: [
                                              if (!narrowCells) ...[
                                                Icon(
                                                  isMelody
                                                      ? Icons.edit_note
                                                      : Icons
                                                            .music_note_outlined,
                                                  size: 14,
                                                  color: StudioPalette.of(
                                                    context,
                                                  ).textPrimary,
                                                ),
                                                const SizedBox(width: 6),
                                              ],
                                              Expanded(
                                                child: Text(
                                                  isContinuation
                                                      ? '$displayName · continued'
                                                      : displayName,
                                                  key: Key(
                                                    'writerBlockName_${owner.id}_${instanceIndex}_$bar',
                                                  ),
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: TextStyle(
                                                    fontSize: 12,
                                                    color: StudioPalette.of(
                                                      context,
                                                    ).textPrimary,
                                                  ),
                                                ),
                                              ),
                                              ?melodyActions,
                                              if (!isMelody &&
                                                  !isContinuation &&
                                                  saveEntry != null)
                                                writerLinkedBlockActionsMenu(
                                                  context,
                                                  ref,
                                                  section: section,
                                                  lane: lane,
                                                  block: owner,
                                                  entry: saveEntry,
                                                ),
                                              if (!isContinuation &&
                                                  hasBrokenReference)
                                                writerBrokenReferenceAction(
                                                  context,
                                                  block: owner,
                                                  onDelete: () =>
                                                      notifier.removeBlock(
                                                        sectionId: section.id,
                                                        laneId: lane.id,
                                                        blockId: owner.id,
                                                      ),
                                                ),
                                            ],
                                          ),
                                          if (isMelody &&
                                              !isContinuation &&
                                              melodyPattern != null) ...[
                                            Text(
                                              'Duration: $patternDuration',
                                              style: TextStyle(
                                                color: StudioPalette.of(context)
                                                    .textSecondary,
                                                fontSize: 10,
                                              ),
                                            ),
                                            Text(
                                              'Placement: bars ${owner.startBar + 1}–${owner.endBar} · $playbackSummary',
                                              style: TextStyle(
                                                color: StudioPalette.of(context)
                                                    .textSecondary,
                                                fontSize: 10,
                                              ),
                                            ),
                                          ],
                                          ?strumPreview,
                                        ],
                                      ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                    bar += span;
                  } else {
                    final emptyBar = bar++;
                    cells.add(
                      Expanded(
                        child: Semantics(
                          button: true,
                          label:
                              'Create ${isMelody ? 'melody' : 'guitar strum'} pattern at bar ${emptyBar + 1}',
                          child: Material(
                            color: Colors.transparent,
                            child: InkWell(
                              key: Key(
                                'empty${isMelody ? 'Melody' : 'GuitarStrum'}Bar_${lane.id}_${instanceIndex}_$emptyBar',
                              ),
                              borderRadius: BorderRadius.circular(6),
                              onTap: () => createPatternAt(emptyBar),
                              child: Container(
                                margin: const EdgeInsets.symmetric(
                                  horizontal: 2,
                                ),
                                height: 44,
                                decoration: BoxDecoration(
                                  border: Border.all(
                                    color: StudioPalette.of(context)
                                        .glassBorder,
                                  ),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Center(
                                  child: Icon(
                                    Icons.add_rounded,
                                    size: 18,
                                    color: StudioPalette.of(context).textMuted,
                                    semanticLabel: 'Add pattern',
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  }
                }
                rows.add(cells);
              }
              return Column(
                children: [
                  for (var row = 0; row < rows.length; row++)
                    Padding(
                      padding: EdgeInsets.only(
                        bottom: row == rows.length - 1 ? 0 : 6,
                      ),
                      child: SongwriterPlayheadRow(
                        sectionId: section.id,
                        instanceIndex: instanceIndex,
                        rowStartBar: row * perRow,
                        barsInRow: (bars - row * perRow).clamp(1, perRow),
                        child: Row(children: rows[row]),
                      ),
                    ),
                ],
              );
            },
          ),
      ],
    );
  }
}

String _formatMusicDuration(int durationTicks, SongwriterConfig config) {
  final safeDuration = durationTicks < 0 ? 0 : durationTicks;
  final bars = safeDuration ~/ config.measureTicks;
  final afterBars = safeDuration % config.measureTicks;
  final beats = afterBars ~/ config.ticksPerBeat;
  final ticks = afterBars % config.ticksPerBeat;
  final units = <String>[
    if (bars > 0) '$bars ${bars == 1 ? 'bar' : 'bars'}',
    if (beats > 0) '$beats ${beats == 1 ? 'beat' : 'beats'}',
    if (ticks > 0) '$ticks ${ticks == 1 ? 'tick' : 'ticks'}',
  ];
  return units.isEmpty ? '0 ticks' : units.join(' + ');
}

String _melodyPlacementPlaybackSummary(
  int melodyBars,
  int spanBars,
  SongwriterConfig config,
) {
  final bars = melodyBars < 1 ? 1 : melodyBars;
  if (bars > spanBars) {
    final placedTicks = spanBars * config.measureTicks;
    return 'clips after ${_formatMusicDuration(placedTicks, config)}';
  }
  if (bars == spanBars) return 'plays once';
  final tail = melodySilentTailBars(
    melodyBars: bars,
    placementSpanBars: spanBars,
  );
  return 'plays once, then $tail silent tail ${tail == 1 ? 'bar' : 'bars'}';
}

Future<void> _showPatternPlacementDialog(
  BuildContext context,
  WidgetRef ref,
  SongSection section,
  SongLane lane,
  SongBlock block,
) => showStudioDialog<void>(
  context: context,
  builder: (context) {
    final project = ref.read(songwriterProvider);
    final pattern = project.melodyPatterns
        .where((candidate) => candidate.id == block.patternId)
        .firstOrNull;
    return _PatternPlacementDialog(
      section: section,
      lane: lane,
      block: block,
      melodyBars: pattern == null
          ? null
          : melodyPlacementBarLimit(pattern, project.config.measureTicks),
      onApply: (startBar, spanBars) => ref
          .read(songwriterProvider.notifier)
          .setBlockPlacement(
            sectionId: section.id,
            laneId: lane.id,
            blockId: block.id,
            startBar: startBar,
            spanBars: spanBars,
          ),
    );
  },
);

class _PatternPlacementDialog extends StatefulWidget {
  const _PatternPlacementDialog({
    required this.section,
    required this.lane,
    required this.block,
    required this.melodyBars,
    required this.onApply,
  });

  final SongSection section;
  final SongLane lane;
  final SongBlock block;
  final int? melodyBars;
  final void Function(int startBar, int spanBars) onApply;

  @override
  State<_PatternPlacementDialog> createState() =>
      _PatternPlacementDialogState();
}

class _PatternPlacementDialogState extends State<_PatternPlacementDialog> {
  late final _startBarController = TextEditingController(
    text: '${widget.block.startBar + 1}',
  );
  late final _spanBarsController = TextEditingController(
    text: '${widget.block.spanBars}',
  );

  @override
  void dispose() {
    _startBarController.dispose();
    _spanBarsController.dispose();
    super.dispose();
  }

  int? get _startBar => int.tryParse(_startBarController.text);
  int? get _spanBars => int.tryParse(_spanBarsController.text);

  SongBlock? get _candidate {
    final startBar = _startBar;
    final spanBars = _spanBars;
    if (startBar == null || spanBars == null) return null;
    return widget.block.copyWith(startBar: startBar - 1, spanBars: spanBars);
  }

  bool get _isValid {
    final candidate = _candidate;
    return candidate != null &&
        isValidBlockPlacement(
          section: widget.section,
          lane: widget.lane,
          candidate: candidate,
          melodyBars: widget.melodyBars,
        );
  }

  String _validationMessage() {
    final startBar = _startBar;
    final spanBars = _spanBars;
    if (startBar == null ||
        startBar < 1 ||
        startBar > widget.section.lengthBars) {
      return 'Choose a start bar from 1 to ${widget.section.lengthBars}.';
    }
    if (spanBars == null || spanBars < 1) {
      return 'Placement must be at least 1 bar long.';
    }
    final candidate = _candidate!;
    if (candidate.endBar > widget.section.lengthBars) {
      return 'The block must end by bar ${widget.section.lengthBars}.';
    }
    final melodyBars = widget.melodyBars;
    if (melodyBars != null &&
        candidate.spanBars != widget.block.spanBars &&
        candidate.spanBars > melodyBars) {
      return 'Melody is $melodyBars ${melodyBars == 1 ? 'bar' : 'bars'} '
          'long. Resize the placement to $melodyBars '
          '${melodyBars == 1 ? 'bar' : 'bars'} or fewer.';
    }
    if (blocksOverlap(widget.lane.blocks, candidate)) {
      return 'This placement overlaps another block in the lane.';
    }
    if (!_isValid) {
      return 'This placement conflicts with automatic repeats. Adjust the lane repeat first.';
    }
    return '';
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: StudioPalette.of(context).dialogBg,
      title: const Text('Adjust melody placement'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: TextField(
                  key: const Key('melodyPlacementStartBar'),
                  controller: _startBarController,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: const InputDecoration(
                    labelText: 'Start bar',
                    helperText: '1-based',
                  ),
                  onChanged: (_) => setState(() {}),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextField(
                  key: const Key('melodyPlacementSpanBars'),
                  controller: _spanBarsController,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: const InputDecoration(labelText: 'Length (bars)'),
                  onChanged: (_) => setState(() {}),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: Text(
              _validationMessage(),
              style: TextStyle(
                color: _isValid
                    ? StudioPalette.of(context).textSecondary
                    : StudioPalette.of(context).orange,
                fontSize: 12,
              ),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const Key('applyMelodyPlacement'),
          onPressed: _isValid
              ? () {
                  final candidate = _candidate!;
                  widget.onApply(candidate.startBar, candidate.spanBars);
                  Navigator.of(context).pop();
                }
              : null,
          child: const Text('Apply'),
        ),
      ],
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
    // Playback gates a stroke at half a beat, or at the next one.
    final gate = math.max(1, beatTicks ~/ 2);
    return ref.watch(
      songwriterTickInBarProvider.select((tickInBar) {
        final tick =
            ((localBar - originBar) * measureTicks + tickInBar) %
            pattern.lengthTicks;
        int? stroke;
        for (final event in pattern.events) {
          if (event.tick <= tick &&
              tick < event.tick + gate &&
              event.tick > (stroke ?? -1)) {
            stroke = event.tick;
          }
        }
        return stroke;
      }),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = StudioPalette.of(context);
    final ringing = _ringingStroke(ref);
    final lengthTicks = pattern.lengthTicks < 1 ? 1 : pattern.lengthTicks;
    final events = pattern.events.asMap().entries.toList()
      ..sort((a, b) {
        final tickOrder = a.value.tick.compareTo(b.value.tick);
        return tickOrder == 0 ? a.key.compareTo(b.key) : tickOrder;
      });
    final eventDescription = events.isEmpty
        ? 'no strum events'
        : events
              .map(
                (entry) =>
                    '${entry.value.direction == GuitarStrumDirection.down ? 'down' : 'up'} at tick ${entry.value.tick}',
              )
              .join(', ');
    return Semantics(
      key: Key('strumPatternPreview_${pattern.id}'),
      label: 'Ordered strum preview: $eventDescription',
      child: ExcludeSemantics(
        child: SizedBox(
          height: 26,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final availableWidth = constraints.maxWidth;
              return Stack(
                clipBehavior: Clip.hardEdge,
                children: [
                  Positioned.fill(
                    child: CustomPaint(
                      painter: _PatternTickGridPainter(
                        lengthTicks: lengthTicks,
                        beatTicks: beatTicks,
                        color: StudioPalette.of(context).textMuted,
                      ),
                    ),
                  ),
                  for (final entry in events)
                    Positioned(
                      left: _strumEventX(
                        entry.value.tick,
                        lengthTicks,
                        availableWidth,
                      ),
                      top: 0,
                      bottom: 0,
                      child: Icon(
                        entry.value.direction == GuitarStrumDirection.down
                            ? Icons.arrow_downward_rounded
                            : Icons.arrow_upward_rounded,
                        // Bigger as well as brighter, so the cue is not colour
                        // alone.
                        size: entry.value.tick == ringing ? 20 : 14,
                        color: entry.value.tick == ringing
                            ? palette.orange
                            : palette.isStudio
                            ? palette.sky
                            : palette.emerald,
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  double _strumEventX(int tick, int lengthTicks, double width) {
    final safeWidth = width > 16 ? width - 16 : 0;
    final safeTick = tick.clamp(0, lengthTicks);
    return (safeWidth * safeTick / lengthTicks)
        .clamp(0.0, safeWidth)
        .toDouble();
  }
}

class _PatternTickGridPainter extends CustomPainter {
  const _PatternTickGridPainter({
    required this.lengthTicks,
    required this.beatTicks,
    required this.color,
  });

  final Color color;
  final int lengthTicks;
  final int beatTicks;

  @override
  void paint(Canvas canvas, Size size) {
    final line = Paint()
      ..color = color.withValues(alpha: 0.38)
      ..strokeWidth = 1;
    final ticksPerBeat = beatTicks < 1 ? 1 : beatTicks;
    final beatCount = (lengthTicks + ticksPerBeat - 1) ~/ ticksPerBeat;
    final lineStride = beatCount > 16 ? (beatCount / 16).ceil() : 1;
    for (var beat = 0; beat <= beatCount; beat += lineStride) {
      final tick = (beat * ticksPerBeat).clamp(0, lengthTicks);
      final x = size.width * tick / lengthTicks;
      canvas.drawLine(Offset(x, 3), Offset(x, size.height - 3), line);
    }
  }

  @override
  bool shouldRepaint(_PatternTickGridPainter oldDelegate) =>
      lengthTicks != oldDelegate.lengthTicks ||
      beatTicks != oldDelegate.beatTicks ||
      color != oldDelegate.color;
}

class _AddSectionRule extends StatelessWidget {
  const _AddSectionRule({super.key, required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(
          children: [
            Expanded(
              child: Container(
                height: 1,
                color: StudioPalette.of(context).glassBorder,
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                children: [
                  Icon(
                    Icons.add_rounded,
                    size: 16,
                    color: StudioPalette.of(context).sky,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    'Add section',
                    style: TextStyle(
                      color: StudioPalette.of(context).sky,
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.8,
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: Container(
                height: 1,
                color: StudioPalette.of(context).glassBorder,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FlowStart extends StatelessWidget {
  const _FlowStart({super.key, required this.onAdd, required this.onImport});

  final VoidCallback onAdd;
  final VoidCallback onImport;

  @override
  Widget build(BuildContext context) {
    final palette = StudioPalette.of(context);
    return LayoutBuilder(
      builder: (context, bounds) {
        final sideBySide = bounds.maxWidth > 600 && bounds.maxHeight < 440;
        final wide = bounds.maxWidth >= 920;
        final message = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'WRITER',
              style: TextStyle(
                letterSpacing: 1.6,
                color: palette.sky,
                fontWeight: FontWeight.w800,
                fontSize: 12,
              ),
            ),
            const SizedBox(height: 10),
            Text(
              'Start a song',
              style: TextStyle(
                fontSize: wide
                    ? 44
                    : sideBySide
                    ? 26
                    : 33,
                fontWeight: FontWeight.w800,
                letterSpacing: -1.2,
                height: 1.12,
              ),
            ),
            const SizedBox(height: 10),
            Text(
              'Write a first section or bring in a song you already have.',
              style: TextStyle(
                color: palette.textSecondary,
                fontSize: wide ? 18 : 15,
                height: 1.45,
              ),
            ),
            SizedBox(height: sideBySide ? 16 : 30),
            CustomPaint(
              size: Size(double.infinity, sideBySide ? 60 : 82),
              painter: FlowStaffPainter(palette),
            ),
          ],
        );
        final actions = Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(44, 54),
                side: BorderSide(color: palette.glassBorder),
              ),
              key: const Key('writerEmptyAddSection'),
              onPressed: onAdd,
              icon: const Icon(Icons.add),
              label: const Text('Start an 8-bar section'),
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              key: const Key('writerEmptyImport'),
              style: FilledButton.styleFrom(minimumSize: const Size(44, 54)),
              onPressed: onImport,
              icon: const Icon(Icons.upload_outlined),
              label: const Text('Import a song'),
            ),
            const SizedBox(height: 12),
            Text(
              'Guitar Pro    ·    MIDI    ·    Muzician',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, color: palette.textSecondary),
            ),
          ],
        );
        return Align(
          key: const Key('songwriterEmptyHint'),
          alignment: const Alignment(0, -.15),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(22),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 680),
              child: sideBySide
                  ? Row(
                      children: [
                        Expanded(child: message),
                        const SizedBox(width: 32),
                        Expanded(child: actions),
                      ],
                    )
                  : Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [message, const SizedBox(height: 32), actions],
                    ),
            ),
          ),
        );
      },
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({
    super.key,
    required this.onAddSection,
    required this.onImport,
  });

  final VoidCallback onAddSection;
  final VoidCallback onImport;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: 16,
        vertical: MediaQuery.sizeOf(context).height < 500 ? 4 : 32,
      ),
      child: Column(
        children: [
          Text(
            'Start a song',
            style: TextStyle(
              color: StudioPalette.of(context).textPrimary,
              fontSize: 18,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Write a first section or import Guitar Pro, MIDI or Muzician.',
            style: TextStyle(
              color: StudioPalette.of(context).textMuted,
              fontSize: 13,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 18),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 12,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                key: const Key('writerEmptyAddSection'),
                onPressed: onAddSection,
                icon: const Icon(Icons.add),
                label: const Text('Start an 8-bar section'),
              ),
              FilledButton.icon(
                key: const Key('writerEmptyImport'),
                onPressed: onImport,
                icon: const Icon(Icons.file_upload_outlined),
                label: const Text('Import a song'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

void _openStepper(
  BuildContext context, {
  required String title,
  required int value,
  required int min,
  required ValueChanged<int> onChanged,
}) {
  showStudioDialog<void>(
    context: context,
    builder: (context) => _StepperDialog(
      title: title,
      initial: value,
      min: min,
      onChanged: onChanged,
    ),
  );
}

class _StepperDialog extends StatefulWidget {
  const _StepperDialog({
    required this.title,
    required this.initial,
    required this.min,
    required this.onChanged,
  });
  final String title;
  final int initial;
  final int min;
  final ValueChanged<int> onChanged;
  @override
  State<_StepperDialog> createState() => _StepperDialogState();
}

class _StepperDialogState extends State<_StepperDialog> {
  late int _v = widget.initial;
  void _set(int next) {
    if (next < widget.min) return;
    setState(() => _v = next);
  }

  @override
  Widget build(BuildContext context) {
    return MuzicianDialog(
      title: widget.title,
      content: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          IconBtn(
            key: const Key('stepperMinus'),
            icon: Icons.remove_rounded,
            onTap: () => _set(_v - 1),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Text(
              '$_v',
              style: TextStyle(
                color: StudioPalette.of(context).textPrimary,
                fontSize: 22,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          IconBtn(
            key: const Key('stepperPlus'),
            icon: Icons.add_rounded,
            onTap: () => _set(_v + 1),
          ),
        ],
      ),
      actions: [
        MuzicianDialogButton(
          'Done',
          emphasis: MuzicianDialogEmphasis.primary,
          onPressed: () {
            widget.onChanged(_v);
            Navigator.pop(context);
          },
        ),
      ],
    );
  }
}
