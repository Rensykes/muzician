/// Play-along and its practice options. Session-only: nothing here is saved
/// with the project, and the options act on Writer playback only while
/// play-along is open.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/songwriter.dart';
import '../schema/rules/songwriter_play_along_rules.dart';
import 'settings_store.dart';
import 'songwriter_store.dart';

class PracticeOptions {
  const PracticeOptions({
    this.open = false,
    this.countIn = false,
    this.tempoPercent = kPracticeTempoMaxPercent,
    this.loopSection = false,
    this.loopSectionId,
    this.muteChords = false,
    this.followedLaneKind = SongLaneKind.harmony,
    this.followedLaneIndex = 0,
    this.followedTrackId,
    this.followedView = PlayAlongView.piano,
  });

  /// Play-along is showing; the options below apply only then.
  final bool open;

  /// One bar of metronome before the music starts.
  final bool countIn;

  /// Practice tempo, in percent of the project tempo.
  final int tempoPercent;

  /// Repeat the loop zone (see [loopSectionId]) until stop.
  final bool loopSection;

  /// The section the loop repeats, by stable section id; null loops the
  /// whole song. Session-only and independent of the followed lane/source:
  /// repeats resolve to the occurrence holding the playhead (see
  /// `resolvePracticeLoopZone`).
  final String? loopSectionId;

  /// Silence the lanes that play chords, so the player supplies them.
  final bool muteChords;

  /// The kind of track play along follows. When the song has none of this
  /// kind, what it follows falls back (see `playAlongFollowed`); this stored
  /// choice is never rewritten.
  final SongLaneKind followedLaneKind;

  /// The place of the followed track among those of [followedLaneKind]; it
  /// counts only while the song does not have [followedTrackId].
  final int followedLaneIndex;

  /// The track of the song play along follows through its sections; null until
  /// one is chosen.
  final String? followedTrackId;

  /// The view chosen for a Melody or Drum lane; ignored by the fixed chord
  /// view, and replaced by the kind's default when it does not apply to the
  /// followed kind.
  final PlayAlongView followedView;

  bool get countInActive => open && countIn;
  bool get loopActive => open && loopSection;
  bool get muteChordsActive => open && muteChords;

  /// The practice tempo in effect; 100 when play-along is closed.
  int get activeTempoPercent => open ? tempoPercent : kPracticeTempoMaxPercent;

  PracticeOptions copyWith({
    bool? open,
    bool? countIn,
    int? tempoPercent,
    bool? loopSection,
    String? Function()? loopSectionId,
    bool? muteChords,
    SongLaneKind? followedLaneKind,
    int? followedLaneIndex,
    String? Function()? followedTrackId,
    PlayAlongView? followedView,
  }) => PracticeOptions(
    open: open ?? this.open,
    countIn: countIn ?? this.countIn,
    tempoPercent: tempoPercent ?? this.tempoPercent,
    loopSection: loopSection ?? this.loopSection,
    loopSectionId: loopSectionId != null ? loopSectionId() : this.loopSectionId,
    muteChords: muteChords ?? this.muteChords,
    followedLaneKind: followedLaneKind ?? this.followedLaneKind,
    followedLaneIndex: followedLaneIndex ?? this.followedLaneIndex,
    followedTrackId: followedTrackId != null
        ? followedTrackId()
        : this.followedTrackId,
    followedView: followedView ?? this.followedView,
  );
}

class PracticeNotifier extends Notifier<PracticeOptions> {
  @override
  PracticeOptions build() => const PracticeOptions();

  void setOpen(bool open) => state = state.copyWith(open: open);
  void setCountIn(bool value) => state = state.copyWith(countIn: value);
  void setLoopSection(bool value) => state = state.copyWith(loopSection: value);
  void setLoopSectionId(String? sectionId) =>
      state = state.copyWith(loopSectionId: () => sectionId);
  void setMuteChords(bool value) => state = state.copyWith(muteChords: value);
  void setFollowedLane(SongLaneKind kind, int index, {String? trackId}) =>
      state = state.copyWith(
        followedLaneKind: kind,
        followedLaneIndex: index < 0 ? 0 : index,
        followedTrackId: () => trackId,
      );

  /// Follows [option] in the view that suits what it plays.
  void followTrack(PlayAlongFollowOption option) {
    if (state.followedTrackId == option.trackId) return;
    setFollowedLane(option.kind, option.index, trackId: option.trackId);
    setFollowedView(
      initialLaneView(
        ref.read(songwriterProvider),
        option.kind,
        option.trackId,
      ),
    );
  }

  void setFollowedView(PlayAlongView view) =>
      state = state.copyWith(followedView: view);
  void setTempoPercent(int percent) => state = state.copyWith(
    tempoPercent: percent.clamp(
      kPracticeTempoMinPercent,
      kPracticeTempoMaxPercent,
    ),
  );
}

final songwriterPracticeProvider =
    NotifierProvider<PracticeNotifier, PracticeOptions>(PracticeNotifier.new);

/// The tracks of the song play along can follow; the choice shows only when
/// there is more than one.
final playAlongFollowOptionsProvider = Provider<List<PlayAlongFollowOption>>((
  ref,
) {
  // The patterns say what a Notes track without a sound of its own plays on.
  ref.watch(songwriterProvider.select((p) => (p.sections, p.melodyPatterns)));
  return playAlongFollowOptions(
    ref.read(songwriterProvider),
    defaultInstrument: ref
        .read(songwriterProvider.notifier)
        .projectDefaultHarmonyInstrumentForSelectedProject,
    preference: ref.watch(settingsProvider.select((s) => s.guitarTone)),
  );
});

/// What play along follows in this song; null when it has nothing to follow.
final playAlongFollowedProvider = Provider<PlayAlongFollowed?>((ref) {
  final options = ref.watch(playAlongFollowOptionsProvider);
  final (kind, index, trackId) = ref.watch(
    songwriterPracticeProvider.select(
      (p) => (p.followedLaneKind, p.followedLaneIndex, p.followedTrackId),
    ),
  );
  return playAlongFollowed(options, kind: kind, index: index, trackId: trackId);
});
