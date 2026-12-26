/// Plays a rhythm on a chord track by itself, for the sheets that choose and
/// edit rhythms. It reads the song and never changes it.
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/songwriter.dart';
import '../schema/rules/piano_roll_playback_rules.dart' as timing;
import '../schema/rules/songwriter_playback_rules.dart';
import '../schema/rules/songwriter_rhythm_preview_rules.dart';
import 'playback_voice_prepare_sink.dart';
import 'save_system_store.dart';
import 'settings_store.dart';
import 'songwriter_playback_store.dart';
import 'songwriter_store.dart';

/// The rhythm being heard, by the name its caller gave it; null in silence.
class RhythmPreviewNotifier extends AutoDisposeNotifier<String?> {
  final _timers = <Timer>[];
  int _version = 0;

  @override
  String? build() {
    final stopNotes = ref.read(songwriterSequencedNoteStopSinkProvider);
    ref.onDispose(() {
      _version++;
      if (_clear()) stopNotes();
    });
    return null;
  }

  /// Plays [bars] bars of [pattern], or of the plain chord without one, on the
  /// chord track [harmonyLaneId] of [sectionId], in place of what was playing.
  /// [id] is what the state says meanwhile.
  Future<void> play({
    required String id,
    required String sectionId,
    required String? harmonyLaneId,
    required GuitarStrumPattern? pattern,
    required bool replacesHit,
    int bars = 1,
  }) async {
    stop();
    // The song would cover it.
    final transport = ref.read(songwriterPlaybackProvider);
    if (transport.status == SongwriterPlaybackStatus.playing ||
        transport.status == SongwriterPlaybackStatus.paused) {
      ref.read(songwriterPlaybackProvider.notifier).stopPlayback();
    }
    final version = ++_version;
    state = id;

    final project = ref.read(songwriterProvider);
    final saves = ref.read(saveSystemProvider);
    final measureTicks = project.config.measureTicks;
    final tickDuration = timing.tickDuration(project.config.tempo);
    final events = rhythmPreviewEvents(
      project,
      saves.saves,
      projectId: saves.selectedProjectId,
      folders: saves.folders,
      sectionId: sectionId,
      harmonyLaneId: harmonyLaneId,
      pattern: pattern,
      replacesHit: replacesHit,
      projectDefault: ref
          .read(songwriterProvider.notifier)
          .projectDefaultHarmonyInstrumentForSelectedProject,
      bars: bars,
    );
    final plan = playbackVoicePlan(
      events,
      tickDuration: tickDuration,
      measureTicks: measureTicks,
      startTick: 0,
      endTick: bars * measureTicks,
      metronome: false,
      defaultGuitarTone: ref.read(settingsProvider).guitarTone,
    );
    try {
      await ref.read(playbackVoicePrepareSinkProvider)(
        plan.voices,
        sequencedPlayers: plan.peakSequencedVoices,
      );
    } catch (_) {
      // Lazy synthesis at play time still covers every voice.
    }
    if (_version != version) return;

    final gate = songwriterChordGate(tickDuration, measureTicks);
    for (final event in events) {
      if (event.tick == 0) {
        _sound(event, tickDuration, gate);
      } else {
        _timers.add(
          Timer(
            tickDuration * event.tick,
            () => _sound(event, tickDuration, gate),
          ),
        );
      }
    }
    _timers.add(
      Timer(tickDuration * (bars * measureTicks), () {
        _timers.clear();
        state = null;
      }),
    );
  }

  /// Silence, if this was playing.
  void stop() {
    _version++;
    if (_clear()) ref.read(songwriterSequencedNoteStopSinkProvider)();
    if (state != null) state = null;
  }

  /// Whether there was something to stop.
  bool _clear() {
    if (_timers.isEmpty) return false;
    for (final timer in _timers) {
      timer.cancel();
    }
    _timers.clear();
    return true;
  }

  void _sound(
    SongwriterPlaybackEvent event,
    Duration tickDuration,
    Duration gate,
  ) {
    for (final group in event.noteGroups) {
      if (group.isGuitar) {
        ref.read(songwriterGuitarNoteSinkProvider)(
          group.midiNotes,
          group.volume,
          group.pan,
          duration: gate,
          guitarTone: group.guitarTone,
        );
      } else {
        ref.read(songwriterNoteSinkProvider)(
          group.midiNotes,
          group.volume,
          group.pan,
          duration: gate,
        );
      }
    }
    for (final group in event.strokeGroups) {
      if (group.isGuitar) {
        ref.read(songwriterGuitarStrokeSinkProvider)(
          strings: strokeStrings(group, tickDuration),
          volume: group.volume,
          pan: group.pan,
          guitarTone: group.guitarTone,
        );
      } else {
        ref.read(songwriterNoteSinkProvider)(
          [for (final note in group.notes) note.midiNote],
          group.volume,
          group.pan,
          duration: strokeDuration(group, tickDuration),
        );
      }
    }
  }
}

final rhythmPreviewProvider =
    AutoDisposeNotifierProvider<RhythmPreviewNotifier, String?>(
      RhythmPreviewNotifier.new,
    );
