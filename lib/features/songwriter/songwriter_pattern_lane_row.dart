/// A Melody or Guitar Strum lane of a Writer section instance.
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/songwriter.dart';
import '../../models/harmony_lane_instrument.dart';
import '../../schema/rules/songwriter_rules.dart';
import '../../store/save_system_store.dart';
import '../../store/songwriter_playback_store.dart';
import '../../store/songwriter_store.dart';
import '../../store/settings_store.dart';
import 'songwriter_block_preview.dart';
import 'songwriter_playhead.dart';
import '../../theme/studio_theme.dart';
import '../../ui/core/muzician_dialog.dart';
import 'guitar_strum_pattern_sheet.dart';
import 'songwriter_lane_delete_control.dart';
import 'songwriter_melody_pattern_editor.dart';
import 'songwriter_melody_timeline.dart';
import 'songwriter_bar_actions.dart';
import 'songwriter_lane_header.dart';

class PatternLaneRow extends ConsumerWidget {
  const PatternLaneRow({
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
            FollowPart(section, lane, instanceIndex)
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
    final followed = flow && isFollowed(ref, section, lane);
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
                return FlowTrack(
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
