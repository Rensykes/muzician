/// PianoRollSavePanel – the Library of the Piano Roll screen.
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/project_config.dart';
import '../../models/save_system.dart';
import '../../schema/rules/roll_handoff_rules.dart';
import '../../schema/rules/save_system_rules.dart';
import '../../store/piano_roll_store.dart';
import '../../store/save_system_store.dart';
import '../../ui/library_sheet.dart';
import '../../ui/save_browser_panel.dart';
import 'piano_roll_writer_handoff.dart';

/// A panel that lets the user save and load piano roll snapshots, and add one
/// to the song without loading it.
///
/// Only piano roll saves are shown. Mounting this widget inside a card
/// in the piano roll screen gives it the correct glassmorphism styling.
class PianoRollSavePanel extends ConsumerWidget {
  const PianoRollSavePanel({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final saveState = ref.watch(saveSystemProvider);
    final selectedId = saveState.selectedProjectId;
    if (selectedId == null) {
      return const LibraryProjectRequired(
        message:
            'Pick a project (or Dump)\nto save and load piano-roll snapshots.',
      );
    }
    return SaveBrowserPanel(
      rootFolderId: selectedId,
      instrumentFilter: 'piano_roll',
      captureSnapshot: () => _captureSnapshot(ref),
      onLoad: (snap) => _loadSnapshot(ref, snap),
      canUseInWriter: (save) {
        final root = saveState.folders
            .where((folder) => folder.id == selectedId)
            .firstOrNull;
        final snapshot = save.snapshot;
        return root != null &&
            isProjectRoot(root) &&
            snapshot is PianoRollSnapshot &&
            rollPhraseProblem(rollFromSnapshot(snapshot)) == null &&
            isFolderInProject(saveState.folders, save.folderId, selectedId);
      },
      onUseInWriter: (save) => startRollHandoff(
        context: context,
        ref: ref,
        // The notice shows on the screen below the Library.
        onAdded: () => LibrarySheetScope.maybeOf(context)?.close(),
        reuseSave: save,
      ),
    );
  }

  /// Builds a [PianoRollSnapshot] from the current store state.
  PianoRollSnapshot _captureSnapshot(WidgetRef ref) {
    final prState = ref.read(pianoRollProvider);
    final activeScale = ref.read(pianoRollActiveScaleProvider);

    return PianoRollSnapshot(
      tempo: prState.config.tempo,
      key: prState.config.key,
      numerator: prState.config.timeSignature.beatsPerMeasure,
      denominator: prState.config.timeSignature.beatUnit,
      totalMeasures: prState.config.totalMeasures,
      notes: prState.notes
          .map(
            (n) => <String, dynamic>{
              'midiNote': n.midiNote,
              'startTick': n.startTick,
              'durationTicks': n.durationTicks,
            },
          )
          .toList(),
      pitchRangeStart: prState.pitchRangeStart,
      pitchRangeEnd: prState.pitchRangeEnd,
      selectedColumnTick: prState.selectedColumnTick,
      snapTicks: prState.snapTicks,
      highlightedNotes: List<String>.from(prState.highlightedNotes),
      sound: prState.sound,
      pendingScale: activeScale != null
          ? PendingScale(
              root: activeScale.root,
              scaleName: activeScale.scaleName,
            )
          : null,
    );
  }

  /// Restores piano roll state from a snapshot.
  void _loadSnapshot(WidgetRef ref, InstrumentSnapshot snap) {
    if (snap is! PianoRollSnapshot) return;
    final folder = ref.read(selectedProjectProvider);
    final projectConfig = folder?.kind == SaveFolderKind.project
        ? folder!.projectConfig ?? const ProjectConfig()
        : null;
    ref
        .read(pianoRollProvider.notifier)
        .loadSnapshot(snap, projectConfig: projectConfig);
  }
}
