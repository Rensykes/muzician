import 'dart:typed_data';

import 'package:dart_midi_pro/dart_midi_pro.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:muzician/models/arrangement_content.dart';
import 'package:muzician/models/songwriter.dart';
import 'package:muzician/schema/rules/midi_import_rules.dart';
import 'package:muzician/schema/rules/songwriter_rules.dart';
import 'package:muzician/schema/rules/writer_note_tracks_import_rules.dart';

// ── Fixtures ────────────────────────────────────────────────────────────────
// Every file is generated here with MidiWriter: no third-party MIDI is
// committed.

typedef _At = (int tick, MidiEvent event);

_At _at(int tick, MidiEvent event) => (tick, event);

_At _note(int tick, int pitch, {int channel = 0}) => _at(
  tick,
  NoteOnEvent()
    ..noteNumber = pitch
    ..channel = channel
    ..velocity = 90,
);

/// A note on and its note off.
List<_At> _noteSpan(int tick, int pitch, int length, {int channel = 0}) => [
  _note(tick, pitch, channel: channel),
  _at(
    tick + length,
    NoteOffEvent()
      ..noteNumber = pitch
      ..channel = channel,
  ),
];

_At _tempo(int tick, int bpm) =>
    _at(tick, SetTempoEvent()..microsecondsPerBeat = 60000000 ~/ bpm);

_At _meter(int tick, int numerator, int denominator) => _at(
  tick,
  TimeSignatureEvent()
    ..numerator = numerator
    ..denominator = denominator,
);

_At _key(int sharps, int scale, {int tick = 0}) => _at(
  tick,
  KeySignatureEvent()
    ..key = sharps
    ..scale = scale,
);

_At _name(String name) => _at(0, TrackNameEvent()..text = name);

_At _marker(int tick, String text) => _at(tick, MarkerEvent()..text = text);

_At _program(int program, {int channel = 0}) => _at(
  0,
  ProgramChangeMidiEvent()
    ..channel = channel
    ..programNumber = program,
);

_At _controller(int controller, int value, {int channel = 0}) => _at(
  0,
  ControllerEvent()
    ..channel = channel
    ..controllerType = controller
    ..value = value,
);

List<MidiEvent> _track(List<_At> events) {
  final sorted = stableSorted(events, (a, b) => a.$1.compareTo(b.$1));
  var previous = 0;
  final out = <MidiEvent>[];
  for (final (tick, event) in sorted) {
    event.deltaTime = tick - previous;
    previous = tick;
    out.add(event);
  }
  out.add(EndOfTrackEvent()..deltaTime = 0);
  return out;
}

Uint8List _midi(
  List<List<_At>> tracks, {
  int ppq = 480,
  int format = 1,
  MidiHeader? header,
}) => Uint8List.fromList(
  MidiWriter().writeMidiToBuffer(
    MidiFile(
      [for (final track in tracks) _track(track)],
      header ??
          MidiHeader(
            format: format,
            numTracks: tracks.length,
            ticksPerBeat: ppq,
          ),
    ),
  ),
);

SongLane _lane(SongwriterProjectSnapshot project, int section, String label) =>
    project.sections[section].lanes.firstWhere((l) => l.label == label);

NotePattern _pattern(SongwriterProjectSnapshot project, SongBlock block) =>
    project.melodyPatterns.firstWhere((p) => p.id == block.patternId);

DrumPattern _drums(SongwriterProjectSnapshot project, SongBlock block) =>
    project.drumPatterns.firstWhere((p) => p.id == block.patternId);

List<(int, int, int)> _notes(
  SongwriterProjectSnapshot project,
  int section,
  String label,
) {
  final lane = _lane(project, section, label);
  if (lane.blocks.isEmpty) return const [];
  return [
    for (final n in _pattern(project, lane.blocks.single).notes)
      (n.midiNote, n.startTick, n.durationTicks),
  ];
}

