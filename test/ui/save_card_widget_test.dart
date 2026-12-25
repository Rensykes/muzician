import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:muzician/models/fretboard.dart';
import 'package:muzician/models/save_system.dart';
import 'package:muzician/ui/save_library_widgets.dart';

void main() {
  testWidgets('a save card shows and announces its name, chord and link', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    var taps = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 120,
              height: 140,
              child: SaveCard(
                description: SaveDescription(
                  save: SaveEntry(
                    id: 'save',
                    name: 'My Riff',
                    folderId: 'project',
                    snapshot: FretboardSnapshot(
                      tuning: TuningName.standard,
                      numFrets: 12,
                      capo: 0,
                      selectedCells: const [],
                      selectedNotes: const ['C', 'E', 'G', 'B'],
                      viewMode: FretboardViewMode.exact,
                    ),
                    createdAt: 1,
                    updatedAt: 1,
                    order: 0,
                  ),
                  subtitle: 'Cmaj7',
                  inWriter: true,
                ),
                selected: false,
                onTap: () => taps++,
              ),
            ),
          ),
        ),
      ),
    );

    expect(find.text('My Riff'), findsOneWidget);
    expect(find.text('Cmaj7'), findsOneWidget);
    expect(find.byIcon(libraryWriterIcon), findsOneWidget);
    expect(find.bySemanticsLabel('My Riff, Cmaj7, used in Writer'), findsOne);
    await tester.tap(find.byType(SaveCard));
    expect(taps, 1);
    semantics.dispose();
  });
}
