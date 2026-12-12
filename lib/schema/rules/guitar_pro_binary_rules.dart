/// Reader of the binary Guitar Pro 3, 4 and 5 files (`.gp3`, `.gp4`, `.gp5`).
///
/// Pure and UI-free, written from the byte layouts observed in real files (and
/// checked against the notes, bars and tempo another reader finds in the same
/// files); no other reader's code, comments or structure is used. It fills the
/// same [GuitarProScore] the Guitar Pro 6/7/8 XML reader does, so one mapper
/// ([mapGuitarProScore]) imports every version.
///
/// What a file is, in the order it is read (all numbers little-endian):
///
/// * **Version**: one length byte and 30 bytes of text, `FICHIER GUITAR PRO
///   v3.00`, `v4.00`, `v4.06`, `v5.00` or `v5.10`. Any other version is refused.
/// * **Song info**: text fields (title … instructions, 8 of them before
///   version 5, 9 from it), then a list of notice lines. Text is an `int`
///   (length + 1), a length byte and the characters.
/// * **Global settings**: version 3 and 4 have a triplet-feel byte; 4 and 5
///   have lyrics; 5 has page-setup data (and, from 5.10, master-effect data);
///   then the tempo, the key, 64 MIDI channels of 12 bytes, and (5) 42 bytes
///   of directions and reverb; then the numbers of bars and tracks.
/// * **Bar headers**, one per bar: a flags byte (time-signature numerator and
///   denominator, repeat open, repeat close with its count, alternate ending,
///   marker, key change) and the values the flags announce.
/// * **Tracks**: flags (percussion), a 40-character name, the string count and
///   seven tuning slots (highest string first), the MIDI port and channel
///   (which pick the instrument in the channel table), the capo.
/// * **Bars of every track**, bar by bar and track by track: a number of
///   beats (version 5: for each of two voices) and each beat: flags, rest
///   status, duration (-2 whole … 4 sixty-fourth; dotted and tuplet flags),
///   optional chord diagram, text, effects and mixer change (a tempo change
///   can ride on it), then a byte of strings and one note per string: flags,
///   type (normal, tied, dead), dynamic, fret and effects.
///
/// Anything past what the Writer keeps (effects, mixer, chord diagrams, text,
/// lyrics) is read only to find the next field.
library;

import 'dart:convert' show latin1;
import 'dart:typed_data';

import 'guitar_pro_container_rules.dart'
    show GuitarProImportException, guitarProMaxRawNotes, guitarProTooManyNotes;
import 'guitar_pro_score_rules.dart';
import 'writer_note_tracks_import_rules.dart'
    show clipWriterLabel, writerKeyFromSignature;

/// The text every binary Guitar Pro file starts with (after a length byte).
const guitarProBinaryMagic = 'FICHIER GUITAR PRO';

/// Whether [bytes] begin like a binary Guitar Pro 3/4/5 file.
bool isGuitarProBinary(List<int> bytes) {
  if (bytes.length < 1 + guitarProBinaryMagic.length) return false;
  if (bytes[0] < guitarProBinaryMagic.length) return false;
  for (var i = 0; i < guitarProBinaryMagic.length; i++) {
    if (bytes[1 + i] != guitarProBinaryMagic.codeUnitAt(i)) return false;
  }
  return true;
}

GuitarProImportException _damaged() => const GuitarProImportException(
  'This Guitar Pro file is damaged or truncated and cannot be read.',
);

/// A version of the binary format: 3.00, 4.00, 4.06, 5.00 or 5.10.
class _Version {
  const _Version(this.major, this.minor);

  final int major;
  final int minor;

  bool get v3 => major == 3;
  bool get v4 => major == 4;
  bool get v5 => major == 5;
  bool get atLeast4 => major >= 4;
  bool get v510 => major == 5 && minor >= 10;
}

/// Reads bytes in order; every read past the end is a damaged file.
class _Cursor {
  _Cursor(this.bytes) : data = ByteData.sublistView(bytes);

  final Uint8List bytes;
  final ByteData data;
  int pos = 0;

  void _need(int n) {
    if (n < 0 || pos + n > bytes.length) throw _damaged();
  }

