import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:muzician/models/songwriter.dart';
import 'package:muzician/store/songwriter_store.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<(ProviderContainer, SongwriterNotifier)> twoSections({
    int firstBars = 8,
    int secondBars = 8,
    int drumSpan = 2,
  }) async {
    final c = ProviderContainer();
    addTearDown(c.dispose);
    final n = c.read(songwriterProvider.notifier);
    n.addSection(label: 'A', lengthBars: firstBars);
    n.addSection(label: 'B', lengthBars: secondBars);
    await pumpEventQueue();
    final first = c.read(songwriterProvider).sections.first;
    n.runHistoryGroup(() {
      final laneId = n.addLane(
        sectionId: first.id,
        kind: SongLaneKind.drum,
        label: 'Beat',
      );
      final patternId = n.addDrumPattern(name: 'Pattern');
      n.addDrumBlock(
        sectionId: first.id,
        laneId: laneId,
        patternId: patternId,
        startBar: 0,
        spanBars: drumSpan,
      );
    });
    await pumpEventQueue();
    return (c, n);
  }

  test('moveLaneToSection moves the lane and undo restores it', () async {
    final (c, n) = await twoSections();
    final sections = c.read(songwriterProvider).sections;
    final source = sections[0];
    final target = sections[1];
    final drum = source.lanes.firstWhere((l) => l.kind == SongLaneKind.drum);

    expect(
      n.moveLaneToSection(
        sourceSectionId: source.id,
        laneId: drum.id,
        targetSectionId: target.id,
      ),
      isTrue,
    );
    await pumpEventQueue();
    var after = c.read(songwriterProvider).sections;
    expect(after[0].lanes.map((l) => l.id), [source.lanes.first.id]);
    expect(after[1].lanes.last.id, drum.id);
    expect(after[1].lanes.last.blocks.single.spanBars, 2);

    expect(n.undo(), isTrue);
    await pumpEventQueue();
    after = c.read(songwriterProvider).sections;
    expect(after[0].lanes.map((l) => l.id), contains(drum.id));
    expect(after[1].lanes, hasLength(1));
  });

  test('moveLaneToSection refuses a placement past the target end', () async {
    final (c, n) = await twoSections(secondBars: 4, drumSpan: 8);
    final sections = c.read(songwriterProvider).sections;
    final drum = sections[0].lanes.firstWhere(
      (l) => l.kind == SongLaneKind.drum,
    );
    expect(
      n.moveLaneToSection(
        sourceSectionId: sections[0].id,
        laneId: drum.id,
        targetSectionId: sections[1].id,
      ),
      isFalse,
    );
    expect(n.lastLaneMoveError, contains('past the end'));
    expect(
      c.read(songwriterProvider).sections[0].lanes.map((l) => l.id),
      contains(drum.id),
    );
  });

  test('mergeSectionWithNext appends bars and undo restores both', () async {
    final (c, n) = await twoSections();
    final firstId = c.read(songwriterProvider).sections.first.id;
    expect(n.mergeSectionWithNext(firstId), isTrue);
    await pumpEventQueue();
    var sections = c.read(songwriterProvider).sections;
    expect(sections, hasLength(1));
    expect(sections.single.lengthBars, 16);
    // Empty Harmony lanes fuse; the Drum lane is this section's own, so its
    // block keeps its bar (only the second section's blocks offset).
    expect(
      sections.single.lanes.where((l) => l.kind == SongLaneKind.harmony),
      hasLength(1),
    );
    final drum = sections.single.lanes.firstWhere(
      (l) => l.kind == SongLaneKind.drum,
    );
    expect(drum.blocks.single.startBar, 0);

    expect(n.undo(), isTrue);
    await pumpEventQueue();
    sections = c.read(songwriterProvider).sections;
    expect(sections.map((s) => s.lengthBars), [8, 8]);
  });

  test('mergeSectionWithNext refuses the last section', () async {
    final c = ProviderContainer();
    addTearDown(c.dispose);
    final n = c.read(songwriterProvider.notifier);
    n.addSection(label: 'Only', lengthBars: 4);
    await pumpEventQueue();
    final id = c.read(songwriterProvider).sections.single.id;
    expect(n.mergeSectionWithNext(id), isFalse);
    expect(n.lastSectionMergeError, contains('last section'));
    expect(c.read(songwriterProvider).sections.single.lengthBars, 4);
  });

  test('moveLaneWithinKind swaps neighbours and renumbers order', () async {
    final c = ProviderContainer();
    addTearDown(c.dispose);
    final n = c.read(songwriterProvider.notifier);
    n.addSection(label: 'V', lengthBars: 8);
    await pumpEventQueue();
    final s = c.read(songwriterProvider).sections.single.id;
    n.addLane(sectionId: s, kind: SongLaneKind.harmony, label: 'A');
    n.addLane(sectionId: s, kind: SongLaneKind.harmony, label: 'B');
    await pumpEventQueue();

    final lanes = c.read(songwriterProvider).sections.single.lanes;
    final b = lanes.firstWhere((l) => l.label == 'B');
    n.moveLaneWithinKind(s, b.id, -1);
    await pumpEventQueue();
    var after = c.read(songwriterProvider).sections.single.lanes;
    expect(after.map((l) => l.label).toList(), [null, 'B', 'A']);
    expect(after.map((l) => l.order).toList(), [0, 1, 2]);

    // The first lane of the kind cannot move up further.
    final firstHarmony = after.firstWhere(
      (l) => l.kind == SongLaneKind.harmony,
    );
    n.moveLaneWithinKind(s, firstHarmony.id, -1);
    await pumpEventQueue();
    after = c.read(songwriterProvider).sections.single.lanes;
    expect(after.map((l) => l.label).toList(), [null, 'B', 'A']);
    // The persisted form carries the new order.
    final roundTripped = SongwriterProjectSnapshot.fromJson(
      c.read(songwriterProvider).toJson(),
    );
    expect(roundTripped.sections.single.lanes.map((l) => l.order), [0, 1, 2]);
  });
}
