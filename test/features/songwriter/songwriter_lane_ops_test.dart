import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:muzician/features/songwriter/songwriter_screen.dart';
import 'package:muzician/models/songwriter.dart';
import 'package:muzician/store/songwriter_store.dart';
import 'package:muzician/features/songwriter/songwriter_screen_sheet.dart';
import 'package:muzician/features/songwriter/songwriter_section_ops_dialogs.dart';

import '../../support/writer_actions.dart';

Future<ProviderContainer> _pumpWriter(WidgetTester tester) async {
  final container = ProviderContainer();
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(home: Scaffold(body: SongwriterScreen())),
    ),
  );
  await tester.pumpAndSettle();
  return container;
}

/// Opens the two lane dialogs without a menu: the section no longer lists
/// them, they belong to the lane.
ConsumerStatefulElement _writerElement(WidgetTester tester) =>
    tester.element(find.byType(SongwriterScreenSheet))
        as ConsumerStatefulElement;

void _addDrum(
  SongwriterNotifier notifier,
  String sectionId, {
  required int span,
}) {
  notifier.runHistoryGroup(() {
    final laneId = notifier.addLane(
      sectionId: sectionId,
      kind: SongLaneKind.drum,
      label: 'Beat',
    );
    final patternId = notifier.addDrumPattern(name: 'Pattern');
    notifier.addDrumBlock(
      sectionId: sectionId,
      laneId: laneId,
      patternId: patternId,
      startBar: 0,
      spanBars: span,
    );
  });
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('Reorder lanes moves a lane up within its kind and persists', (
    tester,
  ) async {
    final container = await _pumpWriter(tester);
    final notifier = container.read(songwriterProvider.notifier);
    notifier.addSection(label: 'Song', lengthBars: 8);
    await tester.pump();
    final section = container.read(songwriterProvider).sections.single;
    final secondId = notifier.addLane(
      sectionId: section.id,
      kind: SongLaneKind.harmony,
      label: 'Second harmony',
    );
    await tester.pumpAndSettle();

    final writer = _writerElement(tester);
    unawaited(showReorderLanesDialog(writer, writer, sectionId: section.id));
    await tester.pumpAndSettle();
    expect(find.byKey(Key('reorderLaneRow_$secondId')), findsOneWidget);
    expect(find.byKey(Key('reorderLaneUp_$secondId')), findsOneWidget);
    // 44px arrow targets inside the dialog row.
    final upSize = tester.getSize(find.byKey(Key('reorderLaneUp_$secondId')));
    expect(upSize.width, greaterThanOrEqualTo(44));
    expect(upSize.height, greaterThanOrEqualTo(44));

    await tester.tap(find.byKey(Key('reorderLaneUp_$secondId')));
    await tester.pumpAndSettle();
    final lanes = container.read(songwriterProvider).sections.single.lanes;
    expect(
      lanes.firstWhere((l) => l.kind == SongLaneKind.harmony).id,
      secondId,
    );
    expect(lanes.map((l) => l.order).toList(), [0, 1]);

    await tester.tap(find.byKey(const Key('reorderLanesDone')));
    await tester.pumpAndSettle();
  });

  testWidgets('Move lane dialog refuses a placement past the destination', (
    tester,
  ) async {
    final container = await _pumpWriter(tester);
    final notifier = container.read(songwriterProvider.notifier);
    notifier.addSection(label: 'Long', lengthBars: 8);
    notifier.addSection(label: 'Short', lengthBars: 4);
    await tester.pump();
    final sections = container.read(songwriterProvider).sections;
    _addDrum(notifier, sections[0].id, span: 8);
    await tester.pumpAndSettle();
    final drum = container
        .read(songwriterProvider)
        .sections[0]
        .lanes
        .firstWhere((l) => l.kind == SongLaneKind.drum);

    final writer = _writerElement(tester);
    unawaited(
      showMoveLaneToSectionDialog(writer, writer, sectionId: sections[0].id),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('moveLaneLaneField')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Beat').last);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('moveLaneProblem')), findsOneWidget);
    expect(find.textContaining('past the end'), findsOneWidget);

    await tester.tap(find.byKey(const Key('moveLaneCancel')));
    await tester.pumpAndSettle();
    expect(
      container.read(songwriterProvider).sections[0].lanes.map((l) => l.id),
      contains(drum.id),
    );
  });

  testWidgets('Move lane dialog moves a fitting lane to the other section', (
    tester,
  ) async {
    final container = await _pumpWriter(tester);
    final notifier = container.read(songwriterProvider.notifier);
    notifier.addSection(label: 'A', lengthBars: 8);
    notifier.addSection(label: 'B', lengthBars: 8);
    await tester.pump();
    final sections = container.read(songwriterProvider).sections;
    _addDrum(notifier, sections[0].id, span: 2);
    await tester.pumpAndSettle();
    final drum = container
        .read(songwriterProvider)
        .sections[0]
        .lanes
        .firstWhere((l) => l.kind == SongLaneKind.drum);

    final writer = _writerElement(tester);
    unawaited(
      showMoveLaneToSectionDialog(writer, writer, sectionId: sections[0].id),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('moveLaneLaneField')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Beat').last);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('moveLaneProblem')), findsNothing);
    await tester.tap(find.byKey(const Key('moveLaneConfirm')));
    await tester.pumpAndSettle();

    final after = container.read(songwriterProvider).sections;
    expect(after[0].lanes.map((l) => l.id), isNot(contains(drum.id)));
    expect(after[1].lanes.map((l) => l.id), contains(drum.id));
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('Merge with next section dialog merges the two sections', (
    tester,
  ) async {
    final container = await _pumpWriter(tester);
    final notifier = container.read(songwriterProvider.notifier);
    notifier.addSection(label: 'A', lengthBars: 4);
    notifier.addSection(label: 'B', lengthBars: 4);
    await tester.pump();
    final sections = container.read(songwriterProvider).sections;

    await openSectionSheet(tester, sections[0].id);
    await tester.tap(find.byKey(Key('mergeSectionWithNext_${sections[0].id}')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('mergeSectionConfirm')), findsOneWidget);
    await tester.tap(find.byKey(const Key('mergeSectionConfirm')));
    await tester.pumpAndSettle();

    final after = container.read(songwriterProvider).sections;
    expect(after, hasLength(1));
    expect(after.single.label, 'A');
    expect(after.single.lengthBars, 8);
    await tester.pump(const Duration(seconds: 5));
  });
}
