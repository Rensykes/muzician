/// What the Writer's chord preview draws for one chord of a bar: the shape the
/// bar itself plays first, then other ways to play the same chord. Read-only:
/// nothing here changes the bar, its save or the instrument screens.
library;

import '../../models/fretboard.dart';
import '../../models/save_system.dart';
import '../../utils/note_utils.dart';
import 'fretboard_rules.dart' show tunings;
import 'instrument_voicing_search_rules.dart';
import 'moveable_shape_rules.dart' show chordToneLabel;

/// Piano alternatives stay between C3 and B5, around where Writer plays.
const int kChordPreviewPianoLowMidi = 48;
const int kChordPreviewPianoHighMidi = 83;

/// The fretboard preview offers the most common shapes only; Fretboard's
/// Voicings panel lists every one.
const int kChordPreviewMaxFretboardAlternatives = 12;

/// One fretboard shape in the preview, in physical frets of [tuning].
class FretboardPreviewShape {
  const FretboardPreviewShape({
    required this.voicing,
    required this.tuning,
    required this.capo,
    this.fromBar = false,
  });

  final ChordVoicing voicing;
  final TuningName tuning;
  final int capo;

  /// True for the shape the bar itself plays.
  final bool fromBar;
}

/// One keyboard voicing in the preview, lowest pitch first.
class PianoPreviewShape {
  const PianoPreviewShape({
    required this.midis,
    this.inversion,
    this.fromBar = false,
  });

  final List<int> midis;

  /// 0 for root position; null for the bar's own pitches.
  final int? inversion;

  /// True for the pitches the bar itself plays.
  final bool fromBar;
}

/// The bar's [native] shape first, in its own tuning and capo, then the
/// [kChordPreviewMaxFretboardAlternatives] most common voicings of
/// [root]/[quality] in that same tuning (or in [tuning]/[capo] when the bar
/// has no fretboard shape), without repeating the bar's shape. Empty when
/// there is neither a shape nor a known chord.
List<FretboardPreviewShape> fretboardPreviewShapes({
  FretboardSnapshot? native,
  String? root,
  String? quality,
  required TuningName tuning,
  required int capo,
  required int numFrets,
}) {
  final barShape = native == null ? null : fretboardVoicingOfSnapshot(native);
  final shapeTuning = barShape == null ? tuning : native!.tuning;
  final shapeCapo = barShape == null ? capo : native!.capo;
  final shapeFrets = barShape == null ? numFrets : native!.numFrets;
  final barKey = barShape?.positions.join(',');
  return [
    if (barShape != null)
      FretboardPreviewShape(
        voicing: barShape,
        tuning: shapeTuning,
        capo: shapeCapo,
        fromBar: true,
      ),
    if (_isKnownChord(root, quality))
      for (final voicing
          in generateFretboardChordVoicings(
                root: toSharp(root!),
                quality: quality!,
                stringMidis: [
                  for (final string in tunings[shapeTuning]!.strings)
                    string.midiNote,
                ],
                capo: shapeCapo,
                numFrets: shapeFrets,
              )
              .where((voicing) => voicing.positions.join(',') != barKey)
              .take(kChordPreviewMaxFretboardAlternatives))
        FretboardPreviewShape(
          voicing: voicing,
          tuning: shapeTuning,
          capo: shapeCapo,
        ),
  ];
}

/// The fretboard shape a snapshot holds, one fret per string (index 0 is the
/// highest string), or null when it holds no cells on the tuning's strings.
ChordVoicing? fretboardVoicingOfSnapshot(FretboardSnapshot snapshot) {
  final strings = tunings[snapshot.tuning]?.strings;
  if (strings == null) return null;
  final positions = List<int?>.filled(strings.length, null);
  for (final cell in snapshot.selectedCells) {
    if (cell.stringIndex < 0 || cell.stringIndex >= strings.length) continue;
    positions[cell.stringIndex] ??= cell.fret;
  }
  final played = positions.whereType<int>().toList();
  if (played.isEmpty) return null;
  final fretted = played.where((fret) => fret > snapshot.capo);
  return ChordVoicing(
    positions: List<int?>.unmodifiable(positions),
    baseFret: fretted.isEmpty ? 0 : fretted.reduce((a, b) => a < b ? a : b),
  );
}

/// The bar's own [barMidis] first, then [root]/[quality] in root position and
/// each inversion between C3 and B5, keeping only the narrowest spacing for
/// each inversion and bass note so the list stays short enough to step
/// through. Empty when there are neither pitches nor a known chord.
List<PianoPreviewShape> pianoPreviewShapes({
  List<int> barMidis = const [],
  String? root,
  String? quality,
}) {
  final bar = [...barMidis]..sort();
  final barKey = bar.join(',');
  final seen = <String>{};
  return [
    if (bar.isNotEmpty) PianoPreviewShape(midis: bar, fromBar: true),
    if (_isKnownChord(root, quality))
      for (final candidate in generatePianoChordVoicings(
        root: toSharp(root!),
        quality: quality!,
        rangeStartMidi: kChordPreviewPianoLowMidi,
        rangeEndMidi: kChordPreviewPianoHighMidi,
      ))
        // Sorted by inversion, then bass, then span: the first of each
        // inversion and bass is its narrowest spacing.
        if (seen.add('${candidate.inversion}:${candidate.midis.first}') &&
            candidate.midis.join(',') != barKey)
          PianoPreviewShape(
            midis: candidate.midis,
            inversion: candidate.inversion,
          ),
  ];
}

/// Chord-degree label (R, 3, 5, ♭7…) for each string of [shape], null for
/// muted strings; null altogether when [root]/[quality] are not a known chord.
List<String?>? fretboardPreviewLabels(
  FretboardPreviewShape shape, {
  String? root,
  String? quality,
}) {
  if (!_isKnownChord(root, quality)) return null;
  final rootPc = noteToPC[toSharp(root!)]!;
  final strings = tunings[shape.tuning]!.strings;
  return [
    for (var index = 0; index < shape.voicing.positions.length; index++)
      if (shape.voicing.positions[index] case final fret?
          when index < strings.length)
        chordToneLabel(
          quality!,
          ((strings[index].midiNote + fret - rootPc) % 12 + 12) % 12,
        )
      else
        null,
  ];
}

bool _isKnownChord(String? root, String? quality) =>
    root != null &&
    quality != null &&
    noteToPC.containsKey(toSharp(root)) &&
    chordIntervals.containsKey(quality);
