/// Standard MIDI File import rules.
///
/// Pure, UI-free mapping from the bytes of a `.mid` / `.midi` file onto a
/// Writer project, through the shared note-track step
/// ([buildWriterProjectFromNoteTracks]). This is "get the notes into the
/// Writer", not a round trip, and the Writer model is narrower than a MIDI
/// file, so every loss is counted in [MidiImportReport]:
///
/// * **One tempo.** The project takes the song's time-weighted average tempo;
///   the file's tempo changes are collapsed.
/// * **One time signature.** The first one wins; later changes are dropped.
/// * **Grid.** Notes are rounded to the Writer grid (4 ticks per beat, 2 for
///   x/8), so humanized timing, swing, triplets and 32nds flatten.
/// * **Dropped:** velocity, pitch bend, aftertouch, sustain/modulation and
///   every controller but channel volume (CC7) and pan (CC10), sysex.
/// * **Length:** at most 32 bars per section (longer songs become several
///   sections) and 256 bars per song.
/// * **Instruments:** the first General MIDI program of a channel picks the
///   lane sound (guitars → clean/distorted guitar, everything else → piano).
///
/// Key signature → project key, marker → section name, track name → lane
/// label, channel 10 (index 9) → the Drum lane. Chords are not in a MIDI file
/// and are not detected.
library;

import 'dart:math' as math;

import 'package:dart_midi_pro/dart_midi_pro.dart';

import '../../models/songwriter.dart';
import 'writer_note_tracks_import_rules.dart';

/// Largest file the import reads, in bytes.
const midiImportMaxBytes = 10 * 1024 * 1024;

/// Thrown when a file cannot be imported. [message] is written for the user.
class MidiImportException implements Exception {
  const MidiImportException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// What the conversion kept, changed and dropped.
class MidiImportReport {
  const MidiImportReport({
    required this.tempoBpm,
    required this.ticksPerQuarter,
    required this.tracks,
    this.tempoChanges = 0,
    this.tempoClamped = false,
    this.timeSignatureChangesDropped = 0,
    this.timeSignatureFallback,
    this.timeSignatureRewrite,
    this.keyChangesDropped = 0,
    this.notesTotal = 0,
    this.notesQuantized = 0,
    this.notes = const WriterNoteTracksReport(),
  });

  /// The project tempo.
  final int tempoBpm;

  /// The file's resolution, pulses per quarter note.
  final int ticksPerQuarter;

  /// Lanes created: pitched tracks plus the drum lane.
  final int tracks;

  /// Times the file's tempo changed to another value (the first tempo is not
  /// a change). Collapsed into [tempoBpm].
  final int tempoChanges;

  /// The averaged tempo was outside the app's 20–300 BPM range.
  final bool tempoClamped;

  /// Time-signature events after the first that changed the meter.
  final int timeSignatureChangesDropped;

  /// Set when the file's meter has no Writer equivalent: the project is 4/4.
  final String? timeSignatureFallback;

  /// Set when the file's meter is written in another unit with the same bar
  /// length (x/2 in quarters, even x/16 in eighths).
  final String? timeSignatureRewrite;

  /// Key-signature events that differ from the first one; the project has one
  /// key.
  final int keyChangesDropped;

  /// Notes in the file, drums included, before anything was dropped.
  final int notesTotal;

  /// Notes of [notesTotal] whose start or end fell between Writer grid steps
  /// and moved to the nearest one. Counted on the file's notes, so it includes
  /// notes later dropped for another reason.
  final int notesQuantized;

  /// What the shared builder dropped, split or cut.
  final WriterNoteTracksReport notes;

