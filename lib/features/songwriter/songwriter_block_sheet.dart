/// The block of a Writer track: its sheet, its editors, and adding, repeating,
/// placing and deleting it.
library;

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/save_system.dart';
import '../../models/songwriter.dart';
import '../../schema/rules/songwriter_name_rules.dart' show rhythmPatternName;
import '../../schema/rules/songwriter_rules.dart';
import '../../store/save_system_store.dart';
import '../../store/songwriter_store.dart';
import '../../theme/studio_theme.dart';
import '../../ui/action_sheet.dart';
import '../../ui/core/muzician_dialog.dart';
import 'drum_pattern_sheet.dart';
import 'guitar_strum_pattern_sheet.dart';
import 'songwriter_audio_clip_sheet.dart';
import 'songwriter_block_preview.dart';
import 'songwriter_melody_pattern_editor.dart';
import 'songwriter_rhythm_sheet.dart';
import 'songwriter_track.dart';

/// What a block holds, and what is wrong with it.
class BlockContent {
  const BlockContent({
    required this.name,
    this.entry,
    this.missing = false,
    this.problem,
    this.detail,
  });

  final String name;

  /// The saved idea the block is linked to.
  final SaveEntry? entry;

  /// The pattern or clip is gone: there is nothing to edit.
  final bool missing;

  /// Why the block cannot be used as it is, or null.
  final String? problem;

  /// How long a melody lasts and what of it the placement plays.
  final String? detail;
}

BlockContent blockContent(
  SongwriterProjectSnapshot project,
  SaveSystemState saves,
  SongLane lane,
  SongBlock block,
) {
  final entry = writerSaveEntryForBlock(saves, block);
  final unlinked = block.saveId != null && entry == null
      ? 'Its saved idea was deleted'
      : null;
  switch (lane.kind) {
    case SongLaneKind.melody:
      final pattern = project.melodyPatterns
          .where((p) => p.id == block.patternId)
          .firstOrNull;
      final problem = pattern == null
          ? 'Its melody is missing'
          : block.saveId == null ||
                isCanonicalMelodyForBlock(entry?.snapshot, block)
          ? null
          : unlinked ?? 'Its saved idea holds something else';
      return BlockContent(
        name: pattern?.name ?? 'Missing pattern',
        entry: entry,
        missing: pattern == null,
        problem: problem,
        detail: pattern == null || problem != null
            ? null
            : 'Duration: '
                  '${_formatMusicDuration(pattern.lengthTicks, project.config)}'
                  ' · ${_melodyPlaybackSummary(melodyBarCount(pattern, project.config.measureTicks), block.spanBars, project.config)}',
      );
    case SongLaneKind.audio:
      final clip = project.audioClips
          .where((c) => c.id == block.audioClipId)
          .firstOrNull;
      final asset = project.audioAssets
          .where((a) => a.id == clip?.assetId)
          .firstOrNull;
      return BlockContent(
        name: entry?.name ?? asset?.sourceLabel ?? 'Clip',
        entry: entry,
        missing: clip == null,
        problem: clip == null ? 'Its clip is missing' : unlinked,
      );
    case _:
      final name = lane.kind == SongLaneKind.drum
          ? project.drumPatterns
                .where((p) => p.id == block.patternId)
                .firstOrNull
                ?.name
          : project.guitarStrumPatterns.any((p) => p.id == block.patternId)
          ? rhythmPatternName(project.guitarStrumPatterns, block.patternId!)
          : null;
      return BlockContent(
        name:
            (lane.kind == SongLaneKind.drum ? entry?.name : null) ??
            name ??
            'Missing pattern',
        entry: entry,
        missing: name == null,
        problem: name == null ? 'Its pattern is missing' : unlinked,
      );
  }
}

