/// The Writer's ••• menu.
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/songwriter.dart';
import '../../schema/rules/save_system_rules.dart';
import '../../store/save_system_store.dart';
import '../../store/settings_store.dart';
import '../../store/songwriter_store.dart';
import '../../store/songwriter_view_store.dart';
import '../../ui/action_sheet.dart';
import 'songwriter_mixer_sheet.dart';

/// Opens the actions of the song. What the header shows as a button is not
/// repeated here; [showRedo] is for a header too narrow for its Redo.
void showWriterMenu(
  BuildContext context,
  WidgetRef ref, {
  required String title,
  required String subtitle,
  required bool showRedo,
  required VoidCallback onSaveVersion,
  required VoidCallback onOpenVersions,
  required VoidCallback onProjectSettings,
  required VoidCallback onReorderSections,
  required VoidCallback onStartTour,
}) {
  final notifier = ref.read(songwriterProvider.notifier);
  final sectionIds = [
    for (final section in ref.read(songwriterProvider).sections) section.id,
  ];
  final view = ref.read(writerCollapsedSectionsProvider.notifier);
  final allCollapsed =
      sectionIds.isNotEmpty &&
      ref.read(writerCollapsedSectionsProvider).containsAll(sectionIds);
  final versions = _versionCount(ref);
  showActionSheet(
    context: context,
    title: title,
    subtitle: subtitle,
    groups: [
      if (showRedo)
        SheetActionGroup([
          SheetAction(
            key: const Key('writerMenuTile_redo'),
            label: 'Redo',
            icon: Icons.redo_rounded,
            disabledReason: notifier.canRedo ? null : 'Nothing to redo',
            onTap: notifier.redo,
          ),
        ]),
      SheetActionGroup([
        SheetAction(
          key: const Key('writerMenuTile_save_version'),
          label: 'Save version',
          icon: Icons.save_alt_rounded,
          onTap: onSaveVersion,
        ),
        SheetAction(
          key: const Key('writerMenuTile_versions'),
          label: 'Versions',
          icon: Icons.history,
          value: versions == 0 ? null : '$versions saved',
          onTap: onOpenVersions,
        ),
      ], title: 'Versions'),
      SheetActionGroup([
        SheetAction(
          key: const Key('writerMenuTile_mixer'),
          label: 'Mixer',
          icon: Icons.equalizer,
          disabledReason: sectionIds.isEmpty ? 'No sections yet' : null,
          onTap: () => showSongwriterMixerSheet(context),
        ),
        SheetAction(
          key: const Key('writerMenuTile_project_settings'),
          label: 'Project settings…',
          icon: Icons.tune_rounded,
          onTap: onProjectSettings,
        ),
        SheetAction(
          key: const Key('writerMenuTile_reorder_sections'),
          label: 'Reorder sections…',
          icon: Icons.reorder_rounded,
          disabledReason: sectionIds.length < 2
              ? 'Needs 2 sections or more'
              : null,
          onTap: onReorderSections,
        ),
      ], title: 'Song'),
      SheetActionGroup([
        SheetAction(
          key: const Key('writerMenuTile_collapse_sections'),
          label: allCollapsed ? 'Expand all sections' : 'Collapse all sections',
          icon: allCollapsed ? Icons.unfold_more : Icons.unfold_less,
          disabledReason: sectionIds.isEmpty ? 'No sections yet' : null,
          onTap: allCollapsed
              ? view.expandAll
              : () => view.collapseAll(sectionIds),
        ),
        SheetAction.toggle(
          key: const Key('writerMenuTile_metronome'),
          label: 'Metronome',
          icon: Icons.timer_outlined,
          value: ref.read(settingsProvider).metronomeEnabled,
          onChanged: ref.read(settingsProvider.notifier).setMetronomeEnabled,
        ),
        SheetAction(
          key: const Key('writerMenuTile_tour'),
          label: 'Writer tour',
          icon: Icons.help_outline_rounded,
          onTap: onStartTour,
        ),
      ], title: 'View'),
    ],
  );
}

int _versionCount(WidgetRef ref) {
  final state = ref.read(saveSystemProvider);
  final projectId = state.selectedProjectId;
  if (projectId == null) return 0;
  return state.saves
      .where(
        (save) =>
            save.snapshot is SongwriterProjectSnapshot &&
            isFolderInProject(state.folders, save.folderId, projectId),
      )
      .length;
}
