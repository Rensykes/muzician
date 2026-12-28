import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:muzician/models/arrangement_content.dart' show NotePatternNote;
import 'package:muzician/models/guitar_sound.dart' show GuitarTone;
import 'package:muzician/models/harmony_lane_instrument.dart';
import 'package:muzician/models/save_system.dart';
import 'package:muzician/models/songwriter.dart';
import 'package:muzician/schema/rules/piano_roll_playback_rules.dart'
    show tickDuration;
import 'package:muzician/schema/rules/songwriter_playback_rules.dart';

/// Songs saved before tracks had a sound and a rhythm of their own, with the
/// events and voices the app played for them at that time (commit 1326674).
/// The fixture is a recording: never regenerate it to make this test pass.
const _fixture = 'test/fixtures/writer_playback_before_track_sound.json';

List<String> describeEvents(List<SongwriterPlaybackEvent> events) => [
  for (final event in events) ...[
    for (final g in event.noteGroups)
      '${event.tick} chord ${g.volume} ${g.pan} '
          '${g.isGuitar ? 'guitar' : 'piano'} ${g.midiNotes.join(',')}',
    for (final g in event.sequencedNoteGroups)
      '${event.tick} notes ${g.volume} ${g.pan} '
          '${g.isGuitar ? 'guitar' : 'piano'} ${g.guitarTone?.name} '
          '${g.notes.map(_note).join(' ')}',
    for (final g in event.strokeGroups)
      '${event.tick} stroke ${g.volume} ${g.pan} '
          '${g.notes.map(_note).join(' ')}',
    for (final g in event.drumGroups)
      '${event.tick} drums ${g.volume} ${g.pan} '
          '${g.drumLanes.map((lane) => lane.name).join(',')}',
  ],
];

String _note(NotePatternNote n) =>
    '${n.id}:${n.midiNote}@${n.startTick}+${n.durationTicks}'
    '/${n.onsetOffsetMs}/${n.durationOffsetMs}';

List<String> describeVoices(
  List<SongwriterPlaybackEvent> events,
  SongwriterConfig config,
  GuitarTone tone,
) {
  final plan = playbackVoicePlan(
    events,
    tickDuration: tickDuration(config.tempo),
    measureTicks: config.measureTicks,
    startTick: 0,
    endTick: 1 << 30,
    metronome: true,
    defaultGuitarTone: tone,
  );
  return [
    'peak ${plan.peakSequencedVoices}',
    for (final voice in plan.voices) '${voice.cacheKey}',
  ];
}

void main() {
  final songs = (jsonDecode(File(_fixture).readAsStringSync()) as List)
      .cast<Map<String, dynamic>>();

  for (final song in songs) {
    group(song['name'] as String, () {
      final project = InstrumentSnapshot.fromJson(
        song['project'] as Map<String, dynamic>,
      ) as SongwriterProjectSnapshot;
      for (final instrument in HarmonyLaneInstrument.values) {
        final expected =
            (song['played'] as Map<String, dynamic>)[instrument.name]
                as Map<String, dynamic>;
        final events = flattenPlaybackEvents(
          project,
          const [],
          projectDefaultHarmonyInstrument: instrument,
        );

        test('plays the same events with a ${instrument.name} default', () {
          expect(describeEvents(events), expected['events']);
        });

        for (final tone in GuitarTone.values) {
          test('prepares the same ${tone.name} voices with a '
              '${instrument.name} default', () {
            expect(
              describeVoices(events, project.config, tone),
              expected[tone.name],
            );
          });
        }
      }
    });
  }
}
