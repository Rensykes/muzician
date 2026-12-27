import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:muzician/models/guitar_sound.dart' show GuitarTone;
import 'package:muzician/models/harmony_lane_instrument.dart';
import 'package:muzician/models/songwriter.dart';
import 'package:muzician/schema/rules/songwriter_track_rules.dart';

const _config = SongwriterConfig(tempo: 120, beatsPerBar: 4, beatUnit: 4);
const _guitar = HarmonyLaneInstrument.fretboard;
const _piano = HarmonyLaneInstrument.piano;

SongLane _lane(
  String id,
  SongLaneKind kind, {
  String? label,
  String? trackId,
  String? anchor,
  HarmonyLaneInstrument? instrument,
  List<SongBlock> blocks = const [],
}) => SongLane(
  id: id,
  kind: kind,
  order: 0,
  label: label,
  trackId: trackId,
  anchorLaneId: anchor,
  harmonyInstrument: instrument,
  blocks: blocks,
);

SongLane _chords(
  String id, {
  String? label,
  String? trackId,
  HarmonyLaneInstrument? instrument = _guitar,
}) => _lane(
  id,
  SongLaneKind.harmony,
  label: label,
  trackId: trackId,
  instrument: instrument,
);

SongLane _notes(String id, {String? label, String? trackId}) =>
    _lane(id, SongLaneKind.melody, label: label, trackId: trackId);

SongwriterProjectSnapshot _song(
  List<List<SongLane>> sections, {
  int laneTrackVersion = 0,
}) => SongwriterProjectSnapshot(
  config: _config,
  laneTrackVersion: laneTrackVersion,
  sections: [
    for (final (index, lanes) in sections.indexed)
      SongSection(
        id: 's$index',
        lengthBars: 4,
        order: index,
        lanes: [
          for (final (order, lane) in lanes.indexed)
            lane.copyWith(order: order),
        ],
      ),
  ],
);

SongwriterProjectSnapshot _assign(
  SongwriterProjectSnapshot project, {
  HarmonyLaneInstrument projectDefault = _guitar,
}) => assignTrackIds(project, projectDefault: projectDefault);

/// The track of every lane, section by section.
List<List<String?>> _tracks(SongwriterProjectSnapshot project) => [
  for (final section in project.sections)
    [for (final lane in section.lanes) lane.trackId],
];

Map<String, dynamic> _json(SongwriterProjectSnapshot project) =>
    jsonDecode(jsonEncode(project.toJson())) as Map<String, dynamic>;

/// [project] as an app without tracks would have saved it.
Map<String, dynamic> _withoutTracks(SongwriterProjectSnapshot project) {
  final json = _json(project)..remove('laneTrackVersion');
  for (final section in json['sections'] as List) {
    for (final lane in (section as Map)['lanes'] as List) {
      (lane as Map).remove('trackId');
    }
  }
  return json;
}

