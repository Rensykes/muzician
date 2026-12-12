import 'package:flutter_test/flutter_test.dart';

import 'package:muzician/models/arrangement_content.dart';
import 'package:muzician/models/fretboard.dart';
import 'package:muzician/models/songwriter.dart';
import 'package:muzician/schema/rules/songwriter_melody_instrument_rules.dart';
import 'package:muzician/schema/rules/songwriter_play_along_notes_rules.dart';
import 'package:muzician/schema/rules/songwriter_playback_rules.dart';

const _m = 16; // 4/4 at four ticks per quarter: one bar is 16 ticks.

NotePatternNote _note(String id, int midi, [int start = 0, int duration = 4]) =>
    NotePatternNote(
      id: id,
      midiNote: midi,
      startTick: start,
      durationTicks: duration,
    );

NotePattern _melodyPattern(
  String id,
  List<NotePatternNote> notes, {
  int? lengthTicks,
}) => NotePattern(
  id: id,
  name: id,
  lengthTicks: lengthTicks ?? 4 * _m,
  notes: notes,
  pitchRangeStart: 0,
  pitchRangeEnd: 127,
  snapTicks: 1,
  highlightedNotes: const [],
);

SongwriterProjectSnapshot _project({
  required List<SongSection> sections,
  List<NotePattern> melodyPatterns = const [],
  List<DrumPattern> drumPatterns = const [],
}) => SongwriterProjectSnapshot(
  config: const SongwriterConfig(tempo: 120, beatsPerBar: 4, beatUnit: 4),
  sections: sections,
  melodyPatterns: melodyPatterns,
  drumPatterns: drumPatterns,
);

SongSection _section(
  String id,
  int lengthBars,
  List<SongLane> lanes, {
  int repeat = 1,
}) => SongSection(
  id: id,
  lengthBars: lengthBars,
  order: 0,
  repeat: repeat,
  lanes: lanes,
);

SongLane _melodyLane(
  String id,
  String patternId, {
  int startBar = 0,
  int spanBars = 1,
  int repeat = 1,
  bool muted = false,
}) => SongLane(
  id: id,
  kind: SongLaneKind.melody,
  order: 0,
  repeat: repeat,
  muted: muted,
  blocks: [
    SongBlock(
      id: '$id-b',
      startBar: startBar,
      spanBars: spanBars,
      patternId: patternId,
    ),
  ],
);

/// The melody multiset [flattenPlaybackEvents] sounds for [project], as
/// `(startTick, midiNote, endTick, noteId)` tuples.
List<(int, int, int, String)> _flattenedMelody(
  SongwriterProjectSnapshot project,
) {
  final out = <(int, int, int, String)>[];
  for (final event in flattenPlaybackEvents(project, const [])) {
    for (final group in event.sequencedNoteGroups) {
      for (final note in group.notes) {
        out.add((
          event.tick,
          note.midiNote,
          event.tick + note.durationTicks,
          note.id,
        ));
      }
    }
  }
  out.sort((a, b) {
    var c = a.$1.compareTo(b.$1);
    if (c != 0) return c;
    c = a.$2.compareTo(b.$2);
    if (c != 0) return c;
    c = a.$3.compareTo(b.$3);
    if (c != 0) return c;
    return a.$4.compareTo(b.$4);
  });
  return out;
}

List<(int, int, int, String)> _timelineMelody(
  SongwriterProjectSnapshot project, {
  int laneIndex = 0,
}) {
  final out =
      [
        for (final note in playAlongMelodyNotes(project, laneIndex: laneIndex))
          (note.startTick, note.midiNote, note.endTick, note.noteId),
      ]..sort((a, b) {
        var c = a.$1.compareTo(b.$1);
        if (c != 0) return c;
        c = a.$2.compareTo(b.$2);
        if (c != 0) return c;
        c = a.$3.compareTo(b.$3);
        if (c != 0) return c;
        return a.$4.compareTo(b.$4);
      });
  return out;
}

