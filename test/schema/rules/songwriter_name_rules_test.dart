import 'package:flutter_test/flutter_test.dart';
import 'package:muzician/models/guitar_sound.dart' show GuitarTone;
import 'package:muzician/models/harmony_lane_instrument.dart';
import 'package:muzician/models/songwriter.dart';
import 'package:muzician/schema/rules/songwriter_name_rules.dart';

const _guitar = HarmonyLaneInstrument.fretboard;
const _piano = HarmonyLaneInstrument.piano;

SongLane _lane(
  String id,
  SongLaneKind kind, {
  String? trackId,
  String? label,
  HarmonyLaneInstrument? instrument,
  MelodyLaneSound? sound,
  GuitarTone? tone,
}) => SongLane(
  id: id,
  kind: kind,
  order: 0,
  trackId: trackId ?? id,
  label: label,
  harmonyInstrument: instrument,
  melodySound: sound,
  guitarTone: tone,
);

SongwriterProjectSnapshot _song(List<List<SongLane>> sections) =>
    SongwriterProjectSnapshot(
      config: const SongwriterConfig(tempo: 120, beatsPerBar: 4, beatUnit: 4),
      sections: [
        for (final (index, lanes) in sections.indexed)
          SongSection(id: 's$index', lengthBars: 4, order: index, lanes: lanes),
      ],
    );

List<List<String>> _names(
  SongwriterProjectSnapshot song, {
  HarmonyLaneInstrument projectDefault = _guitar,
}) => [
  for (final section in song.sections)
    [
      for (final lane in section.lanes)
        laneDisplayName(song, section, lane, projectDefault: projectDefault),
    ],
];

GuitarStrumPattern _pattern(String id, String name) =>
    GuitarStrumPattern(id: id, name: name, lengthTicks: 16, events: const []);

void main() {
  test('a track without a name goes by what it plays', () {
    final song = _song([
      [
        _lane('h1', SongLaneKind.harmony, instrument: _guitar),
        _lane('h2', SongLaneKind.harmony, instrument: _piano),
        _lane('m1', SongLaneKind.melody, sound: MelodyLaneSound.cleanGuitar),
        _lane('m2', SongLaneKind.melody, sound: MelodyLaneSound.piano),
        _lane('d', SongLaneKind.drum),
        _lane('a', SongLaneKind.audio),
      ],
    ]);
    expect(_names(song).single, [
      'Guitar chords',
      'Piano chords',
      'Guitar melody',
      'Piano melody',
      'Drums',
      'Audio',
    ]);
  });

  test('the number counts equal tracks in the song, not in the section', () {
    final song = _song([
      [
        _lane('v1', SongLaneKind.harmony, trackId: 'one', instrument: _guitar),
        _lane('v2', SongLaneKind.harmony, trackId: 'two', instrument: _guitar),
      ],
      [
        // Only the second track is here, and keeps its number.
        _lane('c2', SongLaneKind.harmony, trackId: 'two', instrument: _guitar),
        _lane('c3', SongLaneKind.harmony, trackId: 'keys', instrument: _piano),
        _lane('c4', SongLaneKind.harmony, trackId: 'four', instrument: _guitar),
      ],
    ]);
    expect(_names(song), [
      ['Guitar chords', 'Guitar chords 2'],
      ['Guitar chords 2', 'Piano chords', 'Guitar chords 3'],
    ]);
  });

  test('a name of the user is literal and takes no number', () {
    final song = _song([
      [
        _lane('1', SongLaneKind.harmony, label: 'Solo', instrument: _guitar),
        _lane('2', SongLaneKind.harmony, instrument: _guitar),
        _lane('3', SongLaneKind.harmony, label: 'Solo', instrument: _guitar),
      ],
    ]);
    expect(_names(song).single, ['Solo', 'Guitar chords', 'Solo']);
  });

  test('names the app once saved read as none, and stay in the project', () {
    for (final (kind, label) in const [
      (SongLaneKind.harmony, 'Harmony'),
      (SongLaneKind.harmony, 'Harmony 2'),
      (SongLaneKind.harmony, 'Chords'),
      (SongLaneKind.melody, 'Melody 3'),
      (SongLaneKind.drum, 'Beat'),
      (SongLaneKind.audio, 'Sample 2'),
      (SongLaneKind.guitarStrum, 'Guitar Strum'),
    ]) {
      final lane = _lane('x', kind, label: label);
      expect(givenLaneName(lane), isNull, reason: label);
      expect(lane.label, label);
    }
    for (final (kind, label) in const [
      (SongLaneKind.harmony, 'Harmony vocals'),
      (SongLaneKind.melody, 'Beat'),
      (SongLaneKind.drum, 'Drums low'),
    ]) {
      expect(givenLaneName(_lane('x', kind, label: ' $label ')), label);
    }
  });

  test('the name follows the sound and the project default', () {
    final song = _song([
      [_lane('h', SongLaneKind.harmony)],
    ]);
    expect(_names(song).single, ['Guitar chords']);
    expect(_names(song, projectDefault: _piano).single, ['Piano chords']);
  });

  test('a sound in a word: the track\'s own, else the app\'s', () {
    final song = _song([const []]);
    String sound(SongLane lane, {GuitarTone preference = GuitarTone.clean}) =>
        laneSoundName(
          song,
          lane,
          projectDefault: _guitar,
          preference: preference,
        );
    final own = _lane('1', SongLaneKind.harmony, tone: GuitarTone.clean);
    final none = _lane('2', SongLaneKind.harmony);
    expect(sound(own, preference: GuitarTone.distorted), 'Clean');
    expect(sound(none, preference: GuitarTone.distorted), 'Distorted');
    expect(sound(none), 'Clean');
    expect(
      sound(_lane('3', SongLaneKind.harmony, instrument: _piano)),
      'Piano',
    );
    expect(
      sound(
        _lane('4', SongLaneKind.melody, sound: MelodyLaneSound.distortedGuitar),
      ),
      'Distorted',
    );
    expect(sound(_lane('5', SongLaneKind.drum)), 'Drum kit');
  });

  group('rhythms', () {
    test('"Strum" of older projects reads Rhythm, numbered in order', () {
      final patterns = [
        _pattern('a', 'Strum'),
        _pattern('b', 'Folk'),
        _pattern('c', 'Strum'),
        _pattern('d', 'Strum Pattern'),
        _pattern('e', 'Strum copy'),
        _pattern('f', 'Strumming hard'),
        _pattern('g', '  '),
      ];
      expect(
        [for (final p in patterns) rhythmPatternName(patterns, p.id)],
        [
          'Rhythm',
          'Folk',
          'Rhythm 2',
          'Rhythm',
          'Rhythm copy',
          'Strumming hard',
          'Rhythm',
        ],
      );
      expect(patterns.first.name, 'Strum');
    });

    test('a new one takes a name nobody goes by', () {
      expect(newRhythmName(const []), 'Rhythm');
      expect(newRhythmName([_pattern('a', 'Strum')]), 'Rhythm 2');
      expect(
        newRhythmName([_pattern('a', 'Rhythm'), _pattern('b', 'Rhythm 3')]),
        'Rhythm 2',
      );
    });
  });

  test('a program is known by its General MIDI family', () {
    expect(gmFamilyName(0), 'Piano');
    expect(gmFamilyName(25), 'Guitar');
    expect(gmFamilyName(33), 'Bass');
    expect(gmFamilyName(127), 'Sound effects');
  });
}
