/// Songwriter transport: a tick clock that drives a playhead, a metronome,
/// and the project's audible events — harmony chord stabs, save-block
/// voicings, and drum lane patterns (see [flattenPlaybackEvents]).
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/guitar_sound.dart';
import '../models/arrangement_content.dart' show AudioAsset;
import '../schema/rules/piano_roll_playback_rules.dart' as pr_rules;
import '../schema/rules/songwriter_audio_rules.dart';
import '../schema/rules/songwriter_play_along_rules.dart';
import '../schema/rules/songwriter_playback_rules.dart';
import '../schema/rules/songwriter_rules.dart';
import '../utils/guitar_synth.dart' show GuitarStrokeString;
import '../utils/note_player.dart';
import '../utils/playback_profiling.dart';
import '../utils/tick_pacer.dart';
import 'drum_pattern_playback_store.dart';
import 'playback_voice_prepare_sink.dart';
import 'save_system_store.dart';
import 'settings_store.dart';
import 'songwriter_audio_audition_store.dart';
import 'songwriter_audio_sink.dart';
import 'songwriter_practice_store.dart';
import 'songwriter_rhythm_preview_store.dart';
import 'songwriter_store.dart';

typedef SongwriterMetronomeSink = Future<void> Function({required bool accent});

/// In-memory diagnostic snapshot shared with the isolated profiling harness.
/// Release builds leave this unset and execute no profiling instrumentation.
final songwriterPlaybackProfileRunProvider =
    StateProvider<PlaybackProfileRunStats?>((ref) => null);

final songwriterMetronomeSinkProvider = Provider<SongwriterMetronomeSink>((
  ref,
) {
  return ({required bool accent}) async {
    NotePlayer.instance.playClick(accent: accent);
  };
});

/// Sink that sounds one chord / voicing stab at a lane mix bucket's [volume]
/// (0.0–1.0 lane gain, applied on top of the sink's own base level) and
/// [pan]. Mirrors [DrumPatternPlaybackSink]'s shape. Override in tests.
typedef SongwriterNoteSink = void Function(
  List<int> midiNotes,
  double volume,
  double pan, {
  Duration? duration,
});

final songwriterNoteSinkProvider = Provider<SongwriterNoteSink>((ref) {
  return (midiNotes, volume, pan, {duration}) {
    NotePlayer.instance.playSequencedChord(
      midiNotes,
      duration: duration ?? const Duration(milliseconds: 700),
      volume: 0.6 * volume,
      pan: pan,
    );
  };
});

/// The guitar's [SongwriterNoteSink]. [guitarTone] is the track's own sound;
/// null follows the shared guitar preference.
typedef SongwriterGuitarNoteSink = void Function(
  List<int> midiNotes,
  double volume,
  double pan, {
  Duration? duration,
  GuitarTone? guitarTone,
});

final songwriterGuitarNoteSinkProvider = Provider<SongwriterGuitarNoteSink>((
  ref,
) {
  return (midiNotes, volume, pan, {duration, guitarTone}) {
    NotePlayer.instance.playSequencedChord(
      midiNotes,
      duration: duration ?? const Duration(milliseconds: 700),
      volume: 0.6 * volume,
      pan: pan,
      guitarTone: guitarTone ?? ref.read(settingsProvider).guitarTone,
    );
  };
});

typedef SongwriterSequencedNoteSink = void Function({
  required int midiNote,
  required Duration duration,
  required Duration onsetDelay,
  required double volume,
  required double pan,
});

typedef SongwriterSequencedNoteStopSink = void Function();

typedef SongwriterGuitarSequencedNoteSink = void Function({
  required int midiNote,
  required Duration duration,
  required Duration onsetDelay,
  required double volume,
  required double pan,
  GuitarTone? guitarTone,
});

final songwriterSequencedNoteSinkProvider =
    Provider<SongwriterSequencedNoteSink>((ref) {
      return ({
        required int midiNote,
        required Duration duration,
        required Duration onsetDelay,
        required double volume,
        required double pan,
      }) {
        NotePlayer.instance.playSequencedNote(
          midiNote,
          duration: duration,
          onsetDelay: onsetDelay,
          volume: 0.6 * volume,
          pan: pan,
        );
      };
    });

final songwriterGuitarSequencedNoteSinkProvider =
    Provider<SongwriterGuitarSequencedNoteSink>((ref) {
      return ({
        required int midiNote,
        required Duration duration,
        required Duration onsetDelay,
        required double volume,
        required double pan,
        GuitarTone? guitarTone,
      }) {
        NotePlayer.instance.playSequencedNote(
          midiNote,
          duration: duration,
          onsetDelay: onsetDelay,
          volume: 0.6 * volume,
          pan: pan,
          guitarTone: guitarTone ?? ref.read(settingsProvider).guitarTone,
        );
      };
    });

final songwriterSequencedNoteStopSinkProvider =
    Provider<SongwriterSequencedNoteStopSink>(
      (ref) => NotePlayer.instance.stopSequencedNotes,
    );

