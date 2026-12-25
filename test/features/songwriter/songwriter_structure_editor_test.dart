import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:muzician/features/songwriter/songwriter_structure_editor.dart';
import 'package:muzician/store/songwriter_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  // onReorderItem reports the index after the moved item is removed; the
  // editor must land the section where it was dropped in both directions.
  testWidgets('Reorder sections moves sections down and up', (tester) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final notifier = container.read(songwriterProvider.notifier);
    for (final label in ['A', 'B', 'C']) {
      notifier.addSection(label: label, lengthBars: 4);
    }
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: SongwriterStructureEditor()),
      ),
    );

    List<String?> labels() => container
        .read(songwriterProvider)
        .sections
        .map((s) => s.label)
        .toList();
    ReorderableListView list() =>
        tester.widget<ReorderableListView>(find.byType(ReorderableListView));

    // A dropped after C: removed from index 0, it lands at index 2.
    list().onReorderItem!(0, 2);
    await tester.pump();
    expect(labels(), ['B', 'C', 'A']);

    // A back to the top.
    list().onReorderItem!(2, 0);
    await tester.pump();
    expect(labels(), ['A', 'B', 'C']);

    // C one place up.
    list().onReorderItem!(2, 1);
    await tester.pump();
    expect(labels(), ['A', 'C', 'B']);
    expect(container.read(songwriterProvider).sections.map((s) => s.order), [
      0,
      1,
      2,
    ]);
  });
}
