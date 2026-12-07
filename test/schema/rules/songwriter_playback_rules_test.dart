import 'package:flutter_test/flutter_test.dart';
import 'package:muzician/models/guitar_sound.dart' show GuitarTone;
import 'package:muzician/models/fretboard.dart';
import 'package:muzician/models/harmony_lane_instrument.dart';
import 'package:muzician/models/piano.dart';
import 'package:muzician/models/project_config.dart';
import 'package:muzician/models/save_system.dart';
import 'package:muzician/models/arrangement_content.dart';
import 'package:muzician/models/songwriter.dart';
import 'package:muzician/schema/rules/songwriter_playback_rules.dart';

void main() {
  group('chordMidiNotes', () {
    test(
      'maps chordNotes pitch classes to an ascending stack from octave 4',
      () {
        const block = SongBlock(
          id: 'b1',
          startBar: 0,
          spanBars: 1,
          chordSymbol: 'G',
          chordQuality: '',
          chordRootPc: 7,
          chordNotes: ['G', 'B', 'D'],
        );
        // G4=67, B4=71, D above B -> D5=74.
        expect(chordMidiNotes(block), [67, 71, 74]);
      },
    );

    test('falls back to chordRootPc + chordQuality intervals', () {
      const block = SongBlock(
        id: 'b1',
        startBar: 0,
        spanBars: 1,
        chordRootPc: 9, // A
        chordQuality: 'm',
      );
      // A4=69, C5=72, E5=76.
      expect(chordMidiNotes(block), [69, 72, 76]);
    });

    test('returns empty for chord-less blocks', () {
      const block = SongBlock(id: 'b1', startBar: 0, spanBars: 1);
      expect(chordMidiNotes(block), isEmpty);
    });

    test('returns empty for silent blocks even when chord data present', () {
      const block = SongBlock(
        id: 'b1',
        startBar: 0,
        spanBars: 1,
        chordNotes: ['C'],
        isSilent: true,
      );
      expect(chordMidiNotes(block), isEmpty);
    });
  });

  group('snapshotMidiNotes', () {
    test('piano snapshot uses selectedKeys midiNote', () {
      final snap = PianoSnapshot(
        currentRange: PianoRangeName.key61,
        selectedKeys: const [
          PianoCoordinate(keyIndex: 0, midiNote: 64, noteName: 'E4'),
          PianoCoordinate(keyIndex: 1, midiNote: 60, noteName: 'C4'),
        ],
        selectedNotes: const ['E', 'C'],
        viewMode: PianoViewMode.exact,
      );
      expect(snapshotMidiNotes(snap), [60, 64]);
    });

    test('fretboard snapshot maps string+fret through the tuning', () {
      final snap = FretboardSnapshot(
        tuning: TuningName.standard,
        numFrets: 12,
        capo: 0,
        // stringIndex 0 = high E (midi 64); fret 3 -> G4=67.
        selectedCells: const [
          FretCoordinate(stringIndex: 0, fret: 3, noteName: 'G'),
          FretCoordinate(stringIndex: 5, fret: 0, noteName: 'E'),
        ],
        selectedNotes: const ['G', 'E'],
        viewMode: FretboardViewMode.exact,
      );
      expect(snapshotMidiNotes(snap), [40, 67]);
    });

    test('null snapshot yields empty', () {
      expect(snapshotMidiNotes(null), isEmpty);
    });
  });

  group('Harmony playback resolution', () {
    test('recognized Piano Harmony follows saved register and inversion', () {
      const content = WriterBlockSnapshot(
        laneKind: SongLaneKind.harmony,
        chordSymbol: 'C',
        chordRootPc: 0,
        chordQuality: '',
        chordNotes: ['C', 'E', 'G'],
      );
      for (final pitches in [
        [48, 52, 55],
        [64, 67, 72],
      ]) {
        final snapshot = HarmonyChordSnapshot(
          harmonyInstrument: HarmonyLaneInstrument.piano,
          writerBlock: content,
          instrumentState: PianoSnapshot(
            currentRange: PianoRangeName.key88,
            selectedKeys: [
              for (final midi in pitches)
                PianoCoordinate(
                  keyIndex: midi - 21,
                  midiNote: midi,
                  noteName: const {0: 'C', 4: 'E', 7: 'G'}[midi % 12]!,
                ),
            ],
            selectedNotes: const ['C', 'E', 'G'],
            viewMode: PianoViewMode.exact,
          ),
        );
        final block = SongBlock(
          id: 'native',
          startBar: 0,
          spanBars: 1,
          chordSymbol: 'C',
          chordRootPc: 0,
          chordQuality: '',
          chordNotes: const ['C', 'E', 'G'],
          embedded: snapshot,
        );
        expect(
          harmonyBlockMidiNotes(
            block,
            const [],
            projectId: null,
            folders: const [],
          ),
          pitches,
        );
      }
    });

    test('exact Harmony plays the captured native MIDI pitches', () {
      final snapshot = HarmonyChordSnapshot(
        harmonyInstrument: HarmonyLaneInstrument.piano,
        writerBlock: const WriterBlockSnapshot(
          laneKind: SongLaneKind.harmony,
          chordSymbol: 'C cluster',
          chordNotes: ['C', 'D#', 'G'],
        ),
        instrumentState: PianoSnapshot(
          currentRange: PianoRangeName.key88,
          selectedKeys: const [
            PianoCoordinate(keyIndex: 27, midiNote: 48, noteName: 'C'),
            PianoCoordinate(keyIndex: 42, midiNote: 63, noteName: 'D#'),
            PianoCoordinate(keyIndex: 58, midiNote: 79, noteName: 'G'),
          ],
          selectedNotes: const ['C', 'D#', 'G'],
          viewMode: PianoViewMode.exact,
        ),
      );
      final block = SongBlock(
        id: 'exact',
        startBar: 0,
        spanBars: 1,
        chordSymbol: 'C cluster',
        chordNotes: const ['C', 'D#', 'G'],
        embedded: snapshot,
      );

      expect(
        harmonyBlockMidiNotes(
          block,
          const [],
          projectId: null,
          folders: const [],
        ),
        [48, 63, 79],
      );
    });

    test('Writer Save playback silences Free Fretboard captures', () {
      final snapshot = FretboardSnapshot(
        tuning: TuningName.standard,
        numFrets: 12,
        capo: 0,
        selectedCells: const [
          FretCoordinate(stringIndex: 0, fret: 0, noteName: 'E'),
          FretCoordinate(stringIndex: 1, fret: 1, noteName: 'C'),
        ],
        selectedNotes: const ['E', 'C'],
        viewMode: FretboardViewMode.exact,
        inputMode: FretboardInputMode.free,
      );
      final block = SongBlock(
        id: 'free-save',
        startBar: 0,
        spanBars: 1,
        embedded: snapshot,
      );

      expect(snapshotMidiNotes(snapshot), [60, 64]);
      expect(
        writerSaveBlockMidiNotes(
          block,
          const [],
          projectId: null,
          folders: const [],
        ),
        isEmpty,
      );
    });
  });

  group('flattenPlaybackEvents', () {
    SongwriterProjectSnapshot projectWith({
      required List<SongSection> sections,
      List<DrumPattern> drumPatterns = const [],
      List<NotePattern> melodyPatterns = const [],
      List<GuitarStrumPattern> guitarStrumPatterns = const [],
      int beatsPerBar = 4,
      int beatUnit = 4,
    }) => SongwriterProjectSnapshot(
      config: SongwriterConfig(
        tempo: 120,
        beatsPerBar: beatsPerBar,
        beatUnit: beatUnit,
      ),
      sections: sections,
      drumPatterns: drumPatterns,
      melodyPatterns: melodyPatterns,
      guitarStrumPatterns: guitarStrumPatterns,
    );

    test(
      'simultaneous melody lanes keep their independent sounds and notes',
      () {
        const pattern = NotePattern(
          id: 'p',
          name: 'Lead',
          lengthTicks: 16,
          notes: [
            NotePatternNote(
              id: 'n',
              midiNote: 67,
              startTick: 2,
              durationTicks: 3,
              onsetOffsetMs: 12,
            ),
          ],
          pitchRangeStart: 48,
          pitchRangeEnd: 84,
          snapTicks: 1,
          highlightedNotes: [],
        );
        const block = SongBlock(
          id: 'b',
          startBar: 0,
          spanBars: 1,
          patternId: 'p',
        );
        const project = SongwriterProjectSnapshot(
          config: SongwriterConfig(tempo: 120, beatsPerBar: 4, beatUnit: 4),
          sections: [
            SongSection(
              id: 's',
              lengthBars: 1,
              order: 0,
              lanes: [
                SongLane(
                  id: 'piano',
                  kind: SongLaneKind.melody,
                  order: 0,
                  volume: 0.6,
                  pan: -0.25,
                  melodySound: MelodyLaneSound.piano,
                  blocks: [block],
                ),
                SongLane(
                  id: 'clean',
                  kind: SongLaneKind.melody,
                  order: 1,
                  volume: 0.6,
                  pan: -0.25,
                  melodySound: MelodyLaneSound.cleanGuitar,
                  blocks: [block],
                ),
                SongLane(
                  id: 'distorted',
                  kind: SongLaneKind.melody,
                  order: 2,
                  volume: 0.6,
                  pan: -0.25,
                  melodySound: MelodyLaneSound.distortedGuitar,
                  blocks: [block],
                ),
              ],
            ),
          ],
          melodyPatterns: [pattern],
          melodyPerformancesByPatternId: {
            'p': WriterMelodyPerformance(
              instrument: HarmonyLaneInstrument.fretboard,
            ),
          },
        );

        final event = flattenPlaybackEvents(project, const []).single;
        expect(event.tick, 2);
        expect(event.sequencedNoteGroups, hasLength(3));
        expect(
          event.sequencedNoteGroups.where((g) => g.isGuitar),
          hasLength(2),
        );
        expect(
          event.sequencedNoteGroups.map((g) => (g.isGuitar, g.guitarTone)),
          [
            (false, null),
            (true, GuitarTone.clean),
            (true, GuitarTone.distorted),
          ],
        );
        for (final group in event.sequencedNoteGroups) {
          expect(group.volume, 0.6);
          expect(group.pan, -0.25);
          final note = group.notes.single;
          expect(
            (
              note.midiNote,
              note.startTick,
              note.durationTicks,
              note.onsetOffsetMs,
              note.durationOffsetMs,
            ),
            (67, 2, 3, 12, 0),
          );
        }
        expect(
          project.melodyPerformancesByPatternId['p']!.instrument,
          HarmonyLaneInstrument.fretboard,
        );
        final pianoMapping = project.copyWith(
          melodyPerformancesByPatternId: const {
            'p': WriterMelodyPerformance(
              instrument: HarmonyLaneInstrument.piano,
            ),
          },
        );
        expect(
          flattenPlaybackEvents(
            pianoMapping,
            const [],
          ).single.sequencedNoteGroups.map((g) => (g.isGuitar, g.guitarTone)),
          [
            (false, null),
            (true, GuitarTone.clean),
            (true, GuitarTone.distorted),
          ],
        );
        expect(
          pianoMapping.melodyPerformancesByPatternId['p']!.instrument,
          HarmonyLaneInstrument.piano,
        );
      },
    );

    test('legacy melody uses each pattern performance target', () {
      const notes = [
        NotePatternNote(id: 'n', midiNote: 60, startTick: 0, durationTicks: 2),
      ];
      NotePattern pattern(String id) => NotePattern(
        id: id,
        name: id,
        lengthTicks: 16,
        notes: notes,
        pitchRangeStart: 48,
        pitchRangeEnd: 84,
        snapTicks: 1,
        highlightedNotes: const [],
      );
      final project = SongwriterProjectSnapshot(
        config: const SongwriterConfig(tempo: 120, beatsPerBar: 4, beatUnit: 4),
        sections: [
          SongSection(
            id: 's',
            lengthBars: 1,
            order: 0,
            lanes: [
              for (final (index, id) in ['piano', 'guitar', 'missing'].indexed)
                SongLane(
                  id: id,
                  kind: SongLaneKind.melody,
                  order: index,
                  blocks: [
                    SongBlock(id: id, startBar: 0, spanBars: 1, patternId: id),
                  ],
                ),
            ],
          ),
        ],
        melodyPatterns: [
          pattern('piano'),
          pattern('guitar'),
          pattern('missing'),
        ],
        melodyPerformancesByPatternId: const {
          'piano': WriterMelodyPerformance(
            instrument: HarmonyLaneInstrument.piano,
          ),
          'guitar': WriterMelodyPerformance(
            instrument: HarmonyLaneInstrument.fretboard,
          ),
        },
      );
      final groups = flattenPlaybackEvents(
        project,
        const [],
      ).single.sequencedNoteGroups;
      expect(groups, hasLength(2));
      expect(groups.singleWhere((g) => !g.isGuitar).notes, hasLength(2));
      final guitar = groups.singleWhere((g) => g.isGuitar);
      expect(guitar.notes, hasLength(1));
      expect(guitar.guitarTone, isNull);
    });

    test('harmony block fires a chord stab at every bar it spans', () {
      const block = SongBlock(
        id: 'b1',
        startBar: 1,
        spanBars: 2,
        chordSymbol: 'C',
        chordQuality: '',
        chordRootPc: 0,
        chordNotes: ['C', 'E', 'G'],
      );
      const lane = SongLane(
        id: 'l1',
        kind: SongLaneKind.harmony,
        order: 0,
        blocks: [block],
      );
      const section = SongSection(
        id: 's1',
        lengthBars: 4,
        order: 0,
        lanes: [lane],
      );
      final events = flattenPlaybackEvents(
        projectWith(sections: [section]),
        const [],
      );
      // measureTicks = 16; bars 1 and 2 -> ticks 16 and 32.
      expect(events.map((e) => e.tick).toList(), [16, 32]);
      expect(events.first.midiNotes, [60, 64, 67]);
    });

    test('section repeat re-fires events at each repeat offset', () {
      const block = SongBlock(
        id: 'b1',
        startBar: 0,
        spanBars: 1,
        chordSymbol: 'C',
        chordQuality: '',
        chordRootPc: 0,
        chordNotes: ['C'],
      );
      const lane = SongLane(
        id: 'l1',
        kind: SongLaneKind.harmony,
        order: 0,
        blocks: [block],
      );
      const section = SongSection(
        id: 's1',
        lengthBars: 2,
        order: 0,
        repeat: 2,
        lanes: [lane],
      );
      final events = flattenPlaybackEvents(
        projectWith(sections: [section]),
        const [],
      );
      // Section instance 0 at bar 0 (tick 0), instance 1 at bar 2 (tick 32).
      expect(events.map((e) => e.tick).toList(), [0, 32]);
    });

    test('block spanning past section end is clipped', () {
      const block = SongBlock(
        id: 'b1',
        startBar: 1,
        spanBars: 5, // section is only 2 bars long
        chordSymbol: 'C',
        chordQuality: '',
        chordRootPc: 0,
        chordNotes: ['C'],
      );
      const lane = SongLane(
        id: 'l1',
        kind: SongLaneKind.harmony,
        order: 0,
        blocks: [block],
      );
      const section = SongSection(
        id: 's1',
        lengthBars: 2,
        order: 0,
        lanes: [lane],
      );
      final events = flattenPlaybackEvents(
        projectWith(sections: [section]),
        const [],
      );
      expect(events.map((e) => e.tick).toList(), [16]); // bar 1 only
    });

    test(
      'drum block fires pattern hits at native ticks, tiled to block span',
      () {
        const pattern = DrumPattern(
          id: 'p1',
          name: 'beat',
          lengthTicks: 16, // one bar
          lanes: [
            DrumLaneSequence(laneId: DrumLaneId.kick, activeTicks: [0, 8]),
          ],
        );
        const block = SongBlock(
          id: 'b1',
          startBar: 0,
          spanBars: 2,
          patternId: 'p1',
        );
        const lane = SongLane(
          id: 'l1',
          kind: SongLaneKind.drum,
          order: 0,
          blocks: [block],
        );
        const section = SongSection(
          id: 's1',
          lengthBars: 2,
          order: 0,
          lanes: [lane],
        );
        final events = flattenPlaybackEvents(
          projectWith(sections: [section], drumPatterns: [pattern]),
          const [],
        );
        expect(events.map((e) => e.tick).toList(), [0, 8, 16, 24]);
        expect(events.first.drumLanes, [DrumLaneId.kick]);
      },
    );

    const threeBarMelody = NotePattern(
      id: 'melody',
      name: 'Lead',
      lengthTicks: 48,
      notes: [
        NotePatternNote(id: 'a', midiNote: 60, startTick: 0, durationTicks: 4),
        NotePatternNote(
          id: 'b',
          midiNote: 64,
          startTick: 20,
          durationTicks: 20,
          onsetOffsetMs: 12,
        ),
        NotePatternNote(id: 'c', midiNote: 67, startTick: 44, durationTicks: 8),
      ],
      pitchRangeStart: 48,
      pitchRangeEnd: 84,
      snapTicks: 1,
      highlightedNotes: [],
    );

    test('a melody plays once from its placement start, not timeline zero', () {
      const lane = SongLane(
        id: 'melody-lane',
        kind: SongLaneKind.melody,
        order: 0,
        blocks: [
          SongBlock(
            id: 'melody-block',
            startBar: 2,
            spanBars: 3,
            patternId: 'melody',
          ),
        ],
      );
      const section = SongSection(
        id: 'section',
        lengthBars: 8,
        order: 0,
        lanes: [lane],
      );

      final events = flattenPlaybackEvents(
        projectWith(sections: [section], melodyPatterns: [threeBarMelody]),
        const [],
      );

      expect(events.map((event) => event.tick), [32, 52, 76]);
      expect(
        events.first.tick,
        32,
        reason: 'the melody starts at the placement bar, not timeline zero',
      );
      final clipped = events.last.sequencedNoteGroups.single.notes.single;
      expect(clipped.id, 'c');
      expect(clipped.durationTicks, 4);
      expect(clipped.startTick, 76);
    });

    test('a shorter placement clips later melody notes', () {
      const lane = SongLane(
        id: 'melody-lane',
        kind: SongLaneKind.melody,
        order: 0,
        blocks: [
          SongBlock(
            id: 'melody-block',
            startBar: 2,
            spanBars: 1,
            patternId: 'melody',
          ),
        ],
      );
      const section = SongSection(
        id: 'section',
        lengthBars: 8,
        order: 0,
        lanes: [lane],
      );

      final events = flattenPlaybackEvents(
        projectWith(sections: [section], melodyPatterns: [threeBarMelody]),
        const [],
      );

      expect(events.map((event) => event.tick), [32]);
      expect(events.single.sequencedNoteGroups.single.notes.single.id, 'a');
    });

    test('a longer placement plays once then stays silent, never loops', () {
      const lane = SongLane(
        id: 'melody-lane',
        kind: SongLaneKind.melody,
        order: 0,
        blocks: [
          SongBlock(
            id: 'melody-block',
            startBar: 2,
            spanBars: 5,
            patternId: 'melody',
          ),
        ],
      );
      const section = SongSection(
        id: 'section',
        lengthBars: 8,
        order: 0,
        lanes: [lane],
      );

      final events = flattenPlaybackEvents(
        projectWith(sections: [section], melodyPatterns: [threeBarMelody]),
        const [],
      );

      expect(events.map((event) => event.tick), [32, 52, 76]);
      expect(
        events.where((event) => event.tick >= 80),
        isEmpty,
        reason: 'no note repeats after the three-bar melody ends',
      );
    });

    test('legacy melody longer than 32 bars stays silent after bar 32', () {
      const legacy = NotePattern(
        id: 'melody',
        name: 'Long legacy',
        lengthTicks: 33 * 16,
        notes: [
          NotePatternNote(
            id: 'first',
            midiNote: 60,
            startTick: 0,
            durationTicks: 4,
          ),
          NotePatternNote(
            id: 'last-visible',
            midiNote: 64,
            startTick: 31 * 16,
            durationTicks: 4,
          ),
          NotePatternNote(
            id: 'hatched',
            midiNote: 67,
            startTick: 32 * 16,
            durationTicks: 4,
          ),
        ],
        pitchRangeStart: 48,
        pitchRangeEnd: 84,
        snapTicks: 1,
        highlightedNotes: [],
      );
      const lane = SongLane(
        id: 'melody-lane',
        kind: SongLaneKind.melody,
        order: 0,
        blocks: [
          SongBlock(
            id: 'melody-block',
            startBar: 0,
            spanBars: 33,
            patternId: 'melody',
          ),
        ],
      );
      const section = SongSection(
        id: 'section',
        lengthBars: 40,
        order: 0,
        lanes: [lane],
      );

      final events = flattenPlaybackEvents(
        projectWith(sections: [section], melodyPatterns: [legacy]),
        const [],
      );

      expect(
        events.map((event) => event.tick),
        [0, 31 * 16],
        reason: 'notes in the hatched bars after 32 never sound',
      );
      expect(events.expand((event) => event.midiNotes), isNot(contains(67)));
    });

    test(
      'automatic lane repeats remain arrangement-level placement repeats',
      () {
        const lane = SongLane(
          id: 'melody-lane',
          kind: SongLaneKind.melody,
          order: 0,
          repeat: 2,
          blocks: [
            SongBlock(
              id: 'melody-block',
              startBar: 0,
              spanBars: 1,
              patternId: 'melody',
            ),
          ],
        );
        const section = SongSection(
          id: 'repeated',
          lengthBars: 2,
          order: 0,
          repeat: 2,
          lanes: [lane],
        );

        final events = flattenPlaybackEvents(
          projectWith(sections: [section], melodyPatterns: [threeBarMelody]),
          const [],
        );

        expect(events.map((event) => event.tick), [0, 16, 32, 48]);
      },
    );

    test(
      'strum uses the explicitly anchored chord and staggers low-to-high',
      () {
        const primary = SongLane(
          id: 'primary',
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
        );
        const selected = SongLane(
          id: 'selected',
          kind: SongLaneKind.harmony,
          order: 1,
          blocks: [
            SongBlock(
              id: 'g',
              startBar: 0,
              spanBars: 1,
              chordSymbol: 'G',
              chordQuality: '',
              chordRootPc: 7,
              chordNotes: ['G', 'B', 'D'],
            ),
          ],
        );
        const strumLane = SongLane(
          id: 'strum',
          kind: SongLaneKind.guitarStrum,
          order: 2,
          anchorLaneId: 'selected',
          blocks: [
            SongBlock(
              id: 'strum-block',
              startBar: 0,
              spanBars: 1,
              patternId: 'strum-pattern',
            ),
          ],
        );
        const pattern = GuitarStrumPattern(
          id: 'strum-pattern',
          name: 'Down',
          lengthTicks: 16,
          events: [
            GuitarStrumEvent(tick: 0, direction: GuitarStrumDirection.down),
          ],
        );
        const section = SongSection(
          id: 's1',
          lengthBars: 1,
          order: 0,
          lanes: [primary, selected, strumLane],
        );
        final events = flattenPlaybackEvents(
          projectWith(sections: [section], guitarStrumPatterns: [pattern]),
          const [],
        );
        final stroke = events.single.strokeGroups.single;
        expect(stroke.notes.map((note) => note.midiNote), [67, 71, 74]);
        expect(stroke.notes.map((note) => note.onsetOffsetMs), [0, 12, 24]);
        expect(stroke.notes.map((note) => note.durationTicks), [2, 2, 2]);
        expect(
          events.single.noteGroups.every((group) => !group.isGuitar),
          isTrue,
        );
        expect(events.single.sequencedNoteGroups, isEmpty);
      },
    );

    test(
      'strum stays silent when its explicit harmony anchor has no chord',
      () {
        const primary = SongLane(
          id: 'primary',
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
              chordNotes: ['C'],
            ),
          ],
        );
        const emptyAnchor = SongLane(
          id: 'empty',
          kind: SongLaneKind.harmony,
          order: 1,
        );
        const strumLane = SongLane(
          id: 'strum',
          kind: SongLaneKind.guitarStrum,
          order: 2,
          anchorLaneId: 'empty',
          blocks: [
            SongBlock(
              id: 'block',
              startBar: 0,
              spanBars: 1,
              patternId: 'pattern',
            ),
          ],
        );
        const section = SongSection(
          id: 's1',
          lengthBars: 1,
          order: 0,
          lanes: [primary, emptyAnchor, strumLane],
        );
        const pattern = GuitarStrumPattern(
          id: 'pattern',
          name: 'Down',
          lengthTicks: 16,
          events: [
            GuitarStrumEvent(tick: 0, direction: GuitarStrumDirection.down),
          ],
        );
        final events = flattenPlaybackEvents(
          projectWith(sections: [section], guitarStrumPatterns: [pattern]),
          const [],
        );
        expect(events.map((event) => event.tick), [
          0,
        ]); // Primary chord still plays.
        expect(events.single.strokeGroups, isEmpty);
      },
    );

    test('strum requires an explicit live Fretboard Harmony anchor', () {
      const primary = SongLane(
        id: 'primary',
        kind: SongLaneKind.harmony,
        order: 0,
        blocks: [
          SongBlock(
            id: 'chord',
            startBar: 0,
            spanBars: 1,
            chordSymbol: 'C',
            chordQuality: '',
            chordRootPc: 0,
            chordNotes: ['C', 'E', 'G'],
          ),
        ],
      );
      const pattern = GuitarStrumPattern(
        id: 'pattern',
        name: 'Down',
        lengthTicks: 16,
        events: [
          GuitarStrumEvent(tick: 0, direction: GuitarStrumDirection.down),
        ],
      );

      for (final (anchorLaneId, shouldStrum) in [
        ('primary', true),
        (null, false),
        ('deleted-harmony', false),
      ]) {
        final section = SongSection(
          id: 'section',
          lengthBars: 1,
          order: 0,
          lanes: [
            primary,
            SongLane(
              id: 'strum',
              kind: SongLaneKind.guitarStrum,
              order: 1,
              anchorLaneId: anchorLaneId,
              blocks: const [
                SongBlock(
                  id: 'strum-block',
                  startBar: 0,
                  spanBars: 1,
                  patternId: 'pattern',
                ),
              ],
            ),
          ],
        );
        final events = flattenPlaybackEvents(
          projectWith(sections: [section], guitarStrumPatterns: [pattern]),
          const [],
        );
        final strokes = [for (final event in events) ...event.strokeGroups];
        expect(strokes, shouldStrum ? hasLength(1) : isEmpty);
        if (shouldStrum) expect(strokes.single.notes, hasLength(3));
      }
    });

    test('delayed voices shorten at the melody and strum block boundary', () {
      const section = SongSection(
        id: 'boundary-section',
        lengthBars: 1,
        order: 0,
        lanes: [
          SongLane(
            id: 'harmony',
            kind: SongLaneKind.harmony,
            order: 0,
            blocks: [
              SongBlock(
                id: 'chord',
                startBar: 0,
                spanBars: 1,
                chordSymbol: 'C',
                chordQuality: '',
                chordRootPc: 0,
                chordNotes: ['C', 'E', 'G'],
              ),
            ],
          ),
          SongLane(
            id: 'melody-lane',
            kind: SongLaneKind.melody,
            order: 1,
            blocks: [
              SongBlock(
                id: 'melody-block',
                startBar: 0,
                spanBars: 1,
                patternId: 'melody-pattern',
              ),
            ],
          ),
          SongLane(
            id: 'strum-lane',
            kind: SongLaneKind.guitarStrum,
            order: 2,
            anchorLaneId: 'harmony',
            blocks: [
              SongBlock(
                id: 'strum-block',
                startBar: 0,
                spanBars: 1,
                patternId: 'strum-pattern',
              ),
            ],
          ),
        ],
      );
      const melody = NotePattern(
        id: 'melody-pattern',
        name: 'Lead',
        lengthTicks: 16,
        notes: [
          NotePatternNote(
            id: 'boundary-melody',
            midiNote: 72,
            startTick: 15,
            durationTicks: 3,
            onsetOffsetMs: 36,
          ),
        ],
        pitchRangeStart: 48,
        pitchRangeEnd: 84,
        snapTicks: 1,
        highlightedNotes: [],
      );
      const strum = GuitarStrumPattern(
        id: 'strum-pattern',
        name: 'Down',
        lengthTicks: 16,
        events: [
          GuitarStrumEvent(tick: 15, direction: GuitarStrumDirection.down),
        ],
      );

      final event = flattenPlaybackEvents(
        projectWith(
          sections: [section],
          melodyPatterns: [melody],
          guitarStrumPatterns: [strum],
        ),
        const [],
      ).singleWhere((event) => event.tick == 15);
      final melodyNotes = event.sequencedNoteGroups
          .expand((group) => group.notes)
          .toList();
      final strumNotes = event.strokeGroups.single.notes;

      expect(
        melodyNotes.where((note) => note.id == 'boundary-melody'),
        hasLength(1),
      );
      expect(
        strumNotes.where((note) => note.id.startsWith('strum_')),
        hasLength(3),
      );
      for (final note in [...melodyNotes, ...strumNotes]) {
        final availableWindowMs = (16 - note.startTick) * 125;
        final effectiveDurationMs =
            note.durationTicks * 125 + note.durationOffsetMs;
        expect(note.durationTicks, 1);
        expect(note.durationOffsetMs, lessThanOrEqualTo(0));
        expect(
          note.onsetOffsetMs + effectiveDurationMs,
          lessThanOrEqualTo(availableWindowMs),
        );
        expect(effectiveDurationMs, greaterThan(0));
      }
    });

    group('strum strokes', () {
      List<SongwriterPlaybackEvent> strokesOf(
        List<GuitarStrumEvent> strokes, {
        int patternLengthTicks = 16,
        int lengthBars = 1,
      }) {
        final pattern = GuitarStrumPattern(
          id: 'pattern',
          name: 'Pattern',
          lengthTicks: patternLengthTicks,
          events: strokes,
        );
        final section = SongSection(
          id: 'section',
          lengthBars: lengthBars,
          order: 0,
          lanes: [
            SongLane(
              id: 'primary',
              kind: SongLaneKind.harmony,
              order: 0,
              blocks: [
                SongBlock(
                  id: 'chord',
                  startBar: 0,
                  spanBars: lengthBars,
                  chordSymbol: 'C',
                  chordQuality: '',
                  chordRootPc: 0,
                  chordNotes: const ['C', 'E', 'G'],
                ),
              ],
            ),
            SongLane(
              id: 'strum',
              kind: SongLaneKind.guitarStrum,
              order: 1,
              anchorLaneId: 'primary',
              blocks: [
                SongBlock(
                  id: 'block',
                  startBar: 0,
                  spanBars: lengthBars,
                  patternId: 'pattern',
                ),
              ],
            ),
          ],
        );
        return flattenPlaybackEvents(
          projectWith(sections: [section], guitarStrumPatterns: [pattern]),
          const [],
        );
      }

      int effectiveMs(NotePatternNote note) =>
          note.durationTicks * 125 + note.durationOffsetMs;

      test('up strokes sound the chord from the highest string down', () {
        final events = strokesOf(const [
          GuitarStrumEvent(tick: 0, direction: GuitarStrumDirection.down),
          GuitarStrumEvent(tick: 4, direction: GuitarStrumDirection.up),
        ]);
        final down = events.firstWhere((e) => e.tick == 0).strokeGroups.single;
        final up = events.firstWhere((e) => e.tick == 4).strokeGroups.single;
        expect(down.notes.map((n) => n.midiNote), [60, 64, 67]);
        expect(up.notes.map((n) => n.midiNote), [67, 64, 60]);
        expect(up.notes.map((n) => n.onsetOffsetMs), [0, 12, 24]);
      });

      test('each stroke is one group carrying its mix and string ids', () {
        final events = strokesOf(const [
          GuitarStrumEvent(tick: 0, direction: GuitarStrumDirection.down),
          GuitarStrumEvent(tick: 8, direction: GuitarStrumDirection.up),
        ]);
        final strokes = [for (final e in events) ...e.strokeGroups];
        expect(strokes, hasLength(2));
        expect(events.expand((e) => e.sequencedNoteGroups), isEmpty);
        expect(strokes.first.notes.map((n) => n.id).toList(), [
          'strum_block_0_0',
          'strum_block_0_1',
          'strum_block_0_2',
        ]);
        expect(strokes.every((s) => s.volume == 1.0 && s.pan == 0.0), isTrue);
      });

      test('the next stroke clips every string of the earlier stroke', () {
        final events = strokesOf(const [
          GuitarStrumEvent(tick: 0, direction: GuitarStrumDirection.down),
          GuitarStrumEvent(tick: 1, direction: GuitarStrumDirection.up),
        ]);
        final first = events.firstWhere((e) => e.tick == 0).strokeGroups.single;
        for (final note in first.notes) {
          expect(
            note.onsetOffsetMs + effectiveMs(note),
            lessThanOrEqualTo(125),
          );
          expect(effectiveMs(note), greaterThan(0));
        }
        final second = events
            .firstWhere((e) => e.tick == 1)
            .strokeGroups
            .single;
        expect(effectiveMs(second.notes.first), greaterThan(125));
      });

      test('the pattern loop edge clips the last stroke before repeating', () {
        final events = strokesOf(
          const [
            GuitarStrumEvent(tick: 3, direction: GuitarStrumDirection.down),
          ],
          patternLengthTicks: 4,
          lengthBars: 1,
        );
        final struck = events.where((e) => e.strokeGroups.isNotEmpty).toList();
        expect(struck.map((e) => e.tick), [3, 7, 11, 15]);
        for (final event in struck) {
          final stroke = event.strokeGroups.single;
          for (final note in stroke.notes) {
            expect(note.durationTicks, 1);
            expect(
              note.onsetOffsetMs + effectiveMs(note),
              lessThanOrEqualTo(125),
            );
          }
        }
      });
    });

    test('save block resolves embedded snapshot to per-bar stabs', () {
      final snap = PianoSnapshot(
        currentRange: PianoRangeName.key61,
        selectedKeys: const [
          PianoCoordinate(keyIndex: 0, midiNote: 60, noteName: 'C4'),
        ],
        selectedNotes: const ['C'],
        viewMode: PianoViewMode.exact,
      );
      final block = SongBlock(
        id: 'b1',
        startBar: 0,
        spanBars: 1,
        embedded: snap,
      );
      final lane = SongLane(
        id: 'l1',
        kind: SongLaneKind.save,
        order: 0,
        blocks: [block],
      );
      final section = SongSection(
        id: 's1',
        lengthBars: 1,
        order: 0,
        lanes: [lane],
      );
      final events = flattenPlaybackEvents(
        projectWith(sections: [section]),
        const [],
      );
      expect(events.single.tick, 0);
      expect(events.single.midiNotes, [60]);
    });

    test('events at the same tick merge midiNotes and drumLanes', () {
      const drumPattern = DrumPattern(
        id: 'p1',
        name: 'beat',
        lengthTicks: 16,
        lanes: [
          DrumLaneSequence(laneId: DrumLaneId.kick, activeTicks: [0]),
        ],
      );
      const harmony = SongLane(
        id: 'l1',
        kind: SongLaneKind.harmony,
        order: 0,
        blocks: [
          SongBlock(
            id: 'b1',
            startBar: 0,
            spanBars: 1,
            chordSymbol: 'C',
            chordQuality: '',
            chordRootPc: 0,
            chordNotes: ['C'],
          ),
        ],
      );
      const drums = SongLane(
        id: 'l2',
        kind: SongLaneKind.drum,
        order: 1,
        blocks: [
          SongBlock(id: 'b2', startBar: 0, spanBars: 1, patternId: 'p1'),
        ],
      );
      const section = SongSection(
        id: 's1',
        lengthBars: 1,
        order: 0,
        lanes: [harmony, drums],
      );
      final events = flattenPlaybackEvents(
        projectWith(sections: [section], drumPatterns: [drumPattern]),
        const [],
      );
      expect(events, hasLength(1));
      expect(events.single.midiNotes, isNotEmpty);
      expect(events.single.drumLanes, [DrumLaneId.kick]);
    });
  });

  group('sub-bar chord segments', () {
    // A Harmony library save in project `p`: an E5 shape on standard tuning.
    final shape = FretboardSnapshot(
      tuning: TuningName.standard,
      numFrets: 24,
      capo: 0,
      selectedCells: const [
        FretCoordinate(stringIndex: 5, fret: 0, noteName: 'E'),
        FretCoordinate(stringIndex: 4, fret: 2, noteName: 'B'),
      ],
      selectedNotes: const ['E', 'B'],
      viewMode: FretboardViewMode.exact,
      inputMode: FretboardInputMode.chord,
    );
    final save = SaveEntry(
      id: 'e5',
      name: 'E5',
      folderId: 'imported',
      snapshot: HarmonyChordSnapshot(
        harmonyInstrument: HarmonyLaneInstrument.fretboard,
        writerBlock: const WriterBlockSnapshot(
          laneKind: SongLaneKind.harmony,
          chordSymbol: 'E5',
          chordNotes: ['E', 'B'],
        ),
        instrumentState: shape,
      ),
      createdAt: 0,
      updatedAt: 0,
      order: 0,
    );
    const folders = [
      SaveFolder(
        id: 'p',
        name: 'Project',
        createdAt: 0,
        order: 0,
        kind: SaveFolderKind.project,
        projectConfig: ProjectConfig(),
      ),
      SaveFolder(
        id: 'imported',
        name: 'Imported chords',
        parentId: 'p',
        createdAt: 0,
        order: 0,
      ),
    ];
    const segment = ChordSegment(
      id: 'seg',
      startTick: 4,
      spanTicks: 4,
      chordSymbol: 'E5',
      saveId: 'e5',
      midiNotes: [60, 67],
    );

    test('the save for the lane instrument sounds first', () {
      final pianoSave = SaveEntry(
        id: 'e5-piano',
        name: 'E5',
        folderId: 'imported',
        snapshot: HarmonyChordSnapshot(
          harmonyInstrument: HarmonyLaneInstrument.piano,
          writerBlock: const WriterBlockSnapshot(
            laneKind: SongLaneKind.harmony,
            chordSymbol: 'E5',
            chordNotes: ['E', 'B'],
          ),
          instrumentState: PianoSnapshot(
            currentRange: PianoRangeName.key49,
            selectedKeys: const [
              PianoCoordinate(keyIndex: 16, midiNote: 52, noteName: 'E'),
              PianoCoordinate(keyIndex: 23, midiNote: 59, noteName: 'B'),
            ],
            selectedNotes: const ['E', 'B'],
            viewMode: PianoViewMode.exact,
          ),
        ),
        createdAt: 0,
        updatedAt: 0,
        order: 0,
      );
      const both = ChordSegment(
        id: 'both',
        startTick: 0,
        spanTicks: 4,
        chordSymbol: 'E5',
        librarySaveIds: ['e5-piano', 'e5'],
        midiNotes: [60, 67],
      );

      expect(
        segmentMidiNotes(
          both,
          [save, pianoSave],
          projectId: 'p',
          folders: folders,
        ),
        [40, 47],
      );
      expect(
        segmentMidiNotes(
          both,
          [save, pianoSave],
          projectId: 'p',
          folders: folders,
          instrument: HarmonyLaneInstrument.piano,
        ),
        [52, 59],
      );
      // Without the Fretboard save, the Piano one still sounds.
      expect(
        segmentMidiNotes(both, [pianoSave], projectId: 'p', folders: folders),
        [52, 59],
      );
    });

    test('the linked library save is canonical, low string first', () {
      expect(
        segmentMidiNotes(segment, [save], projectId: 'p', folders: folders),
        [40, 47],
      );
    });

    test('falls back to the file pitches outside the save\'s project', () {
      expect(
        segmentMidiNotes(segment, [save], projectId: 'q', folders: folders),
        [60, 67],
      );
      expect(
        segmentMidiNotes(segment, const [], projectId: 'p', folders: folders),
        [60, 67],
      );
    });

    test('a segment plays its save on its own beat', () {
      const project = SongwriterProjectSnapshot(
        config: SongwriterConfig(tempo: 120, beatsPerBar: 4, beatUnit: 4),
        sections: [
          SongSection(
            id: 's',
            lengthBars: 1,
            order: 0,
            lanes: [
              SongLane(
                id: 'h',
                kind: SongLaneKind.harmony,
                order: 0,
                harmonyInstrument: HarmonyLaneInstrument.fretboard,
                blocks: [
                  SongBlock(
                    id: 'b',
                    startBar: 0,
                    spanBars: 1,
                    chordSymbol: 'E5',
                    chordSegments: [segment],
                  ),
                ],
              ),
            ],
          ),
        ],
      );

      final events = flattenPlaybackEvents(
        project,
        [save],
        projectId: 'p',
        folders: folders,
      );
      expect(events.map((event) => event.tick), [4]);
      expect(events.single.midiNotes, [40, 47]);
    });
  });
}
