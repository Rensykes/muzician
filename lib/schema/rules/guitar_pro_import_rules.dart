/// Guitar Pro 6/7/8 import rules (`.gpx`, `.gp`).
///
/// Pure, UI-free mapping from the bytes of a Guitar Pro file onto a Writer
/// project, through the shared note-track step
/// ([buildWriterProjectFromNoteTracks]). The container is unpacked by
/// [readGuitarProScore]; this file reads the score inside, `score.gpif`, an XML
/// document, and is written from the structure observed in real GP 6 and
/// GP 8 files (no third-party reader is used or ported).
///
/// The parts of GPIF it relies on:
///
/// * `MasterTrack/Tracks` lists the tracks in order; `MasterTrack/Automations`
///   holds the tempo changes (`Bar`, `Position` as a fraction of the bar,
///   `Value` = "tempo unit"); `MasterBars/MasterBar` gives, per bar, `Time`,
///   `Key`, `Section` (rehearsal mark), `Repeat` and the `Bars` list: the bar
///   ids of every staff of every track, in track order.
/// * `Bars/Bar/Voices` → `Voices/Voice/Beats` → `Beats/Beat` (`Rhythm` ref,
///   `Notes` ids, `GraceNotes`) → `Notes/Note` (`Properties`, `Tie`) and
///   `Rhythms/Rhythm` (`NoteValue`, `AugmentationDot`, tuplets). Ids are shared:
///   an identical beat or note is stored once and referenced from every bar
///   that plays it, so notes are counted by walking the bars, not the lists.
/// * A note's pitch is its `Midi` property (GP 7/8), or `Octave`·12 + `Tone`
///   (GP 6 notes without a string), or the track's tuning + `Fret` + capo for a
///   string/fret note; a percussion note is its `Midi` (GP 7/8) or its
///   `Element`/`Variation` pair (GP 6).
///
/// The Writer model is narrower than a Guitar Pro score, so every loss is
/// counted in [GuitarProImportReport]:
///
/// * **One tempo.** The project takes the song's time-weighted average tempo.
/// * **One time signature.** The first one wins. Every source bar still takes
///   one Writer bar, so a bar in another meter keeps its place; notes starting
///   past the end of the project's bar are dropped (counted).
/// * **Grid.** Notes are rounded to the Writer grid (4 ticks per beat, 2 for
///   x/8), so tuplets and 32nds flatten.
/// * **Not imported:** grace notes (counted), bends, slides, hammer-ons,
///   harmonics, vibrato, dead notes, dynamics, lyrics, mixer levels and effects.
/// * **Merged:** voices (all of a bar's voices go on the lane); a tie joins the
///   note it continues.
///
/// Assumptions that real files here could not confirm, exercised by generated
/// fixtures only: the meaning of a repeat's `count` (total plays); that a GP 7/8
/// `Midi` property already includes the capo (every real note here has capo 0,
/// so a capo'd file was never seen; on GP 6 the capo is added to the fret); and
/// the tempo unit (only 2, the quarter note, appears in the real files).
///
/// String and fret: a note keeps its [FretboardNotePosition] when its track is
/// a guitar (General MIDI program 24–31, or no program) whose tuning is a
/// Fretboard preset. A note with no string and fret in the file (a GP 6 voice,
/// keys or strings part) is **not discarded and not put on string 0 / fret 0**:
/// it is imported with its exact pitch, without a Fretboard position, and the
/// summary says how many.
library;

import 'dart:convert';
import 'dart:math' as math;

import 'package:xml/xml.dart';

import '../../models/fretboard.dart' show TuningName;
import '../../models/songwriter.dart';
import 'fretboard_rules.dart' show defaultFretboardFrets, tunings;
import 'guitar_pro_container_rules.dart';
import 'muzician_exchange_import_rules.dart' show muzicianExchangeTuning;
import 'writer_note_tracks_import_rules.dart';

export 'guitar_pro_container_rules.dart'
    show GuitarProImportException, guitarProImportMaxBytes;

/// What the conversion kept, changed and dropped.
class GuitarProImportReport {
  const GuitarProImportReport({
    required this.tempoBpm,
    required this.tracks,
    this.tempoChanges = 0,
    this.tempoClamped = false,
    this.tempoStartBpm = 0,
    this.tempoMinBpm = 0,
    this.tempoMaxBpm = 0,
    this.tempoUnitsNotQuarter = 0,
    this.timeSignatureChangesDropped = 0,
    this.timeSignatureFallback,
    this.timeSignatureRewrite,
    this.barsInOtherMeter = 0,
    this.notesBeyondBar = 0,
    this.keyChangesDropped = 0,
    this.notesTotal = 0,
    this.notesQuantized = 0,
    this.graceNotesDropped = 0,
    this.tiesMerged = 0,
    this.notesWithoutPitch = 0,
    this.unmappedPercussionHits = 0,
    this.pitchOnlyNotes = 0,
    this.pitchOnlyTracks = const [],
    this.unpositionedNotes = 0,
    this.unpositionedTracks = const [],
    this.fretboardTunings = const [],
    this.alternateEndingBars = 0,
    this.notes = const WriterNoteTracksReport(),
  });

  /// The project tempo.
  final int tempoBpm;

  /// Lanes created: pitched tracks plus the drum lane.
  final int tracks;

  /// Tempo automations that changed the tempo; collapsed into [tempoBpm].
  final int tempoChanges;

  /// The averaged tempo was outside the app's 20–300 BPM range.
  final bool tempoClamped;

