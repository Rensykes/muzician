import 'dart:io';
import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:muzician/features/songwriter/songwriter_audio_actions.dart';
import 'package:muzician/store/audio_repository.dart';
import 'package:muzician/utils/wav_writer.dart';

Uint8List _wav() => writeWavPcm16Mono(
  Int16List.fromList(List<int>.generate(4410, (i) => (i % 200) - 100)),
  sampleRate: 44100,
);

void main() {
  group('importPickedAudioFile', () {
    test('imports a web pick from its bytes, ignoring the blob URL', () async {
      final repo = AudioRepository.inMemory();
      final bytes = _wav();
      final asset = await importPickedAudioFile(
        repo,
        PlatformFile(
          name: 'take.wav',
          size: bytes.length,
          bytes: bytes,
          // What file_picker 10 returns on the web: a blob URL, no extension.
          path:
              'blob:http://localhost:8080/6f1c2c1e-0000-4000-8000-123456789abc',
        ),
      );
      expect(asset, isNotNull);
      expect(asset!.format, 'wav');
      expect(asset.sourceLabel, 'take.wav');
      expect(asset.durationMs, closeTo(100, 5));
      expect(await repo.readAssetBytes(asset.id, 'wav'), bytes);
    });

    test('probes a compressed pick through its bytes', () async {
      final repo = AudioRepository.inMemory();
      Source? probed;
      final asset = await importPickedAudioFile(
        repo,
        PlatformFile(
          name: 'loop.mp3',
          size: 4,
          bytes: Uint8List.fromList([1, 2, 3, 4]),
        ),
        probeDuration: (source) async {
          probed = source;
          return 1800;
        },
      );
      expect(probed, isA<BytesSource>());
      expect((probed! as BytesSource).mimeType, 'audio/mpeg');
      expect(asset!.format, 'mp3');
      expect(asset.durationMs, 1800);
    });

    test('does not probe a WAV', () async {
      final repo = AudioRepository.inMemory();
      var probes = 0;
      await importPickedAudioFile(
        repo,
        PlatformFile(name: 'a.wav', size: 1, bytes: _wav()),
        probeDuration: (_) async {
          probes++;
          return null;
        },
      );
      expect(probes, 0);
    });

    test('falls back to the picked path on native', () async {
      final tmp = await Directory.systemTemp.createTemp('audio_import_test_');
      addTearDown(() => tmp.delete(recursive: true));
      final source = File('${tmp.path}/native.m4a')
        ..writeAsBytesSync([9, 8, 7]);
      final repo = AudioRepository.testWith(rootDirectory: tmp);
      Source? probed;
      final asset = await importPickedAudioFile(
        repo,
        PlatformFile(name: 'native.m4a', size: 3, path: source.path),
        probeDuration: (s) async {
          probed = s;
          return 900;
        },
      );
      expect(probed, isA<DeviceFileSource>());
      expect(asset!.format, 'm4a');
      expect(asset.durationMs, 900);
      expect(await repo.readAssetBytes(asset.id, 'm4a'), [9, 8, 7]);
    });

    test('returns null when the pick has neither bytes nor path', () async {
      final repo = AudioRepository.inMemory();
      expect(
        await importPickedAudioFile(repo, PlatformFile(name: 'x.wav', size: 0)),
        isNull,
      );
    });

    test('rejects an unsupported extension', () async {
      final repo = AudioRepository.inMemory();
      await expectLater(
        importPickedAudioFile(
          repo,
          PlatformFile(name: 'x.ogg', size: 1, bytes: Uint8List(1)),
          probeDuration: (_) async => null,
        ),
        throwsA(isA<UnsupportedError>()),
      );
    });
  });
}
