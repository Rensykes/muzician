/// Editing on Fretboard or Piano a shape that Writer uses.
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/save_system.dart';
import '../../schema/rules/save_system_rules.dart'
    show getWriterLinksForSave, resolveSaveInProject;
import '../../store/save_system_store.dart';
import '../../store/songwriter_store.dart';
import '../../theme/studio_theme.dart';
import 'harmony_save_edit_dialog.dart';
import 'instrument_binding.dart';
import 'writer_handoff.dart' show sameLiveSelection;

/// How an update of a linked save ended. [copyId] is set when the user kept
/// the save as it was and filed the edit as a copy.
typedef LinkedUpdate = ({bool done, String message, String? copyId});

/// Writes what is on the instrument into [entry], a save Writer uses. A chord
/// placed more than once first asks whether to change them all or to keep a
/// copy. Null when the user cancelled.
Future<LinkedUpdate?> updateLinkedSave(
  BuildContext context,
  WidgetRef ref, {
  required InstrumentBinding binding,
  required SaveEntry entry,
}) async {
  final notifier = ref.read(songwriterProvider.notifier);
  final saves = ref.read(saveSystemProvider);
  final placements = getWriterLinksForSave(
    saves,
    saves.selectedProjectId ?? '',
    entry.id,
  ).length;
  if (entry.snapshot is HarmonyChordSnapshot && placements > 1) {
    final choice = await showHarmonySharedSaveEditChoice(
      context,
      saveName: entry.name,
      placementCount: placements,
    );
    if (choice == null || !context.mounted) return null;
    if (choice == HarmonySharedSaveEditChoice.saveCopy) {
      final suggested = '${entry.name} copy';
      final name = await showHarmonySaveCopyDialog(
        context,
        initialName: suggested.length <= 80
            ? suggested
            : suggested.substring(0, 80),
      );
      if (name == null || !context.mounted) return null;
      final copyId = notifier.saveStandaloneHarmonyEdit(
        sourceSaveId: entry.id,
        name: name,
        snapshot: binding.captureSnapshot(ref),
      );
      return (
        done: copyId != null,
        message: copyId != null
            ? 'Saved “$name” to Library. Writer chords are unchanged.'
            : _refusal(notifier),
        copyId: copyId,
      );
    }
  }
  final updated = notifier.updateLinkedInstrumentSave(
    saveId: entry.id,
    snapshot: binding.captureSnapshot(ref),
  );
  return (
    done: updated,
    message: updated ? 'Updated ${entry.name} in Writer.' : _refusal(notifier),
    copyId: null,
  );
}

String _refusal(SongwriterNotifier notifier) =>
    notifier.lastHarmonyMutationError ??
    'This linked Writer save is no longer available.';

/// Says above the instrument which Writer chord is being edited, writes the
/// change back and returns to Writer.
///
/// Give each edit its own key: the shape found when the strip first shows is
/// what later changes are measured against.
class LinkedEditStrip extends ConsumerStatefulWidget {
  const LinkedEditStrip({
    super.key,
    required this.binding,
    required this.projectId,
    required this.saveId,
    required this.onBack,
    required this.onEnd,
  });

  final InstrumentBinding binding;
  final String projectId;
  final String saveId;

  /// Shows Writer. The selection stays on the instrument.
  final VoidCallback onBack;

  /// Leaves the edit: the strip goes, the notes stay.
  final VoidCallback onEnd;

  /// Room the strip takes, for layouts that budget their height.
  static double heightFor(BuildContext context, double width) =>
      _stacked(context, width - 32) ? 106 : 58;

  static bool _stacked(BuildContext context, double width) =>
      width < MediaQuery.textScalerOf(context).scale(340);

  @override
  ConsumerState<LinkedEditStrip> createState() => _LinkedEditStripState();
}

class _LinkedEditStripState extends ConsumerState<LinkedEditStrip> {
  /// The shape Writer holds, as this instrument captures it.
  late InstrumentSnapshot _written;

  @override
  void initState() {
    super.initState();
    _written = widget.binding.captureSnapshot(ref);
  }

  void _say(String message) => ScaffoldMessenger.maybeOf(context)
    ?..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));

  Future<void> _update(SaveEntry entry) async {
    final result = await updateLinkedSave(
      context,
      ref,
      binding: widget.binding,
      entry: entry,
    );
    if (result == null || !mounted) return;
    if (result.done) _written = widget.binding.captureSnapshot(ref);
    _say(result.message);
    if (result.copyId != null) widget.onEnd();
  }

  void _back(SaveEntry entry) {
    final live = widget.binding.captureSnapshot(ref);
    final saved = switch (entry.snapshot) {
      HarmonyChordSnapshot(:final instrumentState) => instrumentState,
      final snapshot => snapshot,
    };
    // The Library can update the save too, behind this strip.
    final finished =
        sameLiveSelection(_written, live) || sameLiveSelection(saved, live);
    widget.onBack();
    if (finished) {
      widget.onEnd();
    } else {
      // The edit stays open for when the user comes back to it.
      _say('Writer still has the old ${entry.name}. Update it to change it.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = StudioPalette.of(context);
    final entry = ref.watch(
      saveSystemProvider.select(
        (state) => resolveSaveInProject(state, widget.projectId, widget.saveId),
      ),
    );
    if (entry == null) return const SizedBox.shrink();
    final text = Text.rich(
      TextSpan(
        children: [
          const TextSpan(text: 'Editing '),
          TextSpan(
            text: entry.name,
            style: TextStyle(
              color: palette.textPrimary,
              fontWeight: FontWeight.w700,
            ),
          ),
          const TextSpan(text: ' from Writer'),
        ],
      ),
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(color: palette.textSecondary, fontSize: 13, height: 1.2),
    );
    final actions = [
      OutlinedButton(
        key: const Key('linkedEditUpdate'),
        style: OutlinedButton.styleFrom(
          foregroundColor: palette.sky,
          side: BorderSide(color: palette.sky),
        ),
        onPressed: () => _update(entry),
        child: const Text('Update'),
      ),
      const SizedBox(width: 4),
      TextButton(
        key: const Key('linkedEditBack'),
        onPressed: () => _back(entry),
        child: const Text('Back to Writer'),
      ),
    ];
    final end = IconButton(
      key: const Key('linkedEditEnd'),
      tooltip: 'Stop editing',
      onPressed: widget.onEnd,
      icon: const Icon(Icons.close_rounded, size: 20),
    );
    return Container(
      key: const Key('linkedEditStrip'),
      margin: const EdgeInsets.symmetric(horizontal: 16),
      padding: const EdgeInsets.symmetric(vertical: 4),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: palette.glassBorder)),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) =>
            LinkedEditStrip._stacked(context, constraints.maxWidth)
            ? Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(child: text),
                      end,
                    ],
                  ),
                  SingleChildScrollView(
                    primary: false,
                    scrollDirection: Axis.horizontal,
                    child: Row(children: actions),
                  ),
                ],
              )
            : Row(
                children: [
                  Expanded(child: text),
                  const SizedBox(width: 8),
                  ...actions,
                  end,
                ],
              ),
      ),
    );
  }
}
