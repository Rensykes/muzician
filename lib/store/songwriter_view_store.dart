/// Session-only Writer view state: which sections are folded.
///
/// Folding is a view property, not song content. It lives outside
/// [SongwriterProjectSnapshot] so collapsing a section never dirties the
/// draft, never enters the undo history and never reaches a saved version:
/// expanding a section restores exactly what was there. The set holds
/// section ids; ids of removed sections are ignored by the UI.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

class WriterCollapsedSectionsNotifier extends Notifier<Set<String>> {
  @override
  Set<String> build() => const {};

  bool isCollapsed(String sectionId) => state.contains(sectionId);

  void toggle(String sectionId) {
    state = state.contains(sectionId)
        ? ({...state}..remove(sectionId))
        : {...state, sectionId};
  }

  void collapse(String sectionId) {
    if (!state.contains(sectionId)) state = {...state, sectionId};
  }

  void expand(String sectionId) {
    if (state.contains(sectionId)) state = {...state}..remove(sectionId);
  }

  void collapseAll(Iterable<String> sectionIds) {
    state = {...state, ...sectionIds};
  }

  void expandAll() {
    if (state.isNotEmpty) state = const {};
  }
}

final writerCollapsedSectionsProvider =
    NotifierProvider<WriterCollapsedSectionsNotifier, Set<String>>(
      WriterCollapsedSectionsNotifier.new,
    );
