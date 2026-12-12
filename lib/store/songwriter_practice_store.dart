/// Play-along and its practice options. Session-only: nothing here is saved
/// with the project, and the options act on Writer playback only while
/// play-along is open.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/songwriter.dart';
import '../schema/rules/songwriter_play_along_rules.dart';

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

  /// The kind of lane play along follows. When no section has a lane of
  /// this kind, the effective kind falls back (see
  /// `effectivePlayAlongKind`); this stored choice is never rewritten.
  final SongLaneKind followedLaneKind;

  /// Which lane of [followedLaneKind] play along follows, by its position
  /// among that kind's lanes in each section; 0 is the first one.
  final int followedLaneIndex;

  /// The view chosen for a Melody or Drum lane; ignored by the fixed
  /// Harmony and Guitar Strum views, and replaced by the kind's default
  /// when it does not apply to the followed kind.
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
  void setFollowedLane(SongLaneKind kind, int index) => state = state.copyWith(
    followedLaneKind: kind,
    followedLaneIndex: index < 0 ? 0 : index,
  );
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