void main() {
  group('assignTrackIds', () {
    test('joins lanes of the same kind, instrument and name, in order', () {
      final project = _assign(
        _song([
          [_notes('v', label: 'Vocals'), _notes('g1', label: 'Gtr 1')],
          // Another order, and only some of them.
          [
            _notes('g1b', label: ' gtr  1 '),
            _notes('v2', label: 'Vocals'),
            _notes('bass', label: 'Bass'),
          ],
          [_notes('bass2', label: 'Bass')],
        ]),
      );
      expect(_tracks(project), [
        ['v', 'g1'],
        ['g1', 'v', 'bass'],
        ['bass'],
      ]);
    });

    test('the second of a name is the second of that name in the song', () {
      final project = _assign(
        _song([
          [_chords('a'), _chords('b')],
          [_chords('a2'), _chords('b2'), _chords('c2')],
          [_chords('a3')],
        ]),
      );
      expect(_tracks(project), [
        ['a', 'b'],
        ['a', 'b', 'c2'],
        ['a'],
      ]);
    });

    test('instrument and kind keep tracks apart', () {
      final project = _assign(
        _song([
          [_chords('guitar'), _lane('beat', SongLaneKind.drum)],
          [
            _chords('piano', instrument: _piano),
            // Without an instrument of its own: the project's.
            _chords('default', instrument: null),
            _lane('beat2', SongLaneKind.drum),
          ],
        ]),
      );
      expect(_tracks(project), [
        ['guitar', 'beat'],
        ['piano', 'guitar', 'beat'],
      ]);
    });

    test('names the app wrote in older projects do not count as names', () {
      final project = _assign(
        _song([
          [
            _chords('h', label: 'Harmony'),
            _lane('d', SongLaneKind.drum, label: 'Beat'),
            _lane('a', SongLaneKind.audio, label: 'Sample'),
            _notes('m', label: 'Melody'),
          ],
          [
            _chords('h2'),
            _lane('d2', SongLaneKind.drum),
            _lane('a2', SongLaneKind.audio),
            _notes('m2'),
          ],
        ]),
      );
      expect(_tracks(project).last, ['h', 'd', 'a', 'm']);
    });

    test('a rhythm and voicings belong to their chord track', () {
      final project = _assign(
        _song([
          [
            _chords('h'),
            _lane('r', SongLaneKind.guitarStrum, anchor: 'h'),
            _lane('v', SongLaneKind.save, anchor: 'h'),
            // An old voicing lane plays the section's first chords.
            _lane('v0', SongLaneKind.save),
            _lane('free', SongLaneKind.guitarStrum),
            _lane('stale', SongLaneKind.guitarStrum, anchor: 'gone'),
          ],
        ]),
      );
      final section = project.sections.single;
      expect(_tracks(project).single, ['h', null, null, null, 'free', 'stale']);
      expect(
        [for (final lane in section.lanes) laneTrackId(section, lane)],
        ['h', 'h', 'h', 'h', 'free', 'stale'],
      );
      expect(
        [for (final track in songTracks(project.sections)) track.id],
        ['h', 'free', 'stale'],
      );
    });

    test('keeps the tracks it finds and only places the other lanes', () {
      final project = _assign(
        _song([
          [_notes('a', trackId: 'lead'), _notes('b', trackId: 'own')],
          [_notes('c'), _notes('d', trackId: 'lead')],
        ]),
      );
      // `lead` is taken in the second section, so `c` is the other one.
      expect(_tracks(project), [
        ['lead', 'own'],
        ['own', 'lead'],
      ]);
      expect(_assign(project), same(project));
    });

    test('is the same at every read, and changes nothing else', () {
      final original = _song([
        [
          _chords('h', label: 'Harmony'),
          _lane('r', SongLaneKind.guitarStrum, anchor: 'h'),
          _notes('v', label: 'Vocals'),
        ],
        [_chords('h2'), _notes('v2', label: 'Vocals')],
      ]);
      final old = _withoutTracks(original);
      SongwriterProjectSnapshot read(Map<String, dynamic> json) =>
          _assign(SongwriterProjectSnapshot.fromJson(json));

      final first = read(old);
      final again = read(_json(first));
      expect(again.toJson(), first.toJson());
      expect(first.laneTrackVersion, laneTrackCurrentVersion);
      expect(_withoutTracks(first), old);

      // An older app drops the field: the next read finds the same tracks.
      final afterOldApp = read(_withoutTracks(first));
      expect(afterOldApp.toJson(), first.toJson());
    });
  });

  group('the saved field', () {
    test('kind names are the ones older versions read', () {
      expect(SongLaneKind.values.map((kind) => kind.name), [
        'harmony',
        'save',
        'drum',
        'audio',
        'melody',
        'guitarStrum',
      ]);
    });

    test('is left out when there is none, and read leniently', () {
      expect(_notes('a').toJson().containsKey('trackId'), isFalse);
      expect(_notes('a', trackId: 't').toJson()['trackId'], 't');
      for (final (saved, read) in [
        ('t', 't'),
        (null, null),
        ('', null),
        (7, null),
      ]) {
        final lane = SongLane.fromJson({
          ..._notes('a').toJson(),
          'trackId': saved,
        });
        expect(lane.trackId, read, reason: '$saved');
      }
    });
  });

  test('songTracks lists each track once, with its nearest place', () {
    final sections = _song([
      [_notes('a', trackId: 'lead')],
      const [],
      const [],
      [_notes('x', trackId: 'other'), _notes('b', trackId: 'lead')],
      [_notes('c', trackId: 'lead')],
    ]).sections;
    final tracks = songTracks(sections);
    expect(tracks.map((track) => track.id), ['lead', 'other']);
    final lead = tracks.first;
    expect(lead.places.map((place) => place.sectionIndex), [0, 3, 4]);
    expect(lead.nearestTo(1).lane.id, 'a');
    expect(lead.nearestTo(2).lane.id, 'b');
    expect(laneOfTrack(sections[4], 'other'), isNull);
    // As far from both: the one before.
    final between = _song([
      [_notes('a', trackId: 'lead')],
      const [],
      [_notes('b', trackId: 'lead')],
    ]);
    expect(songTracks(between.sections).single.nearestTo(1).lane.id, 'a');
  });

  group('a change to the whole song', () {
    // Chords in every section, with a rhythm in the last two; notes in two.
    final project = _assign(
      _song([
        [_chords('a'), _notes('riff', label: 'Riff')],
        [_chords('a2'), _lane('r2', SongLaneKind.guitarStrum, anchor: 'a2')],
        [
          _chords('a3'),
          _chords('b3', label: 'Pads'),
          _notes('riff3', label: 'Riff'),
          _lane('r3', SongLaneKind.guitarStrum, anchor: 'a3'),
          _lane('pads3', SongLaneKind.guitarStrum, anchor: 'b3'),
        ],
      ]),
    );
    List<String> lanes(int section, String id) => [
      for (final place in trackLanes(
        project.sections,
        project.sections[section],
        project.sections[section].lanes.singleWhere((lane) => lane.id == id),
      ))
        place.lane.id,
    ];

    test('takes the lanes of the track, or of its rhythm', () {
      expect(lanes(1, 'a2'), ['a', 'a2', 'a3']);
      expect(lanes(2, 'riff3'), ['riff', 'riff3']);
      expect(lanes(2, 'r3'), ['r2', 'r3']);
      expect(lanes(2, 'pads3'), ['pads3']);
    });

    test('leaves alone what it does not change', () {
      SongwriterProjectSnapshot mute(String id, {bool muted = true}) =>
          changeTrackLanes(
            project,
            sectionId: 's2',
            laneId: id,
            change: (lane) =>
                lane.muted == muted ? lane : lane.copyWith(muted: muted),
          );
      final muted = mute('r3');
      expect(
        [
          for (final section in muted.sections)
            for (final lane in section.lanes)
              if (lane.muted) lane.id,
        ],
        ['r2', 'r3'],
      );
      expect(muted.sections.first, same(project.sections.first));
      expect(mute('r3', muted: false), same(project));
    });
  });

  test('a continued track keeps how it sounds, not what it plays', () {
    const lane = SongLane(
      id: 'h',
      kind: SongLaneKind.harmony,
      order: 0,
      label: 'Rhythm guitar',
      volume: 0.4,
      pan: -0.5,
      muted: true,
      repeat: 2,
      harmonyInstrument: _guitar,
      guitarTone: GuitarTone.distorted,
      blocks: [SongBlock(id: 'b', startBar: 0, spanBars: 1)],
    );
    final section = _song([
      [lane],
    ]).sections.single;
    final next = trackContinuation(
      section,
      section.lanes.single,
      id: 'h2',
      order: 3,
    );
    expect((next.id, next.order, next.trackId), ('h2', 3, 'h'));
    expect((next.label, next.volume, next.pan), ('Rhythm guitar', 0.4, -0.5));
    expect(next.harmonyInstrument, _guitar);
    expect(next.guitarTone, GuitarTone.distorted);
    expect((next.muted, next.repeat), (false, 1));
    expect(next.blocks, isEmpty);
  });
}
