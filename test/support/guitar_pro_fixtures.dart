/// Guitar Pro 6/7/8 files built in code for the import tests: a GPIF score
/// described with a few small classes, packed as a `.gp` zip or a `.gpx`
/// `BCFZ`/`BCFS` file. Nothing here comes from a third-party file.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

/// One note of a fixture. Set what the format being imitated would write: GP 7/8
/// notes carry [midi] with [string]/[fret]; GP 6 notes carry [string]/[fret]
/// (tabbed) or [octave]/[tone] (pitch only), percussion [element]/[variation].
class FxNote {
  const FxNote({
    this.midi,
    this.string,
    this.fret,
    this.octave,
    this.tone,
    this.element,
    this.variation,
    this.articulation,
    this.tieDestination = false,
  });

  /// A GP 7/8 note on a string and fret: the file also states its pitch.
  const FxNote.tab(this.string, this.fret, {required int this.midi})
    : octave = null,
      tone = null,
      element = null,
      variation = null,
      articulation = null,
      tieDestination = false;

  /// A GP 6 note on a string and fret (no pitch property).
  const FxNote.tab6(this.string, this.fret)
    : midi = null,
      octave = null,
      tone = null,
      element = null,
      variation = null,
      articulation = null,
      tieDestination = false;

  /// A pitch-only GP 6 note: octave and tone (semitone 0–11), no string.
  const FxNote.pitch6(int this.octave, int this.tone)
    : midi = null,
      string = null,
      fret = null,
      element = null,
      variation = null,
      articulation = null,
      tieDestination = false;

  /// A pitch-only GP 7/8 note (a `Midi` property and nothing else).
  const FxNote.pitch(int this.midi)
    : octave = null,
      tone = null,
      string = null,
      fret = null,
      element = null,
      variation = null,
      articulation = null,
      tieDestination = false;

  final int? midi;
  final int? string;
  final int? fret;
  final int? octave;
  final int? tone;
  final int? element;
  final int? variation;
  final int? articulation;
  final bool tieDestination;

  FxNote tied() => FxNote(
    midi: midi,
    string: string,
    fret: fret,
    octave: octave,
    tone: tone,
    element: element,
    variation: variation,
    articulation: articulation,
    tieDestination: true,
  );
}

/// A beat: a rhythm and the notes sounding on it (none: a rest).
class FxBeat {
  const FxBeat(
    this.notes, {
    this.value = 'Quarter',
    this.dots = 0,
    this.tuplet,
    this.grace = false,
  });

  /// A rest of [value].
  const FxBeat.rest({this.value = 'Quarter'})
    : notes = const [],
      dots = 0,
      tuplet = null,
      grace = false;

  final List<FxNote> notes;
  final String value;
  final int dots;

  /// `(num, den)` of a tuplet: [num] beats in the time of [den].
  final (int, int)? tuplet;
  final bool grace;
}

/// A bar of a track: the beats of each voice.
class FxBar {
  const FxBar(this.voices);

  /// One voice of [beats].
  FxBar.of(List<FxBeat> beats) : voices = [beats];

  /// A bar of one whole-note rest.
  const FxBar.empty() : voices = const [];

  final List<List<FxBeat>> voices;
}

class FxTrack {
  FxTrack(
    this.name,
    this.bars, {
    this.tuning,
    this.capo = 0,
    this.program,
    this.drumKit = false,
    this.articulations = const [],
  });

  final String name;
  final List<FxBar> bars;

  /// Open strings, low to high.
  final List<int>? tuning;
  final int capo;

  /// General MIDI program of the sound.
  final int? program;
  final bool drumKit;

  /// GP 7/8 percussion: `OutputMidiNumber` of each articulation, by index.
  final List<int> articulations;
}

class FxMasterBar {
  const FxMasterBar({
    this.time = '4/4',
    this.sharps = 0,
    this.minor = false,
    this.marker,
    this.repeatStart = false,
    this.repeatEnd = false,
    this.repeatCount = 2,
    this.alternateEnding = false,
  });

  final String time;
  final int sharps;
  final bool minor;
  final String? marker;
  final bool repeatStart;
  final bool repeatEnd;
  final int repeatCount;
  final bool alternateEnding;
}

/// A tempo change at the start of [bar]; [unit] is GP's tempo unit (2 = quarter).
class FxTempo {
  const FxTempo(this.bar, this.bpm, {this.position = 0, this.unit = 2});

  final int bar;
  final double position;
  final int bpm;
  final int unit;
}

