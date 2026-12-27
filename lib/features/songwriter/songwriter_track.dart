/// What the Writer calls a track, read from the lanes that hold it, and the
/// changes that act on the whole of it.
///
/// A chord track is a Harmony lane with the Guitar Strum lane that plays it,
/// its *rhythm*, and the voicing lanes anchored to it. Every other lane is a
/// track of its own, a Guitar Strum lane without a chord track included.
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/guitar_sound.dart' show GuitarTone;
import '../../models/harmony_lane_instrument.dart';
import '../../models/songwriter.dart';
import '../../schema/rules/songwriter_play_along_rules.dart'
    show PlayAlongFollowed, playAlongLane;
import '../../schema/rules/songwriter_playback_rules.dart'
    show sectionBarGlobalTick;
import '../../schema/rules/songwriter_name_rules.dart';
import '../../schema/rules/songwriter_rules.dart';
import '../../schema/rules/songwriter_track_rules.dart'
    show laneOfTrack, laneTrackId, trackLanes;
import '../../store/save_system_store.dart';
import '../../store/settings_store.dart';
import '../../store/songwriter_playback_store.dart';
import '../../store/songwriter_practice_store.dart';
import '../../store/songwriter_store.dart';
import 'songwriter_undo.dart';

export '../../schema/rules/songwriter_name_rules.dart' show givenLaneName;

class SongTrack {
  SongTrack({
    required this.project,
    required this.section,
    required this.lane,
    required this.defaultInstrument,
  });

  /// The song, which names and numbers its tracks.
  final SongwriterProjectSnapshot project;
  final SongSection section;

  /// The lane that names the track. Its id is empty for the chord row a
  /// section shows before its first chord.
  final SongLane lane;

  /// What a Harmony lane without an instrument of its own plays on.
  final HarmonyLaneInstrument defaultInstrument;

  SongLaneKind get kind => lane.kind;

  /// The Guitar Strum lanes that play this chord track. The app makes one at
  /// most; a file could hold more.
  late final List<SongLane> rhythms = kind != SongLaneKind.harmony
      ? const []
      : [
          for (final candidate in section.lanes)
            if (guitarStrumAnchorLane(
                  section,
                  candidate,
                  projectDefault: defaultInstrument,
                )?.id ==
                lane.id)
              candidate,
        ];

  /// The voicing lanes drawn on this chord track.
  late final List<SongLane> voicings = kind != SongLaneKind.harmony
      ? const []
      : [
          for (final candidate in section.lanes)
            if (candidate.kind == SongLaneKind.save &&
                saveAnchorLane(section, candidate)?.id == lane.id)
              candidate,
        ];

  /// The tracks among which this one moves, in the order the sheet shows them.
  late final List<SongLane> peers = [
    for (final candidate in section.lanes)
      if (candidate.kind == kind &&
          (kind != SongLaneKind.guitarStrum ||
              guitarStrumAnchorLane(
                    section,
                    candidate,
                    projectDefault: defaultInstrument,
                  ) ==
                  null))
        candidate,
  ];

  int get index => peers.indexWhere((candidate) => candidate.id == lane.id);

  bool get isPrimaryChords =>
      kind == SongLaneKind.harmony &&
      primaryHarmonyLane(section)?.id == lane.id;

  /// What it sounds on; null for a kind without a choice.
  late final HarmonyLaneInstrument? instrument = laneInstrument(
    project,
    lane,
    projectDefault: defaultInstrument,
  );

  bool get isGuitarChords =>
      kind == SongLaneKind.harmony &&
      instrument == HarmonyLaneInstrument.fretboard;

  late final String name = laneDisplayName(
    project,
    section,
    lane,
    projectDefault: defaultInstrument,
  );

  /// Its sound in a word (see `laneSoundName`). [preference] is the app's
  /// guitar sound.
  String soundName(GuitarTone preference) => laneSoundName(
    project,
    lane,
    projectDefault: defaultInstrument,
    preference: preference,
  );

  /// A guitar track without a sound of its own: it plays the app's.
  bool get followsAppSound =>
      instrument == HarmonyLaneInstrument.fretboard &&
      lane.guitarTone == null &&
      lane.melodySound == null;

  /// The sections that have the track, this one included.
  late final int sectionCount = () {
    final trackId = laneTrackId(section, lane);
    return project.sections
        .where((section) => laneOfTrack(section, trackId) != null)
        .length;
  }();

  /// It in every section of the song that has it, this one included. For a
  /// rhythm, the one of the same chord track.
  late final List<SongTrack> places = [
    for (final place in trackLanes(project.sections, section, lane))
      SongTrack(
        project: project,
        section: place.section,
        lane: place.lane,
        defaultInstrument: defaultInstrument,
      ),
  ];

  String get kindName => switch (kind) {
    SongLaneKind.harmony => 'Chords',
    SongLaneKind.melody => 'Notes',
    SongLaneKind.drum => 'Drums',
    SongLaneKind.audio => 'Audio',
    SongLaneKind.guitarStrum => 'Rhythm',
    SongLaneKind.save => 'Voicing',
  };

