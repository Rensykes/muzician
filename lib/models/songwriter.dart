/// Songwriter project model — section/lane/block arrangement tree.
library;

import 'guitar_sound.dart' show GuitarTone;
import 'piano_roll.dart' show ticksPerBeatForUnit;
import 'harmony_lane_instrument.dart';
import 'save_system.dart';
import 'arrangement_content.dart';

enum SongLaneKind { harmony, save, drum, audio, melody, guitarStrum }

enum MelodyLaneSound { piano, cleanGuitar, distortedGuitar }

MelodyLaneSound? _melodyLaneSoundFromName(String? raw) {
  for (final sound in MelodyLaneSound.values) {
    if (sound.name == raw) return sound;
  }
  return null;
}

GuitarTone? _guitarToneFromName(Object? raw) {
  for (final tone in GuitarTone.values) {
    if (tone.name == raw) return tone;
  }
  return null;
}

/// Version of the one-time migration that pins legacy guitar-strum Harmony
/// anchors. Missing versions in old snapshots are treated as version zero.
const strumAnchorMigrationCurrentVersion = 1;

/// Version of the assignment that tells which lanes are the same track of the
/// song. Missing versions are treated as version zero.
const laneTrackCurrentVersion = 1;

SongLaneKind _laneKindFromName(String? raw) {
  for (final v in SongLaneKind.values) {
    if (v.name == raw) return v;
  }
  return SongLaneKind.save;
}

enum AudioFitMode { loop, oneShot, stretch }

AudioFitMode _fitModeFromName(String? raw) {
  for (final v in AudioFitMode.values) {
    if (v.name == raw) return v;
  }
  return AudioFitMode.loop;
}

/// A beat-quantized chord annotation inside an [AudioClip] or a [SongBlock].
///
/// Positions are ticks local to the clip or block (multiples of the config's
/// ticksPerBeat). Carries either a harmony pick (chord* fields) or a [saveId]
/// reference. Clip segments are silent annotations; block segments
/// ([SongBlock.chordSegments]) are what Writer playback and the bar cells read
/// for sub-bar chord changes, and play [midiNotes] when they carry them.
class ChordSegment {
  final String id;
  final int startTick;
  final int spanTicks;
  final String? chordSymbol;
  final String? chordQuality;
  final int? chordRootPc;
  final List<String> chordNotes;
  final String? romanNumeral;
  final String? saveId;

  /// Exact sounding pitches, lowest first. Empty falls back to the chord's
  /// pitch classes, stacked upward from octave 4.
  final List<int> midiNotes;

  /// Harmony library saves of this chord, at most one per instrument (an
  /// imported chord's Fretboard and Piano shapes). The one matching its lane's
  /// instrument is canonical for playback.
  final List<String> librarySaveIds;

  /// A chord authored in the Writer by splitting a bar, rather than read from
  /// an imported file: its name follows the Sharps/Flats preference and its
  /// Roman numeral follows the project key. Imported chords stay literal.
  final bool authored;

  const ChordSegment({
    required this.id,
    required this.startTick,
    required this.spanTicks,
    this.chordSymbol,
    this.chordQuality,
    this.chordRootPc,
    this.chordNotes = const [],
    this.romanNumeral,
    this.saveId,
    this.midiNotes = const [],
    this.librarySaveIds = const [],
    this.authored = false,
  });

  ChordSegment copyWith({
    String? id,
    int? startTick,
    int? spanTicks,
    String? chordSymbol,
    String? chordQuality,
    int? chordRootPc,
    List<String>? chordNotes,
    String? romanNumeral,
    String? saveId,
    List<int>? midiNotes,
    List<String>? librarySaveIds,
    bool? authored,
    bool clearRomanNumeral = false,
    bool clearSaveId = false,
    bool clearChordIdentity = false,
  }) => ChordSegment(
    id: id ?? this.id,
    startTick: startTick ?? this.startTick,
    spanTicks: spanTicks ?? this.spanTicks,
    chordSymbol: chordSymbol ?? this.chordSymbol,
    chordQuality: clearChordIdentity
        ? null
        : (chordQuality ?? this.chordQuality),
    chordRootPc: clearChordIdentity ? null : (chordRootPc ?? this.chordRootPc),
    chordNotes: chordNotes ?? this.chordNotes,
    romanNumeral: clearRomanNumeral
        ? null
        : (romanNumeral ?? this.romanNumeral),
    saveId: clearSaveId ? null : (saveId ?? this.saveId),
    midiNotes: midiNotes ?? this.midiNotes,
    librarySaveIds: librarySaveIds ?? this.librarySaveIds,
    authored: authored ?? this.authored,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'startTick': startTick,
    'spanTicks': spanTicks,
    'chordSymbol': chordSymbol,
    'chordQuality': chordQuality,
    'chordRootPc': chordRootPc,
    'chordNotes': chordNotes,
    'romanNumeral': romanNumeral,
    'saveId': saveId,
    if (midiNotes.isNotEmpty) 'midiNotes': midiNotes,
    if (librarySaveIds.isNotEmpty) 'librarySaveIds': librarySaveIds,
    if (authored) 'authored': true,
  };

