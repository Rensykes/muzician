import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:muzician/features/songwriter/songwriter_import_flow.dart';
import 'package:muzician/features/songwriter/songwriter_screen_sheet.dart';

/// Starts the Writer's import, whatever the screen shows: the start screen of
/// an empty Writer offers it, a Writer with a draft does not.
void startWriterImport(WidgetTester tester) {
  final writer = tester.element(
    find.byType(SongwriterScreenSheet),
  ) as ConsumerStatefulElement;
  unawaited(showWriterImportFlow(writer, writer));
}

/// Opens the ••• menu of the Writer header.
Future<void> openWriterMenu(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key('writerMenuButton')));
  await tester.pumpAndSettle();
}

/// Taps one entry of the Writer menu, by the end of its key.
Future<void> tapWriterMenu(WidgetTester tester, String entry) async {
  await openWriterMenu(tester);
  final tile = find.byKey(Key('writerMenuTile_$entry'));
  await tester.ensureVisible(tile);
  await tester.pumpAndSettle();
  await tester.tap(tile);
  await tester.pumpAndSettle();
}

/// Opens the actions of a section.
Future<void> openSectionSheet(WidgetTester tester, String sectionId) async {
  await tester.tap(find.byKey(Key('sheetSectionMenu_$sectionId')));
  await tester.pumpAndSettle();
}

/// Adds a track from the foot of the section, by the key of its choice.
Future<void> addTrack(
  WidgetTester tester,
  String sectionId,
  String choice,
) async {
  final add = find.byKey(Key('addTrack_$sectionId'));
  await tester.ensureVisible(add);
  await tester.pumpAndSettle();
  await tester.tap(add);
  await tester.pumpAndSettle();
  final tile = find.byKey(Key(choice));
  await tester.ensureVisible(tile);
  await tester.pumpAndSettle();
  await tester.tap(tile);
  await tester.pumpAndSettle();
}

/// Closes the open sheet with the button in its heading.
Future<void> closeSheet(WidgetTester tester) async {
  await tester.tap(find.byIcon(Icons.close_rounded).last);
  await tester.pumpAndSettle();
}
