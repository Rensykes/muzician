import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:muzician/models/harmony_lane_instrument.dart';
import 'package:muzician/models/project_config.dart';
import 'package:muzician/models/songwriter.dart';
import 'package:muzician/schema/rules/songwriter_rules.dart';
import 'package:muzician/schema/rules/songwriter_track_rules.dart';
import 'package:muzician/schema/rules/songwriter_voicing_rules.dart';
import 'package:muzician/store/save_system_store.dart';
import 'package:muzician/store/songwriter_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The tracks of the song through the edits of the Writer.
void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  late ProviderContainer container;
  late SongwriterNotifier writer;
  List<SongSection> sections() => container.read(songwriterProvider).sections;
  SongLane lane(int section, String id) =>
      sections()[section].lanes.singleWhere((lane) => lane.id == id);

  /// Sections of [bars] bars, each with its first chord track.
  void start(List<int> bars) {
    container = ProviderContainer();
    addTearDown(container.dispose);
    final saves = container.read(saveSystemProvider.notifier);
    saves.selectProject(
      saves.createProject(
        'Song',
        const ProjectConfig(
          defaultHarmonyInstrument: HarmonyLaneInstrument.fretboard,
        ),
      )!,
    );
    writer = container.read(songwriterProvider.notifier);
    for (final (index, length) in bars.indexed) {
      writer.addSection(label: 'S$index', lengthBars: length);
    }
  }

  void addChord(int section, String laneId, int bar) => writer.addHarmonyChord(
    sectionId: sections()[section].id,
    laneId: laneId,
    block: makeHarmonyBlock(
      startBar: bar,
      spanBars: 1,
      chordSymbol: 'C',
      chordRootPc: 0,
      chordQuality: '',
      chordNotes: const ['C', 'E', 'G'],
    ),
  );

  /// Gives the chord track [chordsId] a rhythm over [bars] bars.
  String addRhythm(
    int section,
    String chordsId,
    String pattern, {
    int bars = 4,
  }) {
    final sectionId = sections()[section].id;
    final id = writer.addLane(
      sectionId: sectionId,
      kind: SongLaneKind.guitarStrum,
    );
    writer.setLaneAnchorLane(
      sectionId: sectionId,
      laneId: id,
      harmonyLaneId: chordsId,
    );
    writer.addGuitarStrumBlock(
      sectionId: sectionId,
      laneId: id,
      patternId: writer.addGuitarStrumPattern(
        name: pattern,
        lengthTicks: container.read(songwriterProvider).config.measureTicks,
      ),
      startBar: 0,
      spanBars: bars,
    );
    return id;
  }

  /// The rhythms each chord track of [section] plays, by track.
  Map<String, Set<String>> rhythms(SongSection section) {
    final names = {
      for (final pattern
          in container.read(songwriterProvider).guitarStrumPatterns)
        pattern.id: pattern.name,
    };
    return {
      for (final lane in section.lanes)
        if (lane.kind == SongLaneKind.harmony)
          laneTrackId(section, lane): {
            for (final rhythm in section.lanes)
              if (rhythm.kind == SongLaneKind.guitarStrum &&
                  rhythm.anchorLaneId == lane.id)
                for (final block in rhythm.blocks) names[block.patternId]!,
          },
    };
  }

  test(
    'a new section goes on with the first chord track of the one before',
    () {
      start([4]);
      final first = sections().single.lanes.single;
      writer.renameLane(
        sectionId: sections().single.id,
        laneId: first.id,
        label: 'Acoustic',
      );
      writer.addSection(label: 'Next', lengthBars: 4);
      final next = sections().last.lanes.single;
      expect(next.id, isNot(first.id));
      expect((next.trackId, next.label), (first.id, 'Acoustic'));
      expect(next.blocks, isEmpty);
    },
  );

  test(
    'a chord track moves with its rhythm and voicings in one undo',
    () async {
      start([4, 4]);
      final chords = sections().first.lanes.single.id;
      addChord(0, chords, 0);
      final block = lane(0, chords).blocks.single;
      await writer.acceptVoicingSuggestion(
        sectionId: sections().first.id,
        harmonyBlockId: block.id,
        suggestion: suggestVoicings(chordRootPc: 0, quality: '').first,
      );
      final rhythm = addRhythm(0, chords, 'Folk');
      final voicing = sections().first.lanes
          .singleWhere((lane) => lane.kind == SongLaneKind.save)
          .id;
      final before = sections();

      expect(
        writer.moveLaneToSection(
          sourceSectionId: before.first.id,
          laneId: chords,
          targetSectionId: before.last.id,
        ),
        isTrue,
      );
      expect(sections().first.lanes, isEmpty);
      for (final id in [chords, rhythm, voicing]) {
        expect(
          lane(1, id).blocks,
          before.first.lanes.singleWhere((lane) => lane.id == id).blocks,
        );
      }
      expect(lane(1, rhythm).anchorLaneId, chords);
      expect(lane(1, voicing).anchorLaneId, chords);

      expect(writer.undo(), isTrue);
      expect(sections(), before);
    },
  );

  test('two rhythms stay on their tracks through Move bars and Merge', () {
    start([8]);
    final sectionId = sections().single.id;
    final folk = sections().single.lanes.single.id;
    final rock = writer.addLane(
      sectionId: sectionId,
      kind: SongLaneKind.harmony,
      harmonyInstrument: HarmonyLaneInstrument.fretboard,
      newTrack: true,
    );
    for (final id in [folk, rock]) {
      for (var bar = 0; bar < 8; bar++) {
        addChord(0, id, bar);
      }
    }
    addRhythm(0, folk, 'Folk', bars: 8);
    addRhythm(0, rock, 'Rock', bars: 8);
    final expected = {
      folk: {'Folk'},
      rock: {'Rock'},
    };

    expect(
      writer.moveBarsToNewSection(
        sectionId: sectionId,
        fromBar: 4,
        toBarExclusive: 8,
      ),
      isTrue,
    );
    expect(sections().map(rhythms), [expected, expected]);

    expect(writer.mergeSectionWithNext(sectionId), isTrue);
    expect(rhythms(sections().single), expected);
    expect(sections().single.lanes, hasLength(4));
  });

  group('addSongTrack', () {
    test('brings a chord track with its sound and rhythm', () {
      start([4, 6]);
      final first = sections().first;
      final track = writer.addLane(
        sectionId: first.id,
        kind: SongLaneKind.harmony,
        harmonyInstrument: HarmonyLaneInstrument.piano,
        label: 'Keys',
        newTrack: true,
      );
      writer.setLaneVolume(sectionId: first.id, laneId: track, volume: 0.3);
      writer.setLanePan(sectionId: first.id, laneId: track, pan: 0.5);
      addChord(0, track, 0);
      final rhythm = addRhythm(0, track, 'Bossa');
      final before = sections();

      final added = writer.addSongTrack(
        sectionId: before.last.id,
        trackId: track,
      )!;
      final section = sections().last;
      final chords = lane(1, added);
      expect(chords.trackId, track);
      expect((chords.label, chords.volume, chords.pan), ('Keys', 0.3, 0.5));
      expect(chords.harmonyInstrument, HarmonyLaneInstrument.piano);
      expect(chords.blocks, isEmpty);
      final strum = section.lanes.last;
      expect(
        (strum.kind, strum.anchorLaneId),
        (SongLaneKind.guitarStrum, added),
      );
      expect(
        [for (final b in strum.blocks) (b.patternId, b.startBar, b.spanBars)],
        [(lane(0, rhythm).blocks.single.patternId, 0, 6)],
      );
      expect(section.lanes.map((lane) => lane.order), [0, 1, 2]);

      // It is there now, and one undo takes it all back.
      expect(
        writer.addSongTrack(sectionId: section.id, trackId: track),
        isNull,
      );
      expect(writer.undo(), isTrue);
      expect(sections(), before);
    });

    test('takes the track as it is in the nearest section', () {
      start([4, 4, 4]);
      final drums = writer.addLane(
        sectionId: sections()[0].id,
        kind: SongLaneKind.drum,
        label: 'Kit',
      );
      final near = writer.addLane(
        sectionId: sections()[1].id,
        kind: SongLaneKind.drum,
        label: 'Kit',
      );
      expect(lane(1, near).trackId, drums);
      writer.setLaneVolume(
        sectionId: sections()[1].id,
        laneId: near,
        volume: 0.2,
      );
      final added = writer.addSongTrack(
        sectionId: sections()[2].id,
        trackId: drums,
      )!;
      expect(lane(2, added).volume, 0.2);
      expect(
        writer.addSongTrack(sectionId: sections()[2].id, trackId: 'gone'),
        isNull,
      );
    });
  });

  test('a new track is not one the song has, an automatic lane is', () {
    start([4, 4]);
    final riff = writer.addLane(
      sectionId: sections().first.id,
      kind: SongLaneKind.melody,
    );
    final fresh = writer.addLane(
      sectionId: sections().last.id,
      kind: SongLaneKind.melody,
      newTrack: true,
    );
    expect(lane(1, fresh).trackId, fresh);
    final next = writer.addLane(
      sectionId: sections().last.id,
      kind: SongLaneKind.melody,
    );
    expect(lane(1, next).trackId, riff);
  });

  test('a duplicate is another track, with the rhythm and voicings', () async {
    start([4]);
    final chords = sections().single.lanes.single.id;
    addChord(0, chords, 0);
    await writer.acceptVoicingSuggestion(
      sectionId: sections().single.id,
      harmonyBlockId: lane(0, chords).blocks.single.id,
      suggestion: suggestVoicings(chordRootPc: 0, quality: '').first,
    );
    addRhythm(0, chords, 'Folk');
    await writer.duplicateHarmonyLane(
      sectionId: sections().single.id,
      laneId: chords,
    );
    final section = sections().single;
    final [original, copy] = [
      for (final lane in section.lanes)
        if (lane.kind == SongLaneKind.harmony) lane,
    ];
    expect((original.trackId, copy.trackId), (chords, copy.id));
    List<SongLane> parts(String id) => [
      for (final lane in section.lanes)
        if (trackAnchor(section, lane)?.id == id) lane,
    ];
    expect(parts(copy.id).map((lane) => lane.kind).toSet(), {
      SongLaneKind.guitarStrum,
      SongLaneKind.save,
    });
    for (final kind in [SongLaneKind.guitarStrum, SongLaneKind.save]) {
      SongBlock blockOf(String id) =>
          parts(id).singleWhere((lane) => lane.kind == kind).blocks.single;
      expect(blockOf(copy.id).id, isNot(blockOf(chords).id));
      expect(blockOf(copy.id).saveId, blockOf(chords).saveId);
      expect(blockOf(copy.id).patternId, blockOf(chords).patternId);
    }
  });
}