  int u8() {
    _need(1);
    return bytes[pos++];
  }

  int i8() {
    _need(1);
    return data.getInt8(pos++);
  }

  int i16() {
    _need(2);
    final v = data.getInt16(pos, Endian.little);
    pos += 2;
    return v;
  }

  int i32() {
    _need(4);
    final v = data.getInt32(pos, Endian.little);
    pos += 4;
    return v;
  }

  void skip(int n) {
    _need(n);
    pos += n;
  }

  /// A count that must be a plausible size, not a corrupt field.
  int count(int max) {
    final n = i32();
    if (n < 0 || n > max) throw _damaged();
    return n;
  }

  String _text(int length) {
    _need(length);
    final out = latin1.decode(bytes.sublist(pos, pos + length));
    pos += length;
    return out;
  }

  /// A length byte, then [field] characters of which the first `length` count.
  String fixedText(int field) {
    final length = u8();
    _need(field);
    final take = length < field ? length : field;
    final out = _text(take);
    pos += field - take;
    return out;
  }

  /// An `int` of (length + 1), then a length byte and the characters.
  String intByteText() {
    final size = i32();
    if (size < 1 || size > 1 << 20) throw _damaged();
    return fixedText(size - 1);
  }

  /// An `int` length, then the characters.
  String intText() {
    final size = i32();
    if (size < 0 || size > 1 << 20) throw _damaged();
    return _text(size);
  }
}

_Version _readVersion(_Cursor c) {
  final text = c.fixedText(30);
  final match = RegExp(r'^FICHIER GUITAR PRO v(\d+)\.(\d+)$').firstMatch(text);
  if (match == null) {
    throw const GuitarProImportException(
      'This is not a Guitar Pro 3, 4 or 5 file the Writer can read: its '
      'version line is not one of v3.00, v4.00, v4.06, v5.00 or v5.10.',
    );
  }
  final major = int.parse(match.group(1)!);
  final minor = int.parse(match.group(2)!);
  const known = {(3, 0), (4, 0), (4, 6), (5, 0), (5, 10)};
  if (!known.contains((major, minor))) {
    throw GuitarProImportException(
      'This is a Guitar Pro $major.${match.group(2)} file, a version the '
      'Writer cannot read. It reads Guitar Pro 3.00, 4.00, 4.06, 5.00 and '
      '5.10; open the file in Guitar Pro and save it as .gp (Guitar Pro 7/8), '
      'or export it as MIDI.',
    );
  }
  return _Version(major, minor);
}

class _Channel {
  const _Channel(this.program);

  final int program;
}

class _BarHeader {
  _BarHeader({
    required this.numerator,
    required this.denominator,
    required this.repeatOpen,
    required this.repeatClose,
    required this.alternateEnding,
    required this.marker,
    required this.keySharps,
    required this.keyMinor,
  });

  final int numerator;
  final int denominator;
  final bool repeatOpen;

  /// The count byte of a repeat close; null when the bar has none.
  final int? repeatClose;
  final bool alternateEnding;
  final String? marker;
  final int? keySharps;
  final bool keyMinor;
}

