import 'package:flutter_test/flutter_test.dart';
import 'package:muzician/models/harmony_lane_instrument.dart';
import 'package:muzician/models/songwriter.dart';
import 'package:muzician/schema/rules/writer_note_tracks_import_rules.dart';

// The shared step is also exercised through the MIDI and Guitar Pro readers;
// these tests cover what only the Guitar Pro reader asks of it: fretboard
// positions on notes, and repeats.

const _config = SongwriterConfig(tempo: 100, beatsPerBar: 4, beatUnit: 4);

ImportedNote _note(
  int midi,
  int bar,
  int tick, {
  int length = 4,
  FretboardNotePosition? position,
}) => ImportedNote(
  midi: midi,
  startTick: bar * _config.measureTicks + tick,
  durationTicks: length,
  position: position,
);

WriterNoteTracksImport _build(
  List<ImportedNote> notes, {
  List<ImportedMarker> markers = const [],
  List<ImportedRepeat> repeats = const [],
}) => buildWriterProjectFromNoteTracks(
  name: 'T',
  config: _config,
  tracks: [ImportedNoteTrack(label: 'Lead', notes: notes)],
  markers: markers,
  repeats: repeats,
);

void main() {
  group('fretboard positions', () {
    test('a note with a position fills the lane\'s fretboard performance', () {
      final built = _build([
        _note(
          64,
          0,
          0,
          position: const FretboardNotePosition(stringIndex: 0, fret: 0),
        ),
        _note(60, 0, 4), // no position: absent from the map, not 0/0
      ]);
      final project = built.project;
      final pattern = project.melodyPatterns.single;
      final performance = project.melodyPerformancesByPatternId[pattern.id]!;
      expect(performance.instrument, HarmonyLaneInstrument.fretboard);
      final withPosition = pattern.notes.firstWhere((n) => n.midiNote == 64);
      final without = pattern.notes.firstWhere((n) => n.midiNote == 60);
      expect(performance.fretboardPositionsByNoteId, {
        withPosition.id: isA<FretboardNotePosition>(),
      });
      expect(
        performance.fretboardPositionsByNoteId.containsKey(without.id),
        isFalse,
      );
      expect(built.report.fretboardNotesImported, 1);
    });

    test('no position anywhere: no performance at all', () {
      final built = _build([_note(60, 0, 0)]);
      expect(built.project.melodyPerformancesByPatternId, isEmpty);
      expect(built.report.fretboardNotesImported, 0);
    });

    test(
      'a note cut at a section boundary keeps its position in both parts',
      () {
        const position = FretboardNotePosition(stringIndex: 2, fret: 5);
        final built = _build(
          [
            _note(
              60,
              30,
              0,
              length: 3 * _config.measureTicks,
              position: position,
            ),
          ],
          markers: [ImportedMarker(tick: 32 * _config.measureTicks, name: 'B')],
        );
        expect(built.project.sections, hasLength(2));
        expect(built.report.notesSplitAtSections, 1);
        expect(built.project.melodyPerformancesByPatternId, hasLength(2));
        for (final performance
            in built.project.melodyPerformancesByPatternId.values) {
          final only = performance.fretboardPositionsByNoteId.values.single;
          expect((only.stringIndex, only.fret), (2, 5));
        }
        expect(built.report.fretboardNotesImported, 2);
      },
    );

    test(
      'a note shortened by the same pitch starting again keeps its position',
      () {
        const position = FretboardNotePosition(stringIndex: 1, fret: 3);
        final built = _build([
          _note(60, 0, 0, length: 8, position: position),
          _note(60, 0, 4, length: 4, position: position),
        ]);
        final pattern = built.project.melodyPatterns.single;
        expect([for (final n in pattern.notes) n.durationTicks], [4, 4]);
        expect(built.report.notesShortened, 1);
        final performance =
            built.project.melodyPerformancesByPatternId[pattern.id]!;
        expect(performance.fretboardPositionsByNoteId, hasLength(2));
      },
    );
  });

  group('repeats', () {
    List<ImportedNote> bars(int n) => [
      for (var i = 0; i < n; i++) _note(60, i, 0),
    ];

    test('a repeat that is exactly one section becomes its repeat count', () {
      final built = _build(
        bars(8),
        repeats: const [ImportedRepeat(startBar: 2, endBar: 6, count: 3)],
      );
      expect([for (final s in built.project.sections) s.lengthBars], [2, 4, 2]);
      expect([for (final s in built.project.sections) s.repeat], [1, 3, 1]);
      expect(built.report.repeatsKept, 1);
      expect(built.report.repeatsNotKept, 0);
    });

    test('a repeat from the first bar to the last needs no extra section', () {
      final built = _build(
        bars(4),
        repeats: const [ImportedRepeat(startBar: 0, endBar: 4, count: 2)],
      );
      expect(built.project.sections, hasLength(1));
      expect(built.project.sections.single.repeat, 2);
    });

    test('a marker inside the repeat splits it: not kept, and counted', () {
      final built = _build(
        bars(8),
        markers: [ImportedMarker(tick: 4 * _config.measureTicks, name: 'Mid')],
        repeats: const [ImportedRepeat(startBar: 2, endBar: 6, count: 2)],
      );
      expect(built.project.sections.every((s) => s.repeat == 1), isTrue);
      expect(built.report.repeatsKept, 0);
      expect(built.report.repeatsNotKept, 1);
    });

    test('a repeat longer than a section, or counted once, is not kept', () {
      final built = _build(
        bars(40),
        repeats: const [
          ImportedRepeat(startBar: 0, endBar: 40, count: 2),
          ImportedRepeat(startBar: 2, endBar: 4, count: 1),
        ],
      );
      expect(built.project.sections.every((s) => s.repeat == 1), isTrue);
      expect(built.report.repeatsNotKept, 2);
    });

    test('repeat boundaries count against the section limit', () {
      final repeats = [
        for (var i = 0; i < 40; i++)
          ImportedRepeat(startBar: i * 2, endBar: i * 2 + 2, count: 2),
      ];
      final built = _build(bars(80), repeats: repeats);
      expect(
        built.project.sections.length,
        lessThanOrEqualTo(writerImportMaxSections),
      );
      expect(built.report.repeatsKept + built.report.repeatsNotKept, 40);
      expect(built.report.repeatsNotKept, greaterThan(0));
    });
  });

  test('the shared helpers resolve meter, key and sound', () {
    final meter = resolveWriterMeter([(0, 6, 8), (960, 3, 4)]);
    expect((meter.beats, meter.unit, meter.changesDropped), (6, 8, 1));
    expect(writerKeyFromSignature(-1, 0), const WriterKey(5, 'major'));
    expect(writerKeyFromSignature(0, 1), const WriterKey(9, 'minor'));
    expect(writerKeyFromSignature(8, 0), isNull);
    expect(writerSoundForGmProgram(29), MelodyLaneSound.distortedGuitar);
    expect(writerSoundForGmProgram(25), MelodyLaneSound.cleanGuitar);
    // Basses, acoustic to synth, are plucked strings.
    for (var program = 31; program < 40; program++) {
      expect(writerSoundForGmProgram(program), MelodyLaneSound.cleanGuitar);
    }
    expect(writerSoundForGmProgram(40), MelodyLaneSound.piano);
    expect(writerSoundForGmProgram(null), MelodyLaneSound.piano);
    expect(clipWriterLabel('  a   b  '), 'a b');
    expect(clipWriterLabel('x' * 60).length, 40);
  });
}