/// Sink that sounds one whole guitar strum stroke as a single voice. [strings]
/// carry each string's onset and duration; [guitarTone] null follows the
/// shared guitar preference. Override in tests.
typedef SongwriterGuitarStrokeSink = void Function({
  required List<GuitarStrokeString> strings,
  required double volume,
  required double pan,
  GuitarTone? guitarTone,
});

final songwriterGuitarStrokeSinkProvider = Provider<SongwriterGuitarStrokeSink>(
  (ref) {
    return ({
      required List<GuitarStrokeString> strings,
      required double volume,
      required double pan,
      GuitarTone? guitarTone,
    }) {
      NotePlayer.instance.playSequencedStroke(
        strings,
        volume: 0.6 * volume,
        pan: pan,
        guitarTone: guitarTone ?? ref.read(settingsProvider).guitarTone,
      );
    };
  },
);

// ─── Transport State ─────────────────────────────────────────────────────────

enum SongwriterPlaybackStatus { idle, playing, paused, completed }

class SongwriterPlaybackState {
  const SongwriterPlaybackState({
    this.status = SongwriterPlaybackStatus.idle,
    this.currentTick,
    this.totalTicks = 0,
    this.measureTicks = 4,
    this.countInBeatsLeft,
  });
  final SongwriterPlaybackStatus status;
  final int? currentTick;
  final int totalTicks;
  final int measureTicks;

  /// Beats left in a play-along count-in, counting down to 1; null when no
  /// count-in is running.
  final int? countInBeatsLeft;

  int? get currentBar =>
      currentTick == null ? null : currentTick! ~/ measureTicks;

  SongwriterPlaybackState copyWith({
    SongwriterPlaybackStatus? status,
    int? Function()? currentTick,
    int? totalTicks,
    int? measureTicks,
    int? Function()? countInBeatsLeft,
  }) => SongwriterPlaybackState(
    status: status ?? this.status,
    currentTick: currentTick != null ? currentTick() : this.currentTick,
    totalTicks: totalTicks ?? this.totalTicks,
    measureTicks: measureTicks ?? this.measureTicks,
    countInBeatsLeft: countInBeatsLeft != null
        ? countInBeatsLeft()
        : this.countInBeatsLeft,
  );
}

// ─── Transport Notifier ──────────────────────────────────────────────────────

class SongwriterPlaybackNotifier extends Notifier<SongwriterPlaybackState> {
  int _version = 0;
  int _profileRunId = 0;

  /// Completed by [resumePlayback]/[stopPlayback] to release a loop parked
  /// in [pausePlayback]; the pacer of the live run, shifted on pause/resume.
  Completer<void>? _pauseGate;
  TickPacer? _activePacer;

  @override
  SongwriterPlaybackState build() {
    final stopNotes = ref.read(songwriterSequencedNoteStopSinkProvider);
    final clips = ref.read(songwriterAudioClipSinkProvider);
    ref.onDispose(() {
      _version++;
      stopNotes();
      unawaited(clips.stopAll());
    });
    return const SongwriterPlaybackState();
  }

  // Extra players absorb voices that outlive their release while stopping.
  static const _sequencedPlayerHeadroom = 2;

  static int _stringNoteCount(SongwriterPlaybackEvent event) =>
      event.strokeGroups.fold<int>(0, (sum, group) => sum + group.notes.length);

  Future<void> _prepareVoices(
    PlaybackVoicePrepareSink sink,
    SongwriterVoicePlan plan,
    PlaybackProfileTask? runTrace,
    int runId,
  ) async {
    if (plan.voices.isEmpty) return;
    final watch = Stopwatch()..start();
    try {
      await sink(
        plan.voices,
        sequencedPlayers: plan.peakSequencedVoices == 0
            ? 0
            : plan.peakSequencedVoices + _sequencedPlayerHeadroom,
      );
      runTrace?.instant(
        'writer.playback.prepare_voices_complete',
        arguments: {
          'run_id': runId,
          'voice_count': plan.voices.length,
          'peak_sequenced_voices': plan.peakSequencedVoices,
          'duration_us': watch.elapsedMicroseconds,
        },
      );
    } catch (error) {
      // Lazy synthesis at play time still covers every voice.
      runTrace?.instant(
        'writer.playback.prepare_voices_failed',
        arguments: {
          'run_id': runId,
          'error_type': error.runtimeType.toString(),
        },
      );
    }
  }

