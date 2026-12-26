/// A Writer section's heading: name, length, repeats, mixer and the sheet with
/// its other actions.
library;

import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/songwriter.dart';
import '../../schema/rules/songwriter_playback_rules.dart'
    show sectionBarGlobalTick;
import '../../schema/rules/songwriter_section_ops_rules.dart'
    show sectionMergeProblem;
import '../../store/songwriter_playback_store.dart';
import '../../store/songwriter_store.dart';
import '../../theme/studio_theme.dart';
import '../../ui/action_sheet.dart';
import '../../ui/core/muzician_dialog.dart';
import 'songwriter_mixer_sheet.dart';
import 'songwriter_undo.dart';
import '../_mockup_shell.dart';
import 'songwriter_move_bars_dialog.dart';
import 'songwriter_section_ops_dialogs.dart';
import '../../store/songwriter_view_store.dart';
import 'songwriter_add_lane.dart';

class SectionHeading extends ConsumerWidget {
  const SectionHeading({super.key, required this.section});
  final SongSection section;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final notifier = ref.read(songwriterProvider.notifier);
    final palette = StudioPalette.of(context);
    final size = MediaQuery.sizeOf(context);
    final title = sectionTitle(section);
    final largeText = MediaQuery.textScalerOf(context).scale(14) >= 19;
    final quiet = TextButton.styleFrom(
      foregroundColor: palette.textSecondary,
      minimumSize: const Size(44, 44),
      padding: const EdgeInsets.symmetric(horizontal: 4),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
      textStyle: TextStyle(
        fontFamily: palette.fontFamily,
        fontSize: 14,
        fontWeight: FontWeight.w600,
      ),
    );
    final name = Expanded(
      child: _SectionName(
        section: section,
        minHeight: size.height < 500 ? 44 : 56,
      ),
    );
    final length = [
      TextButton(
        key: Key('barsPill_${section.id}'),
        style: quiet,
        child: Text(_bars(section)),
        onPressed: () => _openStepper(
          context,
          title: 'Bars',
          value: section.lengthBars,
          onChanged: (v) => notifier.setSectionLength(section.id, v),
        ),
      ),
      // Always visible: ×N plays the section as N verses.
      TextButton(
        key: Key('repeatPill_${section.id}'),
        style: quiet,
        child: Text(
          '×${section.repeat}',
          semanticsLabel: 'Verses: ${section.repeat}',
        ),
        onPressed: () => _openStepper(
          context,
          title: 'Verses',
          value: section.repeat,
          onChanged: (v) => notifier.setSectionRepeat(section.id, v),
        ),
      ),
    ];
    void openMixer() => showSongwriterMixerSheet(
      context,
      sectionId: section.id,
      title: 'Mixer — $title',
    );
    final actions = [
      if (size.width < 600)
        IconButton(
          key: Key('sectionMixer_${section.id}'),
          tooltip: 'Mixer',
          style: _iconStyle,
          color: palette.textSecondary,
          icon: const Icon(Icons.equalizer, size: 20),
          onPressed: openMixer,
        )
      else
        TextButton.icon(
          key: Key('sectionMixer_${section.id}'),
          style: quiet,
          icon: const Icon(Icons.equalizer, size: 18),
          label: const Text('Mixer'),
          onPressed: openMixer,
        ),
      IconButton(
        key: Key('sheetSectionMenu_${section.id}'),
        tooltip: 'Actions for $title',
        style: _iconStyle,
        color: palette.textPrimary,
        icon: const Icon(Icons.more_horiz, size: 22),
        onPressed: () => unawaited(_showSectionSheet(context, ref, section)),
      ),
    ];
    // Large text takes the room of the name: the numbers go below it.
    if (largeText && size.width < 600) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(children: [name, ...actions]),
          Row(children: length),
        ],
      );
    }
    return Row(children: [name, ...length, ...actions]);
  }

  static final _iconStyle = IconButton.styleFrom(
    fixedSize: const Size(44, 44),
    minimumSize: const Size(44, 44),
    padding: EdgeInsets.zero,
    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
  );
}

String _bars(SongSection section) =>
    section.lengthBars == 1 ? '1 bar' : '${section.lengthBars} bars';

