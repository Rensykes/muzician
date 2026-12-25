/// PianoSavePanel – save/load panel for the Piano screen.
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/harmony_lane_instrument.dart';
import '../../models/save_system.dart';
import '../../store/project_config_sync.dart';
import '../../store/piano_store.dart';
import '../../store/save_system_store.dart';
import '../../store/songwriter_store.dart';
import '../../ui/library_sheet.dart';
import '../../ui/save_browser_panel.dart';
import '../../schema/rules/save_system_rules.dart';
import '../../schema/rules/songwriter_rules.dart'
    show isWriterEligibleHarmonySnapshot, isWriterEligibleNativeSelection;
import '../../utils/note_utils.dart';
import '../instrument_shared/harmony_save_edit_dialog.dart';
import '../instrument_shared/linked_edit.dart';
import '../instrument_shared/writer_handoff.dart';

/// A panel that lets the user save and load piano snapshots.
///
/// Only piano saves are shown. Mounting this widget inside a card
/// in the piano screen gives it the correct glassmorphism styling.
class PianoSavePanel extends ConsumerStatefulWidget {
  const PianoSavePanel({
    super.key,
    this.linkedEditSaveId,
    this.onDifferentSaveLoaded,
  });

  final String? linkedEditSaveId;
  final ValueChanged<String>? onDifferentSaveLoaded;

  @override
  ConsumerState<PianoSavePanel> createState() => _PianoSavePanelState();
}

class _PianoSavePanelState extends ConsumerState<PianoSavePanel> {
  String? _linkedEditSaveId;
  String? _linkedEditProjectId;
  bool _editTargetCleared = false;

  @override
  void initState() {
    super.initState();
    _linkedEditSaveId = widget.linkedEditSaveId;
    _linkedEditProjectId = ref.read(saveSystemProvider).selectedProjectId;
  }

  @override
  void didUpdateWidget(covariant PianoSavePanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.linkedEditSaveId != oldWidget.linkedEditSaveId) {
      _linkedEditSaveId = widget.linkedEditSaveId;
      _linkedEditProjectId = ref.read(saveSystemProvider).selectedProjectId;
      _editTargetCleared = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final saveState = ref.watch(saveSystemProvider);
    ref.listen<String?>(
      saveSystemProvider.select((state) => state.selectedProjectId),
      (previous, next) {
        if (_linkedEditSaveId != null && _linkedEditProjectId != next) {
          setState(() {
            _linkedEditSaveId = null;
            _editTargetCleared = true;
          });
        }
      },
    );
    final selectedId = saveState.selectedProjectId;
    final selectedRoot = selectedId == null
        ? null
        : saveState.folders
              .where((folder) => folder.id == selectedId)
              .firstOrNull;
    final selectedProjectRoot =
        selectedRoot != null && isProjectRoot(selectedRoot);
    if (selectedId == null) {
      return const LibraryProjectRequired(
        message: 'Pick a project (or Dump)\nto save and load piano shapes.',
      );
    }
    final editTargetSaveId = _linkedEditSaveId;
    if (editTargetSaveId != null) {
      ref.listen<bool>(
        saveSystemProvider.select(
          (state) => getWriterLinksForSave(
            state,
            selectedId,
            editTargetSaveId,
          ).isNotEmpty,
        ),
        (previous, hasWriterLink) {
          if (!hasWriterLink && _linkedEditSaveId == editTargetSaveId) {
            setState(() {
              _linkedEditSaveId = null;
              _editTargetCleared = true;
            });
          }
        },
      );
    }
    final editSave = _editTargetCleared || _linkedEditSaveId == null
        ? null
        : resolveSaveInProject(saveState, selectedId, _linkedEditSaveId!);
    final editTargetIsLinked =
        _linkedEditSaveId != null &&
        getWriterLinksForSave(
          saveState,
          selectedId,
          _linkedEditSaveId!,
        ).isNotEmpty;
    final linkedEditEntry =
        editTargetIsLinked && _pianoSnapshotFor(editSave?.snapshot) != null
        ? editSave
        : null;
    return SaveBrowserPanel(
      banner: linkedEditEntry == null
          ? null
          : harmonyLinkedSaveButton(
              saveName: linkedEditEntry.name,
              onPressed: () => _updateLinkedSave(context, linkedEditEntry),
            ),
      rootFolderId: selectedId,
      instrumentFilter: 'piano',
      onRenameLinkedSave: (saveId, name) => ref
          .read(songwriterProvider.notifier)
          .renameLinkedSave(saveId: saveId, name: name),
      captureSnapshot: () => pianoBinding.captureSnapshot(ref),
      onLoad: (snap) => _loadSnapshot(ref, snap),
      onLoadSaveId: _onSaveLoaded,
      canUseInWriter: (save) =>
          selectedProjectRoot &&
          (save.snapshot is HarmonyChordSnapshot
              ? isWriterEligibleHarmonySnapshot(
                  save.snapshot as HarmonyChordSnapshot,
                )
              : isWriterEligibleNativeSelection(save.snapshot)) &&
          _pianoSnapshotFor(save.snapshot) != null &&
          isFolderInProject(saveState.folders, save.folderId, selectedId),
      onUseInWriter: (save) => startWriterHandoff(
        context: context,
        ref: ref,
        binding: pianoBinding,
        chordResults: const [],
        // The notice shows on the screen below the Library.
        onAdded: () => LibrarySheetScope.maybeOf(context)?.close(),
        reuseSave: save,
      ),
    );
  }

