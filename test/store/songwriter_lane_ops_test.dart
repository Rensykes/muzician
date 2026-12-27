import 'package:flutter_test/flutter_test.dart';
import 'package:muzician/models/harmony_lane_instrument.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:muzician/models/songwriter.dart';
import 'package:muzician/models/arrangement_content.dart';
import 'package:muzician/models/project_config.dart';
import 'package:muzician/schema/rules/songwriter_playback_rules.dart'
    show flattenPlaybackEvents;
import 'package:muzician/schema/rules/songwriter_rules.dart';
import 'package:muzician/store/save_system_store.dart';
import 'package:muzician/store/songwriter_store.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test(
    'duplicating a legacy Harmony lane uses its effective instrument',
    () async {
      final c = ProviderContainer();
      addTearDown(c.dispose);
      final n = c.read(songwriterProvider.notifier);
      // Saved before Harmony lanes stored their instrument.
      n.state = const SongwriterProjectSnapshot(
        config: SongwriterConfig(tempo: 120, beatsPerBar: 4, beatUnit: 4),
        sections: [
          SongSection(
            id: 'verse',
            lengthBars: 4,
            order: 0,
            lanes: [
              SongLane(
                id: 'legacy',
                kind: SongLaneKind.harmony,
                order: 0,
                blocks: [
                  SongBlock(
                    id: 'c',
                    startBar: 0,
                    spanBars: 1,
                    chordSymbol: 'C',
                    chordQuality: '',
                    chordRootPc: 0,
                    chordNotes: ['C', 'E', 'G'],
                  ),
                ],
              ),
            ],
          ),
        ],
      );

      final copyId = await n.duplicateHarmonyLane(
        sectionId: 'verse',
        laneId: 'legacy',
      );

      expect(copyId, isNotNull);
      final lanes = c.read(songwriterProvider).sections.single.lanes;
      expect(lanes, hasLength(2));
      expect(lanes.last.id, copyId);
      expect(lanes.last.harmonyInstrument, HarmonyLaneInstrument.fretboard);
      expect(lanes.last.blocks.single.chordSymbol, 'C');
      expect(lanes.first.harmonyInstrument, isNull);
    },
  );

  test(
    'new Melody lanes default to piano while legacy snapshots stay unset',
    () {
      final c = ProviderContainer();
      addTearDown(c.dispose);
      final n = c.read(songwriterProvider.notifier);
      n.addSection(label: 'Verse', lengthBars: 4);
      final sectionId = n.state.sections.single.id;
      final laneId = n.addLane(sectionId: sectionId, kind: SongLaneKind.melody);
      expect(
        n.state.sections.single.lanes
            .singleWhere((lane) => lane.id == laneId)
            .melodySound,
        MelodyLaneSound.piano,
      );

      final json = n.state.toJson();
      final section = (json['sections'] as List).single as Map<String, dynamic>;
      final lane = (section['lanes'] as List).last as Map<String, dynamic>;
      lane.remove('melodySound');
      final legacy = SongwriterProjectSnapshot.fromJson(json);
      expect(legacy.sections.single.lanes.last.melodySound, isNull);
    },
  );

  test(
    'Melody sound edits target only the chosen lane and support history',
    () {
      final c = ProviderContainer();
      addTearDown(c.dispose);
      final n = c.read(songwriterProvider.notifier);
      n.addSection(label: 'Verse', lengthBars: 4);
      final sectionId = n.state.sections.single.id;
      final harmonyId = n.state.sections.single.lanes.single.id;
      final firstId = n.addLane(
        sectionId: sectionId,
        kind: SongLaneKind.melody,
      );
      final secondId = n.addLane(
        sectionId: sectionId,
        kind: SongLaneKind.melody,
      );
      SongLane lane(String id) => n.state.sections.single.lanes.singleWhere(
        (candidate) => candidate.id == id,
      );

      final revision = n.historyRevision;
      n.setMelodyLaneSound(
        sectionId: sectionId,
        laneId: harmonyId,
        sound: MelodyLaneSound.cleanGuitar,
      );
      expect(lane(harmonyId).melodySound, isNull);
      expect(n.historyRevision, revision);

      n.setMelodyLaneSound(
        sectionId: sectionId,
        laneId: firstId,
        sound: MelodyLaneSound.distortedGuitar,
      );
      expect(lane(firstId).melodySound, MelodyLaneSound.distortedGuitar);
      expect(lane(secondId).melodySound, MelodyLaneSound.piano);
      expect(lane(harmonyId).melodySound, isNull);
      final snapshot = SongwriterProjectSnapshot.fromJson(n.state.toJson());
      expect(
        snapshot.sections.single.lanes
            .singleWhere((lane) => lane.id == firstId)
            .melodySound,
        MelodyLaneSound.distortedGuitar,
      );
      expect(n.undo(), isTrue);
      expect(lane(firstId).melodySound, MelodyLaneSound.piano);
      expect(n.redo(), isTrue);
      expect(lane(firstId).melodySound, MelodyLaneSound.distortedGuitar);
    },
  );

  test(
    'removing an audio lane retains shared clips and undo restores placements',
    () {
      final c = ProviderContainer();
      addTearDown(c.dispose);
      final n = c.read(songwriterProvider.notifier);
      n.addSection(label: 'Verse', lengthBars: 4);
      final sectionId = n.state.sections.single.id;
      final removed = n.addLane(sectionId: sectionId, kind: SongLaneKind.audio);
      final retained = n.addLane(
        sectionId: sectionId,
        kind: SongLaneKind.audio,
      );
      n.addAudioAsset(
        const AudioAsset(
          id: 'asset',
          durationMs: 1000,
          sampleRate: 44100,
          channels: 1,
          format: 'wav',
          peaks: [],
          sourceLabel: 'sample.wav',
        ),
      );
      final clipId = n.addAudioClip(assetId: 'asset', durationMs: 1000);
      for (final laneId in [removed, retained]) {
        n.addAudioBlock(
          sectionId: sectionId,
          laneId: laneId,
          audioClipId: clipId,
          startBar: 0,
          spanBars: 1,
        );
      }
      n.removeLane(sectionId: sectionId, laneId: removed);
      expect(n.state.audioAssets.any((asset) => asset.id == 'asset'), isTrue);
      expect(n.state.audioClips.any((clip) => clip.id == clipId), isTrue);
      expect(
        n.state.sections.single.lanes
            .singleWhere((lane) => lane.id == retained)
            .blocks,
        hasLength(1),
      );
      expect(n.undo(), isTrue);
      expect(
        n.state.sections.single.lanes
            .singleWhere((lane) => lane.id == removed)
            .blocks,
        hasLength(1),
      );
    },
  );

  test('set lane repeat and remove lane', () {
    final c = ProviderContainer();
    addTearDown(c.dispose);
    final n = c.read(songwriterProvider.notifier);
    n.addSection(label: 'V', lengthBars: 8);
    final s = c.read(songwriterProvider).sections.single.id;
    final l = n.addLane(sectionId: s, kind: SongLaneKind.save, label: 'Guitar');

    n.setLaneRepeat(sectionId: s, laneId: l, repeat: 3);
    expect(
      c
          .read(songwriterProvider)
          .sections
          .single
          .lanes
          .singleWhere((lane) => lane.id == l)
          .repeat,
      3,
    );

    n.removeLane(sectionId: s, laneId: l);
    expect(
      c
          .read(songwriterProvider)
          .sections
          .single
          .lanes
          .where((lane) => lane.id == l),
      isEmpty,
    );
  });

  test('deleting a Harmony source removes linked Save lanes and leaves strum unresolved', () {
    final c = ProviderContainer();
    addTearDown(c.dispose);
    final n = c.read(songwriterProvider.notifier);
    n.addSection(label: 'Verse', lengthBars: 4);
    final sectionId = c.read(songwriterProvider).sections.single.id;
    final secondaryHarmonyId = n.addLane(
      sectionId: sectionId,
      kind: SongLaneKind.harmony,
      harmonyInstrument: HarmonyLaneInstrument.fretboard,
    );
    final saveLaneId = n.addLane(sectionId: sectionId, kind: SongLaneKind.save);
    n.setLaneAnchorLane(
      sectionId: sectionId,
      laneId: saveLaneId,
      harmonyLaneId: secondaryHarmonyId,
    );
    final strumLaneId = n.addLane(
      sectionId: sectionId,
      kind: SongLaneKind.guitarStrum,
    );
    n.setLaneAnchorLane(
      sectionId: sectionId,
      laneId: strumLaneId,
      harmonyLaneId: secondaryHarmonyId,
    );

    n.removeLane(sectionId: sectionId, laneId: secondaryHarmonyId);
    var section = c.read(songwriterProvider).sections.single;
    expect(section.lanes.any((lane) => lane.id == secondaryHarmonyId), isFalse);
    expect(section.lanes.any((lane) => lane.id == saveLaneId), isFalse);
    final strum = section.lanes.singleWhere((lane) => lane.id == strumLaneId);
    expect(strum.anchorLaneId, secondaryHarmonyId);
    expect(
      guitarStrumAnchorLane(
        section,
        strum,
        projectDefault: HarmonyLaneInstrument.fretboard,
      ),
      isNull,
    );

    expect(n.undo(), isTrue);
    section = c.read(songwriterProvider).sections.single;
    expect(section.lanes.any((lane) => lane.id == secondaryHarmonyId), isTrue);
    expect(section.lanes.any((lane) => lane.id == saveLaneId), isTrue);
    expect(
      section.lanes.singleWhere((lane) => lane.id == strumLaneId).anchorLaneId,
      secondaryHarmonyId,
    );
  });

  test(
    'empty Harmony lane instrument change preserves ID and checks dependents',
    () {
      final c = ProviderContainer();
      addTearDown(c.dispose);
      final n = c.read(songwriterProvider.notifier);
      n.addSection(label: 'Verse', lengthBars: 4);
      final sectionId = c.read(songwriterProvider).sections.single.id;
      final editableLaneId = n.addLane(
        sectionId: sectionId,
        kind: SongLaneKind.harmony,
        harmonyInstrument: HarmonyLaneInstrument.fretboard,
      );
      final strumLaneId = n.addLane(
        sectionId: sectionId,
        kind: SongLaneKind.guitarStrum,
      );
      n.setLaneAnchorLane(
        sectionId: sectionId,
        laneId: strumLaneId,
        harmonyLaneId: editableLaneId,
      );

      expect(
        n.setHarmonyLaneInstrument(
          sectionId: sectionId,
          laneId: editableLaneId,
          instrument: HarmonyLaneInstrument.piano,
        ),
        isTrue,
      );
      var lane = c
          .read(songwriterProvider)
          .sections
          .single
          .lanes
          .singleWhere((candidate) => candidate.id == editableLaneId);
      expect(lane.id, editableLaneId);
      expect(lane.harmonyInstrument, HarmonyLaneInstrument.piano);
      expect(
        c
            .read(songwriterProvider)
            .sections
            .single
            .lanes
            .singleWhere((candidate) => candidate.id == strumLaneId)
            .anchorLaneId,
        editableLaneId,
      );
      // The rhythm follows its track to the piano.
      final movedSection = c.read(songwriterProvider).sections.single;
      final movedStrum = movedSection.lanes.singleWhere(
        (candidate) => candidate.id == strumLaneId,
      );
      expect(movedStrum.rhythmReplacesHit, isTrue);
      expect(
        guitarStrumAnchorLane(
          movedSection,
          movedStrum,
          projectDefault: HarmonyLaneInstrument.fretboard,
        )?.id,
        editableLaneId,
      );

      final blockedByBlockId = n.addLane(
        sectionId: sectionId,
        kind: SongLaneKind.harmony,
        harmonyInstrument: HarmonyLaneInstrument.fretboard,
      );
      n.addSilentBlock(
        sectionId: sectionId,
        laneId: blockedByBlockId,
        startBar: 0,
        spanBars: 1,
        verseCount: 1,
      );
      expect(
        n.setHarmonyLaneInstrument(
          sectionId: sectionId,
          laneId: blockedByBlockId,
          instrument: HarmonyLaneInstrument.piano,
        ),
        isFalse,
      );

      final blockedBySaveId = n.addLane(
        sectionId: sectionId,
        kind: SongLaneKind.harmony,
        harmonyInstrument: HarmonyLaneInstrument.fretboard,
      );
      final dependentSaveId = n.addLane(
        sectionId: sectionId,
        kind: SongLaneKind.save,
      );
      n.setLaneAnchorLane(
        sectionId: sectionId,
        laneId: dependentSaveId,
        harmonyLaneId: blockedBySaveId,
      );
      expect(
        n.setHarmonyLaneInstrument(
          sectionId: sectionId,
          laneId: blockedBySaveId,
          instrument: HarmonyLaneInstrument.piano,
        ),
        isFalse,
      );
      lane = c
          .read(songwriterProvider)
          .sections
          .single
          .lanes
          .singleWhere((candidate) => candidate.id == blockedBySaveId);
      expect(lane.harmonyInstrument, HarmonyLaneInstrument.fretboard);
    },
  );

  group('Guitar Strum anchor assignment', () {
    test(
      'rejects occupied targets and releases sources after reassignment/delete',
      () {
        final c = ProviderContainer();
        addTearDown(c.dispose);
        final n = c.read(songwriterProvider.notifier);
        n.addSection(label: 'Verse', lengthBars: 4);
        final sectionId = c.read(songwriterProvider).sections.single.id;
        final primaryId = c
            .read(songwriterProvider)
            .sections
            .single
            .lanes
            .single
            .id;
        n.setHarmonyLaneInstrument(
          sectionId: sectionId,
          laneId: primaryId,
          instrument: HarmonyLaneInstrument.fretboard,
        );
        final secondaryId = n.addLane(
          sectionId: sectionId,
          kind: SongLaneKind.harmony,
          harmonyInstrument: HarmonyLaneInstrument.fretboard,
        );
        final firstStrumId = n.addLane(
          sectionId: sectionId,
          kind: SongLaneKind.guitarStrum,
        );
        final secondStrumId = n.addLane(
          sectionId: sectionId,
          kind: SongLaneKind.guitarStrum,
        );
        n.setLaneAnchorLane(
          sectionId: sectionId,
          laneId: firstStrumId,
          harmonyLaneId: primaryId,
        );
        n.setLaneAnchorLane(
          sectionId: sectionId,
          laneId: secondStrumId,
          harmonyLaneId: secondaryId,
        );

        final beforeRejectedAssignment = n.historyRevision;
        n.setLaneAnchorLane(
          sectionId: sectionId,
          laneId: secondStrumId,
          harmonyLaneId: primaryId,
        );
        var section = c.read(songwriterProvider).sections.single;
        expect(
          section.lanes
              .singleWhere((lane) => lane.id == secondStrumId)
              .anchorLaneId,
          secondaryId,
        );
        expect(n.historyRevision, beforeRejectedAssignment);

        n.setLaneAnchorLane(
          sectionId: sectionId,
          laneId: secondStrumId,
          harmonyLaneId: null,
        );
        n.setLaneAnchorLane(
          sectionId: sectionId,
          laneId: firstStrumId,
          harmonyLaneId: secondaryId,
        );
        n.setLaneAnchorLane(
          sectionId: sectionId,
          laneId: secondStrumId,
          harmonyLaneId: primaryId,
        );
        section = c.read(songwriterProvider).sections.single;
        expect(
          section.lanes
              .singleWhere((lane) => lane.id == firstStrumId)
              .anchorLaneId,
          secondaryId,
        );
        expect(
          section.lanes
              .singleWhere((lane) => lane.id == secondStrumId)
              .anchorLaneId,
          primaryId,
        );

        n.removeLane(sectionId: sectionId, laneId: secondStrumId);
        section = c.read(songwriterProvider).sections.single;
        expect(
          availableGuitarStrumHarmonyLanes(
            section,
            excludingLaneId: firstStrumId,
          ).map((lane) => lane.id),
          [primaryId, secondaryId],
        );
      },
    );

    group('Add to Writer with a saved strum', () {
      late ProviderContainer c;
      late SongwriterNotifier n;
      late String sectionId;
      late String saveId;

      List<SongLane> lanes() =>
          c.read(songwriterProvider).sections.single.lanes;
      SongLane strumLane() =>
          lanes().singleWhere((lane) => lane.kind == SongLaneKind.guitarStrum);
      bool add({int startBar = 0}) => n.insertWriterBlockFromSave(
        saveId: saveId,
        sectionId: sectionId,
        laneKind: SongLaneKind.guitarStrum,
        startBar: startBar,
      );

      setUp(() {
        c = ProviderContainer();
        addTearDown(c.dispose);
        final saves = c.read(saveSystemProvider.notifier);
        final projectId = saves.createProject('Song', const ProjectConfig())!;
        saves.selectProject(projectId);
        saveId = saves.saveSnapshot(
          'Strum',
          projectId,
          const WriterBlockSnapshot(
            laneKind: SongLaneKind.guitarStrum,
            guitarStrumPattern: GuitarStrumPattern(
              id: 'saved-strum',
              name: 'Strum',
              lengthTicks: 16,
              events: [
                GuitarStrumEvent(tick: 0, direction: GuitarStrumDirection.down),
              ],
            ),
          ),
        )!;
        n = c.read(songwriterProvider.notifier);
        n.addSection(label: 'Verse', lengthBars: 4);
        sectionId = c.read(songwriterProvider).sections.single.id;
        n.setHarmonyLaneInstrument(
          sectionId: sectionId,
          laneId: lanes().single.id,
          instrument: HarmonyLaneInstrument.piano,
        );
      });

      test('gives the new lane the first free source, so it plays', () {
        String addGuitar() => n.addLane(
          sectionId: sectionId,
          kind: SongLaneKind.harmony,
          harmonyInstrument: HarmonyLaneInstrument.fretboard,
        );
        final firstGuitarId = addGuitar();
        addGuitar();
        n.addHarmonyBlock(
          sectionId: sectionId,
          laneId: firstGuitarId,
          block: makeHarmonyBlock(
            startBar: 0,
            spanBars: 1,
            chordSymbol: 'C',
            chordQuality: '',
            chordRootPc: 0,
            chordNotes: const ['C', 'E', 'G'],
          ),
        );
        final steps = n.undoCount;

        expect(add(), isTrue);

        expect(strumLane().anchorLaneId, firstGuitarId);
        expect(n.undoCount, steps + 1);
        final strokes = flattenPlaybackEvents(
          c.read(songwriterProvider),
          c.read(saveSystemProvider).saves,
        ).expand((event) => event.strokeGroups);
        expect(strokes, isNotEmpty);
      });

      test('is refused with a reason when no Harmony lane can play it', () {
        n.removeLane(sectionId: sectionId, laneId: lanes().single.id);
        final before = c.read(songwriterProvider);

        expect(add(), isFalse);

        expect(c.read(songwriterProvider), same(before));
        expect(n.lastHarmonyMutationError, contains('Add a chord track'));
      });

      test('plays the piano when the section has no guitar', () {
        final pianoId = lanes().single.id;
        n.addHarmonyBlock(
          sectionId: sectionId,
          laneId: pianoId,
          block: makeHarmonyBlock(
            startBar: 0,
            spanBars: 1,
            chordSymbol: 'C',
            chordQuality: '',
            chordRootPc: 0,
            chordNotes: const ['C', 'E', 'G'],
          ),
        );

        expect(add(), isTrue);

        expect(strumLane().anchorLaneId, pianoId);
        expect(strumLane().rhythmReplacesHit, isTrue);
        final events = flattenPlaybackEvents(
          c.read(songwriterProvider),
          c.read(saveSystemProvider).saves,
        );
        expect(events.expand((event) => event.noteGroups), isEmpty);
        expect(
          events.expand((event) => event.strokeGroups).single.isGuitar,
          isFalse,
        );
      });

      test('leaves an existing unassigned lane unassigned', () {
        n.addLane(
          sectionId: sectionId,
          kind: SongLaneKind.harmony,
          harmonyInstrument: HarmonyLaneInstrument.fretboard,
        );
        final laneId = n.addLane(
          sectionId: sectionId,
          kind: SongLaneKind.guitarStrum,
        );
        n.setLaneAnchorLane(
          sectionId: sectionId,
          laneId: laneId,
          harmonyLaneId: null,
        );

        expect(add(), isTrue);

        expect(strumLane().id, laneId);
        expect(strumLane().blocks, hasLength(1));
        expect(strumLane().anchorLaneId, isNull);
      });
    });

    test('a new Guitar Strum lane takes the first free source and plays', () {
      final c = ProviderContainer();
      addTearDown(c.dispose);
      final n = c.read(songwriterProvider.notifier);
      n.addSection(label: 'Verse', lengthBars: 4);
      final sectionId = c.read(songwriterProvider).sections.single.id;
      final pianoId = c
          .read(songwriterProvider)
          .sections
          .single
          .lanes
          .single
          .id;
      n.setHarmonyLaneInstrument(
        sectionId: sectionId,
        laneId: pianoId,
        instrument: HarmonyLaneInstrument.piano,
      );
      String addGuitar() => n.addLane(
        sectionId: sectionId,
        kind: SongLaneKind.harmony,
        harmonyInstrument: HarmonyLaneInstrument.fretboard,
      );
      final firstGuitarId = addGuitar();
      final secondGuitarId = addGuitar();
      n.addHarmonyBlock(
        sectionId: sectionId,
        laneId: firstGuitarId,
        block: makeHarmonyBlock(
          startBar: 0,
          spanBars: 1,
          chordSymbol: 'C',
          chordQuality: '',
          chordRootPc: 0,
          chordNotes: const ['C', 'E', 'G'],
        ),
      );

      final steps = n.undoCount;
      final firstStrumId = n.addLane(
        sectionId: sectionId,
        kind: SongLaneKind.guitarStrum,
      );
      expect(n.undoCount, steps + 1);
      final secondStrumId = n.addLane(
        sectionId: sectionId,
        kind: SongLaneKind.guitarStrum,
      );
      String? anchorOf(String laneId) => c
          .read(songwriterProvider)
          .sections
          .single
          .lanes
          .singleWhere((lane) => lane.id == laneId)
          .anchorLaneId;
      expect(anchorOf(firstStrumId), firstGuitarId);
      expect(anchorOf(secondStrumId), secondGuitarId);

      final patternId = n.addGuitarStrumPattern(name: 'Down', lengthTicks: 16);
      n.updateGuitarStrumPattern(
        c
            .read(songwriterProvider)
            .guitarStrumPatterns
            .singleWhere((pattern) => pattern.id == patternId)
            .copyWith(
              events: const [
                GuitarStrumEvent(tick: 0, direction: GuitarStrumDirection.down),
              ],
            ),
      );
      n.addGuitarStrumBlock(
        sectionId: sectionId,
        laneId: firstStrumId,
        patternId: patternId,
        startBar: 0,
        spanBars: 1,
      );
      final strokes = flattenPlaybackEvents(
        c.read(songwriterProvider),
        const [],
      ).expand((event) => event.strokeGroups);
      expect(strokes, isNotEmpty);
    });

    test('allows multiple Unassigned lanes without consuming a source', () {
      final c = ProviderContainer();
      addTearDown(c.dispose);
      final n = c.read(songwriterProvider.notifier);
      n.addSection(label: 'Verse', lengthBars: 4);
      final sectionId = c.read(songwriterProvider).sections.single.id;
      final sourceId = c
          .read(songwriterProvider)
          .sections
          .single
          .lanes
          .single
          .id;
      n.setHarmonyLaneInstrument(
        sectionId: sectionId,
        laneId: sourceId,
        instrument: HarmonyLaneInstrument.fretboard,
      );

      expect(n.canAddGuitarStrumLane(sectionId), isTrue);
      final first = n.addLane(
        sectionId: sectionId,
        kind: SongLaneKind.guitarStrum,
      );
      expect(first, isNotEmpty);
      expect(
        n.canAddGuitarStrumLane(sectionId),
        isFalse,
        reason: 'the new lane plays the only source',
      );

      // A lane the user unassigns reserves nothing, so another can be added.
      n.setLaneAnchorLane(
        sectionId: sectionId,
        laneId: first,
        harmonyLaneId: null,
      );
      expect(n.canAddGuitarStrumLane(sectionId), isTrue);
      final second = n.addLane(
        sectionId: sectionId,
        kind: SongLaneKind.guitarStrum,
      );
      expect(second, isNotEmpty);
      n.setLaneAnchorLane(
        sectionId: sectionId,
        laneId: second,
        harmonyLaneId: null,
      );
      expect(n.canAddGuitarStrumLane(sectionId), isTrue);
      expect(
        c
            .read(songwriterProvider)
            .sections
            .single
            .lanes
            .where((lane) => lane.kind == SongLaneKind.guitarStrum)
            .every((lane) => lane.anchorLaneId == null),
        isTrue,
      );

      n.setLaneAnchorLane(
        sectionId: sectionId,
        laneId: first,
        harmonyLaneId: sourceId,
      );
      expect(n.canAddGuitarStrumLane(sectionId), isFalse);
      expect(
        n.addLane(sectionId: sectionId, kind: SongLaneKind.guitarStrum),
        isEmpty,
      );
      expect(
        c
            .read(songwriterProvider)
            .sections
            .single
            .lanes
            .where((lane) => lane.kind == SongLaneKind.guitarStrum)
            .length,
        2,
      );
    });

    test('reusing a pattern within one lane does not claim another source', () {
      final c = ProviderContainer();
      addTearDown(c.dispose);
      final n = c.read(songwriterProvider.notifier);
      n.addSection(label: 'Verse', lengthBars: 4);
      final section = c.read(songwriterProvider).sections.single;
      n.setHarmonyLaneInstrument(
        sectionId: section.id,
        laneId: section.lanes.single.id,
        instrument: HarmonyLaneInstrument.fretboard,
      );
      final laneId = n.addLane(
        sectionId: section.id,
        kind: SongLaneKind.guitarStrum,
      );
      final patternId = n.addGuitarStrumPattern();
      n.addGuitarStrumBlock(
        sectionId: section.id,
        laneId: laneId,
        patternId: patternId,
        startBar: 0,
        spanBars: 1,
      );
      n.addGuitarStrumBlock(
        sectionId: section.id,
        laneId: laneId,
        patternId: patternId,
        startBar: 1,
        spanBars: 1,
      );

      final lane = c
          .read(songwriterProvider)
          .sections
          .single
          .lanes
          .singleWhere((candidate) => candidate.id == laneId);
      expect(lane.blocks, hasLength(2));
      expect(lane.blocks.map((block) => block.patternId), [
        patternId,
        patternId,
      ]);
      expect(lane.anchorLaneId, section.lanes.single.id);
    });
  });

  group('renameLane', () {
    test('sets, replaces and clears the label', () {
      final c = ProviderContainer();
      addTearDown(c.dispose);
      final n = c.read(songwriterProvider.notifier);
      n.addSection(label: 'V', lengthBars: 4);
      final s = c.read(songwriterProvider).sections.single.id;
      final l = n.addLane(
        sectionId: s,
        kind: SongLaneKind.harmony,
        label: 'Harmony',
      );
      String? label() => c
          .read(songwriterProvider)
          .sections
          .single
          .lanes
          .singleWhere((lane) => lane.id == l)
          .label;

      n.renameLane(sectionId: s, laneId: l, label: 'Guitars');
      expect(label(), 'Guitars');

      n.renameLane(sectionId: s, laneId: l, label: null);
      expect(label(), isNull);
    });

    test('a whole-song name spares the names the app wrote', () {
      final c = ProviderContainer();
      addTearDown(c.dispose);
      final n = c.read(songwriterProvider.notifier);
      for (final (index, name) in ['Beat', 'Loop', 'Beat'].indexed) {
        n.addSection(label: 'S$index', lengthBars: 4);
        n.addLane(
          sectionId: c.read(songwriterProvider).sections.last.id,
          kind: SongLaneKind.drum,
          label: name,
        );
      }
      // One track, whose name an older version wrote in two sections.
      final project = c.read(songwriterProvider);
      final first = project.sections.first.lanes.last;
      n.loadProject(
        project.copyWith(
          sections: [
            for (final section in project.sections)
              section.copyWith(
                lanes: [
                  for (final lane in section.lanes)
                    lane.kind == SongLaneKind.drum
                        ? lane.copyWith(trackId: first.trackId)
                        : lane,
                ],
              ),
          ],
        ),
      );
      List<String?> labels() => [
        for (final section in c.read(songwriterProvider).sections)
          section.lanes.last.label,
      ];
      void rename(String? label) => n.renameLane(
        sectionId: c.read(songwriterProvider).sections.first.id,
        laneId: first.id,
        label: label,
        wholeSong: true,
      );

      rename('');
      expect(labels(), ['Beat', null, 'Beat']);
      rename('Groove');
      expect(labels(), ['Groove', 'Groove', 'Groove']);
    });
  });

  group('lane mix ops', () {
    test('volume and pan set with clamping, mute toggles', () {
      final c = ProviderContainer();
      addTearDown(c.dispose);
      final n = c.read(songwriterProvider.notifier);
      n.addSection(label: 'V', lengthBars: 4);
      final s = c.read(songwriterProvider).sections.single.id;
      final l = n.addLane(
        sectionId: s,
        kind: SongLaneKind.harmony,
        label: 'Harmony',
      );
      SongLane lane() => c
          .read(songwriterProvider)
          .sections
          .single
          .lanes
          .singleWhere((lane) => lane.id == l);

      n.setLaneVolume(sectionId: s, laneId: l, volume: 0.5);
      expect(lane().volume, 0.5);
      n.setLaneVolume(sectionId: s, laneId: l, volume: 1.7);
      expect(lane().volume, 1.0);
      n.setLaneVolume(sectionId: s, laneId: l, volume: -0.2);
      expect(lane().volume, 0.0);

      n.setLanePan(sectionId: s, laneId: l, pan: -2.0);
      expect(lane().pan, -1.0);
      n.setLanePan(sectionId: s, laneId: l, pan: 0.4);
      expect(lane().pan, 0.4);

      n.setLaneMuted(sectionId: s, laneId: l, muted: true);
      expect(lane().muted, true);
      n.setLaneMuted(sectionId: s, laneId: l, muted: false);
      expect(lane().muted, false);
    });
  });
}