  factory ChordSegment.fromJson(Map<String, dynamic> json) => ChordSegment(
    id: json['id'] as String,
    startTick: json['startTick'] as int? ?? 0,
    spanTicks: json['spanTicks'] as int? ?? 0,
    chordSymbol: json['chordSymbol'] as String?,
    chordQuality: json['chordQuality'] as String?,
    chordRootPc: json['chordRootPc'] as int?,
    chordNotes:
        (json['chordNotes'] as List?)?.map((e) => e as String).toList() ??
        const [],
    romanNumeral: json['romanNumeral'] as String?,
    saveId: json['saveId'] as String?,
    midiNotes:
        (json['midiNotes'] as List?)?.map((e) => e as int).toList() ?? const [],
    librarySaveIds:
        (json['librarySaveIds'] as List?)?.map((e) => e as String).toList() ??
        const [],
    authored: json['authored'] as bool? ?? false,
  );
}

/// Content for an audio-lane block: a reference to a recorded/imported
/// [AudioAsset] plus how it adapts to its bar span.
///
/// Songwriter-specific and distinct from `AudioClipPattern` in the Song session
/// model — this type carries [fitMode] and [ChordSegment] annotations.
class AudioClip {
  final String id;
  final String assetId;

  /// Used region of the source asset, in ms. `trimEndMs == 0` means "no
  /// end-trim" (play to the natural end); creators set it to the asset
  /// duration. Mirrors `AudioClipPattern`'s trim convention.
  final int trimStartMs;
  final int trimEndMs;
  final AudioFitMode fitMode;
  final String? stretchedAssetId;
  final List<ChordSegment> segments;

  const AudioClip({
    required this.id,
    required this.assetId,
    this.trimStartMs = 0,
    this.trimEndMs = 0,
    this.fitMode = AudioFitMode.loop,
    this.stretchedAssetId,
    this.segments = const [],
  });

  AudioClip copyWith({
    String? assetId,
    int? trimStartMs,
    int? trimEndMs,
    AudioFitMode? fitMode,
    String? stretchedAssetId,
    List<ChordSegment>? segments,
    bool clearStretchedAssetId = false,
  }) => AudioClip(
    id: id,
    assetId: assetId ?? this.assetId,
    trimStartMs: trimStartMs ?? this.trimStartMs,
    trimEndMs: trimEndMs ?? this.trimEndMs,
    fitMode: fitMode ?? this.fitMode,
    stretchedAssetId: clearStretchedAssetId
        ? null
        : (stretchedAssetId ?? this.stretchedAssetId),
    segments: segments ?? this.segments,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'assetId': assetId,
    'trimStartMs': trimStartMs,
    'trimEndMs': trimEndMs,
    'fitMode': fitMode.name,
    'stretchedAssetId': stretchedAssetId,
    'segments': segments.map((s) => s.toJson()).toList(),
  };

  factory AudioClip.fromJson(Map<String, dynamic> json) => AudioClip(
    id: json['id'] as String,
    assetId: json['assetId'] as String,
    trimStartMs: json['trimStartMs'] as int? ?? 0,
    trimEndMs: json['trimEndMs'] as int? ?? 0,
    fitMode: _fitModeFromName(json['fitMode'] as String?),
    stretchedAssetId: json['stretchedAssetId'] as String?,
    segments:
        (json['segments'] as List?)
            ?.map((s) => ChordSegment.fromJson(s as Map<String, dynamic>))
            .toList() ??
        const [],
  );
}

enum GuitarStrumDirection { down, up }

class GuitarStrumEvent {
  final int tick;
  final GuitarStrumDirection direction;

  const GuitarStrumEvent({required this.tick, required this.direction});

  GuitarStrumEvent copyWith({int? tick, GuitarStrumDirection? direction}) =>
      GuitarStrumEvent(
        tick: tick ?? this.tick,
        direction: direction ?? this.direction,
      );

  Map<String, dynamic> toJson() => {'tick': tick, 'direction': direction.name};

  factory GuitarStrumEvent.fromJson(Map<String, dynamic> json) {
    final rawDirection = json['direction'] as String?;
    return GuitarStrumEvent(
      tick: json['tick'] as int? ?? 0,
      direction: GuitarStrumDirection.values.firstWhere(
        (direction) => direction.name == rawDirection,
        orElse: () => GuitarStrumDirection.down,
      ),
    );
  }
}

class GuitarStrumPattern {
  final String id;
  final String name;
  final int lengthTicks;
  final List<GuitarStrumEvent> events;

