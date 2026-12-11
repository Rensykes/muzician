/// Containers of Guitar Pro 6, 7 and 8 files: the way `score.gpif`, the XML
/// score, is packed inside a `.gp` / `.gpx` file.
///
/// Pure and UI-free; written from the layouts observed in real files, not from
/// any other reader's code.
///
/// * **`.gp` (Guitar Pro 7 and 8)** is a zip archive; the score is the entry
///   `Content/score.gpif`.
/// * **`.gpx` (Guitar Pro 6)** is not a zip. It starts with `BCFZ`, a 4-byte
///   little-endian length of the unpacked data and a bit stream; unpacked it is
///   a `BCFS` image: a 4-byte header, then 4096-byte sectors. A sector that
///   starts with the little-endian number 2 is a file entry: a 127-byte
///   zero-ended name at offset 4, the file size (4 bytes) at offset 140 and,
///   from offset 148, the numbers of the sectors holding the file's bytes, up
///   to a 0. Sector numbers count from the first sector after the header.
/// * **The bit stream of `BCFZ`** is read from the most significant bit of each
///   byte. A 0 bit starts a literal run: 2 bits (least significant bit first)
///   give its length 0–3, followed by that many whole bytes. A 1 bit starts a
///   copy from the data already unpacked: 4 bits give a width *w*, then two
///   *w*-bit numbers (least significant bit first) give how far back to start
///   and how many bytes to copy; at most as many bytes as the distance are
///   copied.
library;

import 'dart:typed_data';

import 'package:archive/archive.dart';

/// Largest file the import reads, in bytes.
const guitarProImportMaxBytes = 32 * 1024 * 1024;

/// Largest score the import unpacks, in bytes. A real score is about 1 MB of
/// XML (the largest seen: 850 KB for 11 tracks and 96 bars), so 32 MB leaves a
/// wide margin. The cap is applied to the bytes actually unpacked, not only to
/// the length a header claims: a zip entry or a `BCFZ` stream that lies about
/// its size is refused as soon as it passes the cap.
const guitarProScoreMaxBytes = 32 * 1024 * 1024;

/// Most notes one file may hold (counted as read, before anything is merged). The real scores seen
/// have a few thousand (`Demo v5.gp5`: 1925; an 11-track, 96-bar GP 8 song:
/// about 8000) and a 100-track, 1000-bar score would still stay under 200,000;
/// 1,000,000 leaves a wide margin. It bounds what a hostile file of the
/// largest allowed size could make the reader allocate (tens of millions of
/// note records) on the UI isolate: past it the file is refused, not read.
const guitarProMaxRawNotes = 1000000;

/// The refusal for a score with more than [guitarProMaxRawNotes] notes.
GuitarProImportException guitarProTooManyNotes() =>
    const GuitarProImportException(
      'This Guitar Pro score has too many notes to import (over 1,000,000).',
    );

/// Thrown when a file cannot be imported. [message] is written for the user.
class GuitarProImportException implements Exception {
  const GuitarProImportException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// The bytes of `score.gpif` inside the Guitar Pro 6/7/8 file [bytes].
///
/// Throws [GuitarProImportException] when the file is empty, too large, a
/// binary Guitar Pro 3/4/5 file (read elsewhere), not a Guitar Pro file, or
/// damaged.
Uint8List readGuitarProScore(
  List<int> bytes, {
  int maxScoreBytes = guitarProScoreMaxBytes,
}) {
  checkGuitarProFileSize(bytes);
  if (_startsWith(bytes, const [0x50, 0x4B, 0x03, 0x04])) {
    return _readZipScore(bytes, maxScoreBytes);
  }
  if (_startsWith(bytes, 'BCFZ'.codeUnits)) {
    return _readBcfsScore(_unpackBcfz(bytes, maxScoreBytes), maxScoreBytes);
  }
  if (_startsWith(bytes, 'BCFS'.codeUnits)) {
    return _readBcfsScore(Uint8List.fromList(bytes), maxScoreBytes);
  }
  if (bytes.length > 20 &&
      String.fromCharCodes(bytes.sublist(1, 19)) == 'FICHIER GUITAR PRO') {
    // The binary formats are read by `readGuitarProBinary` (through
    // `importGuitarProFile`), not unpacked into an XML score.
    throw const GuitarProImportException(
      'This is a binary Guitar Pro 3, 4 or 5 file (.gp3, .gp4, .gp5), which '
      'has no score.gpif inside; it is read by importGuitarProFile.',
    );
  }
  throw const GuitarProImportException(
    'This is not a Guitar Pro 6, 7 or 8 file (.gp or .gpx).',
  );
}

/// Throws [GuitarProImportException] when [bytes] is empty or over
/// [guitarProImportMaxBytes].
void checkGuitarProFileSize(List<int> bytes) {
  if (bytes.isEmpty) {
    throw const GuitarProImportException('This file is empty.');
  }
  if (bytes.length > guitarProImportMaxBytes) {
    throw const GuitarProImportException(
      'This file is too large to be a Guitar Pro file the Writer can import '
      '(over 32 MB).',
    );
  }
}

bool _startsWith(List<int> bytes, List<int> prefix) {
  if (bytes.length < prefix.length) return false;
  for (var i = 0; i < prefix.length; i++) {
    if (bytes[i] != prefix[i]) return false;
  }
  return true;
}

GuitarProImportException _damaged() => const GuitarProImportException(
  'This Guitar Pro file is damaged or truncated and cannot be read.',
);

GuitarProImportException _tooLarge() => const GuitarProImportException(
  'This Guitar Pro score is too large to import.',
);

/// A memory output that refuses to grow past [cap] bytes, so unpacking a zip
/// entry whose header understates its real size stops at the cap instead of
/// filling memory.
class _CappedOutput extends OutputMemoryStream {
  _CappedOutput(this.cap) : super(size: OutputMemoryStream.defaultBufferSize);

