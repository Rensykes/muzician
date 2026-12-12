import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:muzician/schema/rules/guitar_pro_container_rules.dart';

import '../../support/guitar_pro_fixtures.dart';

void main() {
  const xml = '<?xml version="1.0"?><GPIF><Score/></GPIF>';

  Matcher refusedWith(String text) => throwsA(
    isA<GuitarProImportException>().having(
      (e) => e.message,
      'message',
      contains(text),
    ),
  );

  test('a .gp zip gives Content/score.gpif', () {
    expect(utf8.decode(readGuitarProScore(gpZip(xml))), xml);
  });

  test('a .gpx (BCFZ over BCFS) gives score.gpif among other files', () {
    expect(utf8.decode(readGuitarProScore(gpxFile(xml))), xml);
  });

  test('a BCFS image without BCFZ is read too', () {
    final image = bcfsImage({'score.gpif': utf8.encode(xml)});
    expect(utf8.decode(readGuitarProScore(image)), xml);
  });

  test('a score of many sectors, with long repeats, unpacks byte for byte', () {
    final body = StringBuffer('<GPIF>');
    for (var i = 0; i < 6000; i++) {
      body.write('<Note id="${i % 50}"><Fret>${i % 24}</Fret></Note>\n');
    }
    body.write('</GPIF>');
    final big = body.toString();
    expect(big.length, greaterThan(0x1000 * 8));
    final packed = gpxFile(big);
    expect(packed.length, lessThan(big.length), reason: 'it really packs');
    expect(utf8.decode(readGuitarProScore(packed)), big);
  });

  test('a file with a long score entry in a zip is read', () {
    final big = '<GPIF>${'<Beat/>' * 20000}</GPIF>';
    expect(utf8.decode(readGuitarProScore(gpZip(big))), big);
  });

  group('refusals', () {
    test('an empty file', () {
      expect(() => readGuitarProScore(const []), refusedWith('empty'));
    });

    test('a file that is not Guitar Pro', () {
      expect(
        () => readGuitarProScore(utf8.encode('hello, I am a text file')),
        refusedWith('not a Guitar Pro 6, 7 or 8 file'),
      );
    });

    test('a binary Guitar Pro 5 file is not unpacked as a score', () {
      final gp5 = Uint8List.fromList([
        24,
        ...'FICHIER GUITAR PRO v5.00'.codeUnits,
        ...List.filled(40, 0),
      ]);
      expect(
        () => readGuitarProScore(gp5),
        refusedWith('binary Guitar Pro 3, 4 or 5'),
      );
    });

    test('a zip without a score', () {
      expect(
        () => readGuitarProScore(gpZip(xml, entry: 'Content/other.xml')),
        refusedWith('no Content/score.gpif'),
      );
    });

    test('a damaged zip', () {
      final zip = gpZip(xml);
      final broken = Uint8List.fromList(zip.sublist(0, 20));
      expect(() => readGuitarProScore(broken), refusedWith('damaged'));
    });

    test('a truncated .gpx', () {
      final gpx = gpxFile(xml);
      expect(
        () => readGuitarProScore(gpx.sublist(0, gpx.length ~/ 2)),
        refusedWith('damaged'),
      );
      expect(
        () => readGuitarProScore(gpx.sublist(0, 6)),
        refusedWith('damaged'),
      );
    });

    test('a zip entry that understates its size is stopped at the cap', () {
      // 2 MB of XML whitespace packs to a few KB; both headers (central
      // directory and local) are patched to claim 100 bytes. What counts is
      // what is really unpacked.
      final zip = Uint8List.fromList(gpZip('<GPIF>${' ' * 2000000}</GPIF>'));
      final view = ByteData.sublistView(zip);
      var patched = 0;
      for (var i = 0; i + 30 < zip.length; i++) {
        if (zip[i] != 0x50 || zip[i + 1] != 0x4B) continue;
        if (zip[i + 2] == 0x01 && zip[i + 3] == 0x02) {
          view.setUint32(i + 24, 100, Endian.little);
          patched++;
        } else if (zip[i + 2] == 0x03 && zip[i + 3] == 0x04) {
          view.setUint32(i + 22, 100, Endian.little);
          patched++;
        }
      }
      expect(patched, 4, reason: 'two entries, a local and a central header');
      const cap = 100 * 1024;
      expect(
        () => readGuitarProScore(zip, maxScoreBytes: cap),
        refusedWith('too large'),
      );
      // The same file under a cap that fits is read in full.
      expect(
        readGuitarProScore(zip, maxScoreBytes: 3000000).length,
        2000000 + '<GPIF></GPIF>'.length,
      );
    });

    test('a zip entry whose real size is over the cap is refused', () {
      final zip = gpZip('<GPIF>${' ' * 300000}</GPIF>');
      expect(
        () => readGuitarProScore(zip, maxScoreBytes: 100 * 1024),
        refusedWith('too large'),
      );
    });

    test('a BCFS entry over the cap is refused', () {
      final gpx = gpxFile('<GPIF>${'<a/>' * 40000}</GPIF>');
      expect(
        () => readGuitarProScore(gpx, maxScoreBytes: 50 * 1024),
        refusedWith('too large'),
      );
    });

    test('a .gpx that announces an absurd length', () {
      final gpx = Uint8List.fromList(gpxFile(xml));
      ByteData.sublistView(gpx).setInt32(4, 0x7FFFFFF0, Endian.little);
      expect(() => readGuitarProScore(gpx), refusedWith('too large'));
    });

    test('a .gpx whose copy points before the start', () {
      // A copy instruction as the very first thing: flag 1, width 4, distance
      // 5, size 5.
      final bits =
          '1'
          '0100'
          '1010'
          '1010';
      final bytes = Uint8List(2);
      for (var i = 0; i < bits.length; i++) {
        if (bits[i] == '1') bytes[i >> 3] |= 0x80 >> (i & 7);
      }
      final file = Uint8List.fromList([
        ...'BCFZ'.codeUnits,
        0x10,
        0,
        0,
        0,
        ...bytes,
      ]);
      expect(() => readGuitarProScore(file), refusedWith('damaged'));
    });

    test('a BCFS image with no score', () {
      final image = bcfsImage({'misc.xml': utf8.encode('<a/>')});
      expect(() => readGuitarProScore(image), refusedWith('no score.gpif'));
    });
  });
}