/// Reads [bytes], a binary Guitar Pro 3, 4 or 5 file, into a
/// [GuitarProScore]. Throws [GuitarProImportException] for another version or
/// a damaged file.
GuitarProScore readGuitarProBinary(
  List<int> bytes, {
  int maxNotes = guitarProMaxRawNotes,
}) {
  final c = _Cursor(bytes is Uint8List ? bytes : Uint8List.fromList(bytes));
  final v = _readVersion(c);

  // ── Song info ──────────────────────────────────────────────────────────
  final infoFields = v.v5 ? 9 : 8;
  for (var i = 0; i < infoFields; i++) {
    c.intByteText();
  }
  final notices = c.count(1 << 16);
  for (var i = 0; i < notices; i++) {
    c.intByteText();
  }

  // ── Global settings ────────────────────────────────────────────────────
  if (!v.v5) c.skip(1); // triplet feel
  if (v.atLeast4) {
    c.skip(4); // lyrics: the track they belong to
    for (var i = 0; i < 5; i++) {
      c.skip(4); // first bar of the line
      c.intText();
    }
  }
  if (v.v5) {
    if (v.v510) c.skip(19); // master effect: volume, reverb, equalizer
    c.skip(30); // page setup: size, margins, scale, header/footer flags
    for (var i = 0; i < 10; i++) {
      c.intByteText(); // page setup: title, subtitle … page number formats
    }
    c.intByteText(); // tempo name
  }
  final songTempo = c.i32();
  if (v.v510) c.skip(1); // hide tempo
  final int songKey;
  if (v.v3) {
    songKey = c.i32();
  } else if (v.v4) {
    songKey = c.i32();
    c.skip(1); // octave
  } else {
    songKey = c.i8();
    c.skip(4); // octave
  }
  final channels = <_Channel>[];
  for (var i = 0; i < 64; i++) {
    final program = c.i32();
    c.skip(8); // volume, balance, chorus, reverb, phaser, tremolo, 2 spare
    channels.add(_Channel(program));
  }
  if (v.v5) c.skip(42); // directions (19 numbers) and master reverb
  final barCount = c.count(1 << 14);
  final trackCount = c.count(64);
  if (barCount == 0) {
    throw const GuitarProImportException('This Guitar Pro file has no bars.');
  }
  if (trackCount == 0) {
    throw const GuitarProImportException('This Guitar Pro file has no tracks.');
  }

  // ── Bar headers ────────────────────────────────────────────────────────
  final headers = <_BarHeader>[];
  var numerator = 4;
  var denominator = 4;
  for (var i = 0; i < barCount; i++) {
    if (v.v5 && i > 0) c.skip(1);
    final flags = c.u8();
    if (flags & 0x01 != 0) numerator = c.i8();
    if (flags & 0x02 != 0) denominator = c.i8();
    if (numerator < 1 ||
        numerator > 99 ||
        denominator < 1 ||
        denominator > 64) {
      throw _damaged();
    }
    int? repeatClose;
    String? marker;
    int? keySharps;
    var keyMinor = false;
    if (v.v5) {
      if (flags & 0x08 != 0) repeatClose = c.i8();
      if (flags & 0x20 != 0) {
        marker = c.intByteText();
        c.skip(4);
      }
      if (flags & 0x40 != 0) {
        keySharps = c.i8();
        keyMinor = c.i8() != 0;
      }
      if (flags & 0x03 != 0) c.skip(4); // eighth-note beaming
      c.skip(1); // alternate-ending number, or a spare byte
      c.skip(1); // triplet feel
    } else {
      if (flags & 0x08 != 0) repeatClose = c.i8();
      if (flags & 0x10 != 0) c.skip(1);
      if (flags & 0x20 != 0) {
        marker = c.intByteText();
        c.skip(4);
      }
      if (flags & 0x40 != 0) {
        keySharps = c.i8();
        keyMinor = c.i8() != 0;
      }
    }
    headers.add(
      _BarHeader(
        numerator: numerator,
        denominator: denominator,
        repeatOpen: flags & 0x04 != 0,
        repeatClose: repeatClose,
        alternateEnding: flags & 0x10 != 0,
        marker: marker,
        keySharps: keySharps,
        keyMinor: keyMinor,
      ),
    );
  }
  // ── Tracks ─────────────────────────────────────────────────────────────
  final tracks = <GuitarProTrack>[];
  for (var t = 0; t < trackCount; t++) {
    if (v.v5 && (t == 0 || v.minor == 0)) c.skip(1);
    final flags = c.u8();
    final name = c.fixedText(40);
    final stringCount = c.i32();
    if (stringCount < 0 || stringCount > 7) throw _damaged();
    final tuning = <int>[];
    for (var i = 0; i < 7; i++) {
      final value = c.i32();
      if (i < stringCount) tuning.add(value);
    }
    final port = c.i32();
    final channel = c.i32();
    c.skip(4); // effect channel
    c.skip(4); // frets
    final capo = c.i32();
    c.skip(4); // colour
    if (v.v5) {
      c.skip(2 + 1 + 1); // display flags, auto accent, sound bank
      c.skip(1 + 12 + 12); // humanize, unknown, unknown
      c.skip(v.minor == 0 ? 15 : 16); // sound
      if (v.v510) {
        c.skip(4); // equalizer
        c.intByteText();
        c.intByteText();
      }
    }
    final channelIndex = (port - 1) * 16 + (channel - 1);
    final program = channelIndex >= 0 && channelIndex < channels.length
        ? channels[channelIndex].program
        : null;
    final drums = flags & 0x01 != 0;
    tracks.add(
      GuitarProTrack(
        label: name.trim().isEmpty
            ? 'Track ${t + 1}'
            : clipWriterLabel(name.trim()),
        drumKit: drums,
        program: program != null && program >= 0 && program <= 127
            ? program
            : null,
        // The file lists the highest string first; the shared score the lowest.
        tuning: tuning.reversed.toList(),
        capo: capo < 0 || capo > 24 ? 0 : capo,
      ),
    );
  }
  if (v.v5) c.skip(v.minor == 0 ? 2 : 1);

  // ── Bars of every track ────────────────────────────────────────────────
  final bars = <GuitarProBar>[];
  var start = 0;
  var currentKey = songKey;
  var currentMinor = false;
  for (var i = 0; i < headers.length; i++) {
    final h = headers[i];
    if (h.keySharps != null) {
      currentKey = h.keySharps!;
      currentMinor = h.keyMinor;
    }
    final bar = GuitarProBar(
      numerator: h.numerator,
      denominator: h.denominator,
      key: currentKey >= -7 && currentKey <= 7
          ? writerKeyFromSignature(currentKey, currentMinor ? 1 : 0)
          : null,
      marker: h.marker == null || h.marker!.trim().isEmpty
          ? null
          : clipWriterLabel(h.marker!.trim()),
      repeatStart: h.repeatOpen,
      repeatEnd: h.repeatClose != null,
      // Version 5 stores the total plays; 3 and 4 the repeats after the first.
      repeatCount: h.repeatClose == null
          ? 0
          : (v.v5 ? h.repeatClose! : h.repeatClose! + 1),
      alternateEnding: h.alternateEnding,
    );
    bar.start = start;
    start += bar.length;
    bars.add(bar);
  }

  final notes = [for (var t = 0; t < tracks.length; t++) <GuitarProRawNote>[]];
  final tempos = <GuitarProTempo>[
    if (songTempo > 0) GuitarProTempo(0, songTempo.toDouble(), true),
  ];
  final lastFret = [
    for (var t = 0; t < tracks.length; t++) <(int, int), int>{},
  ];
  var graceNotes = 0;
  var noteCount = 0;
  var lastBarWithNotes = -1;
  for (var m = 0; m < bars.length; m++) {
    for (var t = 0; t < tracks.length; t++) {
      final voices = v.v5 ? 2 : 1;
      for (var voice = 0; voice < voices; voice++) {
        final beats = c.count(1 << 12);
        var offsetScaled = 0;
        for (var b = 0; b < beats; b++) {
          final offset = _scaledToTicks(offsetScaled);
          final beat = _readBeat(c, v, tracks[t], voice);
          if (beat.tempo != null && beat.tempo! > 0) {
            tempos.add(
              GuitarProTempo(
                bars[m].start + offset,
                beat.tempo!.toDouble(),
                true,
              ),
            );
          }
          final ticks = _scaledToTicks(offsetScaled + beat.scaled) - offset;
          for (final note in beat.notes) {
            final raw = _toRaw(
              note,
              tracks[t],
              bar: m,
              offset: offset,
              duration: ticks < 1 ? 1 : ticks,
              voice: voice,
              lastFret: lastFret[t],
            );
            if (++noteCount > maxNotes) throw guitarProTooManyNotes();
            notes[t].add(raw);
            if (note.grace) graceNotes++;
            if (lastBarWithNotes < m) lastBarWithNotes = m;
          }
          if (!beat.empty) offsetScaled += beat.scaled;
        }
      }
      // Version 5 puts a line-break byte after each bar of each track but the
      // very last one.
      if (v.v5 && !(m == bars.length - 1 && t == tracks.length - 1)) c.skip(1);
    }
  }
  return GuitarProScore(
    tracks: tracks,
    bars: bars,
    tempos: tempos,
    notesByTrack: notes,
    graceNotes: graceNotes,
    lastBarWithNotes: lastBarWithNotes,
  );
}

