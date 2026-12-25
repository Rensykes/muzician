/// Dialogs that change the tracks of a section or the section itself:
///
/// - **Reorder tracks** — move tracks up/down inside their kind group (the
///   sheet renders fixed kind groups, so within-kind order is what the user
///   sees); every tap is one undo step and persists in the lane `order`.
/// - **Move to section** — move one whole track, placements unchanged, to
///   another existing section; refusals from `laneMoveProblem` print in place
///   and disable the move.
/// - **Merge with next section…** — append the next section's bars to this
///   one; refusals from `sectionMergeProblem` print in place and disable it.
///
/// Successful moves/merges are one undo step, shown through the shared Undo
/// snackbar like "Move bars to new section".
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/songwriter.dart';
import '../../schema/rules/songwriter_section_ops_rules.dart';
import '../../store/songwriter_store.dart';
import '../../theme/studio_theme.dart';
import '../../ui/core/muzician_dialog.dart';
import 'songwriter_track.dart';

/// Every kind, in the order the sheet shows them. A rhythm follows the chord
/// track it plays, so its own order only counts among rhythms.
const _groupOrder = [
  SongLaneKind.harmony,
  SongLaneKind.save,
  SongLaneKind.guitarStrum,
  SongLaneKind.melody,
  SongLaneKind.drum,
  SongLaneKind.audio,
];

List<SongLane> _lanesInOrder(SongSection section) => [
  for (final kind in _groupOrder)
    ...section.lanes.where((lane) => lane.kind == kind),
];

// ── Reorder lanes ──

/// Opens the lane reorder dialog for [sectionId]; lanes move immediately
/// (each tap one undo step) and **Done** closes it.
Future<void> showReorderLanesDialog(
  BuildContext context,
  WidgetRef ref, {
  required String sectionId,
}) {
  return showStudioDialog<void>(
    context: context,
    builder: (_) => _ReorderLanesDialog(sectionId: sectionId),
  );
}

class _ReorderLanesDialog extends ConsumerWidget {
  const _ReorderLanesDialog({required this.sectionId});

  final String sectionId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final section = ref
        .watch(songwriterProvider)
        .sections
        .where((s) => s.id == sectionId)
        .firstOrNull;
    final palette = StudioPalette.of(context);
    return MuzicianDialog(
      title: 'Reorder tracks',
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Tracks are grouped by kind on the sheet, so a track moves '
              'within its own kind. The order is saved with the project.',
              style: TextStyle(color: palette.textSecondary),
            ),
            const SizedBox(height: 8),
            if (section != null)
              for (final lane in _lanesInOrder(section)) ...[
                _ReorderLaneRow(section: section, lane: lane),
                const SizedBox(height: 4),
              ],
          ],
        ),
      ),
      actions: [
        MuzicianDialogButton(
          'Done',
          buttonKey: const Key('reorderLanesDone'),
          emphasis: MuzicianDialogEmphasis.primary,
          onPressed: () => Navigator.of(context).pop(),
        ),
      ],
    );
  }
}

class _ReorderLaneRow extends ConsumerWidget {
  const _ReorderLaneRow({required this.section, required this.lane});

  final SongSection section;
  final SongLane lane;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = StudioPalette.of(context);
    final sameKind = section.lanes.where((l) => l.kind == lane.kind).toList();
    final index = sameKind.indexWhere((l) => l.id == lane.id);
    final notifier = ref.read(songwriterProvider.notifier);
    Widget arrowButton({
      required Key key,
      required IconData icon,
      required String tooltip,
      required bool enabled,
      required VoidCallback onPressed,
    }) => IconButton(
      key: key,
      tooltip: tooltip,
      constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
      padding: EdgeInsets.zero,
      icon: Icon(
        icon,
        size: 20,
        color: enabled
            ? palette.textPrimary
            : palette.textMuted.withValues(alpha: 0.4),
      ),
      onPressed: enabled ? onPressed : null,
    );
    return Row(
      key: Key('reorderLaneRow_${lane.id}'),
      children: [
        Expanded(
          child: Text(
            laneDisplayName(section, lane),
            style: TextStyle(color: palette.textPrimary),
            overflow: TextOverflow.ellipsis,
          ),
        ),
        arrowButton(
          key: Key('reorderLaneUp_${lane.id}'),
          icon: Icons.arrow_upward_rounded,
          tooltip: 'Move track up',
          enabled: index > 0,
          onPressed: () {
            HapticFeedback.lightImpact();
            notifier.moveLaneWithinKind(section.id, lane.id, -1);
          },
        ),
        arrowButton(
          key: Key('reorderLaneDown_${lane.id}'),
          icon: Icons.arrow_downward_rounded,
          tooltip: 'Move track down',
          enabled: index >= 0 && index < sameKind.length - 1,
          onPressed: () {
            HapticFeedback.lightImpact();
            notifier.moveLaneWithinKind(section.id, lane.id, 1);
          },
        ),
      ],
    );
  }
}