  const GuitarStrumPattern({
    required this.id,
    required this.name,
    required this.lengthTicks,
    this.events = const [],
  });

  GuitarStrumPattern copyWith({
    String? id,
    String? name,
    int? lengthTicks,
    List<GuitarStrumEvent>? events,
  }) => GuitarStrumPattern(
    id: id ?? this.id,
    name: name ?? this.name,
    lengthTicks: lengthTicks ?? this.lengthTicks,
    events: events ?? this.events,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'lengthTicks': lengthTicks,
    'events': events.map((event) => event.toJson()).toList(),
  };

  factory GuitarStrumPattern.fromJson(Map<String, dynamic> json) =>
      GuitarStrumPattern(
        id: json['id'] as String,
        name: json['name'] as String? ?? 'Strum Pattern',
        lengthTicks: json['lengthTicks'] as int? ?? 16,
        events:
            (json['events'] as List?)
                ?.map(
                  (event) =>
                      GuitarStrumEvent.fromJson(event as Map<String, dynamic>),
                )
                .toList() ??
            const [],
      );
}

class SongBlock {
  final String id;
  final int startBar; // 0-based offset within the section
  final int spanBars; // width in bars

  // save-lane reference (live link into SaveSystemState.saves)
  final String? saveId;
  // non-null when "Made Unique" — detached snapshot copy
  final InstrumentSnapshot? embedded;

  // harmony-lane extras (null on save / silent blocks)
  final String? chordSymbol;
  final String? chordQuality;
  final int? chordRootPc;
  final List<String> chordNotes;
  final String? romanNumeral;

  /// Sub-bar chord changes inside this block, in ticks from the block's first
  /// bar. Empty for ordinary blocks, whose single chord repeats on every bar
  /// it spans; when set, playback and the bar cells follow these segments
  /// instead of [chordSymbol] and friends.
  final List<ChordSegment> chordSegments;

  // drum-lane reference into SongwriterProjectSnapshot.drumPatterns
  final String? patternId;

  // audio-lane reference into SongwriterProjectSnapshot.audioClips
  final String? audioClipId;

  // lyric-bearing fields (any harmony / silent block can carry lyrics)
  final List<String> lyrics;
  final bool isSilent;

  const SongBlock({
    required this.id,
    required this.startBar,
    required this.spanBars,
    this.saveId,
    this.embedded,
    this.chordSymbol,
    this.chordQuality,
    this.chordRootPc,
    this.chordNotes = const [],
    this.romanNumeral,
    this.chordSegments = const [],
    this.patternId,
    this.audioClipId,
    this.lyrics = const [],
    this.isSilent = false,
  });

  int get endBar => startBar + spanBars;

  SongBlock copyWith({
    String? id,
    int? startBar,
    int? spanBars,
    String? saveId,
    InstrumentSnapshot? embedded,
    String? chordSymbol,
    String? chordQuality,
    int? chordRootPc,
    List<String>? chordNotes,
    String? romanNumeral,
    List<ChordSegment>? chordSegments,
    String? patternId,
    String? audioClipId,
    List<String>? lyrics,
    bool? isSilent,
    bool clearRomanNumeral = false,
    bool clearChordData = false,
    bool clearChordIdentity = false,
    bool clearChordSegments = false,
    bool clearSaveId = false,
    bool clearEmbedded = false,
    bool clearPatternId = false,
    bool clearAudioClipId = false,
  }) => SongBlock(
    id: id ?? this.id,
    startBar: startBar ?? this.startBar,
    spanBars: spanBars ?? this.spanBars,
    saveId: clearSaveId ? null : (saveId ?? this.saveId),
    embedded: clearEmbedded ? null : (embedded ?? this.embedded),
    chordSymbol: clearChordData ? null : (chordSymbol ?? this.chordSymbol),
    chordQuality: clearChordData || clearChordIdentity
        ? null
        : (chordQuality ?? this.chordQuality),
    chordRootPc: clearChordData || clearChordIdentity
        ? null
        : (chordRootPc ?? this.chordRootPc),
    chordNotes: clearChordData ? const [] : (chordNotes ?? this.chordNotes),
    romanNumeral: clearRomanNumeral || clearChordData || clearChordIdentity
        ? null
        : (romanNumeral ?? this.romanNumeral),
    chordSegments: clearChordData || clearChordSegments
        ? const []
        : (chordSegments ?? this.chordSegments),
    patternId: clearPatternId ? null : (patternId ?? this.patternId),
    audioClipId: clearAudioClipId ? null : (audioClipId ?? this.audioClipId),
    lyrics: lyrics ?? this.lyrics,
    isSilent: isSilent ?? this.isSilent,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'startBar': startBar,
    'spanBars': spanBars,
    'saveId': saveId,
    'embedded': embedded?.toJson(),
    'chordSymbol': chordSymbol,
    'chordQuality': chordQuality,
    'chordRootPc': chordRootPc,
    'chordNotes': chordNotes,
    'romanNumeral': romanNumeral,
    if (chordSegments.isNotEmpty)
      'chordSegments': chordSegments.map((s) => s.toJson()).toList(),
    'patternId': patternId,
    'audioClipId': audioClipId,
    'lyrics': lyrics,
    'isSilent': isSilent,
  };