/// The GPIF score of a song of [masterBars] with [tracks]; [gp6] writes the GP 6
/// flavour (tuning and General MIDI on the track, `Instrument` ref) and the
/// rest GP 7/8's (`Staves`, `InstrumentSet`, `Sounds`).
String gpif({
  required List<FxTrack> tracks,
  required List<FxMasterBar> masterBars,
  List<FxTempo> tempos = const [FxTempo(0, 120)],
  bool gp6 = false,
}) {
  final out = StringBuffer('<?xml version="1.0" encoding="utf-8"?>\n<GPIF>\n');
  out.writeln(
    gp6 ? '<GPRevision>11686</GPRevision>' : '<GPVersion>8.1.4</GPVersion>',
  );
  out.writeln('<Score><Title><![CDATA[Fixture]]></Title></Score>');

  out.writeln(
    '<MasterTrack><Tracks>${[for (var i = 0; i < tracks.length; i++) i].join(' ')}</Tracks><Automations>',
  );
  for (final tempo in tempos) {
    out.writeln(
      '<Automation><Type>Tempo</Type><Linear>false</Linear><Bar>${tempo.bar}</Bar>'
      '<Position>${tempo.position}</Position><Visible>true</Visible>'
      '<Value>${tempo.bpm} ${tempo.unit}</Value></Automation>',
    );
  }
  out.writeln('</Automations></MasterTrack>');

  out.writeln('<Tracks>');
  for (var i = 0; i < tracks.length; i++) {
    final t = tracks[i];
    out.writeln('<Track id="$i"><Name>${_esc(t.name)}</Name>');
    if (gp6) {
      out.writeln('<Instrument ref="${t.drumKit ? 'drmkt' : 'e-gtr6'}" />');
      if (t.program != null) {
        out.writeln(
          '<GeneralMidi table="Instrument"><Program>${t.program}</Program></GeneralMidi>',
        );
      }
      out.writeln('<Properties>');
      if (t.tuning != null) {
        out.writeln(
          '<Property name="Tuning"><Pitches>${t.tuning!.join(' ')}</Pitches></Property>',
        );
      }
      if (t.capo > 0) {
        out.writeln(
          '<Property name="CapoFret"><Fret>${t.capo}</Fret></Property>',
        );
      }
      out.writeln('</Properties>');
    } else {
      out.writeln(
        '<InstrumentSet><Name>Set</Name><Type>${t.drumKit ? 'drumKit' : 'electricGuitar'}</Type><Elements>',
      );
      out.writeln(
        '<Element><Name>E</Name><Type>${t.drumKit ? 'snare' : 'pitched'}</Type><Articulations>',
      );
      for (final midi in t.articulations) {
        out.writeln(
          '<Articulation><Name/><OutputMidiNumber>$midi</OutputMidiNumber></Articulation>',
        );
      }
      out.writeln('</Articulations></Element></Elements></InstrumentSet>');
      if (t.program != null) {
        out.writeln(
          '<Sounds><Sound><Name>S</Name><MIDI><LSB>0</LSB><MSB>0</MSB><Program>${t.program}</Program></MIDI></Sound></Sounds>',
        );
      }
      out.writeln('<Staves><Staff><Properties>');
      if (t.tuning != null) {
        out.writeln(
          '<Property name="Tuning"><Pitches>${t.tuning!.join(' ')}</Pitches><Instrument>Guitar</Instrument></Property>',
        );
      }
      out.writeln(
        '<Property name="CapoFret"><Fret>${t.capo}</Fret></Property>',
      );
      out.writeln('</Properties></Staff></Staves>');
    }
    out.writeln('</Track>');
  }
  out.writeln('</Tracks>');

  // Bars, voices, beats, notes and rhythms get fresh ids.
  final barXml = StringBuffer();
  final voiceXml = StringBuffer();
  final beatXml = StringBuffer();
  final noteXml = StringBuffer();
  final rhythmXml = StringBuffer();
  var barId = 0, voiceId = 0, beatId = 0, noteId = 0, rhythmId = 0;
  final barIds = <List<int>>[for (final _ in masterBars) <int>[]];
  for (final track in tracks) {
    for (var m = 0; m < masterBars.length; m++) {
      final bar = m < track.bars.length ? track.bars[m] : const FxBar.empty();
      final voiceIds = <int>[];
      for (final beats in bar.voices) {
        final ids = <int>[];
        for (final beat in beats) {
          final noteIds = <int>[];
          for (final note in beat.notes) {
            final props = StringBuffer();
            if (note.midi != null) {
              props.write(
                '<Property name="Midi"><Number>${note.midi}</Number></Property>',
              );
            }
            if (note.string != null) {
              props.write(
                '<Property name="String"><String>${note.string}</String></Property>',
              );
            }
            if (note.fret != null) {
              props.write(
                '<Property name="Fret"><Fret>${note.fret}</Fret></Property>',
              );
            }
            if (note.octave != null) {
              props.write(
                '<Property name="Octave"><Number>${note.octave}</Number></Property>',
              );
              props.write(
                '<Property name="Tone"><Step>${note.tone}</Step></Property>',
              );
            }
            if (note.element != null) {
              props.write(
                '<Property name="Element"><Element>${note.element}</Element></Property>',
              );
              props.write(
                '<Property name="Variation"><Variation>${note.variation ?? 0}</Variation></Property>',
              );
            }
            noteXml.writeln(
              '<Note id="$noteId">'
              '${note.tieDestination ? '<Tie origin="false" destination="true" />' : ''}'
              '${note.articulation != null ? '<InstrumentArticulation>${note.articulation}</InstrumentArticulation>' : ''}'
              '<Properties>$props</Properties></Note>',
            );
            noteIds.add(noteId++);
          }
          rhythmXml.writeln(
            '<Rhythm id="$rhythmId"><NoteValue>${beat.value}</NoteValue>'
            '${beat.dots > 0 ? '<AugmentationDot count="${beat.dots}" />' : ''}'
            '${beat.tuplet != null ? '<PrimaryTuplet num="${beat.tuplet!.$1}" den="${beat.tuplet!.$2}" />' : ''}'
            '</Rhythm>',
          );
          beatXml.writeln(
            '<Beat id="$beatId"><Rhythm ref="$rhythmId" />'
            '${beat.grace ? '<GraceNotes>BeforeBeat</GraceNotes>' : ''}'
            '${noteIds.isEmpty ? '' : '<Notes>${noteIds.join(' ')}</Notes>'}</Beat>',
          );
          rhythmId++;
          ids.add(beatId++);
        }
        voiceXml.writeln(
          '<Voice id="$voiceId"><Beats>${ids.join(' ')}</Beats></Voice>',
        );
        voiceIds.add(voiceId++);
      }
      final slots = [
        ...voiceIds.map((v) => '$v'),
        for (var i = voiceIds.length; i < 4; i++) '-1',
      ];
      barXml.writeln(
        '<Bar id="$barId"><Clef>G2</Clef><Voices>${slots.join(' ')}</Voices></Bar>',
      );
      barIds[m].add(barId++);
    }
  }

  out.writeln('<MasterBars>');
  for (var m = 0; m < masterBars.length; m++) {
    final b = masterBars[m];
    out.writeln(
      '<MasterBar><Key><AccidentalCount>${b.sharps}</AccidentalCount><Mode>${b.minor ? 'Minor' : 'Major'}</Mode></Key>',
    );
    out.writeln('<Time>${b.time}</Time>');
    if (b.marker != null) {
      out.writeln(
        '<Section><Letter></Letter><Text>${_esc(b.marker!)}</Text></Section>',
      );
    }
    if (b.repeatStart || b.repeatEnd) {
      out.writeln(
        '<Repeat start="${b.repeatStart}" end="${b.repeatEnd}" count="${b.repeatCount}" />',
      );
    }
    if (b.alternateEnding) {
      out.writeln('<AlternateEndings>1</AlternateEndings>');
    }
    out.writeln('<Bars>${barIds[m].join(' ')}</Bars></MasterBar>');
  }
  out.writeln('</MasterBars>');
  out.writeln(
    '<Bars>$barXml</Bars><Voices>$voiceXml</Voices><Beats>$beatXml</Beats>',
  );
  out.writeln('<Notes>$noteXml</Notes><Rhythms>$rhythmXml</Rhythms></GPIF>');
  return out.toString();
}

