import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:muzician/models/fretboard.dart';
import 'package:muzician/models/harmony_lane_instrument.dart';
import 'package:muzician/models/piano.dart';
import 'package:muzician/models/save_system.dart';
import 'package:muzician/models/songwriter.dart';
import 'package:muzician/schema/rules/muzician_exchange_import_rules.dart';
import 'package:muzician/schema/rules/songwriter_playback_rules.dart';
import 'package:muzician/schema/rules/songwriter_rules.dart';

Map<String, dynamic> loadSchema() => jsonDecode(
  File('schemas/muzician-exchange.v1.schema.json').readAsStringSync(),
) as Map<String, dynamic>;

Map<String, dynamic> loadFacgce() => jsonDecode(
  File('test/fixtures/muzician_exchange_facgce.json').readAsStringSync(),
) as Map<String, dynamic>;

/// A minimal valid document, for mapping cases the FACGCE file does not cover.
const standardTuning = [
  {'note': 'E2', 'midi': 40},
  {'note': 'A2', 'midi': 45},
  {'note': 'D3', 'midi': 50},
  {'note': 'G3', 'midi': 55},
  {'note': 'B3', 'midi': 59},
  {'note': 'E4', 'midi': 64},
];

Map<String, dynamic> minimalDocument({
  double bars = 1,
  List<Map<String, dynamic>> chords = const [],
  List<Map<String, Object>> tuning = standardTuning,
  int capo = 0,
}) => {
  'format': 'muzician-exchange',
  'version': 1,
  'title': 'Minimal',
  'key': null,
  'tempo': 90.4,
  'timeSignature': {'beats': 4, 'beatUnit': 4},
  'instrument': {
    'kind': 'guitar',
    'strings': 6,
    'tuningOrder': 'low-to-high',
    'capo': capo,
    'tuning': tuning,
  },
  'sections': [
    {'name': 'Riff', 'bars': bars, 'repeat': 1, 'chords': chords},
  ],
};

Map<String, dynamic> chord({
  required String symbol,
  required double startBeat,
  required double durationBeats,
  String? romanNumeral,
  List<String> notes = const ['C', 'E', 'G'],
  List<int> midi = const [48, 52, 55],
  List<Map<String, int>> voicing = const [
    {'stringIndex': 5, 'fret': 3},
  ],
}) => {
  'symbol': symbol,
  'rootPc': 0,
  'quality': '',
  'bassPc': null,
  'romanNumeral': romanNumeral,
  'startBeat': startBeat,
  'durationBeats': durationBeats,
  'notes': notes,
  'midi': midi,
  'voicing': voicing,
};