  factory SongBlock.fromJson(Map<String, dynamic> json) => SongBlock(
    id: json['id'] as String,
    startBar: json['startBar'] as int? ?? 0,
    spanBars: json['spanBars'] as int? ?? 1,
    saveId: json['saveId'] as String?,
    embedded: json['embedded'] == null
        ? null
        : InstrumentSnapshot.fromJson(json['embedded'] as Map<String, dynamic>),
    chordSymbol: json['chordSymbol'] as String?,
    chordQuality: json['chordQuality'] as String?,
    chordRootPc: json['chordRootPc'] as int?,
    chordNotes:
        (json['chordNotes'] as List?)?.map((e) => e as String).toList() ??
        const [],
    romanNumeral: json['romanNumeral'] as String?,
    chordSegments:
        (json['chordSegments'] as List?)
            ?.map((s) => ChordSegment.fromJson(s as Map<String, dynamic>))
            .toList() ??
        const [],
    patternId: json['patternId'] as String?,
    audioClipId: json['audioClipId'] as String?,
    lyrics:
        (json['lyrics'] as List?)?.map((e) => e as String).toList() ?? const [],
    isSilent: json['isSilent'] as bool? ?? false,
  );
}

class SongwriterConfig {
  final int tempo; // BPM
  final int beatsPerBar; // time-signature numerator
  final int beatUnit; // time-signature denominator
  final int? keyRoot; // pitch class 0-11, null = no key
  final String? keyScaleName; // e.g. 'major'

  const SongwriterConfig({
    required this.tempo,
    required this.beatsPerBar,
    required this.beatUnit,
    this.keyRoot,
    this.keyScaleName,
  });

  int get ticksPerBeat => ticksPerBeatForUnit(beatUnit);

  /// Ticks in one bar at this time signature.
  int get measureTicks => ticksPerBeat * beatsPerBar;

  SongwriterConfig copyWith({
    int? tempo,
    int? beatsPerBar,
    int? beatUnit,
    int? keyRoot,
    String? keyScaleName,
    bool clearKey = false,
  }) => SongwriterConfig(
    tempo: tempo ?? this.tempo,
    beatsPerBar: beatsPerBar ?? this.beatsPerBar,
    beatUnit: beatUnit ?? this.beatUnit,
    keyRoot: clearKey ? null : (keyRoot ?? this.keyRoot),
    keyScaleName: clearKey ? null : (keyScaleName ?? this.keyScaleName),
  );

  Map<String, dynamic> toJson() => {
    'tempo': tempo,
    'beatsPerBar': beatsPerBar,
    'beatUnit': beatUnit,
    'keyRoot': keyRoot,
    'keyScaleName': keyScaleName,
  };

  factory SongwriterConfig.fromJson(Map<String, dynamic> json) =>
      SongwriterConfig(
        tempo: json['tempo'] as int? ?? 120,
        beatsPerBar: json['beatsPerBar'] as int? ?? 4,
        beatUnit: json['beatUnit'] as int? ?? 4,
        keyRoot: json['keyRoot'] as int?,
        keyScaleName: json['keyScaleName'] as String?,
      );
}

class SongLane {
  final String id;
  final SongLaneKind kind;
  final String? label;
  final int order;
  final int repeat; // tiles this lane's block pattern N times
  final List<SongBlock> blocks;
  final double volume; // 0.0–1.0 playback gain
  final double pan; // -1.0 (left) .. 1.0 (right)
  final bool muted;

  /// Save lane: harmony lane whose chord data drives this lane. Null resolves
  /// to the section's primary Harmony lane. Guitar Strum lanes use null as an
  /// explicit unassigned state and never follow the primary lane.
  final String? anchorLaneId;

  /// Instrument used by a Harmony Lane; null for other lane kinds.
  final HarmonyLaneInstrument? harmonyInstrument;

  /// Playback sound for a Melody lane; null retains legacy fallback behavior.
  final MelodyLaneSound? melodySound;

  /// Guitar sound of a Harmony lane on Guitar: its chords, its rhythm and its
  /// voicings play it. Null follows the app's guitar sound preference.
  final GuitarTone? guitarTone;

  /// Guitar Strum lane: true lets the strokes take the place of the chord hit
  /// in the bars they cover, each one ringing until the next. Null and false
  /// keep the hit and play short strokes over it, as rhythms made before this
  /// field did; null also keeps a rhythm on a Piano lane silent.
  final bool? rhythmReplacesHit;