  Future<void> startPlayback({
    int startTick = 0,
    Duration? tickDurationOverride,
    int? scoreTickLimit,
  }) async {
    if (state.status == SongwriterPlaybackStatus.playing) return;
    // Play while paused resumes the same run from the current tick.
    if (state.status == SongwriterPlaybackStatus.paused) {
      resumePlayback();
      return;
    }
    final runId = playbackProfilingEnabled ? ++_profileRunId : 0;
    final runTrace = playbackProfilingEnabled
        ? PlaybackProfileTask.begin(
            'writer.playback.run',
            arguments: {
              'run_id': runId,
              'build_mode': kProfileMode ? 'profile' : 'debug',
              'requested_start_tick': startTick,
              'tick_duration_override_us': tickDurationOverride?.inMicroseconds,
              'score_tick_limit': scoreTickLimit,
            },
          )
        : null;
    int? ownedVersion;
    try {
      ref.read(songwriterAudioAuditionProvider.notifier).stop();
      if (ref.exists(rhythmPreviewProvider)) {
        ref.read(rhythmPreviewProvider.notifier).stop();
      }

      final project = ref.read(songwriterProvider);
      final settings = ref.read(settingsProvider);
      // Play-along practice options act only while play-along is open.
      final practice = ref.read(songwriterPracticeProvider);
      final slowed = practice.activeTempoPercent < kPracticeTempoMaxPercent;
      final metronomeSink = ref.read(songwriterMetronomeSinkProvider);
      final noteSink = ref.read(songwriterNoteSinkProvider);
      final guitarNoteSink = ref.read(songwriterGuitarNoteSinkProvider);
      final guitarSequencedNoteSink = ref.read(
        songwriterGuitarSequencedNoteSinkProvider,
      );
      final sequencedNoteSink = ref.read(songwriterSequencedNoteSinkProvider);
      final strokeSink = ref.read(songwriterGuitarStrokeSinkProvider);
      final sequencedNoteStopSink = ref.read(
        songwriterSequencedNoteStopSinkProvider,
      );
      sequencedNoteStopSink();
      final drumSink = ref.read(drumPatternPlaybackSinkProvider);
      final saveState = ref.read(saveSystemProvider);
      final flattenWatch = playbackProfilingEnabled
          ? (Stopwatch()..start())
          : null;
      // Chord mute is applied live at dispatch (see the tick loop), so events
      // are always flattened from the project as written; muting/unmuting
      // mid-run then skips/resumes chord stabs and strums from that tick on.
      final events = flattenPlaybackEvents(
        project,
        saveState.saves,
        projectId: saveState.selectedProjectId,
        folders: saveState.folders,
        projectDefaultHarmonyInstrument: ref
            .read(songwriterProvider.notifier)
            .projectDefaultHarmonyInstrumentForSelectedProject,
      );
      final flattenDurationUs = flattenWatch?.elapsedMicroseconds;
      if (flattenWatch != null) {
        final noteCount = events.fold<int>(
          0,
          (count, event) =>
              count +
              event.noteGroups.fold<int>(
                0,
                (sum, group) => sum + group.midiNotes.length,
              ) +
              event.sequencedNoteGroups.fold<int>(
                0,
                (sum, group) => sum + group.notes.length,
              ) +
              _stringNoteCount(event),
        );
        final strokeCount = events.fold<int>(
          0,
          (count, event) => count + event.strokeGroups.length,
        );
        final drumCount = events.fold<int>(
          0,
          (count, event) =>
              count +
              event.drumGroups.fold<int>(
                0,
                (sum, group) => sum + group.drumLanes.length,
              ),
        );
        runTrace?.instant(
          'writer.playback.flatten_complete',
          arguments: {
            'duration_us': flattenDurationUs,
            'event_count': events.length,
            'note_count': noteCount,
            'stroke_count': strokeCount,
            'drum_count': drumCount,
          },
        );
      }

      final cfg = project.config;
      final beatTicks = cfg.ticksPerBeat;
      final measureTicks = cfg.measureTicks;
      final totalBars = flattenedBarCount(project.sections);
      final arrangementEndTick = totalBars * measureTicks;
      final endTick = playbackProfilingEnabled && scoreTickLimit != null
          ? scoreTickLimit < 0
                ? 0
                : scoreTickLimit > arrangementEndTick
                ? arrangementEndTick
                : scoreTickLimit
          : arrangementEndTick;
      final profileStartTick = startTick < 0
          ? 0
          : (startTick > endTick ? endTick : startTick);
      final metronomeOn = settings.metronomeEnabled;
      final tickDuration =
          tickDurationOverride ??
          (slowed
              ? practiceTickDuration(cfg.tempo, practice.activeTempoPercent)
              : pr_rules.tickDuration(cfg.tempo));
      final countInTicks = practice.countInActive ? measureTicks : 0;

      final profileWindowEvents = playbackProfilingEnabled
          ? events
                .where(
                  (event) =>
                      event.tick >= profileStartTick && event.tick < endTick,
                )
                .toList(growable: false)
          : const <SongwriterPlaybackEvent>[];
      final profileRun = playbackProfilingEnabled
          ? PlaybackProfileRunStats(
              runId: runId,
              expectedStrokeCount: profileWindowEvents.fold<int>(
                0,
                (count, event) => count + event.strokeGroups.length,
              ),
              expectedStringNoteCount: profileWindowEvents.fold<int>(
                0,
                (count, event) => count + _stringNoteCount(event),
              ),
              expectedVoiceCount: profileWindowEvents.fold<int>(
                0,
                (count, event) =>
                    count +
                    event.noteGroups.length +
                    event.strokeGroups.length +
                    event.sequencedNoteGroups.fold<int>(
                      0,
                      (sum, group) => sum + group.notes.length,
                    ),
              ),
            )
          : null;
      if (profileRun != null) {
        ref.read(songwriterPlaybackProfileRunProvider.notifier).state =
            profileRun;
      }

      if (endTick <= 0) {
        state = state.copyWith(status: SongwriterPlaybackStatus.completed);
        runTrace?.finish(arguments: {'result': 'empty_project'});
        return;
      }

      final version = ++_version;
      ownedVersion = version;
      // Claim the run before preparation yields so repeated Play cannot create
      // concurrent transports, and Stop remains available while preparing.
      state = SongwriterPlaybackState(
        status: SongwriterPlaybackStatus.playing,
        currentTick: profileStartTick,
        totalTicks: endTick,
        measureTicks: measureTicks,
      );

      final audioSink = ref.read(songwriterAudioClipSinkProvider);
      // Synthesis and player construction run now, off the clock's hot path;
      // they overlap the clip prepare below and never fail the run.
      final voicePlan = playbackVoicePlan(
        events,
        tickDuration: tickDuration,
        measureTicks: measureTicks,
        startTick: profileStartTick,
        endTick: endTick,
        metronome: metronomeOn || countInTicks > 0,
        defaultGuitarTone: settings.guitarTone,
      );
      final voicePrepare = _prepareVoices(
        ref.read(playbackVoicePrepareSinkProvider),
        voicePlan,
        runTrace,
        runId,
      );
      // Already sorted by startMs by the rule.
      final clipScheduleWatch = playbackProfilingEnabled
          ? (Stopwatch()..start())
          : null;
      // Recorded audio cannot follow a practice tempo, so it stays silent.
      final scheduled = [
        for (final clip in songwriterSchedulableAudioClips(project))
          if (!slowed) clip,
      ];
      final clipScheduleDurationUs = clipScheduleWatch?.elapsedMicroseconds;
      if (clipScheduleDurationUs != null) {
        runTrace?.instant(
          'writer.playback.schedule_clips_complete',
          arguments: {
            'duration_us': clipScheduleDurationUs,
            'clip_count': scheduled.length,
          },
        );
      }
      final pendingAudioStops = <(AudioAsset, int)>[];
      final clipPrepareTrace = playbackProfilingEnabled
          ? PlaybackProfileTask.begin(
              'writer.playback.prepare_clips',
              arguments: {
                'run_id': runId,
                'clip_count': scheduled.length,
                'asset_count': scheduled
                    .map((clip) => clip.asset.id)
                    .toSet()
                    .length,
              },
            )
          : null;
      try {
        await audioSink.prepare(scheduled.map((c) => c.asset));
        clipPrepareTrace?.finish(
          arguments: {'outcome': 'prepare_future_completed'},
        );
        await voicePrepare;
      } catch (error, stackTrace) {
        clipPrepareTrace?.finishError(error, stage: 'prepare');
        Error.throwWithStackTrace(error, stackTrace);
      }
      // A Stop issued during the (awaited) prepare must abort before we flip the
      // transport to "playing" — otherwise the loop exits immediately on the
      // version check and the UI stays stuck showing "playing".
      if (_version != version) {
        runTrace?.finish(arguments: {'result': 'stopped_during_clip_prepare'});
        return;
      }
      var nextClip = 0;
      Stopwatch? dispatchClock;
      List<int>? eventDispatchLatenessUs;
      void fireAudio(int tick, int elapsedTicks) {
        final nowMs = songwriterAudioTickToMs(tick, cfg);
        while (nextClip < scheduled.length &&
            scheduled[nextClip].startMs <= nowMs) {
          final clip = scheduled[nextClip++];
          // A mid-song start (startTick > 0) can skip past clips that both start
          // and end before it; don't briefly start-then-stop such a clip (the
          // fire-and-forget start/stop race can blip audio).
          if (clip.endMs <= nowMs) continue;
          final deadlineUs = dispatchClock == null
              ? null
              : elapsedTicks * tickDuration.inMicroseconds;
          final clipDispatchUs = dispatchClock?.elapsedMicroseconds;
          final clipDispatchLateUs =
              deadlineUs == null || clipDispatchUs == null
              ? null
              : (clipDispatchUs - deadlineUs).clamp(0, 1 << 62);
          if (clipDispatchLateUs != null) {
            runTrace?.instant(
              'writer.playback.clip_dispatch',
              arguments: {
                'run_id': runId,
                'tick': tick,
                'deadline_us': deadlineUs,
                'dispatch_lateness_us': clipDispatchLateUs,
                'offset_ms': clip
                    .offsetIntoAsset(nowMs)
                    .clamp(0, clip.asset.durationMs),
              },
            );
          }
          unawaited(
            audioSink.startClip(
              asset: clip.asset,
              offsetMs: clip
                  .offsetIntoAsset(nowMs)
                  .clamp(0, clip.asset.durationMs),
              volume: clip.volume,
              balance: clip.pan,
              loop: clip.loop,
            ),
          );
          pendingAudioStops.add((clip.asset, clip.endMs));
        }
        pendingAudioStops.removeWhere((p) {
          if (p.$2 <= nowMs) {
            unawaited(audioSink.stopClip(asset: p.$1));
            return true;
          }
          return false;
        });
      }

      final start = profileStartTick;
      if (start >= endTick) {
        state = state.copyWith(status: SongwriterPlaybackStatus.completed);
        runTrace?.finish(arguments: {'result': 'start_at_end'});
        return;
      }

      state = SongwriterPlaybackState(
        status: SongwriterPlaybackStatus.playing,
        currentTick: start,
        totalTicks: endTick,
        measureTicks: measureTicks,
      );

      // [TickPacer] anchors each tick to the wall clock so the body's work
      // (state mutation → rebuilds, sinks, the active-position provider) cannot
      // accumulate into drift. Pace off a 0-based [elapsedTicks] counter, not the
      // absolute tick — otherwise a mid-song start would wait tickDuration*start
      // before the first tick.
      final pacer = TickPacer(tickDuration);
      _activePacer = pacer;
      // Parks the loop while paused (status paused, gate held by
      // pausePlayback); false when the run was stopped meanwhile.
      Future<bool> awaitIfPaused() async {
        while (state.status == SongwriterPlaybackStatus.paused &&
            _version == version) {
          final gate = _pauseGate;
          if (gate == null) break;
          await gate.future;
        }
        return _version == version;
      }

      // Play-along practice tempo is read live: changing it mid-run re-prices
      // the pacer (and the voice durations dispatched below) from the next
      // tick, without restarting playback. An explicit test/profile override
      // always wins over the practice tempo.
      var liveTickDuration = tickDuration;
      void refreshLiveTickDuration() {
        if (tickDurationOverride != null) return;
        final percent = ref.read(songwriterPracticeProvider).activeTempoPercent;
        final next = percent >= kPracticeTempoMaxPercent
            ? pr_rules.tickDuration(cfg.tempo)
            : practiceTickDuration(cfg.tempo, percent);
        if (next != liveTickDuration) {
          liveTickDuration = next;
          pacer.setTickDuration(next);
        }
      }

      dispatchClock = playbackProfilingEnabled ? (Stopwatch()..start()) : null;
      final dispatchLatenessUs = playbackProfilingEnabled ? <int>[] : null;
      final dispatchErrorUs = playbackProfilingEnabled ? <int>[] : null;
      eventDispatchLatenessUs = playbackProfilingEnabled ? <int>[] : null;
      final eventDispatchErrorUs = playbackProfilingEnabled ? <int>[] : null;
      runTrace?.instant(
        'writer.playback.clock_started',
        arguments: {
          'run_id': runId,
          'tempo_bpm': cfg.tempo,
          'start_tick': start,
          'end_tick': endTick,
          'tick_duration_us': tickDuration.inMicroseconds,
          'event_count': events.length,
          'clip_count': scheduled.length,
        },
      );
      var eventIndex = 0;
      // Skip events before the start tick so a mid-song start doesn't replay them.
      while (eventIndex < events.length && events[eventIndex].tick < start) {
        eventIndex++;
      }
      var elapsedTicks = 0;
      // Play-along count-in: one bar of clicks on the same clock, before the
      // first tick of music.
      for (var pre = 0; pre < countInTicks; pre++) {
        refreshLiveTickDuration();
        if (pre > 0) await pacer.awaitBoundary(elapsedTicks);
        if (_version != version) {
          runTrace?.finish(arguments: {'result': 'stopped_during_count_in'});
          return;
        }
        if (!await awaitIfPaused()) {
          runTrace?.finish(arguments: {'result': 'stopped_during_count_in'});
          return;
        }
        if (pre % beatTicks == 0) {
          state = state.copyWith(
            countInBeatsLeft: () => (countInTicks - pre) ~/ beatTicks,
          );
          unawaited(metronomeSink(accent: pre == 0));
        }
        elapsedTicks++;
      }
      int? lastDispatchedTick;
      int? lastTickDeadlineUs;
      int? lastTickObservedUs;
      for (var tick = start; tick < endTick; tick++) {
        if (_version != version) {
          runTrace?.finish(
            arguments: {'result': 'stopped', 'dispatch_count': elapsedTicks},
          );
          return;
        }
        refreshLiveTickDuration();
        if (elapsedTicks > 0) await pacer.awaitBoundary(elapsedTicks);
        if (_version != version) {
          runTrace?.finish(
            arguments: {'result': 'stopped', 'dispatch_count': elapsedTicks},
          );
          return;
        }
        if (!await awaitIfPaused()) {
          runTrace?.finish(
            arguments: {'result': 'stopped', 'dispatch_count': elapsedTicks},
          );
          return;
        }
        final scheduledDeadlineUs =
            elapsedTicks * liveTickDuration.inMicroseconds;
        final dispatchUs = dispatchClock?.elapsedMicroseconds;
        final rawDispatchLateUs = dispatchUs == null
            ? null
            : dispatchUs - scheduledDeadlineUs;
        lastDispatchedTick = tick;
        lastTickDeadlineUs = scheduledDeadlineUs;
        lastTickObservedUs = dispatchUs;
        final dispatchLateUs = rawDispatchLateUs == null
            ? null
            : (rawDispatchLateUs < 0 ? 0 : rawDispatchLateUs);
        if (dispatchLateUs != null) {
          dispatchLatenessUs!.add(dispatchLateUs);
          dispatchErrorUs!.add(rawDispatchLateUs!);
          profileRun?.recordTickDispatchError(rawDispatchLateUs);
        }
        state = state.copyWith(
          currentTick: () => tick,
          countInBeatsLeft: state.countInBeatsLeft == null ? null : () => null,
        );
        if (metronomeOn && tick % beatTicks == 0) {
          unawaited(metronomeSink(accent: tick % measureTicks == 0));
        }
        while (eventIndex < events.length && events[eventIndex].tick == tick) {
          final event = events[eventIndex];
          final eventId = eventIndex;
          eventIndex++;
          final eventDispatchUs = dispatchClock?.elapsedMicroseconds;
          final eventErrorUs = eventDispatchUs == null
              ? null
              : eventDispatchUs - scheduledDeadlineUs;
          final eventLateUs = eventErrorUs == null || eventErrorUs < 0
              ? (eventErrorUs == null ? null : 0)
              : eventErrorUs;
          if (eventErrorUs != null) {
            eventDispatchErrorUs!.add(eventErrorUs);
            eventDispatchLatenessUs!.add(eventLateUs!);
            profileRun?.recordEventDispatchError(eventErrorUs);
            runTrace?.instant(
              'writer.playback.event_dispatch',
              arguments: {
                'run_id': runId,
                'event_id': eventId,
                'tick': tick,
                'deadline_us': scheduledDeadlineUs,
                'dispatch_error_us': eventErrorUs,
                'dispatch_lateness_us': eventLateUs,
                'requested_voice_count':
                    event.noteGroups.length +
                    event.strokeGroups.length +
                    event.sequencedNoteGroups.fold<int>(
                      0,
                      (sum, group) => sum + group.notes.length,
                    ),
                'plain_note_count': event.noteGroups.fold<int>(
                  0,
                  (sum, group) => sum + group.midiNotes.length,
                ),
                'sequenced_note_count': event.sequencedNoteGroups.fold<int>(
                  0,
                  (sum, group) => sum + group.notes.length,
                ),
                'stroke_count': event.strokeGroups.length,
                'string_note_count': _stringNoteCount(event),
                'drum_count': event.drumGroups.fold<int>(
                  0,
                  (sum, group) => sum + group.drumLanes.length,
                ),
              },
            );
          }
          final eventProfile = profileRun == null || dispatchClock == null
              ? null
              : PlaybackProfileEventContext(
                  run: profileRun,
                  eventId: eventId,
                  scoreTick: tick,
                  deadlineUs: scheduledDeadlineUs,
                  clock: dispatchClock,
                );
          // Chord mute is read live per tick: Harmony/Save stabs and the
          // strokes of their rhythms, on guitar and piano, are skipped while
          // it is on and resume when turned off; sequenced melody notes, drums
          // and clips below are unaffected.
          final muteChordsNow = ref
              .read(songwriterPracticeProvider)
              .muteChordsActive;
          if (!muteChordsNow) {
            for (final group in event.noteGroups) {
              final gate = songwriterChordGate(liveTickDuration, measureTicks);
              void invokeHit() => group.isGuitar
                  ? guitarNoteSink(
                      group.midiNotes,
                      group.volume,
                      group.pan,
                      duration: gate,
                      guitarTone: group.guitarTone,
                    )
                  : noteSink(
                      group.midiNotes,
                      group.volume,
                      group.pan,
                      duration: gate,
                    );
              if (eventProfile == null) {
                invokeHit();
              } else {
                withPlaybackProfileEvent(eventProfile, invokeHit);
              }
            }
          }
          for (final group in event.sequencedNoteGroups) {
            for (final note in group.notes) {
              final onsetOffset = Duration(milliseconds: note.onsetOffsetMs);
              void invokeSink() {
                final duration = pr_rules.effectiveSequencedNoteDuration(
                  liveTickDuration,
                  note,
                );
                if (group.isGuitar) {
                  guitarSequencedNoteSink(
                    midiNote: note.midiNote,
                    duration: duration,
                    onsetDelay: onsetOffset,
                    volume: group.volume,
                    pan: group.pan,
                    guitarTone: group.guitarTone,
                  );
                } else {
                  sequencedNoteSink(
                    midiNote: note.midiNote,
                    duration: duration,
                    onsetDelay: onsetOffset,
                    volume: group.volume,
                    pan: group.pan,
                  );
                }
              }

              if (eventProfile == null) {
                invokeSink();
              } else {
                withPlaybackProfileVoice(
                  eventProfile.nextVoice(
                    onsetOffsetUs: onsetOffset.inMicroseconds,
                  ),
                  invokeSink,
                );
              }
            }
          }
          if (!muteChordsNow) {
            for (final group in event.strokeGroups) {
              void invokeStroke() => group.isGuitar
                  ? strokeSink(
                      strings: strokeStrings(group, liveTickDuration),
                      volume: group.volume,
                      pan: group.pan,
                      guitarTone: group.guitarTone,
                    )
                  : noteSink(
                      [for (final note in group.notes) note.midiNote],
                      group.volume,
                      group.pan,
                      duration: strokeDuration(group, liveTickDuration),
                    );
              if (eventProfile == null) {
                invokeStroke();
              } else {
                withPlaybackProfileVoice(
                  eventProfile.nextVoice(),
                  invokeStroke,
                );
              }
            }
          }
          for (final group in event.drumGroups) {
            unawaited(drumSink(group.drumLanes, 0.8 * group.volume, group.pan));
          }
        }
        fireAudio(tick, elapsedTicks);
        elapsedTicks++;
        // Play-along loop zone: read live each tick, so toggling the loop
        // or changing its zone mid-run applies from the next zone boundary.
        // The zone is a pure transport range (resolvePracticeLoopZone), so
        // every lane sounding in it repeats together, whatever the source.
        final practiceNow = ref.read(songwriterPracticeProvider);
        if (practiceNow.loopActive) {
          final zone = resolvePracticeLoopZone(
            project.sections,
            sectionId: practiceNow.loopSectionId,
            atTick: tick,
            measureTicks: measureTicks,
          );
          if (tick + 1 == zone.endTick && zone.endTick > zone.startTick) {
            tick = zone.startTick - 1;
            eventIndex = events.indexWhere(
              (event) => event.tick >= zone.startTick,
            );
            if (eventIndex < 0) eventIndex = events.length;
            for (final p in pendingAudioStops) {
              unawaited(audioSink.stopClip(asset: p.$1));
            }
            pendingAudioStops.clear();
            nextClip = 0;
          }
        }
      }
      if (_version != version) {
        runTrace?.finish(
          arguments: {'result': 'stopped', 'dispatch_count': elapsedTicks},
        );
        return;
      }
      // The last tick starts a tick-length interval; finish at its end, not
      // one tick early, and release every generated voice at the score edge.
      await pacer.awaitBoundary(elapsedTicks);
      if (_version != version) return;
      sequencedNoteStopSink();
      for (final p in pendingAudioStops) {
        unawaited(audioSink.stopClip(asset: p.$1));
      }
      state = state.copyWith(
        status: SongwriterPlaybackStatus.completed,
        currentTick: () => endTick,
      );
      final scoreBoundaryDeadlineUs =
          (elapsedTicks * tickDuration.inMicroseconds);
      final scoreBoundaryObservedUs = dispatchClock?.elapsedMicroseconds;
      final scoreBoundarySample = playbackScoreBoundarySample(
        runId: runId,
        lastDispatchedTick: lastDispatchedTick,
        lastTickDeadlineUs: lastTickDeadlineUs,
        lastTickObservedUs: lastTickObservedUs,
        scoreBoundaryDeadlineUs: scoreBoundaryDeadlineUs,
        scoreBoundaryObservedUs: scoreBoundaryObservedUs,
      );
      if (profileRun != null) {
        profileRun.scoreBoundarySample = scoreBoundarySample;
      }
      runTrace?.instant(
        'writer.playback.score_boundary_sample',
        arguments: scoreBoundarySample,
      );
      if (dispatchLatenessUs != null) {
        final tickLatenessP95 = playbackProfilePercentile(
          dispatchLatenessUs,
          0.95,
        );
        final tickErrorP95 = playbackProfilePercentile(dispatchErrorUs!, 0.95);
        final eventLateness = [...?eventDispatchLatenessUs];
        final eventError = [...?eventDispatchErrorUs];
        final eventLatenessP95 = playbackProfilePercentile(eventLateness, 0.95);
        final eventErrorP95 = playbackProfilePercentile(eventError, 0.95);
        final worstTickAbsoluteError = dispatchErrorUs
            .map((value) => value.abs())
            .fold<int>(0, (worst, value) => value > worst ? value : worst);
        final worstEventAbsoluteError = eventError
            .map((value) => value.abs())
            .fold<int>(0, (worst, value) => value > worst ? value : worst);
        runTrace?.finish(
          arguments: {
            'result': 'completed',
            'tick_dispatch_count': dispatchLatenessUs.length,
            'tick_dispatch_error_p95_us': tickErrorP95,
            'tick_dispatch_lateness_p95_us': tickLatenessP95,
            'tick_dispatch_error_worst_abs_us': worstTickAbsoluteError,
            'tick_dispatch_lateness_worst_us': dispatchLatenessUs.fold<int>(
              0,
              (worst, value) => value > worst ? value : worst,
            ),
            'event_dispatch_count': eventLateness.length,
            if (eventError.isNotEmpty) ...{
              'event_dispatch_error_p95_us': eventErrorP95,
              'event_dispatch_lateness_p95_us': eventLatenessP95,
              'event_dispatch_error_worst_abs_us': worstEventAbsoluteError,
              'event_dispatch_lateness_worst_us': eventLateness.fold<int>(
                0,
                (worst, value) => value > worst ? value : worst,
              ),
            },
            'score_boundary_deadline_us': scoreBoundaryDeadlineUs,
            'score_boundary_observed_us': ?scoreBoundaryObservedUs,
            'last_tick_dispatch_error_us':
                ?scoreBoundarySample['last_tick_dispatch_error_us'],
            'completion_vs_score_boundary_error_us':
                ?scoreBoundarySample['completion_vs_score_boundary_error_us'],
            'voice_outcomes': ?profileRun?.toJson(),
          },
        );
      } else {
        runTrace?.finish(arguments: {'result': 'completed'});
      }
    } catch (error, stackTrace) {
      if (ownedVersion != null && ownedVersion == _version) stopPlayback();
      runTrace?.finishError(error, stage: 'transport');
      Error.throwWithStackTrace(error, stackTrace);
    }
  }

