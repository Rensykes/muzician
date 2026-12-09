import 'package:flutter_test/flutter_test.dart';
import 'package:muzician/utils/voice_engine.dart';
import 'package:muzician/utils/web_mixer_thread.dart';

void main() {
  group('SoloudVoiceEngine.bufferFramesFor', () {
    test('native platforms use the short period', () {
      expect(
        SoloudVoiceEngine.bufferFramesFor(web: false, offMainThread: false),
        SoloudVoiceEngine.bufferFrames,
      );
    });

    test('a web mixer in an AudioWorklet uses the short period', () {
      expect(
        SoloudVoiceEngine.bufferFramesFor(web: true, offMainThread: true),
        SoloudVoiceEngine.webWorkletBufferFrames,
      );
      expect(SoloudVoiceEngine.webWorkletBufferFrames, 512);
    });

    test('a web mixer on the main thread keeps 2048 frames', () {
      expect(
        SoloudVoiceEngine.bufferFramesFor(web: true, offMainThread: false),
        SoloudVoiceEngine.webBufferFrames,
      );
      expect(SoloudVoiceEngine.webBufferFrames, 2048);
    });

    test('the worklet period is shorter than the main-thread one', () {
      expect(
        SoloudVoiceEngine.webWorkletBufferFrames,
        lessThan(SoloudVoiceEngine.webBufferFrames),
      );
    });
  });

  test('a native host never reports a worklet mixer', () {
    expect(webMixerRunsOffMainThread, isFalse);
  });
}