  /// Plain-language list of what was lost; empty when nothing was.
  List<String> get losses {
    final lines = <String>[];
    if (tempoChanges > 0) {
      lines.add(
        'The file changes tempo $tempoChanges '
        '${tempoChanges == 1 ? 'time' : 'times'}; the Writer has one tempo, '
        'so the project uses the average, $tempoBpm BPM'
        '${tempoClamped ? ' (limited to the app range of 20–300 BPM)' : ''}.',
      );
    } else if (tempoClamped) {
      lines.add('The tempo was limited to the app range of 20–300 BPM.');
    }
    if (timeSignatureRewrite != null) lines.add(timeSignatureRewrite!);
    if (timeSignatureFallback != null) lines.add(timeSignatureFallback!);
    if (timeSignatureChangesDropped > 0) {
      lines.add(
        '$timeSignatureChangesDropped later time-signature '
        '${timeSignatureChangesDropped == 1 ? 'change was' : 'changes were'} '
        'ignored; the whole song uses a single time signature.',
      );
    }
    if (keyChangesDropped > 0) {
      lines.add(
        '$keyChangesDropped later key-signature '
        '${keyChangesDropped == 1 ? 'change was' : 'changes were'} '
        'ignored; the project keeps the first key.',
      );
    }
    if (notesQuantized > 0) {
      lines.add(
        '$notesQuantized of the file\'s $notesTotal notes (drums included) '
        'started or ended between Writer grid steps (4 per beat) and moved to '
        'the nearest step; swing, triplets and fine timing are flattened.',
      );
    }
    if (notes.notesSplitAtSections > 0) {
      lines.add(
        '${notes.notesSplitAtSections} held '
        '${notes.notesSplitAtSections == 1 ? 'note was' : 'notes were'} '
        'split where a section ends, so it sounds again at the next section.',
      );
    }
    if (notes.drumNotesDropped > 0) {
      lines.add(
        '${notes.drumNotesDropped} drum '
        '${notes.drumNotesDropped == 1 ? 'note has' : 'notes have'} no '
        'Writer drum lane (ride, rim, cowbell…) and '
        '${notes.drumNotesDropped == 1 ? 'was' : 'were'} dropped.',
      );
    }
    if (notes.outOfRangeNotesDropped > 0) {
      lines.add(
        '${notes.outOfRangeNotesDropped} '
        '${notes.outOfRangeNotesDropped == 1 ? 'note was' : 'notes were'} '
        'outside the Roll range (A0–C8) and dropped.',
      );
    }
    if (notes.repeatedNotesMerged > 0) {
      lines.add(
        '${notes.repeatedNotesMerged} '
        '${notes.repeatedNotesMerged == 1 ? 'note or drum hit' : 'notes or drum hits'} '
        'fell on the same step as another of the same pitch or drum lane '
        '(kick is both 35 and 36) and '
        '${notes.repeatedNotesMerged == 1 ? 'was' : 'were'} merged into it.',
      );
    }
    if (notes.notesShortened > 0) {
      lines.add(
        '${notes.notesShortened} '
        '${notes.notesShortened == 1 ? 'note was' : 'notes were'} cut short: '
        'a pitch can only sound once at a time, so a note ends where the same '
        'pitch starts again'
        '${notes.barsTruncated > 0 ? ', or at the end of the imported song' : ''}.',
      );
    }
    if (notes.markersIgnored > 0) {
      lines.add(
        '${notes.markersIgnored} '
        '${notes.markersIgnored == 1 ? 'marker was' : 'markers were'} '
        'ignored: a project has at most $writerImportMaxSections sections.',
      );
    }
    if (notes.barsTruncated > 0) {
      lines.add(
        'The song was cut to $writerImportMaxBars bars; '
        '${notes.barsTruncated} bars at the end '
        '(${notes.notesPastLimitDropped} notes) were not imported.',
      );
    }
    lines.add(
      'No chords were detected: a MIDI file holds notes, not chords, so the '
      'project has no Harmony lane.',
    );
    lines.add(
      'Velocity, pitch bend, aftertouch and controllers other than volume '
      'and pan are not imported.',
    );
    return lines;
  }

