/// Muzician exchange import rules.
///
/// Pure, UI-free mapping from a `muzician-exchange` version 1 document (see
/// `schemas/muzician-exchange.v1.schema.json`) onto a Writer project. The file
/// is written outside the app, so it is validated against the bundled schema
/// and its chords are mapped onto Writer blocks:
///
/// * `tempo` (rounded), `timeSignature` and `key` become [SongwriterConfig].
/// * Each file section becomes a [SongSection]; fractional `bars` round up to
///   whole bars and the remainder stays silent.
/// * Chords become one Harmony block per run of bars, carrying every chord of
///   that run as a tick-based [ChordSegment] so sub-bar changes play on their
///   own beats. Blocks keep the file's literal chord names and Roman numerals
///   and deliberately carry no chord root/quality, so nothing is renamed or
///   re-derived by the app's chord model.
/// * Every distinct chord becomes exact Harmony saves for the project's
///   Harmony library ([MuzicianExchangeImport.libraryChords]): a Piano save of
///   its `midi` pitches and, when the file's tuning is a Fretboard preset, a
///   Fretboard save of its `voicing`. Each segment lists its saves in
///   [ChordSegment.librarySaveIds].
library;

import 'dart:convert';
import 'dart:math' as math;

import '../../models/fretboard.dart';
import '../../models/guitar_sound.dart' show GuitarTone;
import '../../models/harmony_lane_instrument.dart';
import '../../models/piano.dart';
import '../../models/save_system.dart';
import '../../models/songwriter.dart';
import '../../utils/json_schema_validator.dart';
import '../../utils/note_utils.dart' show chromaticNotes;
import 'fretboard_rules.dart'
    show defaultFretboardFrets, getPitchClassAtFret, tunings;
import 'piano_rules.dart' show pianoRanges;
import 'save_system_rules.dart'
    show generateId, isValidFolderName, isValidSaveName;
import 'songwriter_rules.dart'
    show isWriterEligibleHarmonySnapshot, writerNativePitchClassNames;

/// Asset path of the bundled version 1 schema.
const muzicianExchangeSchemaAsset = 'schemas/muzician-exchange.v1.schema.json';

const muzicianExchangeFormat = 'muzician-exchange';
const muzicianExchangeSupportedVersion = 1;

/// Name of the project folder that holds an import's library chords.
const muzicianExchangeLibraryFolderName = 'Imported chords';

/// Thrown when a file cannot be imported. [message] is written for the user.
class MuzicianExchangeException implements Exception {
  const MuzicianExchangeException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// One distinct chord shape of an imported file, saved to the project's
/// Harmony library under [name] for one instrument
/// ([HarmonyChordSnapshot.harmonyInstrument]).
class MuzicianExchangeLibraryChord {
  const MuzicianExchangeLibraryChord({
    required this.id,
    required this.name,
    required this.snapshot,
  });

  /// Save id, listed in [ChordSegment.librarySaveIds] of every segment
  /// playing this shape.
  final String id;
  final String name;
  final HarmonyChordSnapshot snapshot;
}

/// A mapped exchange file: the Writer project and its library chords.
class MuzicianExchangeImport {
  const MuzicianExchangeImport({
    required this.project,
    this.libraryChords = const [],
    this.libraryNotice,
  });

  final SongwriterProjectSnapshot project;

  /// Distinct chord shapes in first-use order, a chord's Fretboard save
  /// before its Piano save.
  final List<MuzicianExchangeLibraryChord> libraryChords;

