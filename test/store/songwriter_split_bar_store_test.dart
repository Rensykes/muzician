import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:muzician/models/harmony_lane_instrument.dart';
import 'package:muzician/models/project_config.dart';
import 'package:muzician/models/songwriter.dart';
import 'package:muzician/schema/rules/songwriter_play_along_rules.dart'
    show playAlongTimeline;
import 'package:muzician/schema/rules/songwriter_playback_rules.dart'
    show flattenPlaybackEvents;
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
    int spanBars = 1,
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
        spanBars: spanBars,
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

  /// Puts an imported-style block (literal chords, not authored) on bar 2.
  Future<void> addImported(
    ProviderContainer container,
    SongwriterNotifier writer, {
    List<ChordSegment> segments = const [
      ChordSegment(
        id: 'a',
        startTick: 0,
        spanTicks: 8,
        chordSymbol: 'Cadd9',
        chordRootPc: 0,
        chordQuality: 'add9',
        romanNumeral: 'Iadd9 (file)',
        midiNotes: [48, 55, 62, 64],
        librarySaveIds: ['lib-a'],
      ),
      ChordSegment(
        id: 'b',
        startTick: 8,
        spanTicks: 8,
        chordSymbol: 'G',
        chordRootPc: 7,
        chordQuality: '',
        romanNumeral: 'V (file)',
        midiNotes: [43, 50, 55, 59],
      ),
    ],
  }) async {
    final project = container.read(songwriterProvider);
    await writer.loadProject(
      project.copyWith(
        sections: [
          for (final section in project.sections)
            section.copyWith(
              lanes: [
                for (final lane in section.lanes)
                  lane.copyWith(
                    blocks: [
                      ...lane.blocks,
                      SongBlock(
                        id: 'imported',
                        startBar: 1,
                        spanBars: 1,
                        chordSymbol: segments.first.chordSymbol,
                        romanNumeral: segments.first.romanNumeral,
                        chordSegments: segments,
                      ),
                    ],
                  ),
              ],
            ),
        ],
      ),
    );
  }

  test('a chord of several bars splits every bar the same way', () async {
    final (:container, :writer, :sectionId, :laneId, :blockId) = await makeBar(
      spanBars: 2,
    );
    expect(
      writer.splitHarmonyBar(
        sectionId: sectionId,
        laneId: laneId,
        blockId: blockId,
        beats: const [2, 2],
      ),
      isTrue,
    );
    final segments = blockOf(container, blockId).chordSegments;
    expect(
      [for (final s in segments) (s.startTick, s.spanTicks)],
      [(0, 8), (8, 8), (16, 8), (24, 8)],
    );
    expect(segments.every((s) => s.chordSymbol == 'C'), isTrue);
  });

  test('an imported bar splits, changes and merges', () async {
    final (:container, :writer, :sectionId, :laneId, :blockId) =
        await makeBar();
    await addImported(container, writer);
    expect(writer.canSplitHarmonyBlock(blockOf(container, 'imported')), isTrue);

    // Regrouped parts keep the file's chords, names and shapes as they are.
    writer.splitHarmonyBar(
      sectionId: sectionId,
      laneId: laneId,
      blockId: 'imported',
      beats: const [1, 1, 1, 1],
    );
    var parts = blockOf(container, 'imported').chordSegments;
    expect(parts.map((s) => s.chordSymbol), ['Cadd9', 'Cadd9', 'G', 'G']);
    expect(parts.every((s) => !s.authored), isTrue);
    expect(parts.first.librarySaveIds, ['lib-a']);
    expect(parts.first.romanNumeral, 'Iadd9 (file)');

    // Changing a part makes it a Writer chord, without the file's shape.
    writer.updateHarmonySegment(
      sectionId: sectionId,
      laneId: laneId,
      blockId: 'imported',
      segmentId: parts[1].id,
      content: chordContent('Am', 9, 'm'),
    );
    parts = blockOf(container, 'imported').chordSegments;
    expect(parts[1].chordSymbol, 'Am');
    expect(parts[1].authored, isTrue);
    expect(parts[1].librarySaveIds, isEmpty);
    expect(parts[0].authored, isFalse);

    // Merging keeps the first chord as the bar's chord.
    final mergedOk = writer.mergeHarmonyBar(
      sectionId: sectionId,
      laneId: laneId,
      blockId: 'imported',
    );
    expect(mergedOk, isTrue, reason: writer.lastHarmonyMutationError);
    final merged = blockOf(container, 'imported');
    expect(merged.chordSegments, isEmpty);
    expect(merged.chordSymbol, 'Cadd9');
  });

  test('changing an imported single chord replaces what plays', () async {
    final (:container, :writer, :sectionId, :laneId, :blockId) =
        await makeBar();
    await addImported(
      container,
      writer,
      segments: const [
        ChordSegment(
          id: 'only',
          startTick: 0,
          spanTicks: 16,
          chordSymbol: 'Abm6',
          romanNumeral: 'ivm6 (file)',
          midiNotes: [44, 51, 53, 59],
        ),
      ],
    );
    expect(
      writer.updateHarmonyBlock(
        sectionId: sectionId,
        laneId: laneId,
        blockId: 'imported',
        content: chordContent('G', 7, ''),
      ),
      isTrue,
    );
    final block = blockOf(container, 'imported');
    expect(block.chordSymbol, 'G');
    // The file's chord no longer overrides the new one in playback.
    expect(block.chordSegments, isEmpty);
  });

  test('a time-signature change fits split bars to the new bar', () async {
    final (:container, :writer, :sectionId, :laneId, :blockId) =
        await makeBar();
    writer.splitHarmonyBar(
      sectionId: sectionId,
      laneId: laneId,
      blockId: blockId,
      beats: const [2, 1, 1],
    );
    final parts = blockOf(container, blockId).chordSegments;
    writer.updateHarmonySegment(
      sectionId: sectionId,
      laneId: laneId,
      blockId: blockId,
      segmentId: parts[1].id,
      content: chordContent('G', 7, ''),
    );
    writer.updateHarmonySegment(
      sectionId: sectionId,
      laneId: laneId,
      blockId: blockId,
      segmentId: parts[2].id,
      content: chordContent('Am', 9, 'm'),
    );

    // 3/4: the part on beat 4 has no beat left; the one before ends the bar.
    writer.setMeter(beatsPerBar: 3, beatUnit: 4);
    var now = blockOf(container, blockId).chordSegments;
    expect(
      [for (final s in now) (s.chordSymbol, s.startTick, s.spanTicks)],
      [('C', 0, 8), ('G', 8, 4)],
    );

    // Back to 4/4: the last part grows to the bar end.
    writer.setMeter(beatsPerBar: 4, beatUnit: 4);
    now = blockOf(container, blockId).chordSegments;
    expect(
      [for (final s in now) (s.chordSymbol, s.startTick, s.spanTicks)],
      [('C', 0, 8), ('G', 8, 8)],
    );

    // 2/4: only the bar's own chord is left, so it is a plain bar again.
    writer.setMeter(beatsPerBar: 2, beatUnit: 4);
    expect(blockOf(container, blockId).chordSegments, isEmpty);
    expect(blockOf(container, blockId).chordSymbol, 'C');
  });

  test('duplicating a Harmony lane keeps the parts of a split bar', () async {
    final (:container, :writer, :sectionId, :laneId, :blockId) =
        await makeBar();
    writer.splitHarmonyBar(
      sectionId: sectionId,
      laneId: laneId,
      blockId: blockId,
      beats: const [2, 2],
    );
    writer.updateHarmonySegment(
      sectionId: sectionId,
      laneId: laneId,
      blockId: blockId,
      segmentId: blockOf(container, blockId).chordSegments[1].id,
      content: chordContent('G', 7, ''),
    );
    final source = blockOf(container, blockId);

    final copyId = await writer.duplicateHarmonyLane(
      sectionId: sectionId,
      laneId: laneId,
    );

    final copy = container
        .read(songwriterProvider)
        .sections
        .single
        .lanes
        .singleWhere((lane) => lane.id == copyId)
        .blocks
        .single;
    expect(copy.id, isNot(source.id));
    expect(copy.saveId, source.saveId);
    expect(
      [
        for (final part in copy.chordSegments)
          (part.chordSymbol, part.startTick, part.spanTicks, part.authored),
      ],
      [('C', 0, 8, true), ('G', 8, 8, true)],
    );
    expect(
      copy.chordSegments.map((part) => part.id),
      everyElement(isNot(isIn(source.chordSegments.map((part) => part.id)))),
    );
    expect(blockOf(container, blockId).toJson(), source.toJson());
  });

  test('a part that repeats the chord before it is held, not struck', () async {
    final (:container, :writer, :sectionId, :laneId, :blockId) =
        await makeBar();
    writer.splitHarmonyBar(
      sectionId: sectionId,
      laneId: laneId,
      blockId: blockId,
      beats: const [2, 2],
    );
    final saves = container.read(saveSystemProvider);
    List<int> ticksWithNotes() => [
      for (final event in flattenPlaybackEvents(
        container.read(songwriterProvider),
        saves.saves,
        projectId: saves.selectedProjectId,
        folders: saves.folders,
      ))
        if (event.midiNotes.isNotEmpty && event.tick < 16) event.tick,
    ];
    expect(ticksWithNotes(), [0]);
    expect(
      playAlongTimeline(
            container.read(songwriterProvider).sections,
            measureTicks: 16,
          )
          .where((chord) => chord.startTick < 16)
          .map((c) => (c.startTick, c.endTick)),
      [(0, 16)],
    );

    final second = blockOf(container, blockId).chordSegments[1];
    writer.updateHarmonySegment(
      sectionId: sectionId,
      laneId: laneId,
      blockId: blockId,
      segmentId: second.id,
      content: chordContent('G', 7, ''),
    );
    expect(ticksWithNotes(), [0, 8]);
  });
}