  /// The file's first tempo, and its lowest and highest, in BPM.
  final int tempoStartBpm;
  final int tempoMinBpm;
  final int tempoMaxBpm;

  /// Tempo marks counted in a beat other than the quarter note: their number
  /// was used as quarter-note BPM, unconverted.
  final int tempoUnitsNotQuarter;

  /// Bars after the first whose time signature differs from the first.
  final int timeSignatureChangesDropped;

  /// Set when the file's meter has no Writer equivalent: the project is 4/4.
  final String? timeSignatureFallback;

  /// Set when the file's meter is written in another unit with the same bar
  /// length.
  final String? timeSignatureRewrite;

  /// Bars whose length differs from the project's bar.
  final int barsInOtherMeter;

  /// Notes that start after the end of the project's bar (in a longer bar).
  final int notesBeyondBar;

  /// Key changes after the first.
  final int keyChangesDropped;

  /// Notes in the file, drums and grace notes included, before anything was
  /// dropped. A note tied to the one before counts too.
  final int notesTotal;

  /// Notes whose start or end fell between Writer grid steps and moved to the
  /// nearest one (counted on the notes that were kept as notes).
  final int notesQuantized;

  /// Grace notes, which the Writer has no place for.
  final int graceNotesDropped;

  /// Notes joined to the note they continue (a tie), so one note sounds.
  final int tiesMerged;

  /// Notes with neither a pitch nor a string and fret to work one out.
  final int notesWithoutPitch;

  /// GP 6 percussion hits whose drum is not in the known map.
  final int unmappedPercussionHits;

  /// Pitched notes that have no string and fret in the file: imported by
  /// pitch, with no Fretboard position.
  final int pitchOnlyNotes;
  final List<String> pitchOnlyTracks;

  /// Notes that have a string and fret in the file but no position in the
  /// project (not a guitar track, or a tuning that is not a Fretboard preset).
  final int unpositionedNotes;
  final List<String> unpositionedTracks;

  /// For each lane with Fretboard positions: its name and the Fretboard tuning
  /// the positions are for.
  final List<(String label, TuningName tuning)> fretboardTunings;

  /// Bars that belong to an alternate ending (volta), which is not supported.
  final int alternateEndingBars;

  /// What the shared builder dropped, split or cut.
  final WriterNoteTracksReport notes;

  /// Notes of the file that are in the project, each counted once.
  int get notesKept =>
      notesTotal -
      graceNotesDropped -
      notesWithoutPitch -
      unmappedPercussionHits -
      notesBeyondBar -
      notes.drumNotesDropped -
      notes.outOfRangeNotesDropped -
      notes.notesPastLimitDropped -
      notes.repeatedNotesMerged;

  /// One-line outcome for the top of the summary.
  String get headline {
    final lanes = '$tracks ${tracks == 1 ? 'lane' : 'lanes'}';
    final sections =
        '${notes.sectionCount} ${notes.sectionCount == 1 ? 'section' : 'sections'}';
    final bars =
        '${notes.barsImported} ${notes.barsImported == 1 ? 'bar' : 'bars'}';
    final fretboard = notes.fretboardNotesImported > 0
        ? ' ${notes.fretboardNotesImported} keep their string and fret.'
        : '';
    return '$notesKept of the file\'s $notesTotal '
        '${notesTotal == 1 ? 'note' : 'notes'} imported, in $lanes, '
        '$bars over $sections.$fretboard';
  }

  static String _plural(int n, String one, String many) => n == 1 ? one : many;

  /// Plain-language lines for what came across, with a difference worth
  /// knowing: notes kept by pitch only, the lanes' Fretboard tunings, joined
  /// ties and repeats that became a section's repeat count. These are not
  /// losses, so the summary lists them apart from [losses].
  List<String> get carried {
    final plural = _plural;
    final lines = <String>[];
    if (fretboardTunings.isNotEmpty) {
      final parts = [
        for (final (label, tuning) in fretboardTunings)
          '“$label” in ${tunings[tuning]!.displayName}',
      ];
      lines.add(
        'String and fret are kept for ${parts.join(', ')}. They show while '
        'the Fretboard is on that tuning; with two tunings, switch the '
        'Fretboard to see the other one.',
      );
    }
    if (pitchOnlyNotes > 0) {
      lines.add(
        '$pitchOnlyNotes ${plural(pitchOnlyNotes, 'note has', 'notes have')} '
        'no string and fret in the file (${_names(pitchOnlyTracks)}): '
        '${plural(pitchOnlyNotes, 'it was', 'they were')} imported with '
        '${plural(pitchOnlyNotes, 'its', 'their')} exact pitch, but '
        '${plural(pitchOnlyNotes, 'has', 'have')} no position on the '
        'Fretboard (pick one in the performance editor).',
      );
    }
    if (unpositionedNotes > 0) {
      lines.add(
        '$unpositionedNotes ${plural(unpositionedNotes, 'note', 'notes')} '
        '(${_names(unpositionedTracks)}) '
        '${plural(unpositionedNotes, 'has', 'have')} a string and fret in the '
        'file, but the track is not a six-string guitar in a Fretboard tuning: '
        '${plural(unpositionedNotes, 'it was', 'they were')} imported by pitch '
        'only.',
      );
    }
    if (tiesMerged > 0) {
      lines.add(
        '$tiesMerged tied ${plural(tiesMerged, 'note was', 'notes were')} '
        'joined to the note before ${plural(tiesMerged, 'it', 'them')} '
        '(one longer note).',
      );
    }
    if (notes.repeatsKept > 0) {
      lines.add(
        '${notes.repeatsKept} ${plural(notes.repeatsKept, 'repeat became', 'repeats became')} '
        'a section repeat count.',
      );
    }
    return lines;
  }