/// Opens the editor of what [block] holds.
void editBlock(
  BuildContext context,
  WidgetRef ref, {
  required SongSection section,
  required SongLane lane,
  required SongBlock block,
}) {
  final content = blockContent(
    ref.read(songwriterProvider),
    ref.read(saveSystemProvider),
    lane,
    block,
  );
  if (content.missing) return;
  switch (lane.kind) {
    case SongLaneKind.melody:
      if (content.problem != null) return;
      // The store owns the first-authored-save rule: an empty melody that
      // gains notes expands its eligible one-bar placements, whichever route
      // opened this editor (tile or Edit performance).
      showSongwriterMelodyPatternEditor(
        context: context,
        patternId: block.patternId!,
        source: (sectionId: section.id, laneId: lane.id, blockId: block.id),
      );
    case SongLaneKind.guitarStrum:
      final chords = _rhythmTrack(ref, section, lane);
      showGuitarStrumPatternSheet(
        context: context,
        patternId: block.patternId!,
        track: chords == null
            ? null
            : (sectionId: section.id, laneId: chords.lane.id, wholeSong: false),
      );
    case SongLaneKind.drum:
      showSongwriterDrumPatternSheet(
        context: context,
        patternId: block.patternId!,
        sectionId: section.id,
      );
    case SongLaneKind.audio:
      showSongwriterAudioClipSheet(
        context: context,
        sectionId: section.id,
        laneId: lane.id,
        clipId: block.audioClipId!,
      );
    case SongLaneKind.harmony || SongLaneKind.save:
      break;
  }
}

/// The chord track that [lane], a Guitar Strum lane, plays now.
SongTrack? _rhythmTrack(WidgetRef ref, SongSection section, SongLane lane) {
  final (currentSection, currentLane) = _current(ref, section, lane);
  if (currentSection == null || currentLane == null) return null;
  final defaultInstrument = ref
      .read(songwriterProvider.notifier)
      .projectDefaultHarmonyInstrumentForSelectedProject;
  final chords = guitarStrumAnchorLane(
    currentSection,
    currentLane,
    projectDefault: defaultInstrument,
  );
  return chords == null
      ? null
      : SongTrack(
          project: ref.read(songwriterProvider),
          section: currentSection,
          lane: chords,
          defaultInstrument: defaultInstrument,
        );
}

/// The actions of one Notes, Drums, Rhythm or Audio block.
Future<void> showBlockSheet(
  BuildContext context,
  WidgetRef ref, {
  required SongSection section,
  required SongLane lane,
  required SongBlock block,
  required int instanceIndex,
  ValueChanged<String>? onEditMelodyPerformance,
}) {
  final content = blockContent(
    ref.read(songwriterProvider),
    ref.read(saveSystemProvider),
    lane,
    block,
  );
  final entry = content.entry;
  final melody = lane.kind == SongLaneKind.melody;
  final audio = lane.kind == SongLaneKind.audio;
  // Drum, strum and audio blocks still open when their saved idea is gone.
  final editProblem = melody || content.missing ? content.problem : null;
  final saveProblem =
      content.problem ?? (entry == null ? 'Not in the Library yet' : null);
  VoidCallback shown(VoidCallback action) =>
      () => context.mounted ? action() : null;

  return showActionSheet(
    context: context,
    title: content.name,
    subtitle: [
      laneNameNow(ref, section, lane),
      blockBars(block),
      ?content.detail,
      if (editProblem == null) ?content.problem,
    ].join(' · '),
    primary: [
      SheetAction(
        key: Key('editMelodyBlock_${block.id}_$instanceIndex'),
        label: 'Edit',
        icon: Icons.edit_note,
        disabledReason: editProblem,
        onTap: shown(
          () => editBlock(
            context,
            ref,
            section: section,
            lane: lane,
            block: block,
          ),
        ),
      ),
      SheetAction(
        key: Key('blockPlayFromHere_${block.id}'),
        label: 'Play from here',
        icon: Icons.play_arrow,
        onTap: shown(
          () => playFromSectionBar(ref, section, block.startBar, instanceIndex),
        ),
      ),
      if (!audio)
        SheetAction(
          key: Key('blockRepeat_${block.id}'),
          label: 'Repeat / reuse…',
          icon: Icons.repeat,
          disabledReason: melody
              ? saveProblem
              : content.missing
              ? content.problem
              : null,
          onTap: shown(
            () => _repeatBlock(
              context,
              ref,
              section: section,
              lane: lane,
              block: block,
            ),
          ),
        ),
    ],
    groups: [
      SheetActionGroup([
        if (!audio)
          SheetAction(
            key: Key('blockPlacement_${block.id}'),
            label: 'Placement…',
            icon: Icons.straighten,
            onTap: shown(
              () => showBlockPlacementDialog(
                context,
                ref,
                section: section,
                lane: lane,
                block: block,
              ),
            ),
          ),
        if (melody && onEditMelodyPerformance != null)
          SheetAction(
            key: Key('blockPerformance_${block.id}'),
            label: 'Edit performance…',
            icon: Icons.open_in_new,
            disabledReason: content.problem,
            onTap: () => onEditMelodyPerformance(block.patternId!),
          ),
        SheetAction(
          key: Key('writerRename_${block.id}'),
          label: 'Rename saved idea…',
          icon: Icons.edit_outlined,
          disabledReason: saveProblem,
          onTap: shown(() => renameWriterBlockSave(context, ref, entry!)),
        ),
        SheetAction(
          key: Key('writerMakeUnique_${block.id}'),
          label: 'Make unique…',
          icon: Icons.copy_all_outlined,
          note: 'A copy of its own: edits here stay here',
          disabledReason: saveProblem,
          onTap: shown(
            () => makeWriterBlockUnique(
              context,
              ref,
              section: section,
              lane: lane,
              block: block,
              entry: entry!,
            ),
          ),
        ),
      ]),
      SheetActionGroup([
        SheetAction(
          key: Key('blockDelete_${block.id}'),
          label: 'Delete block',
          icon: Icons.delete_outline,
          destructive: true,
          onTap: shown(
            () => deleteBlock(
              context,
              ref,
              section: section,
              lane: lane,
              block: block,
            ),
          ),
        ),
      ]),
    ],
  );
}