  /// Freezes the transport clock at the current tick (the run stays alive;
  /// sounding voices ring out). No-op unless playing.
  void pausePlayback() {
    if (state.status != SongwriterPlaybackStatus.playing) return;
    _pauseGate = Completer<void>();
    _activePacer?.beginPause();
    state = state.copyWith(status: SongwriterPlaybackStatus.paused);
  }

  /// Resumes a paused run from the frozen tick, without count-in again.
  void resumePlayback() {
    if (state.status != SongwriterPlaybackStatus.paused) return;
    _activePacer?.endPause();
    state = state.copyWith(status: SongwriterPlaybackStatus.playing);
    final gate = _pauseGate;
    _pauseGate = null;
    gate?.complete();
  }

  void stopPlayback() {
    _version++;
    _activePacer?.endPause();
    final gate = _pauseGate;
    _pauseGate = null;
    gate?.complete();
    ref.read(songwriterSequencedNoteStopSinkProvider)();
    unawaited(ref.read(songwriterAudioClipSinkProvider).stopAll());
    state = state.copyWith(
      status: SongwriterPlaybackStatus.idle,
      currentTick: () => null,
      countInBeatsLeft: () => null,
    );
  }
}

final songwriterPlaybackProvider =
    NotifierProvider<SongwriterPlaybackNotifier, SongwriterPlaybackState>(
      SongwriterPlaybackNotifier.new,
    );

