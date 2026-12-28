/// The names the Writer calls things by when the user gave them none.
///
/// A track without a name goes by what it plays: `Guitar chords`,
/// `Piano melody`, `Drums`. The name is worked out each time, never saved, so
/// it follows the sound; a number tells apart the tracks of the song that would
/// go by the same one. Older projects and imports saved the names the app came
/// up with then (`Harmony 2`, `Beat`): those read as no name at all, and stay
/// in the project as they are.
library;

import '../../models/guitar_sound.dart' show GuitarTone;
import '../../models/harmony_lane_instrument.dart';
import '../../models/songwriter.dart';
import 'songwriter_rules.dart';
import 'songwriter_track_rules.dart';

/// Labels the app wrote by itself, by kind, with or without a number.
final _generatedLabels = {
  for (final (kind, names) in const [
    (SongLaneKind.harmony, 'harmony|chords'),
    (SongLaneKind.melody, 'melody'),
    (SongLaneKind.drum, 'beat|drums'),
    (SongLaneKind.audio, 'sample|audio'),
    (SongLaneKind.guitarStrum, 'guitar strum|rhythm'),
    (SongLaneKind.save, 'save|voicing'),
  ])
    kind: RegExp('^(?:$names)(?: \\d+)?\$', caseSensitive: false),
};

/// The name the user or a file gave [lane], or null.
String? givenLaneName(SongLane lane) {
  final label = lane.label?.trim() ?? '';
  return label.isEmpty || _generatedLabels[lane.kind]!.hasMatch(label)
      ? null
      : label;
}

/// What a lane of this kind, playing on [instrument], goes by without a name
/// and before any number. [instrument] matters for chords and notes only.
String automaticTrackName(
  SongLaneKind kind, {
  HarmonyLaneInstrument? instrument,
}) {
  final player = instrument == HarmonyLaneInstrument.piano ? 'Piano' : 'Guitar';
  return switch (kind) {
    SongLaneKind.harmony => '$player chords',
    SongLaneKind.melody => '$player melody',
    _ => laneKindFallbackLabel(kind),
  };
}

/// The instrument [lane] sounds on, or null for a kind without a choice.
/// [projectDefault] is that of Harmony lanes that do not name one.
HarmonyLaneInstrument? laneInstrument(
  SongwriterProjectSnapshot project,
  SongLane lane, {
  required HarmonyLaneInstrument projectDefault,
}) => switch (lane.kind) {
  SongLaneKind.harmony => effectiveHarmonyInstrument(lane, projectDefault),
  SongLaneKind.melody => melodyLaneInstrument(project, lane),
  _ => null,
};

/// The guitar sound [lane] plays, or null when it plays on something else.
/// [preference] is the app's, which a track without a choice of its own
/// follows.
GuitarTone? laneGuitarTone(
  SongwriterProjectSnapshot project,
  SongLane lane, {
  required HarmonyLaneInstrument projectDefault,
  required GuitarTone preference,
}) =>
    laneInstrument(project, lane, projectDefault: projectDefault) !=
        HarmonyLaneInstrument.fretboard
    ? null
    : switch (lane.melodySound) {
        MelodyLaneSound.cleanGuitar => GuitarTone.clean,
        MelodyLaneSound.distortedGuitar => GuitarTone.distorted,
        _ => lane.guitarTone ?? preference,
      };

/// The sound [lane] plays, in a word: `Clean`, `Distorted`, `Piano`,
/// `Drum kit`, `Audio`.
String laneSoundName(
  SongwriterProjectSnapshot project,
  SongLane lane, {
  required HarmonyLaneInstrument projectDefault,
  required GuitarTone preference,
}) => switch (lane.kind) {
  SongLaneKind.harmony || SongLaneKind.melody => switch (laneGuitarTone(
    project,
    lane,
    projectDefault: projectDefault,
    preference: preference,
  )) {
    GuitarTone.clean => 'Clean',
    GuitarTone.distorted => 'Distorted',
    null => 'Piano',
  },
  SongLaneKind.drum => 'Drum kit',
  SongLaneKind.audio => 'Audio',
  SongLaneKind.guitarStrum || SongLaneKind.save => '',
};

