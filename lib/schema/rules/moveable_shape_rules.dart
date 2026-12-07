/// Moveable guitar chord shapes: a curated library per chord quality.
///
/// Each shape is stored as semitones above a root string rather than as
/// frets, so it slides to any root and adapts to the current tuning: a
/// string tuned differently from standard simply moves its note to the fret
/// that keeps the same interval. At the nut, the CAGED shapes are the
/// familiar open chords.
library;

import '../../models/fretboard.dart';
import '../../utils/note_utils.dart';

/// Standard tuning, index 0 = high e (the order of [ChordVoicing.positions]).
const _standardStringMidis = [64, 59, 55, 50, 45, 40];

/// Widest fret distance between fretted notes of a placed shape. Matches the
/// four-fret hand window of generated voicings, so every placement is also a
/// generated voicing.
const moveableShapeMaxSpan = 3;

class MoveableShape {
  const MoveableShape._({
    required this.id,
    required this.quality,
    required this.name,
    required this.popularity,
    required this.rootString,
    required this.intervals,
  });

  final String id;

  /// Chord quality symbol, a key of [chordIntervals].
  final String quality;

  /// Family shown on cards: a CAGED letter, `Compact` or `Power`.
  final String name;

  /// 1 = core shape, 2 = common, 3 = occasional.
  final int popularity;

  /// String index holding the root, 0 = high e.
  final int rootString;

  /// Semitones above the root for each string index; null = muted.
  final List<int?> intervals;

  /// Guitar string number of the root, 6 = low E.
  int get rootStringNumber => rootString + 1;
}

/// [lowToHigh] is the shape in standard tuning, low E first, for example
/// `'x 3 2 0 1 0'`; [rootStringNumber] is the guitar string holding the root.
MoveableShape _shape(
  String quality,
  String name,
  int popularity,
  String lowToHigh, {
  required int rootStringNumber,
}) {
  final frets = lowToHigh
      .split(' ')
      .map((token) => token == 'x' ? null : int.parse(token))
      .toList()
      .reversed
      .toList();
  final rootString = rootStringNumber - 1;
  final rootMidi = _standardStringMidis[rootString] + frets[rootString]!;
  return MoveableShape._(
    id: '$quality/$name/$rootStringNumber',
    quality: quality,
    name: name,
    popularity: popularity,
    rootString: rootString,
    intervals: List<int?>.unmodifiable([
      for (var index = 0; index < frets.length; index++)
        frets[index] == null
            ? null
            : _standardStringMidis[index] + frets[index]! - rootMidi,
    ]),
  );
}