// ── Move a track to another section ──

/// Shows the dialog for moving a track of [sectionId] to another section; on
/// Move, applies it through the store and shows the shared Undo snackbar.
/// With [laneId] it asks only for the destination.
Future<void> showMoveLaneToSectionDialog(
  BuildContext context,
  WidgetRef ref, {
  required String sectionId,
  String? laneId,
}) async {
  final moved = await showStudioDialog<bool>(
    context: context,
    builder: (_) => _MoveLaneDialog(sectionId: sectionId, laneId: laneId),
  );
  if (moved != true || !context.mounted) return;
  showTrackUndoSnack(context, ref, 'Track moved to the other section');
}

class _MoveLaneDialog extends ConsumerStatefulWidget {
  const _MoveLaneDialog({required this.sectionId, this.laneId});

  final String sectionId;

  /// The track to move, when the user already chose it.
  final String? laneId;

  @override
  ConsumerState<_MoveLaneDialog> createState() => _MoveLaneDialogState();
}

class _MoveLaneDialogState extends ConsumerState<_MoveLaneDialog> {
  late String? _laneId = widget.laneId;
  String? _targetSectionId;

  SongSection? get _section => ref
      .read(songwriterProvider)
      .sections
      .where((s) => s.id == widget.sectionId)
      .firstOrNull;

  String? _problem(SongwriterProjectSnapshot project) {
    if (_laneId == null || _targetSectionId == null) {
      return 'Choose a track and a destination section.';
    }
    return laneMoveProblem(
      project,
      sourceSectionId: widget.sectionId,
      laneId: _laneId!,
      targetSectionId: _targetSectionId!,
    );
  }

  void _move() {
    final laneId = _laneId;
    final target = _targetSectionId;
    if (laneId == null || target == null) return;
    final project = ref.read(songwriterProvider);
    if (_problem(project) != null) return;
    final moved = ref
        .read(songwriterProvider.notifier)
        .moveLaneToSection(
          sourceSectionId: widget.sectionId,
          laneId: laneId,
          targetSectionId: target,
        );
    if (!mounted) return;
    HapticFeedback.mediumImpact();
    Navigator.of(context).pop(moved);
  }