void main() {
  group('a small file', () {
    // 3/4 at 100 BPM in G major, a melody and a bass track plus a drum
    // channel, PPQ 96 so a quarter is 96 file ticks and 4 Writer ticks.
    final bytes = _midi(ppq: 96, [
      [_tempo(0, 100), _meter(0, 3, 4), _key(1, 0), _name('Song')],
      [
        _name('Lead'),
        _program(29),
        _controller(7, 100),
        _controller(10, 0),
        ..._noteSpan(0, 67, 96),
        ..._noteSpan(96, 69, 48),
        ..._noteSpan(288, 71, 96),
      ],
      [
        _name('Bass'),
        _program(33, channel: 1),
        ..._noteSpan(0, 43, 288, channel: 1),
      ],
      [
        ..._noteSpan(0, 36, 24, channel: 9),
        ..._noteSpan(96, 38, 24, channel: 9),
        ..._noteSpan(144, 42, 24, channel: 9),
      ],
    ]);
    final imported = importMidiFile(bytes, name: 'Small');
    final project = imported.project;

    test('tempo, time signature and key become the project config', () {
      expect(project.name, 'Small');
      expect(project.config.tempo, 100);
      expect(project.config.beatsPerBar, 3);
      expect(project.config.beatUnit, 4);
      expect(project.config.keyRoot, 7);
      expect(project.config.keyScaleName, 'major');
      expect(imported.report.tempoChanges, 0);
      expect(imported.report.timeSignatureChangesDropped, 0);
    });

    test('a minor key maps to its tonic', () {
      final a = importMidiFile(
        _midi([
          [_key(0, 1), ..._noteSpan(0, 60, 480)],
        ]),
      );
      expect(a.project.config.keyRoot, 9);
      expect(a.project.config.keyScaleName, 'minor');
      final dFlatMajor = importMidiFile(
        _midi([
          [_key(-5, 0), ..._noteSpan(0, 60, 480)],
        ]),
      );
      expect(dFlatMajor.project.config.keyRoot, 1);
    });

    test('two note tracks and the drum channel become three lanes', () {
      final section = project.sections.single;
      expect(section.lengthBars, 2);
      expect(section.lanes.map((l) => l.kind), [
        SongLaneKind.melody,
        SongLaneKind.melody,
        SongLaneKind.drum,
      ]);
      expect(section.lanes.map((l) => l.label), ['Lead', 'Bass', 'Drums']);
      expect(imported.report.tracks, 3);
    });

    test('notes land on the Writer grid, 4 ticks per quarter note', () {
      expect(_notes(project, 0, 'Lead'), [(67, 0, 4), (69, 4, 2), (71, 12, 4)]);
      expect(_notes(project, 0, 'Bass'), [(43, 0, 12)]);
      // A 3/4 bar is 12 ticks; the last Lead note ends in bar 2.
      final block = _lane(project, 0, 'Lead').blocks.single;
      expect(block.startBar, 0);
      expect(block.spanBars, 2);
      expect(_pattern(project, block).lengthTicks, 24);
      expect(imported.report.notesQuantized, 0);
    });

    test('the first program picks the sound, CC7 and CC10 the mix', () {
      final lead = _lane(project, 0, 'Lead');
      expect(lead.melodySound, MelodyLaneSound.distortedGuitar);
      expect(lead.volume, closeTo(100 / 127, 1e-9));
      expect(lead.pan, closeTo(-1, 1e-9));
      expect(lead.sourceProgram, 29);
      final bass = _lane(project, 0, 'Bass');
      expect(bass.melodySound, MelodyLaneSound.cleanGuitar);
      expect(bass.sourceProgram, 33);
      expect(_lane(project, 0, 'Drums').sourceProgram, isNull);
    });

    test('channel 10 hits map to the Writer drum lanes', () {
      final drums = _lane(project, 0, 'Drums');
      final pattern = _drums(project, drums.blocks.single);
      List<int> ticks(DrumLaneId id) =>
          pattern.lanes.firstWhere((l) => l.laneId == id).activeTicks;
      expect(ticks(DrumLaneId.kick), [0]);
      expect(ticks(DrumLaneId.snare), [4]);
      expect(ticks(DrumLaneId.closedHiHat), [6]);
      expect(pattern.lengthTicks, 24);
      expect(drums.blocks.single.spanBars, 2);
      expect(imported.report.notes.drumHitsImported, 3);
    });

    test('the project survives a JSON round trip', () {
      final again = SongwriterProjectSnapshot.fromJson(project.toJson());
      expect(again.toJson(), project.toJson());
    });
  });

  group('grid and resolution', () {
    test('PPQ 480 notes on the 16th grid are exact', () {
      final result = importMidiFile(
        _midi([
          [..._noteSpan(0, 60, 480), ..._noteSpan(480, 62, 240)],
        ]),
      );
      expect(_notes(result.project, 0, 'Track 1'), [(60, 0, 4), (62, 4, 2)]);
      expect(result.report.notesQuantized, 0);
    });

    test('off-grid notes are rounded and counted', () {
      final result = importMidiFile(
        _midi([
          [
            // 10 ticks late and 10 short: both round back onto the grid.
            ..._noteSpan(10, 60, 460),
            // A triplet eighth: 160 ticks at PPQ 480 is 1.33 steps.
            ..._noteSpan(480, 62, 160),
            ..._noteSpan(960, 64, 480),
          ],
        ]),
      );
      expect(_notes(result.project, 0, 'Track 1'), [
        (60, 0, 4),
        (62, 4, 1),
        (64, 8, 4),
      ]);
      expect(result.report.notesQuantized, 2);
      expect(result.report.notesTotal, 3);
      expect(
        result.report.losses.join(' '),
        contains('2 of the file\'s 3 notes'),
      );
    });

    test('a very short note keeps one step', () {
      final result = importMidiFile(
        _midi([
          [..._noteSpan(0, 60, 1)],
        ]),
      );
      expect(_notes(result.project, 0, 'Track 1'), [(60, 0, 1)]);
    });

    test('a note never switched off lasts to the end of the track', () {
      final result = importMidiFile(
        _midi([
          [_note(0, 60), _marker(960, 'end')],
        ]),
      );
      expect(_notes(result.project, 0, 'Track 1'), [(60, 0, 8)]);
    });

    test('notes of the same pitch overlapping are cut, repeats merged', () {
      final result = importMidiFile(
        _midi([
          [
            ..._noteSpan(0, 60, 960),
            ..._noteSpan(480, 60, 480),
            ..._noteSpan(960, 62, 480),
            ..._noteSpan(960, 62, 480),
          ],
        ]),
      );
      expect(_notes(result.project, 0, 'Track 1'), [
        (60, 0, 4),
        (60, 4, 4),
        (62, 8, 4),
      ]);
      expect(result.report.notes.repeatedNotesMerged, 1);
      // The first A is cut where the second starts: one shortened note.
      expect(result.report.notes.notesShortened, 1);
    });
  });

  group('tempo and meter', () {
    test('tempo changes are averaged by duration and counted', () {
      // 4 beats at 120 then 4 beats at 60: 8 beats in 6 s = 80 BPM.
      final result = importMidiFile(
        _midi([
          [_tempo(0, 120), _tempo(1920, 60)],
          [..._noteSpan(0, 60, 3840)],
        ]),
      );
      expect(result.project.config.tempo, 80);
      expect(result.report.tempoChanges, 1);
      expect(result.report.losses.first, contains('averag'));
      expect(result.report.losses.first, contains('80 BPM'));
    });

    test('a file with no tempo uses 120 BPM and 4/4', () {
      final result = importMidiFile(
        _midi([
          [..._noteSpan(0, 60, 480)],
        ]),
      );
      expect(result.project.config.tempo, 120);
      expect(result.project.config.beatsPerBar, 4);
      expect(result.project.config.beatUnit, 4);
      expect(result.project.config.keyRoot, isNull);
    });

    test('a tempo outside 20–300 BPM is limited and said so', () {
      final result = importMidiFile(
        _midi([
          [_tempo(0, 400), ..._noteSpan(0, 60, 480)],
        ]),
      );
      expect(result.project.config.tempo, 300);
      expect(result.report.tempoClamped, isTrue);
      expect(result.report.losses.join(' '), contains('20–300'));
    });

    test('later time-signature changes are dropped and counted', () {
      final result = importMidiFile(
        _midi([
          [_meter(0, 6, 8), _meter(1920, 4, 4), _meter(3840, 6, 8)],
          [..._noteSpan(0, 60, 480)],
        ]),
      );
      expect(result.project.config.beatsPerBar, 6);
      expect(result.project.config.beatUnit, 8);
      // Same grid as 4/4: an eighth is 2 steps, a quarter 4.
      expect(result.report.timeSignatureChangesDropped, 1);
      expect(result.report.losses.join(' '), contains('single time signature'));
    });

    test('6/8 keeps 4 steps per quarter note', () {
      final result = importMidiFile(
        _midi([
          [
            _meter(0, 6, 8),
            ..._noteSpan(0, 60, 480),
            ..._noteSpan(1440, 62, 480),
          ],
        ]),
      );
      expect(result.project.config.measureTicks, 12);
      expect(_notes(result.project, 0, 'Track 1'), [(60, 0, 4), (62, 12, 4)]);
      expect(result.project.sections.single.lengthBars, 2);
    });

    test('x/2 is written in quarters and even x/16 in eighths', () {
      final half = importMidiFile(
        _midi([
          [_meter(0, 3, 2), ..._noteSpan(0, 60, 480)],
        ]),
      );
      expect(half.project.config.beatsPerBar, 6);
      expect(half.project.config.beatUnit, 4);
      final sixteenth = importMidiFile(
        _midi([
          [_meter(0, 6, 16), ..._noteSpan(0, 60, 480)],
        ]),
      );
      expect(sixteenth.project.config.beatsPerBar, 3);
      expect(sixteenth.project.config.beatUnit, 8);
    });

    test('a meter with no Writer equivalent falls back to 4/4 with notice', () {
      final result = importMidiFile(
        _midi([
          [_meter(0, 3, 32), ..._noteSpan(0, 60, 480)],
        ]),
      );
      expect(result.project.config.beatsPerBar, 4);
      expect(result.project.config.beatUnit, 4);
      expect(result.report.losses.join(' '), contains('3/32'));
    });
  });

  group('length and sections', () {
    // 4/4, PPQ 480: a bar is 1920 file ticks, 16 Writer ticks.
    List<_At> onePerBar(int bars) => [
      for (var bar = 0; bar < bars; bar++) ..._noteSpan(bar * 1920, 60, 480),
    ];

    test('a song of 32 bars is one section', () {
      final result = importMidiFile(_midi([onePerBar(32)]));
      expect(result.project.sections.map((s) => s.lengthBars), [32]);
      expect(result.project.sections.single.label, 'Imported');
    });

    test('a song of 70 bars becomes sections of 32, 32 and 6 bars', () {
      final result = importMidiFile(_midi([onePerBar(70)]));
      final project = result.project;
      expect(project.sections.map((s) => s.lengthBars), [32, 32, 6]);
      expect(project.sections.map((s) => s.label), [
        'Part 1',
        'Part 2',
        'Part 3',
      ]);
      expect(project.sections.map((s) => s.order), [0, 1, 2]);
      expect(
        {for (final section in project.sections) section.lanes.single.trackId},
        hasLength(1),
        reason: 'one track of the file, one track of the song',
      );

      // One note per bar: counts per section and in total.
      final perSection = [
        for (var s = 0; s < 3; s++) _notes(project, s, 'Track 1'),
      ];
      expect(perSection.map((n) => n.length), [32, 32, 6]);
      expect(perSection.expand((n) => n).length, 70);
      for (final notes in perSection) {
        for (var bar = 0; bar < notes.length; bar++) {
          expect(notes[bar], (60, bar * 16, 4));
        }
      }
      for (var s = 0; s < 3; s++) {
        final block = _lane(project, s, 'Track 1').blocks.single;
        expect(block.spanBars, project.sections[s].lengthBars);
        expect(block.spanBars, lessThanOrEqualTo(melodyMaxBars));
        expect(
          _pattern(project, block).lengthTicks,
          project.sections[s].lengthBars * 16,
        );
      }
      expect(result.report.notes.sectionCount, 3);
      expect(result.report.notes.barsImported, 70);
    });

    test('a note held across a section boundary is split in two', () {
      // From the last beat of bar 32 (index 31) for two beats.
      final result = importMidiFile(
        _midi([
          [
            ..._noteSpan(31 * 1920 + 1440, 64, 960),
            ..._noteSpan(40 * 1920, 60, 480),
          ],
        ]),
      );
      final project = result.project;
      expect(project.sections.map((s) => s.lengthBars), [32, 9]);
      expect(_notes(project, 0, 'Track 1'), [(64, 31 * 16 + 12, 4)]);
      expect(_notes(project, 1, 'Track 1'), [(64, 0, 4), (60, 8 * 16, 4)]);
      expect(result.report.notes.notesSplitAtSections, 1);
      expect(result.report.notes.notesImported, 3);
    });

    test('markers name sections and split the song at the nearest bar', () {
      final result = importMidiFile(
        _midi([
          [
            _marker(0, 'Intro'),
            _marker(4 * 1920 - 20, 'Verse'),
            _marker(8 * 1920, ' Chorus  '),
            _marker(8 * 1920, 'ignored'),
            _marker(20 * 1920, 'after the end'),
          ],
          onePerBar(12),
        ]),
      );
      final sections = result.project.sections;
      expect(sections.map((s) => s.label), ['Intro', 'Verse', 'Chorus']);
      expect(sections.map((s) => s.lengthBars), [4, 4, 4]);
      expect(_notes(result.project, 2, 'Track 2').map((n) => n.$2), [
        0,
        16,
        32,
        48,
      ]);
    });

    test('a long marked segment continues as "(2)" parts', () {
      final result = importMidiFile(
        _midi([
          [_marker(0, 'Jam'), _marker(40 * 1920, 'Outro')],
          onePerBar(45),
        ]),
      );
      expect(result.project.sections.map((s) => s.label), [
        'Jam',
        'Jam (2)',
        'Outro',
      ]);
      expect(result.project.sections.map((s) => s.lengthBars), [32, 8, 5]);
    });

    test('a song past 256 bars is cut and the cut is reported', () {
      final result = importMidiFile(_midi([onePerBar(260)]));
      expect(result.project.sections.length, 8);
      expect(
        result.project.sections.fold<int>(0, (sum, s) => sum + s.lengthBars),
        writerImportMaxBars,
      );
      expect(result.report.notes.barsTruncated, 4);
      expect(result.report.notes.notesPastLimitDropped, 4);
      expect(result.report.losses.join(' '), contains('cut to 256 bars'));
    });

    test('a sub-bar file is one section of one bar', () {
      final result = importMidiFile(
        _midi([
          [..._noteSpan(0, 60, 240), ..._noteSpan(240, 62, 240)],
        ]),
      );
      final section = result.project.sections.single;
      expect(section.lengthBars, 1);
      expect(_lane(result.project, 0, 'Track 1').blocks.single.spanBars, 1);
      expect(_notes(result.project, 0, 'Track 1'), [(60, 0, 2), (62, 2, 2)]);
    });

    test('a long drum track is cut with its section', () {
      final result = importMidiFile(
        _midi([
          [
            for (var bar = 0; bar < 40; bar++)
              ..._noteSpan(bar * 1920, 36, 100, channel: 9),
          ],
        ]),
      );
      final project = result.project;
      expect(project.sections.map((s) => s.lengthBars), [32, 8]);
      for (var s = 0; s < 2; s++) {
        final pattern = _drums(
          project,
          _lane(project, s, 'Drums').blocks.single,
        );
        expect(pattern.lengthTicks, project.sections[s].lengthBars * 16);
        expect(
          pattern.lanes
              .firstWhere((l) => l.laneId == DrumLaneId.kick)
              .activeTicks,
          [
            for (var bar = 0; bar < project.sections[s].lengthBars; bar++)
              bar * 16,
          ],
        );
      }
    });
  });

  group('pitch range and drum map', () {
    test('notes outside the Roll range are dropped and counted', () {
      final result = importMidiFile(
        _midi([
          [
            ..._noteSpan(0, 10, 480),
            ..._noteSpan(0, 21, 480),
            ..._noteSpan(480, 108, 480),
            ..._noteSpan(960, 120, 480),
          ],
        ]),
      );
      expect(_notes(result.project, 0, 'Track 1').map((n) => n.$1), [21, 108]);
      expect(result.report.notes.outOfRangeNotesDropped, 2);
      expect(result.report.losses.join(' '), contains('2 notes were outside'));
    });

    test('the pattern pitch range widens to show every note', () {
      final result = importMidiFile(
        _midi([
          [..._noteSpan(0, 30, 480), ..._noteSpan(480, 100, 480)],
        ]),
      );
      final pattern = result.project.melodyPatterns.single;
      expect(pattern.pitchRangeStart, 24);
      expect(pattern.pitchRangeEnd, 107);
      final narrow = importMidiFile(
        _midi([
          [..._noteSpan(0, 60, 480)],
        ]),
      ).project.melodyPatterns.single;
      expect([narrow.pitchRangeStart, narrow.pitchRangeEnd], [48, 84]);
    });

    test('GM drum notes map onto the 8 lanes, the rest is counted', () {
      // kick, snare, closed/open hat, clap, low/high tom, crash, then ride,
      // cowbell and a rim that have no Writer lane.
      const hits = {
        35: DrumLaneId.kick,
        36: DrumLaneId.kick,
        37: DrumLaneId.snare,
        38: DrumLaneId.snare,
        40: DrumLaneId.snare,
        39: DrumLaneId.clap,
        42: DrumLaneId.closedHiHat,
        44: DrumLaneId.closedHiHat,
        46: DrumLaneId.openHiHat,
        41: DrumLaneId.lowTom,
        43: DrumLaneId.lowTom,
        45: DrumLaneId.lowTom,
        47: DrumLaneId.highTom,
        48: DrumLaneId.highTom,
        50: DrumLaneId.highTom,
        49: DrumLaneId.crash,
        57: DrumLaneId.crash,
      };
      final notes = hits.keys.toList();
      final result = importMidiFile(
        _midi([
          [
            for (var i = 0; i < notes.length; i++)
              ..._noteSpan(i * 120, notes[i], 60, channel: 9),
            ..._noteSpan(0, 51, 60, channel: 9),
            ..._noteSpan(120, 56, 60, channel: 9),
            ..._noteSpan(240, 59, 60, channel: 9),
          ],
        ]),
      );
      final pattern = result.project.drumPatterns.single;
      for (var i = 0; i < notes.length; i++) {
        final lane = pattern.lanes.firstWhere(
          (l) => l.laneId == hits[notes[i]],
        );
        expect(lane.activeTicks, contains(i), reason: 'GM note ${notes[i]}');
      }
      expect(result.report.notes.drumNotesDropped, 3);
      expect(result.report.notes.drumHitsImported, notes.length);
      expect(result.report.losses.join(' '), contains('3 drum notes have no'));
    });

    test('a drums-only file has a drum lane and no melody lane', () {
      final result = importMidiFile(
        _midi([
          [..._noteSpan(0, 36, 100, channel: 9)],
        ]),
      );
      expect(result.project.sections.single.lanes.map((l) => l.kind), [
        SongLaneKind.drum,
      ]);
      expect(result.project.melodyPatterns, isEmpty);
    });
  });

  group('lane labels', () {
    test('track names label lanes; unnamed tracks are numbered', () {
      final result = importMidiFile(
        _midi([
          [_tempo(0, 90)],
          [_name('Piano'), ..._noteSpan(0, 60, 480)],
          [..._noteSpan(0, 64, 480)],
        ]),
      );
      expect(result.project.sections.single.lanes.map((l) => l.label), [
        'Piano',
        'Track 3',
      ]);
    });

    test('a track with several channels is told apart by instrument', () {
      final result = importMidiFile(
        _midi([
          [
            _name('Band'),
            _program(0),
            _program(33, channel: 1),
            ..._noteSpan(0, 60, 480),
            ..._noteSpan(0, 40, 480, channel: 1),
          ],
        ]),
      );
      expect(result.project.sections.single.lanes.map((l) => l.label), [
        'Band · Piano',
        'Band · Bass',
      ]);
    });

    test('guitar programs choose the guitar sounds', () {
      MelodyLaneSound? soundFor(int program) => importMidiFile(
        _midi([
          [_program(program), ..._noteSpan(0, 60, 480)],
        ]),
      ).project.sections.single.lanes.single.melodySound;
      expect(soundFor(25), MelodyLaneSound.cleanGuitar);
      expect(soundFor(27), MelodyLaneSound.cleanGuitar);
      expect(soundFor(30), MelodyLaneSound.distortedGuitar);
      expect(soundFor(0), MelodyLaneSound.piano);
      expect(soundFor(56), MelodyLaneSound.piano);
    });

    test('a channel that names no program keeps none', () {
      final lane = importMidiFile(_midi([_noteSpan(0, 60, 480)]))
          .project
          .sections
          .single
          .lanes
          .single;
      expect(lane.melodySound, MelodyLaneSound.piano);
      expect(lane.sourceProgram, isNull);
    });
  });

  group('refusals', () {
    MidiImportException refusal(List<int> bytes) {
      try {
        importMidiFile(bytes);
      } on MidiImportException catch (error) {
        return error;
      }
      fail('Expected a MidiImportException.');
    }

    test('an empty file', () {
      expect(refusal(const []).message, 'This file is empty.');
    });

    test('a file that is not MIDI', () {
      expect(
        refusal('{"format":"muzician-exchange"}'.codeUnits).message,
        contains('not a Standard MIDI file'),
      );
    });

    test('a bad MTrk chunk', () {
      final good = _midi([
        [..._noteSpan(0, 60, 480)],
      ]);
      final bad = Uint8List.fromList(good)..setRange(14, 18, 'XXXX'.codeUnits);
      expect(refusal(bad).message, contains('MTrk'));
    });

    test('a truncated file', () {
      final good = _midi([
        [..._noteSpan(0, 60, 480), ..._noteSpan(480, 62, 480)],
      ]);
      final cut = good.sublist(0, good.length - 7);
      expect(refusal(cut).message, contains('damaged or truncated'));
      expect(refusal(good.sublist(0, 10)).message, contains('damaged'));
    });

    test('SMPTE timing', () {
      final smpte = _midi(
        [
          [..._noteSpan(0, 60, 40)],
        ],
        header: MidiHeader(
          format: 1,
          numTracks: 1,
          framesPerSecond: 25,
          ticksPerFrame: 40,
        ),
      );
      expect(refusal(smpte).message, contains('SMPTE'));
    });

    test('format 2', () {
      final format2 = _midi([
        [..._noteSpan(0, 60, 480)],
      ], format: 2);
      expect(refusal(format2).message, contains('format 2'));
    });

    test('a file with no notes', () {
      final tempoOnly = _midi([
        [_tempo(0, 100), _meter(0, 4, 4)],
      ]);
      expect(refusal(tempoOnly).message, 'This MIDI file contains no notes.');
    });

    test('a file with only notes the Writer cannot hold', () {
      final tooHigh = _midi([
        [..._noteSpan(0, 120, 480), ..._noteSpan(0, 56, 480, channel: 9)],
      ]);
      expect(refusal(tooHigh).message, contains('no notes the Writer can'));
    });
  });

  test('the loss list ends with the chord and controller notes', () {
    final result = importMidiFile(
      _midi([
        [..._noteSpan(0, 60, 480)],
      ]),
    );
    expect(result.report.losses, hasLength(2));
    expect(result.report.losses.first, contains('No chords were detected'));
    expect(result.report.losses.first, contains('no chord track'));
    expect(result.report.losses.last, contains('Velocity'));
    expect(
      result.report.headline,
      '1 of the file\'s 1 note imported, in 1 track, 1 bar over 1 section.',
    );
  });

  group('review fixes', () {
    List<_At> onePerBar(int bars) => [
      for (var bar = 0; bar < bars; bar++) ..._noteSpan(bar * 1920, 60, 480),
    ];

    test('a marker on every bar cannot make more than 32 sections', () {
      final result = importMidiFile(
        _midi([
          [for (var bar = 1; bar < 60; bar++) _marker(bar * 1920, 'M$bar')],
          onePerBar(100),
        ]),
      );
      final sections = result.project.sections;
      expect(sections.length, lessThanOrEqualTo(writerImportMaxSections));
      expect(result.report.notes.sectionCount, sections.length);
      expect(result.report.notes.markersIgnored, greaterThan(0));
      expect(sections.fold<int>(0, (sum, s) => sum + s.lengthBars), 100);
      expect(sections.every((s) => s.lengthBars <= melodyMaxBars), isTrue);
      // The first markers are the ones kept, in time order.
      expect(sections.first.label, 'Part 1');
      expect(sections[1].label, 'M1');
      expect(
        result.report.losses.join(' '),
        contains('${result.report.notes.markersIgnored} markers were ignored'),
      );
      // Every note still lands in exactly one section.
      expect([
        for (var i = 0; i < sections.length; i++)
          ..._notes(result.project, i, 'Track 2'),
      ], hasLength(100));
    });

    test('a file with few markers ignores none', () {
      final result = importMidiFile(
        _midi([
          [_marker(0, 'A'), _marker(1920 * 4, 'B')],
          onePerBar(8),
        ]),
      );
      expect(result.report.notes.markersIgnored, 0);
      expect(result.project.sections.map((s) => s.label), ['A', 'B']);
    });

    test('the meter is the first by time, not by track order', () {
      final result = importMidiFile(
        _midi([
          [_meter(1920, 3, 4)], // first track, but later in time
          [_meter(0, 6, 8), ..._noteSpan(0, 60, 480)],
        ]),
      );
      expect(result.project.config.beatsPerBar, 6);
      expect(result.project.config.beatUnit, 8);
      expect(result.report.timeSignatureChangesDropped, 1);
    });

    test('a first time signature after tick 0 still sets the meter', () {
      final result = importMidiFile(
        _midi([
          [_meter(1920, 3, 4), ..._noteSpan(0, 60, 480)],
        ]),
      );
      expect(result.project.config.beatsPerBar, 3);
      expect(result.report.timeSignatureChangesDropped, 0);
    });

    test('coinciding drum hits are merged and counted', () {
      final result = importMidiFile(
        _midi([
          [
            ..._noteSpan(0, 35, 60, channel: 9),
            ..._noteSpan(0, 36, 60, channel: 9), // kick twice on one tick
            ..._noteSpan(20, 36, 60, channel: 9), // same step after rounding
            ..._noteSpan(480, 38, 60, channel: 9),
          ],
        ]),
      );
      expect(result.report.notes.repeatedNotesMerged, 2);
      expect(result.report.notes.drumHitsImported, 2);
      expect(result.report.notesTotal, 4);
      expect(result.report.notesKept, 2);
      expect(
        result.report.losses.join(' '),
        contains('2 notes or drum hits fell on the same step'),
      );
    });

    test('a channel volume of 0 before the first note is ignored', () {
      final result = importMidiFile(
        _midi([
          [
            _controller(7, 0),
            _controller(7, 64),
            _controller(7, 127),
            ..._noteSpan(0, 60, 480),
          ],
          [_controller(7, 0), ..._noteSpan(0, 62, 480, channel: 1)],
        ]),
      );
      final lanes = result.project.sections.single.lanes;
      expect(lanes[0].volume, closeTo(64 / 127, 1e-9));
      // Only a 0: the lane keeps full volume rather than import muted.
      expect(lanes[1].volume, 1.0);
    });

    test('ties keep the file order, so the same file gives the same notes', () {
      // Two notes of one pitch on one tick: the first one given is kept.
      const config = SongwriterConfig(tempo: 120, beatsPerBar: 4, beatUnit: 4);
      for (final swapped in [false, true]) {
        final long = ImportedNote(midi: 60, startTick: 0, durationTicks: 8);
        final short = ImportedNote(midi: 60, startTick: 0, durationTicks: 2);
        final built = buildWriterProjectFromNoteTracks(
          name: 'Ties',
          config: config,
          tracks: [
            ImportedNoteTrack(
              label: 'T',
              notes: swapped ? [short, long] : [long, short],
            ),
          ],
        );
        expect(built.report.repeatedNotesMerged, 1);
        expect(
          built.project.melodyPatterns.single.notes.single.durationTicks,
          swapped ? 2 : 8,
        );
      }
      expect(
        stableSorted([
          (1, 'a'),
          (0, 'b'),
          (1, 'c'),
          (0, 'd'),
        ], (a, b) => a.$1.compareTo(b.$1)),
        [(0, 'b'), (0, 'd'), (1, 'a'), (1, 'c')],
      );
      // Two markers on one tick: the first in the file names the section.
      final marked = importMidiFile(
        _midi([
          [_marker(0, 'First'), _marker(0, 'Second'), ..._noteSpan(0, 60, 480)],
        ]),
      );
      expect(marked.project.sections.single.label, 'First');
    });

    test('a note running past 256 bars is shortened and counted', () {
      final result = importMidiFile(
        _midi([
          [..._noteSpan(255 * 1920, 60, 3 * 1920), ...onePerBar(10)],
        ]),
      );
      expect(result.report.notes.notesShortened, 1);
      expect(result.report.notes.barsTruncated, 2);
      expect(_notes(result.project, 7, 'Track 1').last, (60, 31 * 16, 16));
      expect(result.report.losses.join(' '), contains('1 note was cut short'));
      expect(result.report.losses.join(' '), contains('end of the imported'));
    });

    test('later key changes are ignored and counted', () {
      final result = importMidiFile(
        _midi([
          [
            _key(1, 0),
            _key(2, 0, tick: 1920),
            _key(1, 0, tick: 3840), // back to the first key: no change
            ..._noteSpan(0, 60, 480),
          ],
        ]),
      );
      expect(result.project.config.keyRoot, 7);
      expect(result.report.keyChangesDropped, 1);
      expect(
        result.report.losses.join(' '),
        contains('1 later key-signature change was ignored'),
      );
    });

    test('x/2 and x/16 rewrites are explained in words', () {
      final half = importMidiFile(
        _midi([
          [_meter(0, 3, 2), ..._noteSpan(0, 60, 480)],
        ]),
      );
      expect(
        half.report.losses.join(' '),
        contains(
          'The file\'s 3/2 is counted in quarter notes: the project is in 6/4',
        ),
      );
      final sixteenth = importMidiFile(
        _midi([
          [_meter(0, 6, 16), ..._noteSpan(0, 60, 480)],
        ]),
      );
      expect(
        sixteenth.report.losses.join(' '),
        contains('6/16 is counted in eighth notes: the project is in 3/8'),
      );
    });

    test('a meter change is still reported next to the 4/4 fallback', () {
      final result = importMidiFile(
        _midi([
          [_meter(0, 3, 32), _meter(1920, 4, 4), ..._noteSpan(0, 60, 480)],
        ]),
      );
      final text = result.report.losses.join(' ');
      expect(text, contains('3/32 is not supported'));
      expect(text, contains('1 later time-signature change was ignored'));
    });

    test('every note of the file is accounted for', () {
      // One of each fate: kept, split at a section, out of range, no drum
      // lane, repeated on a step, merged drum hits, past the 256-bar limit.
      final result = importMidiFile(
        _midi([
          [
            ..._noteSpan(31 * 1920 + 1440, 64, 960), // split at bar 32
            ..._noteSpan(0, 10, 480), // out of range
            ..._noteSpan(0, 60, 480),
            ..._noteSpan(0, 60, 240), // repeated
            ..._noteSpan(300 * 1920, 62, 480), // past the limit
            ..._noteSpan(0, 36, 60, channel: 9),
            ..._noteSpan(0, 35, 60, channel: 9), // merged
            ..._noteSpan(0, 51, 60, channel: 9), // ride: no lane
          ],
        ]),
      );
      final r = result.report;
      expect(r.notesTotal, 8);
      expect(r.notes.notesSplitAtSections, 1);
      expect(r.notes.outOfRangeNotesDropped, 1);
      expect(r.notes.repeatedNotesMerged, 2);
      expect(r.notes.drumNotesDropped, 1);
      expect(r.notes.notesPastLimitDropped, 1);
      expect(r.notesKept, 3);
      expect(
        r.notesKept,
        r.notes.notesImported -
            r.notes.notesSplitAtSections +
            r.notes.drumHitsImported,
      );
      expect(r.headline, startsWith('3 of the file\'s 8 notes imported'));
    });
  });
}
