/// Binary Guitar Pro 3/4/5 files (`.gp3`, `.gp4`, `.gp5`) built in code for the
/// import tests: a small score model written out byte by byte in the layout of
/// each version. Nothing here comes from a third-party file.
library;

import 'dart:convert';
import 'dart:typed_data';

/// A note of a fixture beat.
class BinNote {
  const BinNote(
    this.string,
    this.fret, {
    this.type = 1,
    this.bend = false,
    this.grace = false,
  });

  /// 1-based, from the highest string (1 = high E on a guitar).
  final int string;
  final int fret;

  /// 1 normal, 2 tied to the note before on the same string, 3 dead.
  final int type;

  /// The note carries a bend; the reader has to skip its data.
  final bool bend;

  /// The note carries a grace note; the reader has to skip its data.
  final bool grace;
}

/// A beat of a fixture voice.
class BinBeat {
  const BinBeat(
    this.notes, {
    this.duration = 0,
    this.dotted = false,
    this.tuplet,
    this.rest = false,
    this.tempo,
    this.chord = false,
    this.text,
    this.stroke = false,
  });

  const BinBeat.rest({this.duration = 0, this.dotted = false})
    : notes = const [],
      tuplet = null,
      rest = true,
      tempo = null,
      chord = false,
      text = null,
      stroke = false;

  final List<BinNote> notes;

  /// -2 whole, -1 half, 0 quarter, 1 eighth, 2 sixteenth, 3 32nd, 4 64th.
  final int duration;
  final bool dotted;

  /// "Enters": 3 for a triplet.
  final int? tuplet;
  final bool rest;

  /// A mixer change that sets this tempo.
  final int? tempo;

  /// A chord diagram, whose bytes the reader has to skip.
  final bool chord;
  final String? text;
  final bool stroke;
}

/// A bar of a fixture: its header and, per track, the beats of each voice.
class BinBar {
  const BinBar(
    this.tracks, {
    this.numerator,
    this.denominator,
    this.repeatOpen = false,
    this.repeatClose,
    this.alternate = false,
    this.marker,
    this.keySharps,
    this.keyMinor = false,
  });

  /// `tracks[track][voice]` is the beats of that voice (version 5 has two
  /// voices; versions 3 and 4 use the first only).
  final List<List<List<BinBeat>>> tracks;
  final int? numerator;
  final int? denominator;
  final bool repeatOpen;

  /// The count byte written for a repeat close (as the file stores it).
  final int? repeatClose;
  final bool alternate;
  final String? marker;
  final int? keySharps;
  final bool keyMinor;

  /// A one-track, one-voice bar.
  factory BinBar.of(
    List<BinBeat> beats, {
    int? numerator,
    int? denominator,
    bool repeatOpen = false,
    int? repeatClose,
    bool alternate = false,
    String? marker,
    int? keySharps,
    bool keyMinor = false,
  }) => BinBar(
    [
      [beats],
    ],
    numerator: numerator,
    denominator: denominator,
    repeatOpen: repeatOpen,
    repeatClose: repeatClose,
    alternate: alternate,
    marker: marker,
    keySharps: keySharps,
    keyMinor: keyMinor,
  );
}

class BinTrack {
  const BinTrack(
    this.name, {
    this.tuning = const [64, 59, 55, 50, 45, 40],
    this.drums = false,
    this.capo = 0,
    this.program = 25,
    this.channel = 1,
  });

  final String name;

  /// MIDI notes, highest string first, as the file lists them.
  final List<int> tuning;
  final bool drums;
  final int capo;

  /// General MIDI program stored in the channel table.
  final int program;

  /// 1-based channel on port 1.
  final int channel;
}

class _Out {
  final _bytes = BytesBuilder();

  void u8(int v) => _bytes.addByte(v & 0xFF);

  void i16(int v) {
    u8(v);
    u8(v >> 8);
  }

  void i32(int v) {
    u8(v);
    u8(v >> 8);
    u8(v >> 16);
    u8(v >> 24);
  }

  void zeros(int n) => _bytes.add(Uint8List(n));

  /// A length byte, then [field] characters, padded with zeros.
  void fixedText(String text, int field) {
    final data = latin1.encode(text);
    u8(data.length);
    _bytes.add(data);
    zeros(field - data.length);
  }

  /// An int of (length + 1), a length byte and the characters.
  void intByteText(String text) {
    final data = latin1.encode(text);
    i32(data.length + 1);
    u8(data.length);
    _bytes.add(data);
  }

