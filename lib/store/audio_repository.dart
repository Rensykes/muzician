/// Repository for audio clip bytes.
///
/// All storage for audio clips lives here.  Other layers refer to assets by
/// id; this class is the only place that converts an id into stored bytes.
/// Native platforms keep one file per clip under the app documents directory.
/// The web has no filesystem (`dart:io` and `path_provider` do not work
/// there), so clips live in memory for the browser session; reloading the page
/// drops them while the project still lists their assets.
library;

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import '../models/arrangement_content.dart';
import '../schema/rules/audio_rules.dart';
import '../utils/wav_writer.dart';

/// MIME type for a stored clip [format] (`wav`, `mp3`, `m4a`).
String audioMimeType(String format) => switch (format) {
  'wav' => 'audio/wav',
  'mp3' => 'audio/mpeg',
  'm4a' => 'audio/mp4',
  _ => 'application/octet-stream',
};

class ReconcileResult {
  final List<String> deletedAssetIds;
  const ReconcileResult(this.deletedAssetIds);
}

class AudioRepository {
  final Directory? _rootOverride;
  final String _subdir;
  final Uuid _uuid;
  Directory? _rootCache;

  /// Clip bytes keyed by `<assetId>.<format>`; null on the file backend.
  final Map<String, Uint8List>? _memory;

  AudioRepository._({
    Directory? root,
    String? subdir,
    Uuid? uuid,
    bool inMemory = false,
  }) : _rootOverride = root,
       _subdir = subdir ?? 'writer_audio',
       _uuid = uuid ?? const Uuid(),
       _memory = inMemory ? <String, Uint8List>{} : null;

  /// File backend on native platforms, in-memory backend on the web.
  factory AudioRepository.production({String? subdir}) =>
      AudioRepository._(subdir: subdir, inMemory: kIsWeb);

  /// Session-only backend with no filesystem; used on the web and in tests.
  factory AudioRepository.inMemory({String? subdir}) =>
      AudioRepository._(subdir: subdir, inMemory: true);

  /// True when clips are held in memory instead of files, so players must be
  /// fed bytes ([readAssetBytes]) rather than a path ([resolvePath]).
  bool get isInMemory => _memory != null;

  static String _key(String assetId, String format) => '$assetId.$format';

  Future<void> _write(String assetId, String format, Uint8List bytes) async {
    final memory = _memory;
    if (memory != null) {
      memory[_key(assetId, format)] = Uint8List.fromList(bytes);
      return;
    }
    final file = await resolvePath(assetId, format);
    await file.writeAsBytes(bytes, flush: true);
  }

  /// Test factory: bypasses `path_provider` by pinning the root directory.
  factory AudioRepository.testWith({
    required Directory rootDirectory,
    String? subdir,
  }) => AudioRepository._(root: rootDirectory, subdir: subdir);

  Future<Directory> _root() async {
    final override = _rootOverride;
    if (override != null) {
      final dir = Directory(p.join(override.path, _subdir));
      if (!dir.existsSync()) await dir.create(recursive: true);
      return dir;
    }
    final cached = _rootCache;
    if (cached != null) return cached;
    final docs = await getApplicationDocumentsDirectory();
    final dir = Directory(p.join(docs.path, _subdir));
    if (!dir.existsSync()) await dir.create(recursive: true);
    _rootCache = dir;
    return dir;
  }

  /// File location of a clip. Unsupported on the in-memory backend.
  Future<File> resolvePath(String assetId, String format) async {
    if (isInMemory) {
      throw UnsupportedError('In-memory audio has no file path');
    }
    final root = await _root();
    return File(p.join(root.path, '$assetId.$format'));
  }

  Future<AudioAsset> writeRecording(Uint8List wavBytes) async {
    final header = parseWavHeader(wavBytes);
    final samples = extractInt16Samples(wavBytes);
    final peaks = computePeaksFromInt16(samples);
    final id = _uuid.v4();
    await _write(id, 'wav', wavBytes);

    return AudioAsset(
      id: id,
      durationMs: header.durationMs,
      sampleRate: header.sampleRate,
      channels: header.channels,
      format: 'wav',
      peaks: peaks,
      sourceLabel: 'Recording',
    );
  }

  /// Copies an external audio file into the repository.
  ///
  /// For WAV files, the duration is parsed from the header and peaks are
  /// computed.  For MP3 / M4A files, the caller must provide the duration
  /// via [explicitDurationMs] (probed through `audioplayers`), and peaks are
  /// left empty in v1 (waveform renders as a flat band until a later spec
  /// adds decompressed peak computation).
  ///
  /// Reads [sourcePath] through `dart:io`, so it is native-only; the web picks
  /// bytes and uses [importExternalBytes].
  Future<AudioAsset> importExternalFile({
    required String sourcePath,
    required String sourceLabel,
    required int? explicitDurationMs,
  }) async {
    final ext = p.extension(sourcePath).replaceFirst('.', '').toLowerCase();
    _checkExtension(ext);
    final bytes = await File(sourcePath).readAsBytes();
    return importExternalBytes(
      bytes: bytes,
      sourceLabel: sourceLabel,
      explicitDurationMs: explicitDurationMs,
      extension: ext,
    );
  }