  void _onSaveLoaded(String saveId) {
    if (_linkedEditSaveId != null && saveId != _linkedEditSaveId) {
      setState(() {
        _linkedEditSaveId = null;
        _editTargetCleared = true;
      });
    }
    widget.onDifferentSaveLoaded?.call(saveId);
  }

  Future<void> _updateLinkedSave(BuildContext context, SaveEntry entry) async {
    final result = await updateLinkedSave(
      context,
      ref,
      binding: pianoBinding,
      entry: entry,
    );
    if (result == null || !context.mounted) return;
    final copyId = result.copyId;
    if (copyId != null && mounted) {
      setState(() {
        _linkedEditSaveId = null;
        _editTargetCleared = true;
      });
      widget.onDifferentSaveLoaded?.call(copyId);
    }
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(result.message)));
    // The message shows on the screen below the Library.
    LibrarySheetScope.maybeOf(context)?.close();
  }

  /// Restores piano state from a snapshot.
  void _loadSnapshot(WidgetRef ref, InstrumentSnapshot snap) {
    loadPianoSnapshot(ref, snap);
  }
}

/// Loads all Piano and picker state from a canonical snapshot.
void loadPianoSnapshot(WidgetRef ref, InstrumentSnapshot snapshot) {
  final pianoSnapshot = _pianoSnapshotFor(snapshot);
  if (pianoSnapshot == null) return;

  final selectedFolder = ref.read(selectedProjectProvider);
  final isProject = selectedFolder?.kind == SaveFolderKind.project;
  final projectKey = isProject ? ref.read(activeProjectKeyProvider) : null;
  ref.read(pianoProvider.notifier).loadSnapshot(pianoSnapshot);
  if (pianoSnapshot.pendingChord != null) {
    ref.read(pianoPendingChordProvider.notifier).state = (
      root: pianoSnapshot.pendingChord!.root,
      quality: pianoSnapshot.pendingChord!.quality,
    );
    ref.read(pianoChordCommittedProvider.notifier).state = true;
  } else {
    ref.read(pianoPendingChordProvider.notifier).state = null;
    ref.read(pianoChordCommittedProvider.notifier).state = false;
  }

  if (isProject) {
    final notes = projectKey == null
        ? const <String>[]
        : getScaleNotes(projectKey.root, projectKey.scaleName);
    ref.read(pianoProvider.notifier).setHighlightedNotes(notes);
    ref.read(pianoActiveScaleProvider.notifier).state = projectKey;
    ref.read(pianoPendingScaleProvider.notifier).state = null;
  } else if (pianoSnapshot.pendingScale != null) {
    ref.read(pianoPendingScaleProvider.notifier).state = (
      root: pianoSnapshot.pendingScale!.root,
      scaleName: pianoSnapshot.pendingScale!.scaleName,
    );
    ref.read(pianoActiveScaleProvider.notifier).state = (
      root: pianoSnapshot.pendingScale!.root,
      scaleName: pianoSnapshot.pendingScale!.scaleName,
    );
  } else {
    ref.read(pianoPendingScaleProvider.notifier).state = null;
    ref.read(pianoActiveScaleProvider.notifier).state = null;
  }
  if (pianoSnapshot.selectedKeys.isNotEmpty) {
    ref.read(pianoScrollToMidiProvider.notifier).state =
        pianoSnapshot.selectedKeys.first.midiNote;
  }
}

PianoSnapshot? _pianoSnapshotFor(InstrumentSnapshot? snapshot) {
  if (snapshot is PianoSnapshot) return snapshot;
  if (snapshot is HarmonyChordSnapshot &&
      snapshot.harmonyInstrument == HarmonyLaneInstrument.piano &&
      snapshot.instrumentState is PianoSnapshot) {
    return snapshot.instrumentState as PianoSnapshot;
  }
  return null;
}