/// The `•••` beside a block, or a warning in its place; both open its sheet.
class BlockActionsButton extends ConsumerWidget {
  const BlockActionsButton({
    super.key,
    required this.section,
    required this.lane,
    required this.block,
    required this.content,
    required this.instanceIndex,
    this.onEditMelodyPerformance,
  });

  final SongSection section;
  final SongLane lane;
  final SongBlock block;
  final BlockContent content;
  final int instanceIndex;
  final ValueChanged<String>? onEditMelodyPerformance;

  /// Whether a track shows it: the only block of a track is in the track's
  /// sheet, one that needs attention is always marked.
  static bool wanted(SongLane lane, BlockContent content) =>
      lane.blocks.length > 1 || content.problem != null;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = StudioPalette.of(context);
    final broken = content.problem != null;
    return IconButton(
      key: Key(
        broken
            ? 'writerBrokenReference_${block.id}'
            : 'writerBlockActions_${block.id}',
      ),
      tooltip: broken
          ? '${content.problem}: actions for ${content.name}'
          : 'Actions for ${content.name}',
      icon: Icon(
        broken ? Icons.link_off : Icons.more_horiz,
        color: broken ? palette.orange : palette.textPrimary,
      ),
      iconSize: 18,
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints.tightFor(width: 44, height: 44),
      style: IconButton.styleFrom(
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      onPressed: () => showBlockSheet(
        context,
        ref,
        section: section,
        lane: lane,
        block: block,
        instanceIndex: instanceIndex,
        onEditMelodyPerformance: onEditMelodyPerformance,
      ),
    );
  }
}

/// Deletes [block] with an Undo, or says why the store kept it.
void deleteBlock(
  BuildContext context,
  WidgetRef ref, {
  required SongSection section,
  required SongLane lane,
  required SongBlock block,
}) {
  final notifier = ref.read(songwriterProvider.notifier);
  HapticFeedback.lightImpact();
  if (lane.kind == SongLaneKind.audio) {
    notifier.removeAudioBlock(
      sectionId: section.id,
      laneId: lane.id,
      blockId: block.id,
    );
  } else {
    notifier.removeBlock(
      sectionId: section.id,
      laneId: lane.id,
      blockId: block.id,
    );
  }
  final (_, current) = _current(ref, section, lane);
  if (current?.blocks.any((b) => b.id == block.id) ?? false) {
    _say(
      context,
      'This deletion conflicts with automatic repeats. '
      'Lower the track\'s Repeat first.',
    );
    return;
  }
  showTrackUndoSnack(context, ref, 'Block deleted');
}

void _say(BuildContext context, String message) =>
    ScaffoldMessenger.maybeOf(context)
        ?.showSnackBar(SnackBar(content: Text(message)));

(SongSection?, SongLane?) _current(
  WidgetRef ref,
  SongSection section,
  SongLane lane,
) => _find(ref.read(songwriterProvider), section, lane);

(SongSection?, SongLane?) _find(
  SongwriterProjectSnapshot project,
  SongSection section,
  SongLane lane,
) {
  final current = project.sections.where((s) => s.id == section.id).firstOrNull;
  return (current, current?.lanes.where((l) => l.id == lane.id).firstOrNull);
}