  /// Stores already-read audio bytes (the web file picker returns bytes, not a
  /// readable path). The format comes from [extension], or from the extension
  /// of [sourceLabel] (the picked file name) when it is omitted.
  Future<AudioAsset> importExternalBytes({
    required Uint8List bytes,
    required String sourceLabel,
    required int? explicitDurationMs,
    String? extension,
  }) async {
    final ext = (extension ?? p.extension(sourceLabel))
        .replaceFirst('.', '')
        .toLowerCase();
    _checkExtension(ext);

    // A fresh, zero-offset copy: picker bytes can be a view at an odd offset,
    // which `asInt16List` in [extractInt16Samples] rejects.
    final data = Uint8List.fromList(bytes);
    final id = _uuid.v4();
    await _write(id, ext, data);

    int durationMs;
    int sampleRate;
    int channels;
    List<int> peaks;

    if (ext == 'wav') {
      final header = parseWavHeader(data);
      durationMs = header.durationMs;
      sampleRate = header.sampleRate;
      channels = header.channels;
      final samples = extractInt16Samples(data);
      peaks = computePeaksFromInt16(samples);
    } else {
      durationMs = explicitDurationMs ?? 0;
      sampleRate = 44100; // unknown without a decoder
      channels = 2; // safe default
      peaks = const [];
    }

    return AudioAsset(
      id: id,
      durationMs: durationMs,
      sampleRate: sampleRate,
      channels: channels,
      format: ext,
      peaks: peaks,
      sourceLabel: sourceLabel,
    );
  }

  static void _checkExtension(String ext) {
    if (!const {'wav', 'mp3', 'm4a'}.contains(ext)) {
      throw UnsupportedError('Unsupported audio extension: $ext');
    }
  }

  Future<void> delete(String assetId) async {
    const candidates = <String>['wav', 'mp3', 'm4a'];
    final memory = _memory;
    if (memory != null) {
      for (final fmt in candidates) {
        memory.remove(_key(assetId, fmt));
      }
      return;
    }
    final root = await _root();
    for (final fmt in candidates) {
      final file = File(p.join(root.path, '$assetId.$fmt'));
      if (file.existsSync()) {
        try {
          await file.delete();
        } on FileSystemException {
          // tolerate races / missing
        }
      }
    }
  }

  Future<ReconcileResult> reconcileOrphans({
    required Set<String> referencedAssetIds,
  }) async {
    final memory = _memory;
    if (memory != null) {
      final deleted = <String>[];
      for (final key in memory.keys.toList()) {
        final base = p.basenameWithoutExtension(key);
        if (!referencedAssetIds.contains(base)) {
          memory.remove(key);
          deleted.add(base);
        }
      }
      return ReconcileResult(deleted);
    }
    final root = await _root();
    final files = root.listSync().whereType<File>();
    final deleted = <String>[];
    for (final f in files) {
      final base = p.basenameWithoutExtension(f.path);
      if (!referencedAssetIds.contains(base)) {
        try {
          await f.delete();
          deleted.add(base);
        } on FileSystemException {
          // ignore
        }
      }
    }
    return ReconcileResult(deleted);
  }

  Future<Int16List> readInt16Samples(String assetId, String format) async {
    final bytes = await readAssetBytes(assetId, format);
    if (bytes == null) return Int16List(0);
    return extractInt16Samples(bytes);
  }

  /// Reads the exact original bytes for mixdown preflight or bundle export.
  /// Returns null when the referenced source file is missing.
  Future<Uint8List?> readAssetBytes(String assetId, String format) async {
    final memory = _memory;
    if (memory != null) return memory[_key(assetId, format)];
    final file = await resolvePath(assetId, format);
    if (!file.existsSync()) return null;
    return file.readAsBytes();
  }

  Future<AudioAsset> writeStretched({
    required Int16List samples,
    required int sampleRate,
  }) async {
    final wav = writeWavPcm16Mono(samples, sampleRate: sampleRate);
    final asset = await writeRecording(wav);
    return asset.copyWith(sourceLabel: 'Stretched');
  }

  Int16List extractInt16Samples(Uint8List wav) {
    final bd = ByteData.sublistView(wav);
    var cursor = 12; // after 'RIFF<size>WAVE'
    while (cursor + 8 <= wav.length) {
      final tag = String.fromCharCodes(wav.sublist(cursor, cursor + 4));
      final size = bd.getUint32(cursor + 4, Endian.little);
      if (tag == 'data') {
        final start = cursor + 8;
        final end = start + size;
        final view = wav.buffer.asInt16List(
          wav.offsetInBytes + start,
          (end - start) ~/ 2,
        );
        return Int16List.fromList(view);
      }
      cursor += 8 + size;
    }
    return Int16List(0);
  }
}

/// Repository for Writer audio, isolated in its own `songwriter_audio/`
/// subfolder so its orphan reconcile never touches other audio files.
final songwriterAudioRepositoryProvider = Provider<AudioRepository>((ref) {
  return AudioRepository.production(subdir: 'songwriter_audio');
});
