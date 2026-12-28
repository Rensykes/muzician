import 'package:flutter_test/flutter_test.dart';
import 'package:muzician/models/fretboard.dart';
import 'package:muzician/models/harmony_lane_instrument.dart';
import 'package:muzician/models/songwriter.dart';
import 'package:muzician/schema/rules/guitar_pro_import_rules.dart';
import 'package:muzician/schema/rules/songwriter_track_rules.dart';
import 'package:muzician/schema/rules/writer_note_tracks_import_rules.dart'
    show writerImportMaxRepeat;

import '../../support/guitar_pro_fixtures.dart';

// ── Helpers ─────────────────────────────────────────────────────────────────

const _std = [40, 45, 50, 55, 59, 64];

/// A GP 7/8 note on [string] (0 = lowest) and [fret] of [tuning].
FxNote _tab(int string, int fret, {List<int> tuning = _std}) =>
    FxNote.tab(string, fret, midi: tuning[string] + fret);

FxBeat _q(FxNote note) => FxBeat([note]);
FxBeat _e(FxNote note) => FxBeat([note], value: 'Eighth');

List<FxMasterBar> _bars(int n, {String time = '4/4'}) => [
  for (var i = 0; i < n; i++) FxMasterBar(time: time),
];

/// A note as the project holds it, on the song's timeline.
typedef _N = ({int tick, int midi, int length, (int, int)? position});

List<_N> _notes(GuitarProImport imported, String label) {
  final project = imported.project;
  final measure = project.config.measureTicks;
  final out = <_N>[];
  var sectionStart = 0;
  for (final section in project.sections) {
    for (final lane in section.lanes.where((l) => l.label == label)) {
      for (final block in lane.blocks) {
        final pattern = project.melodyPatterns
            .where((p) => p.id == block.patternId)
            .firstOrNull;
        if (pattern == null) continue;
        final performance = project.melodyPerformancesByPatternId[pattern.id];
        for (final note in pattern.notes) {
          final position = performance?.fretboardPositionsByNoteId[note.id];
          out.add((
            tick: (sectionStart + block.startBar) * measure + note.startTick,
            midi: note.midiNote,
            length: note.durationTicks,
            position: position == null
                ? null
                : (position.stringIndex, position.fret),
          ));
        }
      }
    }
    sectionStart += section.lengthBars;
  }
  out.sort((a, b) => a.tick != b.tick ? a.tick - b.tick : a.midi - b.midi);
  return out;
}

/// Drum hits as `tick:lane`, on the song's timeline.
List<String> _drumHits(GuitarProImport imported) {
  final project = imported.project;
  final measure = project.config.measureTicks;
  final out = <String>[];
  var sectionStart = 0;
  for (final section in project.sections) {
    for (final lane in section.lanes.where(
      (l) => l.kind == SongLaneKind.drum,
    )) {
      for (final block in lane.blocks) {
        final pattern = project.drumPatterns
            .where((p) => p.id == block.patternId)
            .firstOrNull;
        if (pattern == null) continue;
        for (final sequence in pattern.lanes) {
          for (final tick in sequence.activeTicks) {
            out.add(
              '${(sectionStart + block.startBar) * measure + tick}:'
              '${sequence.laneId.name}',
            );
          }
        }
      }
    }
    sectionStart += section.lengthBars;
  }
  out.sort((a, b) => int.parse(a.split(':')[0]) - int.parse(b.split(':')[0]));
  return out;
}

GuitarProImport _import(String xml, {bool gpx = false}) =>
    importGuitarProFile(gpx ? gpxFile(xml) : gpZip(xml), name: 'Fixture');