String _esc(String s) =>
    s.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;');

// ── Containers ──────────────────────────────────────────────────────────────

/// A `.gp` file: a zip with `Content/score.gpif` (and a decoy entry).
Uint8List gpZip(String gpifXml, {String entry = 'Content/score.gpif'}) {
  final archive = Archive()
    ..addFile(ArchiveFile.string('Content/Preferences.json', '{}'))
    ..addFile(ArchiveFile.bytes(entry, utf8.encode(gpifXml)));
  return Uint8List.fromList(ZipEncoder().encode(archive));
}

/// A `BCFS` image holding [files]: a 4-byte header, a spare sector, a sector
/// of type 1, one entry sector per file, then the data sectors.
Uint8List bcfsImage(Map<String, List<int>> files) {
  const sector = 0x1000;
  final names = files.keys.toList();
  var nextData = 2 + names.length; // first data sector number
  final sectors = <Uint8List>[Uint8List(sector), Uint8List(sector)];
  ByteData.sublistView(sectors[1]).setInt32(0, 1, Endian.little);
  final data = <Uint8List>[];
  for (final name in names) {
    final bytes = files[name]!;
    final entry = Uint8List(sector);
    final view = ByteData.sublistView(entry);
    view.setInt32(0, 2, Endian.little);
    for (var i = 0; i < name.length; i++) {
      entry[4 + i] = name.codeUnitAt(i);
    }
    view.setInt32(0x8C, bytes.length, Endian.little);
    var p = 0x94;
    for (var from = 0; from < bytes.length; from += sector) {
      view.setInt32(p, nextData++, Endian.little);
      p += 4;
      final block = Uint8List(sector)
        ..setRange(
          0,
          bytes.length - from < sector ? bytes.length - from : sector,
          bytes.sublist(
            from,
            from + sector > bytes.length ? bytes.length : from + sector,
          ),
        );
      data.add(block);
    }
    sectors.add(entry);
  }
  final out = BytesBuilder()..add('BCFS'.codeUnits);
  for (final s in [...sectors, ...data]) {
    out.add(s);
  }
  return out.toBytes();
}

