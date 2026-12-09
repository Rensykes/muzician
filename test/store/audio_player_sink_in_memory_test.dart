import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:muzician/store/audio_player_sink.dart';
import 'package:muzician/store/audio_repository.dart';
import 'package:muzician/utils/wav_writer.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('in-memory clips play from bytes, missing ones are skipped', () async {
    final repo = AudioRepository.inMemory();
    final asset = await repo.writeRecording(
      writeWavPcm16Mono(Int16List(441), sampleRate: 44100),
    );
    final sink = AudioPlayersClipSink(repo);

    final source = await sink.sourceFor(asset);
    expect(source, isA<BytesSource>());
    expect((source! as BytesSource).mimeType, 'audio/wav');
    expect(
      (source as BytesSource).bytes,
      await repo.readAssetBytes(asset.id, 'wav'),
    );

    expect(await sink.sourceFor(asset.copyWith(id: 'missing')), isNull);
    // Nothing was scheduled, so a missing clip starts silently.
    await sink.startClip(asset: asset.copyWith(id: 'missing'), offsetMs: 0);
  });
}
