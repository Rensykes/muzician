import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:muzician/main.dart';
import 'package:muzician/store/app_bootstrap.dart';
import 'package:muzician/store/settings_store.dart';
import 'package:muzician/store/workspace_navigation_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<ProviderContainer> _pumpApp(WidgetTester tester) async {
  SharedPreferences.setMockInitialValues({});
  await tester.pumpWidget(const ProviderScope(child: MuzicianApp()));
  final container = ProviderScope.containerOf(
    tester.element(find.byType(MuzicianApp)),
  );
  // Asked before the stores are read: there is no workspace to show yet.
  container
      .read(workspaceNavigationProvider.notifier)
      .open(AppWorkspace.settings);
  for (var attempt = 0; attempt < 30; attempt++) {
    if (find.byType(IndexedStack).evaluate().isNotEmpty) return container;
    await tester.pump(const Duration(milliseconds: 100));
  }
  fail('Timed out waiting for the workspaces.');
}

int? _shownTab(WidgetTester tester) =>
    tester.widget<IndexedStack>(find.byType(IndexedStack).first).index;

void main() {
  test('workspaces line up with the shell tabs', () {
    expect(AppWorkspace.values.map((workspace) => workspace.name), [
      ...contentWorkspaceNames,
      'settings',
    ]);
  });

  testWidgets('a request opens its tab as a tap would', (tester) async {
    final container = await _pumpApp(tester);
    final navigation = container.read(workspaceNavigationProvider.notifier);
    expect(_shownTab(tester), AppWorkspace.writer.index);

    for (final workspace in AppWorkspace.values) {
      navigation.open(workspace);
      await tester.pump(const Duration(milliseconds: 100));
      expect(_shownTab(tester), workspace.index);
    }

    navigation.open(AppWorkspace.piano);
    await tester.pump(const Duration(milliseconds: 100));
    expect(container.read(settingsProvider).lastContentWorkspace, 'piano');
  });

  testWidgets('the same request works again after the user moved away', (
    tester,
  ) async {
    final container = await _pumpApp(tester);
    final navigation = container.read(workspaceNavigationProvider.notifier);

    navigation.open(AppWorkspace.fretboard);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.byKey(const ValueKey('nav_Roll')));
    await tester.pump(const Duration(milliseconds: 100));
    expect(_shownTab(tester), AppWorkspace.roll.index);

    navigation.open(AppWorkspace.fretboard);
    await tester.pump(const Duration(milliseconds: 100));
    expect(_shownTab(tester), AppWorkspace.fretboard.index);
  });
}
