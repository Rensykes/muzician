import 'package:flutter_test/flutter_test.dart';

import 'package:muzician/models/fretboard.dart';
import 'package:muzician/models/save_system.dart';
import 'package:muzician/schema/rules/songwriter_chord_preview_rules.dart';

FretboardSnapshot _shape(
  List<(int, int)> cells, {
  TuningName tuning = TuningName.standard,
  int capo = 0,
}) => FretboardSnapshot(
  tuning: tuning,
  numFrets: 15,
  capo: capo,
  selectedCells: [
    for (final (string, fret) in cells)
      FretCoordinate(stringIndex: string, fret: fret, noteName: ''),
  ],
  selectedNotes: const [],
  viewMode: FretboardViewMode.exact,
);

void main() {
  group('fretboardPreviewShapes', () {
    test('the bar shape comes first and is not repeated', () {
      // A C major barre at the third fret, A-string root.
      final native = _shape([(0, 3), (1, 5), (2, 5), (3, 5), (4, 3)]);
      final shapes = fretboardPreviewShapes(
        native: native,
        root: 'C',
        quality: '',
        tuning: TuningName.dropD,
        capo: 2,
        numFrets: 15,
      );

      expect(shapes.first.fromBar, isTrue);
      expect(shapes.first.voicing.positions, [3, 5, 5, 5, 3, null]);
      // The bar shape plus the most common alternatives, not every shape.
      expect(shapes, hasLength(1 + kChordPreviewMaxFretboardAlternatives));
      expect(shapes.first.voicing.baseFret, 3);
      // Alternatives use the bar's own tuning and capo, not the Fretboard's.
      expect(shapes.skip(1).map((s) => s.tuning).toSet(), {
        TuningName.standard,
      });
      expect(shapes.skip(1).map((s) => s.capo).toSet(), {0});
      expect(shapes.skip(1).any((s) => s.fromBar), isFalse);
      expect(
        shapes.where((s) => s.voicing.positions.join(',') == '3,5,5,5,3,null'),
        hasLength(1),
      );
    });

    test('without a bar shape the common open chord leads', () {
      final shapes = fretboardPreviewShapes(
        root: 'C',
        quality: '',
        tuning: TuningName.standard,
        capo: 0,
        numFrets: 15,
      );

      expect(shapes, isNotEmpty);
      expect(shapes.first.fromBar, isFalse);
      expect(shapes.first.voicing.positions, [0, 1, 0, 2, 3, null]);
      expect(shapes, hasLength(kChordPreviewMaxFretboardAlternatives));
    });

    test('flat roots resolve like their sharp spelling', () {
      final flat = fretboardPreviewShapes(
        root: 'Bb',
        quality: 'm',
        tuning: TuningName.standard,
        capo: 0,
        numFrets: 12,
      );
      final sharp = fretboardPreviewShapes(
        root: 'A#',
        quality: 'm',
        tuning: TuningName.standard,
        capo: 0,
        numFrets: 12,
      );

      expect(flat, isNotEmpty);
      expect(
        flat.map((s) => s.voicing.positions.join(',')),
        sharp.map((s) => s.voicing.positions.join(',')),
      );
    });

    test('exact Harmony shows only its own shape', () {
      final shapes = fretboardPreviewShapes(
        native: _shape([(1, 1), (2, 2)]),
        tuning: TuningName.standard,
        capo: 0,
        numFrets: 15,
      );

      expect(shapes, hasLength(1));
      expect(shapes.single.voicing.positions, [null, 1, 2, null, null, null]);
    });

    test('nothing to show without a shape or a known chord', () {
      expect(
        fretboardPreviewShapes(
          root: 'C',
          quality: 'not-a-quality',
          tuning: TuningName.standard,
          capo: 0,
          numFrets: 15,
        ),
        isEmpty,
      );
      expect(
        fretboardPreviewShapes(
          native: _shape(const []),
          tuning: TuningName.standard,
          capo: 0,
          numFrets: 15,
        ),
        isEmpty,
      );
    });
  });

  test('fretboardPreviewLabels names each played string by degree', () {
    final shape = fretboardPreviewShapes(
      native: _shape([(0, 0), (1, 1), (2, 0), (3, 2), (4, 3)]),
      tuning: TuningName.standard,
      capo: 0,
      numFrets: 15,
    ).single;

    expect(fretboardPreviewLabels(shape, root: 'C', quality: ''), [
      '3',
      'R',
      '5',
      '3',
      'R',
      null,
    ]);
    expect(fretboardPreviewLabels(shape), isNull);
  });

  group('pianoPreviewShapes', () {
    test('the bar pitches come first, then compact inversions', () {
      final shapes = pianoPreviewShapes(
        barMidis: const [67, 60, 64],
        root: 'C',
        quality: '',
      );

      expect(shapes.first.fromBar, isTrue);
      expect(shapes.first.midis, [60, 64, 67]);
      final alternatives = shapes.skip(1).map((s) => s.midis).toList();
      // The bar's own voicing is not repeated.
      expect(alternatives, isNot(contains(equals([60, 64, 67]))));
      expect(alternatives, contains(equals([48, 52, 55])));
      expect(alternatives, contains(equals([52, 55, 60])));
      expect(alternatives, contains(equals([55, 60, 64])));
      // One voicing per inversion and bass note, all inside C3–B5.
      final keys = shapes.skip(1).map((s) => '${s.inversion}:${s.midis.first}');
      expect(keys.toSet(), hasLength(keys.length));
      for (final midi in shapes.skip(1).expand((s) => s.midis)) {
        expect(midi, inInclusiveRange(48, 83));
      }
    });

    test('exact Harmony shows only its own pitches', () {
      final shapes = pianoPreviewShapes(barMidis: const [62, 66]);
      expect(shapes, hasLength(1));
      expect(shapes.single.midis, [62, 66]);
    });

    test('nothing to show without pitches or a known chord', () {
      expect(pianoPreviewShapes(), isEmpty);
    });
  });
}
