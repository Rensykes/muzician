import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Renames the save selected in the Library, in Organise, and comes back.
Future<void> renameSelectedSave(WidgetTester tester, String name) async {
  // A message from the previous step may cover the actions.
  tester
      .state<ScaffoldMessengerState>(find.byType(ScaffoldMessenger).first)
      .removeCurrentSnackBar();
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const Key('libraryOrganiseSave')));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const Key('libraryOrganise-Rename')));
  await tester.pumpAndSettle();
  await tester.enterText(find.byKey(const Key('libraryNameField')), name);
  await tester.tap(find.byKey(const Key('libraryNameConfirm')));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const Key('libraryOrganiseDone')));
  await tester.pumpAndSettle();
}