  IconData get icon => trackIcon(kind, instrument);

  /// Play along can follow it.
  bool get canFollow =>
      lane.id.isNotEmpty &&
      const [
        SongLaneKind.harmony,
        SongLaneKind.melody,
        SongLaneKind.drum,
      ].contains(kind);

  /// Everything the track sounds with is muted.
  bool get isMuted => lane.muted && rhythms.every((rhythm) => rhythm.muted);

  /// What still sounds when only part of the track is muted.
  String? get partialSoundNote => rhythms.isEmpty || isMuted
      ? null
      : lane.muted
      ? 'Only the rhythm plays'
      : rhythms.every((rhythm) => rhythm.muted)
      ? 'Only the chords play'
      : null;
}

/// What a track plays on, as one icon for the whole app.
IconData trackIcon(SongLaneKind kind, HarmonyLaneInstrument? instrument) =>
    switch (kind) {
      SongLaneKind.harmony || SongLaneKind.melody => instrumentIcon(instrument),
      SongLaneKind.drum => Icons.graphic_eq,
      SongLaneKind.audio => Icons.mic,
      SongLaneKind.guitarStrum => Icons.swap_vert_rounded,
      SongLaneKind.save => Icons.bookmark_outline,
    };

IconData instrumentIcon(HarmonyLaneInstrument? instrument) =>
    instrument == HarmonyLaneInstrument.fretboard
    ? Icons.grid_on_rounded
    : Icons.piano_outlined;

/// [section]'s tracks in the order of the sheet: chords, rhythms without a
/// chord track, notes, drums, audio.
List<SongTrack> sectionTracks(
  SongwriterProjectSnapshot project,
  SongSection section,
  HarmonyLaneInstrument defaultInstrument,
) => [
  for (final kind in const [
    SongLaneKind.harmony,
    SongLaneKind.guitarStrum,
    SongLaneKind.melody,
    SongLaneKind.drum,
    SongLaneKind.audio,
  ])
    for (final lane in section.lanes)
      if (lane.kind == kind &&
          guitarStrumAnchorLane(
                section,
                lane,
                projectDefault: defaultInstrument,
              ) ==
              null)
        SongTrack(
          project: project,
          section: section,
          lane: lane,
          defaultInstrument: defaultInstrument,
        ),
];

/// The instrument of Harmony lanes without one of their own, kept up to date.
HarmonyLaneInstrument watchDefaultHarmonyInstrument(WidgetRef ref) {
  ref.watch(
    saveSystemProvider.select(
      (state) => state.folders
          .where((folder) => folder.id == state.selectedProjectId)
          .firstOrNull
          ?.projectConfig
          ?.defaultHarmonyInstrument,
    ),
  );
  ref.watch(
    settingsProvider.select((s) => s.defaultNewProjectHarmonyInstrument),
  );
  return ref
      .read(songwriterProvider.notifier)
      .projectDefaultHarmonyInstrumentForSelectedProject;
}

/// The name [lane] of [section] goes by at this moment.
String laneNameNow(WidgetRef ref, SongSection section, SongLane lane) =>
    laneDisplayName(
      ref.read(songwriterProvider),
      section,
      lane,
      projectDefault: ref
          .read(songwriterProvider.notifier)
          .projectDefaultHarmonyInstrumentForSelectedProject,
    );

/// The project, read again whenever the name of a lane of [section] changes:
/// an automatic one is numbered in the whole song, so a track of another
/// section can change it.
SongwriterProjectSnapshot watchTrackNames(
  WidgetRef ref,
  SongSection section,
  HarmonyLaneInstrument defaultInstrument,
) {
  ref.watch(
    songwriterProvider.select(
      (project) => [
        for (final lane in section.lanes)
          laneDisplayName(
            project,
            section,
            lane,
            projectDefault: defaultInstrument,
          ),
      ].join('\n'),
    ),
  );
  return ref.read(songwriterProvider);
}

String sectionDisplayName(SongSection section, int index) =>
    (section.label?.trim().isNotEmpty ?? false)
    ? section.label!.trim()
    : 'Section ${index + 1}';

/// `bar 3` or `bars 1–4`, counted in the section.
String blockBars(SongBlock block) => block.spanBars == 1
    ? 'bar ${block.startBar + 1}'
    : 'bars ${block.startBar + 1}–${block.endBar}';

/// Says [message] with an Undo for the change just made.
void showTrackUndoSnack(BuildContext context, WidgetRef ref, String message) {
  final notifier = ref.read(songwriterProvider.notifier);
  final revision = notifier.historyRevision;
  showUndoSnack(
    context,
    message,
    historyRevision: notifier.historyRevisionListenable,
    expectedRevision: revision,
    onUndo: () => notifier.undo(ifRevision: revision),
  );
}

// ── Play along ──

bool _follows(
  PlayAlongFollowed? followed,
  SongSection section,
  SongLane lane,
) =>
    followed != null &&
    playAlongLane(
          section,
          followed.kind,
          followed.index,
          trackId: followed.trackId,
        )?.id ==
        lane.id;