  /// Plain-language list of what was lost or limited; never empty.
  List<String> get losses {
    final plural = _plural;
    final lines = <String>[];
    if (notesWithoutPitch > 0) {
      lines.add(
        '$notesWithoutPitch ${plural(notesWithoutPitch, 'note had', 'notes had')} '
        'neither a pitch nor a usable string and fret, and '
        '${plural(notesWithoutPitch, 'was', 'were')} skipped.',
      );
    }
    if (unmappedPercussionHits > 0) {
      lines.add(
        '$unmappedPercussionHits percussion '
        '${plural(unmappedPercussionHits, 'hit is', 'hits are')} on a drum '
        'this import does not know (Guitar Pro 6 drum map) and '
        '${plural(unmappedPercussionHits, 'was', 'were')} dropped.',
      );
    }
    if (tempoChanges > 0) {
      final range = tempoMinBpm != tempoMaxBpm
          ? ' (between $tempoMinBpm and $tempoMaxBpm BPM)'
          : '';
      lines.add(
        'The file starts at $tempoStartBpm BPM and changes tempo '
        '$tempoChanges ${tempoChanges == 1 ? 'time' : 'times'}$range; the '
        'Writer has one tempo, so the project uses the time-weighted average, '
        '$tempoBpm BPM'
        '${tempoClamped ? ' (limited to the app range of 20–300 BPM)' : ''}.',
      );
    } else if (tempoClamped) {
      lines.add('The tempo was limited to the app range of 20–300 BPM.');
    }
    if (tempoUnitsNotQuarter > 0) {
      lines.add(
        '$tempoUnitsNotQuarter tempo ${plural(tempoUnitsNotQuarter, 'mark counts', 'marks count')} '
        'in a beat other than the quarter note; the number was used as quarter '
        'notes per minute.',
      );
    }
    if (timeSignatureRewrite != null) lines.add(timeSignatureRewrite!);
    if (timeSignatureFallback != null) lines.add(timeSignatureFallback!);
    if (timeSignatureChangesDropped > 0) {
      lines.add(
        '$timeSignatureChangesDropped later time-signature '
        '${plural(timeSignatureChangesDropped, 'change was', 'changes were')} '
        'ignored; the whole song uses a single time signature'
        '${barsInOtherMeter > 0 ? ' ($barsInOtherMeter ${plural(barsInOtherMeter, 'bar has', 'bars have')} another length and keep their place, one Writer bar each)' : ''}.',
      );
    }
    if (notesBeyondBar > 0) {
      lines.add(
        '$notesBeyondBar ${plural(notesBeyondBar, 'note starts', 'notes start')} '
        'past the end of the project\'s bar, in a longer bar of the file, and '
        '${plural(notesBeyondBar, 'was', 'were')} dropped.',
      );
    }
    if (keyChangesDropped > 0) {
      lines.add(
        '$keyChangesDropped later key-signature '
        '${plural(keyChangesDropped, 'change was', 'changes were')} '
        'ignored; the project keeps the first key.',
      );
    }
    if (notesQuantized > 0) {
      lines.add(
        '$notesQuantized ${plural(notesQuantized, 'note', 'notes')} started or '
        'ended between Writer grid steps (4 per beat) and moved to the nearest '
        'step; tuplets and fine timing are flattened.',
      );
    }
    if (graceNotesDropped > 0) {
      lines.add(
        '$graceNotesDropped grace '
        '${plural(graceNotesDropped, 'note was', 'notes were')} left out.',
      );
    }
    if (notes.repeatsNotKept > 0) {
      lines.add(
        '${notes.repeatsNotKept} ${plural(notes.repeatsNotKept, 'repeat', 'repeats')} '
        'could not be kept (longer than a section, split by a section mark, or '
        'past the section limit): the passage plays once.',
      );
    }
    if (notes.repeatsClamped > 0) {
      lines.add(
        '${notes.repeatsClamped} repeat ${plural(notes.repeatsClamped, 'count was', 'counts were')} '
        'above $writerImportMaxRepeat and ${plural(notes.repeatsClamped, 'was', 'were')} '
        'limited to $writerImportMaxRepeat.',
      );
    }
    if (alternateEndingBars > 0) {
      lines.add(
        '$alternateEndingBars ${plural(alternateEndingBars, 'bar belongs', 'bars belong')} '
        'to an alternate ending (1st/2nd time), which the Writer does not '
        'model; all of them are kept in order.',
      );
    }
    lines.addAll(notes.lossLines);
    lines.add(
      'No chords were detected: a tab holds notes, not chords, so the project '
      'has no Harmony lane.',
    );
    lines.add(
      'Bends, slides, hammer-ons, harmonics, vibrato, dead notes, dynamics, '
      'lyrics, and the mixer and effects are not imported; voices are merged '
      'into one lane.',
    );
    return lines;
  }

  static String _names(List<String> labels) {
    if (labels.isEmpty) return 'no track';
    const limit = 4;
    final shown = labels.take(limit).map((l) => '“$l”').join(', ');
    return labels.length > limit
        ? '$shown and ${labels.length - limit} more'
        : shown;
  }
}

/// A mapped Guitar Pro file: the Writer project and what the conversion cost.
class GuitarProImport {
  const GuitarProImport({
    required this.project,
    required this.report,
    this.fretboardTuning,
  });

  final SongwriterProjectSnapshot project;
  final GuitarProImportReport report;