  /// Melody lane: General MIDI program (0-127) of the track in the imported
  /// file, whatever sound plays it here.
  final int? sourceProgram;

  /// The track of the song this lane is one section's part of: lanes of
  /// different sections with the same id are the same track. Null until the
  /// lane is placed, when [id] stands for it. The rhythm and the voicings of a
  /// chord track have none: they follow their Harmony lane. See
  /// `songwriter_track_rules.dart`.
  final String? trackId;

  const SongLane({
    required this.id,
    required this.kind,
    required this.order,
    this.label,
    this.repeat = 1,
    this.blocks = const [],
    this.volume = 1.0,
    this.pan = 0.0,
    this.muted = false,
    this.anchorLaneId,
    this.harmonyInstrument,
    this.melodySound,
    this.guitarTone,
    this.rhythmReplacesHit,
    this.sourceProgram,
    this.trackId,
  });

  SongLane copyWith({
    String? id,
    SongLaneKind? kind,
    String? label,
    int? order,
    int? repeat,
    List<SongBlock>? blocks,
    double? volume,
    double? pan,
    bool? muted,
    String? anchorLaneId,
    HarmonyLaneInstrument? harmonyInstrument,
    MelodyLaneSound? melodySound,
    GuitarTone? guitarTone,
    bool? rhythmReplacesHit,
    int? sourceProgram,
    String? trackId,
    bool clearLabel = false,
    bool clearAnchorLaneId = false,
    bool clearHarmonyInstrument = false,
    bool clearGuitarTone = false,
  }) => SongLane(
    id: id ?? this.id,
    kind: kind ?? this.kind,
    label: clearLabel ? null : (label ?? this.label),
    order: order ?? this.order,
    repeat: repeat ?? this.repeat,
    blocks: blocks ?? this.blocks,
    volume: volume ?? this.volume,
    pan: pan ?? this.pan,
    muted: muted ?? this.muted,
    anchorLaneId: clearAnchorLaneId
        ? null
        : (anchorLaneId ?? this.anchorLaneId),
    harmonyInstrument: clearHarmonyInstrument
        ? null
        : (harmonyInstrument ?? this.harmonyInstrument),
    melodySound: melodySound ?? this.melodySound,
    guitarTone: clearGuitarTone ? null : (guitarTone ?? this.guitarTone),
    rhythmReplacesHit: rhythmReplacesHit ?? this.rhythmReplacesHit,
    sourceProgram: sourceProgram ?? this.sourceProgram,
    trackId: trackId ?? this.trackId,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'kind': kind.name,
    'label': label,
    'order': order,
    'repeat': repeat,
    'blocks': blocks.map((b) => b.toJson()).toList(),
    'volume': volume,
    'pan': pan,
    'muted': muted,
    'anchorLaneId': anchorLaneId,
    'harmonyInstrument': harmonyInstrument?.name,
    'melodySound': melodySound?.name,
    'guitarTone': ?guitarTone?.name,
    'rhythmReplacesHit': ?rhythmReplacesHit,
    'sourceProgram': ?sourceProgram,
    'trackId': ?trackId,
  };

  factory SongLane.fromJson(Map<String, dynamic> json) => SongLane(
    id: json['id'] as String,
    kind: _laneKindFromName(json['kind'] as String?),
    label: json['label'] as String?,
    order: json['order'] as int? ?? 0,
    repeat: json['repeat'] as int? ?? 1,
    blocks:
        (json['blocks'] as List?)
            ?.map((b) => SongBlock.fromJson(b as Map<String, dynamic>))
            .toList() ??
        const [],
    volume: (json['volume'] as num?)?.toDouble() ?? 1.0,
    pan: (json['pan'] as num?)?.toDouble() ?? 0.0,
    muted: json['muted'] as bool? ?? false,
    anchorLaneId: json['anchorLaneId'] as String?,
    harmonyInstrument: HarmonyLaneInstrument.fromJson(
      json['harmonyInstrument'] as String?,
    ),
    melodySound: _melodyLaneSoundFromName(json['melodySound'] as String?),
    guitarTone: _guitarToneFromName(json['guitarTone']),
    rhythmReplacesHit: switch (json['rhythmReplacesHit']) {
      final bool replaces => replaces,
      _ => null,
    },
    sourceProgram: switch (json['sourceProgram']) {
      final int program when program >= 0 && program <= 127 => program,
      _ => null,
    },
    trackId: switch (json['trackId']) {
      final String id when id.isNotEmpty => id,
      _ => null,
    },
  );
}