/// Whether Play along follows [lane] in [section], kept up to date.
bool isFollowed(WidgetRef ref, SongSection section, SongLane lane) => ref.watch(
  playAlongFollowedProvider.select(
    (followed) => _follows(followed, section, lane),
  ),
);

/// Whether Play along follows [lane] in [section] at this moment.
bool isFollowedNow(WidgetRef ref, SongSection section, SongLane lane) =>
    _follows(ref.read(playAlongFollowedProvider), section, lane);

/// Makes Play along follow the track of [lane] through the song, and parks the
/// start at this pass of its section while nothing plays.
void followLane(
  WidgetRef ref,
  SongSection section,
  SongLane lane,
  int instanceIndex,
) {
  final project = ref.read(songwriterProvider);
  final trackId = laneTrackId(section, lane);
  final option = ref
      .read(playAlongFollowOptionsProvider)
      .where((option) => option.trackId == trackId)
      .firstOrNull;
  if (option != null) {
    ref.read(songwriterPracticeProvider.notifier).followTrack(option);
  }
  if (ref.read(songwriterPlaybackProvider).status ==
      SongwriterPlaybackStatus.idle) {
    ref
        .read(songwriterStartTickProvider.notifier)
        .setTick(
          sectionBarGlobalTick(
            project.sections,
            project.config,
            section.id,
            0,
            instanceIndex: instanceIndex,
          ),
        );
  }
}

/// Plays the song from [bar] of this pass of [section].
void playFromSectionBar(
  WidgetRef ref,
  SongSection section,
  int bar,
  int instanceIndex,
) {
  final project = ref.read(songwriterProvider);
  ref.read(songwriterPlaybackProvider.notifier)
    ..stopPlayback()
    ..startPlayback(
      startTick: sectionBarGlobalTick(
        project.sections,
        project.config,
        section.id,
        bar,
        instanceIndex: instanceIndex,
      ),
    );
}

// ── Changes to the whole track ──

/// Mutes or unmutes everything [track] sounds with, in its section or in the
/// [wholeSong], as one undo step.
void setTrackMuted(
  WidgetRef ref,
  SongTrack track,
  bool muted, {
  bool wholeSong = false,
}) {
  final notifier = ref.read(songwriterProvider.notifier);
  final places = wholeSong ? track.places : [track];
  notifier.runHistoryGroup(() {
    for (final (section, lane) in [
      (track.section, track.lane),
      for (final place in places)
        for (final rhythm in place.rhythms) (place.section, rhythm),
    ]) {
      notifier.setLaneMuted(
        sectionId: section.id,
        laneId: lane.id,
        muted: muted,
        wholeSong: wholeSong,
      );
    }
  });
}

/// Moves [track] one place up (-1) or down (1) among its [SongTrack.peers], as
/// one undo step.
void moveTrack(WidgetRef ref, SongTrack track, int delta) {
  final target = track.index + delta;
  if (track.index < 0 || target < 0 || target >= track.peers.length) return;
  final sectionId = track.section.id;
  final notifier = ref.read(songwriterProvider.notifier);
  final sameKind = [
    for (final lane in track.section.lanes)
      if (lane.kind == track.kind) lane.id,
  ];
  // Peers are neighbours for every kind but rhythms, which skip over those of
  // chord tracks.
  final steps =
      sameKind.indexOf(track.peers[target].id) -
      sameKind.indexOf(track.lane.id);
  final primary = primaryHarmonyLane(track.section);
  final primaryChanges =
      track.kind == SongLaneKind.harmony &&
      (track.isPrimaryChords || track.peers[target].id == primary?.id);
  HapticFeedback.lightImpact();
  notifier.runHistoryGroup(() {
    if (primaryChanges) {
      // A voicing lane without an anchor plays on whichever chord track comes
      // first: name today's one so its voicings stay with it.
      for (final lane in track.section.lanes) {
        if (lane.kind == SongLaneKind.save && lane.anchorLaneId == null) {
          notifier.setLaneAnchorLane(
            sectionId: sectionId,
            laneId: lane.id,
            harmonyLaneId: primary!.id,
          );
        }
      }
    }
    for (var i = 0; i < steps.abs(); i++) {
      notifier.moveLaneWithinKind(sectionId, track.lane.id, steps.sign);
    }
  });
}

/// Removes [track] with its rhythm and its voicings, as one undo step.
void deleteTrack(BuildContext context, WidgetRef ref, SongTrack track) {
  final notifier = ref.read(songwriterProvider.notifier);
  final before = notifier.historyRevision;
  HapticFeedback.mediumImpact();
  notifier.runHistoryGroup(() {
    for (final rhythm in track.rhythms) {
      notifier.removeLane(sectionId: track.section.id, laneId: rhythm.id);
    }
    // The store takes the voicing lanes of a Harmony lane along.
    notifier.removeLane(sectionId: track.section.id, laneId: track.lane.id);
  });
  if (notifier.historyRevision == before) return;
  showTrackUndoSnack(context, ref, 'Track deleted');
}
