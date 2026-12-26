import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:muzician/models/guitar_sound.dart' show GuitarTone;
import 'package:muzician/models/harmony_lane_instrument.dart';
import 'package:muzician/models/project_config.dart';
import 'package:muzician/models/songwriter.dart';
import 'package:muzician/schema/rules/songwriter_playback_rules.dart'
    show flattenPlaybackEvents;
import 'package:muzician/schema/rules/songwriter_rhythm_rules.dart'
    show starterRhythms;
import 'package:muzician/schema/rules/songwriter_rules.dart'
    show makeHarmonyBlock;
import 'package:muzician/store/save_system_store.dart';
import 'package:muzician/store/settings_store.dart';
import 'package:muzician/store/songwriter_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A saved project with one eight-bar section of C on one chord track.
class _Song {
  _Song._(this.container, this.sectionId, this.chordsId);

  static Future<_Song> create({
    HarmonyLaneInstrument instrument = HarmonyLaneInstrument.fretboard,
  }) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final saves = container.read(saveSystemProvider.notifier);
    await saves.hydrate();
    saves.selectProject(
      saves.createProject(
        'Rhythm test',
        ProjectConfig(defaultHarmonyInstrument: instrument),
      )!,
    );
    final writer = container.read(songwriterProvider.notifier);
    await writer.reconcileCurrentProject();
    writer.addSection(label: 'Verse', lengthBars: 8);
    final section = container.read(songwriterProvider).sections.single;
    writer.addHarmonyBlock(
      sectionId: section.id,
      laneId: section.lanes.single.id,
      block: makeHarmonyBlock(
        startBar: 0,
        spanBars: 8,
        chordSymbol: 'C',
        chordQuality: '',
        chordRootPc: 0,
        chordNotes: const ['C', 'E', 'G'],
      ),
    );
    await writer.reconcileCurrentProject();
    return _Song._(container, section.id, section.lanes.single.id);
  }

  final ProviderContainer container;
  final String sectionId;
  final String chordsId;

  SongwriterNotifier get writer => container.read(songwriterProvider.notifier);
  SongwriterProjectSnapshot get project => container.read(songwriterProvider);
  List<SongLane> get lanes => project.sections.single.lanes;
  SongLane lane(String id) => lanes.singleWhere((lane) => lane.id == id);
  SongLane? rhythmOf(String chordsId) =>
      lanes.where((lane) => lane.anchorLaneId == chordsId).firstOrNull;

  /// How many strokes and hits sound.
  ({int strokes, int hits}) get sounding {
    final saves = container.read(saveSystemProvider);
    final events = flattenPlaybackEvents(
      project,
      saves.saves,
      projectId: saves.selectedProjectId,
      folders: saves.folders,
    );
    return (
      strokes: events.expand((event) => event.strokeGroups).length,
      hits: events.expand((event) => event.noteGroups).length,
    );
  }

  /// Runs [change], which must be one undo step that takes everything back.
  Future<void> oneStep(void Function() change) async {
    final before = project;
    final steps = writer.undoCount;
    change();
    await writer.reconcileCurrentProject();
    expect(writer.undoCount, steps + 1);
    expect(project.toJson(), isNot(before.toJson()));
    final after = project;
    expect(writer.undo(), isTrue);
    await writer.reconcileCurrentProject();
    expect(project.toJson(), before.toJson());
    expect(writer.redo(), isTrue);
    await writer.reconcileCurrentProject();
    expect(project.toJson(), after.toJson());
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('a rhythm is given, changed in some bars and taken off, each in one '
      'step', () async {
    final song = await _Song.create();
    final starters = starterRhythms(song.project.config);
    expect(song.sounding, (strokes: 0, hits: 8));

    await song.oneStep(
      () => expect(
        song.writer.assignRhythm(
          sectionId: song.sectionId,
          harmonyLaneId: song.chordsId,
          pattern: starters.first,
        ),
        isTrue,
      ),
    );
    expect(song.sounding, (strokes: 32, hits: 0));
    expect(song.project.guitarStrumPatterns.single.name, 'Every beat');

    await song.oneStep(
      () => song.writer.assignRhythm(
        sectionId: song.sectionId,
        harmonyLaneId: song.chordsId,
        pattern: starters[1],
        fromBar: 2,
        toBarExclusive: 4,
      ),
    );
    expect(song.sounding, (strokes: 6 * 4 + 2 * 8, hits: 0));

    await song.oneStep(
      () => song.writer.removeRhythm(
        sectionId: song.sectionId,
        harmonyLaneId: song.chordsId,
        fromBar: 0,
        toBarExclusive: 2,
      ),
    );
    expect(song.sounding, (strokes: 4 * 4 + 2 * 8, hits: 2));

    await song.oneStep(
      () => song.writer.setRhythmReplacesHit(
        sectionId: song.sectionId,
        harmonyLaneId: song.chordsId,
        replacesHit: false,
      ),
    );
    expect(song.sounding, (strokes: 4 * 4 + 2 * 8, hits: 8));

    await song.oneStep(
      () => song.writer.removeRhythm(
        sectionId: song.sectionId,
        harmonyLaneId: song.chordsId,
      ),
    );
    expect(song.sounding, (strokes: 0, hits: 8));
    expect(song.project.guitarStrumPatterns, hasLength(2));
  });

  test(
    'a change that is refused, or changes nothing, leaves no step',
    () async {
      final song = await _Song.create();
      final starter = starterRhythms(song.project.config).first;
      final before = song.project;
      final steps = song.writer.undoCount;
      expect(
        song.writer.assignRhythm(
          sectionId: song.sectionId,
          harmonyLaneId: song.chordsId,
          pattern: starter,
          fromBar: 6,
          toBarExclusive: 9,
        ),
        isFalse,
      );
      expect(song.writer.lastRhythmError, 'Choose bars between 1 and 8.');
      expect(
        song.writer.removeRhythm(
          sectionId: song.sectionId,
          harmonyLaneId: song.chordsId,
        ),
        isTrue,
      );
      expect(song.writer.lastRhythmError, isNull);
      expect(
        song.writer.setRhythmReplacesHit(
          sectionId: song.sectionId,
          harmonyLaneId: song.chordsId,
          replacesHit: true,
        ),
        isFalse,
      );
      expect(song.project, same(before));
      expect(song.writer.undoCount, steps);
    },
  );

  test('a copy of the pattern changes this track only', () async {
    final song = await _Song.create();
    final secondId = song.writer.addLane(
      sectionId: song.sectionId,
      kind: SongLaneKind.harmony,
      harmonyInstrument: HarmonyLaneInstrument.piano,
    );
    final starter = starterRhythms(song.project.config).first;
    for (final id in [song.chordsId, secondId]) {
      song.writer.assignRhythm(
        sectionId: song.sectionId,
        harmonyLaneId: id,
        pattern: starter,
      );
    }
    await song.writer.reconcileCurrentProject();
    final sharedId = song.project.guitarStrumPatterns.single.id;

    String? copyId;
    await song.oneStep(
      () => copyId = song.writer.copyRhythmPattern(
        sectionId: song.sectionId,
        harmonyLaneId: secondId,
        patternId: sharedId,
      ),
    );
    final copy = song.project.guitarStrumPatterns.singleWhere(
      (pattern) => pattern.id == copyId,
    );
    song.writer.updateGuitarStrumPattern(
      copy.copyWith(events: [copy.events.first]),
    );
    await song.writer.reconcileCurrentProject();

    int strokesOf(String chordsId) => song.project.guitarStrumPatterns
        .singleWhere(
          (pattern) =>
              pattern.id == song.rhythmOf(chordsId)!.blocks.single.patternId,
        )
        .events
        .length;
    expect(strokesOf(song.chordsId), 4);
    expect(strokesOf(secondId), 1);
    expect(
      song.writer.copyRhythmPattern(
        sectionId: song.sectionId,
        harmonyLaneId: song.chordsId,
        patternId: copyId!,
      ),
      isNull,
    );
  });

  test('changing some bars leaves the saves of the others alone', () async {
    final song = await _Song.create();
    final long = GuitarStrumPattern(
      id: 'long',
      name: 'Long',
      lengthTicks: 32,
      events: const [
        GuitarStrumEvent(tick: 0, direction: GuitarStrumDirection.down),
        GuitarStrumEvent(tick: 20, direction: GuitarStrumDirection.up),
      ],
    );
    song.writer.assignRhythm(
      sectionId: song.sectionId,
      harmonyLaneId: song.chordsId,
      pattern: long,
    );
    await song.writer.reconcileCurrentProject();
    final saveId = song.rhythmOf(song.chordsId)!.blocks.single.saveId;
    expect(saveId, isNotNull);

    song.writer.assignRhythm(
      sectionId: song.sectionId,
      harmonyLaneId: song.chordsId,
      pattern: starterRhythms(song.project.config).first,
      fromBar: 2,
      toBarExclusive: 3,
    );
    await song.writer.reconcileCurrentProject();
    final blocks = song.rhythmOf(song.chordsId)!.blocks;
    expect(blocks.map((block) => (block.startBar, block.spanBars)), [
      (0, 2),
      (2, 1),
      (3, 1),
      (4, 4),
    ]);
    expect(blocks.first.saveId, saveId);
    expect(blocks.last.saveId, saveId);
    // Every other block has a save of its own.
    expect({for (final block in blocks) block.saveId}, hasLength(3));
    expect(blocks.map((block) => block.saveId), everyElement(isNotNull));
    final names = {
      for (final save in song.container.read(saveSystemProvider).saves)
        save.id: save.name,
    };
    expect(
      [for (final block in blocks) names[block.saveId]],
      ['Long', 'Every beat', 'Long from bar 2', 'Long'],
    );
  });

  test('moving bars to a new section keeps the rhythm and its save', () async {
    final song = await _Song.create();
    song.writer.assignRhythm(
      sectionId: song.sectionId,
      harmonyLaneId: song.chordsId,
      pattern: starterRhythms(song.project.config).first,
    );
    await song.writer.reconcileCurrentProject();
    final saveId = song.rhythmOf(song.chordsId)!.blocks.single.saveId;
    expect(saveId, isNotNull);
    expect(song.sounding, (strokes: 32, hits: 0));

    await song.oneStep(
      () => expect(
        song.writer.moveBarsToNewSection(
          sectionId: song.sectionId,
          fromBar: 2,
          toBarExclusive: 4,
        ),
        isTrue,
      ),
    );
    expect(song.sounding, (strokes: 32, hits: 0));
    expect(song.project.guitarStrumPatterns, hasLength(1));
    final blocks = [
      for (final section in song.project.sections)
        for (final lane in section.lanes)
          if (lane.kind == SongLaneKind.guitarStrum) ...lane.blocks,
    ];
    expect(blocks.map((block) => (block.startBar, block.spanBars)), [
      (0, 2),
      (2, 4),
      (0, 2),
    ]);
    expect(blocks.map((block) => block.saveId), everyElement(saveId));
  });

  test('a guitar track has its own sound, or follows the shared one', () async {
    final song = await _Song.create();
    void set(String laneId, GuitarTone? tone) =>
        song.writer.setHarmonyLaneGuitarTone(
          sectionId: song.sectionId,
          laneId: laneId,
          tone: tone,
        );
    final drums = song.writer.addLane(
      sectionId: song.sectionId,
      kind: SongLaneKind.drum,
    );
    await song.oneStep(() => set(song.chordsId, GuitarTone.distorted));
    expect(song.lane(song.chordsId).guitarTone, GuitarTone.distorted);
    await song.oneStep(() => set(song.chordsId, null));
    expect(song.lane(song.chordsId).guitarTone, isNull);
    final before = song.project;
    set(song.chordsId, null);
    set(drums, GuitarTone.clean);
    expect(song.project, same(before));
  });

  test('Duplicate copies the sound and the rhythm', () async {
    final song = await _Song.create();
    song.writer
      ..setHarmonyLaneGuitarTone(
        sectionId: song.sectionId,
        laneId: song.chordsId,
        tone: GuitarTone.distorted,
      )
      ..assignRhythm(
        sectionId: song.sectionId,
        harmonyLaneId: song.chordsId,
        pattern: starterRhythms(song.project.config).last,
        toBarExclusive: 4,
      );
    await song.writer.reconcileCurrentProject();
    final source = song.rhythmOf(song.chordsId)!;
    final single = song.sounding;
    final before = song.project;
    final steps = song.writer.undoCount;
    final saves = song.container.read(saveSystemProvider).saves.length;

    final copyId = await song.writer.duplicateHarmonyLane(
      sectionId: song.sectionId,
      laneId: song.chordsId,
    );

    expect(song.writer.undoCount, steps + 1);
    expect(song.container.read(saveSystemProvider).saves, hasLength(saves));
    final copy = song.lane(copyId!);
    expect(copy.guitarTone, GuitarTone.distorted);
    final rhythm = song.rhythmOf(copyId)!;
    expect(rhythm.id, isNot(source.id));
    expect(rhythm.rhythmReplacesHit, isTrue);
    expect(rhythm.blocks.single.id, isNot(source.blocks.single.id));
    expect(rhythm.blocks.single.patternId, source.blocks.single.patternId);
    expect(rhythm.blocks.single.saveId, source.blocks.single.saveId);
    expect(rhythm.blocks.single.spanBars, 4);
    expect(song.project.guitarStrumPatterns, hasLength(1));
    // The hits of both share one voice; the strokes do not.
    expect(song.sounding, (strokes: single.strokes * 2, hits: single.hits));
    expect(
      [for (final lane in song.lanes) lane.order],
      [for (var i = 0; i < song.lanes.length; i++) i],
    );

    song.writer.undo();
    await song.writer.reconcileCurrentProject();
    expect(song.project.toJson(), before.toJson());
  });

  test('a rhythm added to a piano track plays it', () async {
    final song = await _Song.create(instrument: HarmonyLaneInstrument.piano);
    expect(song.writer.canAddGuitarStrumLane(song.sectionId), isTrue);
    final rhythmId = song.writer.addLane(
      sectionId: song.sectionId,
      kind: SongLaneKind.guitarStrum,
    );
    expect(song.lane(rhythmId).anchorLaneId, song.chordsId);
    expect(song.lane(rhythmId).rhythmReplacesHit, isTrue);
    // Without strokes the chords keep their hit.
    expect(song.sounding, (strokes: 0, hits: 8));

    // With a guitar in the section, that is the one a new rhythm takes.
    song.writer.removeLane(sectionId: song.sectionId, laneId: rhythmId);
    final guitarId = song.writer.addLane(
      sectionId: song.sectionId,
      kind: SongLaneKind.harmony,
      harmonyInstrument: HarmonyLaneInstrument.fretboard,
    );
    final guitarRhythmId = song.writer.addLane(
      sectionId: song.sectionId,
      kind: SongLaneKind.guitarStrum,
    );
    expect(song.lane(guitarRhythmId).anchorLaneId, guitarId);
    expect(song.lane(guitarRhythmId).rhythmReplacesHit, isNull);
  });

  group('in the whole song', () {
    /// The verse of [_Song.create] and a chorus with the same chord track, and
    /// one of its own.
    Future<_Song> withChorus() async {
      final song = await _Song.create();
      final verse = song.project.sections.single;
      await song.writer.loadProject(
        song.project.copyWith(
          sections: [
            verse,
            SongSection(
              id: 'chorus',
              lengthBars: 4,
              order: 1,
              lanes: [
                for (final (id, trackId) in [
                  ('chorus-chords', verse.lanes.single.trackId!),
                  ('chorus-other', 'other'),
                ])
                  SongLane(
                    id: id,
                    trackId: trackId,
                    kind: SongLaneKind.harmony,
                    order: 0,
                    harmonyInstrument: HarmonyLaneInstrument.fretboard,
                  ),
              ],
            ),
          ],
        ),
      );
      await song.writer.reconcileCurrentProject();
      return song;
    }

    test(
      'a rhythm is given, tuned, copied and taken off in one step',
      () async {
        final song = await withChorus();
        final starter = starterRhythms(song.project.config).first;
        Map<String, List<SongLane>> rhythms() => {
          for (final section in song.project.sections)
            section.id: [
              for (final lane in section.lanes)
                if (lane.kind == SongLaneKind.guitarStrum) lane,
            ],
        };

        await song.oneStep(
          () => expect(
            song.writer.assignRhythm(
              sectionId: song.sectionId,
              harmonyLaneId: song.chordsId,
              pattern: starter,
              wholeSong: true,
            ),
            isTrue,
          ),
        );
        expect(rhythms()[song.sectionId]!.single.anchorLaneId, song.chordsId);
        expect(rhythms()['chorus']!.single.anchorLaneId, 'chorus-chords');
        expect(rhythms()['chorus']!.single.blocks.single.spanBars, 4);
        expect(song.project.guitarStrumPatterns, hasLength(1));

        await song.oneStep(
          () => song.writer.setRhythmReplacesHit(
            sectionId: song.sectionId,
            harmonyLaneId: song.chordsId,
            replacesHit: false,
            wholeSong: true,
          ),
        );
        expect(
          rhythms().values.map((lanes) => lanes.single.rhythmReplacesHit),
          [false, false],
        );

        late String? copy;
        await song.oneStep(
          () => copy = song.writer.copyRhythmPattern(
            sectionId: song.sectionId,
            harmonyLaneId: song.chordsId,
            patternId: song.project.guitarStrumPatterns.single.id,
            wholeSong: true,
          ),
        );
        expect(copy, isNotNull);
        expect(
          rhythms().values.map((lanes) => lanes.single.blocks.single.patternId),
          [copy, copy],
        );

        await song.oneStep(
          () => song.writer.removeRhythm(
            sectionId: song.sectionId,
            harmonyLaneId: song.chordsId,
            wholeSong: true,
          ),
        );
        expect(rhythms().values.every((lanes) => lanes.isEmpty), isTrue);
        expect(song.project.guitarStrumPatterns, hasLength(2));
      },
    );

    test('a sound reaches the track in every section, and only it', () async {
      final song = await withChorus();
      await song.oneStep(
        () => song.writer.setHarmonyLaneGuitarTone(
          sectionId: 'chorus',
          laneId: 'chorus-chords',
          tone: GuitarTone.distorted,
          wholeSong: true,
        ),
      );
      expect(
        [
          for (final section in song.project.sections)
            for (final lane in section.lanes) lane.guitarTone,
        ],
        [GuitarTone.distorted, GuitarTone.distorted, null],
      );
    });
  });

  test('a new guitar track is born with the sound of Settings, and keeps it '
      'when that changes', () async {
    final song = await _Song.create();
    final settings = song.container.read(settingsProvider.notifier);
    await settings.setGuitarTone(GuitarTone.distorted);
    final added = song.writer.addHarmonyLane(
      sectionId: song.sectionId,
      harmonyInstrument: HarmonyLaneInstrument.fretboard,
    )!;
    await settings.setGuitarTone(GuitarTone.clean);
    expect(song.lane(added).guitarTone, GuitarTone.distorted);
    expect(song.lane(song.chordsId).guitarTone, GuitarTone.clean);
    // A piano has no guitar sound to be born with.
    final piano = song.writer.addHarmonyLane(
      sectionId: song.sectionId,
      harmonyInstrument: HarmonyLaneInstrument.piano,
    )!;
    expect(song.lane(piano).guitarTone, isNull);
  });
}