  /// Why some or all chords were not added to the library, written for the
  /// user; null when every chord was.
  final String? libraryNotice;
}

/// Decodes [raw], refuses a wrong `format` or `version`, validates the rest
/// against [schema] and maps the document onto a Writer project, whose chord
/// track starts with [guitarTone].
MuzicianExchangeImport importMuzicianExchange(
  String raw, {
  required Map<String, dynamic> schema,
  GuitarTone? guitarTone,
}) {
  final Object? decoded;
  try {
    decoded = jsonDecode(raw);
  } on FormatException {
    throw const MuzicianExchangeException('This file is not valid JSON.');
  }
  if (decoded is! Map<String, dynamic>) {
    throw const MuzicianExchangeException(
      'This file must contain a JSON object.',
    );
  }

  final format = decoded['format'];
  if (format != muzicianExchangeFormat) {
    throw MuzicianExchangeException(
      format is String
          ? 'This is not a muzician-exchange file (format “$format”).'
          : 'This is not a muzician-exchange file.',
    );
  }
  final version = decoded['version'];
  if (version != muzicianExchangeSupportedVersion) {
    throw MuzicianExchangeException(
      'This file is muzician-exchange version ${version ?? 'unknown'}; '
      'this app imports version $muzicianExchangeSupportedVersion.',
    );
  }

  final violations = validateAgainstJsonSchema(schema, decoded);
  if (violations.isNotEmpty) {
    final more = violations.length - 1;
    throw MuzicianExchangeException(
      'This file does not match the muzician-exchange v1 schema: '
      '${violations.first}${more > 0 ? ' (+$more more)' : ''}.',
    );
  }

  return buildMuzicianExchangeImport(decoded, guitarTone: guitarTone);
}

/// Maps an already validated document onto a Writer project and its library
/// chords.
MuzicianExchangeImport buildMuzicianExchangeImport(
  Map<String, dynamic> document, {
  GuitarTone? guitarTone,
}) {
  final config = _config(document);
  final instrument = document['instrument'] as Map<String, dynamic>;
  final tuningMidi = [
    for (final string in (instrument['tuning'] as List))
      _int((string as Map<String, dynamic>)['midi']),
  ];
  final library = _LibraryBuilder(
    tuning: muzicianExchangeTuning(tuningMidi),
    capo: _int(instrument['capo']),
  );
  final sections = <SongSection>[];
  final rawSections = (document['sections'] as List)
      .cast<Map<String, dynamic>>();
  // The file has one line of chords through all its sections.
  final trackId = generateId();
  for (var i = 0; i < rawSections.length; i++) {
    sections.add(
      _section(rawSections[i], i, config, library, trackId, guitarTone),
    );
  }

  final notices = <String>[];
  if (library.tuning == null) {
    final names = [
      for (final string in (instrument['tuning'] as List))
        (string as Map<String, dynamic>)['note'] as String,
    ].join(' ');
    notices.add(
      'The tuning $names has no Fretboard preset, so the chords were added '
      'to the Harmony library for Piano only.',
    );
  } else if (library.unplayableOnFretboard.isNotEmpty) {
    notices.add(
      'No playable Fretboard shape for '
      '${library.unplayableOnFretboard.join(', ')}.',
    );
  }
  if (library.unplayableOnPiano.isNotEmpty) {
    notices.add(
      'No piano range holds ${library.unplayableOnPiano.join(', ')}.',
    );
  }
  final notice = notices.isEmpty
      ? null
      : '${notices.join(' ')} Every chord still plays from the file.';

  return MuzicianExchangeImport(
    project: SongwriterProjectSnapshot(
      name: (document['title'] as String).trim(),
      config: config,
      sections: sections,
    ),
    libraryChords: library.chords,
    libraryNotice: notice,
  );
}

/// The Fretboard preset whose open strings, low to high, are [lowToHighMidi],
/// or null when no preset matches.
TuningName? muzicianExchangeTuning(List<int> lowToHighMidi) {
  for (final entry in tunings.entries) {
    final strings = entry.value.strings; // high string first
    if (strings.length != lowToHighMidi.length) continue;
    var matches = true;
    for (var i = 0; i < strings.length; i++) {
      if (strings[strings.length - 1 - i].midiNote != lowToHighMidi[i]) {
        matches = false;
        break;
      }
    }
    if (matches) return entry.key;
  }
  return null;
}

/// The project (folder) name for [title]: whitespace collapsed and trimmed to
/// the folder-name limit, so a long file title still creates a project.
String muzicianExchangeProjectName(String title) {
  final collapsed = title.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (collapsed.isEmpty) return 'Imported song';
  final clipped = collapsed.length <= 60
      ? collapsed
      : collapsed.substring(0, 60);
  final trimmed = clipped.trim();
  return isValidFolderName(trimmed) ? trimmed : 'Imported song';
}

/// JSON Schema treats 4.0 as an integer; Dart decodes it as a double.
int _int(Object? value) => (value as num).toInt();

int? _intOrNull(Object? value) => value == null ? null : _int(value);

SongwriterConfig _config(Map<String, dynamic> document) {
  final key = document['key'] as Map<String, dynamic>?;
  final timeSignature = document['timeSignature'] as Map<String, dynamic>;
  final tempo = (document['tempo'] as num).round();
  return SongwriterConfig(
    tempo: tempo < 1 ? 1 : tempo,
    beatsPerBar: _int(timeSignature['beats']),
    beatUnit: _int(timeSignature['beatUnit']),
    keyRoot: _intOrNull(key?['rootPc']),
    keyScaleName: key?['scale'] as String?,
  );
}

SongSection _section(
  Map<String, dynamic> json,
  int order,
  SongwriterConfig config,
  _LibraryBuilder library,
  String trackId,
  GuitarTone? guitarTone,
) {
  final chords = (json['chords'] as List).cast<Map<String, dynamic>>().toList()
    ..sort((a, b) => (a['startBeat'] as num).compareTo(b['startBeat'] as num));
  final beatsPerBar = config.beatsPerBar;
  final lastEndBeats = chords.fold<double>(
    0,
    (end, chord) => math.max(
      end,
      (chord['startBeat'] as num).toDouble() +
          (chord['durationBeats'] as num).toDouble(),
    ),
  );
  // Writer sections are whole bars: fractional lengths round up and the
  // remainder of the last bar stays silent.
  final lengthBars = math.max(
    1,
    math.max((json['bars'] as num).ceil(), (lastEndBeats / beatsPerBar).ceil()),
  );
  final lane = SongLane(
    id: order == 0 ? trackId : generateId(),
    kind: SongLaneKind.harmony,
    order: 0,
    harmonyInstrument: HarmonyLaneInstrument.fretboard,
    guitarTone: guitarTone,
    blocks: _blocks(chords, config, lengthBars, library),
    trackId: trackId,
  );
  return SongSection(
    id: generateId(),
    label: json['name'] as String,
    lengthBars: lengthBars,
    order: order,
    repeat: _int(json['repeat']),
    lanes: [lane],
  );
}

List<SongBlock> _blocks(
  List<Map<String, dynamic>> chords,
  SongwriterConfig config,
  int lengthBars,
  _LibraryBuilder library,
) {
  final beatsPerBar = config.beatsPerBar;
  final ticksPerBeat = config.ticksPerBeat;
  final measureTicks = config.measureTicks;

  final blocks = <SongBlock>[];
  var blockStartBar = -1;
  var blockEndBar = -1;
  var segments = <ChordSegment>[];

  void closeBlock() {
    if (blockStartBar < 0 || segments.isEmpty) return;
    final first = segments.first;
    blocks.add(
      SongBlock(
        id: generateId(),
        startBar: blockStartBar,
        spanBars: blockEndBar - blockStartBar,
        // The literal name and Roman numeral of the run's first chord label the
        // block; root and quality stay null so the app never re-spells or
        // re-derives them. Playback reads [chordSegments].
        chordSymbol: first.chordSymbol,
        chordNotes: first.chordNotes,
        romanNumeral: first.romanNumeral,
        chordSegments: segments,
      ),
    );
    segments = <ChordSegment>[];
    blockStartBar = -1;
    blockEndBar = -1;
  }

  for (final chord in chords) {
    final startBeat = (chord['startBeat'] as num).toDouble();
    final durationBeats = (chord['durationBeats'] as num).toDouble();
    final startBar = (startBeat / beatsPerBar).floor();
    if (startBar >= lengthBars) continue;
    final endBar = math.min(
      lengthBars,
      math.max(
        startBar + 1,
        ((startBeat + durationBeats) / beatsPerBar).ceil(),
      ),
    );

    if (blockStartBar < 0 || startBar >= blockEndBar) {
      closeBlock();
      blockStartBar = startBar;
      blockEndBar = endBar;
    } else if (endBar > blockEndBar) {
      blockEndBar = endBar;
    }

    final blockTicks = (blockEndBar - blockStartBar) * measureTicks;
    final startTick = math.min(
      blockTicks - 1,
      math.max(
        0,
        ((startBeat - blockStartBar * beatsPerBar) * ticksPerBeat).round(),
      ),
    );
    final spanTicks = math.min(
      blockTicks - startTick,
      math.max(1, (durationBeats * ticksPerBeat).round()),
    );
    segments.add(
      ChordSegment(
        id: generateId(),
        startTick: startTick,
        spanTicks: spanTicks,
        chordSymbol: chord['symbol'] as String?,
        chordQuality: chord['quality'] as String?,
        chordRootPc: _intOrNull(chord['rootPc']),
        chordNotes: (chord['notes'] as List).cast<String>(),
        romanNumeral: chord['romanNumeral'] as String?,
        librarySaveIds: library.saveIdsFor(chord),
        midiNotes: [for (final midi in (chord['midi'] as List)) _int(midi)],
      ),
    );
  }
  closeBlock();
  return blocks;
}

/// Collects exact Harmony saves for the distinct chords of a file: one per
/// Fretboard shape and one per set of Piano keys.
class _LibraryBuilder {
  _LibraryBuilder({required this.tuning, required this.capo});