/// The name [lane] of [section] goes by, the same everywhere in the app: the
/// one it was given, or its [automaticTrackName] with its number in the song.
///
/// Voicings, and rhythms without a chord track, are numbered in their section.
String laneDisplayName(
  SongwriterProjectSnapshot project,
  SongSection section,
  SongLane lane, {
  required HarmonyLaneInstrument projectDefault,
}) {
  String base(SongLane lane) =>
      givenLaneName(lane) ??
      automaticTrackName(
        lane.kind,
        instrument: laneInstrument(
          project,
          lane,
          projectDefault: projectDefault,
        ),
      );
  final name = base(lane);
  if (givenLaneName(lane) != null) return name;
  final int earlier;
  if (lane.kind == SongLaneKind.save || lane.kind == SongLaneKind.guitarStrum) {
    earlier = section.lanes
        .where((candidate) => candidate.kind == lane.kind)
        .takeWhile((candidate) => candidate.id != lane.id)
        .length;
  } else {
    final trackId = laneTrackId(section, lane);
    final tracks = songTracks(project.sections);
    final index = tracks.indexWhere((track) => track.id == trackId);
    earlier = tracks
        // A row shown before its first lane exists is on no track yet.
        .take(index < 0 ? 0 : index)
        .where(
          (track) =>
              track.kind == lane.kind &&
              track.places.any((place) => base(place.lane) == name),
        )
        .length;
  }
  return earlier == 0 ? name : '$name ${earlier + 1}';
}

/// The name [track] goes by where the whole song counts: the one it was given,
/// in the first section that has one, else its automatic one.
String songTrackName(
  SongwriterProjectSnapshot project,
  SongTrackPlaces track, {
  required HarmonyLaneInstrument projectDefault,
}) =>
    track.places
        .map((place) => givenLaneName(place.lane))
        .nonNulls
        .firstOrNull ??
    laneDisplayName(
      project,
      track.places.first.section,
      track.places.first.lane,
      projectDefault: projectDefault,
    );

/// The General MIDI family of [program], 0 to 127: what a track of an imported
/// file played on there.
String gmFamilyName(int program) => const [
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
][program.clamp(0, 127) ~/ 8];

// ── Rhythms ──

/// Names the app gave every new rhythm before they were numbered.
final _generatedRhythmName = RegExp(
  r'^Strum(?: Pattern)?(?=$| copy| from bar)',
);

/// The name the pattern [id] goes by. `Strum`, which older projects call each
/// of theirs, reads `Rhythm`, `Rhythm 2`, … in the order of the project; the
/// name in the project stays as it is.
String rhythmPatternName(List<GuitarStrumPattern> patterns, String id) {
  final pattern = patterns.where((candidate) => candidate.id == id).firstOrNull;
  if (pattern == null) return 'Rhythm';
  final name = pattern.name.trim();
  if (name.isEmpty) return 'Rhythm';
  if (!_generatedRhythmName.hasMatch(name)) return name;
  final shown = name.replaceFirst(_generatedRhythmName, 'Rhythm');
  final taken = {
    for (final candidate in patterns)
      if (!_generatedRhythmName.hasMatch(candidate.name.trim()))
        candidate.name.trim(),
  };
  final earlier = patterns
      .takeWhile((candidate) => candidate.id != id)
      .where((candidate) => candidate.name.trim() == name)
      .length;
  return _free(shown, taken, skip: earlier);
}

/// A name for a new rhythm that none of [patterns] goes by: `Rhythm`, then
/// `Rhythm 2`.
String newRhythmName(List<GuitarStrumPattern> patterns) => _free('Rhythm', {
  for (final pattern in patterns) rhythmPatternName(patterns, pattern.id),
});

/// The first of `base`, `base 2`, `base 3`, … that is not [taken], after
/// passing over [skip] others.
String _free(String base, Set<String> taken, {int skip = 0}) {
  var left = skip;
  for (var number = 1; ; number++) {
    final name = number == 1 ? base : '$base $number';
    if (taken.contains(name)) continue;
    if (left-- == 0) return name;
  }
}
