/// Fretboard Schema Rules
/// Validation logic, tuning presets, and note calculation helpers.
library;

import '../../models/fretboard.dart';
import '../../utils/note_utils.dart';

export '../../utils/note_utils.dart' show chromaticNotes, isNaturalNote;

// ─── Chromatic Scales ─────────────────────────────────────────────────────────

const chromaticFlat = [
  'C',
  'Db',
  'D',
  'Eb',
  'E',
  'F',
  'Gb',
  'G',
  'Ab',
  'A',
  'Bb',
  'B',
];

const defaultFretboardFrets = 24;
const positionMarkerFrets = [3, 5, 7, 9, 12, 15, 17, 19, 21, 24];
const doubleMarkerFret = 12;

// ─── Note Helpers ─────────────────────────────────────────────────────────────

String getPitchClassAtFret(int openMidi, int fret) {
  final midi = openMidi + fret;
  final pc = ((midi % 12) + 12) % 12;
  return chromaticNotes[pc];
}

String getNoteWithOctaveAtFret(int openMidi, int fret) {
  final midi = openMidi + fret;
  final octave = (midi ~/ 12) - 1;
  final pc = ((midi % 12) + 12) % 12;
  return '${chromaticNotes[pc]}$octave';
}

bool isValidPitchClass(String note) {
  return chromaticNotes.contains(note) || chromaticFlat.contains(note);
}

/// Selected pitches in physical string order for an audible guitar stroke.
///
/// Downstrokes travel from string 6 to string 1, even when fretted pitches cross.
/// Frets are physical positions, so the capo must not be added a second time.
/// Unselected strings stay silent; equal pitches on different strings remain.
/// Returns null when a playable string has more than one selected position.
List<int>? getFretboardStrumMidiNotes(
  FretboardState state, {
  bool upstroke = false,
}) {
  final tuning = tunings[state.currentTuning]!;
  final notesByString = <int, int>{};
  for (final cell in state.selectedCells) {
    if (cell.stringIndex < 0 ||
        cell.stringIndex >= tuning.strings.length ||
        cell.fret < state.capo ||
        cell.fret > state.numFrets) {
      continue;
    }
    if (notesByString.containsKey(cell.stringIndex)) return null;
    notesByString[cell.stringIndex] =
        tuning.strings[cell.stringIndex].midiNote + cell.fret;
  }
  final stringIndices = notesByString.keys.toList()..sort();
  return [
    for (final index in upstroke ? stringIndices : stringIndices.reversed)
      notesByString[index]!,
  ];
}

// ─── Tunings ──────────────────────────────────────────────────────────────────