  final TuningName? tuning;
  final int capo;
  final chords = <MuzicianExchangeLibraryChord>[];

  /// Labels of chords whose voicing is not a valid Fretboard chord shape.
  final unplayableOnFretboard = <String>{};

  /// Labels of chords whose pitches no piano range holds.
  final unplayableOnPiano = <String>{};

  final _idsByShape = <String, String>{};
  final _nameUses = <String, int>{};

  /// The chord's library save ids: its Fretboard save, then its Piano save,
  /// each when the chord has a valid shape on that instrument.
  List<String> saveIdsFor(Map<String, dynamic> chord) {
    final label = _label(chord);
    final tuning = this.tuning;
    final fretboard = tuning == null ? null : _fretboardShape(chord, tuning);
    if (tuning != null && fretboard == null) unplayableOnFretboard.add(label);
    final piano = _pianoShape(chord);
    if (piano == null) unplayableOnPiano.add(label);
    return [
      if (fretboard != null)
        ?_save(
          label,
          HarmonyLaneInstrument.fretboard,
          fretboard,
          'f:${(fretboard.selectedCells.map((c) => '${c.stringIndex}:${c.fret}').toList()..sort()).join(',')}',
          unplayableOnFretboard,
        ),
      if (piano != null)
        ?_save(
          label,
          HarmonyLaneInstrument.piano,
          piano,
          'p:${piano.selectedKeys.map((k) => k.midiNote).join(',')}',
          unplayableOnPiano,
        ),
    ];
  }