/// Every shape contains all chord tones and keeps the root in the bass.
/// Within a quality, the order is the order cards appear in.
final moveableShapeLibrary = List<MoveableShape>.unmodifiable([
  // Major
  _shape('', 'E shape', 1, '1 3 3 2 1 1', rootStringNumber: 6),
  _shape('', 'A shape', 1, 'x 3 5 5 5 3', rootStringNumber: 5),
  _shape('', 'D shape', 2, 'x x 3 5 6 5', rootStringNumber: 4),
  _shape('', 'C shape', 3, 'x 3 2 0 1 0', rootStringNumber: 5),
  _shape('', 'G shape', 3, '3 2 0 0 0 3', rootStringNumber: 6),
  // Minor
  _shape('m', 'E shape', 1, '1 3 3 1 1 1', rootStringNumber: 6),
  _shape('m', 'A shape', 1, 'x 3 5 5 4 3', rootStringNumber: 5),
  _shape('m', 'D shape', 2, 'x x 3 5 6 4', rootStringNumber: 4),
  // Dominant 7
  _shape('7', 'E shape', 1, '1 3 1 2 1 1', rootStringNumber: 6),
  _shape('7', 'A shape', 1, 'x 3 5 3 5 3', rootStringNumber: 5),
  _shape('7', 'C shape', 2, 'x 3 2 3 1 3', rootStringNumber: 5),
  _shape('7', 'D shape', 2, 'x x 3 5 4 5', rootStringNumber: 4),
  _shape('7', 'G shape', 3, '3 2 0 0 0 1', rootStringNumber: 6),
  // Major 7
  _shape('maj7', 'A shape', 1, 'x 3 5 4 5 3', rootStringNumber: 5),
  _shape('maj7', 'E shape', 1, '8 x 9 9 8 x', rootStringNumber: 6),
  _shape('maj7', 'Compact', 2, 'x x 3 2 1 0', rootStringNumber: 4),
  _shape('maj7', 'D shape', 2, 'x x 3 5 5 5', rootStringNumber: 4),
  _shape('maj7', 'C shape', 3, 'x 3 2 0 0 0', rootStringNumber: 5),
  // Minor 7
  _shape('m7', 'E shape', 1, '1 3 1 1 1 1', rootStringNumber: 6),
  _shape('m7', 'A shape', 1, 'x 3 5 3 4 3', rootStringNumber: 5),
  _shape('m7', 'Compact', 2, '8 x 8 8 8 x', rootStringNumber: 6),
  _shape('m7', 'D shape', 2, 'x x 3 5 4 4', rootStringNumber: 4),
  // Suspended
  _shape('sus2', 'A shape', 1, 'x 3 5 5 3 3', rootStringNumber: 5),
  _shape('sus2', 'D shape', 1, 'x x 3 5 6 3', rootStringNumber: 4),
  _shape('sus4', 'E shape', 1, '1 3 3 3 1 1', rootStringNumber: 6),
  _shape('sus4', 'A shape', 1, 'x 3 5 5 6 3', rootStringNumber: 5),
  _shape('sus4', 'D shape', 2, 'x x 3 5 6 6', rootStringNumber: 4),
  // Diminished and augmented
  _shape('dim', 'Compact', 1, 'x 3 4 5 4 x', rootStringNumber: 5),
  _shape('dim', 'Compact', 2, '8 9 10 8 x x', rootStringNumber: 6),
  _shape('dim', 'D shape', 2, 'x x 3 4 6 4', rootStringNumber: 4),
  _shape('aug', 'C shape', 1, 'x 3 2 1 1 x', rootStringNumber: 5),
  _shape('aug', 'E shape', 2, '8 x 10 9 9 x', rootStringNumber: 6),
  _shape('aug', 'Compact', 2, 'x x 3 2 2 1', rootStringNumber: 4),
  _shape('m7b5', 'Compact', 1, 'x 3 4 3 4 x', rootStringNumber: 5),
  _shape('m7b5', 'Compact', 1, '8 x 8 8 7 x', rootStringNumber: 6),
  _shape('m7b5', 'D shape', 2, 'x x 3 4 4 4', rootStringNumber: 4),
  _shape('dim7', 'Compact', 1, 'x x 3 4 3 4', rootStringNumber: 4),
  _shape('dim7', 'Compact', 1, 'x 3 4 2 4 x', rootStringNumber: 5),
  _shape('dim7', 'Compact', 1, '8 x 7 8 7 x', rootStringNumber: 6),
  // Added and extended
  _shape('add9', 'C shape', 1, 'x 3 2 0 3 0', rootStringNumber: 5),
  _shape('add9', 'Compact', 1, 'x x 3 2 1 3', rootStringNumber: 4),
  _shape('add9', 'E shape', 2, '8 10 10 9 8 10', rootStringNumber: 6),
  _shape('maj9', 'Compact', 1, 'x 3 2 4 3 3', rootStringNumber: 5),
  _shape('maj9', 'Compact', 2, '8 7 9 7 8 x', rootStringNumber: 6),
  _shape('6', 'A shape', 1, 'x 3 5 5 5 5', rootStringNumber: 5),
  _shape('6', 'Compact', 1, '8 x 7 9 8 x', rootStringNumber: 6),
  _shape('6', 'D shape', 2, 'x x 3 5 3 5', rootStringNumber: 4),
  _shape('6', 'E shape', 2, '1 3 3 2 3 1', rootStringNumber: 6),
  _shape('m6', 'Compact', 1, 'x 3 x 2 4 3', rootStringNumber: 5),
  _shape('m6', 'Compact', 1, '8 x 7 8 8 x', rootStringNumber: 6),
  _shape('m6', 'D shape', 2, 'x x 3 5 3 4', rootStringNumber: 4),
  _shape('m6', 'A shape', 2, 'x 3 5 5 4 5', rootStringNumber: 5),
  _shape('7sus4', 'E shape', 1, '1 3 1 3 1 1', rootStringNumber: 6),
  _shape('7sus4', 'A shape', 1, 'x 3 5 3 6 3', rootStringNumber: 5),
  _shape('7sus4', 'D shape', 2, 'x x 3 5 4 6', rootStringNumber: 4),
  // Power chords
  _shape('5', 'Power', 1, '8 10 10 x x x', rootStringNumber: 6),
  _shape('5', 'Power', 1, 'x 3 5 5 x x', rootStringNumber: 5),
  _shape('5', 'Power', 2, 'x x 3 5 6 x', rootStringNumber: 4),
]);

