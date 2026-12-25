/// Save idea: files what is on the instrument without opening the Library.
library;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../schema/rules/save_library_rules.dart';
import '../../store/save_system_store.dart';
import '../../store/settings_store.dart';
import '../../store/songwriter_store.dart';
import '../../ui/project_picker_sheet.dart';
import '../../ui/save_library_dialogs.dart';
import '../../utils/note_utils.dart';
import '../songwriter/writer_project_gate.dart';
import 'instrument_binding.dart';

/// Asks for a name and a folder, then saves the selection there. Without a
/// project or Dump open it asks for one first.
Future<void> saveInstrumentIdea({
  required BuildContext context,
  required WidgetRef ref,
  required InstrumentBinding binding,
}) async {
  if (ref.read(saveSystemProvider).selectedProjectId == null) {
    if (ref.read(songwriterProvider).sections.isEmpty) {
      await ProjectPickerSheet.show(context);
    } else {
      // The song on screen has no project: opening one would replace it.
      await ensureWriterProject(
        context,
        ref,
        reason: 'Ideas are saved in a project.',
      );
    }
    if (!context.mounted) return;
  }
  final state = ref.read(saveSystemProvider);
  final rootId = state.selectedProjectId;
  if (rootId == null) return;

  final snapshot = binding.captureSnapshot(ref);
  final spelling = ref.read(settingsProvider).noteSpelling;
  final notes = snapshot.selectedNotes
      .map((note) => formatRootChoiceLabel(note, spelling: spelling))
      .toSet()
      .join(' ');
  final names = {?saveChordLabel(saveFacts(snapshot), spelling), notes};
  final folders = [
    // Writer files its own saves in its section folders.
    for (final group in buildSaveLibrary(
      state,
      rootFolderId: rootId,
      accepts: (_) => true,
      includeEmpty: true,
    ))
      if (!group.isWriterSection) (id: group.folderId, title: group.title),
  ];
  final messenger = ScaffoldMessenger.maybeOf(context);
  final notifier = ref.read(saveSystemProvider.notifier);
  final result = await showLibraryNameDialog(
    context,
    title: 'Save idea',
    confirm: 'Save',
    initial: names.first,
    hint: 'e.g. Verse 1',
    suggestions: names.toList(),
    folders: folders,
    folderId: rootId,
  );
  if (result == null) return;
  final folderId = result.folderId ?? rootId;
  final saved = notifier.saveSnapshot(result.name, folderId, snapshot) != null;
  if (saved) HapticFeedback.mediumImpact();
  final folder = folderId == rootId
      ? null
      : folders.where((folder) => folder.id == folderId).firstOrNull;
  messenger
    ?..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(
          saved
              ? 'Saved “${result.name}” ${folder == null ? 'to Library' : 'in ${folder.title}'}.'
              : notifier.lastMutationError ?? 'Could not save here.',
        ),
      ),
    );
}