  /// The Fretboard tuning most of the imported string/fret notes are for, so
  /// the app can set the Fretboard to it; null when no note has a position.
  final TuningName? fretboardTuning;
}

/// Reads [bytes] as a Guitar Pro 6, 7 or 8 file and maps it onto a Writer
/// project named [name]. Throws [GuitarProImportException] when the file is
/// empty, not a Guitar Pro file, a Guitar Pro 3/4/5 file, damaged, or holds no
/// notes the Writer can import.
GuitarProImport importGuitarProFile(
  List<int> bytes, {
  String name = 'Imported Guitar Pro',
}) {
  final scoreBytes = readGuitarProScore(bytes);
  final XmlDocument document;
  try {
    document = XmlDocument.parse(utf8.decode(scoreBytes, allowMalformed: true));
  } catch (_) {
    throw const GuitarProImportException(
      'This Guitar Pro file is damaged: its score is not readable.',
    );
  }
  final root = document.rootElement;
  if (root.name.local != 'GPIF') {
    throw const GuitarProImportException(
      'This is not a Guitar Pro 6, 7 or 8 score (no GPIF data).',
    );
  }
  final score = _Score.read(root);
  return _map(score, name);
}

// ── Reading the score ────────────────────────────────────────────────────────

/// Guitar Pro's resolution: ticks per quarter note.
const _gpTicksPerQuarter = 960;

XmlElement? _child(XmlElement? e, String name) => e?.getElement(name);

String _text(XmlElement? e) => e?.innerText.trim() ?? '';

int? _int(String? s) => s == null ? null : int.tryParse(s.trim());

List<String> _words(XmlElement? e) {
  final t = _text(e);
  return t.isEmpty ? const [] : t.split(RegExp(r'\s+'));
}

/// The value of each `Property` of [properties]: its first child element's
/// text, by property name.
Map<String, String> _properties(XmlElement? properties) {
  final result = <String, String>{};
  if (properties == null) return result;
  for (final property in properties.childElements) {
    if (property.name.local != 'Property') continue;
    final name = property.getAttribute('name');
    if (name == null) continue;
    final value = property.childElements.firstOrNull;
    result[name] = _text(value);
  }
  return result;
}

class _MasterBar {
  _MasterBar({
    required this.numerator,
    required this.denominator,
    required this.key,
    required this.marker,
    required this.repeatStart,
    required this.repeatEnd,
    required this.repeatCount,
    required this.alternateEnding,
    required this.barIds,
  });

  final int numerator;
  final int denominator;
  final WriterKey? key;
  final String? marker;
  final bool repeatStart;
  final bool repeatEnd;
  final int repeatCount;
  final bool alternateEnding;
  final List<String> barIds;

  /// Start of the bar on the file's own timeline, in 960 ticks per quarter.
  int start = 0;

  /// Length of the bar on that timeline.
  int get length => numerator * (4 * _gpTicksPerQuarter) ~/ denominator;
}

class _Track {
  _Track({
    required this.label,
    required this.drumKit,
    required this.program,
    required this.tuning,
    required this.capo,
    required this.staffCount,
    required this.articulationMidi,
  });

  final String label;

  /// Declared a percussion track by its instrument.
  final bool drumKit;

  /// General MIDI program of the track's sound, when the file says.
  final int? program;

  /// Open strings, low to high; null when the track has no tuning.
  final List<int>? tuning;
  final int capo;
  final int staffCount;

  /// `OutputMidiNumber` of each percussion articulation, by index (GP 7/8).
  final List<int?> articulationMidi;

  /// Index of this track's first staff in a master bar's `Bars` list.
  int firstStaff = 0;
}

class _Tempo {
  const _Tempo(this.tick, this.bpm, this.quarterUnit);

  final int tick;
  final double bpm;
  final bool quarterUnit;
}

class _Score {
  _Score(this.tracks, this.bars, this.tempos);

  final List<_Track> tracks;
  final List<_MasterBar> bars;
  final List<_Tempo> tempos;

  late final Map<String, XmlElement> barById;
  late final Map<String, XmlElement> voiceById;
  late final Map<String, XmlElement> beatById;
  late final Map<String, XmlElement> noteById;
  late final Map<String, XmlElement> rhythmById;

  static Map<String, XmlElement> _index(XmlElement root, String list) {
    final result = <String, XmlElement>{};
    final container = root.getElement(list);
    if (container == null) return result;
    for (final element in container.childElements) {
      final id = element.getAttribute('id');
      if (id != null) result[id] = element;
    }
    return result;
  }

