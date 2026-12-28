/// Opens and reads the sheets of the Writer's tracks and blocks.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Taps [finder] after scrolling the Writer's lazy list, or the open sheet, to
/// it.
Future<void> tapInWriter(WidgetTester tester, Finder finder) async {
  final list = tester
      .stateList<ScrollableState>(find.byType(Scrollable))
      .where((s) => s.position.axis == Axis.vertical)
      .firstOrNull
      ?.position;
  for (
    var offset = 0.0;
    list != null &&
        finder.evaluate().isEmpty &&
        offset <= list.maxScrollExtent + 200;
    offset += 200
  ) {
    list.jumpTo(offset.clamp(0, list.maxScrollExtent));
    await tester.pumpAndSettle();
  }
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> tapWriterKey(WidgetTester tester, String key) =>
    tapInWriter(tester, find.byKey(Key(key)));

/// Opens the sheet of the track [laneId] from its `•••`.
Future<void> openTrackSheet(
  WidgetTester tester,
  String laneId, {
  int instance = 0,
}) => tapWriterKey(tester, 'trackActions_${laneId}_$instance');

/// Opens the sheet of one block from the list in its track's sheet, the way
/// that is there for any number of blocks.
Future<void> openBlockSheet(
  WidgetTester tester,
  String laneId,
  String blockId,
) async {
  await openTrackSheet(tester, laneId);
  await tapWriterKey(tester, 'trackBlock_$blockId');
}

/// Closes the open sheet without choosing anything.
Future<void> dismissSheet(WidgetTester tester) async {
  tester.state<NavigatorState>(find.byType(Navigator).first).pop();
  await tester.pumpAndSettle();
}

/// Whether the action of the open sheet with [key] can run.
bool sheetActionEnabled(WidgetTester tester, String key) =>
    switch (tester.widget(find.byKey(Key(key)))) {
      ListTile(:final enabled) => enabled,
      SwitchListTile(:final onChanged) => onChanged != null,
      ButtonStyleButton(:final onPressed) => onPressed != null,
      final other => fail('$key is a ${other.runtimeType}'),
    };