/// Placement-free content for a Writer-native block.
///
/// Bar placement and subsequent lyric edits belong to the block placement.
/// [defaultLyrics] is only the initial lyric seed copied when the save is used
/// to create a new placement. Audio source bytes stay in AudioRepository;
/// this snapshot keeps the complete clip and asset metadata needed to restore
/// the reference.
class WriterBlockSnapshot extends InstrumentSnapshot {
  final SongLaneKind laneKind;
  final bool isSilent;
  final String? chordSymbol;
  final String? chordQuality;
  final int? chordRootPc;
  final List<String> chordNotes;
  final String? romanNumeral;
  final List<String> defaultLyrics;
  final DrumPattern? drumPattern;
  final NotePattern? melodyPattern;
  final WriterMelodyPerformance? melodyPerformance;
  final GuitarStrumPattern? guitarStrumPattern;
  final AudioClip? audioClip;
  final AudioAsset? audioAsset;
  final AudioAsset? stretchedAudioAsset;

  const WriterBlockSnapshot({
    required this.laneKind,
    this.isSilent = false,
    this.chordSymbol,
    this.chordQuality,
    this.chordRootPc,
    this.chordNotes = const [],
    this.romanNumeral,
    this.defaultLyrics = const [],
    this.drumPattern,
    this.melodyPattern,
    this.melodyPerformance,
    this.guitarStrumPattern,
    this.audioClip,
    this.audioAsset,
    this.stretchedAudioAsset,
  });

  @override
  String get instrument => 'writer_block';

  @override
  List<String> get selectedNotes => chordNotes;

  @override
  PendingChord? get pendingChord => null;

  @override
  PendingScale? get pendingScale => null;

  @override
  Map<String, dynamic> toJson() => {
    'type': 'writer_block',
    'instrument': instrument,
    'laneKind': laneKind.name,
    'isSilent': isSilent,
    'chordSymbol': chordSymbol,
    'chordQuality': chordQuality,
    'chordRootPc': chordRootPc,
    'chordNotes': chordNotes,
    'romanNumeral': romanNumeral,
    'defaultLyrics': defaultLyrics,
    'drumPattern': drumPattern?.toJson(),
    'melodyPattern': melodyPattern?.toJson(),
    if (melodyPerformance != null)
      'melodyPerformance': melodyPerformance!.toJson(),
    'guitarStrumPattern': guitarStrumPattern?.toJson(),
    'audioClip': audioClip?.toJson(),
    'audioAsset': audioAsset?.toJson(),
    'stretchedAudioAsset': stretchedAudioAsset?.toJson(),
  };

  factory WriterBlockSnapshot.fromJson(
    Map<String, dynamic> json,
  ) => WriterBlockSnapshot(
    laneKind: _laneKindFromName(json['laneKind'] as String?),
    isSilent: json['isSilent'] as bool? ?? false,
    chordSymbol: json['chordSymbol'] as String?,
    chordQuality: json['chordQuality'] as String?,
    chordRootPc: json['chordRootPc'] as int?,
    chordNotes: (json['chordNotes'] as List?)?.cast<String>() ?? const [],
    romanNumeral: json['romanNumeral'] as String?,
    defaultLyrics: (json['defaultLyrics'] as List?)?.cast<String>() ?? const [],
    drumPattern: json['drumPattern'] == null
        ? null
        : DrumPattern.fromJson(json['drumPattern'] as Map<String, dynamic>),
    melodyPattern: json['melodyPattern'] == null
        ? null
        : NotePattern.fromJson(json['melodyPattern'] as Map<String, dynamic>),
    melodyPerformance: json['melodyPerformance'] == null
        ? null
        : WriterMelodyPerformance.fromJson(
            json['melodyPerformance'] as Map<String, dynamic>,
          ),
    guitarStrumPattern: json['guitarStrumPattern'] == null
        ? null
        : GuitarStrumPattern.fromJson(
            json['guitarStrumPattern'] as Map<String, dynamic>,
          ),
    audioClip: json['audioClip'] == null
        ? null
        : AudioClip.fromJson(json['audioClip'] as Map<String, dynamic>),
    audioAsset: json['audioAsset'] == null
        ? null
        : AudioAsset.fromJson(json['audioAsset'] as Map<String, dynamic>),
    stretchedAudioAsset: json['stretchedAudioAsset'] == null
        ? null
        : AudioAsset.fromJson(
            json['stretchedAudioAsset'] as Map<String, dynamic>,
          ),
  );
}

/// Physical fretboard location for a Writer melody note. `stringIndex` is
/// zero-based (high string first), and `fret` is the physical fret number.
class FretboardNotePosition {
  final int stringIndex;
  final int fret;

  const FretboardNotePosition({required this.stringIndex, required this.fret});

  Map<String, dynamic> toJson() => {'stringIndex': stringIndex, 'fret': fret};

  factory FretboardNotePosition.fromJson(Map<String, dynamic> json) =>
      FretboardNotePosition(
        stringIndex: json['stringIndex'] as int,
        fret: json['fret'] as int,
      );
}

