import 'package:flutter_test/flutter_test.dart';
import 'package:muzician/models/fretboard.dart';
import 'package:muzician/models/guitar_sound.dart' show GuitarTone;
import 'package:muzician/models/harmony_lane_instrument.dart';
import 'package:muzician/models/save_system.dart';
import 'package:muzician/models/songwriter.dart';
import 'package:muzician/schema/rules/songwriter_playback_rules.dart';
import 'package:muzician/schema/rules/songwriter_rhythm_rules.dart';
import 'package:muzician/schema/rules/songwriter_rules.dart';

const _tick = Duration(milliseconds: 125);

SongBlock _chord(int startBar, int spanBars, [String id = 'chord']) =>
    SongBlock(
      id: id,
      startBar: startBar,
      spanBars: spanBars,
      chordRootPc: 0,
      chordQuality: '',
    );

SongLane _harmony({
  String id = 'chords',
  HarmonyLaneInstrument instrument = HarmonyLaneInstrument.fretboard,
  GuitarTone? tone,
  List<SongBlock>? blocks,
  double volume = 1,
  double pan = 0,
}) => SongLane(
  id: id,
  kind: SongLaneKind.harmony,
  order: 0,
  harmonyInstrument: instrument,
  guitarTone: tone,
  volume: volume,
  pan: pan,
  blocks: blocks ?? [_chord(0, 8)],
);

GuitarStrumPattern _pattern(
  String id,
  List<int> ticks, {
  int bars = 1,
  String? name,
}) => GuitarStrumPattern(
  id: id,
  name: name ?? id,
  lengthTicks: 16 * bars,
  events: [
    for (final (index, tick) in ticks.indexed)
      GuitarStrumEvent(
        tick: tick,
        direction: index.isEven
            ? GuitarStrumDirection.down
            : GuitarStrumDirection.up,
      ),
  ],
);

SongLane _rhythm(
  List<(int, int, String)> blocks, {
  String id = 'rhythm',
  String anchor = 'chords',
  bool? replaces = true,
  int repeat = 1,
  bool muted = false,
}) => SongLane(
  id: id,
  kind: SongLaneKind.guitarStrum,
  order: 1,
  anchorLaneId: anchor,
  rhythmReplacesHit: replaces,
  repeat: repeat,
  muted: muted,
  blocks: [
    for (final (startBar, spanBars, patternId) in blocks)
      SongBlock(
        id: '$id-$startBar',
        startBar: startBar,
        spanBars: spanBars,
        patternId: patternId,
      ),
  ],
);

SongwriterConfig _meter(int beatsPerBar, int beatUnit) =>
    SongwriterConfig(tempo: 120, beatsPerBar: beatsPerBar, beatUnit: beatUnit);

SongwriterProjectSnapshot _song(
  List<SongLane> lanes, {
  List<GuitarStrumPattern> patterns = const [],
  int bars = 8,
}) => SongwriterProjectSnapshot(
  config: _meter(4, 4),
  sections: [
    SongSection(id: 'verse', lengthBars: bars, order: 0, lanes: lanes),
  ],
  guitarStrumPatterns: patterns,
);

/// What sounds in [bar], as (tick in the bar, stroke or hit, pitches, ticks a
/// stroke lasts), so that bars can be compared across a change.
List<(int, String, List<int>, int)> _bar(
  SongwriterProjectSnapshot project,
  int bar,
) => [
  for (final event in flattenPlaybackEvents(
    project,
    const [],
    projectDefaultHarmonyInstrument: HarmonyLaneInstrument.fretboard,
  ))
    if (event.tick ~/ 16 == bar) ...[
      for (final hit in event.noteGroups)
        (event.tick % 16, 'hit', hit.midiNotes, 0),
      for (final stroke in event.strokeGroups)
        (
          event.tick % 16,
          'stroke',
          [for (final note in stroke.notes) note.midiNote],
          stroke.notes.first.durationTicks,
        ),
    ],
];

SongwriterProjectSnapshot _assign(
  SongwriterProjectSnapshot project,
  GuitarStrumPattern pattern, {
  int fromBar = 0,
  int? toBarExclusive,
  bool? replacesHit,
  String harmonyLaneId = 'chords',
}) {
  var next = 0;
  return assignRhythm(
    project,
    sectionId: 'verse',
    harmonyLaneId: harmonyLaneId,
    pattern: pattern,
    projectDefault: HarmonyLaneInstrument.fretboard,
    fromBar: fromBar,
    toBarExclusive: toBarExclusive,
    replacesHit: replacesHit,
    idFactory: () => 'new-${next++}',
  )!;
}