/// A note as read from a beat, before its place in time is known.
class _BeatNote {
  _BeatNote({
    required this.string,
    required this.fret,
    required this.type,
    required this.grace,
  });

  /// 0-based, from the highest string.
  final int string;
  final int fret;

  /// 1 normal, 2 tied, 3 dead.
  final int type;
  final bool grace;
}

class _Beat {
  _Beat({
    required this.scaled,
    required this.empty,
    required this.notes,
    required this.tempo,
  });

  final int scaled;
  final bool empty;
  final List<_BeatNote> notes;
  final int? tempo;
}

GuitarProRawNote _toRaw(
  _BeatNote note,
  GuitarProTrack track, {
  required int bar,
  required int offset,
  required int duration,
  required int voice,
  required Map<(int, int), int> lastFret,
}) {
  final strings = track.tuning?.length ?? 0;
  var fret = note.fret;
  if (note.type == 2) {
    // A tied note carries no fret of its own: it is the note before it on the
    // same string.
    fret = lastFret[(voice, note.string)] ?? fret;
  } else {
    lastFret[(voice, note.string)] = fret;
  }
  final isDrum = track.drumKit;
  return GuitarProRawNote(
    bar: bar,
    offset: offset,
    duration: duration,
    voice: voice,
    midi: isDrum && fret >= 0 && fret <= 127 ? fret : null,
    octave: null,
    tone: null,
    // Shared scores count strings from the lowest.
    string: isDrum || fret < 0 ? null : strings - 1 - note.string,
    fret: isDrum || fret < 0 ? null : fret,
    element: null,
    variation: null,
    articulation: null,
    tieDestination: note.type == 2,
  );
}