/// Sheet-space playhead position, or null when the transport is idle. A paused
/// run keeps its position, so the sheet still shows where Play resumes.
final songwriterActivePositionProvider = Provider<SongwriterActivePosition?>((
  ref,
) {
  // Select only (status, bar): the position changes per bar, so watching the
  // whole state would recompute expandSections on every tick.
  final (status, bar) = ref.watch(
    songwriterPlaybackProvider.select((p) => (p.status, p.currentBar)),
  );
  final running =
      status == SongwriterPlaybackStatus.playing ||
      status == SongwriterPlaybackStatus.paused;
  if (!running || bar == null) return null;
  final sections = ref.watch(songwriterProvider.select((p) => p.sections));
  return activePositionForBar(sections, bar);
});

/// Fractional position within the current bar, in `[0, 1)`, for a smoothly
/// sweeping playhead. Updates every tick (unlike [currentBar]), so only the
/// active row's playhead overlay should watch it.
final songwriterPlayheadFracProvider = Provider<double>((ref) {
  final (tick, measureTicks) = ref.watch(
    songwriterPlaybackProvider.select((p) => (p.currentTick, p.measureTicks)),
  );
  if (tick == null || measureTicks <= 0) return 0.0;
  return (tick % measureTicks) / measureTicks;
});