  /// Notes of the file that are in the project, each counted once: the file's
  /// notes less those dropped (out of range, no drum lane, past the song
  /// limit) or merged into another. A note split at a section boundary is
  /// still one.
  int get notesKept =>
      notesTotal -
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
    return '$notesKept of the file\'s $notesTotal '
        '${notesTotal == 1 ? 'note' : 'notes'} imported, in $lanes, '
        '$bars over $sections.';
  }
}

/// A mapped MIDI file: the Writer project and what the conversion cost.
class MidiImport {
  const MidiImport({required this.project, required this.report});

  final SongwriterProjectSnapshot project;
  final MidiImportReport report;
}

/// Reads [bytes] as a Standard MIDI File and maps it onto a Writer project
/// named [name]. Throws [MidiImportException] when the file is empty, not a
/// MIDI file, damaged, uses SMPTE timing, or holds no notes.
MidiImport importMidiFile(List<int> bytes, {String name = 'Imported MIDI'}) {
  if (bytes.isEmpty) {
    throw const MidiImportException('This file is empty.');
  }
  if (bytes.length > midiImportMaxBytes) {
    throw const MidiImportException(
      'This file is too large to be a MIDI file the Writer can import '
      '(over 10 MB).',
    );
  }
  if (bytes.length < 4 || String.fromCharCodes(bytes.sublist(0, 4)) != 'MThd') {
    throw const MidiImportException(
      'This is not a Standard MIDI file (it does not start with an MThd '
      'header).',
    );
  }
  final MidiFile file;
  try {
    file = MidiParser().parseMidiFromBuffer(bytes);
  } catch (error) {
    throw MidiImportException(
      error is String && error.contains("Expected 'MHdr'")
          ? 'This is not a Standard MIDI file (it does not start with an '
                'MThd header).'
          : error is String && error.contains("Expected 'MTrk'")
          ? 'This MIDI file is damaged: a track does not start with an '
                'MTrk header.'
          : 'This MIDI file is damaged or truncated and cannot be read.',
    );
  }

  final header = file.header;
  if (header.framesPerSecond != null) {
    throw const MidiImportException(
      'This MIDI file uses SMPTE (frame-based) timing, which the Writer '
      'cannot import. Re-export it with musical (ticks per beat) timing.',
    );
  }
  final ppq = header.ticksPerBeat ?? 0;
  if (ppq <= 0) {
    throw const MidiImportException(
      'This MIDI file has no valid time division.',
    );
  }
  if (header.format == 2) {
    throw const MidiImportException(
      'This is a MIDI format 2 file (independent sequences), which the '
      'Writer cannot import. Re-export it as format 0 or 1.',
    );
  }

  final raw = _readEvents(file);
  if (raw.notes.isEmpty) {
    throw const MidiImportException('This MIDI file contains no notes.');
  }

  final meter = _meter(raw.timeSignatures);
  final tempo = _averageTempo(raw.tempos, raw.lastTick);
  final keys = stableSorted(raw.keySignatures, (a, b) => a.$1.compareTo(b.$1));
  final key = keys.isEmpty ? null : keys.first.$2;
  final keyChanges = keys.where((k) => k.$2 != key).length;
  final config = SongwriterConfig(
    tempo: tempo.bpm,
    beatsPerBar: meter.beats,
    beatUnit: meter.unit,
    keyRoot: key?.root,
    keyScaleName: key?.scale,
  );

  // Writer ticks per quarter note: 4 per beat, whatever the beat unit.
  final gridPerQuarter = config.ticksPerBeat * config.beatUnit ~/ 4;
  var quantized = 0;
  int grid(int tick) => (tick * gridPerQuarter * 2 + ppq) ~/ (2 * ppq);
  bool onGrid(int tick) => (tick * gridPerQuarter) % ppq == 0;

  final tracks = <ImportedNoteTrack>[];
  final drumNotes = <ImportedNote>[];
  for (final group in raw.groups) {
    final notes = <ImportedNote>[];
    for (final note in group.notes) {
      if (!onGrid(note.start) || !onGrid(note.end)) quantized++;
      final start = grid(note.start);
      final end = math.max(start + 1, grid(note.end));
      notes.add(
        ImportedNote(
          midi: note.pitch,
          startTick: start,
          durationTicks: end - start,
        ),
      );
    }
    if (group.channel == 9) {
      drumNotes.addAll(notes);
    } else {
      tracks.add(
        ImportedNoteTrack(
          label: group.label,
          notes: notes,
          sound: _soundForProgram(group.program),
          volume: group.volume,
          pan: group.pan,
        ),
      );
    }
  }
  if (drumNotes.isNotEmpty) {
    tracks.add(
      ImportedNoteTrack(label: 'Drums', notes: drumNotes, isDrum: true),
    );
  }

  final built = buildWriterProjectFromNoteTracks(
    name: name,
    config: config,
    tracks: tracks,
    markers: [
      for (final marker in raw.markers)
        ImportedMarker(tick: grid(marker.tick), name: marker.name),
    ],
  );
  final project = built.project;
  if (built.report.notesImported + built.report.drumHitsImported == 0) {
    throw const MidiImportException(
      'This MIDI file has no notes the Writer can import: its notes are '
      'outside the Roll range (A0–C8) or are drum sounds with no Writer '
      'drum lane.',
    );
  }

  return MidiImport(
    project: project,
    report: MidiImportReport(
      tempoBpm: tempo.bpm,
      ticksPerQuarter: ppq,
      tracks: project.sections.isEmpty
          ? 0
          : project.sections.first.lanes.length,
      tempoChanges: tempo.changes,
      tempoClamped: tempo.clamped,
      timeSignatureChangesDropped: meter.changesDropped,
      timeSignatureFallback: meter.fallback,
      timeSignatureRewrite: meter.rewrite,
      keyChangesDropped: keyChanges,
      notesTotal: raw.notes.length,
      notesQuantized: quantized,
      notes: built.report,
    ),
  );
}

