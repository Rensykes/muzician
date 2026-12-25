/// Plays a short audition of a save, one at a time.
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/save_system.dart';
import '../schema/rules/save_audition_rules.dart';
import '../store/settings_store.dart';
import 'note_player.dart';

/// Sounds one event at [level] of the note volume. Overridden in tests.
typedef SaveAuditionSink = void Function(SaveAuditionEvent event, double level);

final saveAuditionSinkProvider = Provider<SaveAuditionSink>(
  (ref) => (event, level) {
    final settings = ref.read(settingsProvider);
    final volume = settings.noteVolume * level;
    if (volume <= 0) return;
    final player = NotePlayer.instance;
    switch (event) {
      case StrumAudition(:final midis):
        player.previewGuitarStrum(
          midis,
          tone: settings.guitarTone,
          volume: volume,
        );
      case PluckAudition(:final midi):
        player.previewGuitarNote(
          midi,
          tone: settings.guitarTone,
          volume: volume,
        );
      case NoteAudition(:final midi, :final sound):
        player.previewTimbre(sound, midi, volume: volume);
      case DrumAudition(:final lane):
        player.playDrumLane(lane, volume: volume);
    }
  },
);

class SaveAuditionPlayer {
  final _pending = <Timer>[];

  /// Replaces whatever is still playing with [snapshot].
  void play(
    InstrumentSnapshot snapshot, {
    required SaveAuditionSink sink,
    int tempo = 120,
  }) {
    stop();
    final byTime = <int, List<SaveAuditionEvent>>{};
    for (final event in saveAuditionEvents(snapshot, tempo: tempo)) {
      (byTime[event.atMs] ??= []).add(event);
    }
    for (final MapEntry(key: at, value: events) in byTime.entries) {
      // Notes struck together share the headroom of one voice.
      final level = math.min(1.0, 1.6 / math.sqrt(events.length));
      void fire() {
        for (final event in events) {
          sink(event, level);
        }
      }

      if (at == 0) {
        fire();
      } else {
        _pending.add(Timer(Duration(milliseconds: at), fire));
      }
    }
  }

  void stop() {
    for (final timer in _pending) {
      timer.cancel();
    }
    _pending.clear();
  }
}