/// The drum multiset [flattenPlaybackEvents] sounds for [project], as
/// sorted `(tick, laneId)` tuples.
List<(int, DrumLaneId)> _flattenedDrums(SongwriterProjectSnapshot project) {
  final out = <(int, DrumLaneId)>[];
  for (final event in flattenPlaybackEvents(project, const [])) {
    for (final lane in event.drumLanes) {
      out.add((event.tick, lane));
    }
  }
  out.sort((a, b) {
    final c = a.$1.compareTo(b.$1);
    return c != 0 ? c : a.$2.index.compareTo(b.$2.index);
  });
  return out;
}

List<(int, DrumLaneId)> _timelineDrums(SongwriterProjectSnapshot project) {
  final out =
      [for (final hit in playAlongDrumHits(project)) (hit.tick, hit.laneId)]
        ..sort((a, b) {
          final c = a.$1.compareTo(b.$1);
          return c != 0 ? c : a.$2.index.compareTo(b.$2.index);
        });
  return out;
}

FretboardState _state({int numFrets = 24, int capo = 0}) => FretboardState(
  currentTuning: TuningName.standard,
  numFrets: numFrets,
  capo: capo,
  highlightedNotes: const [],
  selectedNotes: const [],
  selectedCells: const [],
  viewMode: FretboardViewMode.exact,
  inputMode: FretboardInputMode.free,
);

List<(String, int, int, int)> _fitted(List<FittedFretboardNote> notes) => [
  for (final n in notes)
    (n.noteId, n.displayedMidiNote, n.position.stringIndex, n.position.fret),
];