  final int cap;

  void _room(int more) {
    if (length + more > cap) throw _tooLarge();
  }

  @override
  void writeByte(int value) {
    _room(1);
    super.writeByte(value);
  }

  @override
  void writeBytes(List<int> bytes, {int? length}) {
    _room(length ?? bytes.length);
    super.writeBytes(bytes, length: length);
  }

  @override
  void writeStream(InputStream stream) {
    _room(stream.length);
    super.writeStream(stream);
  }

  @override
  void writeBackReference(int distance, int count) {
    _room(count);
    super.writeBackReference(distance, count);
  }
}

Uint8List _readZipScore(List<int> bytes, int maxScoreBytes) {
  final Archive archive;
  try {
    archive = ZipDecoder().decodeBytes(bytes);
  } catch (_) {
    throw _damaged();
  }
  if (archive.files.isEmpty) throw _damaged();
  ArchiveFile? entry;
  for (final file in archive.files) {
    if (file.isFile && file.name.toLowerCase() == 'content/score.gpif') {
      entry = file;
      break;
    }
  }
  if (entry == null) {
    throw const GuitarProImportException(
      'This zip file is not a Guitar Pro file: it has no Content/score.gpif.',
    );
  }
  if (entry.size > maxScoreBytes) throw _tooLarge();
  try {
    // The header's size is only a claim: unpack into an output with a cap.
    final output = _CappedOutput(maxScoreBytes);
    entry.decompress(output);
    return Uint8List.fromList(output.getBytes());
  } on GuitarProImportException {
    rethrow;
  } catch (_) {
    throw _damaged();
  }
}

/// Unpacks the `BCFZ` stream of a `.gpx` file into its `BCFS` image.
Uint8List _unpackBcfz(List<int> bytes, int maxScoreBytes) {
  if (bytes.length < 9) throw _damaged();
  final expected =
      bytes[4] | (bytes[5] << 8) | (bytes[6] << 16) | (bytes[7] << 24);
  if (expected <= 0) throw _damaged();
  if (expected > maxScoreBytes) throw _tooLarge();
  final out = Uint8List(expected);
  var length = 0;
  var bit = 8 * 8; // bit position in [bytes], after the 8-byte header
  final endBit = bytes.length * 8;

  int readBit() {
    if (bit >= endBit) throw _damaged();
    final value = (bytes[bit >> 3] >> (7 - (bit & 7))) & 1;
    bit++;
    return value;
  }

  int readBitsFirstHigh(int count) {
    var value = 0;
    for (var i = 0; i < count; i++) {
      value = (value << 1) | readBit();
    }
    return value;
  }

  int readBitsFirstLow(int count) {
    var value = 0;
    for (var i = 0; i < count; i++) {
      value |= readBit() << i;
    }
    return value;
  }

  while (length < expected) {
    if (readBit() == 1) {
      final width = readBitsFirstHigh(4);
      final distance = readBitsFirstLow(width);
      final size = readBitsFirstLow(width);
      final from = length - distance;
      if (from < 0) throw _damaged();
      final count = distance < size ? distance : size;
      for (var i = 0; i < count && length < expected; i++) {
        out[length++] = out[from + i];
      }
    } else {
      final size = readBitsFirstLow(2);
      for (var i = 0; i < size && length < expected; i++) {
        out[length++] = readBitsFirstHigh(8);
      }
    }
  }
  return out;
}

const _sector = 0x1000;

/// The bytes of `score.gpif` in a `BCFS` [image].
Uint8List _readBcfsScore(Uint8List image, int maxScoreBytes) {
  if (image.length < 4 + _sector ||
      String.fromCharCodes(image.sublist(0, 4)) != 'BCFS') {
    throw _damaged();
  }
  final data = ByteData.sublistView(image, 4); // sectors count from here
  for (var at = _sector; at + _sector <= data.lengthInBytes; at += _sector) {
    if (data.getInt32(at, Endian.little) != 2) continue;
    final nameBytes = <int>[];
    for (var i = 0; i < 127; i++) {
      final unit = data.getUint8(at + 4 + i);
      if (unit == 0) break;
      nameBytes.add(unit);
    }
    if (String.fromCharCodes(nameBytes) != 'score.gpif') continue;
    final size = data.getInt32(at + 0x8C, Endian.little);
    if (size <= 0) throw _damaged();
    if (size > maxScoreBytes) throw _tooLarge();
    final out = Uint8List(size);
    var written = 0;
    for (var p = at + 0x94; p + 4 <= at + _sector && written < size; p += 4) {
      final sectorNumber = data.getInt32(p, Endian.little);
      if (sectorNumber <= 0) break;
      final from = sectorNumber * _sector;
      if (from + _sector > data.lengthInBytes) throw _damaged();
      final take = size - written < _sector ? size - written : _sector;
      out.setRange(
        written,
        written + take,
        data.buffer.asUint8List(data.offsetInBytes + from, take),
      );
      written += take;
    }
    if (written != size) throw _damaged();
    return out;
  }
  throw const GuitarProImportException(
    'This Guitar Pro 6 file has no score in it (no score.gpif).',
  );
}