/// The moveable shapes for [quality], most common first.
List<MoveableShape> moveableShapesForQuality(String quality) {
  final shapes = [
    for (final shape in moveableShapeLibrary)
      if (shape.quality == quality) shape,
  ];
  final order = {for (var i = 0; i < shapes.length; i++) shapes[i].id: i};
  shapes.sort((a, b) {
    final byPopularity = a.popularity.compareTo(b.popularity);
    return byPopularity != 0
        ? byPopularity
        : order[a.id]!.compareTo(order[b.id]!);
  });
  return shapes;
}

/// Places [shape] with its root at physical [rootFret] on the root string.
///
/// Returns null when the tuning has a different string count, a note falls
/// outside capo…[numFrets], or the fretted notes span more than
/// [moveableShapeMaxSpan] frets (a retuned string can stretch a shape).
/// Strings at the capo fret count as open strings.
ChordVoicing? placeMoveableShape(
  MoveableShape shape, {
  required int rootFret,
  required List<int> stringMidis,
  required int capo,
  required int numFrets,
}) {
  if (stringMidis.length != shape.intervals.length) return null;
  final rootMidi = stringMidis[shape.rootString] + rootFret;
  final positions = <int?>[];
  for (var index = 0; index < stringMidis.length; index++) {
    final interval = shape.intervals[index];
    if (interval == null) {
      positions.add(null);
      continue;
    }
    final fret = rootMidi + interval - stringMidis[index];
    if (fret < capo || fret > numFrets) return null;
    positions.add(fret);
  }
  final fretted = positions.whereType<int>().where((fret) => fret > capo);
  var baseFret = 0;
  if (fretted.isNotEmpty) {
    baseFret = fretted.reduce((a, b) => a < b ? a : b);
    final highest = fretted.reduce((a, b) => a > b ? a : b);
    if (highest - baseFret > moveableShapeMaxSpan) return null;
  }
  return ChordVoicing(
    positions: List<int?>.unmodifiable(positions),
    baseFret: baseFret,
  );
}

/// Every placement of [shape] whose root is [root], lowest root fret first.
List<({int rootFret, ChordVoicing voicing})> moveableShapePlacements(
  MoveableShape shape, {
  required String root,
  required List<int> stringMidis,
  required int capo,
  required int numFrets,
}) {
  final rootPc = noteToPC[toSharp(root)];
  if (rootPc == null || stringMidis.length != shape.intervals.length) {
    return const [];
  }
  return [
    for (var fret = capo; fret <= numFrets; fret++)
      if ((stringMidis[shape.rootString] + fret) % 12 == rootPc)
        if (placeMoveableShape(
              shape,
              rootFret: fret,
              stringMidis: stringMidis,
              capo: capo,
              numFrets: numFrets,
            )
            case final voicing?)
          (rootFret: fret, voicing: voicing),
  ];
}

/// The chord root sounded when [shape]'s root sits at [rootFret].
String moveableShapeRootAt(
  MoveableShape shape, {
  required int rootFret,
  required List<int> stringMidis,
}) => chromaticNotes[(stringMidis[shape.rootString] + rootFret) % 12];

const _degreeLabels = {
  0: 'R',
  2: '2',
  3: '♭3',
  4: '3',
  5: '4',
  6: '♭5',
  7: '5',
  8: '♯5',
  9: '6',
  10: '♭7',
  11: '7',
  14: '9',
};

/// Chord-degree label for a tone [semitones] above the root of [quality]:
/// R, ♭3, 3, 5, ♭7, 9 and so on. The diminished seventh reads ♭♭7.
String chordToneLabel(String quality, int semitones) {
  final pitchClass = semitones % 12;
  final intervals = chordIntervals[quality] ?? const <int>[];
  final interval = intervals.firstWhere(
    (value) => value % 12 == pitchClass,
    orElse: () => pitchClass,
  );
  if (quality == 'dim7' && interval == 9) return '♭♭7';
  return _degreeLabels[interval] ?? '';
}

/// Degree label for each string of [shape]; null for muted strings.
List<String?> moveableShapeLabels(MoveableShape shape) => [
  for (final interval in shape.intervals)
    interval == null ? null : chordToneLabel(shape.quality, interval),
];