  static _Score read(XmlElement root) {
    final trackElements = _index(root, 'Tracks');
    final order = _words(_child(_child(root, 'MasterTrack'), 'Tracks'));
    final trackIds = order.isEmpty ? trackElements.keys.toList() : order;
    final tracks = <_Track>[];
    var staff = 0;
    for (final id in trackIds) {
      final element = trackElements[id];
      if (element == null) continue;
      final track = _readTrack(element, tracks.length);
      track.firstStaff = staff;
      staff += track.staffCount;
      tracks.add(track);
    }
    if (tracks.isEmpty) {
      throw const GuitarProImportException(
        'This Guitar Pro file has no tracks.',
      );
    }

    final masterBars = <_MasterBar>[];
    final masterBarList = root.getElement('MasterBars');
    if (masterBarList == null || masterBarList.childElements.isEmpty) {
      throw const GuitarProImportException('This Guitar Pro file has no bars.');
    }
    var start = 0;
    for (final element in masterBarList.childElements) {
      final time = _text(_child(element, 'Time')).split('/');
      var numerator = time.length == 2 ? _int(time[0]) ?? 4 : 4;
      var denominator = time.length == 2 ? _int(time[1]) ?? 4 : 4;
      if (numerator < 1 || denominator < 1) {
        numerator = 4;
        denominator = 4;
      }
      final keyElement = _child(element, 'Key');
      final sharps = _int(_text(_child(keyElement, 'AccidentalCount')));
      final minor = _text(_child(keyElement, 'Mode')).toLowerCase() == 'minor';
      final section = _child(element, 'Section');
      final markerText = _text(_child(section, 'Text'));
      final markerLetter = _text(_child(section, 'Letter'));
      final repeat = _child(element, 'Repeat');
      final bar = _MasterBar(
        numerator: numerator,
        denominator: denominator,
        key: sharps == null
            ? null
            : writerKeyFromSignature(sharps, minor ? 1 : 0),
        marker: markerText.isNotEmpty
            ? markerText
            : (markerLetter.isNotEmpty ? markerLetter : null),
        repeatStart: repeat?.getAttribute('start') == 'true',
        repeatEnd: repeat?.getAttribute('end') == 'true',
        repeatCount: _int(repeat?.getAttribute('count')) ?? 0,
        alternateEnding: _child(element, 'AlternateEndings') != null,
        barIds: _words(_child(element, 'Bars')),
      );
      bar.start = start;
      start += bar.length;
      masterBars.add(bar);
    }

    final tempos = <_Tempo>[];
    final automations = _child(_child(root, 'MasterTrack'), 'Automations');
    if (automations != null) {
      for (final automation in automations.childElements) {
        if (_text(_child(automation, 'Type')) != 'Tempo') continue;
        final barIndex = _int(_text(_child(automation, 'Bar'))) ?? 0;
        if (barIndex < 0 || barIndex >= masterBars.length) continue;
        final position =
            double.tryParse(_text(_child(automation, 'Position'))) ?? 0;
        final value = _words(_child(automation, 'Value'));
        final bpm = value.isEmpty ? null : double.tryParse(value[0]);
        if (bpm == null || bpm <= 0) continue;
        final unit = value.length > 1 ? value[1] : '2';
        final master = masterBars[barIndex];
        tempos.add(
          _Tempo(
            master.start + (position.clamp(0, 1) * master.length).round(),
            bpm,
            unit == '2',
          ),
        );
      }
    }

    final score = _Score(tracks, masterBars, tempos)
      ..barById = _index(root, 'Bars')
      ..voiceById = _index(root, 'Voices')
      ..beatById = _index(root, 'Beats')
      ..noteById = _index(root, 'Notes')
      ..rhythmById = _index(root, 'Rhythms');
    return score;
  }

  static _Track _readTrack(XmlElement element, int index) {
    final name = _text(_child(element, 'Name'));
    final staves = _child(
      element,
      'Staves',
    )?.childElements.where((e) => e.name.local == 'Staff').toList();
    // GP 7/8 keep the tuning and capo on each staff; GP 6 on the track.
    final propertyOwners = <XmlElement>[
      for (final staff in staves ?? const <XmlElement>[])
        if (_child(staff, 'Properties') != null) _child(staff, 'Properties')!,
      if (_child(element, 'Properties') != null) _child(element, 'Properties')!,
    ];
    List<int>? tuning;
    var capo = 0;
    for (final properties in propertyOwners) {
      for (final property in properties.childElements) {
        if (property.name.local != 'Property') continue;
        final propertyName = property.getAttribute('name');
        if (propertyName == 'Tuning' && tuning == null) {
          final pitches = _words(_child(property, 'Pitches'));
          final parsed = [for (final p in pitches) ?_int(p)];
          if (parsed.isNotEmpty && parsed.length == pitches.length) {
            tuning = parsed;
          }
        } else if (propertyName == 'CapoFret') {
          capo = math.max(capo, _int(_text(_child(property, 'Fret'))) ?? 0);
        }
      }
    }

    final instrumentSet = _child(element, 'InstrumentSet');
    final setType = _text(_child(instrumentSet, 'Type')).toLowerCase();
    final instrumentRef =
        (_child(element, 'Instrument')?.getAttribute('ref') ?? '')
            .toLowerCase();
    var drumKit =
        setType.contains('drum') ||
        setType.contains('percussion') ||
        instrumentRef.startsWith('drm');
    final articulationMidi = <int?>[];
    if (instrumentSet != null) {
      for (final articulation in instrumentSet.findAllElements(
        'Articulation',
      )) {
        articulationMidi.add(
          _int(_text(_child(articulation, 'OutputMidiNumber'))),
        );
      }
      for (final type in instrumentSet.findAllElements('Type')) {
        // An element that is not pitched marks a percussion instrument.
        if (type.parentElement?.name.local == 'Element') {
          final value = type.innerText.trim().toLowerCase();
          if (value.isNotEmpty && value != 'pitched') drumKit = true;
        }
      }
    }

    // The program of the sound that plays the track (GP 6 `GeneralMidi`, or
    // the first `Sound` of GP 7/8).
    int? program = _int(
      _text(_child(_child(element, 'GeneralMidi'), 'Program')),
    );
    if (program == null) {
      final sound = _child(element, 'Sounds')?.getElement('Sound');
      program = _int(_text(_child(_child(sound, 'MIDI'), 'Program')));
    }

    return _Track(
      label: name.isEmpty ? 'Track ${index + 1}' : clipWriterLabel(name),
      drumKit: drumKit,
      program: program,
      tuning: tuning,
      capo: capo,
      staffCount: math.max(1, staves?.length ?? 1),
      articulationMidi: articulationMidi,
    );
  }
}