/// A `.gpx` file: [image] packed as `BCFZ`, with literal runs and copies of
/// earlier data so both kinds of instruction are exercised.
Uint8List bcfz(Uint8List image) {
  final bits = <int>[];
  void put(int value, int count, {required bool highFirst}) {
    for (var i = 0; i < count; i++) {
      final shift = highFirst ? count - 1 - i : i;
      bits.add((value >> shift) & 1);
    }
  }

  // Positions of 4-byte sequences seen so far, to find copies.
  final seen = <int, List<int>>{};
  int key(int at) =>
      image[at] |
      (image[at + 1] << 8) |
      (image[at + 2] << 16) |
      (image[at + 3] << 24);
  void remember(int at) {
    if (at + 4 <= image.length) (seen[key(at)] ??= []).add(at);
  }

  var at = 0;
  var literalStart = -1;
  void flushLiteral(int end) {
    while (literalStart >= 0 && literalStart < end) {
      final run = end - literalStart > 3 ? 3 : end - literalStart;
      bits.add(0);
      put(run, 2, highFirst: false);
      for (var i = 0; i < run; i++) {
        put(image[literalStart + i], 8, highFirst: true);
      }
      literalStart += run;
    }
    literalStart = -1;
  }

  while (at < image.length) {
    var bestLength = 0;
    var bestDistance = 0;
    if (at + 4 <= image.length) {
      for (final candidate in (seen[key(at)] ?? const <int>[]).reversed.take(
        8,
      )) {
        final distance = at - candidate;
        if (distance >= 1 << 15) break;
        var length = 0;
        while (at + length < image.length &&
            length < distance &&
            length < (1 << 15) - 1 &&
            image[candidate + length] == image[at + length]) {
          length++;
        }
        if (length > bestLength) {
          bestLength = length;
          bestDistance = distance;
        }
      }
    }
    if (bestLength >= 6) {
      flushLiteral(at);
      var width = 1;
      while ((1 << width) <= bestDistance || (1 << width) <= bestLength) {
        width++;
      }
      bits.add(1);
      put(width, 4, highFirst: true);
      put(bestDistance, width, highFirst: false);
      put(bestLength, width, highFirst: false);
      for (var i = 0; i < bestLength; i++) {
        remember(at + i);
      }
      at += bestLength;
    } else {
      if (literalStart < 0) literalStart = at;
      remember(at);
      at++;
    }
  }
  flushLiteral(at);

  final packed = Uint8List((bits.length + 7) ~/ 8);
  for (var i = 0; i < bits.length; i++) {
    if (bits[i] == 1) packed[i >> 3] |= 0x80 >> (i & 7);
  }
  final header = ByteData(8);
  for (var i = 0; i < 4; i++) {
    header.setUint8(i, 'BCFZ'.codeUnitAt(i));
  }
  header.setInt32(4, image.length, Endian.little);
  return (BytesBuilder()
        ..add(header.buffer.asUint8List())
        ..add(packed))
      .toBytes();
}

/// A `.gpx` file holding [gpifXml] as `score.gpif`.
Uint8List gpxFile(String gpifXml) => bcfz(
  bcfsImage({
    'misc.xml': utf8.encode('<misc/>'),
    'score.gpif': utf8.encode(gpifXml),
  }),
);
