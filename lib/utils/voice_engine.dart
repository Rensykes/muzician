/// A low-latency voice engine for the app's synthesised sounds: each WAV is
/// decoded into memory once and a voice starts with a synchronous call on a
/// native mixer, instead of a platform media player per note. On iOS a
/// media player has to build and prepare a new item whenever it plays a
/// different file, which measured ~190 ms on an iPhone and queued up to
/// seconds behind fast chord changes (see the December addendum in
/// docs/handoffs/2026-10-08-writer-playback-performance.md).
library;

import 'dart:async';
import 'dart:collection';

import 'package:flutter/foundation.dart';
import 'package:flutter_soloud/flutter_soloud.dart';

import 'web_mixer_thread.dart';

/// One voice started by a [VoiceEngine]; pass it back to stop it early.
typedef VoiceHandle = Object;

/// Plays prepared WAV sounds by key.
abstract class VoiceEngine {
  /// True once [key]'s sound is in memory and [play] can start it at once.
  bool isLoaded(Object key);

  /// Decodes [wav] into memory under [key]; a key already loaded costs
  /// nothing. Never throws: a failed load leaves the key unloaded.
  Future<void> load(Object key, Uint8List wav);

  /// Drops [key]'s sound when nothing is playing it.
  void evict(Object key);

  /// Starts [key]'s sound now at [volume] (0–1) and [pan] (-1 left … 1
  /// right), stopping it after [stopAfter] when given. Null when [key] is not
  /// loaded or the engine could not start a voice.
  VoiceHandle? play(
    Object key, {
    required double volume,
    required double pan,
    Duration? stopAfter,
  });

  /// Stops [handle] now; a voice that already ended is ignored.
  void stop(VoiceHandle handle);
}

/// [VoiceEngine] on SoLoud (miniaudio). On the web it runs as WebAssembly
/// loaded by `init_soloud.js` in `web/index.html`; the browser keeps its audio
/// suspended until the first tap or click on the page, which resumes it
/// (as it does for any web audio). Wherever SoLoud fails to start, [start]
/// gives null and the app keeps its media players.
class SoloudVoiceEngine implements VoiceEngine {
  SoloudVoiceEngine._(this._soloud);

  /// Sounds kept in memory; the least recently used idle ones go first.
  static const maxLoadedSounds = 512;

  /// Simultaneous voices the mixer keeps audible (SoLoud's default is 16).
  static const maxActiveVoices = 128;

  /// Mixer period in frames: ~12 ms at 44.1 kHz.
  static const bufferFrames = 512;

  /// Mixer period on a web page whose mixer runs in an AudioWorklet (cross-origin
  /// isolated: COOP/COEP headers, as Firebase Hosting sends them): the same as
  /// natively. Measured in Chrome on this page, 512 frames play a note ~28 ms
  /// sooner than 2048 (~40 ms against ~67 ms from the call to the sound), with
  /// no dropout under main-thread load; 128-256 frames gain only ~4 ms more.
  static const webWorkletBufferFrames = 512;

  /// On a page that is not cross-origin isolated (no COOP/COEP headers; a
  /// plain static server, `flutter run -d chrome`) the web mixer runs in a
  /// ScriptProcessorNode on the page's main thread, which also runs Flutter:
  /// SoLoud's default ~46 ms period leaves room for a busy frame without
  /// dropouts.
  static const webBufferFrames = 2048;

  /// The mixer period for a platform: [bufferFrames] natively, and on the web
  /// [webWorkletBufferFrames] when the mixer is off the main thread, else
  /// [webBufferFrames].
  @visibleForTesting
  static int bufferFramesFor({required bool web, required bool offMainThread}) {
    if (!web) return bufferFrames;
    return offMainThread ? webWorkletBufferFrames : webBufferFrames;
  }

  final SoLoud _soloud;
  final LinkedHashMap<Object, AudioSource> _sources = LinkedHashMap();
  final Map<Object, Future<void>> _loading = {};

  /// Starts SoLoud, or returns null where it is not available (a test host
  /// without the native library, a page without the web scripts, a device
  /// that refuses output).
  static Future<SoloudVoiceEngine?> start() async {
    try {
      final soloud = SoLoud.instance;
      if (!soloud.isInitialized) {
        await soloud.init(
          bufferSize: bufferFramesFor(
            web: kIsWeb,
            offMainThread: webMixerRunsOffMainThread,
          ),
        );
      }
      soloud.setMaxActiveVoiceCount(maxActiveVoices);
      return SoloudVoiceEngine._(soloud);
    } catch (_) {
      return null;
    }
  }

  @override
  bool isLoaded(Object key) => _sources.containsKey(key);

  @override
  Future<void> load(Object key, Uint8List wav) {
    final loaded = _sources.remove(key);
    if (loaded != null) {
      _sources[key] = loaded; // most recently used
      return Future.value();
    }
    return _loading.putIfAbsent(key, () async {
      try {
        final source = await _soloud.loadMem('muzician_$key', wav);
        _sources[key] = source;
        _trim();
      } catch (_) {
        // The caller falls back or skips the voice.
      } finally {
        _loading.remove(key);
      }
    });
  }

  void _trim() {
    if (_sources.length <= maxLoadedSounds) return;
    for (final key in _sources.keys.toList()) {
      if (_sources.length <= maxLoadedSounds) break;
      evict(key);
    }
  }

  @override
  void evict(Object key) {
    final source = _sources[key];
    if (source == null) return;
    if (_soloud.countAudioSource(source) > 0) return;
    _sources.remove(key);
    unawaited(_soloud.disposeSource(source).catchError((Object _) {}));
  }

  @override
  VoiceHandle? play(
    Object key, {
    required double volume,
    required double pan,
    Duration? stopAfter,
  }) {
    final source = _sources.remove(key);
    if (source == null) return null;
    _sources[key] = source; // most recently used
    try {
      final handle = _soloud.play(
        source,
        volume: volume.clamp(0.0, 1.0),
        pan: pan.clamp(-1.0, 1.0),
      );
      if (stopAfter != null) _soloud.scheduleStop(handle, stopAfter);
      return handle;
    } catch (_) {
      return null;
    }
  }

  @override
  void stop(VoiceHandle handle) {
    if (handle is! SoundHandle) return;
    unawaited(_soloud.stop(handle as SoundHandle).catchError((Object _) {}));
  }
}
