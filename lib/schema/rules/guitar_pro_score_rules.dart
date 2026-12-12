/// The intermediate score every Guitar Pro reader produces: tracks, bars,
/// tempo marks and the raw notes of each track, before pitch, drums, ties and
/// the Writer grid are resolved.
///
/// Pure and UI-free. The XML reader (Guitar Pro 6/7/8, `guitar_pro_import_rules`)
/// and the binary reader (Guitar Pro 3/4/5, `guitar_pro_binary_rules`) both
/// fill it, and one mapper turns it into a Writer project, so the import
/// summary, the losses it reports and the Fretboard handling are the same for
/// every Guitar Pro version.
///
/// Time is counted in Guitar Pro's own resolution, 960 ticks per quarter note.
/// A string is counted from the lowest one (0) and a tuning lists the open
/// strings from the lowest, as the XML formats do; the binary reader converts
/// the file's highest-string-first order to that.
library;

import 'writer_note_tracks_import_rules.dart' show WriterKey;

/// Guitar Pro's resolution: ticks per quarter note.
const guitarProTicksPerQuarter = 960;

/// A bar of the song (a "master bar": its length, key, marker and repeats),
/// shared by every track.
class GuitarProBar {
  GuitarProBar({
    required this.numerator,
    required this.denominator,
    required this.key,
    required this.marker,
    required this.repeatStart,
    required this.repeatEnd,
    required this.repeatCount,
    required this.alternateEnding,
    this.barIds = const [],
  });

  final int numerator;
  final int denominator;
  final WriterKey? key;
  final String? marker;
  final bool repeatStart;
  final bool repeatEnd;

  /// Total plays of the repeat this bar closes; 0 when the file says nothing.
  final int repeatCount;
  final bool alternateEnding;

  /// Bar ids of every staff of every track (XML formats only).
  final List<String> barIds;

  /// Start of the bar on the file's own timeline, in 960 ticks per quarter.
  int start = 0;

  /// Length of the bar on that timeline.
  int get length => numerator * (4 * guitarProTicksPerQuarter) ~/ denominator;
}

class GuitarProTrack {
  GuitarProTrack({
    required this.label,
    required this.drumKit,
    required this.program,
    required this.tuning,
    required this.capo,
    this.staffCount = 1,
    this.articulationMidi = const [],
  });

  final String label;

  /// Declared a percussion track by its instrument.
  final bool drumKit;

  /// General MIDI program of the track's sound, when the file says.
  final int? program;

  /// Open strings (MIDI notes), low to high; null when the track has no tuning.
  final List<int>? tuning;
  final int capo;
  final int staffCount;

  /// `OutputMidiNumber` of each percussion articulation, by index (GP 7/8).
  final List<int?> articulationMidi;

  /// Index of this track's first staff in a master bar's `Bars` list.
  int firstStaff = 0;
}

class GuitarProTempo {
  const GuitarProTempo(this.tick, this.bpm, this.quarterUnit);

  final int tick;
  final double bpm;
  final bool quarterUnit;
}

/// One note as the file states it, before pitch and drum are resolved.
class GuitarProRawNote {
  GuitarProRawNote({
    required this.bar,
    required this.offset,
    required this.duration,
    required this.voice,
    required this.midi,
    required this.octave,
    required this.tone,
    required this.string,
    required this.fret,
    required this.element,
    required this.variation,
    required this.articulation,
    required this.tieDestination,
  });

  final int bar;

  /// Offset in the bar and length, in 960 ticks per quarter.
  final int offset;
  int duration;
  final int voice;
  final int? midi;
  final int? octave;
  final int? tone;
  final int? string;
  final int? fret;
  final int? element;
  final int? variation;
  final int? articulation;
  final bool tieDestination;
}

/// A whole score read from a file.
class GuitarProScore {
  GuitarProScore({
    required this.tracks,
    required this.bars,
    required this.tempos,
    required this.notesByTrack,
    this.graceNotes = 0,
    this.lastBarWithNotes = -1,
  });

  final List<GuitarProTrack> tracks;
  final List<GuitarProBar> bars;
  final List<GuitarProTempo> tempos;

  /// The raw notes of each track, in the order of [tracks].
  final List<List<GuitarProRawNote>> notesByTrack;

  /// Grace notes the file has, which are not in [notesByTrack].
  final int graceNotes;

  /// Index of the last bar with a note, -1 when there is none.
  final int lastBarWithNotes;
}
