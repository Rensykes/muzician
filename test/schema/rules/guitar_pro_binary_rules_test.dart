import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:muzician/models/fretboard.dart';
import 'package:muzician/models/songwriter.dart';
import 'package:muzician/schema/rules/guitar_pro_binary_rules.dart';
import 'package:muzician/schema/rules/guitar_pro_import_rules.dart';

import '../../support/guitar_pro_binary_fixtures.dart';

/// Every version the reader accepts.
const _versions = ['3.00', '4.00', '4.06', '5.00', '5.10'];

/// Standard tuning, highest string first, as the binary files list it.
const _guitar = BinTrack('Lead');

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

GuitarProImport _import(Uint8List bytes) =>
    importGuitarProFile(bytes, name: 'Fixture');

BinNote _n(int string, int fret) => BinNote(string, fret);
BinBeat _q(BinNote n) => BinBeat([n]);
BinBeat _e(BinNote n) => BinBeat([n], duration: 1);

Matcher _refusedWith(String text) => throwsA(
  isA<GuitarProImportException>().having(
    (e) => e.message,
    'message',
    contains(text),
  ),
);

void main() {
  for (final version in _versions) {
    group('Guitar Pro $version', () {
      // One bar of 4/4: G2 on the low E string, open high E, C4, a dotted
      // eighth and a sixteenth; then a bar with a rest in it.
      final bytes = guitarProBinary(
        version: version,
        tempo: 100,
        songKey: -1,
        tracks: const [_guitar],
        bars: [
          BinBar.of([
            _q(_n(6, 3)),
            _e(_n(1, 0)),
            _e(_n(2, 1)),
            const BinBeat([BinNote(3, 2)], duration: 1, dotted: true),
            const BinBeat([BinNote(4, 0)], duration: 2),
          ], marker: 'Verse'),
          BinBar.of([
            _q(_n(5, 0)),
            const BinBeat.rest(duration: -1),
            _q(_n(5, 2)),
          ]),
        ],
      );

      test('config, lane and notes on the grid', () {
        final imported = _import(bytes);
        final project = imported.project;
        expect(project.config.tempo, 100);
        expect(project.config.beatsPerBar, 4);
        expect(project.config.keyRoot, 5); // F major: one flat
        expect(project.sections.single.label, 'Verse');
        expect(project.sections.single.lengthBars, 2);
        final lane = project.sections.single.lanes.single;
        expect(lane.label, 'Lead');
        expect(lane.melodySound, MelodyLaneSound.cleanGuitar);
        expect(
          [
            for (final n in _notes(imported, 'Lead'))
              (n.tick, n.midi, n.length),
          ],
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
        final imported = _import(bytes);
        expect(
          [
            for (final n in _notes(imported, 'Lead'))
              (n.position?.$1, n.position?.$2),
          ],
          [(5, 3), (0, 0), (1, 1), (2, 2), (3, 0), (4, 0), (4, 2)],
        );
        expect(imported.fretboardTuning, TuningName.standard);
        expect(imported.report.fretboardTunings, [
          ('Lead', TuningName.standard),
        ]);
        expect(imported.report.notes.fretboardNotesImported, 7);
        expect(imported.report.headline, contains('7 keep their string'));
      });

      test('every proper prefix of the file is refused', () {
        for (var length = 0; length < bytes.length; length++) {
          expect(
            () => _import(truncated(bytes, length)),
            throwsA(isA<GuitarProImportException>()),
            reason: 'prefix of $length bytes',
          );
        }
      });

      test('what the Writer skips does not shift what follows', () {
        final skipped = _import(
          guitarProBinary(
            version: version,
            tracks: const [_guitar],
            bars: [
              BinBar.of([
                const BinBeat([BinNote(1, 5)], chord: true, duration: 1),
                const BinBeat([BinNote(2, 5)], text: 'hello', duration: 1),
                const BinBeat([BinNote(3, 5)], stroke: true, duration: 1),
                const BinBeat([BinNote(4, 5, bend: true)], duration: 1),
                const BinBeat([BinNote(5, 5, grace: true)], duration: 1),
              ]),
            ],
          ),
        );
        final notes = _notes(skipped, 'Lead');
        expect(
          [for (final n in notes) n.position],
          [(0, 5), (1, 5), (2, 5), (3, 5), (4, 5)],
        );
        expect([for (final n in notes) n.tick], [0, 2, 4, 6, 8]);
        expect(skipped.report.graceNotesDropped, 1);
        expect(skipped.report.notesTotal, 6);
        expect(skipped.report.notesKept, 5);
      });

      test('a tied note joins the one before it', () {
        final imported = _import(
          guitarProBinary(
            version: version,
            tracks: const [_guitar],
            bars: [
              BinBar.of([
                _q(_n(2, 3)),
                const BinBeat([BinNote(2, 0, type: 2)]),
                _q(_n(1, 1)),
              ]),
            ],
          ),
        );
        expect(
          [
            for (final n in _notes(imported, 'Lead'))
              (n.tick, n.midi, n.length),
          ],
          [(0, 62, 8), (8, 65, 4)],
        );
        expect(imported.report.tiesMerged, 1);
      });

      test('a triplet is counted as moved to the grid', () {
        final imported = _import(
          guitarProBinary(
            version: version,
            tracks: const [_guitar],
            bars: [
              BinBar.of([
                const BinBeat([BinNote(1, 0)], duration: 1, tuplet: 3),
                const BinBeat([BinNote(1, 1)], duration: 1, tuplet: 3),
                const BinBeat([BinNote(1, 2)], duration: 1, tuplet: 3),
                _q(_n(1, 3)),
              ]),
            ],
          ),
        );
        expect(imported.report.notesQuantized, greaterThan(0));
        expect(_notes(imported, 'Lead'), hasLength(4));
      });

      test('a tempo change on a beat is averaged, and the start is said', () {
        final imported = _import(
          guitarProBinary(
            version: version,
            tempo: 100,
            tracks: const [_guitar],
            bars: [
              BinBar.of([
                _q(_n(1, 0)),
                const BinBeat([BinNote(1, 1)], tempo: 140),
                _q(_n(1, 2)),
                _q(_n(1, 3)),
              ]),
            ],
          ),
        );
        expect(imported.report.tempoChanges, 1);
        expect(imported.report.tempoStartBpm, 100);
        expect(imported.report.tempoMinBpm, 100);
        expect(imported.report.tempoMaxBpm, 140);
        expect(imported.project.config.tempo, inInclusiveRange(100, 140));
      });

      test('a capo adds to the fret', () {
        final imported = _import(
          guitarProBinary(
            version: version,
            tracks: const [BinTrack('Lead', capo: 2)],
            bars: [
              BinBar.of([_q(_n(1, 0))]),
            ],
          ),
        );
        final note = _notes(imported, 'Lead').single;
        expect(note.midi, 66);
        expect(note.position, (0, 2));
      });

      test('a drum track becomes the drum lane', () {
        final imported = _import(
          guitarProBinary(
            version: version,
            tracks: const [
              _guitar,
              BinTrack(
                'Kit',
                drums: true,
                tuning: [0, 0, 0, 0, 0, 0],
                channel: 10,
              ),
            ],
            bars: [
              BinBar([
                [
                  [_q(_n(1, 0))],
                ],
                [
                  [
                    const BinBeat([BinNote(1, 36)]),
                    const BinBeat([BinNote(1, 38)]),
                  ],
                ],
              ]),
            ],
          ),
        );
        expect(_drumHits(imported), ['0:kick', '4:snare']);
        expect(_notes(imported, 'Lead'), hasLength(1));
      });

      test('a 3/4 bar and a second marker', () {
        final imported = _import(
          guitarProBinary(
            version: version,
            tracks: const [_guitar],
            bars: [
              BinBar.of(
                [_q(_n(1, 0)), _q(_n(1, 1)), _q(_n(1, 2))],
                numerator: 3,
                denominator: 4,
              ),
              BinBar.of([_q(_n(1, 3))], marker: 'Chorus'),
            ],
          ),
        );
        expect(imported.project.config.beatsPerBar, 3);
        expect(imported.report.barsInOtherMeter, 0);
        expect(
          [for (final s in imported.project.sections) s.label],
          ['Part 1', 'Chorus'],
        );
      });

      test('a repeat becomes the section repeat count', () {
        // A file stores the repeats after the first play in versions 3 and 4
        // (1 = twice) and the total plays in version 5 (2 = twice).
        final twice = version.startsWith('5') ? 2 : 1;
        final thrice = version.startsWith('5') ? 3 : 2;
        BinBar bar(int i, {bool open = false, int? close}) =>
            BinBar.of([_q(_n(1, i))], repeatOpen: open, repeatClose: close);
        final bytes = guitarProBinary(
          version: version,
          tracks: const [_guitar],
          bars: [
            bar(0),
            bar(1, open: true),
            bar(2, close: twice),
            bar(3, open: true),
            bar(4, close: thrice),
          ],
        );
        final imported = _import(bytes);
        expect(
          [for (final s in imported.project.sections) s.repeat],
          [1, 2, 3],
        );
        expect(imported.report.notes.repeatsKept, 2);
        expect(imported.report.notes.repeatPlays, [
          ('Part 2', 2),
          ('Part 3', 3),
        ]);
        expect(
          imported.report.carried,
          anyElement(
            contains('“Part 2” plays 2 times, “Part 3” plays 3 times'),
          ),
        );
      });

      test('bars of an alternate ending are counted', () {
        final imported = _import(
          guitarProBinary(
            version: version,
            tracks: const [_guitar],
            bars: [
              BinBar.of([_q(_n(1, 0))], repeatOpen: true),
              BinBar.of([_q(_n(1, 1))], alternate: true, repeatClose: 2),
              BinBar.of([_q(_n(1, 2))], alternate: true),
            ],
          ),
        );
        expect(imported.report.alternateEndingBars, 2);
        expect(
          imported.report.losses,
          anyElement(contains('alternate ending')),
        );
      });
    });
  }

  group('what only some versions have', () {
    test('two voices of Guitar Pro 5 are merged on one lane', () {
      final imported = _import(
        guitarProBinary(
          version: '5.10',
          tracks: const [_guitar],
          bars: [
            BinBar([
              [
                [_q(_n(1, 0)), _q(_n(1, 1))],
                [
                  const BinBeat([BinNote(6, 0)], duration: -2),
                ],
              ],
            ]),
          ],
        ),
      );
      final notes = _notes(imported, 'Lead');
      expect(
        [for (final n in notes) (n.tick, n.midi)],
        [(0, 40), (0, 64), (4, 65)],
      );
    });

    test('a key change of a bar is counted, the first key kept', () {
      final imported = _import(
        guitarProBinary(
          version: '4.06',
          tracks: const [_guitar],
          songKey: 2,
          bars: [
            BinBar.of([_q(_n(1, 0))]),
            BinBar.of([_q(_n(1, 1))], keySharps: -3, keyMinor: true),
          ],
        ),
      );
      expect(imported.project.config.keyRoot, 2); // D major
      expect(imported.report.keyChangesDropped, 1);
    });

    test('the sound comes from the channel table', () {
      final imported = _import(
        guitarProBinary(
          version: '5.00',
          tracks: const [BinTrack('Keys', program: 0, channel: 3)],
          bars: [
            BinBar.of([_q(_n(1, 0))]),
          ],
        ),
      );
      expect(
        imported.project.sections.single.lanes.single.melodySound,
        MelodyLaneSound.piano,
      );
    });
  });

  group('refused files', () {
    final good = guitarProBinary(
      version: '5.10',
      tracks: const [_guitar],
      bars: [
        BinBar.of([_q(_n(1, 0))]),
      ],
    );

    Uint8List withVersion(String text) {
      final out = Uint8List.fromList(good);
      out[0] = text.length;
      for (var i = 0; i < 30; i++) {
        out[1 + i] = i < text.length ? text.codeUnitAt(i) : 0;
      }
      return out;
    }

    test('the reader recognises the header', () {
      expect(isGuitarProBinary(good), isTrue);
      expect(isGuitarProBinary(Uint8List(40)), isFalse);
      expect(isGuitarProBinary(Uint8List.fromList([1, 2, 3])), isFalse);
    });

    test('a version that is not read says which', () {
      expect(
        () => _import(withVersion('FICHIER GUITAR PRO v4.07')),
        _refusedWith('Guitar Pro 4.07'),
      );
      expect(
        () => _import(withVersion('FICHIER GUITAR PRO v2.20')),
        _refusedWith('Guitar Pro 2.20'),
      );
      expect(
        () => _import(withVersion('FICHIER GUITAR PRO v5.20')),
        _refusedWith('save it as .gp'),
      );
      expect(
        () => _import(withVersion('FICHIER GUITAR PRO v5')),
        _refusedWith('version line'),
      );
    });

    test('a file with no notes', () {
      expect(
        () => _import(
          guitarProBinary(
            version: '4.06',
            tracks: const [_guitar],
            bars: [
              BinBar.of([const BinBeat.rest()]),
            ],
          ),
        ),
        _refusedWith('contains no notes'),
      );
    });

    test('a note on a string the track does not have', () {
      expect(
        () => _import(
          guitarProBinary(
            version: '4.06',
            tracks: const [
              BinTrack('Bass', tuning: [43, 38, 33, 28]),
            ],
            bars: [
              BinBar.of([_q(_n(6, 0))]),
            ],
          ),
        ),
        _refusedWith('damaged'),
      );
    });

    test('absurd counts are refused, not allocated', () {
      final bytes = Uint8List.fromList(good);
      // The bar count sits right before the track count; find the
      // 1-bar / 1-track pair after the channel table and corrupt it.
      for (var i = 0; i + 8 <= bytes.length; i++) {
        final data = ByteData.sublistView(bytes);
        if (data.getInt32(i, Endian.little) == 1 &&
            data.getInt32(i + 4, Endian.little) == 1 &&
            i > 700) {
          data.setInt32(i, 0x7FFFFFFF, Endian.little);
          break;
        }
      }
      expect(() => _import(bytes), throwsA(isA<GuitarProImportException>()));
    });

    test(
      'random byte damage never escapes as another error, in any version',
      () {
        for (final version in _versions) {
          final base = guitarProBinary(
            version: version,
            tracks: const [
              _guitar,
              BinTrack('Bass', tuning: [43, 38, 33, 28]),
            ],
            bars: [
              for (var m = 0; m < 3; m++)
                BinBar([
                  [
                    [
                      const BinBeat([BinNote(1, 3)], chord: true, duration: 1),
                      const BinBeat(
                        [BinNote(2, 5, bend: true)],
                        duration: 1,
                        tempo: 130,
                      ),
                      const BinBeat([BinNote(3, 0, grace: true)], duration: 1),
                    ],
                  ],
                  [
                    [
                      const BinBeat([BinNote(4, 2)], text: 'x', stroke: true),
                    ],
                  ],
                ]),
            ],
          );
          for (var seed = 1; seed <= 40; seed++) {
            var state = seed * 7919 + version.length;
            final bytes = Uint8List.fromList(base);
            // Damage every 7th to 20th byte after the version line.
            final every = 7 + seed % 14;
            for (var i = 31; i < bytes.length; i++) {
              state = (state * 1103515245 + 12345) & 0x7FFFFFFF;
              if (state % every == 0) bytes[i] = (state >> 8) & 0xFF;
            }
            try {
              _import(bytes);
            } on GuitarProImportException {
              // refused: fine
            }
          }
        }
      },
    );

    test('a file over 32 MB is refused by the size cap before it is read', () {
      final big = Uint8List(32 * 1024 * 1024 + 1);
      big.setAll(0, good);
      expect(() => _import(big), _refusedWith('over 32 MB'));
    });

    test('a bar with more than 4096 beats in a voice is refused', () {
      Uint8List bar(int beats) => guitarProBinary(
        version: '3.00',
        tracks: const [_guitar],
        bars: [
          BinBar.of([
            const BinBeat([BinNote(1, 0)], duration: 4),
            for (var i = 1; i < beats; i++) const BinBeat.rest(duration: 4),
          ]),
        ],
      );
      expect(_import(bar(4096)).report.notesTotal, 1);
      expect(() => _import(bar(4097)), _refusedWith('damaged'));
    });

    test(
      'more notes than the cap are refused; the cap is a count, not bytes',
      () {
        Uint8List song(int notes) => guitarProBinary(
          version: '5.10',
          tracks: const [_guitar],
          bars: [
            BinBar.of([
              for (var i = 0; i < notes; i++)
                const BinBeat([BinNote(1, 0)], duration: 4),
            ]),
          ],
        );
        expect(
          () => importGuitarProFile(song(11), maxNotes: 10),
          _refusedWith('too many notes'),
        );
        expect(
          importGuitarProFile(song(10), maxNotes: 10).report.notesTotal,
          10,
        );
        expect(
          () => readGuitarProBinary(song(11), maxNotes: 10),
          _refusedWith('too many notes'),
        );
        // The default cap is 1,000,000: a thousand notes are nowhere near it.
        expect(_import(song(1000)).report.notesTotal, 1000);
      },
    );
  });
}