/// Instrument target and per-note physical positions for a Writer melody.
/// Piano positions are the note's MIDI key, already stored on NotePatternNote.
class WriterMelodyPerformance {
  final HarmonyLaneInstrument instrument;
  final Map<String, FretboardNotePosition> fretboardPositionsByNoteId;

  const WriterMelodyPerformance({
    required this.instrument,
    this.fretboardPositionsByNoteId = const {},
  });

  WriterMelodyPerformance copyWith({
    HarmonyLaneInstrument? instrument,
    Map<String, FretboardNotePosition>? fretboardPositionsByNoteId,
  }) => WriterMelodyPerformance(
    instrument: instrument ?? this.instrument,
    fretboardPositionsByNoteId:
        fretboardPositionsByNoteId ?? this.fretboardPositionsByNoteId,
  );

  Map<String, dynamic> toJson() => {
    'instrument': instrument.name,
    'fretboardPositionsByNoteId': fretboardPositionsByNoteId.map(
      (noteId, position) => MapEntry(noteId, position.toJson()),
    ),
  };

  factory WriterMelodyPerformance.fromJson(Map<String, dynamic> json) =>
      WriterMelodyPerformance(
        instrument:
            HarmonyLaneInstrument.fromJson(json['instrument'] as String?) ??
            HarmonyLaneInstrument.piano,
        fretboardPositionsByNoteId:
            (json['fretboardPositionsByNoteId'] as Map?)?.map(
              (key, value) => MapEntry(
                key as String,
                FretboardNotePosition.fromJson(value as Map<String, dynamic>),
              ),
            ) ??
            const {},
      );
}

class SongwriterProjectSnapshot extends InstrumentSnapshot {
  final String name;
  final SongwriterConfig config;
  final List<SongSection> sections;
  final List<DrumPattern> drumPatterns;
  final List<NotePattern> melodyPatterns;
  final Map<String, WriterMelodyPerformance> melodyPerformancesByPatternId;
  final List<GuitarStrumPattern> guitarStrumPatterns;
  final List<AudioAsset> audioAssets;
  final List<AudioClip> audioClips;
  final int strumAnchorMigrationVersion;

  /// Below [laneTrackCurrentVersion] the lanes do not say which track they are:
  /// the project comes from before [SongLane.trackId], or from a version of the
  /// app that dropped it.
  final int laneTrackVersion;

  const SongwriterProjectSnapshot({
    this.name = 'Untitled song',
    required this.config,
    this.sections = const [],
    this.drumPatterns = const [],
    this.melodyPatterns = const [],
    this.melodyPerformancesByPatternId = const {},
    this.guitarStrumPatterns = const [],
    this.audioAssets = const [],
    this.audioClips = const [],
    this.strumAnchorMigrationVersion = strumAnchorMigrationCurrentVersion,
    this.laneTrackVersion = laneTrackCurrentVersion,
  });

  @override
  String get instrument => 'songwriter';

  @override
  List<String> get selectedNotes {
    final set = <String>{};
    for (final section in sections) {
      for (final lane in section.lanes) {
        for (final block in lane.blocks) {
          set.addAll(block.chordNotes);
        }
      }
    }
    for (final clip in audioClips) {
      for (final seg in clip.segments) {
        set.addAll(seg.chordNotes);
      }
    }
    return set.toList();
  }

  @override
  PendingChord? get pendingChord => null;

  @override
  PendingScale? get pendingScale => null;

  SongwriterProjectSnapshot copyWith({
    String? name,
    SongwriterConfig? config,
    List<SongSection>? sections,
    List<DrumPattern>? drumPatterns,
    List<NotePattern>? melodyPatterns,
    Map<String, WriterMelodyPerformance>? melodyPerformancesByPatternId,
    List<GuitarStrumPattern>? guitarStrumPatterns,
    List<AudioAsset>? audioAssets,
    List<AudioClip>? audioClips,
    int? strumAnchorMigrationVersion,
    int? laneTrackVersion,
  }) => SongwriterProjectSnapshot(
    name: name ?? this.name,
    config: config ?? this.config,
    sections: sections ?? this.sections,
    drumPatterns: drumPatterns ?? this.drumPatterns,
    melodyPatterns: melodyPatterns ?? this.melodyPatterns,
    melodyPerformancesByPatternId:
        melodyPerformancesByPatternId ?? this.melodyPerformancesByPatternId,
    guitarStrumPatterns: guitarStrumPatterns ?? this.guitarStrumPatterns,
    audioAssets: audioAssets ?? this.audioAssets,
    audioClips: audioClips ?? this.audioClips,
    strumAnchorMigrationVersion:
        strumAnchorMigrationVersion ?? this.strumAnchorMigrationVersion,
    laneTrackVersion: laneTrackVersion ?? this.laneTrackVersion,
  );

