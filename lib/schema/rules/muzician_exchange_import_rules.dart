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
library;

import 'dart:convert';
import 'dart:math' as math;

import '../../models/harmony_lane_instrument.dart';
import '../../models/songwriter.dart';
import '../../utils/json_schema_validator.dart';
import 'save_system_rules.dart' show generateId, isValidFolderName;

/// Asset path of the bundled version 1 schema.
const muzicianExchangeSchemaAsset = 'schemas/muzician-exchange.v1.schema.json';

const muzicianExchangeFormat = 'muzician-exchange';
const muzicianExchangeSupportedVersion = 1;

/// Thrown when a file cannot be imported. [message] is written for the user.
class MuzicianExchangeException implements Exception {
  const MuzicianExchangeException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Decodes [raw], refuses a wrong `format` or `version`, validates the rest
/// against [schema] and maps the document onto a Writer project.
SongwriterProjectSnapshot importMuzicianExchange(
  String raw, {
  required Map<String, dynamic> schema,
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

  return buildProjectFromMuzicianExchange(decoded);
}

/// Maps an already validated document onto a Writer project.
SongwriterProjectSnapshot buildProjectFromMuzicianExchange(
  Map<String, dynamic> document,
) {
  final config = _config(document);
  final sections = <SongSection>[];
  final rawSections = (document['sections'] as List)
      .cast<Map<String, dynamic>>();
  for (var i = 0; i < rawSections.length; i++) {
    sections.add(_section(rawSections[i], i, config));
  }
  return SongwriterProjectSnapshot(
    name: (document['title'] as String).trim(),
    config: config,
    sections: sections,
  );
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

SongwriterConfig _config(Map<String, dynamic> document) {
  final key = document['key'] as Map<String, dynamic>?;
  final timeSignature = document['timeSignature'] as Map<String, dynamic>;
  final tempo = (document['tempo'] as num).round();
  return SongwriterConfig(
    tempo: tempo < 1 ? 1 : tempo,
    beatsPerBar: timeSignature['beats'] as int,
    beatUnit: timeSignature['beatUnit'] as int,
    keyRoot: key?['rootPc'] as int?,
    keyScaleName: key?['scale'] as String?,
  );
}

SongSection _section(
  Map<String, dynamic> json,
  int order,
  SongwriterConfig config,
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
    id: generateId(),
    kind: SongLaneKind.harmony,
    order: 0,
    harmonyInstrument: HarmonyLaneInstrument.fretboard,
    blocks: _blocks(chords, config, lengthBars),
  );
  return SongSection(
    id: generateId(),
    label: json['name'] as String,
    lengthBars: lengthBars,
    order: order,
    repeat: json['repeat'] as int,
    lanes: [lane],
  );
}

List<SongBlock> _blocks(
  List<Map<String, dynamic>> chords,
  SongwriterConfig config,
  int lengthBars,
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
        chordRootPc: chord['rootPc'] as int?,
        chordNotes: (chord['notes'] as List).cast<String>(),
        romanNumeral: chord['romanNumeral'] as String?,
        midiNotes: (chord['midi'] as List).cast<int>(),
      ),
    );
  }
  closeBlock();
  return blocks;
}