/// Duration of [rhythm] in 960-ticks-per-quarter units: note value, dots and
/// tuplets.
int _rhythmTicks(XmlElement? rhythm) {
  if (rhythm == null) return _gpTicksPerQuarter;
  final base = switch (_text(_child(rhythm, 'NoteValue'))) {
    'Whole' => 4 * _gpTicksPerQuarter,
    'Half' => 2 * _gpTicksPerQuarter,
    'Quarter' => _gpTicksPerQuarter,
    'Eighth' => _gpTicksPerQuarter ~/ 2,
    '16th' => _gpTicksPerQuarter ~/ 4,
    '32nd' => _gpTicksPerQuarter ~/ 8,
    '64th' => _gpTicksPerQuarter ~/ 16,
    '128th' => _gpTicksPerQuarter ~/ 32,
    '256th' => _gpTicksPerQuarter ~/ 64,
    _ => _gpTicksPerQuarter,
  };
  var ticks = base;
  final dots =
      _int(_child(rhythm, 'AugmentationDot')?.getAttribute('count')) ?? 0;
  if (dots > 0 && dots < 8) {
    ticks = base * ((1 << (dots + 1)) - 1) ~/ (1 << dots);
  }
  for (final tuplet in const ['PrimaryTuplet', 'SecondaryTuplet']) {
    final element = _child(rhythm, tuplet);
    final num = _int(element?.getAttribute('num')) ?? 1;
    final den = _int(element?.getAttribute('den')) ?? 1;
    if (num > 1 && den >= 1) ticks = (ticks * den + num ~/ 2) ~/ num;
  }
  return math.max(1, ticks);
}

