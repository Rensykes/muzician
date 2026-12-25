import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/save_system.dart';
import '../../store/save_system_store.dart';
import '../../store/settings_store.dart';
import '../../utils/note_utils.dart';

/// Combines the user-set active scale (`activeScale*Provider`) and the active
/// project's locked key into the dock-tab label + accent state.
///
/// Priority: project key wins when a project is active and has a key set;
/// otherwise the user-set active scale; otherwise the default "Scale" label
/// with no accent.
({bool hasValue, String label}) resolveScaleDockState(
  WidgetRef ref,
  ({String root, String scaleName})? activeScale,
) {
  final project = ref.watch(selectedProjectProvider);
  final spelling = ref.watch(
    settingsProvider.select((settings) => settings.noteSpelling),
  );
  if (project != null && project.kind == SaveFolderKind.project) {
    final cfg = project.projectConfig;
    if (cfg?.keyRootPc != null && cfg!.keyScaleName != null) {
      final root = chromaticNotes[cfg.keyRootPc!];
      return (
        hasValue: true,
        label:
            '${formatRootChoiceLabel(root, spelling: spelling)} ${cfg.keyScaleName}',
      );
    }
  }
  if (activeScale != null) {
    return (
      hasValue: true,
      label:
          '${formatRootChoiceLabel(activeScale.root, spelling: spelling)} ${activeScale.scaleName}',
    );
  }
  return (hasValue: false, label: 'Scale');
}