void main() {
  group('importMuzicianExchange', () {
    test('maps the FACGCE example onto a Writer project', () {
      final project = importMuzicianExchange(
        jsonEncode(loadFacgce()),
        schema: loadSchema(),
      ).project;

      expect(project.name, 'FACGCE riff – sviluppo in quattro sezioni');
      expect(
        {for (final section in project.sections) section.lanes.single.trackId},
        {project.sections.first.lanes.single.id},
      );
      expect(project.config.tempo, 86);
      expect(project.config.beatsPerBar, 4);
      expect(project.config.beatUnit, 4);
      expect(project.config.keyRoot, 3); // Eb
      expect(project.config.keyScaleName, 'major');

      expect(project.sections.map((section) => section.label).toList(), [
        'Strofa',
        'Pre-ritornello',
        'Ritornello',
        'Bridge',
      ]);
      expect(project.sections.map((section) => section.repeat).toList(), [
        2,
        1,
        2,
        1,
      ]);
      expect(project.sections.map((section) => section.lengthBars).toList(), [
        2,
        3,
        4,
        4,
      ]);
      for (final section in project.sections) {
        expect(section.lanes, hasLength(1));
        expect(section.lanes.single.kind, SongLaneKind.harmony);
        expect(
          section.lanes.single.harmonyInstrument,
          HarmonyLaneInstrument.fretboard,
        );
      }
    });

    test('keeps chord names and Roman numerals exactly as in the file', () {
      final project = importMuzicianExchange(
        jsonEncode(loadFacgce()),
        schema: loadSchema(),
      ).project;
      final strofa = project.sections.first.lanes.single.blocks;

      expect(strofa, hasLength(2));
      expect(strofa.first.chordSymbol, 'AbMaj9');
      expect(strofa.first.romanNumeral, 'IVmaj9');
      expect(strofa.first.chordSegments.map((s) => s.chordSymbol).toList(), [
        'AbMaj9',
        'Fsus13/Bb',
      ]);
      expect(strofa.first.chordSegments.map((s) => s.romanNumeral).toList(), [
        'IVmaj9',
        'Vadd11',
      ]);
      expect(strofa.last.chordSegments.map((s) => s.chordSymbol).toList(), [
        'Cmadd11',
        'Ebsus2',
        'F7sus/D',
      ]);
      expect(strofa.last.chordSegments.map((s) => s.romanNumeral).toList(), [
        'viadd11',
        'Isus2',
        'Vadd11 (basso sul 7)',
      ]);
      // No root/quality on the block: the app must not re-spell or re-derive
      // an imported chord, and playback reads the segments.
      for (final block in strofa) {
        expect(block.chordRootPc, isNull);
        expect(block.chordQuality, isNull);
      }
      expect(strofa.first.chordSegments.first.midiNotes, [
        44,
        48,
        51,
        58,
        63,
        67,
      ]);
    });

    test('places sub-bar chords on their own beats', () {
      final project = importMuzicianExchange(
        jsonEncode(loadFacgce()),
        schema: loadSchema(),
      ).project;
      final blocks = project.sections.first.lanes.single.blocks;

      expect(blocks.first.startBar, 0);
      expect(blocks.first.spanBars, 1);
      expect(
        blocks.first.chordSegments
            .map((s) => (s.startTick, s.spanTicks))
            .toList(),
        [(0, 8), (8, 8)],
      );
      expect(blocks.last.startBar, 1);
      expect(
        blocks.last.chordSegments
            .map((s) => (s.startTick, s.spanTicks))
            .toList(),
        [(0, 8), (8, 4), (12, 4)],
      );
    });

    test('plays the imported chords at the right beats', () {
      final project = importMuzicianExchange(
        jsonEncode(loadFacgce()),
        schema: loadSchema(),
      ).project;
      final events = flattenPlaybackEvents(project, const []);

      expect(events.map((event) => event.tick).toList(), [
        // Strofa, two passes of 2 bars.
        0, 8, 16, 24, 28, //
        32, 40, 48, 56, 60,
        // Pre-ritornello, 3 bars.
        64, 80, 96, 104,
        // Ritornello, two passes of 4 bars.
        112, 128, 144, 160,
        176, 192, 208, 224,
        // Bridge, 4 bars.
        240, 256, 272, 288, 296,
      ]);
      expect(events.first.midiNotes, [44, 48, 51, 58, 63, 67]);
      expect(events[3].midiNotes, [51, 58, 63, 65]); // Ebsus2, one beat
    });

    test('rounds fractional bars up and keeps the tail silent', () {
      final project = importMuzicianExchange(
        jsonEncode(
          minimalDocument(
            bars: 2.875,
            chords: [chord(symbol: 'C', startBeat: 0, durationBeats: 4)],
          ),
        ),
        schema: loadSchema(),
      ).project;

      expect(project.sections.single.lengthBars, 3);
      expect(project.sections.single.lanes.single.blocks.single.spanBars, 1);
      expect(
        project
            .sections
            .single
            .lanes
            .single
            .blocks
            .single
            .chordSegments
            .single
            .spanTicks,
        16,
      );
    });

    test('spans a block across the bars of a long chord', () {
      final project = importMuzicianExchange(
        jsonEncode(
          minimalDocument(
            bars: 2,
            chords: [chord(symbol: 'C', startBeat: 0, durationBeats: 8)],
          ),
        ),
        schema: loadSchema(),
      ).project;
      final block = project.sections.single.lanes.single.blocks.single;

      expect(block.startBar, 0);
      expect(block.spanBars, 2);
      expect(block.chordSegments.single.startTick, 0);
      expect(block.chordSegments.single.spanTicks, 32);
    });

    test('rounds a fractional tempo to a whole BPM', () {
      final project = importMuzicianExchange(
        jsonEncode(minimalDocument()),
        schema: loadSchema(),
      ).project;

      expect(project.config.tempo, 90);
      expect(project.config.keyRoot, isNull);
      expect(project.config.keyScaleName, isNull);
    });

    test('refuses a file with another format', () {
      final document = loadFacgce()..['format'] = 'tab-lab';

      expect(
        () =>
            importMuzicianExchange(jsonEncode(document), schema: loadSchema()),
        throwsA(
          isA<MuzicianExchangeException>().having(
            (error) => error.message,
            'message',
            allOf(
              contains('not a muzician-exchange file'),
              contains('tab-lab'),
            ),
          ),
        ),
      );
    });

    test('refuses an unsupported version', () {
      final document = loadFacgce()..['version'] = 2;

      expect(
        () =>
            importMuzicianExchange(jsonEncode(document), schema: loadSchema()),
        throwsA(
          isA<MuzicianExchangeException>().having(
            (error) => error.message,
            'message',
            allOf(contains('version 2'), contains('imports version 1')),
          ),
        ),
      );
    });

    test('refuses a schema violation', () {
      final document = loadFacgce();
      final sections = document['sections'] as List;
      final chords = (sections.first as Map<String, dynamic>)['chords'] as List;
      (chords.first as Map<String, dynamic>)['durationBeats'] = 0;

      expect(
        () =>
            importMuzicianExchange(jsonEncode(document), schema: loadSchema()),
        throwsA(
          isA<MuzicianExchangeException>().having(
            (error) => error.message,
            'message',
            allOf(
              contains('muzician-exchange v1 schema'),
              contains('sections[0].chords[0].durationBeats'),
            ),
          ),
        ),
      );
    });

    test('refuses an unknown property', () {
      final document = loadFacgce()..['capo'] = 3;

      expect(
        () =>
            importMuzicianExchange(jsonEncode(document), schema: loadSchema()),
        throwsA(
          isA<MuzicianExchangeException>().having(
            (error) => error.message,
            'message',
            contains('capo: is not allowed'),
          ),
        ),
      );
    });

    test('refuses a missing required property', () {
      final document = loadFacgce()..remove('sections');

      expect(
        () =>
            importMuzicianExchange(jsonEncode(document), schema: loadSchema()),
        throwsA(
          isA<MuzicianExchangeException>().having(
            (error) => error.message,
            'message',
            contains('sections: is required'),
          ),
        ),
      );
    });

    test('refuses text that is not JSON', () {
      expect(
        () => importMuzicianExchange('not json', schema: loadSchema()),
        throwsA(
          isA<MuzicianExchangeException>().having(
            (error) => error.message,
            'message',
            contains('not valid JSON'),
          ),
        ),
      );
    });
  });

  group('Harmony library chords', () {
    List<String> names(
      MuzicianExchangeImport imported,
      HarmonyLaneInstrument instrument,
    ) => [
      for (final chord in imported.libraryChords)
        if (chord.snapshot.harmonyInstrument == instrument) chord.name,
    ];

    const facgceChords = [
      'AbMaj9',
      'Fsus13/Bb',
      'Cmadd11',
      'Ebsus2',
      'F7sus/D',
      'Fm9',
      'Bbsus4',
      'Bb',
      'Ebmaj7',
      'Abm6',
      'Cb',
      'Db',
    ];

    test('files one Fretboard and one Piano save per distinct chord', () {
      final imported = importMuzicianExchange(
        jsonEncode(loadFacgce()),
        schema: loadSchema(),
      );

      expect(imported.libraryNotice, isNull);
      expect(names(imported, HarmonyLaneInstrument.fretboard), facgceChords);
      expect(names(imported, HarmonyLaneInstrument.piano), facgceChords);
      for (final chord in imported.libraryChords) {
        expect(isWriterEligibleHarmonySnapshot(chord.snapshot), isTrue);
        // Exact Harmony: the literal name, no identity to re-derive.
        expect(chord.snapshot.writerBlock.chordSymbol, chord.name);
        expect(chord.snapshot.writerBlock.chordRootPc, isNull);
        expect(chord.snapshot.writerBlock.chordQuality, isNull);
        expect(chord.snapshot.writerBlock.romanNumeral, isNull);
      }
    });

    test('the Fretboard save is the file voicing with tuning and capo', () {
      final imported = importMuzicianExchange(
        jsonEncode(loadFacgce()),
        schema: loadSchema(),
      );
      final abMaj9 = imported.libraryChords.first.snapshot;

      expect(abMaj9.harmonyInstrument, HarmonyLaneInstrument.fretboard);
      final shape = abMaj9.instrumentState as FretboardSnapshot;
      expect(shape.tuning, TuningName.facgce);
      expect(shape.capo, 3);
      expect(shape.inputMode, FretboardInputMode.chord);
      expect(shape.selectedCells.map((cell) => (cell.stringIndex, cell.fret)), [
        (0, 3),
        (1, 3),
        (2, 3),
        (3, 3),
        (4, 3),
        (5, 3),
      ]);
      expect(snapshotMidiNotes(shape), [44, 48, 51, 58, 63, 67]);
    });

    test('the Piano save holds the file pitches once each', () {
      final imported = importMuzicianExchange(
        jsonEncode(loadFacgce()),
        schema: loadSchema(),
      );
      final fm9 = imported.libraryChords.singleWhere(
        (chord) =>
            chord.name == 'Fm9' &&
            chord.snapshot.harmonyInstrument == HarmonyLaneInstrument.piano,
      );
      final keys = fm9.snapshot.instrumentState as PianoSnapshot;

      // The file has 63 twice (two strings); a piano key sounds once.
      expect(keys.selectedKeys.map((key) => key.midiNote), [53, 56, 63, 67]);
      expect(keys.currentRange, PianoRangeName.key49);
      expect(keys.selectedKeys.first.keyIndex, 53 - 36);
    });

    test('lists every segment\'s saves, shared across sections', () {
      final imported = importMuzicianExchange(
        jsonEncode(loadFacgce()),
        schema: loadSchema(),
      );
      String idOf(String name, HarmonyLaneInstrument instrument) => imported
          .libraryChords
          .singleWhere(
            (chord) =>
                chord.name == name &&
                chord.snapshot.harmonyInstrument == instrument,
          )
          .id;
      final segments = [
        for (final section in imported.project.sections)
          for (final block in section.lanes.single.blocks)
            ...block.chordSegments,
      ];

      expect(segments, hasLength(18));
      for (final segment in segments) {
        expect(segment.saveId, isNull);
        expect(segment.librarySaveIds, [
          idOf(segment.chordSymbol!, HarmonyLaneInstrument.fretboard),
          idOf(segment.chordSymbol!, HarmonyLaneInstrument.piano),
        ]);
      }
    });

    test('names a second shape of the same chord with a counter', () {
      final imported = importMuzicianExchange(
        jsonEncode(
          minimalDocument(
            chords: [
              chord(symbol: 'C', startBeat: 0, durationBeats: 2),
              chord(
                symbol: 'C',
                startBeat: 2,
                durationBeats: 2,
                voicing: const [
                  {'stringIndex': 4, 'fret': 3},
                ],
              ),
            ],
          ),
        ),
        schema: loadSchema(),
      );

      expect(names(imported, HarmonyLaneInstrument.fretboard), ['C', 'C (2)']);
      // Same pitches, same Piano save.
      expect(names(imported, HarmonyLaneInstrument.piano), ['C']);
    });

    test('adds only Piano saves for a tuning with no Fretboard preset', () {
      final imported = importMuzicianExchange(
        jsonEncode(
          minimalDocument(
            tuning: const [
              {'note': 'C2', 'midi': 36},
              {'note': 'G2', 'midi': 43},
              {'note': 'D3', 'midi': 50},
              {'note': 'G3', 'midi': 55},
              {'note': 'A3', 'midi': 57},
              {'note': 'D4', 'midi': 62},
            ],
            chords: [chord(symbol: 'C', startBeat: 0, durationBeats: 4)],
          ),
        ),
        schema: loadSchema(),
      );

      expect(names(imported, HarmonyLaneInstrument.fretboard), isEmpty);
      expect(names(imported, HarmonyLaneInstrument.piano), ['C']);
      expect(imported.libraryNotice, contains('C2 G2 D3 G3 A3 D4'));
      expect(imported.libraryNotice, contains('for Piano only'));
      final segment = imported
          .project
          .sections
          .single
          .lanes
          .single
          .blocks
          .single
          .chordSegments
          .single;
      expect(segment.librarySaveIds, [imported.libraryChords.single.id]);
      expect(segment.midiNotes, [48, 52, 55]);
    });

    test('skips a voicing behind the capo and says so', () {
      final imported = importMuzicianExchange(
        jsonEncode(
          minimalDocument(
            capo: 5,
            chords: [
              chord(symbol: 'C', startBeat: 0, durationBeats: 2),
              chord(
                symbol: 'G',
                startBeat: 2,
                durationBeats: 2,
                voicing: const [
                  {'stringIndex': 5, 'fret': 7},
                ],
              ),
            ],
          ),
        ),
        schema: loadSchema(),
      );

      expect(names(imported, HarmonyLaneInstrument.fretboard), ['G']);
      expect(names(imported, HarmonyLaneInstrument.piano), ['C', 'G']);
      expect(
        imported.libraryNotice,
        'No playable Fretboard shape for C. Every chord still plays from '
        'the file.',
      );
    });

    test('skips pitches no piano range holds and says so', () {
      final imported = importMuzicianExchange(
        jsonEncode(
          minimalDocument(
            chords: [
              chord(
                symbol: 'Low',
                startBeat: 0,
                durationBeats: 4,
                midi: const [12, 19],
              ),
            ],
          ),
        ),
        schema: loadSchema(),
      );

      expect(names(imported, HarmonyLaneInstrument.piano), isEmpty);
      expect(names(imported, HarmonyLaneInstrument.fretboard), ['Low']);
      expect(imported.libraryNotice, contains('No piano range holds Low.'));
    });

    test('matches tunings to Fretboard presets', () {
      expect(
        muzicianExchangeTuning([41, 45, 48, 55, 60, 64]),
        TuningName.facgce,
      );
      expect(
        muzicianExchangeTuning([40, 45, 50, 55, 59, 64]),
        TuningName.standard,
      );
      expect(muzicianExchangeTuning([40, 45, 50, 55, 59, 65]), isNull);
    });
  });

  group('muzicianExchangeProjectName', () {
    test('keeps a valid title', () {
      expect(muzicianExchangeProjectName('  My   song '), 'My song');
    });

    test('clips a long title to the folder-name limit', () {
      final name = muzicianExchangeProjectName('x' * 80);

      expect(name.length, 60);
      expect(isValidFolderNameForTest(name), isTrue);
    });

    test('falls back for an empty title', () {
      expect(muzicianExchangeProjectName('   '), 'Imported song');
    });
  });
}

bool isValidFolderNameForTest(String name) {
  final trimmed = name.trim();
  return trimmed.isNotEmpty && trimmed.length <= 60;
}
