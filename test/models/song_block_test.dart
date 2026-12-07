import 'package:flutter_test/flutter_test.dart';
import 'package:muzician/models/songwriter.dart';

void main() {
  test('save-reference block round-trips', () {
    const b = SongBlock(id: 'b1', startBar: 0, spanBars: 4, saveId: 'save-123');
    final back = SongBlock.fromJson(b.toJson());
    expect(back.id, 'b1');
    expect(back.spanBars, 4);
    expect(back.saveId, 'save-123');
    expect(back.embedded, isNull);
    expect(back.romanNumeral, isNull);
    expect(back.endBar, 4);
  });

  test('harmony block carries chord extras', () {
    const b = SongBlock(
      id: 'h1',
      startBar: 0,
      spanBars: 2,
      chordSymbol: 'Cmaj7',
      chordQuality: 'maj7',
      chordRootPc: 0,
      chordNotes: ['C', 'E', 'G', 'B'],
      romanNumeral: 'I',
    );
    final back = SongBlock.fromJson(b.toJson());
    expect(back.chordSymbol, 'Cmaj7');
    expect(back.chordNotes, ['C', 'E', 'G', 'B']);
    expect(back.romanNumeral, 'I');
  });

  test('sub-bar chord segments round-trip and clear with the chord data', () {
    const b = SongBlock(
      id: 'h2',
      startBar: 0,
      spanBars: 1,
      chordSymbol: 'AbMaj9',
      chordNotes: ['Ab', 'C', 'Eb'],
      romanNumeral: 'IVmaj9',
      chordSegments: [
        ChordSegment(
          id: 'seg1',
          startTick: 0,
          spanTicks: 8,
          chordSymbol: 'AbMaj9',
          chordQuality: 'maj9',
          chordRootPc: 8,
          chordNotes: ['Ab', 'C', 'Eb'],
          romanNumeral: 'IVmaj9',
          midiNotes: [44, 48, 51],
        ),
        ChordSegment(
          id: 'seg2',
          startTick: 8,
          spanTicks: 8,
          chordSymbol: 'Fsus13/Bb',
          romanNumeral: 'Vadd11',
          librarySaveIds: ['fretboard-save', 'piano-save'],
        ),
      ],
    );

    final back = SongBlock.fromJson(b.toJson());
    expect(back.chordSegments, hasLength(2));
    expect(back.chordSegments.first.chordSymbol, 'AbMaj9');
    expect(back.chordSegments.first.midiNotes, [44, 48, 51]);
    expect(back.chordSegments.last.startTick, 8);
    expect(back.chordSegments.last.midiNotes, isEmpty);
    expect(back.chordSegments.last.librarySaveIds, [
      'fretboard-save',
      'piano-save',
    ]);
    expect(back.chordSegments.first.librarySaveIds, isEmpty);
    expect(b.toJson()['chordSegments'][0].containsKey('librarySaveIds'), false);

    expect(back.copyWith(startBar: 2).chordSegments, hasLength(2));
    expect(back.copyWith(clearChordData: true).chordSegments, isEmpty);
    expect(back.copyWith(clearChordSegments: true).chordSegments, isEmpty);
  });

  test('a block without segments keeps the whole-bar behaviour', () {
    const b = SongBlock(id: 'h3', startBar: 0, spanBars: 1);
    final back = SongBlock.fromJson(b.toJson());
    expect(back.chordSegments, isEmpty);
    expect(b.toJson().containsKey('chordSegments'), isFalse);
  });
}