  /// The id of the save for [native], created on first use. Exact Harmony:
  /// the literal file name and the shape's own pitch classes, with no root,
  /// quality or numeral for the app to re-derive.
  String? _save(
    String label,
    HarmonyLaneInstrument instrument,
    InstrumentSnapshot native,
    String shapeKey,
    Set<String> unplayable,
  ) {
    final key = '$label|$shapeKey';
    final existing = _idsByShape[key];
    if (existing != null) return existing;
    final snapshot = HarmonyChordSnapshot(
      harmonyInstrument: instrument,
      writerBlock: WriterBlockSnapshot(
        laneKind: SongLaneKind.harmony,
        chordSymbol: label,
        chordNotes: native.selectedNotes,
      ),
      instrumentState: native,
    );
    if (!isWriterEligibleHarmonySnapshot(snapshot)) {
      unplayable.add(label);
      return null;
    }
    final id = generateId();
    _idsByShape[key] = id;
    chords.add(
      MuzicianExchangeLibraryChord(
        id: id,
        name: _uniqueName(label, instrument),
        snapshot: snapshot,
      ),
    );
    return id;
  }

  /// The voicing as a Chord-mode Fretboard selection: at most one fret per
  /// string, none behind the capo or past the last fret. Null otherwise.
  FretboardSnapshot? _fretboardShape(
    Map<String, dynamic> chord,
    TuningName tuning,
  ) {
    final voicing = (chord['voicing'] as List).cast<Map<String, dynamic>>();
    if (voicing.isEmpty) return null;
    final strings = tunings[tuning]!.strings;
    final usedStrings = <int>{};
    final cells = <FretCoordinate>[];
    for (final position in voicing) {
      final stringIndex = _int(position['stringIndex']);
      final fret = _int(position['fret']);
      if (stringIndex < 0 ||
          stringIndex >= strings.length ||
          !usedStrings.add(stringIndex) ||
          fret < capo ||
          fret > defaultFretboardFrets) {
        return null;
      }
      cells.add(
        FretCoordinate(
          stringIndex: stringIndex,
          fret: fret,
          noteName: getPitchClassAtFret(strings[stringIndex].midiNote, fret),
        ),
      );
    }
    FretboardSnapshot shape(List<String> notes) => FretboardSnapshot(
      tuning: tuning,
      numFrets: defaultFretboardFrets,
      capo: capo,
      selectedCells: cells,
      selectedNotes: notes,
      viewMode: FretboardViewMode.exact,
      inputMode: FretboardInputMode.chord,
    );
    final notes = writerNativePitchClassNames(shape(const []));
    if (notes == null || notes.isEmpty) return null;
    return shape(notes);
  }