/// One note as the file states it, before pitch and drum are resolved.
class _RawNote {
  _RawNote({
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

/// GP 6 percussion `Element`/`Variation` → General MIDI drum note, for the
/// drums observed in real GP 6 files (the same song's GP 8 file gives the
/// General MIDI note of every hit). Hits on other drums are dropped and
/// counted.
const _gp6Percussion = <(int, int), int>{
  (0, 0): 36, // kick
  (1, 0): 38, // snare
  (5, 0): 41, // low tom
  (6, 0): 45, // tom
  (7, 0): 47, // high tom
  (8, 0): 48, // high tom
  (10, 0): 42, // hi-hat closed
  (10, 2): 46, // hi-hat open
  (11, 0): 44, // hi-hat pedal
  (12, 0): 57, // crash
  (13, 0): 49, // crash
  (15, 0): 51, // ride (no Writer lane: dropped by the shared step)
  (15, 2): 53, // ride bell (no Writer lane)
};

// ── Mapping ──────────────────────────────────────────────────────────────────

GuitarProImport _map(_Score score, String name) {
  final bars = score.bars;

  // ── Walk every track's bars into raw notes ──────────────────────────────
  var graceNotes = 0;
  var lastBarWithNotes = -1;
  final rawByTrack = <List<_RawNote>>[];
  for (final track in score.tracks) {
    final notes = <_RawNote>[];
    for (var m = 0; m < bars.length; m++) {
      final master = bars[m];
      for (var s = 0; s < track.staffCount; s++) {
        final barIndex = track.firstStaff + s;
        if (barIndex >= master.barIds.length) continue;
        final bar = score.barById[master.barIds[barIndex]];
        if (bar == null) continue;
        final voiceIds = _words(_child(bar, 'Voices'));
        for (var v = 0; v < voiceIds.length; v++) {
          if (voiceIds[v] == '-1') continue;
          final voice = score.voiceById[voiceIds[v]];
          if (voice == null) continue;
          var offset = 0;
          for (final beatId in _words(_child(voice, 'Beats'))) {
            final beat = score.beatById[beatId];
            if (beat == null) continue;
            final rhythm =
                score.rhythmById[_child(beat, 'Rhythm')?.getAttribute('ref')];
            final duration = _rhythmTicks(rhythm);
            final noteIds = _words(_child(beat, 'Notes'));
            final grace = _child(beat, 'GraceNotes') != null;
            for (final noteId in noteIds) {
              final note = score.noteById[noteId];
              if (note == null) continue;
              if (grace) {
                graceNotes++;
                continue;
              }
              final props = _properties(_child(note, 'Properties'));
              final tie = _child(note, 'Tie');
              notes.add(
                _RawNote(
                  bar: m,
                  offset: offset,
                  duration: duration,
                  voice: v,
                  midi: _int(props['Midi']),
                  octave: _int(props['Octave']),
                  tone: _int(props['Tone']),
                  string: _int(props['String']),
                  fret: _int(props['Fret']),
                  element: _int(props['Element']),
                  variation: _int(props['Variation']),
                  articulation: _int(
                    _text(_child(note, 'InstrumentArticulation')),
                  ),
                  tieDestination: tie?.getAttribute('destination') == 'true',
                ),
              );
              lastBarWithNotes = math.max(lastBarWithNotes, m);
            }
            if (!grace) offset += duration;
          }
        }
      }
    }
    rawByTrack.add(notes);
  }

  var rawCount = graceNotes;
  for (final notes in rawByTrack) {
    rawCount += notes.length;
  }
  if (rawCount - graceNotes == 0) {
    throw const GuitarProImportException(
      'This Guitar Pro file contains no notes.',
    );
  }

  // ── Project config: meter, key, tempo ───────────────────────────────────
  final meter = resolveWriterMeter([
    for (final bar in bars) (bar.start, bar.numerator, bar.denominator),
  ]);
  final firstKey = bars.first.key;
  var keyChanges = 0;
  for (final bar in bars.skip(1)) {
    if (bar.key != null && bar.key != firstKey) keyChanges++;
  }
  final endTick = lastBarWithNotes < 0
      ? bars.last.start + bars.last.length
      : bars[lastBarWithNotes].start + bars[lastBarWithNotes].length;
  var tempoUnitsNotQuarter = 0;
  final tempoEvents = <(int tick, int microsPerQuarter)>[];
  for (final tempo in score.tempos) {
    if (!tempo.quarterUnit) tempoUnitsNotQuarter++;
    tempoEvents.add((tempo.tick, (60000000 / tempo.bpm).round()));
  }
  final tempo = averageWriterTempo(tempoEvents, endTick);
  final orderedTempos = stableSorted(
    score.tempos,
    (a, b) => a.tick.compareTo(b.tick),
  );
  final tempoValues = [for (final t in orderedTempos) t.bpm.round()];
  final config = SongwriterConfig(
    tempo: tempo.bpm,
    beatsPerBar: meter.beats,
    beatUnit: meter.unit,
    keyRoot: firstKey?.root,
    keyScaleName: firstKey?.scale,
  );
  final measureTicks = config.measureTicks;
  // The project's bar in file ticks: the same length as [measureTicks] steps.
  final projectBarLength = meter.beats * (4 * _gpTicksPerQuarter) ~/ meter.unit;
  final gridPerQuarter = config.ticksPerBeat * config.beatUnit ~/ 4;
  int grid(int tick) =>
      (tick * gridPerQuarter * 2 + _gpTicksPerQuarter) ~/
      (2 * _gpTicksPerQuarter);
  bool onGrid(int tick) => (tick * gridPerQuarter) % _gpTicksPerQuarter == 0;

  var barsInOtherMeter = 0;
  for (final bar in bars) {
    if (bar.length != projectBarLength) barsInOtherMeter++;
  }

  // ── Resolve each track's notes ──────────────────────────────────────────
  var quantized = 0;
  var tiesMerged = 0;
  var notesWithoutPitch = 0;
  var unmappedPercussion = 0;
  var notesBeyondBar = 0;
  var pitchOnly = 0;
  var unpositioned = 0;
  final pitchOnlyTracks = <String>[];
  final unpositionedTracks = <String>[];
  final fretboardTunings = <(String, TuningName)>[];
  final tuningVotes = <TuningName, int>{};
  final importedTracks = <ImportedNoteTrack>[];
  final drumNotes = <ImportedNote>[];

  for (var t = 0; t < score.tracks.length; t++) {
    final track = score.tracks[t];
    final raws = rawByTrack[t];
    if (raws.isEmpty) continue;
    final withElement = raws.where((n) => n.element != null).length;
    final isDrum = track.drumKit || withElement * 2 > raws.length;

    final tuning = track.tuning;
    final preset = tuning == null ? null : muzicianExchangeTuning(tuning);
    // A guitar sound (General MIDI 24–31), or a track that names none.
    final guitar =
        track.program == null || (track.program! >= 24 && track.program! <= 31);
    final fretted = !isDrum && guitar && preset != null;

    final notes = <ImportedNote>[];
    final openTies = <(int voice, int pitch), _ResolvedNote>{};
    final resolved = <_ResolvedNote>[];
    var trackPitchOnly = 0;
    var trackUnpositioned = 0;
    var trackFretboard = 0;

    for (final raw in raws) {
      int? pitch;
      FretboardNotePosition? position;
      var hasStringFret = false;
      if (isDrum) {
        pitch =
            raw.midi ??
            (raw.articulation != null &&
                    raw.articulation! >= 0 &&
                    raw.articulation! < track.articulationMidi.length
                ? track.articulationMidi[raw.articulation!]
                : null) ??
            (raw.element != null
                ? _gp6Percussion[(raw.element!, raw.variation ?? 0)]
                : null);
        if (pitch == null) {
          unmappedPercussion++;
          continue;
        }
      } else {
        hasStringFret = raw.string != null && raw.fret != null;
        final stringTuning =
            tuning != null &&
                raw.string != null &&
                raw.string! >= 0 &&
                raw.string! < tuning.length
            ? tuning[raw.string!]
            : null;
        pitch =
            raw.midi ??
            (raw.octave != null && raw.tone != null
                ? raw.octave! * 12 + raw.tone!
                : null) ??
            (stringTuning != null && raw.fret != null
                ? stringTuning + raw.fret! + track.capo
                : null);
        if (pitch == null) {
          notesWithoutPitch++;
          continue;
        }
        if (hasStringFret && fretted && stringTuning != null) {
          final fret = pitch - stringTuning;
          if (fret >= 0 && fret <= defaultFretboardFrets) {
            position = FretboardNotePosition(
              // GP counts strings from the lowest; the Writer from the highest.
              stringIndex: tuning!.length - 1 - raw.string!,
              fret: fret,
            );
          }
        }
      }

      // A tie continues the note before it: one longer note.
      if (raw.tieDestination && !isDrum) {
        final open = openTies[(raw.voice, pitch)];
        final start = bars[raw.bar].start + raw.offset;
        if (open != null && open.endAbs == start) {
          open.raw.duration += raw.duration;
          open.endAbs += raw.duration;
          tiesMerged++;
          continue;
        }
      }
      if (!isDrum) {
        if (!hasStringFret) {
          trackPitchOnly++;
        } else if (position == null) {
          trackUnpositioned++;
        }
      }
      final note = _ResolvedNote(
        raw,
        pitch,
        position,
        bars[raw.bar].start + raw.offset + raw.duration,
      );
      resolved.add(note);
      if (!isDrum) openTies[(raw.voice, pitch)] = note;
    }

    for (final note in resolved) {
      final raw = note.raw;
      if (raw.offset >= projectBarLength) {
        notesBeyondBar++;
        continue;
      }
      final start = raw.bar * measureTicks + grid(raw.offset);
      final length = math.max(
        1,
        grid(raw.offset + raw.duration) - grid(raw.offset),
      );
      if (!onGrid(raw.offset) || !onGrid(raw.offset + raw.duration)) {
        quantized++;
      }
      final imported = ImportedNote(
        midi: note.pitch,
        startTick: start,
        durationTicks: length,
        position: note.position,
      );
      if (isDrum) {
        drumNotes.add(imported);
      } else {
        notes.add(imported);
        if (note.position != null) trackFretboard++;
      }
    }

    if (!isDrum) {
      pitchOnly += trackPitchOnly;
      unpositioned += trackUnpositioned;
      if (trackPitchOnly > 0) pitchOnlyTracks.add(track.label);
      if (trackUnpositioned > 0) unpositionedTracks.add(track.label);
      if (trackFretboard > 0 && preset != null) {
        fretboardTunings.add((track.label, preset));
        tuningVotes[preset] = (tuningVotes[preset] ?? 0) + trackFretboard;
      }
      importedTracks.add(
        ImportedNoteTrack(
          label: track.label,
          notes: notes,
          sound: track.program == null
              ? MelodyLaneSound.piano
              : writerSoundForGmProgram(track.program!),
        ),
      );
    }
  }
  if (drumNotes.isNotEmpty) {
    importedTracks.add(
      ImportedNoteTrack(label: 'Drums', notes: drumNotes, isDrum: true),
    );
  }

  // ── Repeats, markers, then the shared builder ───────────────────────────
  // ASSUMPTION, checked on generated fixtures only (neither real file has a
  // repeat): a `Repeat` element's `count` is the total number of plays (2 =
  // played twice), and a close with no usable count means twice. If real files
  // say otherwise the count is off by one. The shared step limits it to
  // [writerImportMaxRepeat].
  final repeats = <ImportedRepeat>[];
  int? openRepeat;
  for (var i = 0; i < bars.length; i++) {
    if (bars[i].repeatStart) openRepeat = i;
    if (bars[i].repeatEnd) {
      repeats.add(
        ImportedRepeat(
          startBar: openRepeat ?? 0,
          endBar: i + 1,
          count: bars[i].repeatCount >= 2 ? bars[i].repeatCount : 2,
        ),
      );
      openRepeat = null;
    }
  }
  final built = buildWriterProjectFromNoteTracks(
    name: name,
    config: config,
    tracks: importedTracks,
    markers: [
      for (var i = 0; i < bars.length; i++)
        if (bars[i].marker != null)
          ImportedMarker(tick: i * measureTicks, name: bars[i].marker!),
    ],
    repeats: repeats,
  );
  if (built.report.notesImported + built.report.drumHitsImported == 0) {
    throw const GuitarProImportException(
      'This Guitar Pro file has no notes the Writer can import: its notes are '
      'outside the Roll range (A0–C8) or are drums with no Writer drum lane.',
    );
  }

  TuningName? fretboardTuning;
  var best = 0;
  for (final entry in tuningVotes.entries) {
    if (entry.value > best) {
      best = entry.value;
      fretboardTuning = entry.key;
    }
  }
  // Only lanes whose positions survived the builder are named in the report.
  final project = built.project;
  return GuitarProImport(
    project: project,
    fretboardTuning: fretboardTuning,
    report: GuitarProImportReport(
      tempoBpm: tempo.bpm,
      tracks: project.sections.isEmpty
          ? 0
          : project.sections.first.lanes.length,
      tempoChanges: tempo.changes,
      tempoClamped: tempo.clamped,
      tempoStartBpm: tempoValues.isEmpty ? tempo.bpm : tempoValues.first,
      tempoMinBpm: tempoValues.isEmpty
          ? tempo.bpm
          : tempoValues.reduce(math.min),
      tempoMaxBpm: tempoValues.isEmpty
          ? tempo.bpm
          : tempoValues.reduce(math.max),
      tempoUnitsNotQuarter: tempoUnitsNotQuarter,
      timeSignatureChangesDropped: meter.changesDropped,
      timeSignatureFallback: meter.fallback,
      timeSignatureRewrite: meter.rewrite,
      barsInOtherMeter: barsInOtherMeter,
      notesBeyondBar: notesBeyondBar,
      keyChangesDropped: keyChanges,
      notesTotal: rawCount,
      notesQuantized: quantized,
      graceNotesDropped: graceNotes,
      tiesMerged: tiesMerged,
      notesWithoutPitch: notesWithoutPitch,
      unmappedPercussionHits: unmappedPercussion,
      pitchOnlyNotes: pitchOnly,
      pitchOnlyTracks: pitchOnlyTracks,
      unpositionedNotes: unpositioned,
      unpositionedTracks: unpositionedTracks,
      fretboardTunings: fretboardTunings,
      alternateEndingBars: bars.where((b) => b.alternateEnding).length,
      notes: built.report,
    ),
  );
}

class _ResolvedNote {
  _ResolvedNote(this.raw, this.pitch, this.position, this.endAbs);

  final _RawNote raw;
  final int pitch;
  final FretboardNotePosition? position;

  /// End on the file's own timeline.
  int endAbs;
}
