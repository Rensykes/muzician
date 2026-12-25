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

import '../../models/harmony_lane_instrument.dart';
import '../../models/songwriter.dart';
import '../../schema/rules/songwriter_play_along_rules.dart'
    show initialLaneView;
import '../../schema/rules/songwriter_playback_rules.dart'
    show sectionBarGlobalTick;
import '../../schema/rules/songwriter_rules.dart';
import '../../store/save_system_store.dart';
import '../../store/settings_store.dart';
import '../../store/songwriter_playback_store.dart';
import '../../store/songwriter_practice_store.dart';
import '../../store/songwriter_store.dart';
import 'songwriter_undo.dart';

class SongTrack {
  SongTrack({
    required this.section,
    required this.lane,
    required this.defaultInstrument,
  });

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

  bool get isGuitarChords =>
      kind == SongLaneKind.harmony &&
      effectiveHarmonyInstrument(lane, defaultInstrument) ==
          HarmonyLaneInstrument.fretboard;

  String get name => laneDisplayName(section, lane);

  String get kindName => switch (kind) {
    SongLaneKind.harmony => 'Chords',
    SongLaneKind.melody => 'Notes',
    SongLaneKind.drum => 'Drums',
    SongLaneKind.audio => 'Audio',
    SongLaneKind.guitarStrum => 'Rhythm',
    SongLaneKind.save => 'Voicing',
  };

  IconData get icon => switch (kind) {
    // The placeholder row and lanes older than the instrument choice play on
    // the project's default.
    SongLaneKind.harmony =>
      isGuitarChords ? Icons.grid_on_rounded : Icons.piano_outlined,
    SongLaneKind.melody => switch (lane.melodySound) {
      MelodyLaneSound.piano => Icons.piano_outlined,
      MelodyLaneSound.cleanGuitar ||
      MelodyLaneSound.distortedGuitar => Icons.grid_on_rounded,
      null => Icons.music_note_outlined,
    },
    SongLaneKind.drum => Icons.graphic_eq,
    SongLaneKind.audio => Icons.mic,
    SongLaneKind.guitarStrum => Icons.swap_vert_rounded,
    SongLaneKind.save => Icons.bookmark_outline,
  };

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

/// [section]'s tracks in the order of the sheet: chords, rhythms without a
/// chord track, notes, drums, audio.
List<SongTrack> sectionTracks(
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

/// The name [lane] goes by. Lanes the user never named are numbered within
/// their kind.
String laneDisplayName(SongSection section, SongLane lane) {
  final label = lane.label?.trim() ?? '';
  final index = section.lanes
      .where((candidate) => candidate.kind == lane.kind)
      .toList()
      .indexWhere((candidate) => candidate.id == lane.id);
  final number = index <= 0 ? '' : ' ${index + 1}';
  return switch (lane.kind) {
    // Older projects wrote these kinds' first names as labels.
    SongLaneKind.guitarStrum => rhythmCustomName(lane) ?? 'Rhythm$number',
    SongLaneKind.save =>
      label.isEmpty || label.toLowerCase() == 'save' ? 'Voicing$number' : label,
    _ when label.isNotEmpty => label,
    SongLaneKind.harmony => harmonyLaneFallbackLabel(index < 0 ? 0 : index),
    _ => '${laneKindFallbackLabel(lane.kind)}$number',
  };
}

/// The name the user gave a Guitar Strum lane, or null.
String? rhythmCustomName(SongLane lane) {
  final label = lane.label?.trim() ?? '';
  return label.isEmpty || label.toLowerCase() == 'guitar strum' ? null : label;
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

int _followIndex(SongSection section, SongLane lane) => section.lanes
    .takeWhile((candidate) => candidate.id != lane.id)
    .where((candidate) => candidate.kind == lane.kind)
    .length;

bool _follows(PracticeOptions options, SongLaneKind kind, int index) =>
    options.followedLaneKind == kind && options.followedLaneIndex == index;

/// Whether Play along follows [lane], kept up to date.
bool isFollowed(WidgetRef ref, SongSection section, SongLane lane) {
  final index = _followIndex(section, lane);
  return ref.watch(
    songwriterPracticeProvider.select((p) => _follows(p, lane.kind, index)),
  );
}

/// Whether Play along follows [lane] at this moment.
bool isFollowedNow(WidgetRef ref, SongSection section, SongLane lane) =>
    _follows(
      ref.read(songwriterPracticeProvider),
      lane.kind,
      _followIndex(section, lane),
    );

/// Makes Play along follow [lane], and parks the start at this pass of its
/// section while nothing plays.
void followLane(
  WidgetRef ref,
  SongSection section,
  SongLane lane,
  int instanceIndex,
) {
  final project = ref.read(songwriterProvider);
  if (!isFollowedNow(ref, section, lane)) {
    final index = _followIndex(section, lane);
    ref.read(songwriterPracticeProvider.notifier)
      ..setFollowedLane(lane.kind, index)
      ..setFollowedView(initialLaneView(project, lane.kind, index));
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

/// Mutes or unmutes everything [track] sounds with, as one undo step.
void setTrackMuted(WidgetRef ref, SongTrack track, bool muted) {
  final notifier = ref.read(songwriterProvider.notifier);
  notifier.runHistoryGroup(() {
    for (final lane in [track.lane, ...track.rhythms]) {
      if (lane.muted == muted) continue;
      notifier.setLaneMuted(
        sectionId: track.section.id,
        laneId: lane.id,
        muted: muted,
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

/// Gives [track] a rhythm over the whole section, on the strum lane it already
/// has or on a new one, as one undo step. Returns the id of the new pattern,
/// or null when the store refused.
String? addTrackRhythm(WidgetRef ref, SongTrack track) {
  final sectionId = track.section.id;
  final notifier = ref.read(songwriterProvider.notifier);
  String? patternId;
  notifier.runHistoryGroup(() {
    var laneId = track.rhythms.firstOrNull?.id ?? '';
    if (laneId.isEmpty) {
      laneId = notifier.addLane(
        sectionId: sectionId,
        kind: SongLaneKind.guitarStrum,
      );
      if (laneId.isEmpty) return;
      // The store assigns a new lane to the first free guitar chord track.
      notifier.setLaneAnchorLane(
        sectionId: sectionId,
        laneId: laneId,
        harmonyLaneId: track.lane.id,
      );
    }
    patternId = notifier.addGuitarStrumPattern(
      lengthTicks: ref.read(songwriterProvider).config.measureTicks,
    );
    notifier.addGuitarStrumBlock(
      sectionId: sectionId,
      laneId: laneId,
      patternId: patternId!,
      startBar: 0,
      spanBars: track.section.lengthBars,
    );
  });
  return patternId;
}

/// Takes the rhythm off [track]: its chords play once per bar again. The
/// patterns stay in the project.
void removeTrackRhythm(BuildContext context, WidgetRef ref, SongTrack track) {
  final notifier = ref.read(songwriterProvider.notifier);
  HapticFeedback.lightImpact();
  notifier.runHistoryGroup(() {
    for (final rhythm in track.rhythms) {
      notifier.removeLane(sectionId: track.section.id, laneId: rhythm.id);
    }
  });
  showTrackUndoSnack(context, ref, 'Rhythm removed');
}