/// The bars a block can start on, and how many it can span there.
int _freeBarsAt(SongSection section, SongLane lane, int bar) {
  final taken = {
    if (lane.kind == SongLaneKind.melody)
      for (final occurrence in melodyOccurrences(
        lane: lane,
        sectionLengthBars: section.lengthBars,
      ))
        for (var b = occurrence.startBar; b < occurrence.endBar; b++) b
    else
      for (final block in lane.blocks)
        for (var b = block.startBar; b < block.endBar; b++) b,
  };
  var free = 0;
  while (bar + free < section.lengthBars && !taken.contains(bar + free)) {
    free++;
  }
  return free;
}

/// Fills the empty [bar] of a Notes, Drums or Rhythm lane with a pattern of
/// the project or a new one, which opens in its editor. For the rhythm of a
/// chord track, opens the choice of a rhythm on that bar.
Future<void> addBlockAt(
  BuildContext context,
  WidgetRef ref, {
  required SongSection section,
  required SongLane lane,
  required int bar,
}) async {
  if (_rhythmTrack(ref, section, lane) case final chords?) {
    return showRhythmSheet(context, chords, bars: (from: bar, to: bar + 1));
  }
  final project = ref.read(songwriterProvider);
  final measureTicks = project.config.measureTicks;
  final melody = lane.kind == SongLaneKind.melody;
  bool melodyFits(int spanBars) {
    final (currentSection, currentLane) = _current(ref, section, lane);
    return currentSection != null &&
        currentLane != null &&
        isValidMelodyPlacement(
          section: currentSection,
          lane: currentLane,
          candidate: SongBlock(
            id: '__new_melody__',
            startBar: bar,
            spanBars: spanBars,
          ),
        );
  }

  if (melody && !melodyFits(1)) {
    _say(
      context,
      'This placement conflicts with automatic repeats. '
      'Lower the track\'s Repeat first.',
    );
    return;
  }
  // Whole bars of each pattern, by id.
  final patterns = <String, (String, int)>{
    if (melody)
      for (final p in project.melodyPatterns)
        p.id: (p.name, melodyPlacementBarLimit(p, measureTicks))
    else if (lane.kind == SongLaneKind.drum)
      for (final p in project.drumPatterns)
        p.id: (p.name, (p.lengthTicks / measureTicks).ceil())
    else
      for (final p in project.guitarStrumPatterns)
        p.id: (
          rhythmPatternName(project.guitarStrumPatterns, p.id),
          (p.lengthTicks / measureTicks).ceil(),
        ),
  };

  void place(String patternId, int spanBars) {
    final notifier = ref.read(songwriterProvider.notifier);
    final add = switch (lane.kind) {
      SongLaneKind.melody => notifier.addMelodyBlock,
      SongLaneKind.drum => notifier.addDrumBlock,
      _ => notifier.addGuitarStrumBlock,
    };
    add(
      sectionId: section.id,
      laneId: lane.id,
      patternId: patternId,
      startBar: bar,
      spanBars: spanBars,
    );
  }

  void create() {
    final notifier = ref.read(songwriterProvider.notifier);
    final patternId = notifier.runHistoryGroup(() {
      final id = switch (lane.kind) {
        SongLaneKind.melody => notifier.addMelodyPattern(
          lengthTicks: measureTicks,
        ),
        SongLaneKind.drum => notifier.addDrumPattern(),
        _ => notifier.addGuitarStrumPattern(lengthTicks: measureTicks),
      };
      place(id, 1);
      return id;
    });
    final (_, current) = _current(ref, section, lane);
    final created = current?.blocks
        .where((b) => b.patternId == patternId && b.startBar == bar)
        .firstOrNull;
    if (created == null) return;
    if (melody) {
      showSongwriterMelodyPatternEditor(
        context: context,
        patternId: patternId,
        initialPlacement: SongwriterMelodyInitialPlacement(
          sectionId: section.id,
          laneId: lane.id,
          blockId: created.id,
        ),
      );
    } else {
      editBlock(context, ref, section: section, lane: current!, block: created);
    }
  }

  void reuse(String patternId, int bars) {
    final (currentSection, currentLane) = _current(ref, section, lane);
    if (currentSection == null || currentLane == null) return;
    final free = _freeBarsAt(currentSection, currentLane, bar);
    if (free == 0) return;
    var span = bars.clamp(1, free);
    while (melody && span > 1 && !melodyFits(span)) {
      span--;
    }
    ref
        .read(songwriterProvider.notifier)
        .runHistoryGroup(() => place(patternId, span));
  }

  await showActionSheet(
    context: context,
    title: 'New block',
    subtitle: '${laneNameNow(ref, section, lane)} · bar ${bar + 1}',
    groups: [
      SheetActionGroup([
        SheetAction(
          key: const Key('createWriterPattern'),
          label: 'Create new pattern',
          icon: Icons.add,
          onTap: () => context.mounted ? create() : null,
        ),
      ]),
      if (patterns.isNotEmpty)
        SheetActionGroup([
          for (final MapEntry(key: id, value: (name, bars)) in patterns.entries)
            SheetAction(
              key: Key('reuseWriterPattern_$id'),
              label: name,
              value: bars == 1 ? '1 bar' : '$bars bars',
              onTap: () => context.mounted ? reuse(id, bars) : null,
            ),
        ], title: 'Use existing pattern'),
    ],
  );
}