  /// The chord's `midi` pitches as Piano keys, once each, on the smallest
  /// range that holds them all. Null when no range does.
  PianoSnapshot? _pianoShape(Map<String, dynamic> chord) {
    final midi = {
      for (final note in (chord['midi'] as List)) _int(note),
    }.toList()..sort();
    if (midi.isEmpty) return null;
    for (final rangeName in const [
      PianoRangeName.key49,
      PianoRangeName.key61,
      PianoRangeName.key88,
    ]) {
      final range = pianoRanges[rangeName]!;
      if (midi.first < range.startMidi || midi.last > range.endMidi) continue;
      PianoSnapshot shape(List<String> notes) => PianoSnapshot(
        currentRange: rangeName,
        selectedKeys: [
          for (final note in midi)
            PianoCoordinate(
              keyIndex: note - range.startMidi,
              midiNote: note,
              noteName: chromaticNotes[note % 12],
            ),
        ],
        selectedNotes: notes,
        viewMode: PianoViewMode.exact,
      );
      final notes = writerNativePitchClassNames(shape(const []));
      if (notes == null || notes.isEmpty) return null;
      return shape(notes);
    }
    return null;
  }

  String _label(Map<String, dynamic> chord) {
    final symbol = (chord['symbol'] as String?)?.trim();
    if (symbol != null && symbol.isNotEmpty) return _clip(symbol);
    final notes = (chord['notes'] as List).cast<String>().join(' ').trim();
    return notes.isEmpty ? 'Chord' : _clip(notes);
  }

  /// A second shape of an already used name on the same instrument gets a
  /// counter: `AbMaj9 (2)`.
  String _uniqueName(String label, HarmonyLaneInstrument instrument) {
    final key = '${instrument.name}|$label';
    final uses = (_nameUses[key] ?? 0) + 1;
    _nameUses[key] = uses;
    if (uses == 1) return label;
    final suffix = ' ($uses)';
    final name = '${_clip(label, 80 - suffix.length)}$suffix';
    return isValidSaveName(name) ? name : label;
  }

  String _clip(String value, [int max = 80]) =>
      value.length <= max ? value : value.substring(0, max).trim();
}
