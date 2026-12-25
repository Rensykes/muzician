/// FretboardSavePanel – save/load panel for the Fretboard screen.
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/harmony_lane_instrument.dart';
import '../../models/save_system.dart';
import '../../store/project_config_sync.dart';
import '../../store/fretboard_store.dart';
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

/// A panel that lets the user save and load fretboard snapshots.
///
/// Only fretboard saves are shown. Mounting this widget inside a card
/// in the fretboard screen gives it the correct glassmorphism styling.
class FretboardSavePanel extends ConsumerStatefulWidget {
  const FretboardSavePanel({
    super.key,
    this.linkedEditSaveId,
    this.onDifferentSaveLoaded,
  });

  final String? linkedEditSaveId;
  final ValueChanged<String>? onDifferentSaveLoaded;

  @override
  ConsumerState<FretboardSavePanel> createState() => _FretboardSavePanelState();
}

class _FretboardSavePanelState extends ConsumerState<FretboardSavePanel> {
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
  void didUpdateWidget(covariant FretboardSavePanel oldWidget) {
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
        message: 'Pick a project (or Dump)\nto save and load fretboard shapes.',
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
        editTargetIsLinked && _fretboardSnapshotFor(editSave?.snapshot) != null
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
      instrumentFilter: 'fretboard',
      onRenameLinkedSave: (saveId, name) => ref
          .read(songwriterProvider.notifier)
          .renameLinkedSave(saveId: saveId, name: name),
      captureSnapshot: () => fretboardBinding.captureSnapshot(ref),
      onLoad: (snap) => _loadSnapshot(ref, snap),
      onLoadSaveId: _onSaveLoaded,
      canUseInWriter: (save) =>
          selectedProjectRoot &&
          (save.snapshot is HarmonyChordSnapshot
              ? isWriterEligibleHarmonySnapshot(
                  save.snapshot as HarmonyChordSnapshot,
                )
              : isWriterEligibleNativeSelection(save.snapshot)) &&
          _fretboardSnapshotFor(save.snapshot) != null &&
          isFolderInProject(saveState.folders, save.folderId, selectedId),
      onUseInWriter: (save) => startWriterHandoff(
        context: context,
        ref: ref,
        binding: fretboardBinding,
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
      binding: fretboardBinding,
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

  /// Restores fretboard state from a snapshot.
  void _loadSnapshot(WidgetRef ref, InstrumentSnapshot snap) {
    loadFretboardSnapshot(ref, snap);
  }
}

/// Loads all Fretboard and picker state from a canonical snapshot.
void loadFretboardSnapshot(WidgetRef ref, InstrumentSnapshot snapshot) {
  final fretboardSnapshot = _fretboardSnapshotFor(snapshot);
  if (fretboardSnapshot == null) return;

  final selectedFolder = ref.read(selectedProjectProvider);
  final isProject = selectedFolder?.kind == SaveFolderKind.project;
  final projectKey = isProject ? ref.read(activeProjectKeyProvider) : null;
  ref.read(fretboardProvider.notifier).loadSnapshot(fretboardSnapshot);
  if (fretboardSnapshot.pendingChord != null) {
    ref.read(pendingChordProvider.notifier).state = (
      root: fretboardSnapshot.pendingChord!.root,
      quality: fretboardSnapshot.pendingChord!.quality,
    );
    ref.read(fretboardChordCommittedProvider.notifier).state = true;
  } else {
    ref.read(pendingChordProvider.notifier).state = null;
    ref.read(fretboardChordCommittedProvider.notifier).state = false;
  }

  if (isProject) {
    final notes = projectKey == null
        ? const <String>[]
        : getScaleNotes(projectKey.root, projectKey.scaleName);
    ref.read(fretboardProvider.notifier).setHighlightedNotes(notes);
    ref.read(activeScaleProvider.notifier).state = projectKey;
    ref.read(pendingScaleProvider.notifier).state = null;
  } else if (fretboardSnapshot.pendingScale != null) {
    ref.read(pendingScaleProvider.notifier).state = (
      root: fretboardSnapshot.pendingScale!.root,
      scaleName: fretboardSnapshot.pendingScale!.scaleName,
    );
    ref.read(activeScaleProvider.notifier).state = (
      root: fretboardSnapshot.pendingScale!.root,
      scaleName: fretboardSnapshot.pendingScale!.scaleName,
    );
  } else {
    ref.read(pendingScaleProvider.notifier).state = null;
    ref.read(activeScaleProvider.notifier).state = null;
  }
  ref.read(scrollToFretProvider.notifier).state = fretboardSnapshot.capo;
}

FretboardSnapshot? _fretboardSnapshotFor(InstrumentSnapshot? snapshot) {
  if (snapshot is FretboardSnapshot) return snapshot;
  if (snapshot is HarmonyChordSnapshot &&
      snapshot.harmonyInstrument == HarmonyLaneInstrument.fretboard &&
      snapshot.instrumentState is FretboardSnapshot) {
    return snapshot.instrumentState as FretboardSnapshot;
  }
  return null;
}