/// Asks for a free bar and puts the content of [block] there again, linked to
/// the same pattern and saved idea.
Future<void> _repeatBlock(
  BuildContext context,
  WidgetRef ref, {
  required SongSection section,
  required SongLane lane,
  required SongBlock block,
}) async {
  final melody = lane.kind == SongLaneKind.melody;
  final start = await showStudioDialog<int>(
    context: context,
    builder: (dialogContext) => Consumer(
      builder: (context, ref, _) {
        final project = ref.watch(songwriterProvider);
        final saves = ref.watch(saveSystemProvider);
        final (currentSection, currentLane) = _find(project, section, lane);
        final source = currentLane?.blocks
            .where((b) => b.id == block.id)
            .firstOrNull;
        final content = source == null
            ? null
            : blockContent(project, saves, currentLane!, source);
        final canRepeat =
            content != null &&
            !content.missing &&
            (!melody || content.problem == null && content.entry != null);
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
                      final free =
                          currentLane != null &&
                          _freeBarsAt(currentSection!, currentLane, bar) > 0;
                      final valid =
                          canRepeat &&
                          free &&
                          (!melody ||
                              isValidMelodyPlacement(
                                section: currentSection,
                                lane: currentLane,
                                candidate: SongBlock(
                                  id: '__repeat_melody__',
                                  startBar: bar,
                                  spanBars: 1,
                                ),
                              ));
                      return OutlinedButton(
                        key: Key('repeatMelodyBar_$bar'),
                        onPressed: valid
                            ? () => Navigator.of(dialogContext).pop(bar)
                            : null,
                        child: Text(
                          'Bar ${bar + 1}\n${valid
                              ? 'Free'
                              : free
                              ? 'Unavailable'
                              : 'Occupied'}',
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
  final notifier = ref.read(songwriterProvider.notifier);
  if (melody) {
    notifier.repeatMelodyBlock(
      sectionId: section.id,
      laneId: lane.id,
      blockId: block.id,
      startBar: start,
    );
    return;
  }
  final (currentSection, currentLane) = _current(ref, section, lane);
  if (currentSection == null || currentLane == null) return;
  final free = _freeBarsAt(currentSection, currentLane, start);
  if (free == 0) return;
  final add = lane.kind == SongLaneKind.drum
      ? notifier.addDrumBlock
      : notifier.addGuitarStrumBlock;
  add(
    sectionId: section.id,
    laneId: lane.id,
    patternId: block.patternId!,
    startBar: start,
    spanBars: math.min(math.max(1, block.spanBars), free),
  );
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

String _melodyPlaybackSummary(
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

/// Sets [block]'s first bar and length by number.
Future<void> showBlockPlacementDialog(
  BuildContext context,
  WidgetRef ref, {
  required SongSection section,
  required SongLane lane,
  required SongBlock block,
}) => showStudioDialog<void>(
  context: context,
  builder: (context) {
    final project = ref.read(songwriterProvider);
    final pattern = project.melodyPatterns
        .where((candidate) => candidate.id == block.patternId)
        .firstOrNull;
    return _BlockPlacementDialog(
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

class _BlockPlacementDialog extends StatefulWidget {
  const _BlockPlacementDialog({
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
  State<_BlockPlacementDialog> createState() => _BlockPlacementDialogState();
}

class _BlockPlacementDialogState extends State<_BlockPlacementDialog> {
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
      return 'This placement overlaps another block in the track.';
    }
    if (!_isValid) {
      return 'This placement conflicts with automatic repeats. Lower the track\'s Repeat first.';
    }
    return '';
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: StudioPalette.of(context).dialogBg,
      title: const Text('Placement'),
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
