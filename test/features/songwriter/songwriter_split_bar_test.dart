import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:muzician/features/songwriter/chord_wheel.dart';
import 'package:muzician/features/songwriter/songwriter_screen_sheet.dart';
import 'package:muzician/models/harmony_lane_instrument.dart';
import 'package:muzician/models/project_config.dart';
import 'package:muzician/schema/rules/songwriter_rules.dart'
    show makeHarmonyBlock;
import 'package:muzician/store/save_system_store.dart';
import 'package:muzician/store/songwriter_store.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('a Writer chord bar splits, changes and merges from its menu', (
    tester,
  ) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    late String blockId;
    await tester.runAsync(() async {
      final saves = container.read(saveSystemProvider.notifier);
      await saves.hydrate();
      saves.selectProject(
        saves.createProject(
          'Split',
          const ProjectConfig(
            defaultHarmonyInstrument: HarmonyLaneInstrument.piano,
          ),
        )!,
      );
      final writer = container.read(songwriterProvider.notifier);
      await writer.reconcileCurrentProject();
      writer.setKey(0, 'major');
      writer.addSection(label: 'Verse', lengthBars: 2);
      final section = container.read(songwriterProvider).sections.single;
      blockId = writer
          .addHarmonyChord(
            sectionId: section.id,
            laneId: section.lanes.single.id,
            block: makeHarmonyBlock(
              startBar: 0,
              spanBars: 1,
              chordSymbol: 'C',
              chordQuality: '',
              chordRootPc: 0,
              chordNotes: const ['C', 'E', 'G'],
              romanNumeral: 'I',
            ),
          )
          .blockId!;
      await writer.reconcileCurrentProject();
    });

    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: Scaffold(body: SongwriterScreenSheet())),
      ),
    );
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pumpAndSettle();

    List<String?> chords() => container
        .read(songwriterProvider)
        .sections
        .single
        .lanes
        .single
        .blocks
        .singleWhere((block) => block.id == blockId)
        .chordSegments
        .map((segment) => segment.chordSymbol)
        .toList();

    // A plain chord bar offers Split bar among its frequent actions.
    await tester.tap(find.text('C').first);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('barActionChangeChord')), findsOneWidget);
    await tester.tap(find.byKey(const Key('barActionSplitBar')));
    await tester.pumpAndSettle();

    // The 4/4 groupings, each drawn as a small bar.
    for (final key in ['2-2', '3-1', '1-3', '2-1-1', '1-2-1', '1-1-2']) {
      expect(find.byKey(Key('splitPattern_$key')), findsOneWidget);
    }
    await tester.ensureVisible(find.byKey(const Key('splitPattern_2-1-1')));
    await tester.tap(find.byKey(const Key('splitPattern_2-1-1')));
    await tester.pumpAndSettle();
    expect(chords(), ['C', 'C', 'C']);
    expect(find.text('Bar split'), findsOneWidget);

    // The chord of the next part is asked right away; closing the sheet
    // keeps that part and the rest as they are.
    expect(
      tester.widget<Text>(find.byKey(const Key('harmonySheetTitle'))).data,
      'Bar 1 · beat 3 · part 2 of 3',
    );
    await tester.tapAt(const Offset(195, 40));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('harmonySheetTitle')), findsNothing);
    expect(chords(), ['C', 'C', 'C']);

    // A split bar changes its chords one by one and merges back explicitly;
    // whole-bar chord actions are gone.
    await tester.tap(find.text('C').first);
    await tester.pumpAndSettle();
    expect(find.text('Bar 1'), findsOneWidget);
    expect(find.text('Change split'), findsOneWidget);
    expect(find.byKey(const Key('barActionChangeChord')), findsNothing);
    expect(find.byKey(const Key('barActionReplaceChord')), findsNothing);
    expect(find.byKey(const Key('barActionVoicings')), findsNothing);
    expect(find.text('Chords in this bar'), findsOneWidget);
    expect(
      find.textContaining('Beat 3 · 1 beat', findRichText: true),
      findsOneWidget,
    );
    final segments = container
        .read(songwriterProvider)
        .sections
        .single
        .lanes
        .single
        .blocks
        .single
        .chordSegments;
    for (final segment in segments) {
      expect(
        find.byKey(Key('barActionChangeSegment_${segment.id}')),
        findsOneWidget,
      );
    }

    // Change opens the usual chord wheel for that chord alone.
    await tester.tap(
      find.byKey(Key('barActionChangeSegment_${segments[1].id}')),
    );
    await tester.pumpAndSettle();
    expect(find.byType(ChordWheel), findsOneWidget);
    expect(find.byKey(const Key('lyricInput')), findsNothing);
    await tester.tapAt(const Offset(195, 40));
    await tester.pumpAndSettle();

    // Merge brings back one chord, with undo.
    await tester.tap(find.text('C').first);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('barActionMergeBar')));
    await tester.tap(find.byKey(const Key('barActionMergeBar')));
    await tester.pumpAndSettle();
    expect(chords(), isEmpty);
    expect(find.text('Bar merged'), findsOneWidget);
    expect(tester.takeException(), isNull);
    // Let the undo snack bar time out.
    await tester.pump(const Duration(seconds: 10));
    await tester.pumpAndSettle();
  });

  testWidgets('an empty bar splits and asks for the chord of each part', (
    tester,
  ) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    await tester.runAsync(() async {
      final saves = container.read(saveSystemProvider.notifier);
      await saves.hydrate();
      saves.selectProject(
        saves.createProject(
          'Split',
          const ProjectConfig(
            defaultHarmonyInstrument: HarmonyLaneInstrument.piano,
          ),
        )!,
      );
      final writer = container.read(songwriterProvider.notifier);
      await writer.reconcileCurrentProject();
      // Without a key the sheet shows the tappable root/quality picker.
      writer.setKey(null, null);
      writer.addSection(label: 'Verse', lengthBars: 2);
    });
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: Scaffold(body: SongwriterScreenSheet())),
      ),
    );
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pumpAndSettle();

    Future<void> pick(int rootPc, String quality) async {
      await tester.ensureVisible(find.byKey(Key('harmonyRoot_$rootPc')));
      await tester.tap(find.byKey(Key('harmonyRoot_$rootPc')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(Key('harmonyQuality_$quality')));
      await tester.tap(find.byKey(Key('harmonyQuality_$quality')));
      await tester.pumpAndSettle();
    }

    String? sheetTitle() =>
        find.byKey(const Key('harmonySheetTitle')).evaluate().isEmpty
        ? null
        : tester.widget<Text>(find.byKey(const Key('harmonySheetTitle'))).data;

    await tester.tap(find.text('·').first);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('barActionSplitBar')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('splitPattern_2-2')));
    await tester.pumpAndSettle();

    expect(sheetTitle(), 'Bar 1 · beat 1 · part 1 of 2');
    await pick(0, '');
    expect(sheetTitle(), 'Bar 1 · beat 3 · part 2 of 2');
    await pick(7, '');
    expect(sheetTitle(), isNull);

    final block = container
        .read(songwriterProvider)
        .sections
        .single
        .lanes
        .single
        .blocks
        .single;
    expect(block.chordSymbol, 'C');
    expect(
      [for (final s in block.chordSegments) (s.chordSymbol, s.startTick)],
      [('C', 0), ('G', 8)],
    );
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(seconds: 10));
    await tester.pumpAndSettle();
  });
}
