import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:muzician/features/songwriter/songwriter_screen_sheet.dart';
import 'package:muzician/schema/rules/songwriter_rules.dart';
import 'package:muzician/store/songwriter_store.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets(
    'the Voicings & library action opens the Voicings / Library sheet',
    (tester) async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final n = container.read(songwriterProvider.notifier);

      n.addSection(label: 'Verse', lengthBars: 4);
      final section = container.read(songwriterProvider).sections.first;
      final laneId = section.lanes.first.id;
      n.addHarmonyBlock(
        sectionId: section.id,
        laneId: laneId,
        block: makeHarmonyBlock(
          startBar: 0,
          spanBars: 1,
          chordSymbol: 'C',
          chordQuality: '',
          chordRootPc: 0,
          chordNotes: const ['C', 'E', 'G'],
        ),
      );

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            home: Scaffold(body: SongwriterScreenSheet()),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 600));

      // Tapping the chord opens the unified action sheet; the voicings sheet is
      // reached via its "Voicings & library" action.
      await tester.tap(find.text('C').first);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('barActionVoicings')));
      await tester.pumpAndSettle();

      // The voicings sheet, not the chord editor.
      expect(find.text('Voicings'), findsOneWidget);
      expect(find.text('Harmony'), findsNWidgets(2));
      expect(find.text('Library'), findsOneWidget);
      // And the escape hatch to edit the chord.
      expect(find.byKey(const Key('editChordButton')), findsOneWidget);
    },
  );
}