  @override
  Map<String, dynamic> toJson() => {
    'type': 'songwriter',
    'instrument': 'songwriter',
    'name': name,
    'config': config.toJson(),
    'sections': sections.map((s) => s.toJson()).toList(),
    'drumPatterns': drumPatterns.map((p) => p.toJson()).toList(),
    'melodyPatterns': melodyPatterns.map((p) => p.toJson()).toList(),
    if (melodyPerformancesByPatternId.isNotEmpty)
      'melodyPerformancesByPatternId': melodyPerformancesByPatternId.map(
        (patternId, performance) => MapEntry(patternId, performance.toJson()),
      ),
    'guitarStrumPatterns': guitarStrumPatterns.map((p) => p.toJson()).toList(),
    'audioAssets': audioAssets.map((a) => a.toJson()).toList(),
    'audioClips': audioClips.map((c) => c.toJson()).toList(),
    'strumAnchorMigrationVersion': strumAnchorMigrationVersion,
    'laneTrackVersion': laneTrackVersion,
  };

  factory SongwriterProjectSnapshot.fromJson(Map<String, dynamic> json) =>
      SongwriterProjectSnapshot(
        name: (json['name'] as String?)?.trim().isNotEmpty == true
            ? json['name'] as String
            : 'Untitled song',
        config: SongwriterConfig.fromJson(
          json['config'] as Map<String, dynamic>? ?? const {},
        ),
        sections:
            (json['sections'] as List?)
                ?.map((s) => SongSection.fromJson(s as Map<String, dynamic>))
                .toList() ??
            const [],
        drumPatterns:
            (json['drumPatterns'] as List?)
                ?.map((p) => DrumPattern.fromJson(p as Map<String, dynamic>))
                .toList() ??
            const [],
        melodyPatterns:
            (json['melodyPatterns'] as List?)
                ?.map((p) => NotePattern.fromJson(p as Map<String, dynamic>))
                .toList() ??
            const [],
        melodyPerformancesByPatternId:
            (json['melodyPerformancesByPatternId'] as Map?)?.map(
              (key, value) => MapEntry(
                key as String,
                WriterMelodyPerformance.fromJson(value as Map<String, dynamic>),
              ),
            ) ??
            const {},
        guitarStrumPatterns:
            (json['guitarStrumPatterns'] as List?)
                ?.map(
                  (p) => GuitarStrumPattern.fromJson(p as Map<String, dynamic>),
                )
                .toList() ??
            const [],
        audioAssets:
            (json['audioAssets'] as List?)
                ?.map((a) => AudioAsset.fromJson(a as Map<String, dynamic>))
                .toList() ??
            const [],
        audioClips:
            (json['audioClips'] as List?)
                ?.map((c) => AudioClip.fromJson(c as Map<String, dynamic>))
                .toList() ??
            const [],
        strumAnchorMigrationVersion:
            json['strumAnchorMigrationVersion'] as int? ?? 0,
        laneTrackVersion: json['laneTrackVersion'] as int? ?? 0,
      );
}

class SongSection {
  final String id;
  final String? label; // optional free text
  final int lengthBars;
  final int order;
  final int repeat; // loops the whole section N times
  final List<SongLane> lanes;
  // Free-text lyrics for the section, one entry per repeat instance (verse).
  // Decoupled from bars: see [SongBlock.lyrics] for the per-chord variant.
  final List<String> lyrics;

  const SongSection({
    required this.id,
    required this.lengthBars,
    required this.order,
    this.label,
    this.repeat = 1,
    this.lanes = const [],
    this.lyrics = const [],
  });

  SongSection copyWith({
    String? label,
    int? lengthBars,
    int? order,
    int? repeat,
    List<SongLane>? lanes,
    List<String>? lyrics,
    bool clearLabel = false,
  }) => SongSection(
    id: id,
    label: clearLabel ? null : (label ?? this.label),
    lengthBars: lengthBars ?? this.lengthBars,
    order: order ?? this.order,
    repeat: repeat ?? this.repeat,
    lanes: lanes ?? this.lanes,
    lyrics: lyrics ?? this.lyrics,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'label': label,
    'lengthBars': lengthBars,
    'order': order,
    'repeat': repeat,
    'lanes': lanes.map((l) => l.toJson()).toList(),
    'lyrics': lyrics,
  };

  factory SongSection.fromJson(Map<String, dynamic> json) => SongSection(
    id: json['id'] as String,
    label: json['label'] as String?,
    lengthBars: json['lengthBars'] as int? ?? 4,
    order: json['order'] as int? ?? 0,
    repeat: json['repeat'] as int? ?? 1,
    lanes:
        (json['lanes'] as List?)
            ?.map((l) => SongLane.fromJson(l as Map<String, dynamic>))
            .toList() ??
        const [],
    lyrics:
        (json['lyrics'] as List?)?.map((e) => e as String).toList() ?? const [],
  );
}