void main() {
  group('playAlongMelodyNotes equivalence with flattenPlaybackEvents', () {
    test('note crossing a barline sounds with its full duration', () {
      final project = _project(
        sections: [
          _section('s', 2, [_melodyLane('m', 'p', spanBars: 2)]),
        ],
        melodyPatterns: [
          _melodyPattern('p', [_note('a', 60, 14, 4), _note('b', 64, 20, 4)]),
        ],
      );

      expect(_timelineMelody(project), _flattenedMelody(project));
      expect(_timelineMelody(project), [(14, 60, 18, 'a'), (20, 64, 24, 'b')]);
    });

    test('a block longer than the pattern does not loop the pattern', () {
      final project = _project(
        sections: [
          _section('s', 4, [_melodyLane('m', 'p', spanBars: 4)]),
        ],
        melodyPatterns: [
          _melodyPattern('p', [_note('a', 60, 0, 4)]),
        ],
      );

      expect(_timelineMelody(project), _flattenedMelody(project));
      expect(_timelineMelody(project), [(0, 60, 4, 'a')]);
    });

    test('legacy silent tail: notes past the last-note bar never sound', () {
      // Stored length is three bars, the last sounding note is in bar 1,
      // and a stray note sits past bar 32's worth of the effective window:
      // the one-pass window (melodyBarCount, capped at 32 bars) drops it.
      final project = _project(
        sections: [
          _section('s', 34, [_melodyLane('m', 'p', spanBars: 34)]),
        ],
        melodyPatterns: [
          _melodyPattern('p', [
            _note('a', 60, 0, 4),
            _note('far', 72, 32 * _m + 4, 4),
          ], lengthTicks: 40 * _m),
        ],
      );

      expect(_timelineMelody(project), _flattenedMelody(project));
      expect(_timelineMelody(project), [(0, 60, 4, 'a')]);
    });

    test('lane repeat restarts the pattern per tile', () {
      final project = _project(
        sections: [
          _section('s', 4, [_melodyLane('m', 'p', spanBars: 2, repeat: 2)]),
        ],
        melodyPatterns: [
          _melodyPattern('p', [_note('a', 60, 0, 4)]),
        ],
      );

      expect(_timelineMelody(project), _flattenedMelody(project));
      expect(_timelineMelody(project), [
        (0, 60, 4, 'a'),
        (2 * _m, 60, 2 * _m + 4, 'a'),
      ]);
    });

    test('section repeat produces a new occurrence per pass', () {
      final project = _project(
        sections: [
          _section('s', 2, [_melodyLane('m', 'p', spanBars: 2)], repeat: 2),
        ],
        melodyPatterns: [
          _melodyPattern('p', [_note('a', 60, 0, 4)]),
        ],
      );

      expect(_timelineMelody(project), _flattenedMelody(project));
      final notes = playAlongMelodyNotes(project);
      expect(notes.map((n) => (n.startTick, n.repeatIndex, n.sectionId)), [
        (0, 0, 's'),
        (2 * _m, 1, 's'),
      ]);
      expect(notes.every((n) => n.patternId == 'p'), isTrue);
    });

    test('a block past the section end is clipped, not extended', () {
      final project = _project(
        sections: [
          _section('s', 2, [_melodyLane('m', 'p', startBar: 1, spanBars: 4)]),
        ],
        melodyPatterns: [
          _melodyPattern('p', [
            _note('held', 60, 8, 16), // crosses the section end (tick 32)
            _note('late', 64, 16, 4), // starts at tick 32: outside
          ]),
        ],
      );

      expect(_timelineMelody(project), _flattenedMelody(project));
      expect(_timelineMelody(project), [(24, 60, 32, 'held')]);
    });

    test('missing pattern, zero length and negative starts give nothing', () {
      final missing = _project(
        sections: [
          _section('s', 1, [_melodyLane('m', 'nope')]),
        ],
      );
      expect(playAlongMelodyNotes(missing), isEmpty);

      final zeroLength = _project(
        sections: [
          _section('s', 1, [_melodyLane('m', 'p')]),
        ],
        melodyPatterns: [
          _melodyPattern('p', [_note('a', 60)], lengthTicks: 0),
        ],
      );
      expect(playAlongMelodyNotes(zeroLength), isEmpty);

      final negativeStart = _project(
        sections: [
          _section('s', 1, [_melodyLane('m', 'p')]),
        ],
        melodyPatterns: [
          _melodyPattern('p', [_note('a', 60, -4, 4), _note('b', 62, 0, 4)]),
        ],
      );
      expect(playAlongMelodyNotes(negativeStart).map((n) => n.noteId), ['b']);
      expect(_timelineMelody(negativeStart), _flattenedMelody(negativeStart));
    });

    test('a zero-duration note counts as one tick, like playback', () {
      final project = _project(
        sections: [
          _section('s', 1, [_melodyLane('m', 'p')]),
        ],
        melodyPatterns: [
          _melodyPattern('p', [_note('a', 60, 0, 0)]),
        ],
      );

      expect(_timelineMelody(project), _flattenedMelody(project));
      expect(_timelineMelody(project), [(0, 60, 1, 'a')]);
    });

    test('output is sorted by (startTick, noteId)', () {
      final project = _project(
        sections: [
          _section('s', 1, [_melodyLane('m', 'p')]),
        ],
        melodyPatterns: [
          _melodyPattern('p', [
            _note('b', 64, 4, 4),
            _note('a', 60, 4, 4),
            _note('c', 67, 0, 4),
          ]),
        ],
      );

      expect(playAlongMelodyNotes(project).map((n) => n.noteId), [
        'c',
        'a',
        'b',
      ]);
    });

    test('laneIndex picks among melody lanes, with first-lane fallback', () {
      SongLane lane(String id, String pattern) => SongLane(
        id: id,
        kind: SongLaneKind.melody,
        order: 0,
        blocks: [
          SongBlock(id: '$id-b', startBar: 0, spanBars: 1, patternId: pattern),
        ],
      );
      final project = _project(
        sections: [
          _section('s', 1, [lane('first', 'p1'), lane('second', 'p2')]),
        ],
        melodyPatterns: [
          _melodyPattern('p1', [_note('a', 60)]),
          _melodyPattern('p2', [_note('b', 72)]),
        ],
      );

      expect(playAlongMelodyNotes(project, laneIndex: 1).single.noteId, 'b');
      expect(playAlongMelodyNotes(project, laneIndex: 9).single.noteId, 'a');
    });

    test('a section without a melody lane contributes nothing', () {
      final project = _project(
        sections: [
          _section('bare', 1, const []),
          _section('s', 1, [_melodyLane('m', 'p')]),
        ],
        melodyPatterns: [
          _melodyPattern('p', [_note('a', 60)]),
        ],
      );

      final notes = playAlongMelodyNotes(project);
      expect(notes.single.startTick, _m);
      expect(notes.single.sectionId, 's');
    });

    test(
      'the timeline ignores lane mute (the panel plays the missing lane)',
      () {
        final project = _project(
          sections: [
            _section('s', 1, [_melodyLane('m', 'p', muted: true)]),
          ],
          melodyPatterns: [
            _melodyPattern('p', [_note('a', 60)]),
          ],
        );

        expect(playAlongMelodyNotes(project).single.noteId, 'a');
      },
    );
  });

  group('playAlongDrumHits equivalence with flattenPlaybackEvents', () {
    DrumPattern drumPattern() => const DrumPattern(
      id: 'beat',
      name: 'beat',
      lengthTicks: _m,
      lanes: [
        DrumLaneSequence(laneId: DrumLaneId.snare, activeTicks: [4]),
        DrumLaneSequence(laneId: DrumLaneId.kick, activeTicks: [0, 8]),
      ],
    );

    SongLane drumLane({int repeat = 1}) => SongLane(
      id: 'd',
      kind: SongLaneKind.drum,
      order: 0,
      repeat: repeat,
      blocks: const [
        SongBlock(id: 'db', startBar: 0, spanBars: 2, patternId: 'beat'),
      ],
    );

    test('a pattern shorter than the block tiles across the block', () {
      final project = _project(
        sections: [
          _section('s', 2, [drumLane()]),
        ],
        drumPatterns: [drumPattern()],
      );

      expect(_timelineDrums(project), _flattenedDrums(project));
      expect(_timelineDrums(project), [
        (0, DrumLaneId.kick),
        (4, DrumLaneId.snare),
        (8, DrumLaneId.kick),
        (16, DrumLaneId.kick),
        (20, DrumLaneId.snare),
        (24, DrumLaneId.kick),
      ]);
    });

    test('hits carry patternId and sort by (tick, laneId)', () {
      final project = _project(
        sections: [
          _section('s', 2, [drumLane()]),
        ],
        drumPatterns: [drumPattern()],
      );

      final hits = playAlongDrumHits(project);
      expect(hits.every((h) => h.patternId == 'beat'), isTrue);
      expect(
        hits.every((h) => h.sectionId == 's' && h.repeatIndex == 0),
        isTrue,
      );
    });

    test('section repeat tiles a fresh pass with its repeatIndex', () {
      final project = _project(
        sections: [
          _section('s', 2, [drumLane()], repeat: 2),
        ],
        drumPatterns: [drumPattern()],
      );

      expect(_timelineDrums(project), _flattenedDrums(project));
      final secondPass = playAlongDrumHits(project)
          .where((h) => h.repeatIndex == 1)
          .toList();
      expect(secondPass.first.tick, 2 * _m);
      expect(secondPass.length, _timelineDrums(project).length ~/ 2);
    });

    test('missing pattern and zero length give no hits, no crash', () {
      final missing = _project(
        sections: [
          _section('s', 2, [drumLane()]),
        ],
      );
      expect(playAlongDrumHits(missing), isEmpty);

      final zero = _project(
        sections: [
          _section('s', 2, [drumLane()]),
        ],
        drumPatterns: const [
          DrumPattern(id: 'beat', name: 'beat', lengthTicks: 0, lanes: []),
        ],
      );
      expect(playAlongDrumHits(zero), isEmpty);
    });
  });

  group('fitFretboardPositions', () {
    test('a valid saved position wins over the computed one', () {
      // MIDI 64 computed alone is the open high-E string; the saved
      // B-string position (59 + 5) is valid and must be kept as-is.
      final fitted = fitFretboardPositions(
        pattern: _melodyPattern('p', [_note('a', 64)]),
        savedPositions: const {
          'a': FretboardNotePosition(stringIndex: 1, fret: 5),
        },
        state: _state(),
      );

      expect(_fitted(fitted), [('a', 64, 1, 5)]);
      expect(fitted.single.octaveShift, 0);
    });

    test('a saved position invalid under the current capo is recomputed', () {
      final fitted = fitFretboardPositions(
        pattern: _melodyPattern('p', [_note('a', 64)]),
        savedPositions: const {
          'a': FretboardNotePosition(stringIndex: 0, fret: 0),
        },
        state: _state(capo: 2),
      );

      final note = fitted.single;
      expect(note.octaveShift, 0);
      expect(note.displayedMidiNote, 64);
      expect(
        isValidFretboardNotePosition(
          midiNote: note.displayedMidiNote,
          position: note.position,
          state: _state(capo: 2),
        ),
        isTrue,
      );
      expect(note.position.fret, greaterThanOrEqualTo(2));
    });

    test('an in-range note keeps its true pitch at a valid position', () {
      final fitted = fitFretboardPositions(
        pattern: _melodyPattern('p', [_note('a', 60)]),
        savedPositions: const {},
        state: _state(),
      );

      final note = fitted.single;
      expect(note.midiNote, 60);
      expect(note.displayedMidiNote, 60);
      expect(note.octaveShift, 0);
      expect(
        isValidFretboardNotePosition(
          midiNote: 60,
          position: note.position,
          state: _state(),
        ),
        isTrue,
      );
    });

    test('simultaneous notes get distinct strings', () {
      final fitted = fitFretboardPositions(
        pattern: _melodyPattern('p', [
          _note('a', 60),
          _note('b', 64),
          _note('c', 67),
        ]),
        savedPositions: const {},
        state: _state(),
      );

      expect(fitted.map((n) => n.position.stringIndex).toSet().length, 3);
      expect(fitted.every((n) => n.octaveShift == 0), isTrue);
    });

    test(
      'the line anchors on the previous note instead of jumping strings',
      () {
        // The first note is saved high on the A string (45 + 15 = 60); the
        // next note must stay on that string (fret 17) rather than taking
        // the first enumerated candidate on the B string.
        final fitted = fitFretboardPositions(
          pattern: _melodyPattern('p', [_note('a', 60, 0), _note('b', 62, 16)]),
          savedPositions: const {
            'a': FretboardNotePosition(stringIndex: 4, fret: 15),
          },
          state: _state(),
        );

        expect(_fitted(fitted), [('a', 60, 4, 15), ('b', 62, 4, 17)]);
      },
    );

    test('below the lowest string folds up one octave', () {
      final fitted = fitFretboardPositions(
        pattern: _melodyPattern('p', [_note('a', 36)]),
        savedPositions: const {},
        state: _state(),
      );

      final note = fitted.single;
      expect(note.octaveShift, 12);
      expect(note.displayedMidiNote, 48);
      expect(
        isValidFretboardNotePosition(
          midiNote: note.displayedMidiNote,
          position: note.position,
          state: _state(),
        ),
        isTrue,
      );
    });

    test('above the last fret folds down one octave', () {
      final fitted = fitFretboardPositions(
        pattern: _melodyPattern('p', [_note('a', 96)]),
        savedPositions: const {},
        state: _state(),
      );

      final note = fitted.single;
      expect(note.octaveShift, -12);
      expect(note.displayedMidiNote, 84);
    });

    test('an extreme note folds by several octaves and is never dropped', () {
      final fitted = fitFretboardPositions(
        pattern: _melodyPattern('p', [_note('a', 12), _note('b', 127, 16)]),
        savedPositions: const {},
        state: _state(),
      );

      expect(fitted.map((n) => n.noteId), ['a', 'b']);
      for (final note in fitted) {
        expect(note.octaveShift % 12, 0);
        expect(note.octaveShift, isNot(0));
        expect(
          isValidFretboardNotePosition(
            midiNote: note.displayedMidiNote,
            position: note.position,
            state: _state(),
          ),
          isTrue,
        );
      }
    });

    test('a short fretboard forces a fold for ordinary notes', () {
      final fitted = fitFretboardPositions(
        pattern: _melodyPattern('p', [_note('a', 67)]),
        savedPositions: const {},
        state: _state(numFrets: 2),
      );

      final note = fitted.single;
      expect(note.octaveShift, -12);
      expect(note.displayedMidiNote, 55);
      expect(note.position.fret, lessThanOrEqualTo(2));
    });

    test('more simultaneous notes than strings still yields every note', () {
      final fitted = fitFretboardPositions(
        pattern: _melodyPattern('p', [
          for (var i = 0; i < 8; i++) _note('n$i', 55 + i),
        ]),
        savedPositions: const {},
        state: _state(),
      );

      expect(fitted.length, 8);
      expect(fitted.map((n) => n.noteId).toSet().length, 8);
    });

    test('deterministic: two calls agree and output follows (start, id)', () {
      final pattern = _melodyPattern('p', [
        _note('b', 64, 4),
        _note('a', 60, 4),
        _note('c', 48, 0),
      ]);

      final first = fitFretboardPositions(
        pattern: pattern,
        savedPositions: const {},
        state: _state(),
      );
      final second = fitFretboardPositions(
        pattern: pattern,
        savedPositions: const {},
        state: _state(),
      );

      expect(first.map((n) => n.noteId), ['c', 'a', 'b']);
      expect(_fitted(second), _fitted(first));
    });
  });

  group('fretboard window mapping', () {
    test('capo 0: fret 1 is the first column right of the nut', () {
      final window = playAlongFretboardWindow(
        capo: 0,
        numFrets: 24,
        frettedFrets: const [1],
      );

      expect(window.start, 1);
      expect(playAlongFretboardColumn(fret: 1, windowStart: window.start), 0);
      expect(playAlongFretboardColumn(fret: 5, windowStart: window.start), 4);
    });

    test('capo 3: fret 4 is the first column right of the capo', () {
      final window = playAlongFretboardWindow(
        capo: 3,
        numFrets: 24,
        frettedFrets: const [4],
      );

      expect(window.start, 4);
      expect(playAlongFretboardColumn(fret: 4, windowStart: window.start), 0);
    });

    test('a still-valid window is kept while notes stay inside it', () {
      final window = playAlongFretboardWindow(
        capo: 0,
        numFrets: 24,
        frettedFrets: const [15],
        previous: (start: 10, end: 20),
      );

      expect(window, (start: 10, end: 20));
    });

    test('a window starting at the capo is recomputed, never kept', () {
      final window = playAlongFretboardWindow(
        capo: 0,
        numFrets: 24,
        frettedFrets: const [1],
        previous: (start: 0, end: 10),
      );

      expect(window.start, greaterThan(0));
      expect(playAlongFretboardColumn(fret: 1, windowStart: window.start), 0);
    });

    test('a capo raised past the old window start re-forms the window', () {
      final window = playAlongFretboardWindow(
        capo: 2,
        numFrets: 24,
        frettedFrets: const [5],
        previous: (start: 1, end: 8),
      );

      expect(window.start, greaterThanOrEqualTo(3));
      expect(window.start, lessThanOrEqualTo(5));
    });
  });
}