  void intText(String text) {
    final data = latin1.encode(text);
    i32(data.length);
    _bytes.add(data);
  }

  Uint8List done() => _bytes.toBytes();
}

/// Writes a binary Guitar Pro file of [version] (`3.00`, `4.00`, `4.06`,
/// `5.00` or `5.10`).
///
/// [songKey] is the key (sharps, negative for flats) written in the song
/// header; a bar's own key change goes in [BinBar.keySharps].
Uint8List guitarProBinary({
  required String version,
  required List<BinTrack> tracks,
  required List<BinBar> bars,
  int tempo = 120,
  int songKey = 0,
}) {
  final parts = version.split('.');
  final major = int.parse(parts[0]);
  final minor = int.parse(parts[1]);
  final v3 = major == 3;
  final v5 = major == 5;
  final v510 = v5 && minor >= 10;
  final o = _Out();

  o.fixedText('FICHIER GUITAR PRO v$version', 30);
  for (var i = 0; i < (v5 ? 9 : 8); i++) {
    o.intByteText(i == 0 ? 'Fixture' : '');
  }
  o.i32(1);
  o.intByteText('built in code');
  if (!v5) o.u8(0); // triplet feel
  if (!v3) {
    o.i32(0);
    for (var i = 0; i < 5; i++) {
      o.i32(0);
      o.intText('');
    }
  }
  if (v5) {
    if (v510) o.zeros(19);
    o.zeros(30);
    for (var i = 0; i < 10; i++) {
      o.intByteText('%TITLE%');
    }
    o.intByteText('Moderate');
  }
  o.i32(tempo);
  if (v510) o.u8(0);
  if (v3) {
    o.i32(songKey);
  } else if (!v5) {
    o.i32(songKey);
    o.u8(0);
  } else {
    o.u8(songKey);
    o.i32(0);
  }
  for (var channel = 0; channel < 64; channel++) {
    var program = 0;
    for (final t in tracks) {
      if (t.channel - 1 == channel) program = t.program;
    }
    o.i32(program);
    o.u8(100);
    o.zeros(7);
  }
  if (v5) o.zeros(42);
  o.i32(bars.length);
  o.i32(tracks.length);

  // Bar headers.
  var numerator = 4;
  var denominator = 4;
  for (var i = 0; i < bars.length; i++) {
    final bar = bars[i];
    if (v5 && i > 0) o.u8(0);
    var flags = 0;
    if (bar.numerator != null && bar.numerator != numerator) flags |= 0x01;
    if (bar.denominator != null && bar.denominator != denominator) {
      flags |= 0x02;
    }
    if (bar.repeatOpen) flags |= 0x04;
    if (bar.repeatClose != null) flags |= 0x08;
    if (bar.alternate) flags |= 0x10;
    if (bar.marker != null) flags |= 0x20;
    if (bar.keySharps != null) flags |= 0x40;
    o.u8(flags);
    if (flags & 0x01 != 0) {
      numerator = bar.numerator!;
      o.u8(numerator);
    }
    if (flags & 0x02 != 0) {
      denominator = bar.denominator!;
      o.u8(denominator);
    }
    if (v5) {
      if (bar.repeatClose != null) o.u8(bar.repeatClose!);
      if (bar.marker != null) {
        o.intByteText(bar.marker!);
        o.zeros(4);
      }
      if (bar.keySharps != null) {
        o.u8(bar.keySharps!);
        o.u8(bar.keyMinor ? 1 : 0);
      }
      if (flags & 0x03 != 0) o.zeros(4);
      o.u8(bar.alternate ? 1 : 0);
      o.u8(0); // triplet feel
    } else {
      if (bar.repeatClose != null) o.u8(bar.repeatClose!);
      if (bar.alternate) o.u8(1);
      if (bar.marker != null) {
        o.intByteText(bar.marker!);
        o.zeros(4);
      }
      if (bar.keySharps != null) {
        o.u8(bar.keySharps!);
        o.u8(bar.keyMinor ? 1 : 0);
      }
    }
  }

  // Tracks.
  for (var t = 0; t < tracks.length; t++) {
    final track = tracks[t];
    if (v5 && (t == 0 || minor == 0)) o.u8(0);
    o.u8(track.drums ? 0x01 : 0);
    o.fixedText(track.name, 40);
    o.i32(track.tuning.length);
    for (var i = 0; i < 7; i++) {
      o.i32(i < track.tuning.length ? track.tuning[i] : 0);
    }
    o.i32(1); // port
    o.i32(track.channel);
    o.i32(track.channel);
    o.i32(24); // frets
    o.i32(track.capo);
    o.zeros(4);
    if (v5) {
      o.zeros(4);
      o.zeros(1 + 12 + 12);
      o.zeros(minor == 0 ? 15 : 16);
      if (v510) {
        o.zeros(4);
        o.intByteText('Acoustic - Default');
        o.intByteText('Acoustic Tones');
      }
    }
  }
  if (v5) o.zeros(minor == 0 ? 2 : 1);

  // Bars of every track.
  for (var m = 0; m < bars.length; m++) {
    for (var t = 0; t < tracks.length; t++) {
      final voices = bars[m].tracks[t];
      for (var voice = 0; voice < (v5 ? 2 : 1); voice++) {
        final beats = voice < voices.length ? voices[voice] : const <BinBeat>[];
        o.i32(beats.length);
        for (final beat in beats) {
          _beat(o, beat, major: major, minor: minor);
        }
      }
      if (v5 && !(m == bars.length - 1 && t == tracks.length - 1)) o.u8(0);
    }
  }
  return o.done();
}