/// Every beat length is counted in 1/[_scale] ticks, so a tuplet's parts add
/// up exactly (360360 is the least common multiple of 1 to 13, the tuplets
/// Guitar Pro offers).
const _scale = 360360;

int _beatScaled(int duration, bool dotted, int tuplet) {
  if (duration < -2 || duration > 5) throw _damaged();
  var ticks = (4 * guitarProTicksPerQuarter) >> (duration + 2);
  if (dotted) ticks = ticks * 3 ~/ 2;
  var scaled = ticks * _scale;
  if (tuplet > 1) {
    // n notes in the time of the largest power of two below n (3 -> 2,
    // 5 to 7 -> 4, 9 to 13 -> 8); a 2 stays as it is.
    var times = 1;
    while (times * 2 < tuplet) {
      times *= 2;
    }
    if (tuplet == 2) times = 2;
    scaled = scaled * times ~/ tuplet;
  }
  return scaled < _scale ~/ 64 ? _scale ~/ 64 : scaled;
}

int _scaledToTicks(int scaled) => (scaled + _scale ~/ 2) ~/ _scale;

_Beat _readBeat(_Cursor c, _Version v, GuitarProTrack track, int voice) {
  final flags = c.u8();
  var status = 1;
  if (flags & 0x40 != 0) status = c.u8();
  final duration = c.i8();
  var tuplet = 1;
  if (flags & 0x20 != 0) {
    tuplet = c.i32();
    if (tuplet < 0 || tuplet > 64) throw _damaged();
  }
  final scaled = _beatScaled(duration, flags & 0x01 != 0, tuplet);
  if (flags & 0x02 != 0) _skipChord(c, v);
  if (flags & 0x04 != 0) c.intByteText();
  if (flags & 0x08 != 0) _skipBeatEffects(c, v);
  int? tempo;
  if (flags & 0x10 != 0) tempo = _readMixChange(c, v);
  final stringFlags = c.u8();
  final notes = <_BeatNote>[];
  final strings = track.tuning?.length ?? 0;
  for (var bit = 6; bit >= 0; bit--) {
    if (stringFlags & (1 << bit) == 0) continue;
    final string = 6 - bit; // 0-based from the highest
    if (string >= strings) throw _damaged();
    notes.add(_readNote(c, v, string));
  }
  if (v.v5) {
    final flags2 = c.i16();
    if (flags2 & 0x0800 != 0) c.skip(1);
  }
  return _Beat(
    scaled: scaled,
    empty: status == 0 && notes.isEmpty,
    notes: notes,
    tempo: tempo,
  );
}

