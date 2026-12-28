import 'package:flutter_test/flutter_test.dart';
import 'package:muzician/models/guitar_sound.dart' show GuitarTone;
import 'package:muzician/models/harmony_lane_instrument.dart';
import 'package:muzician/models/songwriter.dart';
import 'package:muzician/schema/rules/songwriter_playback_rules.dart';
import 'package:muzician/schema/rules/songwriter_rhythm_preview_rules.dart';

SongBlock _chord(int bar, int rootPc, {int span = 1}) => SongBlock(
  id: 'chord-$bar',
  startBar: bar,
  spanBars: span,
  chordRootPc: rootPc,
  chordQuality: '',
);

SongLane _chords(
  String id,
  List<SongBlock> blocks, {
  HarmonyLaneInstrument instrument = HarmonyLaneInstrument.fretboard,
  GuitarTone? tone,
  bool muted = false,
  int repeat = 1,
}) => SongLane(
  id: id,
  trackId: 'guitar',
  kind: SongLaneKind.harmony,
  order: 0,
  harmonyInstrument: instrument,
  guitarTone: tone,
  muted: muted,
  repeat: repeat,
  volume: .5,
  pan: -.25,
  blocks: blocks,
);

SongwriterProjectSnapshot _song(
  List<SongLane> chords, {
  int? keyRoot,
  String? scale,
}) => SongwriterProjectSnapshot(
  config: SongwriterConfig(
    tempo: 120,
    beatsPerBar: 4,
    beatUnit: 4,
    keyRoot: keyRoot,
    keyScaleName: scale,
  ),
  sections: [
    for (final (index, lane) in chords.indexed)
      SongSection(id: 's$index', lengthBars: 4, order: index, lanes: [lane]),
  ],
);

const _pattern = GuitarStrumPattern(
  id: 'p',
  name: 'P',
  lengthTicks: 16,
  events: [
    GuitarStrumEvent(tick: 0, direction: GuitarStrumDirection.down),
    GuitarStrumEvent(tick: 6, direction: GuitarStrumDirection.up),
  ],
);

List<SongwriterPlaybackEvent> _listen(
  SongwriterProjectSnapshot song, {
  String sectionId = 's0',
  String? laneId = 'l0',
  GuitarStrumPattern? pattern = _pattern,
  bool replacesHit = true,
  int bars = 1,
}) => rhythmPreviewEvents(
  song,
  const [],
  projectId: null,
  folders: const [],
  sectionId: sectionId,
  harmonyLaneId: laneId,
  pattern: pattern,
  replacesHit: replacesHit,
  projectDefault: HarmonyLaneInstrument.fretboard,
  bars: bars,
);

Set<int> _pitchClasses(List<SongwriterPlaybackEvent> events) => {
  for (final event in events) ...[
    for (final group in event.noteGroups)
      for (final midi in group.midiNotes) midi % 12,
    for (final group in event.strokeGroups)
      for (final note in group.notes) note.midiNote % 12,
  ],
};

void main() {
  test('the strokes play the first chord of the track, with its sound', () {
    final events = _listen(
      _song([
        // Muted, repeated and starting later: it is heard anyway.
        _chords(
          'l0',
          [_chord(2, 7), _chord(1, 2)],
          tone: GuitarTone.distorted,
          muted: true,
          repeat: 2,
        ),
      ]),
    );
    expect(events.map((event) => event.tick), [0, 6]);
    expect(events.expand((event) => event.noteGroups), isEmpty);
    expect(_pitchClasses(events), {2, 6, 9});
    final group = events.first.strokeGroups.single;
    expect(group.guitarTone, GuitarTone.distorted);
    expect((group.volume, group.pan), (.5, -.25));
  });

  test(
    'the hit comes along when the track keeps it, alone without a rhythm',
    () {
      final song = _song([
        _chords('l0', [_chord(0, 0)]),
      ]);
      final both = _listen(song, replacesHit: false);
      expect(both.first.noteGroups, hasLength(1));
      expect(both.expand((event) => event.strokeGroups), hasLength(2));
      final once = _listen(song, pattern: null);
      expect(once.single.noteGroups, hasLength(1));
      expect(once.single.strokeGroups, isEmpty);
    },
  );

  test('a piano plays the whole chord at once', () {
    final events = _listen(
      _song([
        _chords('l0', [_chord(0, 0)], instrument: HarmonyLaneInstrument.piano),
      ]),
    );
    expect(events.first.strokeGroups.single.isGuitar, isFalse);
  });

  test('without chords here it takes those of the nearest section', () {
    final song = _song([
      _chords('l0', [_chord(0, 0)]),
      _chords('l1', const []),
      _chords('l2', const []),
      _chords('l3', [_chord(0, 5)]),
    ]);
    expect(_pitchClasses(_listen(song, sectionId: 's1', laneId: 'l1')), {
      0,
      4,
      7,
    });
    expect(_pitchClasses(_listen(song, sectionId: 's2', laneId: 'l2')), {
      5,
      9,
      0,
    });
  });

  test('without any chord it takes the first of the key, C without one', () {
    SongwriterProjectSnapshot empty({int? keyRoot, String? scale}) =>
        _song([_chords('l0', const [])], keyRoot: keyRoot, scale: scale);
    expect(_pitchClasses(_listen(empty())), {0, 4, 7});
    expect(_pitchClasses(_listen(empty(keyRoot: 9, scale: 'minor'))), {
      9,
      0,
      4,
    });
    // A scale with no triads of its own.
    expect(
      _pitchClasses(_listen(empty(keyRoot: 2, scale: 'minor pentatonic'))),
      {2, 6, 9},
    );
    // Nor without a track to play it.
    expect(_pitchClasses(_listen(empty(), sectionId: '', laneId: null)), {
      0,
      4,
      7,
    });
  });

  test('a split bar is heard on its first chord, held', () {
    final events = _listen(
      _song([
        _chords('l0', [
          _chord(0, 0).copyWith(
            chordSegments: const [
              ChordSegment(
                id: 'b',
                startTick: 4,
                spanTicks: 12,
                chordRootPc: 7,
                chordQuality: '',
              ),
              ChordSegment(
                id: 'a',
                startTick: 0,
                spanTicks: 4,
                chordRootPc: 5,
                chordQuality: '',
              ),
            ],
          ),
        ]),
      ]),
    );
    expect(events, hasLength(2));
    expect(_pitchClasses(events), {5, 9, 0});
  });

  test('a long pattern plays whole, a short one again in every bar', () {
    final song = _song([
      _chords('l0', [_chord(0, 0)]),
    ]);
    expect(_listen(song, bars: 2).map((event) => event.tick), [0, 6, 16, 22]);
    expect(
      _listen(
        song,
        bars: 2,
        pattern: _pattern.copyWith(lengthTicks: 32),
      ).map((event) => event.tick),
      [0, 6],
    );
  });
}
