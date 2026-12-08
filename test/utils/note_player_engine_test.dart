import 'dart:async';

// ignore: depend_on_referenced_packages
import 'package:audioplayers_platform_interface/audioplayers_platform_interface.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:muzician/models/arrangement_content.dart';
import 'package:muzician/models/guitar_sound.dart';
import 'package:muzician/utils/guitar_synth.dart';
import 'package:muzician/utils/note_player.dart';
import 'package:muzician/utils/playback_voice_spec.dart';
import 'package:muzician/utils/voice_engine.dart';

/// Records what NotePlayer asks of the low-latency engine.
class _FakeEngine implements VoiceEngine {
  final loaded = <Object, Uint8List>{};
  final plays =
      <
        ({
          Object key,
          double volume,
          double pan,
          Duration? stopAfter,
          int handle,
        })
      >[];
  final stopped = <int>[];
  final evicted = <Object>[];
  var _next = 0;

  @override
  bool isLoaded(Object key) => loaded.containsKey(key);

  @override
  Future<void> load(Object key, Uint8List wav) async => loaded[key] = wav;

  @override
  void evict(Object key) {
    evicted.add(key);
    loaded.remove(key);
  }

  @override
  VoiceHandle? play(
    Object key, {
    required double volume,
    required double pan,
    Duration? stopAfter,
  }) {
    if (!loaded.containsKey(key)) return null;
    final handle = ++_next;
    plays.add((
      key: key,
      volume: volume,
      pan: pan,
      stopAfter: stopAfter,
      handle: handle,
    ));
    return handle;
  }

  @override
  void stop(VoiceHandle handle) => stopped.add(handle as int);
}

/// A media-player platform that must stay unused while the engine plays.
class _SilentPlatform extends AudioplayersPlatformInterface {
  final resumed = <String>[];

  @override
  Future<void> create(String playerId) async {}
  @override
  Future<void> dispose(String playerId) async {}
  @override
  Future<int?> getCurrentPosition(String playerId) async => 0;
  @override
  Future<int?> getDuration(String playerId) async => 0;
  @override
  Future<void> pause(String playerId) async {}
  @override
  Future<void> release(String playerId) async {}
  @override
  Future<void> resume(String playerId) async => resumed.add(playerId);
  @override
  Future<void> seek(String playerId, Duration position) async {}
  @override
  Future<void> setAudioContext(
    String playerId,
    AudioContext audioContext,
  ) async {}
  @override
  Future<void> setBalance(String playerId, double balance) async {}
  @override
  Future<void> setPlaybackRate(String playerId, double playbackRate) async {}
  @override
  Future<void> setPlayerMode(String playerId, PlayerMode playerMode) async {}
  @override
  Future<void> setReleaseMode(String playerId, ReleaseMode releaseMode) async {}
  @override
  Future<void> setSourceBytes(
    String playerId,
    Uint8List bytes, {
    String? mimeType,
  }) async {}
  @override
  Future<void> setSourceUrl(
    String playerId,
    String url, {
    bool? isLocal,
    String? mimeType,
  }) async {}
  @override
  Future<void> setVolume(String playerId, double volume) async {}
  @override
  Future<void> stop(String playerId) async {}
  @override
  Stream<AudioEvent> getEventStream(String playerId) => const Stream.empty();
  @override
  Future<void> emitLog(String playerId, String message) async {}
  @override
  Future<void> emitError(String playerId, String code, String message) async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('xyz.luan/audioplayers.global');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late AudioplayersPlatformInterface previous;
  late _SilentPlatform platform;
  late _FakeEngine engine;
  late NotePlayer player;

  setUp(() async {
    previous = AudioplayersPlatformInterface.instance;
    platform = _SilentPlatform();
    AudioplayersPlatformInterface.instance = platform;
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    messenger.setMockMethodCallHandler(channel, (call) async => null);
    engine = _FakeEngine();
    player = NotePlayer.forTesting(voiceEngine: engine);
    await player.init();
  });

  tearDown(() {
    player.stopSequencedNotes();
    AudioplayersPlatformInterface.instance = previous;
    debugDefaultTargetPlatformOverride = null;
    messenger.setMockMethodCallHandler(channel, null);
  });

  test('a run prepares its voices into the engine, not into files', () async {
    final stroke = PlaybackVoiceSpec.guitarStroke(const <GuitarStrokeString>[
      (midi: 40, onsetMs: 0, durationMs: 200),
      (midi: 47, onsetMs: 12, durationMs: 188),
    ], guitarTone: GuitarTone.clean);
    final click = PlaybackVoiceSpec.click(accent: true);
    await player.prepareForPlayback([stroke, click, stroke]);
    expect(engine.loaded.keys, containsAll([stroke.cacheKey, click.cacheKey]));
    expect(engine.loaded, hasLength(2));
  });

  test(
    'a stroke starts at once on the engine and stops after its length',
    () async {
      const strings = <GuitarStrokeString>[
        (midi: 40, onsetMs: 0, durationMs: 200),
        (midi: 47, onsetMs: 12, durationMs: 188),
      ];
      final spec = PlaybackVoiceSpec.guitarStroke(
        strings,
        guitarTone: GuitarTone.clean,
      );
      await player.prepareForPlayback([spec]);

      player.playSequencedStroke(
        strings,
        guitarTone: GuitarTone.clean,
        volume: 0.5,
        pan: -0.25,
      );
      await Future<void>.delayed(Duration.zero);

      expect(engine.plays, hasLength(1));
      final play = engine.plays.single;
      expect(play.key, spec.cacheKey);
      expect(play.volume, 0.5);
      expect(play.pan, -0.25);
      expect(play.stopAfter, Duration(milliseconds: spec.durationMs));
      expect(platform.resumed, isEmpty);
    },
  );

  test('a voice the run did not prepare is loaded, then played', () async {
    player.playSequencedNote(
      64,
      duration: const Duration(milliseconds: 120),
      guitarTone: GuitarTone.clean,
    );
    await Future<void>.delayed(const Duration(milliseconds: 5));
    expect(engine.loaded, hasLength(1));
    expect(engine.plays, hasLength(1));
    expect(engine.plays.single.key, engine.loaded.keys.single);
  });

  test('Stop silences every sequenced voice still ringing', () async {
    player.playSequencedChord([
      48,
      52,
      55,
    ], duration: const Duration(seconds: 2));
    player.playSequencedNote(60, duration: const Duration(seconds: 2));
    await Future<void>.delayed(const Duration(milliseconds: 5));
    expect(engine.plays, hasLength(2));

    player.stopSequencedNotes();
    expect(engine.stopped, unorderedEquals(engine.plays.map((p) => p.handle)));
  });

  test('a voice that ended on its own is not stopped again', () async {
    player.playSequencedNote(60, duration: const Duration(milliseconds: 20));
    await Future<void>.delayed(const Duration(milliseconds: 60));
    player.stopSequencedNotes();
    expect(engine.stopped, isEmpty);
  });

  test('clicks, drums and previews play on the engine too', () async {
    player.playClick(accent: true, volume: 0.6);
    player.playDrumLane(DrumLaneId.snare, volume: 0.7, pan: 0.3);
    player.previewNote(67, volume: 0.4);
    await Future<void>.delayed(const Duration(milliseconds: 5));
    expect(engine.plays, hasLength(3));
    expect(engine.plays.map((p) => p.stopAfter), everyElement(isNull));
    expect(engine.plays[1].pan, 0.3);
    expect(platform.resumed, isEmpty);
  });
}