// ── Reading ──────────────────────────────────────────────────────────────────

class _RawNote {
  const _RawNote(this.pitch, this.start, this.end, this.order);

  final int pitch;
  final int start;
  final int end;

  /// Position of the note-on in its track, to keep a stable order between
  /// notes that start on the same tick.
  final int order;
}

class _Group {
  _Group(this.trackIndex, this.channel);

  final int trackIndex;
  final int channel;
  final notes = <_RawNote>[];
  int program = 0;
  double volume = 1.0;
  double pan = 0.0;
  String label = '';
}

class _RawKey {
  const _RawKey(this.root, this.scale);

  @override
  bool operator ==(Object other) =>
      other is _RawKey && other.root == root && other.scale == scale;

  @override
  int get hashCode => Object.hash(root, scale);

  final int root;
  final String scale;
}

class _RawMarker {
  const _RawMarker(this.tick, this.name);

  final int tick;
  final String name;
}

class _RawFile {
  final groups = <_Group>[];
  final tempos = <(int tick, int microsPerQuarter)>[];
  final timeSignatures = <(int tick, int numerator, int denominator)>[];
  final markers = <_RawMarker>[];
  final keySignatures = <(int tick, _RawKey key)>[];
  int lastTick = 0;

  /// Every note of every group, for counting.
  Iterable<_RawNote> get notes => groups.expand((g) => g.notes);
}

