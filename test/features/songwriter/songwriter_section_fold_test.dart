import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:muzician/features/songwriter/songwriter_screen.dart';
import 'package:muzician/store/songwriter_store.dart';
import 'package:muzician/store/songwriter_view_store.dart';

import '../../support/writer_actions.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('folding a section hides its bars and expanding restores them', (
    tester,
  ) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final notifier = container.read(songwriterProvider.notifier);
    notifier.addSection(label: 'Long', lengthBars: 200);
    notifier.addSection(label: 'Short', lengthBars: 4);
    final sections = container.read(songwriterProvider).sections;
    final longSection = sections.first;
    final laneId = longSection.lanes.single.id;
    final firstCell = Key('writerHarmonyCell_${laneId}_0_0');

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: Scaffold(body: SongwriterScreen())),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(firstCell), findsOneWidget);

    // Fold: the long section's bars leave the tree, its heading and a
    // summary stay, and the other section is untouched.
    await tester.tap(find.byKey(Key('writerSectionFold_${longSection.id}')));
    await tester.pumpAndSettle();
    expect(find.byKey(firstCell), findsNothing);
    expect(
      find.byKey(Key('writerSectionCollapsedSummary_${longSection.id}')),
      findsOneWidget,
    );
    expect(
      find.byKey(Key('writerSectionFold_${longSection.id}')),
      findsOneWidget,
    );
    expect(
      container.read(writerCollapsedSectionsProvider),
      contains(longSection.id),
    );
    // Folding is view state: the project itself is unchanged and no undo
    // step was recorded for it.
    expect(container.read(songwriterProvider).sections.first.lengthBars, 200);

    // Tap the summary to expand: every bar is back.
    await tester.tap(
      find.byKey(Key('writerSectionCollapsedSummary_${longSection.id}')),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(firstCell), findsOneWidget);
    expect(container.read(writerCollapsedSectionsProvider), isEmpty);
  });

  testWidgets('Move bars dialog moves the chosen interval to a new section', (
    tester,
  ) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final notifier = container.read(songwriterProvider.notifier);
    notifier.addSection(label: 'Song', lengthBars: 8);
    final sectionId = container.read(songwriterProvider).sections.single.id;

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: Scaffold(body: SongwriterScreen())),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(Key('sheetSectionMenu_$sectionId')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(Key('moveBarsToNewSection_$sectionId')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('moveBarsFromField')), findsOneWidget);

    // The whole section is refused in place, with Move disabled.
    await tester.enterText(find.byKey(const Key('moveBarsFromField')), '1');
    await tester.enterText(find.byKey(const Key('moveBarsToField')), '8');
    await tester.pump();
    expect(find.byKey(const Key('moveBarsProblem')), findsOneWidget);
    await tester.tap(find.byKey(const Key('moveBarsConfirm')));
    await tester.pump();
    expect(container.read(songwriterProvider).sections, hasLength(1));

    // A valid interval moves bars 3–5 into a named new section.
    await tester.enterText(find.byKey(const Key('moveBarsFromField')), '3');
    await tester.enterText(find.byKey(const Key('moveBarsToField')), '5');
    await tester.enterText(
      find.byKey(const Key('moveBarsLabelField')),
      'Middle',
    );
    await tester.pump();
    await tester.tap(find.byKey(const Key('moveBarsConfirm')));
    await tester.pumpAndSettle();
    final sections = container.read(songwriterProvider).sections;
    expect(sections.map((s) => (s.label, s.lengthBars)), [
      ('Song', 5),
      ('Middle', 3),
    ]);
    // Let the Undo snackbar's timer expire before teardown.
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('Collapse all folds every section and Expand all restores', (
    tester,
  ) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final notifier = container.read(songwriterProvider.notifier);
    notifier.addSection(label: 'A', lengthBars: 4);
    notifier.addSection(label: 'B', lengthBars: 4);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: Scaffold(body: SongwriterScreen())),
      ),
    );
    await tester.pumpAndSettle();

    await openWriterMenu(tester);
    expect(find.text('Collapse all sections'), findsOneWidget);
    await tester.tap(find.byKey(const Key('writerMenuTile_collapse_sections')));
    await tester.pumpAndSettle();
    expect(container.read(writerCollapsedSectionsProvider), hasLength(2));

    // One entry, which now does the opposite.
    await openWriterMenu(tester);
    expect(find.text('Collapse all sections'), findsNothing);
    expect(find.text('Expand all sections'), findsOneWidget);
    await tester.tap(find.byKey(const Key('writerMenuTile_collapse_sections')));
    await tester.pumpAndSettle();
    expect(container.read(writerCollapsedSectionsProvider), isEmpty);
  });
}
