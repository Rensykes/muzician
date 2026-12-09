import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:muzician/store/audio_repository.dart';
import 'package:muzician/utils/wav_writer.dart';

Uint8List _wav({int samples = 44100}) => writeWavPcm16Mono(
  Int16List.fromList(List<int>.generate(samples, (i) => (i % 200) - 100)),
  sampleRate: 44100,
);

void main() {
  group('AudioRepository (in-memory backend, used on the web)', () {
    late AudioRepository repo;

    setUp(() => repo = AudioRepository.inMemory());

    test('has no file path to resolve', () async {
      expect(repo.isInMemory, isTrue);
      await expectLater(
        repo.resolvePath('id', 'wav'),
        throwsA(isA<UnsupportedError>()),
      );
    });

    test('importExternalBytes keeps a WAV and parses its header', () async {
      final bytes = _wav();
      final asset = await repo.importExternalBytes(
        bytes: bytes,
        sourceLabel: 'take.WAV',
        explicitDurationMs: null,
      );
      expect(asset.format, 'wav');
      expect(asset.durationMs, closeTo(1000, 5));
      expect(asset.sampleRate, 44100);
      expect(asset.peaks, isNotEmpty);
      expect(asset.sourceLabel, 'take.WAV');
      expect(await repo.readAssetBytes(asset.id, 'wav'), bytes);
    });

    test(
      'importExternalBytes copes with bytes at an odd view offset',
      () async {
        final wav = _wav(samples: 4410);
        final padded = Uint8List(wav.length + 1)
          ..setRange(1, wav.length + 1, wav);
        final asset = await repo.importExternalBytes(
          bytes: Uint8List.sublistView(padded, 1),
          sourceLabel: 'odd.wav',
          explicitDurationMs: null,
        );
        expect(asset.durationMs, closeTo(100, 5));
        expect(await repo.readAssetBytes(asset.id, 'wav'), wav);
      },
    );

    test(
      'importExternalBytes takes the duration of a compressed clip',
      () async {
        final asset = await repo.importExternalBytes(
          bytes: Uint8List.fromList([1, 2, 3, 4]),
          sourceLabel: 'loop.mp3',
          explicitDurationMs: 2500,
        );
        expect(asset.format, 'mp3');
        expect(asset.durationMs, 2500);
        expect(asset.peaks, isEmpty);
        expect(await repo.readAssetBytes(asset.id, 'mp3'), [1, 2, 3, 4]);
      },
    );

    test('importExternalBytes rejects an unsupported extension', () async {
      await expectLater(
        repo.importExternalBytes(
          bytes: Uint8List(4),
          sourceLabel: 'song.ogg',
          explicitDurationMs: null,
        ),
        throwsA(isA<UnsupportedError>()),
      );
      await expectLater(
        repo.importExternalBytes(
          bytes: Uint8List(4),
          sourceLabel: 'no_extension',
          explicitDurationMs: null,
        ),
        throwsA(isA<UnsupportedError>()),
      );
    });

    test('writeRecording, readInt16Samples and missing assets', () async {
      final asset = await repo.writeRecording(_wav(samples: 1000));
      expect((await repo.readInt16Samples(asset.id, 'wav')).length, 1000);
      expect(await repo.readAssetBytes('missing', 'wav'), isNull);
      expect(await repo.readInt16Samples('missing', 'wav'), isEmpty);
    });

    test('stored bytes are isolated from the caller buffer', () async {
      final bytes = _wav(samples: 100);
      final asset = await repo.writeRecording(bytes);
      final original = Uint8List.fromList(bytes);
      bytes.fillRange(0, bytes.length, 0);
      expect(await repo.readAssetBytes(asset.id, 'wav'), original);
    });

    test('delete removes the clip', () async {
      final asset = await repo.writeRecording(_wav(samples: 100));
      await repo.delete(asset.id);
      expect(await repo.readAssetBytes(asset.id, 'wav'), isNull);
    });

    test('reconcileOrphans keeps only referenced clips', () async {
      final keep = await repo.writeRecording(_wav(samples: 100));
      final drop = await repo.writeRecording(_wav(samples: 100));
      final result = await repo.reconcileOrphans(referencedAssetIds: {keep.id});
      expect(result.deletedAssetIds, [drop.id]);
      expect(await repo.readAssetBytes(keep.id, 'wav'), isNotNull);
      expect(await repo.readAssetBytes(drop.id, 'wav'), isNull);
    });
  });

  test('audioMimeType covers the importable formats', () {
    expect(audioMimeType('wav'), 'audio/wav');
    expect(audioMimeType('mp3'), 'audio/mpeg');
    expect(audioMimeType('m4a'), 'audio/mp4');
  });
}