_RawFile _readEvents(MidiFile file) {
  final raw = _RawFile();
  for (var t = 0; t < file.tracks.length; t++) {
    final groups = <int, _Group>{};
    final open = <(int channel, int pitch), List<(int tick, int order)>>{};
    var onCount = 0;
    final controllersSeen = <(int channel, int controller)>{};
    final volumeSeen = <int>{};
    final programSeen = <int>{};
    String? trackName;
    String? instrumentName;
    var tick = 0;

    _Group groupFor(int channel) =>
        groups.putIfAbsent(channel, () => _Group(t, channel));

    for (final event in file.tracks[t]) {
      tick += event.deltaTime;
      switch (event) {
        case NoteOnEvent():
          open.putIfAbsent((event.channel, event.noteNumber), () => []).add((
            tick,
            onCount++,
          ));
          groupFor(event.channel);
        case NoteOffEvent():
          final starts = open[(event.channel, event.noteNumber)];
          if (starts != null && starts.isNotEmpty) {
            final on = starts.removeAt(0);
            groupFor(event.channel).notes
                .add(_RawNote(event.noteNumber, on.$1, tick, on.$2));
          }
        case ProgramChangeMidiEvent():
          if (programSeen.add(event.channel)) {
            groupFor(event.channel).program = event.programNumber;
          }
        case ControllerEvent():
          if (event.controllerType == 7) {
            // A channel set to volume 0 before it plays would import muted:
            // the first volume above 0 is the one used.
            if (event.value > 0 && volumeSeen.add(event.channel)) {
              groupFor(event.channel).volume = (event.value / 127).clamp(0, 1);
            }
          } else if (controllersSeen.add((
            event.channel,
            event.controllerType,
          ))) {
            if (event.controllerType == 10) {
              groupFor(event.channel).pan = ((event.value - 64) / 63).clamp(
                -1,
                1,
              );
            }
          }
        case SetTempoEvent():
          if (event.microsecondsPerBeat > 0) {
            raw.tempos.add((tick, event.microsecondsPerBeat));
          }
        case TimeSignatureEvent():
          raw.timeSignatures.add((tick, event.numerator, event.denominator));
        case KeySignatureEvent():
          final key = _keyFor(event.key, event.scale);
          if (key != null) raw.keySignatures.add((tick, key));
        case MarkerEvent():
          raw.markers.add(_RawMarker(tick, event.text));
        case TrackNameEvent():
          trackName ??= event.text;
        case InstrumentNameEvent():
          instrumentName ??= event.text;
        default:
          break;
      }
    }
    // A note never switched off lasts to the end of its track.
    for (final entry in open.entries) {
      for (final start in entry.value) {
        groupFor(entry.key.$1).notes.add(
          _RawNote(
            entry.key.$2,
            start.$1,
            math.max(start.$1 + 1, tick),
            start.$2,
          ),
        );
      }
    }
    raw.lastTick = math.max(raw.lastTick, tick);

    final used = groups.values.where((g) => g.notes.isNotEmpty).toList()
      ..sort((a, b) => a.channel.compareTo(b.channel));
    final fallback = (trackName?.trim().isNotEmpty ?? false)
        ? trackName!.trim()
        : (instrumentName?.trim().isNotEmpty ?? false)
        ? instrumentName!.trim()
        : null;
    final pitched = used.where((g) => g.channel != 9).length;
    for (final group in used) {
      final ordered = stableSorted(
        group.notes,
        (a, b) => a.start.compareTo(b.start),
      );
      group.notes
        ..clear()
        ..addAll(ordered);
      if (group.channel == 9) {
        group.label = 'Drums';
      } else {
        final base = fallback ?? 'Track ${t + 1}';
        group.label = _clipLabel(
          pitched > 1 ? '$base · ${_gmFamily(group.program)}' : base,
        );
      }
      raw.groups.add(group);
    }
  }
  return raw;
}

String _clipLabel(String value) {
  final collapsed = value.replaceAll(RegExp(r'\s+'), ' ').trim();
  return collapsed.length <= 40 ? collapsed : collapsed.substring(0, 40).trim();
}

/// MIDI key signature (sharps −7…7, 0 major / 1 minor) → root pitch class and
/// scale name; null for a value outside that range.
_RawKey? _keyFor(int sharps, int scale) {
  if (sharps < -7 || sharps > 7 || (scale != 0 && scale != 1)) return null;
  final major = ((sharps * 7) % 12 + 12) % 12;
  return scale == 0
      ? _RawKey(major, 'major')
      : _RawKey((major + 9) % 12, 'minor');
}