SongLane? _rhythmOf(
  SongwriterProjectSnapshot project, [
  String id = 'chords',
]) => project.sections.single.lanes
    .where((lane) => lane.anchorLaneId == id)
    .firstOrNull;

void main() {
  final quarters = _pattern('quarters', [0, 4, 8, 12]);
  // Eight strokes over two bars, none at the same place in both.
  final long = _pattern('long', [0, 6, 10, 18, 20, 28], bars: 2);

  group('starter rhythms', () {
    test('fit the meter, start as down strokes and need no project', () {
      final meters = [
        _meter(4, 4),
        _meter(3, 4),
        _meter(2, 4),
        _meter(5, 4),
        _meter(6, 8),
        _meter(7, 8),
        _meter(12, 8),
      ];
      for (final config in meters) {
        final starters = starterRhythms(config);
        expect(starters.map((pattern) => pattern.name), [
          'Every beat',
          'Eighths',
          'Off-beat',
          'Folk',
        ]);
        for (final pattern in starters) {
          expect(pattern.lengthTicks, config.measureTicks);
          expect(strumPatternHasStrokes(pattern), isTrue);
          final ticks = [for (final event in pattern.events) event.tick];
          expect(ticks, [...ticks]..sort());
          expect(ticks.toSet(), hasLength(ticks.length));
          expect(ticks.last, lessThan(config.measureTicks));
        }
      }
    });

    test('6/8 is felt in two, 4/4 in four', () {
      List<int> ticks(SongwriterConfig config, String name) => [
        for (final event in starterRhythms(
          config,
        ).singleWhere((pattern) => pattern.name == name).events)
          event.tick,
      ];
      final six = _meter(6, 8);
      expect(ticks(six, 'Every beat'), [0, 6]);
      expect(ticks(six, 'Eighths'), [0, 2, 4, 6, 8, 10]);
      expect(ticks(six, 'Off-beat'), [4, 10]);
      final four = _meter(4, 4);
      expect(ticks(four, 'Every beat'), [0, 4, 8, 12]);
      expect(ticks(four, 'Eighths'), [0, 2, 4, 6, 8, 10, 12, 14]);
      expect(ticks(four, 'Off-beat'), [2, 6, 10, 14]);
      expect(ticks(four, 'Folk'), [0, 4, 6, 10, 12, 14]);
    });
  });

  group('what a new rhythm plays', () {
    test('its strokes replace the hit, only in the bars it covers', () {
      final song = _song(
        [
          _harmony(blocks: [_chord(0, 4)]),
          _rhythm([(0, 2, 'quarters')]),
        ],
        patterns: [quarters],
        bars: 4,
      );
      for (final bar in [0, 1]) {
        expect(_bar(song, bar).map((sound) => (sound.$1, sound.$2)), [
          (0, 'stroke'),
          (4, 'stroke'),
          (8, 'stroke'),
          (12, 'stroke'),
        ]);
      }
      for (final bar in [2, 3]) {
        expect(_bar(song, bar).map((sound) => (sound.$1, sound.$2)), [
          (0, 'hit'),
        ]);
      }
    });

    test('a stroke rings until the next one, for a bar at most', () {
      final song = _song(
        [
          _harmony(),
          _rhythm([(0, 4, 'sparse')]),
        ],
        patterns: [
          _pattern('sparse', [0, 4, 24], bars: 4),
        ],
      );
      expect(_bar(song, 0).map((sound) => (sound.$1, sound.$4)), [
        (0, 4),
        // The next stroke is 20 ticks away.
        (4, 16),
      ]);
      // The hit comes back at bar 5, 40 ticks later.
      expect(_bar(song, 1).map((sound) => (sound.$1, sound.$4)), [(8, 16)]);
    });

    test('a stroke does not ring over a hit that comes back', () {
      final song = _song(
        [
          _harmony(),
          _rhythm([(0, 1, 'late')]),
        ],
        patterns: [
          _pattern('late', [12]),
        ],
      );
      expect(_bar(song, 0).map((sound) => (sound.$1, sound.$4)), [(12, 4)]);
    });

    test('a stroke stops where the chords do', () {
      final song = _song(
        [
          _harmony(blocks: [_chord(0, 1)]),
          _rhythm([(0, 4, 'late')]),
        ],
        patterns: [
          _pattern('late', [12]),
        ],
      );
      expect(_bar(song, 0).map((sound) => (sound.$1, sound.$4)), [(12, 4)]);
      expect(_bar(song, 1), isEmpty);
    });

    test('a rest bar inside a pattern stays a rest', () {
      final song = _song(
        [
          _harmony(),
          _rhythm([(0, 2, 'first-bar')]),
        ],
        patterns: [
          _pattern('first-bar', [0, 8], bars: 2),
        ],
      );
      expect(_bar(song, 1), isEmpty);
      expect(_bar(song, 2).single.$2, 'hit');
    });

    test('a pattern without strokes, and a muted rhythm, leave the hit', () {
      final empty = _song(
        [
          _harmony(),
          _rhythm([(0, 8, 'empty')]),
        ],
        patterns: [_pattern('empty', const [])],
      );
      final muted = _song(
        [
          _harmony(),
          _rhythm([(0, 8, 'quarters')], muted: true),
        ],
        patterns: [quarters],
      );
      for (final song in [empty, muted]) {
        for (var bar = 0; bar < 8; bar++) {
          expect(_bar(song, bar).map((s) => (s.$1, s.$2)), [(0, 'hit')]);
        }
      }
    });

    test('a rhythm made before this field keeps the hit and short strokes', () {
      for (final replaces in [null, false]) {
        final song = _song(
          [
            _harmony(),
            _rhythm([(0, 8, 'quarters')], replaces: replaces),
          ],
          patterns: [quarters],
        );
        expect(_bar(song, 0).map((s) => (s.$1, s.$2, s.$4)), [
          (0, 'hit', 0),
          (0, 'stroke', 2),
          (4, 'stroke', 2),
          (8, 'stroke', 2),
          (12, 'stroke', 2),
        ]);
      }
    });

    test('voicings keep their own hit', () {
      final song = _song(
        [
          _harmony(blocks: [_chord(0, 1)]),
          _rhythm([(0, 1, 'quarters')]),
          SongLane(
            id: 'voicing',
            kind: SongLaneKind.save,
            order: 2,
            anchorLaneId: 'chords',
            blocks: [_chord(0, 1, 'voicing')],
          ),
        ],
        patterns: [quarters],
        bars: 1,
      );
      final withoutRhythm = song.copyWith(
        sections: [
          song.sections.single.copyWith(
            lanes: [song.sections.single.lanes.last],
          ),
        ],
      );
      expect(
        _bar(song, 0).where((sound) => sound.$2 == 'hit'),
        _bar(withoutRhythm, 0),
      );
    });

    test('split bars: the strokes play the chord of their beat', () {
      final split = SongBlock(
        id: 'split',
        startBar: 0,
        spanBars: 1,
        chordSegments: const [
          ChordSegment(
            id: 'c',
            startTick: 0,
            spanTicks: 8,
            chordSymbol: 'C',
            chordRootPc: 0,
            chordQuality: '',
            chordNotes: ['C', 'E', 'G'],
            midiNotes: [60, 64, 67],
          ),
          ChordSegment(
            id: 'g',
            startTick: 8,
            spanTicks: 8,
            chordSymbol: 'G',
            chordRootPc: 7,
            chordQuality: '',
            chordNotes: ['G', 'B', 'D'],
            midiNotes: [55, 59, 62],
          ),
        ],
      );
      final song = _song(
        [
          _harmony(blocks: [split]),
          _rhythm([(0, 1, 'halves')]),
        ],
        patterns: [
          _pattern('halves', [0, 8]),
        ],
        bars: 1,
      );
      expect(_bar(song, 0).map((s) => (s.$1, s.$2, s.$3.join(','), s.$4)), [
        (0, 'stroke', '60,64,67', 8),
        // An up stroke, from the highest string.
        (8, 'stroke', '62,59,55', 8),
      ]);
    });
  });

  group('piano', () {
    final song = _song(
      [
        _harmony(instrument: HarmonyLaneInstrument.piano),
        _rhythm([(0, 8, 'quarters')]),
      ],
      patterns: [quarters],
    );

    test('plays the whole chord at once, whatever the direction', () {
      final events = flattenPlaybackEvents(song, const []);
      expect(events.expand((event) => event.noteGroups), isEmpty);
      final strokes = events.expand((event) => event.strokeGroups).toList();
      expect(strokes, hasLength(32));
      for (final stroke in strokes) {
        expect(stroke.isGuitar, isFalse);
        expect(stroke.guitarTone, isNull);
        final pitches = [for (final note in stroke.notes) note.midiNote];
        expect(pitches, [...pitches]..sort());
        expect(stroke.notes.map((note) => note.onsetOffsetMs).toSet(), {0});
      }
    });

    test('a rhythm that does not say how it plays stays silent there', () {
      final silent = _song(
        [
          _harmony(instrument: HarmonyLaneInstrument.piano),
          _rhythm([(0, 8, 'quarters')], replaces: null),
        ],
        patterns: [quarters],
      );
      final events = flattenPlaybackEvents(silent, const []);
      expect(events.expand((event) => event.strokeGroups), isEmpty);
      expect(events.expand((event) => event.noteGroups), hasLength(8));
    });
  });

  group('sounds', () {
    SongwriterProjectSnapshot guitars(GuitarTone? first, GuitarTone? second) =>
        _song(
          [
            _harmony(id: 'a', tone: first, blocks: [_chord(0, 2, 'a')]),
            _harmony(id: 'b', tone: second, blocks: [_chord(0, 2, 'b')]),
            _rhythm([(1, 1, 'quarters')], id: 'ra', anchor: 'a'),
            _rhythm([(1, 1, 'quarters')], id: 'rb', anchor: 'b'),
          ],
          patterns: [quarters],
          bars: 2,
        );

    test('two guitars with the same mix keep their own sound', () {
      final events = flattenPlaybackEvents(
        guitars(GuitarTone.clean, GuitarTone.distorted),
        const [],
      );
      expect(events.first.noteGroups.map((group) => group.guitarTone), [
        GuitarTone.clean,
        GuitarTone.distorted,
      ]);
      for (final event in events.skip(1)) {
        expect(event.strokeGroups.map((group) => group.guitarTone), [
          GuitarTone.clean,
          GuitarTone.distorted,
        ]);
      }

      final plans = [
        for (final preference in GuitarTone.values)
          playbackVoicePlan(
            events,
            tickDuration: _tick,
            measureTicks: 16,
            startTick: 0,
            endTick: 32,
            metronome: false,
            defaultGuitarTone: preference,
          ).voices.map((voice) => voice.cacheKey).toSet(),
      ];
      expect(plans.toSet(), hasLength(GuitarTone.values.length));
      for (final plan in plans) {
        expect(plan, plans.first);
      }
      // One hit and one stroke length, for each guitar.
      final strokes = {
        for (final event in events.skip(1))
          for (final group in event.strokeGroups)
            (
              group.guitarTone,
              [for (final note in group.notes) note.midiNote].join(','),
            ),
      };
      expect(plans.first, hasLength(2 + strokes.length));
    });

    test('without a sound of their own they stay one voice', () {
      final events = flattenPlaybackEvents(guitars(null, null), const []);
      expect(events.first.noteGroups.single.guitarTone, isNull);
      expect(
        events[1].strokeGroups.map((group) => group.guitarTone),
        everyElement(isNull),
      );
    });

    test('a voicing plays the sound of its chord track', () {
      final voicing = SongLane(
        id: 'voicing',
        kind: SongLaneKind.save,
        order: 1,
        anchorLaneId: 'chords',
        blocks: [
          SongBlock(
            id: 'shape',
            startBar: 0,
            spanBars: 1,
            embedded: FretboardSnapshot(
              tuning: TuningName.standard,
              numFrets: 12,
              capo: 0,
              selectedCells: const [
                FretCoordinate(stringIndex: 0, fret: 3, noteName: 'G'),
              ],
              selectedNotes: const ['G'],
              viewMode: FretboardViewMode.exactFocus,
              inputMode: FretboardInputMode.chord,
            ),
          ),
        ],
      );
      final song = _song([
        _harmony(tone: GuitarTone.distorted, blocks: const []),
        voicing,
      ]);
      final group = flattenPlaybackEvents(
        song,
        const [],
      ).single.noteGroups.single;
      expect(group.isGuitar, isTrue);
      expect(group.guitarTone, GuitarTone.distorted);
    });

    test('a guitar sound left on a Piano track changes nothing', () {
      final piano = _harmony(
        instrument: HarmonyLaneInstrument.piano,
        tone: GuitarTone.distorted,
      );
      final group = flattenPlaybackEvents(
        _song([piano]),
        const [],
      ).first.noteGroups;
      expect(group.single.guitarTone, isNull);
    });
  });

  group('assigning', () {
    test('a track without a rhythm gets one that replaces the hit', () {
      final song = _song([_harmony(volume: 0.4, pan: -0.5)]);
      final starter = starterRhythms(song.config).first;
      final next = _assign(song, starter);
      final rhythm = _rhythmOf(next)!;
      expect(rhythm.rhythmReplacesHit, isTrue);
      expect((rhythm.volume, rhythm.pan, rhythm.muted), (0.4, -0.5, false));
      expect(rhythm.blocks.single.spanBars, 8);
      final pattern = next.guitarStrumPatterns.single;
      expect(pattern.id, isNot(starter.id));
      expect(pattern.name, 'Every beat');
      expect(rhythm.blocks.single.patternId, pattern.id);
      expect(song.guitarStrumPatterns, isEmpty);
      expect(next.sections.single.lanes.first.toJson(), {
        ...song.sections.single.lanes.first.toJson(),
      });
    });

    test('the same starter is added to the project once', () {
      final song = _song([_harmony(id: 'a'), _harmony(id: 'b')]);
      final starter = starterRhythms(song.config).last;
      final once = _assign(song, starter, harmonyLaneId: 'a');
      final twice = _assign(once, starter, harmonyLaneId: 'b');
      expect(twice.guitarStrumPatterns, hasLength(1));
      expect(
        _rhythmOf(twice, 'b')!.blocks.single.patternId,
        _rhythmOf(twice, 'a')!.blocks.single.patternId,
      );
    });

    test('a rhythm made before this field keeps its hit', () {
      final song = _song(
        [
          _harmony(),
          _rhythm([(0, 8, 'quarters')], replaces: null),
        ],
        patterns: [quarters, long],
      );
      expect(_rhythmOf(_assign(song, long))!.rhythmReplacesHit, isNull);
      expect(
        _rhythmOf(_assign(song, long, replacesHit: true))!.rhythmReplacesHit,
        isTrue,
      );
    });

    test('a silent rhythm on Piano starts to play', () {
      final song = _song(
        [
          _harmony(instrument: HarmonyLaneInstrument.piano),
          _rhythm([(0, 8, 'quarters')], replaces: null),
        ],
        patterns: [quarters, long],
      );
      final next = _assign(song, long);
      expect(_rhythmOf(next)!.rhythmReplacesHit, isTrue);
      expect(_bar(next, 0).map((sound) => sound.$2).toSet(), {'stroke'});
    });

    test('the bars around the chosen ones sound as before', () {
      final before = _song(
        [
          _harmony(),
          _rhythm([(0, 8, 'long')]),
        ],
        patterns: [long, quarters],
      );
      for (var from = 0; from < 8; from++) {
        for (var to = from + 1; to <= 8; to++) {
          final after = _assign(
            before,
            quarters,
            fromBar: from,
            toBarExclusive: to,
          );
          final reason = 'bars ${from + 1}-$to';
          for (var bar = 0; bar < 8; bar++) {
            if (bar >= from && bar < to) {
              expect(_bar(after, bar).map((sound) => (sound.$1, sound.$2)), [
                for (final tick in [0, 4, 8, 12]) (tick, 'stroke'),
              ], reason: reason);
            } else if (bar == from - 1) {
              // Its last stroke stops where the new rhythm starts.
              List<Object> starts(SongwriterProjectSnapshot song) => [
                for (final sound in _bar(song, bar))
                  (sound.$1, sound.$2, sound.$3.join(',')),
              ];
              expect(starts(after), starts(before), reason: reason);
            } else {
              expect(
                _bar(after, bar).toString(),
                _bar(before, bar).toString(),
                reason: '$reason, bar ${bar + 1}',
              );
            }
          }
          expect(blocksOverlapInLane(_rhythmOf(after)!), isFalse);
        }
      }
    });

    test('bar 3 of a two-bar pattern: the neighbours stay the same', () {
      final before = _song(
        [
          _harmony(blocks: [_chord(0, 4)]),
          _rhythm([(0, 4, 'long')], replaces: null),
        ],
        patterns: [long, quarters],
        bars: 4,
      );
      final after = _assign(before, quarters, fromBar: 2, toBarExclusive: 3);
      for (final bar in [0, 1, 3]) {
        expect(_bar(after, bar).toString(), _bar(before, bar).toString());
      }
      expect(_bar(after, 2).map((sound) => sound.$1), [0, 0, 4, 8, 12]);
      expect(after.guitarStrumPatterns.map((pattern) => pattern.name), [
        'long',
        'quarters',
        'long from bar 2',
      ]);
    });

    test('a turned pattern is made once and turns back to the original', () {
      var song = _song(
        [
          _harmony(),
          _rhythm([(0, 8, 'long')]),
        ],
        patterns: [long, quarters],
      );
      song = _assign(song, quarters, fromBar: 0, toBarExclusive: 1);
      song = _assign(song, quarters, fromBar: 2, toBarExclusive: 3);
      song = _assign(song, quarters, fromBar: 4, toBarExclusive: 5);
      expect(song.guitarStrumPatterns, hasLength(3));
    });

    test('the parts on both sides keep their save, a turned one does not', () {
      final rhythm = _rhythm([(0, 8, 'long')]);
      final song = _song(
        [
          _harmony(),
          rhythm.copyWith(
            blocks: [rhythm.blocks.single.copyWith(saveId: 'save')],
          ),
        ],
        patterns: [long, quarters],
      );
      final blocks = _rhythmOf(
        _assign(song, quarters, fromBar: 2, toBarExclusive: 3),
      )!.blocks;
      expect(
        blocks.map((block) => (block.startBar, block.spanBars, block.saveId)),
        [(0, 2, 'save'), (2, 1, null), (3, 1, null), (4, 4, 'save')],
      );
      expect(blocks.map((block) => block.id).toSet(), hasLength(4));
    });

    test('blocks past the end of a shortened section are kept', () {
      final song = _song(
        [
          _harmony(blocks: [_chord(0, 4)]),
          _rhythm([(0, 4, 'long'), (6, 2, 'quarters')]),
        ],
        patterns: [long, quarters],
        bars: 4,
      );
      expect(
        _rhythmOf(_assign(song, quarters))!.blocks.map((b) => b.startBar),
        [0, 6],
      );
    });

    test('other tracks and sections are left as they are', () {
      final song = _song(
        [
          _harmony(id: 'a'),
          _harmony(id: 'b'),
          _rhythm([(0, 8, 'long')], id: 'rb', anchor: 'b'),
        ],
        patterns: [long, quarters],
      );
      final next = _assign(song, quarters, harmonyLaneId: 'a');
      expect(_rhythmOf(next, 'b')!.toJson(), _rhythmOf(song, 'b')!.toJson());
    });

    test('refuses with a reason', () {
      final song = _song(
        [
          _harmony(),
          _rhythm([(0, 2, 'long')], repeat: 4),
        ],
        patterns: [long, quarters],
      );
      String? problem({
        String section = 'verse',
        String track = 'chords',
        int from = 0,
        int? to,
      }) => rhythmChangeProblem(
        song,
        sectionId: section,
        harmonyLaneId: track,
        fromBar: from,
        toBarExclusive: to,
      );
      expect(problem(), isNull);
      expect(problem(section: 'gone'), contains('section'));
      expect(problem(track: 'rhythm'), contains('chord track'));
      expect(problem(from: 2, to: 2), contains('bars between 1 and 8'));
      expect(problem(from: 0, to: 9), contains('bars between 1 and 8'));
      expect(problem(from: 1, to: 2), contains('repeats over the section'));
      expect(
        assignRhythm(
          song,
          sectionId: 'verse',
          harmonyLaneId: 'chords',
          pattern: quarters,
          projectDefault: HarmonyLaneInstrument.fretboard,
          fromBar: 1,
          toBarExclusive: 2,
        ),
        isNull,
      );
      // The whole section is a choice of its own.
      final whole = _rhythmOf(_assign(song, quarters))!;
      expect((whole.repeat, whole.blocks.single.spanBars), (1, 8));
    });
  });

  group('removing', () {
    final song = _song(
      [
        _harmony(),
        _rhythm([(0, 8, 'long')]),
      ],
      patterns: [long],
    );

    SongwriterProjectSnapshot remove(
      SongwriterProjectSnapshot project, [
      int fromBar = 0,
      int? toBarExclusive,
    ]) => removeRhythm(
      project,
      sectionId: 'verse',
      harmonyLaneId: 'chords',
      fromBar: fromBar,
      toBarExclusive: toBarExclusive,
    )!;

    test('the whole section goes back to once per bar, pattern kept', () {
      final next = remove(song);
      expect(_rhythmOf(next), isNull);
      expect(next.guitarStrumPatterns, song.guitarStrumPatterns);
      for (var bar = 0; bar < 8; bar++) {
        expect(_bar(next, bar).map((s) => (s.$1, s.$2)), [(0, 'hit')]);
      }
    });

    test('some bars go back to once per bar, the others stay', () {
      final next = remove(song, 2, 3);
      expect(_bar(next, 2).map((s) => (s.$1, s.$2)), [(0, 'hit')]);
      for (final bar in [0, 3, 4, 5, 6, 7]) {
        expect(_bar(next, bar).toString(), _bar(song, bar).toString());
      }
    });

    test('bars without a rhythm: the project itself', () {
      final short = remove(song, 4, 8);
      expect(identical(remove(short, 5, 7), short), isTrue);
      final none = remove(song);
      expect(identical(remove(none), none), isTrue);
    });
  });

  test('the hit can come back and go again', () {
    final song = _song(
      [
        _harmony(),
        _rhythm([(0, 8, 'quarters')]),
      ],
      patterns: [quarters],
    );
    SongwriterProjectSnapshot? set(
      SongwriterProjectSnapshot project,
      bool replaces, [
      String track = 'chords',
    ]) => setRhythmReplacesHit(
      project,
      sectionId: 'verse',
      harmonyLaneId: track,
      replacesHit: replaces,
    );
    final along = set(song, false)!;
    expect(_bar(along, 0).first.$2, 'hit');
    expect(identical(set(along, false), along), isTrue);
    expect(_bar(set(along, true)!, 0).toString(), _bar(song, 0).toString());
    expect(set(song, false, 'other'), isNull);
  });

  test('a copy to edit is played by this track in this section only', () {
    final song = _song(
      [
        _harmony(id: 'a'),
        _harmony(id: 'b'),
        _rhythm(
          [(0, 2, 'long'), (2, 2, 'quarters'), (4, 4, 'long')],
          id: 'ra',
          anchor: 'a',
        ),
        _rhythm([(0, 8, 'long')], id: 'rb', anchor: 'b'),
      ],
      patterns: [long, quarters],
    );
    ({SongwriterProjectSnapshot project, String patternId})? copy(
      SongwriterProjectSnapshot project,
      String track,
      String pattern,
    ) => copyRhythmPattern(
      project,
      sectionId: 'verse',
      harmonyLaneId: track,
      patternId: pattern,
    );
    final first = copy(song, 'a', 'long')!;
    expect(_rhythmOf(first.project, 'a')!.blocks.map((b) => b.patternId), [
      first.patternId,
      'quarters',
      first.patternId,
    ]);
    expect(_rhythmOf(first.project, 'b')!.blocks.single.patternId, 'long');
    expect(first.project.guitarStrumPatterns.last.name, 'long copy');
    expect(_bar(first.project, 0).toString(), _bar(song, 0).toString());

    final second = copy(first.project, 'b', 'long')!;
    expect(second.project.guitarStrumPatterns.last.name, 'long copy 2');
    expect(copy(song, 'b', 'quarters'), isNull);
    expect(copy(song, 'b', 'gone'), isNull);
  });
}

/// Whether two blocks of [lane] share a bar.
bool blocksOverlapInLane(SongLane lane) {
  for (final (index, block) in lane.blocks.indexed) {
    if (blocksOverlap(lane.blocks.skip(index + 1).toList(), block)) return true;
  }
  return false;
}
