/// Drift-free transport pacing against a wall clock.
///
/// A fixed per-tick `Future.delayed(tickDuration)` lets each tick's body work
/// (state mutation → widget rebuilds, audio sinks, scheduling jitter) pile up
/// *between* the delays, so a tick loop runs progressively late — the playback
/// "loses tempo." [TickPacer] anchors every tick to the wall clock instead:
/// boundary `n` is due at `tickDuration * n` from construction, and
/// [awaitBoundary] waits only the time still remaining. When the loop has
/// fallen behind, it returns without adding any wait, so the schedule
/// self-corrects rather than accumulating drift.
///
/// Shared by every playback transport (piano roll, song, songwriter, drum
/// audition) so the timing invariant lives in exactly one place.
library;

import 'dart:async';

class TickPacer {
  /// Starts the wall clock immediately. Process tick 0 right away (no
  /// [awaitBoundary] call), then gate each later tick on its boundary.
  TickPacer(Duration tickDuration)
    : _tickDuration = tickDuration,
      _clock = Stopwatch()..start();

  /// Ideal wall-clock spacing between consecutive ticks. Mutable via
  /// [setTickDuration] for transports whose tempo can change mid-run
  /// (play-along practice tempo); other transports keep it constant.
  Duration _tickDuration;

  Duration get tickDuration => _tickDuration;

  final Stopwatch _clock;

  /// Boundary index and ideal elapsed microseconds at the last
  /// [awaitBoundary] call, so a mid-run [setTickDuration] only re-prices the
  /// intervals after it instead of rescaling the whole schedule.
  int _lastBoundary = 0;
  int _idealUsAtLastBoundary = 0;

  /// Changes the spacing for ticks after the next [awaitBoundary] calls;
  /// boundaries already awaited keep the timing they were paced with.
  void setTickDuration(Duration duration) => _tickDuration = duration;

  /// Wall-clock microseconds spent paused (between [beginPause] and
  /// [endPause]); subtracted in [awaitBoundary] so a pause shifts every
  /// later boundary by the paused span instead of bursting catch-up ticks
  /// on resume.
  int _pausedUs = 0;
  int? _pauseStartUs;

  /// Freezes the pacing clock; pair with [endPause] on resume.
  void beginPause() => _pauseStartUs ??= _clock.elapsedMicroseconds;

  /// Unfreezes the pacing clock, absorbing the paused span into the offset.
  void endPause() {
    final start = _pauseStartUs;
    if (start == null) return;
    _pausedUs += _clock.elapsedMicroseconds - start;
    _pauseStartUs = null;
  }

  /// Waits until boundary [n] — i.e. `n` ticks from the clock start — is due.
  ///
  /// [n] must be monotonically non-decreasing across calls. For loops that
  /// wrap (e.g. a looping audition), pass a count that keeps rising across the
  /// wrap so the schedule never resets and drift cannot creep back in.
  Future<void> awaitBoundary(int n) {
    final delta = n > _lastBoundary ? n - _lastBoundary : 0;
    final idealUs =
        _idealUsAtLastBoundary + delta * _tickDuration.inMicroseconds;
    _lastBoundary = n;
    _idealUsAtLastBoundary = idealUs;
    final lagUs = idealUs - (_clock.elapsedMicroseconds - _pausedUs);
    return Future<void>.delayed(
      lagUs > 0 ? Duration(microseconds: lagUs) : Duration.zero,
    );
  }
}