/// Tick inside the current bar. Like [songwriterPlayheadFracProvider] it moves
/// every tick: only the lane segment that holds the playhead should watch it.
final songwriterTickInBarProvider = Provider<int>((ref) {
  final (tick, measureTicks) = ref.watch(
    songwriterPlaybackProvider.select((p) => (p.currentTick, p.measureTicks)),
  );
  if (tick == null || measureTicks <= 0) return 0;
  return tick % measureTicks;
});

/// The parked playback start tick, set by the per-section ruler and read by the
/// header Play button. Persists while idle (the transport state resets on stop).
/// 0 means "top of the song".
class SongwriterStartTickNotifier extends Notifier<int> {
  @override
  int build() {
    // The parked tick is an absolute position on the flattened timeline, so it
    // is meaningless once a different project loads. Clear it on project switch
    // — otherwise the header Play button resumes the new song from the previous
    // song's bar (or jumps straight to its end).
    ref.listen<String?>(saveSystemProvider.select((s) => s.selectedProjectId), (
      prev,
      next,
    ) {
      if (prev != next) state = 0;
    });
    return 0;
  }

  void setTick(int tick) => state = tick < 0 ? 0 : tick;
  void reset() => state = 0;
}

final songwriterStartTickProvider =
    NotifierProvider<SongwriterStartTickNotifier, int>(
      SongwriterStartTickNotifier.new,
    );