void main() {
  group('a guitar track in a preset tuning', () {
    final xml = gpif(
      tempos: const [FxTempo(0, 100)],
      masterBars: [
        const FxMasterBar(sharps: -1, marker: 'Verse'),
        const FxMasterBar(sharps: -1),
      ],
      tracks: [
        FxTrack(
          'Lead',
          [
            FxBar.of([
              _q(_tab(0, 3)), // G2 on the low E string
              _e(_tab(5, 0)), // open high E
              _e(_tab(4, 1)), // C4
              FxBeat([_tab(3, 2)], value: 'Eighth', dots: 1),
              FxBeat([_tab(2, 0)], value: '16th'),
            ]),
            FxBar.of([
              _q(_tab(1, 0)),
              const FxBeat.rest(value: 'Half'),
              _q(_tab(1, 2)),
            ]),
          ],
          tuning: _std,
          program: 25,
        ),
      ],
    );

    test('config, lane and notes on the grid', () {
      final imported = _import(xml);
      final project = imported.project;
      expect(project.config.tempo, 100);
      expect(project.config.beatsPerBar, 4);
      expect(project.config.keyRoot, 5); // F major: one flat
      expect(project.config.keyScaleName, 'major');
      expect(project.sections, hasLength(1));
      expect(project.sections.single.label, 'Verse');
      expect(project.sections.single.lengthBars, 2);
      final lane = project.sections.single.lanes.single;
      expect(lane.label, 'Lead');
      expect(lane.kind, SongLaneKind.melody);
      expect(lane.melodySound, MelodyLaneSound.cleanGuitar);
      expect(lane.sourceProgram, 25);

      final notes = _notes(imported, 'Lead');
      expect(
        [for (final n in notes) (n.tick, n.midi, n.length)],
        [
          (0, 43, 4),
          (4, 64, 2),
          (6, 60, 2),
          (8, 57, 3), // dotted eighth
          (11, 50, 1),
          (16, 45, 4),
          (28, 47, 4),
        ],
      );
      expect(imported.report.notesQuantized, 0);
    });

    test('every note keeps its string and fret, highest string first', () {
      final imported = _import(xml);
      final notes = _notes(imported, 'Lead');
      expect(
        [for (final n in notes) (n.position?.$1, n.position?.$2)],
        [(5, 3), (0, 0), (1, 1), (2, 2), (3, 0), (4, 0), (4, 2)],
      );
      final project = imported.project;
      final pattern = project.melodyPatterns.single;
      final performance = project.melodyPerformancesByPatternId[pattern.id]!;
      expect(performance.instrument, HarmonyLaneInstrument.fretboard);
      expect(performance.fretboardPositionsByNoteId, hasLength(7));
      // Each position gives the note's pitch on the Standard preset.
      final strings = [64, 59, 55, 50, 45, 40];
      for (final n in notes) {
        expect(strings[n.position!.$1] + n.position!.$2, n.midi);
      }
      expect(imported.fretboardTuning, TuningName.standard);
      expect(imported.report.fretboardTunings, [('Lead', TuningName.standard)]);
      expect(imported.report.notes.fretboardNotesImported, 7);
      expect(imported.report.pitchOnlyNotes, 0);
      expect(imported.report.unpositionedNotes, 0);
      expect(
        imported.report.headline,
        contains('7 keep their string and fret'),
      );
    });

    test('the same score as .gpx imports the same project', () {
      final a = _import(xml);
      final b = _import(xml, gpx: true);
      expect(_notes(b, 'Lead'), _notes(a, 'Lead'));
    });
  });

  group('notes without a string and fret', () {
    test('GP 6 pitch-only notes keep their pitch and get no position', () {
      // E4 (64) is also the open high E string: a reader that turned
      // pitch-only notes into string 0 / fret 0 would claim exactly that.
      final xml = gpif(
        gp6: true,
        masterBars: _bars(1),
        tracks: [
          FxTrack('Voice', [
            FxBar.of([
              _q(const FxNote.pitch6(5, 4)), // E4 = 5 * 12 + 4 = 64
              _q(const FxNote.pitch6(5, 7)), // G4
              _q(const FxNote.pitch6(3, 0)), // C2 = 36
              _q(const FxNote.pitch6(5, 4)),
            ]),
          ], program: 54),
          FxTrack(
            'Guitar',
            [
              FxBar.of([
                _q(const FxNote.tab6(5, 0)),
                _q(
                  const FxNote.pitch6(5, 4),
                ), // one pitch-only note on a guitar
                _q(const FxNote.tab6(4, 1)),
              ]),
            ],
            tuning: _std,
            program: 27,
          ),
        ],
      );
      final imported = _import(xml, gpx: true);
      final voice = _notes(imported, 'Voice');
      expect([for (final n in voice) n.midi], [64, 67, 36, 64]);
      expect(voice.every((n) => n.position == null), isTrue);
      final voicePattern = imported.project.melodyPatterns.firstWhere(
        (p) => p.notes.length == 4,
      );
      expect(
        imported.project.melodyPerformancesByPatternId.containsKey(
          voicePattern.id,
        ),
        isFalse,
        reason: 'a lane without positions has no fretboard performance',
      );

      final guitar = _notes(imported, 'Guitar');
      expect([for (final n in guitar) n.midi], [64, 64, 60]);
      expect(
        [for (final n in guitar) n.position?.$2],
        [0, null, 1],
        reason: 'the pitch-only E4 is not an open string',
      );
      expect(guitar[0].position?.$1, 0);

      final report = imported.report;
      expect(report.pitchOnlyNotes, 5);
      expect(report.pitchOnlyTracks, ['Voice', 'Guitar']);
      expect(report.notesWithoutPitch, 0);
      expect(
        report.carried,
        anyElement(
          allOf(
            contains('5 notes have no string and fret'),
            contains('exact pitch'),
          ),
        ),
      );
      expect(
        report.losses,
        isNot(anyElement(contains('no string and fret'))),
        reason: 'notes kept by pitch are not a loss',
      );
    });

    test(
      'a note that has neither pitch nor usable string and fret is counted',
      () {
        final xml = gpif(
          gp6: true,
          masterBars: _bars(1),
          tracks: [
            FxTrack('NoTuning', [
              FxBar.of([
                _q(const FxNote.tab6(2, 3)), // string/fret but no tuning
                _q(const FxNote.pitch6(5, 0)),
              ]),
            ], program: 25),
          ],
        );
        final imported = _import(xml);
        expect([for (final n in _notes(imported, 'NoTuning')) n.midi], [60]);
        expect(imported.report.notesWithoutPitch, 1);
        expect(imported.report.notesKept, 1);
        expect(imported.report.losses, anyElement(contains('neither a pitch')));
      },
    );
  });

  group('when a string and fret cannot be kept', () {
    test('a seven-string or non-preset tuning imports by pitch only', () {
      const seven = [35, 40, 45, 50, 55, 59, 64];
      const odd = [40, 45, 50, 55, 59, 63]; // no Fretboard preset
      final xml = gpif(
        masterBars: _bars(1),
        tracks: [
          FxTrack(
            'Seven',
            [
              FxBar.of([
                _q(_tab(0, 2, tuning: seven)),
                _q(_tab(6, 1, tuning: seven)),
              ]),
            ],
            tuning: seven,
            program: 30,
          ),
          FxTrack(
            'Odd',
            [
              FxBar.of([_q(_tab(5, 3, tuning: odd))]),
            ],
            tuning: odd,
            program: 25,
          ),
        ],
      );
      final imported = _import(xml);
      expect([for (final n in _notes(imported, 'Seven')) n.midi], [37, 65]);
      expect(
        _notes(imported, 'Seven').every((n) => n.position == null),
        isTrue,
      );
      expect(_notes(imported, 'Odd').single.midi, 66);
      expect(imported.project.melodyPerformancesByPatternId, isEmpty);
      expect(imported.fretboardTuning, isNull);
      expect(imported.report.unpositionedNotes, 3);
      expect(imported.report.unpositionedTracks, ['Seven', 'Odd']);
      expect(imported.report.pitchOnlyNotes, 0);
      expect(
        imported.report.carried,
        anyElement(contains('not a six-string guitar in a Fretboard tuning')),
      );
    });

    test('a track that is not a guitar keeps pitch but no position', () {
      final xml = gpif(
        masterBars: _bars(1),
        tracks: [
          FxTrack(
            'Flute',
            [
              FxBar.of([_q(_tab(5, 5)), _q(_tab(4, 3))]),
            ],
            tuning: _std,
            program: 73,
          ),
        ],
      );
      final imported = _import(xml);
      expect([for (final n in _notes(imported, 'Flute')) n.midi], [69, 62]);
      expect(imported.project.melodyPerformancesByPatternId, isEmpty);
      expect(imported.report.unpositionedNotes, 2);
    });

    test('a fret beyond the Fretboard stays a note without a position', () {
      final xml = gpif(
        masterBars: _bars(1),
        tracks: [
          FxTrack(
            'Lead',
            [
              FxBar.of([_q(FxNote.tab(5, 26, midi: 90)), _q(_tab(5, 5))]),
            ],
            tuning: _std,
            program: 25,
          ),
        ],
      );
      final imported = _import(xml);
      final notes = _notes(imported, 'Lead');
      expect(notes[0].position, isNull);
      expect(notes[1].position?.$2, 5);
      expect(imported.report.unpositionedNotes, 1);
    });

    test('a capo adds to the frets: position is the physical fret', () {
      final gp7 = gpif(
        masterBars: _bars(1),
        tracks: [
          FxTrack(
            'Lead',
            [
              FxBar.of([
                _q(FxNote.tab(5, 0, midi: 66)),
                _q(FxNote.tab(0, 3, midi: 45)),
              ]),
            ],
            tuning: _std,
            capo: 2,
            program: 25,
          ),
        ],
      );
      final gp6 = gpif(
        gp6: true,
        masterBars: _bars(1),
        tracks: [
          FxTrack(
            'Lead',
            [
              FxBar.of([
                _q(const FxNote.tab6(5, 0)),
                _q(const FxNote.tab6(0, 3)),
              ]),
            ],
            tuning: _std,
            capo: 2,
            program: 25,
          ),
        ],
      );
      for (final imported in [_import(gp7), _import(gp6, gpx: true)]) {
        final notes = _notes(imported, 'Lead');
        expect([for (final n in notes) n.midi], [66, 45]);
        expect([for (final n in notes) n.position], [(0, 2), (5, 5)]);
      }
    });
  });

  group('two formats, one song', () {
    test('GP 6 and GP 7/8 files of the same song give the same project', () {
      FxTrack guitar(bool gp6) => FxTrack(
        'Guitar',
        [
          FxBar.of([
            for (final (s, f) in [(0, 3), (3, 2), (5, 0), (2, 5)])
              _q(gp6 ? FxNote.tab6(s, f) : _tab(s, f)),
          ]),
        ],
        tuning: _std,
        program: 26,
      );
      FxTrack voice(bool gp6) => FxTrack('Voice', [
        FxBar.of([
          for (final midi in [72, 71, 69, 67])
            _q(gp6 ? FxNote.pitch6(midi ~/ 12, midi % 12) : FxNote.pitch(midi)),
        ]),
      ], program: 52);
      FxTrack drums(bool gp6) => FxTrack('Kit', [
        FxBar.of([
          for (final (gm, element, variation) in [
            (36, 0, 0),
            (42, 10, 0),
            (38, 1, 0),
            (46, 10, 2),
          ])
            _q(
              gp6
                  ? FxNote(element: element, variation: variation)
                  : FxNote(midi: gm),
            ),
        ]),
      ], drumKit: true);
      final masterBars = [const FxMasterBar(sharps: 2, minor: true)];
      final gp7 = _import(
        gpif(
          masterBars: masterBars,
          tracks: [guitar(false), voice(false), drums(false)],
        ),
      );
      final gp6 = _import(
        gpif(
          gp6: true,
          masterBars: masterBars,
          tracks: [guitar(true), voice(true), drums(true)],
        ),
        gpx: true,
      );
      for (final label in ['Guitar', 'Voice']) {
        expect(_notes(gp6, label), _notes(gp7, label), reason: label);
      }
      expect(_drumHits(gp6), _drumHits(gp7));
      expect(_drumHits(gp7), [
        '0:kick',
        '4:closedHiHat',
        '8:snare',
        '12:openHiHat',
      ]);
      expect(gp6.project.config.keyRoot, gp7.project.config.keyRoot);
      expect(gp7.project.config.keyRoot, 11); // two sharps minor: B minor
      expect(gp7.project.config.keyScaleName, 'minor');
    });
  });

  group('time', () {
    test(
      'triplets and dotted notes land on the nearest grid step, counted',
      () {
        final xml = gpif(
          masterBars: _bars(1),
          tracks: [
            FxTrack('Lead', [
              FxBar.of([
                for (final midi in [60, 62, 64])
                  FxBeat([FxNote.pitch(midi)], value: 'Eighth', tuplet: (3, 2)),
                _q(const FxNote.pitch(65)),
                FxBeat([const FxNote.pitch(67)], value: 'Half'),
              ]),
            ]),
          ],
        );
        final imported = _import(xml);
        expect(
          [
            for (final n in _notes(imported, 'Lead'))
              (n.tick, n.midi, n.length),
          ],
          [(0, 60, 1), (1, 62, 2), (3, 64, 1), (4, 65, 4), (8, 67, 8)],
        );
        // Each triplet note starts or ends between grid steps.
        expect(imported.report.notesQuantized, 3);
        expect(imported.report.losses, anyElement(contains('tuplets')));
      },
    );

    test('the tempo is the time-weighted average, and changes are counted', () {
      final xml = gpif(
        tempos: const [FxTempo(0, 120), FxTempo(1, 60)],
        masterBars: _bars(2),
        tracks: [
          FxTrack('Lead', [
            FxBar.of([_q(const FxNote.pitch(60))]),
            FxBar.of([_q(const FxNote.pitch(62))]),
          ]),
        ],
      );
      final imported = _import(xml);
      // 4 beats at 120 and 4 at 60: 8 beats in 0.1 min.
      expect(imported.project.config.tempo, 80);
      expect(imported.report.tempoChanges, 1);
      expect(
        imported.report.losses,
        anyElement(
          allOf(
            contains('starts at 120 BPM and changes tempo 1 time'),
            contains('between 60 and 120 BPM'),
            contains('time-weighted average, 80 BPM'),
          ),
        ),
      );
      expect(imported.report.tempoStartBpm, 120);
    });

    test('a tempo counted in another beat is used as is and said so', () {
      final xml = gpif(
        tempos: const [FxTempo(0, 90, unit: 4)],
        masterBars: _bars(1),
        tracks: [
          FxTrack('Lead', [
            FxBar.of([_q(const FxNote.pitch(60))]),
          ]),
        ],
      );
      final imported = _import(xml);
      expect(imported.project.config.tempo, 90);
      expect(imported.report.tempoUnitsNotQuarter, 1);
      expect(
        imported.report.losses,
        anyElement(contains('other than the quarter')),
      );
    });

    test(
      'the first time signature wins; bars in another meter keep one bar each',
      () {
        final xml = gpif(
          masterBars: const [
            FxMasterBar(time: '3/4'),
            FxMasterBar(time: '4/4'), // a longer bar
            FxMasterBar(time: '3/4'),
          ],
          tracks: [
            FxTrack('Lead', [
              FxBar.of([_q(const FxNote.pitch(60))]),
              FxBar.of([
                _q(const FxNote.pitch(62)),
                _q(const FxNote.pitch(64)),
                _q(const FxNote.pitch(65)),
                _q(const FxNote.pitch(67)), // the fourth beat: past a 3/4 bar
              ]),
              FxBar.of([_q(const FxNote.pitch(69))]),
            ]),
          ],
        );
        final imported = _import(xml);
        expect(imported.project.config.beatsPerBar, 3);
        expect(imported.project.config.beatUnit, 4);
        final measure = imported.project.config.measureTicks;
        expect(measure, 12);
        final notes = _notes(imported, 'Lead');
        expect([for (final n in notes) n.midi], [60, 62, 64, 65, 69]);
        expect(notes.last.tick, 2 * measure, reason: 'bar 3 stays bar 3');
        final report = imported.report;
        expect(report.timeSignatureChangesDropped, 1);
        expect(report.barsInOtherMeter, 1);
        expect(report.notesBeyondBar, 1);
        expect(report.notesKept, 5);
        expect(
          report.losses,
          anyElement(contains('past the end of the project')),
        );
      },
    );

    test('a tie continues the note before it, across bars', () {
      final xml = gpif(
        masterBars: _bars(2),
        tracks: [
          FxTrack('Lead', [
            FxBar.of([
              const FxBeat.rest(value: 'Half'),
              FxBeat([const FxNote.pitch(62)], value: 'Half'),
            ]),
            FxBar.of([
              _q(const FxNote.pitch(62).tied()),
              _q(const FxNote.pitch(64)),
            ]),
          ]),
        ],
      );
      final imported = _import(xml);
      expect(
        [for (final n in _notes(imported, 'Lead')) (n.tick, n.midi, n.length)],
        [(8, 62, 12), (20, 64, 4)],
      );
      expect(imported.report.tiesMerged, 1);
      expect(imported.report.notesTotal, 3);
      expect(imported.report.notesKept, 3);
    });

    test('grace notes are left out and counted, and do not take time', () {
      final xml = gpif(
        masterBars: _bars(1),
        tracks: [
          FxTrack('Lead', [
            FxBar.of([
              FxBeat([const FxNote.pitch(70)], value: '16th', grace: true),
              _q(const FxNote.pitch(72)),
              _q(const FxNote.pitch(74)),
            ]),
          ]),
        ],
      );
      final imported = _import(xml);
      expect(
        [for (final n in _notes(imported, 'Lead')) (n.tick, n.midi)],
        [(0, 72), (4, 74)],
      );
      expect(imported.report.graceNotesDropped, 1);
      expect(imported.report.notesTotal, 3);
      expect(imported.report.notesKept, 2);
    });

    test('voices are merged, and the same pitch on the same step once', () {
      final xml = gpif(
        masterBars: _bars(1),
        tracks: [
          FxTrack('Lead', [
            FxBar([
              [_q(const FxNote.pitch(60)), _q(const FxNote.pitch(62))],
              [
                FxBeat([const FxNote.pitch(48)], value: 'Half'),
                FxBeat([const FxNote.pitch(62)], value: 'Half'),
              ],
            ]),
          ]),
        ],
      );
      final imported = _import(xml);
      expect(
        [for (final n in _notes(imported, 'Lead')) (n.tick, n.midi)],
        [(0, 48), (0, 60), (4, 62), (8, 62)],
      );
      expect(imported.report.notes.repeatedNotesMerged, 0);

      final same = gpif(
        masterBars: _bars(1),
        tracks: [
          FxTrack('Lead', [
            FxBar([
              [_q(const FxNote.pitch(60))],
              [_q(const FxNote.pitch(60))],
            ]),
          ]),
        ],
      );
      final merged = _import(same);
      expect(_notes(merged, 'Lead'), hasLength(1));
      expect(merged.report.notes.repeatedNotesMerged, 1);
      expect(merged.report.notesKept, 1);
    });
  });

  group('structure', () {
    test('a song over 32 bars is split into sections; a mark starts one', () {
      final marks = [
        for (var i = 0; i < 70; i++)
          FxMasterBar(marker: i == 0 ? 'Intro' : (i == 40 ? 'Chorus' : null)),
      ];
      final xml = gpif(
        masterBars: marks,
        tracks: [
          FxTrack('Lead', [
            for (var i = 0; i < 70; i++)
              FxBar.of([_q(FxNote.pitch(48 + i % 24))]),
          ]),
        ],
      );
      final imported = _import(xml);
      final sections = imported.project.sections;
      expect(
        [for (final s in sections) s.label],
        ['Intro', 'Intro (2)', 'Chorus'],
      );
      expect([for (final s in sections) s.lengthBars], [32, 8, 30]);
      expect(imported.report.notes.barsImported, 70);
      expect(imported.report.notes.sectionCount, 3);
      expect(_notes(imported, 'Lead'), hasLength(70));
    });

    test('the song has the tracks of the file, whatever its sections', () {
      FxTrack track(String name, bool Function(int bar) plays) =>
          FxTrack(name, [
            for (var bar = 0; bar < 70; bar++)
              FxBar.of([
                if (plays(bar))
                  _q(FxNote.pitch(48 + bar % 24))
                else
                  const FxBeat.rest(value: 'Whole'),
              ]),
          ]);
      final sections = _import(
        gpif(
          masterBars: _bars(70),
          tracks: [
            track('Vocals', (bar) => bar == 0),
            track('Gtr', (_) => true),
            // Two tracks of one name stay two.
            track('Gtr', (bar) => bar > 40),
          ],
        ),
      ).project.sections;
      expect(sections, hasLength(3));
      final tracks = songTracks(sections);
      expect(
        [for (final track in tracks) track.places.first.lane.label],
        ['Vocals', 'Gtr', 'Gtr'],
      );
      for (final section in sections) {
        expect(
          section.lanes.map((lane) => lane.trackId),
          everyElement(isNotNull),
        );
      }
    });

    test('a repeat that is one section becomes its repeat count', () {
      final xml = gpif(
        masterBars: const [
          FxMasterBar(),
          FxMasterBar(),
          FxMasterBar(repeatStart: true),
          FxMasterBar(),
          FxMasterBar(),
          FxMasterBar(repeatEnd: true, repeatCount: 3),
          FxMasterBar(),
          FxMasterBar(),
        ],
        tracks: [
          FxTrack('Lead', [
            for (var i = 0; i < 8; i++) FxBar.of([_q(FxNote.pitch(60 + i))]),
          ]),
        ],
      );
      final imported = _import(xml);
      final sections = imported.project.sections;
      expect([for (final s in sections) s.lengthBars], [2, 4, 2]);
      expect([for (final s in sections) s.repeat], [1, 3, 1]);
      expect(imported.report.notes.repeatsKept, 1);
      expect(imported.report.notes.repeatsNotKept, 0);
      expect(imported.report.carried, anyElement(contains('1 repeat became')));
      // The final count is spelled out per section.
      expect(
        imported.report.carried,
        anyElement(contains('“Part 2” plays 3 times')),
      );
      expect(imported.report.notes.repeatPlays, [('Part 2', 3)]);
    });

    test('a huge repeat count is limited and said so', () {
      final xml = gpif(
        masterBars: const [
          FxMasterBar(repeatStart: true),
          FxMasterBar(repeatEnd: true, repeatCount: 2000000000),
        ],
        tracks: [
          FxTrack('Lead', [
            FxBar.of([_q(const FxNote.pitch(60))]),
            FxBar.of([_q(const FxNote.pitch(62))]),
          ]),
        ],
      );
      final imported = _import(xml);
      expect(imported.project.sections.single.repeat, writerImportMaxRepeat);
      expect(writerImportMaxRepeat, 32);
      expect(imported.report.notes.repeatsKept, 1);
      expect(imported.report.notes.repeatsClamped, 1);
      expect(
        imported.report.losses,
        anyElement(contains('above 32 and was limited to 32')),
      );
    });

    test('a repeat count within the limit is not reported as limited', () {
      final xml = gpif(
        masterBars: const [
          FxMasterBar(repeatStart: true),
          FxMasterBar(repeatEnd: true, repeatCount: 32),
        ],
        tracks: [
          FxTrack('Lead', [
            FxBar.of([_q(const FxNote.pitch(60))]),
            FxBar.of([_q(const FxNote.pitch(62))]),
          ]),
        ],
      );
      final imported = _import(xml);
      expect(imported.project.sections.single.repeat, 32);
      expect(imported.report.notes.repeatsClamped, 0);
      expect(imported.report.losses, isNot(anyElement(contains('limited to'))));
    });

    test('a repeat longer than a section is counted, not kept', () {
      final xml = gpif(
        masterBars: [
          for (var i = 0; i < 40; i++)
            FxMasterBar(repeatStart: i == 0, repeatEnd: i == 39),
        ],
        tracks: [
          FxTrack('Lead', [
            for (var i = 0; i < 40; i++) FxBar.of([_q(FxNote.pitch(60))]),
          ]),
        ],
      );
      final imported = _import(xml);
      expect(imported.project.sections.every((s) => s.repeat == 1), isTrue);
      expect(imported.report.notes.repeatsKept, 0);
      expect(imported.report.notes.repeatsNotKept, 1);
      expect(imported.report.losses, anyElement(contains('plays once')));
    });

    test('bars of an alternate ending are counted', () {
      final xml = gpif(
        masterBars: const [
          FxMasterBar(),
          FxMasterBar(alternateEnding: true),
          FxMasterBar(alternateEnding: true),
        ],
        tracks: [
          FxTrack('Lead', [
            for (var i = 0; i < 3; i++) FxBar.of([_q(FxNote.pitch(60))]),
          ]),
        ],
      );
      final imported = _import(xml);
      expect(imported.report.alternateEndingBars, 2);
      expect(imported.report.losses, anyElement(contains('alternate ending')));
    });
  });

  group('percussion', () {
    test('GP 7/8 reads the Midi note, or the articulation without one', () {
      final xml = gpif(
        masterBars: _bars(1),
        tracks: [
          FxTrack(
            'Kit',
            [
              FxBar.of([
                _q(const FxNote(midi: 36)),
                _q(const FxNote(articulation: 1)), // 38 by its articulation
                _q(const FxNote(midi: 51)), // ride: no Writer lane
                _q(const FxNote(articulation: 7)), // no such articulation
              ]),
            ],
            drumKit: true,
            articulations: const [36, 38],
          ),
        ],
      );
      final imported = _import(xml);
      expect(_drumHits(imported), ['0:kick', '4:snare']);
      expect(imported.report.notes.drumNotesDropped, 1);
      expect(imported.report.unmappedPercussionHits, 1);
      expect(imported.report.notesKept, 2);
      expect(imported.report.losses, anyElement(contains('percussion hit is')));
      expect(
        imported.project.sections.single.lanes.single.kind,
        SongLaneKind.drum,
      );
    });

    test('GP 6 reads the known drums and counts the unknown ones', () {
      final xml = gpif(
        gp6: true,
        masterBars: _bars(1),
        tracks: [
          FxTrack('Kit', [
            FxBar.of([
              _q(const FxNote(element: 0, variation: 0)), // kick
              _q(const FxNote(element: 99, variation: 0)), // unknown
              _q(const FxNote(element: 13, variation: 0)), // crash
              _q(const FxNote(element: 15, variation: 0)), // ride
            ]),
          ], drumKit: true),
        ],
      );
      final imported = _import(xml, gpx: true);
      expect(_drumHits(imported), ['0:kick', '8:crash']);
      expect(imported.report.unmappedPercussionHits, 1);
      expect(imported.report.notes.drumNotesDropped, 1);
    });

    test('a GP 6 track of Element notes is percussion without saying so', () {
      final xml = gpif(
        gp6: true,
        masterBars: _bars(1),
        tracks: [
          FxTrack('Hits', [
            FxBar.of([
              _q(const FxNote(element: 1, variation: 0)),
              _q(const FxNote(element: 0, variation: 0)),
            ]),
          ]),
        ],
      );
      expect(_drumHits(_import(xml)), ['0:snare', '4:kick']);
    });
  });

  group('refusals', () {
    Matcher refusedWith(String text) => throwsA(
      isA<GuitarProImportException>().having(
        (e) => e.message,
        'message',
        contains(text),
      ),
    );

    test('a score with no notes', () {
      final xml = gpif(
        masterBars: _bars(2),
        tracks: [
          FxTrack('Lead', [const FxBar.empty(), const FxBar.empty()]),
        ],
      );
      expect(() => _import(xml), refusedWith('no notes'));
    });

    test('a score whose notes are all out of range', () {
      final xml = gpif(
        masterBars: _bars(1),
        tracks: [
          FxTrack('Lead', [
            FxBar.of([_q(const FxNote.pitch(10)), _q(const FxNote.pitch(120))]),
          ]),
        ],
      );
      expect(() => _import(xml), refusedWith('no notes the Writer can import'));
    });

    test('XML that is not a score', () {
      expect(
        () => importGuitarProFile(gpZip('<other/>')),
        refusedWith('no GPIF data'),
      );
      expect(
        () => importGuitarProFile(gpZip('not xml at all <')),
        refusedWith('not readable'),
      );
    });

    test('a score with no bars or no tracks', () {
      expect(
        () => importGuitarProFile(
          gpZip('<GPIF><Tracks><Track id="0"/></Tracks></GPIF>'),
        ),
        refusedWith('no bars'),
      );
      expect(
        () => importGuitarProFile(
          gpZip('<GPIF><MasterBars><MasterBar/></MasterBars></GPIF>'),
        ),
        refusedWith('no tracks'),
      );
    });
  });

  group('a score with a DOCTYPE and entities', () {
    String withDoctype(String doctype, String reference) {
      final xml = gpif(
        masterBars: _bars(1),
        tracks: [
          FxTrack('Lead', [
            FxBar.of([_q(const FxNote.pitch(60))]),
          ]),
        ],
      );
      return xml
          .replaceFirst('<GPIF>', '$doctype<GPIF>')
          .replaceFirst('<Name>Lead</Name>', '<Name>Lead$reference</Name>');
    }

    test('an external entity is left as the text it is: no file is read', () {
      // package:xml resolves only the five built-in entities and numeric
      // references; a DOCTYPE entity, external or not, stays literal text (and
      // there is no way for it to open a file or a URL). Pinned here so a
      // package upgrade that changes this fails the test.
      final xml = withDoctype(
        '<!DOCTYPE GPIF [<!ENTITY xxe SYSTEM "file:///etc/passwd">]>',
        '&xxe;',
      );
      final imported = _import(xml);
      expect(imported.project.sections.single.lanes.single.label, 'Lead&xxe;');
    });

    test('an entity expansion bomb is not expanded', () {
      const lol =
          '<!ENTITY a "aaaaaaaaaa">'
          '<!ENTITY b "&a;&a;&a;&a;&a;&a;&a;&a;&a;&a;">'
          '<!ENTITY c "&b;&b;&b;&b;&b;&b;&b;&b;&b;&b;">'
          '<!ENTITY d "&c;&c;&c;&c;&c;&c;&c;&c;&c;&c;">';
      final xml = withDoctype('<!DOCTYPE GPIF [$lol]>', '&d;&d;');
      final imported = _import(xml);
      expect(
        imported.project.sections.single.lanes.single.label,
        'Lead&d;&d;',
        reason: 'the entity is not expanded',
      );
    });
  });

  test('every note of the file is accounted for', () {
    final xml = gpif(
      masterBars: _bars(2),
      tracks: [
        FxTrack(
          'Lead',
          [
            FxBar([
              [
                _q(_tab(0, 3)),
                FxBeat([const FxNote(midi: 33, tieDestination: false)]),
                _q(_tab(5, 0)),
                FxBeat([_tab(5, 1)], grace: true),
              ],
              [_q(_tab(0, 3))], // same pitch, same step: merged
            ]),
            FxBar.of([_q(_tab(1, 0).tied()), _q(FxNote.tab(0, 99, midi: 5))]),
          ],
          tuning: _std,
          program: 25,
        ),
        FxTrack('Kit', [
          FxBar.of([
            _q(const FxNote(midi: 36)),
            _q(const FxNote(midi: 49)),
            _q(const FxNote(midi: 59)), // ride: no lane
          ]),
        ], drumKit: true),
      ],
    );
    final report = _import(xml).report;
    final inProject =
        report.notes.notesImported +
        report.notes.drumHitsImported +
        report.tiesMerged;
    expect(report.notesKept, inProject);
    expect(
      report.notesTotal,
      report.notesKept +
          report.graceNotesDropped +
          report.notes.repeatedNotesMerged +
          report.notes.outOfRangeNotesDropped +
          report.notes.drumNotesDropped +
          report.notesBeyondBar +
          report.notesWithoutPitch +
          report.unmappedPercussionHits +
          report.notes.notesPastLimitDropped,
    );
  });

  group('the note cap', () {
    String fourNotes() => gpif(
      masterBars: _bars(1),
      tracks: [
        FxTrack('Lead', [
          FxBar.of([
            _q(FxNote.pitch(60)),
            _q(FxNote.pitch(62)),
            _q(FxNote.pitch(64)),
            _q(FxNote.pitch(65)),
          ]),
        ]),
      ],
    );

    test('a score over the cap is refused, one at the cap is read', () {
      expect(
        () => importGuitarProFile(gpZip(fourNotes()), maxNotes: 3),
        throwsA(
          isA<GuitarProImportException>().having(
            (e) => e.message,
            'message',
            contains('too many notes'),
          ),
        ),
      );
      expect(
        importGuitarProFile(gpZip(fourNotes()), maxNotes: 4).report.notesTotal,
        4,
      );
    });

    test('the default cap is far above any real score', () {
      expect(guitarProMaxRawNotes, 1000000);
      expect(_import(fourNotes()).report.notesTotal, 4);
    });
  });

  test('the closing line of losses names chord diagrams', () {
    final xml = gpif(
      masterBars: _bars(1),
      tracks: [
        FxTrack('Lead', [
          FxBar.of([_q(FxNote.pitch(60))]),
        ]),
      ],
    );
    expect(_import(xml).report.losses.last, contains('chord diagrams'));
  });
}
