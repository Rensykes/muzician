import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:muzician/models/harmony_lane_instrument.dart';
import 'package:muzician/models/project_config.dart';
import 'package:muzician/models/songwriter.dart';
import 'package:muzician/schema/rules/songwriter_rules.dart'
    show makeHarmonyBlock;
import 'package:muzician/store/save_system_store.dart';
import 'package:muzician/store/songwriter_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  /// A project in C major with one Piano section holding a C chord on bar 1.
  Future<
    ({
      ProviderContainer container,
      SongwriterNotifier writer,
      String sectionId,
      String laneId,
      String blockId,
    })
  >
  makeBar({
    HarmonyLaneInstrument instrument = HarmonyLaneInstrument.piano,
  }) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final saves = container.read(saveSystemProvider.notifier);
    await saves.hydrate();
    final projectId = saves.createProject(
      'Split test',
      ProjectConfig(defaultHarmonyInstrument: instrument),
    )!;
    saves.selectProject(projectId);
    final writer = container.read(songwriterProvider.notifier);
    await writer.reconcileCurrentProject();
    writer.setKey(0, 'major');
    writer.addSection(label: 'Verse', lengthBars: 4);
    final section = container.read(songwriterProvider).sections.single;
    final lane = section.lanes.single;
    final result = writer.addHarmonyChord(
      sectionId: section.id,
      laneId: lane.id,
      block: makeHarmonyBlock(
        startBar: 0,
        spanBars: 1,
        chordSymbol: 'C',
        chordQuality: '',
        chordRootPc: 0,
        chordNotes: const ['C', 'E', 'G'],
        romanNumeral: 'I',
      ),
    );
    expect(result.success, isTrue);
    await writer.reconcileCurrentProject();
    return (
      container: container,
      writer: writer,
      sectionId: section.id,
      laneId: lane.id,
      blockId: result.blockId!,
    );
  }

  SongBlock blockOf(ProviderContainer container, String blockId) => container
      .read(songwriterProvider)
      .sections
      .expand((section) => section.lanes)
      .expand((lane) => lane.blocks)
      .singleWhere((block) => block.id == blockId);

  SongBlock chordContent(String symbol, int rootPc, String quality) =>
      makeHarmonyBlock(
        startBar: 0,
        spanBars: 1,
        chordSymbol: symbol,
        chordQuality: quality,
        chordRootPc: rootPc,
        chordNotes: switch (symbol) {
          'G' => const ['G', 'B', 'D'],
          'Am' => const ['A', 'C', 'E'],
          'F' => const ['F', 'A', 'C'],
          _ => throw ArgumentError(symbol),
        },
      );

  test('a split copies the bar chord into each part, one undo step', () async {
    final (:container, :writer, :sectionId, :laneId, :blockId) =
        await makeBar();
    final before = blockOf(container, blockId);
    expect(writer.canSplitHarmonyBlock(before), isTrue);

    expect(
      writer.splitHarmonyBar(
        sectionId: sectionId,
        laneId: laneId,
        blockId: blockId,
        beats: const [2, 1, 1],
      ),
      isTrue,
    );
    final split = blockOf(container, blockId);
    expect(
      [for (final s in split.chordSegments) (s.startTick, s.spanTicks)],
      [(0, 8), (8, 4), (12, 4)],
    );
    for (final segment in split.chordSegments) {
      expect(segment.authored, isTrue);
      expect(segment.chordSymbol, 'C');
      expect(segment.romanNumeral, 'I');
      // The bar's own Piano voicing, so nothing changes to the ear.
      expect(segment.midiNotes, isNotEmpty);
    }
    // The bar keeps its canonical Save and placement.
    expect(split.saveId, before.saveId);
    expect(split.chordSymbol, 'C');

    expect(writer.undo(), isTrue);
    expect(blockOf(container, blockId).chordSegments, isEmpty);
  });

  test('parts must fill the bar', () async {
    final (:container, :writer, :sectionId, :laneId, :blockId) =
        await makeBar();
    for (final beats in [
      const [2, 1],
      const [4],
      const [2, 2, 1],
      const [3, 0, 1],
    ]) {
      expect(
        writer.splitHarmonyBar(
          sectionId: sectionId,
          laneId: laneId,
          blockId: blockId,
          beats: beats,
        ),
        isFalse,
        reason: '$beats',
      );
    }
    expect(blockOf(container, blockId).chordSegments, isEmpty);
  });

  test('changing a part sets its chord and voicing only', () async {
    final (:container, :writer, :sectionId, :laneId, :blockId) =
        await makeBar();
    writer.splitHarmonyBar(
      sectionId: sectionId,
      laneId: laneId,
      blockId: blockId,
      beats: const [2, 2],
    );
    final second = blockOf(container, blockId).chordSegments[1];
    final content = chordContent('G', 7, '');
    expect(
      writer.updateHarmonySegment(
        sectionId: sectionId,
        laneId: laneId,
        blockId: blockId,
        segmentId: second.id,
        content: content.copyWith(romanNumeral: 'V'),
      ),
      isTrue,
    );
    final segments = blockOf(container, blockId).chordSegments;
    expect(segments.map((s) => s.chordSymbol), ['C', 'G']);
    expect(segments[1].romanNumeral, 'V');
    expect(segments[1].startTick, 8);
    expect(segments[1].spanTicks, 8);
    // A G voicing: every pitch a G, B or D.
    expect(segments[1].midiNotes, isNotEmpty);
    expect(
      segments[1].midiNotes.map((m) => m % 12).toSet().difference({7, 11, 2}),
      isEmpty,
    );
    expect(segments[0].midiNotes, isNot(segments[1].midiNotes));

    // A part cannot become silent: merging is the way back to one chord.
    expect(
      writer.updateHarmonySegment(
        sectionId: sectionId,
        laneId: laneId,
        blockId: blockId,
        segmentId: second.id,
        content: const SongBlock(
          id: 'x',
          startBar: 0,
          spanBars: 1,
          isSilent: true,
        ),
      ),
      isFalse,
    );
  });

  test('regrouping keeps the chord sounding where each part starts', () async {
    final (:container, :writer, :sectionId, :laneId, :blockId) =
        await makeBar();
    writer.splitHarmonyBar(
      sectionId: sectionId,
      laneId: laneId,
      blockId: blockId,
      beats: const [2, 2],
    );
    final second = blockOf(container, blockId).chordSegments[1];
    writer.updateHarmonySegment(
      sectionId: sectionId,
      laneId: laneId,
      blockId: blockId,
      segmentId: second.id,
      content: chordContent('Am', 9, 'm'),
    );

    writer.splitHarmonyBar(
      sectionId: sectionId,
      laneId: laneId,
      blockId: blockId,
      beats: const [1, 1, 1, 1],
    );
    expect(
      blockOf(container, blockId).chordSegments.map((s) => s.chordSymbol),
      ['C', 'C', 'Am', 'Am'],
    );
  });

  test('merging keeps the first chord and undoes in one step', () async {
    final (:container, :writer, :sectionId, :laneId, :blockId) =
        await makeBar();
    writer.splitHarmonyBar(
      sectionId: sectionId,
      laneId: laneId,
      blockId: blockId,
      beats: const [2, 2],
    );
    final first = blockOf(container, blockId).chordSegments[0];
    writer.updateHarmonySegment(
      sectionId: sectionId,
      laneId: laneId,
      blockId: blockId,
      segmentId: first.id,
      content: chordContent('F', 5, ''),
    );

    expect(
      writer.mergeHarmonyBar(
        sectionId: sectionId,
        laneId: laneId,
        blockId: blockId,
      ),
      isTrue,
    );
    final merged = blockOf(container, blockId);
    expect(merged.chordSegments, isEmpty);
    expect(merged.chordSymbol, 'F');
    expect(merged.chordRootPc, 5);

    expect(writer.undo(), isTrue);
    final restored = blockOf(container, blockId);
    expect(restored.chordSymbol, 'C');
    expect(restored.chordSegments.map((s) => s.chordSymbol), ['F', 'C']);
  });

  test('numerals of split chords follow the key; imported ones stay', () async {
    final (:container, :writer, :sectionId, :laneId, :blockId) =
        await makeBar();
    writer.splitHarmonyBar(
      sectionId: sectionId,
      laneId: laneId,
      blockId: blockId,
      beats: const [2, 2],
    );
    writer.setKey(7, 'major'); // G major: C is IV
    expect(
      blockOf(container, blockId).chordSegments.map((s) => s.romanNumeral),
      ['IV', 'IV'],
    );

    // An imported bar keeps the numerals written in its file.
    const imported = SongBlock(
      id: 'imported',
      startBar: 1,
      spanBars: 1,
      chordSegments: [
        ChordSegment(
          id: 'a',
          startTick: 0,
          spanTicks: 8,
          chordSymbol: 'C',
          chordRootPc: 0,
          chordQuality: '',
          romanNumeral: 'I (file)',
        ),
        ChordSegment(
          id: 'b',
          startTick: 8,
          spanTicks: 8,
          chordSymbol: 'G',
          chordRootPc: 7,
          chordQuality: '',
          romanNumeral: 'V (file)',
        ),
      ],
    );
    final project = container.read(songwriterProvider);
    await writer.loadProject(
      project.copyWith(
        sections: [
          for (final section in project.sections)
            section.copyWith(
              lanes: [
                for (final lane in section.lanes)
                  lane.copyWith(blocks: [...lane.blocks, imported]),
              ],
            ),
        ],
      ),
    );
    writer.setKey(2, 'major');
    final importedNow = blockOf(container, 'imported');
    expect(importedNow.chordSegments.map((s) => s.romanNumeral), [
      'I (file)',
      'V (file)',
    ]);
    expect(writer.canSplitHarmonyBlock(importedNow), isFalse);
    expect(
      writer.mergeHarmonyBar(
        sectionId: sectionId,
        laneId: laneId,
        blockId: 'imported',
      ),
      isFalse,
    );
  });

  test('a split chord survives a save round trip', () async {
    final (:container, :writer, :sectionId, :laneId, :blockId) =
        await makeBar();
    writer.splitHarmonyBar(
      sectionId: sectionId,
      laneId: laneId,
      blockId: blockId,
      beats: const [3, 1],
    );
    await writer.reconcileCurrentProject();
    final json = container.read(songwriterProvider).toJson();
    final restored = SongwriterProjectSnapshot.fromJson(json);
    final segments =
        restored.sections.single.lanes.single.blocks.single.chordSegments;
    expect(segments.map((s) => (s.authored, s.spanTicks)), [
      (true, 12),
      (true, 4),
    ]);
  });
}
