/// Where Add to Writer last placed something, so that the next idea lands
/// beside it.
///
/// Session only, like the Writer's folded sections: it is not song content and
/// is never saved. Ids that no longer resolve are ignored by the sheet.
library;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

@immutable
class WriterHandoffTarget {
  const WriterHandoffTarget({
    required this.projectId,
    required this.sectionId,
    required this.laneId,
    required this.startBar,
  });

  final String projectId;
  final String sectionId;
  final String laneId;

  /// The bar that was filled. The next free one is looked for from here, not
  /// from the bar after it, so that a placement undone in Writer is offered
  /// again.
  final int startBar;
}

class WriterHandoffTargetNotifier extends Notifier<WriterHandoffTarget?> {
  @override
  WriterHandoffTarget? build() => null;

  void remember(WriterHandoffTarget target) => state = target;
}

final writerHandoffTargetProvider =
    NotifierProvider<WriterHandoffTargetNotifier, WriterHandoffTarget?>(
      WriterHandoffTargetNotifier.new,
    );
