/// A Writer section's heading: name, length, repeats, mixer and its menu.
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/songwriter.dart';
import '../../store/songwriter_store.dart';
import '../../theme/studio_theme.dart';
import '../../ui/core/muzician_dialog.dart';
import 'songwriter_mixer_sheet.dart';
import 'songwriter_undo.dart';
import '../_mockup_shell.dart';
import 'songwriter_move_bars_dialog.dart';
import 'songwriter_section_ops_dialogs.dart';
import '../../store/songwriter_view_store.dart';
import 'songwriter_add_lane.dart';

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

class SectionHeading extends ConsumerWidget {
  const SectionHeading({super.key, required this.section});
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
                  await addHarmonyLane(context, ref, section.id);
                }
                if (value == 'addDrumLane' ||
                    value == 'addAudioLane' ||
                    value == 'addMelodyLane' ||
                    value == 'addGuitarStrumLane') {
                  addPatternLane(ref, section, value);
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
                ...laneChoices(includeStrum: canAddGuitarStrumLane),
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