final tunings = <TuningName, Tuning>{
  // Standard: standard intervals, tuned down
  TuningName.standard: Tuning(
    name: TuningName.standard,
    displayName: 'E Standard',
    category: TuningCategory.standard,
    strings: [
      StringTuning(stringNumber: 1, note: 'E4', midiNote: 64),
      StringTuning(stringNumber: 2, note: 'B3', midiNote: 59),
      StringTuning(stringNumber: 3, note: 'G3', midiNote: 55),
      StringTuning(stringNumber: 4, note: 'D3', midiNote: 50),
      StringTuning(stringNumber: 5, note: 'A2', midiNote: 45),
      StringTuning(stringNumber: 6, note: 'E2', midiNote: 40),
    ],
  ),
  TuningName.ebStandard: Tuning(
    name: TuningName.ebStandard,
    displayName: 'Eb Standard',
    category: TuningCategory.standard,
    strings: [
      StringTuning(stringNumber: 1, note: 'Eb4', midiNote: 63),
      StringTuning(stringNumber: 2, note: 'Bb3', midiNote: 58),
      StringTuning(stringNumber: 3, note: 'Gb3', midiNote: 54),
      StringTuning(stringNumber: 4, note: 'Db3', midiNote: 49),
      StringTuning(stringNumber: 5, note: 'Ab2', midiNote: 44),
      StringTuning(stringNumber: 6, note: 'Eb2', midiNote: 39),
    ],
  ),
  TuningName.dStandard: Tuning(
    name: TuningName.dStandard,
    displayName: 'D Standard',
    category: TuningCategory.standard,
    strings: [
      StringTuning(stringNumber: 1, note: 'D4', midiNote: 62),
      StringTuning(stringNumber: 2, note: 'A3', midiNote: 57),
      StringTuning(stringNumber: 3, note: 'F3', midiNote: 53),
      StringTuning(stringNumber: 4, note: 'C3', midiNote: 48),
      StringTuning(stringNumber: 5, note: 'G2', midiNote: 43),
      StringTuning(stringNumber: 6, note: 'D2', midiNote: 38),
    ],
  ),
  TuningName.cSharpStandard: Tuning(
    name: TuningName.cSharpStandard,
    displayName: 'C# Standard',
    category: TuningCategory.standard,
    strings: [
      StringTuning(stringNumber: 1, note: 'C#4', midiNote: 61),
      StringTuning(stringNumber: 2, note: 'G#3', midiNote: 56),
      StringTuning(stringNumber: 3, note: 'E3', midiNote: 52),
      StringTuning(stringNumber: 4, note: 'B2', midiNote: 47),
      StringTuning(stringNumber: 5, note: 'F#2', midiNote: 42),
      StringTuning(stringNumber: 6, note: 'C#2', midiNote: 37),
    ],
  ),
  TuningName.cStandard: Tuning(
    name: TuningName.cStandard,
    displayName: 'C Standard',
    category: TuningCategory.standard,
    strings: [
      StringTuning(stringNumber: 1, note: 'C4', midiNote: 60),
      StringTuning(stringNumber: 2, note: 'G3', midiNote: 55),
      StringTuning(stringNumber: 3, note: 'D#3', midiNote: 51),
      StringTuning(stringNumber: 4, note: 'A#2', midiNote: 46),
      StringTuning(stringNumber: 5, note: 'F2', midiNote: 41),
      StringTuning(stringNumber: 6, note: 'C2', midiNote: 36),
    ],
  ),
  TuningName.bStandard: Tuning(
    name: TuningName.bStandard,
    displayName: 'B Standard',
    category: TuningCategory.standard,
    strings: [
      StringTuning(stringNumber: 1, note: 'B3', midiNote: 59),
      StringTuning(stringNumber: 2, note: 'F#3', midiNote: 54),
      StringTuning(stringNumber: 3, note: 'D3', midiNote: 50),
      StringTuning(stringNumber: 4, note: 'A2', midiNote: 45),
      StringTuning(stringNumber: 5, note: 'E2', midiNote: 40),
      StringTuning(stringNumber: 6, note: 'B1', midiNote: 35),
    ],
  ),
  // Drop: a lowered bottom string (both outer strings for Double Drop D)
  TuningName.dropD: Tuning(
    name: TuningName.dropD,
    displayName: 'Drop D',
    category: TuningCategory.drop,
    strings: [
      StringTuning(stringNumber: 1, note: 'E4', midiNote: 64),
      StringTuning(stringNumber: 2, note: 'B3', midiNote: 59),
      StringTuning(stringNumber: 3, note: 'G3', midiNote: 55),
      StringTuning(stringNumber: 4, note: 'D3', midiNote: 50),
      StringTuning(stringNumber: 5, note: 'A2', midiNote: 45),
      StringTuning(stringNumber: 6, note: 'D2', midiNote: 38),
    ],
  ),
  TuningName.dropCSharp: Tuning(
    name: TuningName.dropCSharp,
    displayName: 'Drop C#',
    category: TuningCategory.drop,
    strings: [
      StringTuning(stringNumber: 1, note: 'D#4', midiNote: 63),
      StringTuning(stringNumber: 2, note: 'A#3', midiNote: 58),
      StringTuning(stringNumber: 3, note: 'F#3', midiNote: 54),
      StringTuning(stringNumber: 4, note: 'C#3', midiNote: 49),
      StringTuning(stringNumber: 5, note: 'G#2', midiNote: 44),
      StringTuning(stringNumber: 6, note: 'C#2', midiNote: 37),
    ],
  ),
  TuningName.dropC: Tuning(
    name: TuningName.dropC,
    displayName: 'Drop C',
    category: TuningCategory.drop,
    strings: [
      StringTuning(stringNumber: 1, note: 'D4', midiNote: 62),
      StringTuning(stringNumber: 2, note: 'A3', midiNote: 57),
      StringTuning(stringNumber: 3, note: 'F3', midiNote: 53),
      StringTuning(stringNumber: 4, note: 'C3', midiNote: 48),
      StringTuning(stringNumber: 5, note: 'G2', midiNote: 43),
      StringTuning(stringNumber: 6, note: 'C2', midiNote: 36),
    ],
  ),
  TuningName.dropB: Tuning(
    name: TuningName.dropB,
    displayName: 'Drop B',
    category: TuningCategory.drop,
    strings: [
      StringTuning(stringNumber: 1, note: 'C#4', midiNote: 61),
      StringTuning(stringNumber: 2, note: 'G#3', midiNote: 56),
      StringTuning(stringNumber: 3, note: 'E3', midiNote: 52),
      StringTuning(stringNumber: 4, note: 'B2', midiNote: 47),
      StringTuning(stringNumber: 5, note: 'F#2', midiNote: 42),
      StringTuning(stringNumber: 6, note: 'B1', midiNote: 35),
    ],
  ),
  TuningName.dropASharp: Tuning(
    name: TuningName.dropASharp,
    displayName: 'Drop A#',
    category: TuningCategory.drop,
    strings: [
      StringTuning(stringNumber: 1, note: 'C4', midiNote: 60),
      StringTuning(stringNumber: 2, note: 'G3', midiNote: 55),
      StringTuning(stringNumber: 3, note: 'D#3', midiNote: 51),
      StringTuning(stringNumber: 4, note: 'A#2', midiNote: 46),
      StringTuning(stringNumber: 5, note: 'F2', midiNote: 41),
      StringTuning(stringNumber: 6, note: 'A#1', midiNote: 34),
    ],
  ),
  TuningName.dropA: Tuning(
    name: TuningName.dropA,
    displayName: 'Drop A',
    category: TuningCategory.drop,
    strings: [
      StringTuning(stringNumber: 1, note: 'B3', midiNote: 59),
      StringTuning(stringNumber: 2, note: 'F#3', midiNote: 54),
      StringTuning(stringNumber: 3, note: 'D3', midiNote: 50),
      StringTuning(stringNumber: 4, note: 'A2', midiNote: 45),
      StringTuning(stringNumber: 5, note: 'E2', midiNote: 40),
      StringTuning(stringNumber: 6, note: 'A1', midiNote: 33),
    ],
  ),
  TuningName.doubleDropD: Tuning(
    name: TuningName.doubleDropD,
    displayName: 'Double Drop D',
    category: TuningCategory.drop,
    strings: [
      StringTuning(stringNumber: 1, note: 'D4', midiNote: 62),
      StringTuning(stringNumber: 2, note: 'B3', midiNote: 59),
      StringTuning(stringNumber: 3, note: 'G3', midiNote: 55),
      StringTuning(stringNumber: 4, note: 'D3', midiNote: 50),
      StringTuning(stringNumber: 5, note: 'A2', midiNote: 45),
      StringTuning(stringNumber: 6, note: 'D2', midiNote: 38),
    ],
  ),
  // Open: the open strings ring a chord
  TuningName.openD: Tuning(
    name: TuningName.openD,
    displayName: 'Open D',
    category: TuningCategory.open,
    strings: [
      StringTuning(stringNumber: 1, note: 'D4', midiNote: 62),
      StringTuning(stringNumber: 2, note: 'A3', midiNote: 57),
      StringTuning(stringNumber: 3, note: 'F#3', midiNote: 54),
      StringTuning(stringNumber: 4, note: 'D3', midiNote: 50),
      StringTuning(stringNumber: 5, note: 'A2', midiNote: 45),
      StringTuning(stringNumber: 6, note: 'D2', midiNote: 38),
    ],
  ),
  TuningName.openDMinor: Tuning(
    name: TuningName.openDMinor,
    displayName: 'Open Dm',
    category: TuningCategory.open,
    strings: [
      StringTuning(stringNumber: 1, note: 'D4', midiNote: 62),
      StringTuning(stringNumber: 2, note: 'A3', midiNote: 57),
      StringTuning(stringNumber: 3, note: 'F3', midiNote: 53),
      StringTuning(stringNumber: 4, note: 'D3', midiNote: 50),
      StringTuning(stringNumber: 5, note: 'A2', midiNote: 45),
      StringTuning(stringNumber: 6, note: 'D2', midiNote: 38),
    ],
  ),
  TuningName.openE: Tuning(
    name: TuningName.openE,
    displayName: 'Open E',
    category: TuningCategory.open,
    strings: [
      StringTuning(stringNumber: 1, note: 'E4', midiNote: 64),
      StringTuning(stringNumber: 2, note: 'B3', midiNote: 59),
      StringTuning(stringNumber: 3, note: 'G#3', midiNote: 56),
      StringTuning(stringNumber: 4, note: 'E3', midiNote: 52),
      StringTuning(stringNumber: 5, note: 'B2', midiNote: 47),
      StringTuning(stringNumber: 6, note: 'E2', midiNote: 40),
    ],
  ),
  TuningName.openG: Tuning(
    name: TuningName.openG,
    displayName: 'Open G',
    category: TuningCategory.open,
    strings: [
      StringTuning(stringNumber: 1, note: 'D4', midiNote: 62),
      StringTuning(stringNumber: 2, note: 'B3', midiNote: 59),
      StringTuning(stringNumber: 3, note: 'G3', midiNote: 55),
      StringTuning(stringNumber: 4, note: 'D3', midiNote: 50),
      StringTuning(stringNumber: 5, note: 'G2', midiNote: 43),
      StringTuning(stringNumber: 6, note: 'D2', midiNote: 38),
    ],
  ),
  TuningName.openGMinor: Tuning(
    name: TuningName.openGMinor,
    displayName: 'Open Gm',
    category: TuningCategory.open,
    strings: [
      StringTuning(stringNumber: 1, note: 'D4', midiNote: 62),
      StringTuning(stringNumber: 2, note: 'A#3', midiNote: 58),
      StringTuning(stringNumber: 3, note: 'G3', midiNote: 55),
      StringTuning(stringNumber: 4, note: 'D3', midiNote: 50),
      StringTuning(stringNumber: 5, note: 'G2', midiNote: 43),
      StringTuning(stringNumber: 6, note: 'D2', midiNote: 38),
    ],
  ),
  TuningName.openA: Tuning(
    name: TuningName.openA,
    displayName: 'Open A',
    category: TuningCategory.open,
    strings: [
      StringTuning(stringNumber: 1, note: 'E4', midiNote: 64),
      StringTuning(stringNumber: 2, note: 'C#4', midiNote: 61),
      StringTuning(stringNumber: 3, note: 'A3', midiNote: 57),
      StringTuning(stringNumber: 4, note: 'E3', midiNote: 52),
      StringTuning(stringNumber: 5, note: 'A2', midiNote: 45),
      StringTuning(stringNumber: 6, note: 'E2', midiNote: 40),
    ],
  ),
  TuningName.openC: Tuning(
    name: TuningName.openC,
    displayName: 'Open C',
    category: TuningCategory.open,
    strings: [
      StringTuning(stringNumber: 1, note: 'E4', midiNote: 64),
      StringTuning(stringNumber: 2, note: 'C4', midiNote: 60),
      StringTuning(stringNumber: 3, note: 'G3', midiNote: 55),
      StringTuning(stringNumber: 4, note: 'C3', midiNote: 48),
      StringTuning(stringNumber: 5, note: 'G2', midiNote: 43),
      StringTuning(stringNumber: 6, note: 'C2', midiNote: 36),
    ],
  ),
  // Alternate
  TuningName.dadgad: Tuning(
    name: TuningName.dadgad,
    displayName: 'DADGAD',
    category: TuningCategory.alternate,
    strings: [
      StringTuning(stringNumber: 1, note: 'D4', midiNote: 62),
      StringTuning(stringNumber: 2, note: 'A3', midiNote: 57),
      StringTuning(stringNumber: 3, note: 'G3', midiNote: 55),
      StringTuning(stringNumber: 4, note: 'D3', midiNote: 50),
      StringTuning(stringNumber: 5, note: 'A2', midiNote: 45),
      StringTuning(stringNumber: 6, note: 'D2', midiNote: 38),
    ],
  ),
  TuningName.facgce: Tuning(
    name: TuningName.facgce,
    displayName: 'FACGCE',
    category: TuningCategory.alternate,
    strings: [
      StringTuning(stringNumber: 1, note: 'E4', midiNote: 64),
      StringTuning(stringNumber: 2, note: 'C4', midiNote: 60),
      StringTuning(stringNumber: 3, note: 'G3', midiNote: 55),
      StringTuning(stringNumber: 4, note: 'C3', midiNote: 48),
      StringTuning(stringNumber: 5, note: 'A2', midiNote: 45),
      StringTuning(stringNumber: 6, note: 'F2', midiNote: 41),
    ],
  ),
  TuningName.daeacsharpe: Tuning(
    name: TuningName.daeacsharpe,
    displayName: 'DAEAC#E',
    category: TuningCategory.alternate,
    strings: [
      StringTuning(stringNumber: 1, note: 'E4', midiNote: 64),
      StringTuning(stringNumber: 2, note: 'C#4', midiNote: 61),
      StringTuning(stringNumber: 3, note: 'A3', midiNote: 57),
      StringTuning(stringNumber: 4, note: 'E3', midiNote: 52),
      StringTuning(stringNumber: 5, note: 'A2', midiNote: 45),
      StringTuning(stringNumber: 6, note: 'D2', midiNote: 38),
    ],
  ),
  TuningName.cgdgbd: Tuning(
    name: TuningName.cgdgbd,
    displayName: 'CGDGBD',
    category: TuningCategory.alternate,
    strings: [
      StringTuning(stringNumber: 1, note: 'D4', midiNote: 62),
      StringTuning(stringNumber: 2, note: 'B3', midiNote: 59),
      StringTuning(stringNumber: 3, note: 'G3', midiNote: 55),
      StringTuning(stringNumber: 4, note: 'D3', midiNote: 50),
      StringTuning(stringNumber: 5, note: 'G2', midiNote: 43),
      StringTuning(stringNumber: 6, note: 'C2', midiNote: 36),
    ],
  ),
  TuningName.allFourths: Tuning(
    name: TuningName.allFourths,
    displayName: 'All Fourths',
    category: TuningCategory.alternate,
    strings: [
      StringTuning(stringNumber: 1, note: 'F4', midiNote: 65),
      StringTuning(stringNumber: 2, note: 'C4', midiNote: 60),
      StringTuning(stringNumber: 3, note: 'G3', midiNote: 55),
      StringTuning(stringNumber: 4, note: 'D3', midiNote: 50),
      StringTuning(stringNumber: 5, note: 'A2', midiNote: 45),
      StringTuning(stringNumber: 6, note: 'E2', midiNote: 40),
    ],
  ),
  TuningName.newStandard: Tuning(
    name: TuningName.newStandard,
    displayName: 'New Standard',
    category: TuningCategory.alternate,
    strings: [
      StringTuning(stringNumber: 1, note: 'G4', midiNote: 67),
      StringTuning(stringNumber: 2, note: 'E4', midiNote: 64),
      StringTuning(stringNumber: 3, note: 'A3', midiNote: 57),
      StringTuning(stringNumber: 4, note: 'D3', midiNote: 50),
      StringTuning(stringNumber: 5, note: 'G2', midiNote: 43),
      StringTuning(stringNumber: 6, note: 'C2', midiNote: 36),
    ],
  ),
};

// ─── Validation ───────────────────────────────────────────────────────────────

({bool valid, List<String> errors}) validateTuning(Tuning tuning) {
  final errors = <String>[];
  if (tuning.strings.length != 6) {
    errors.add(
      'Tuning must have exactly 6 strings, got ${tuning.strings.length}',
    );
  }
  for (final s in tuning.strings) {
    final noteWithoutOctave = s.note.replaceAll(RegExp(r'\d'), '');
    if (!isValidPitchClass(noteWithoutOctave)) {
      errors.add('String ${s.stringNumber}: invalid note "${s.note}"');
    }
    if (s.midiNote < 28 || s.midiNote > 88) {
      errors.add(
        'String ${s.stringNumber}: MIDI note ${s.midiNote} out of guitar range (28–88)',
      );
    }
  }
  return (valid: errors.isEmpty, errors: errors);
}

// ─── Default State ────────────────────────────────────────────────────────────

FretboardState getDefaultFretboardState() => const FretboardState(
  currentTuning: TuningName.standard,
  numFrets: defaultFretboardFrets,
  capo: 0,
  highlightedNotes: [],
  selectedNotes: [],
  selectedCells: [],
  viewMode: FretboardViewMode.exact,
  inputMode: FretboardInputMode.free,
);
