import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:muzician/models/guitar_sound.dart' show GuitarTone;
import 'package:muzician/models/songwriter.dart';

const _lane = SongLane(id: 'lane', kind: SongLaneKind.harmony, order: 0);

SongLane _reread(SongLane lane) => SongLane.fromJson(
  jsonDecode(jsonEncode(lane.toJson())) as Map<String, dynamic>,
);

void main() {
  test('a lane without a sound or a rhythm of its own writes no new key', () {
    final json = _lane.toJson();
    expect(json.keys, isNot(contains('guitarTone')));
    expect(json.keys, isNot(contains('rhythmReplacesHit')));
    expect(json.keys, isNot(contains('sourceProgram')));
    final read = _reread(_lane);
    expect(read.guitarTone, isNull);
    expect(read.rhythmReplacesHit, isNull);
    expect(read.sourceProgram, isNull);
  });

  test('the sound, the rhythm and the program survive a round trip', () {
    for (final tone in GuitarTone.values) {
      expect(_reread(_lane.copyWith(guitarTone: tone)).guitarTone, tone);
    }
    for (final replaces in [true, false]) {
      expect(
        _reread(_lane.copyWith(rhythmReplacesHit: replaces)).rhythmReplacesHit,
        replaces,
      );
    }
    for (final program in [0, 33, 127]) {
      expect(
        _reread(_lane.copyWith(sourceProgram: program)).sourceProgram,
        program,
      );
    }
  });

  test('values this version does not know read as absent', () {
    final json = {
      ..._lane.toJson(),
      'guitarTone': 'chorus',
      'rhythmReplacesHit': 'yes',
      'sourceProgram': 128,
    };
    final read = SongLane.fromJson(json);
    expect(read.id, 'lane');
    expect(read.guitarTone, isNull);
    expect(read.rhythmReplacesHit, isNull);
    expect(read.sourceProgram, isNull);
  });

  test('a lane can go back to the shared guitar sound', () {
    final own = _lane.copyWith(guitarTone: GuitarTone.distorted);
    expect(own.copyWith(volume: 0.5).guitarTone, GuitarTone.distorted);
    expect(own.copyWith(clearGuitarTone: true).guitarTone, isNull);
  });

  test('a version that ignores the new keys still reads the whole song', () {
    const chord = SongBlock(
      id: 'chord',
      startBar: 0,
      spanBars: 2,
      chordSymbol: 'C',
      chordRootPc: 0,
      chordQuality: '',
      chordNotes: ['C', 'E', 'G'],
    );
    const project = SongwriterProjectSnapshot(
      config: SongwriterConfig(tempo: 120, beatsPerBar: 4, beatUnit: 4),
      sections: [
        SongSection(
          id: 'verse',
          lengthBars: 4,
          order: 0,
          lanes: [
            SongLane(
              id: 'chords',
              kind: SongLaneKind.harmony,
              order: 0,
              guitarTone: GuitarTone.distorted,
              blocks: [chord],
            ),
            SongLane(
              id: 'rhythm',
              kind: SongLaneKind.guitarStrum,
              order: 1,
              anchorLaneId: 'chords',
              rhythmReplacesHit: true,
              blocks: [
                SongBlock(
                  id: 'strum',
                  startBar: 0,
                  spanBars: 2,
                  patternId: 'folk',
                ),
              ],
            ),
            SongLane(
              id: 'bass',
              kind: SongLaneKind.melody,
              order: 2,
              melodySound: MelodyLaneSound.cleanGuitar,
              sourceProgram: 33,
            ),
          ],
        ),
      ],
      guitarStrumPatterns: [
        GuitarStrumPattern(
          id: 'folk',
          name: 'Folk',
          lengthTicks: 16,
          events: [
            GuitarStrumEvent(tick: 0, direction: GuitarStrumDirection.down),
          ],
        ),
      ],
    );
    final json =
        jsonDecode(jsonEncode(project.toJson())) as Map<String, dynamic>;
    final known = SongwriterProjectSnapshot.fromJson(json).toJson();
    expect(jsonEncode(known), jsonEncode(project.toJson()));

    const added = ['guitarTone', 'rhythmReplacesHit', 'sourceProgram'];
    final lanes = ((json['sections'] as List).single as Map)['lanes'] as List;
    for (final lane in lanes.cast<Map<String, dynamic>>()) {
      added.forEach(lane.remove);
    }
    final older = SongwriterProjectSnapshot.fromJson(json);
    final section = older.sections.single;
    expect(section.lanes.map((lane) => lane.id), ['chords', 'rhythm', 'bass']);
    expect(section.lanes[0].blocks.single.toJson(), chord.toJson());
    expect(section.lanes[1].anchorLaneId, 'chords');
    expect(section.lanes[1].blocks.single.patternId, 'folk');
    expect(section.lanes[2].melodySound, MelodyLaneSound.cleanGuitar);
    expect(
      older.guitarStrumPatterns.single.toJson(),
      project.guitarStrumPatterns.single.toJson(),
    );
  });
}