/// The section's name, which folds and unfolds the section.
class _SectionName extends ConsumerWidget {
  const _SectionName({required this.section, required this.minHeight});
  final SongSection section;
  final double minHeight;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = StudioPalette.of(context);
    final collapsed = ref.watch(
      writerCollapsedSectionsProvider.select((ids) => ids.contains(section.id)),
    );
    return Semantics(
      button: true,
      expanded: !collapsed,
      child: GestureDetector(
        key: Key('writerSectionFold_${section.id}'),
        behavior: HitTestBehavior.opaque,
        onTap: () => ref
            .read(writerCollapsedSectionsProvider.notifier)
            .toggle(section.id),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: minHeight),
          child: Row(
            children: [
              Flexible(
                child: Text(
                  sectionTitle(section),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: palette.textPrimary,
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -.6,
                  ),
                ),
              ),
              Icon(
                collapsed ? Icons.expand_more : Icons.expand_less,
                size: 17,
                color: palette.textSecondary,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

Future<void> _showSectionSheet(
  BuildContext context,
  WidgetRef ref,
  SongSection section,
) {
  final notifier = ref.read(songwriterProvider.notifier);
  final project = ref.read(songwriterProvider);
  final id = section.id;
  final index = project.sections.indexWhere((s) => s.id == id);
  final isFirst = index <= 0;
  final isLast = index == project.sections.length - 1;
  final tracks = section.lanes.length;
  return showActionSheet(
    context: context,
    title: sectionTitle(section),
    subtitle:
        '${_bars(section)} · ×${section.repeat} · '
        '$tracks ${tracks == 1 ? 'track' : 'tracks'}',
    primary: [
      SheetAction(
        key: Key('playSection_$id'),
        label: 'Play from here',
        icon: Icons.play_arrow_outlined,
        onTap: () => _playSection(ref, id),
      ),
      SheetAction(
        key: Key('sectionAddTrack_$id'),
        label: 'Add track',
        icon: Icons.add,
        onTap: () => unawaited(showAddTrackSheet(context, ref, section)),
      ),
    ],
    groups: [
      SheetActionGroup([
        SheetAction(
          key: Key('renameSection_$id'),
          label: 'Rename…',
          icon: Icons.edit_outlined,
          onTap: () => _editName(context, notifier, section),
        ),
      ]),
      SheetActionGroup([
        SheetAction(
          key: Key('moveSectionUp_$id'),
          label: 'Move up',
          icon: Icons.arrow_upward_rounded,
          disabledReason: isFirst ? 'Already the first section' : null,
          onTap: () => _moveSection(ref, id, down: false),
        ),
        SheetAction(
          key: Key('moveSectionDown_$id'),
          label: 'Move down',
          icon: Icons.arrow_downward_rounded,
          disabledReason: isLast ? 'Already the last section' : null,
          onTap: () => _moveSection(ref, id, down: true),
        ),
        SheetAction(
          key: Key('moveBarsToNewSection_$id'),
          label: 'Move bars to new section…',
          icon: Icons.call_split,
          disabledReason: section.lengthBars < 2
              ? 'Needs 2 bars or more'
              : null,
          onTap: () => unawaited(
            showMoveBarsToNewSectionDialog(context, ref, sectionId: id),
          ),
        ),
        SheetAction(
          key: Key('mergeSectionWithNext_$id'),
          label: 'Merge with next section…',
          icon: Icons.merge_type,
          disabledReason: isLast
              ? 'No section after this one'
              : sectionMergeProblem(
                  project,
                  id,
                  projectDefault: notifier
                      .projectDefaultHarmonyInstrumentForSelectedProject,
                ),
          onTap: () => unawaited(
            showMergeSectionWithNextDialog(context, ref, sectionId: id),
          ),
        ),
      ], title: 'Arrange'),
      SheetActionGroup([
        SheetAction(
          key: Key('removeSection_$id'),
          label: 'Delete section',
          icon: Icons.delete_outline_rounded,
          destructive: true,
          onTap: () => _deleteSection(context, ref, id),
        ),
      ]),
    ],
  );
}

void _playSection(WidgetRef ref, String sectionId) {
  final project = ref.read(songwriterProvider);
  final transport = ref.read(songwriterPlaybackProvider.notifier);
  transport.stopPlayback();
  unawaited(
    transport.startPlayback(
      startTick: sectionBarGlobalTick(
        project.sections,
        project.config,
        sectionId,
        0,
      ),
    ),
  );
}

void _moveSection(WidgetRef ref, String sectionId, {required bool down}) {
  final sections = ref.read(songwriterProvider).sections;
  final index = sections.indexWhere((section) => section.id == sectionId);
  if (index < 0) return;
  // The store takes the list's classic target: past the item when moving down.
  final target = down ? index + 2 : index - 1;
  if (target < 0 || target > sections.length) return;
  ref.read(songwriterProvider.notifier).reorderSections(index, target);
}

void _deleteSection(BuildContext context, WidgetRef ref, String sectionId) {
  if (!ref.read(songwriterProvider).sections.any((s) => s.id == sectionId)) {
    return;
  }
  final notifier = ref.read(songwriterProvider.notifier);
  HapticFeedback.mediumImpact();
  notifier.removeSection(sectionId);
  final revision = notifier.historyRevision;
  showUndoSnack(
    context,
    'Section deleted',
    historyRevision: notifier.historyRevisionListenable,
    expectedRevision: revision,
    onUndo: () => notifier.undo(ifRevision: revision),
  );
}

void _editName(
  BuildContext context,
  SongwriterNotifier notifier,
  SongSection section,
) {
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
        MuzicianDialogButton('Cancel', onPressed: () => Navigator.pop(context)),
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

void _openStepper(
  BuildContext context, {
  required String title,
  required int value,
  required ValueChanged<int> onChanged,
}) {
  showStudioDialog<void>(
    context: context,
    builder: (context) =>
        _StepperDialog(title: title, initial: value, onChanged: onChanged),
  );
}

class _StepperDialog extends StatefulWidget {
  const _StepperDialog({
    required this.title,
    required this.initial,
    required this.onChanged,
  });
  final String title;
  final int initial;
  final ValueChanged<int> onChanged;
  @override
  State<_StepperDialog> createState() => _StepperDialogState();
}

class _StepperDialogState extends State<_StepperDialog> {
  late int _v = widget.initial;
  void _set(int next) {
    if (next < 1) return;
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