_BeatNote _readNote(_Cursor c, _Version v, int string) {
  final flags = c.u8();
  var type = 1;
  if (flags & 0x20 != 0) type = c.u8();
  if (flags & 0x01 != 0 && !v.v5) c.skip(2); // time-independent duration
  if (flags & 0x10 != 0) c.skip(1); // dynamic
  var fret = 0;
  if (flags & 0x20 != 0) fret = c.i8();
  if (flags & 0x80 != 0) c.skip(2); // fingering
  if (flags & 0x01 != 0 && v.v5) c.skip(8); // duration percent
  if (v.v5) c.skip(1); // second flags: swap accidentals
  var grace = false;
  if (flags & 0x08 != 0) grace = _skipNoteEffects(c, v);
  return _BeatNote(string: string, fret: fret, type: type, grace: grace);
}

void _skipBend(_Cursor c) {
  c.skip(1); // type
  c.skip(4); // value
  final points = c.count(1 << 8);
  c.skip(points * 9); // position, value, vibrato
}

/// Skips the effects of a note; whether it has a grace note.
bool _skipNoteEffects(_Cursor c, _Version v) {
  final flags1 = c.u8();
  final flags2 = v.atLeast4 ? c.u8() : 0;
  var grace = false;
  if (flags1 & 0x01 != 0) _skipBend(c);
  if (flags1 & 0x10 != 0) {
    c.skip(v.v5 ? 5 : 4);
    grace = true;
  }
  if (flags2 & 0x04 != 0) c.skip(1); // tremolo picking
  if (flags2 & 0x08 != 0) c.skip(1); // slide
  if (flags2 & 0x10 != 0) {
    final harmonic = c.u8();
    if (v.v5) {
      if (harmonic == 2) c.skip(3);
      if (harmonic == 3) c.skip(1);
    }
  }
  if (flags2 & 0x20 != 0) c.skip(2); // trill
  return grace;
}

void _skipBeatEffects(_Cursor c, _Version v) {
  final flags1 = c.u8();
  final flags2 = v.atLeast4 ? c.u8() : 0;
  if (flags1 & 0x20 != 0) {
    c.skip(1); // tap / slap / pop
    if (v.v3) c.skip(4);
  }
  if (flags2 & 0x04 != 0) _skipBend(c);
  if (flags1 & 0x40 != 0) c.skip(2); // stroke
  if (flags2 & 0x02 != 0) c.skip(1); // pick stroke
}

void _skipChord(_Cursor c, _Version v) {
  if (v.v5) {
    c.skip(17);
    c.fixedText(21);
    c.skip(4 + 4 + 28 + 32);
    return;
  }
  final header = c.u8();
  if (header == 0) {
    c.intByteText();
    final firstFret = c.i32();
    if (firstFret != 0) c.skip(6 * 4);
    return;
  }
  if (v.v3) {
    // Version 3 stores the root, type and extension as 4-byte numbers.
    c.skip(25);
    c.fixedText(22);
    c.skip(12 + 4 + 28 + 32);
    return;
  }
  c.skip(16);
  c.fixedText(22);
  c.skip(3 + 4 + 28 + 32);
}

/// Skips a mixer change; the tempo it sets, when it sets one.
int? _readMixChange(_Cursor c, _Version v) {
  c.skip(1); // instrument
  if (v.v5) c.skip(16);
  final volume = c.i8();
  final balance = c.i8();
  final chorus = c.i8();
  final reverb = c.i8();
  final phaser = c.i8();
  final tremolo = c.i8();
  if (v.v5) c.intByteText();
  final tempo = c.i32();
  for (final value in [volume, balance, chorus, reverb, phaser, tremolo]) {
    if (value >= 0) c.skip(1);
  }
  if (tempo >= 0) {
    c.skip(1);
    if (v.v510) c.skip(1);
  }
  if (v.atLeast4) c.skip(1); // applies to all tracks
  if (v.v5) {
    c.skip(1); // wah
    if (v.v510) {
      c.intByteText();
      c.intByteText();
    }
  }
  return tempo >= 0 ? tempo : null;
}
