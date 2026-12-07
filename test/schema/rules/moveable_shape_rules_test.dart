import 'package:flutter_test/flutter_test.dart';
import 'package:muzician/models/fretboard.dart';
import 'package:muzician/schema/rules/instrument_voicing_search_rules.dart';
import 'package:muzician/schema/rules/moveable_shape_rules.dart';
import 'package:muzician/utils/note_utils.dart';

const _standard = [64, 59, 55, 50, 45, 40];
const _dropD = [64, 59, 55, 50, 45, 38];

/// Low E first, as guitarists write shapes: `x 3 2 0 1 0`.
String _lowToHigh(ChordVoicing voicing) =>
    voicing.positions.reversed.map((fret) => fret ?? 'x').join(' ');

Set<int> _pitchClasses(ChordVoicing voicing, List<int> stringMidis) => {
  for (var index = 0; index < voicing.positions.length; index++)
    if (voicing.positions[index] case final fret?)
      (stringMidis[index] + fret) % 12,
};

ChordVoicing _lowest(
  MoveableShape shape,
  String root, {
  List<int> stringMidis = _standard,
  int capo = 0,
}) => moveableShapePlacements(
  shape,
  root: root,
  stringMidis: stringMidis,
  capo: capo,
  numFrets: 24,
).first.voicing;

MoveableShape _find(String quality, String name, int rootStringNumber) =>
    moveableShapesForQuality(quality).singleWhere(
      (shape) =>
          shape.name == name && shape.rootStringNumber == rootStringNumber,
    );

void main() {
  test('every chord quality has moveable shapes with unique ids', () {
    for (final quality in chordIntervals.keys) {
      expect(moveableShapesForQuality(quality), isNotEmpty, reason: quality);
    }
    final ids = moveableShapeLibrary.map((shape) => shape.id).toList();
    expect(ids.toSet().length, ids.length);
  });

  test(
    'every shape plays exactly the chord tones with the root in the bass',
    () {
      for (final shape in moveableShapeLibrary) {
        final chordPcs = chordIntervals[shape.quality]!
            .map((interval) => interval % 12)
            .toSet();
        final played = shape.intervals.whereType<int>().toList();
        expect(
          played.map((interval) => interval % 12).toSet(),
          chordPcs,
          reason: shape.id,
        );
        expect(shape.intervals[shape.rootString], 0, reason: shape.id);
        expect(played, everyElement(greaterThanOrEqualTo(0)), reason: shape.id);
        expect(
          shape.intervals.lastIndexWhere((interval) => interval != null),
          shape.rootString,
          reason: '${shape.id} must keep its root on the lowest played string',
        );
      }
    },
  );

  test('every shape fits a four-fret hand span on every root', () {
    for (final shape in moveableShapeLibrary) {
      for (final root in chromaticNotes) {
        final placements = moveableShapePlacements(
          shape,
          root: root,
          stringMidis: _standard,
          capo: 0,
          numFrets: 24,
        );
        expect(placements, isNotEmpty, reason: '${shape.id} on $root');
        for (final placement in placements) {
          expect(
            _pitchClasses(placement.voicing, _standard),
            getChordNotes(root, shape.quality).map((n) => noteToPC[n]).toSet(),
            reason: '${shape.id} on $root',
          );
        }
      }
    }
  });

  test('CAGED shapes are the open chords at the nut', () {
    expect(_lowToHigh(_lowest(_find('', 'C shape', 5), 'C')), 'x 3 2 0 1 0');
    expect(_lowToHigh(_lowest(_find('', 'A shape', 5), 'A')), 'x 0 2 2 2 0');
    expect(_lowToHigh(_lowest(_find('', 'G shape', 6), 'G')), '3 2 0 0 0 3');
    expect(_lowToHigh(_lowest(_find('', 'E shape', 6), 'E')), '0 2 2 1 0 0');
    expect(_lowToHigh(_lowest(_find('', 'D shape', 4), 'D')), 'x x 0 2 3 2');
    expect(_lowToHigh(_lowest(_find('7', 'C shape', 5), 'B')), 'x 2 1 2 0 2');
  });

  test('shapes slide: one fret up raises the root a semitone', () {
    final shape = _find('add9', 'C shape', 5);
    final atD = placeMoveableShape(
      shape,
      rootFret: 5,
      stringMidis: _standard,
      capo: 0,
      numFrets: 24,
    )!;
    expect(_lowToHigh(atD), 'x 5 4 2 5 2');
    expect(
      moveableShapeRootAt(shape, rootFret: 5, stringMidis: _standard),
      'D',
    );
    final up = placeMoveableShape(
      shape,
      rootFret: 6,
      stringMidis: _standard,
      capo: 0,
      numFrets: 24,
    )!;
    expect(_lowToHigh(up), 'x 6 5 3 6 3');
    expect(
      moveableShapeRootAt(shape, rootFret: 6, stringMidis: _standard),
      'D#',
    );
    // The C shape needs room below its root: fret 2 would go behind the nut.
    expect(
      placeMoveableShape(
        shape,
        rootFret: 2,
        stringMidis: _standard,
        capo: 0,
        numFrets: 24,
      ),
      isNull,
    );
  });

  test('respects capo and the fretboard end', () {
    final shape = _find('', 'C shape', 5);
    // Capo 2: the C shape at the capo sounds D, with capo strings as open.
    final withCapo = _lowest(shape, 'D', capo: 2);
    expect(_lowToHigh(withCapo), 'x 5 4 2 3 2');
    expect(
      placeMoveableShape(
        _find('', 'A shape', 5),
        rootFret: 23,
        stringMidis: _standard,
        capo: 0,
        numFrets: 24,
      ),
      isNull,
    );
  });

  test('a retuned string moves its note and keeps the chord', () {
    final shape = _find('', 'E shape', 6);
    final dropD = _lowest(shape, 'D', stringMidis: _dropD);
    expect(_lowToHigh(dropD), '12 12 12 11 10 10');
    expect(_pitchClasses(dropD, _dropD), {2, 6, 9});
    final power = _lowest(_find('5', 'Power', 6), 'F', stringMidis: _dropD);
    expect(_lowToHigh(power), '3 3 3 x x x');
  });

  test('labels each string with its chord degree', () {
    expect(moveableShapeLabels(_find('add9', 'C shape', 5)), [
      '3',
      '9',
      '5',
      '3',
      'R',
      null,
    ]);
    expect(chordToneLabel('m7', 3), '♭3');
    expect(chordToneLabel('m7b5', 6), '♭5');
    expect(chordToneLabel('dim7', 9), '♭♭7');
    expect(chordToneLabel('sus2', 14), '2');
  });

  test('every library placement is also a generated voicing', () {
    for (final quality in chordIntervals.keys) {
      for (final root in ['C', 'F#', 'A']) {
        final generated = generateFretboardChordVoicings(
          root: root,
          quality: quality,
          stringMidis: _standard,
          capo: 0,
          numFrets: 24,
        ).map((voicing) => voicing.positions.join(',')).toSet();
        for (final shape in moveableShapesForQuality(quality)) {
          for (final placement in moveableShapePlacements(
            shape,
            root: root,
            stringMidis: _standard,
            capo: 0,
            numFrets: 24,
          )) {
            expect(
              generated,
              contains(placement.voicing.positions.join(',')),
              reason: '${shape.id} on $root',
            );
          }
        }
      }
    }
  });
}