const _gmFamilies = [
  'Piano',
  'Chromatic percussion',
  'Organ',
  'Guitar',
  'Bass',
  'Strings',
  'Ensemble',
  'Brass',
  'Reed',
  'Pipe',
  'Synth lead',
  'Synth pad',
  'Synth effects',
  'Ethnic',
  'Percussive',
  'Sound effects',
];

String _gmFamily(int program) => _gmFamilies[(program ~/ 8).clamp(0, 15)];

/// General MIDI program → Writer melody sound.
MelodyLaneSound _soundForProgram(int program) {
  if (program >= 29 && program <= 30) return MelodyLaneSound.distortedGuitar;
  if (program >= 24 && program <= 28 || program == 31) {
    return MelodyLaneSound.cleanGuitar;
  }
  return MelodyLaneSound.piano;
}

// ── Meter and tempo ──────────────────────────────────────────────────────────

class _Meter {
  const _Meter(
    this.beats,
    this.unit,
    this.changesDropped,
    this.fallback,
    this.rewrite,
  );

  final int beats;
  final int unit;
  final int changesDropped;
  final String? fallback;
  final String? rewrite;
}

/// The project meter from the file's first time signature in time (not in
/// track order); later events that change it are counted as dropped. x/2 is
/// written in quarters and even x/16 in eighths, so the grid stays 4 steps per
/// quarter, and the rewrite is reported.
_Meter _meter(List<(int tick, int numerator, int denominator)> unsorted) {
  if (unsorted.isEmpty) return const _Meter(4, 4, 0, null, null);
  final events = stableSorted(unsorted, (a, b) => a.$1.compareTo(b.$1));
  final first = events.first;
  var changes = 0;
  for (final event in events.skip(1)) {
    if (event.$2 != first.$2 || event.$3 != first.$3) changes++;
  }
  var beats = first.$2;
  var unit = first.$3;
  String? rewrite;
  if (unit == 2) {
    beats *= 2;
    unit = 4;
    rewrite =
        'The file\'s ${first.$2}/2 is counted in quarter notes: the project '
        'is in $beats/4, with the same bar length.';
  } else if (unit == 16 && beats.isEven) {
    beats ~/= 2;
    unit = 8;
    rewrite =
        'The file\'s ${first.$2}/16 is counted in eighth notes: the project '
        'is in $beats/8, with the same bar length.';
  }
  final supported =
      (unit == 4 || unit == 8 || unit == 16) && beats >= 1 && beats <= 32;
  if (!supported) {
    return _Meter(
      4,
      4,
      changes,
      'The time signature ${first.$2}/${first.$3} is not supported by the '
      'Writer; the project is in 4/4.',
      null,
    );
  }
  return _Meter(beats, unit, changes, null, rewrite);
}

class _Tempo {
  const _Tempo(this.bpm, this.changes, this.clamped);

  final int bpm;
  final int changes;
  final bool clamped;
}

/// The song's average tempo: total quarter notes over total time, weighting
/// every tempo by how long it lasts, up to [lastTick].
_Tempo _averageTempo(
  List<(int tick, int microsPerQuarter)> events,
  int lastTick,
) {
  if (events.isEmpty) return const _Tempo(120, 0, false);
  final ordered = stableSorted(events, (a, b) => a.$1.compareTo(b.$1));
  var changes = 0;
  for (var i = 1; i < ordered.length; i++) {
    if (ordered[i].$2 != ordered[i - 1].$2) changes++;
  }
  var weighted = 0.0;
  var current = 500000; // the MIDI default, 120 BPM, until the first event
  var at = 0;
  for (final event in ordered) {
    final tick = math.min(event.$1, lastTick);
    if (tick > at) {
      weighted += current * (tick - at);
      at = tick;
    }
    current = event.$2;
  }
  if (lastTick > at) weighted += current * (lastTick - at);
  final microsPerQuarter = lastTick == 0 ? current : weighted / lastTick;
  final bpm = (60000000 / microsPerQuarter).round();
  return _Tempo(bpm.clamp(20, 300), changes, bpm < 20 || bpm > 300);
}