  @override
  Widget build(BuildContext context) {
    final project = ref.watch(songwriterProvider);
    final section = _section;
    final sections = project.sections;
    final targets = [
      for (var i = 0; i < sections.length; i++)
        if (sections[i].id != widget.sectionId) sections[i],
    ];
    final lanes = section == null ? const <SongLane>[] : _lanesInOrder(section);
    _laneId ??= lanes.firstOrNull?.id;
    _targetSectionId ??= targets.firstOrNull?.id;
    if (_laneId != null &&
        widget.laneId == null &&
        !lanes.any((l) => l.id == _laneId)) {
      _laneId = lanes.firstOrNull?.id;
    }
    if (_targetSectionId != null &&
        !targets.any((s) => s.id == _targetSectionId)) {
      _targetSectionId = targets.firstOrNull?.id;
    }
    final problem = _problem(project);
    final palette = StudioPalette.of(context);
    return MuzicianDialog(
      title: switch (lanes.where((l) => l.id == widget.laneId).firstOrNull) {
        final lane? => 'Move ${laneDisplayName(section!, lane)} to section',
        null => 'Move track to section',
      },
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'The whole track moves, with its blocks at the same bars. '
            'It is added at the end of the destination section.',
            style: TextStyle(color: palette.textSecondary),
          ),
          const SizedBox(height: 16),
          if (section != null && widget.laneId == null) ...[
            DropdownButtonFormField<String>(
              key: const Key('moveLaneLaneField'),
              initialValue: _laneId,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Track'),
              items: [
                for (final lane in lanes)
                  DropdownMenuItem(
                    value: lane.id,
                    child: Text(
                      laneDisplayName(section, lane),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: (value) => setState(() => _laneId = value),
            ),
            const SizedBox(height: 12),
          ],
          DropdownButtonFormField<String>(
            key: const Key('moveLaneTargetField'),
            initialValue: _targetSectionId,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Destination'),
            items: [
              for (final target in targets)
                DropdownMenuItem(
                  value: target.id,
                  child: Text(
                    sectionDisplayName(
                      target,
                      sections.indexWhere((s) => s.id == target.id),
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
            onChanged: (value) => setState(() => _targetSectionId = value),
          ),
          if (problem != null) ...[
            const SizedBox(height: 12),
            Text(
              problem,
              key: const Key('moveLaneProblem'),
              style: TextStyle(color: palette.red),
            ),
          ],
        ],
      ),
      actions: [
        MuzicianDialogButton(
          'Cancel',
          buttonKey: const Key('moveLaneCancel'),
          onPressed: () => Navigator.of(context).pop(false),
        ),
        MuzicianDialogButton(
          'Move track',
          buttonKey: const Key('moveLaneConfirm'),
          emphasis: MuzicianDialogEmphasis.primary,
          onPressed: problem == null ? _move : null,
        ),
      ],
    );
  }
}

// ── Merge with next section ──

/// Shows the confirmation for merging [sectionId] with the next section;
/// the refusal reason prints in place and disables Merge.
Future<void> showMergeSectionWithNextDialog(
  BuildContext context,
  WidgetRef ref, {
  required String sectionId,
}) async {
  final merged = await showStudioDialog<bool>(
    context: context,
    builder: (_) => _MergeSectionDialog(sectionId: sectionId),
  );
  if (merged != true || !context.mounted) return;
  showTrackUndoSnack(context, ref, 'Sections merged');
}

class _MergeSectionDialog extends ConsumerWidget {
  const _MergeSectionDialog({required this.sectionId});

  final String sectionId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final project = ref.watch(songwriterProvider);
    final index = project.sections.indexWhere((s) => s.id == sectionId);
    final first = index >= 0 ? project.sections[index] : null;
    final second = index >= 0 && index + 1 < project.sections.length
        ? project.sections[index + 1]
        : null;
    final problem = sectionMergeProblem(project, sectionId);
    final palette = StudioPalette.of(context);
    final losesLyrics =
        second != null && second.lyrics.any((l) => l.trim().isNotEmpty);
    return MuzicianDialog(
      title: 'Merge with next section',
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            first == null || second == null
                ? 'The next section\u2019s bars are appended to this one '
                      'and it is removed. One Undo step restores both.'
                : '"${sectionDisplayName(second, index + 1)}" (${second.lengthBars} '
                      'bars) is appended to '
                      '"${sectionDisplayName(first, index)}" and removed. Tracks '
                      'with the same kind, name and settings fuse into one; '
                      'the others pass over as their own tracks. This '
                      'section keeps its repeat count and its section '
                      'lyrics.',
            style: TextStyle(color: palette.textSecondary),
          ),
          if (losesLyrics) ...[
            const SizedBox(height: 8),
            Text(
              'Note: the next section\u2019s own section lyrics are not '
              'kept \u2014 only this section\u2019s are.',
              key: const Key('mergeSectionLyricsNote'),
              style: TextStyle(color: palette.textSecondary),
            ),
          ],
          if (problem != null) ...[
            const SizedBox(height: 12),
            Text(
              problem,
              key: const Key('mergeSectionProblem'),
              style: TextStyle(color: palette.red),
            ),
          ],
        ],
      ),
      actions: [
        MuzicianDialogButton(
          'Cancel',
          buttonKey: const Key('mergeSectionCancel'),
          onPressed: () => Navigator.of(context).pop(false),
        ),
        MuzicianDialogButton(
          'Merge sections',
          buttonKey: const Key('mergeSectionConfirm'),
          emphasis: MuzicianDialogEmphasis.primary,
          onPressed: problem == null
              ? () {
                  final ok = ref
                      .read(songwriterProvider.notifier)
                      .mergeSectionWithNext(sectionId);
                  HapticFeedback.mediumImpact();
                  Navigator.of(context).pop(ok);
                }
              : null,
        ),
      ],
    );
  }
}
