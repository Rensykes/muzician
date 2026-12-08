/// Play-along and its practice options. Session-only: nothing here is saved
/// with the project, and the options act on Writer playback only while
/// play-along is open.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../schema/rules/songwriter_play_along_rules.dart';

class PracticeOptions {
  const PracticeOptions({
    this.open = false,
    this.countIn = false,
    this.tempoPercent = kPracticeTempoMaxPercent,
    this.loopSection = false,
    this.muteChords = false,
    this.harmonyLaneIndex = 0,
  });

  /// Play-along is showing; the options below apply only then.
  final bool open;

  /// One bar of metronome before the music starts.
  final bool countIn;

  /// Practice tempo, in percent of the project tempo.
  final int tempoPercent;

  /// Repeat the section pass being played until stop.
  final bool loopSection;

  /// Silence the lanes that play chords, so the player supplies them.
  final bool muteChords;

  /// Which Harmony lane play along follows, by its position among each
  /// section's Harmony lanes; 0 is the primary one.
  final int harmonyLaneIndex;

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
    bool? muteChords,
    int? harmonyLaneIndex,
  }) => PracticeOptions(
    open: open ?? this.open,
    countIn: countIn ?? this.countIn,
    tempoPercent: tempoPercent ?? this.tempoPercent,
    loopSection: loopSection ?? this.loopSection,
    muteChords: muteChords ?? this.muteChords,
    harmonyLaneIndex: harmonyLaneIndex ?? this.harmonyLaneIndex,
  );
}

class PracticeNotifier extends Notifier<PracticeOptions> {
  @override
  PracticeOptions build() => const PracticeOptions();

  void setOpen(bool open) => state = state.copyWith(open: open);
  void setCountIn(bool value) => state = state.copyWith(countIn: value);
  void setLoopSection(bool value) => state = state.copyWith(loopSection: value);
  void setMuteChords(bool value) => state = state.copyWith(muteChords: value);
  void setHarmonyLaneIndex(int index) =>
      state = state.copyWith(harmonyLaneIndex: index < 0 ? 0 : index);
  void setTempoPercent(int percent) => state = state.copyWith(
    tempoPercent: percent.clamp(
      kPracticeTempoMinPercent,
      kPracticeTempoMaxPercent,
    ),
  );
}

final songwriterPracticeProvider =
    NotifierProvider<PracticeNotifier, PracticeOptions>(PracticeNotifier.new);
