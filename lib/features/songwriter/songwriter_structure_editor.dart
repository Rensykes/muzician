import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../store/songwriter_store.dart';
import 'songwriter_undo.dart';

/// **Reorder sections**: drag the song's sections into place, or delete them.
/// Reuses the same store mutations as the section headings.
class SongwriterStructureEditor extends ConsumerWidget {
  const SongwriterStructureEditor({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sections = ref.watch(songwriterProvider.select((p) => p.sections));
    final notifier = ref.read(songwriterProvider.notifier);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Reorder sections'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Done'),
          ),
        ],
      ),
      body: sections.isEmpty
          ? const Center(child: Text('No sections yet.'))
          : ReorderableListView(
              padding: const EdgeInsets.all(12),
              // onReorderItem gives the index after removal; the store takes
              // the list's classic one (past the moved item when moving down).
              onReorderItem: (oldIndex, newIndex) => notifier.reorderSections(
                oldIndex,
                newIndex > oldIndex ? newIndex + 1 : newIndex,
              ),
              children: [
                for (final s in sections)
                  ListTile(
                    key: ValueKey(s.id),
                    title: Text(
                      s.label == null || s.label!.isEmpty
                          ? 'Section'
                          : s.label!,
                    ),
                    subtitle: Text(
                      '${s.lengthBars} bars · ×${s.repeat} · ${s.lanes.length} '
                      '${s.lanes.length == 1 ? 'track' : 'tracks'}',
                    ),
                    trailing: IconButton(
                      key: Key('structureRemove_${s.id}'),
                      tooltip: 'Delete section',
                      icon: const Icon(Icons.delete_outline_rounded),
                      onPressed: () {
                        final all = ref.read(songwriterProvider).sections;
                        final index = all.indexWhere((x) => x.id == s.id);
                        if (index < 0) return;
                        HapticFeedback.mediumImpact();
                        notifier.removeSection(s.id);
                        final revision = notifier.historyRevision;
                        showUndoSnack(
                          context,
                          'Section deleted',
                          historyRevision: notifier.historyRevisionListenable,
                          expectedRevision: revision,
                          onUndo: () => notifier.undo(ifRevision: revision),
                        );
                      },
                    ),
                  ),
              ],
            ),
    );
  }
}
