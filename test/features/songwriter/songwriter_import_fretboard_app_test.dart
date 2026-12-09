import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:muzician/features/songwriter/songwriter_import_flow.dart';
import 'package:muzician/main.dart';
import 'package:muzician/models/fretboard.dart';
import 'package:muzician/models/harmony_lane_instrument.dart';
import 'package:muzician/models/project_config.dart';
import 'package:muzician/schema/rules/muzician_exchange_import_rules.dart';
import 'package:muzician/store/fretboard_store.dart';
import 'package:muzician/store/piano_store.dart';
import 'package:muzician/store/save_system_store.dart';
import 'package:muzician/store/songwriter_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _pumpUntil(WidgetTester tester, Finder finder) async {
  for (var attempt = 0; attempt < 30; attempt++) {
    if (finder.evaluate().isNotEmpty) return;
    await tester.pump(const Duration(milliseconds: 100));
  }
  fail('Timed out waiting for $finder.');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'a sub-bar chord of an imported bar opens in the Fretboard and Piano tabs',
    (tester) async {
      tester.view.physicalSize = const Size(1180, 820);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      SharedPreferences.setMockInitialValues({});

      final container = ProviderContainer();
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MuzicianApp(),
        ),
      );
      await _pumpUntil(tester, find.byType(IndexedStack));

      final saves = container.read(saveSystemProvider.notifier);
      saves.selectProject(
        saves.createProject('Current project', const ProjectConfig())!,
      );
      final exchange = importMuzicianExchange(
        File('test/fixtures/muzician_exchange_facgce.json').readAsStringSync(),
        schema:
            jsonDecode(
                  File(
                    'schemas/muzician-exchange.v1.schema.json',
                  ).readAsStringSync(),
                )
                as Map<String, dynamic>,
      );
      final config = exchange.project.config;
      await tester.runAsync(() async {
        final result = await container
            .read(songwriterProvider.notifier)
            .createSaveProject(
              name: 'FACGCE',
              defaultHarmonyInstrument: HarmonyLaneInstrument.fretboard,
              projectConfig: ProjectConfig(
                keyRootPc: config.keyRoot,
                keyScaleName: config.keyScaleName,
                tempo: config.tempo,
                beatsPerBar: config.beatsPerBar,
                beatUnit: config.beatUnit,
              ),
              initialSession: exchange.project,
              initialLibrary: muzicianExchangeLibrarySeed(exchange),
            );
        expect(result.succeeded, isTrue);
      });
      await tester.tap(find.byKey(const ValueKey('nav_Writer')));
      await tester.pumpAndSettle();

      final ebsus2 = container
          .read(songwriterProvider)
          .sections
          .first
          .lanes
          .single
          .blocks[1]
          .chordSegments[1];
      await tester.tap(find.text('Ebsus2').first);
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(Key('barActionShowSegment_${ebsus2.id}_fretboard')),
      );
      await tester.pumpAndSettle();

      expect(
        tester.widget<IndexedStack>(find.byType(IndexedStack).first).index,
        0,
      );
      final fretboard = container.read(fretboardProvider);
      expect(fretboard.currentTuning, TuningName.facgce);
      expect(fretboard.capo, 3);
      expect(fretboard.inputMode, FretboardInputMode.chord);
      expect(
        fretboard.selectedCells.map((cell) => (cell.stringIndex, cell.fret)),
        [(1, 3), (2, 10), (3, 10), (5, 10)],
      );
      // Showing a chord is not a linked edit.
      await tester.tap(find.byKey(const Key('instrumentLibrary')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('updateLinkedSaveButton')), findsNothing);
      await tester.tap(find.byIcon(Icons.close_rounded));
      await tester.pumpAndSettle();

      // The same chord on the Piano tab.
      await tester.tap(find.byKey(const ValueKey('nav_Writer')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ebsus2').first);
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(Key('barActionShowSegment_${ebsus2.id}_piano')),
      );
      await tester.pumpAndSettle();

      expect(
        tester.widget<IndexedStack>(find.byType(IndexedStack).first).index,
        1,
      );
      expect(
        container.read(pianoProvider).selectedKeys.map((key) => key.midiNote),
        [51, 58, 63, 65],
      );
      expect(tester.takeException(), isNull);
    },
  );
}