void _beat(_Out o, BinBeat beat, {required int major, required int minor}) {
  final v3 = major == 3;
  final v5 = major == 5;
  final v510 = v5 && minor >= 10;
  var flags = 0;
  if (beat.dotted) flags |= 0x01;
  if (beat.chord) flags |= 0x02;
  if (beat.text != null) flags |= 0x04;
  if (beat.stroke) flags |= 0x08;
  if (beat.tempo != null) flags |= 0x10;
  if (beat.tuplet != null) flags |= 0x20;
  if (beat.rest) flags |= 0x40;
  o.u8(flags);
  if (beat.rest) o.u8(2);
  o.u8(beat.duration);
  if (beat.tuplet != null) o.i32(beat.tuplet!);
  if (beat.chord) {
    if (v5) {
      o.u8(1);
      o.zeros(16);
      o.fixedText('Am', 21);
      o.zeros(4 + 4 + 28 + 32);
    } else if (v3) {
      o.u8(1);
      o.zeros(25);
      o.fixedText('Am', 22);
      o.zeros(12 + 4 + 28 + 32);
    } else {
      o.u8(1);
      o.zeros(16);
      o.fixedText('Am', 22);
      o.zeros(3 + 4 + 28 + 32);
    }
  }
  if (beat.text != null) o.intByteText(beat.text!);
  if (beat.stroke) {
    o.u8(0x40); // flags 1: stroke
    if (!v3) o.u8(0);
    o.u8(2);
    o.u8(0);
  }
  if (beat.tempo != null) {
    o.u8(0); // instrument
    if (v5) o.zeros(16);
    for (var i = 0; i < 6; i++) {
      o.u8(0xFF); // -1: unchanged
    }
    if (v5) o.intByteText('');
    o.i32(beat.tempo!);
    o.u8(0); // tempo transition
    if (v510) o.u8(0);
    if (!v3) o.u8(0); // applies to all tracks
    if (v5) {
      o.u8(0); // wah
      if (v510) {
        o.intByteText('');
        o.intByteText('');
      }
    }
  }
  var strings = 0;
  for (final note in beat.notes) {
    strings |= 1 << (7 - note.string);
  }
  o.u8(strings);
  final sorted = [...beat.notes]..sort((a, b) => a.string - b.string);
  for (final note in sorted) {
    var nf = 0x20 | 0x10;
    if (note.bend || note.grace) nf |= 0x08;
    o.u8(nf);
    o.u8(note.type);
    o.u8(6); // dynamic
    o.u8(note.fret);
    if (v5) o.u8(0);
    if (note.bend || note.grace) {
      final flags1 = (note.bend ? 0x01 : 0) | (note.grace ? 0x10 : 0);
      o.u8(flags1);
      if (!v3) o.u8(0);
      if (note.bend) {
        o.u8(1);
        o.i32(100);
        o.i32(2);
        for (var p = 0; p < 2; p++) {
          o.i32(p * 6);
          o.i32(p * 4);
          o.u8(0);
        }
      }
      if (note.grace) o.zeros(v5 ? 5 : 4);
    }
  }
  if (v5) o.i16(0);
}

/// Cuts [bytes] to its first [length] bytes.
Uint8List truncated(Uint8List bytes, int length) =>
    Uint8List.sublistView(bytes, 0, length);
