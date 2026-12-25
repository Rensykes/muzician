import 'package:flutter_test/flutter_test.dart';
import 'package:muzician/models/fretboard.dart';
import 'package:muzician/schema/rules/fretboard_rules.dart';
import 'package:muzician/schema/rules/muzician_exchange_import_rules.dart';

/// Open strings, low to high.
List<int> _midi(TuningName name) =>
    tunings[name]!.strings.reversed.map((s) => s.midiNote).toList();

void main() {
  test('every tuning has a valid preset under its own name', () {
    expect(tunings.keys, unorderedEquals(TuningName.values));
    for (final MapEntry(key: name, value: tuning) in tunings.entries) {
      expect(tuning.name, name);
      expect(validateTuning(tuning).errors, isEmpty, reason: name.name);
      expect(tuning.strings.map((s) => s.stringNumber), [
        1,
        2,
        3,
        4,
        5,
        6,
      ], reason: name.name);
      final midi = _midi(name);
      expect(midi, [...midi]..sort(), reason: name.name);
    }
  });

  test('string labels name the pitch they sound', () {
    const pitchClass = {
      'C': 0, 'C#': 1, 'Db': 1, 'D': 2, 'D#': 3, 'Eb': 3, 'E': 4, 'F': 5, //
      'F#': 6, 'Gb': 6, 'G': 7, 'G#': 8, 'Ab': 8, 'A': 9, 'A#': 10, 'Bb': 10,
      'B': 11,
    };
    for (final tuning in tunings.values) {
      for (final string in tuning.strings) {
        final match = RegExp(r'^([A-G][#b]?)(\d)$').firstMatch(string.note)!;
        expect(
          pitchClass[match[1]]! + (int.parse(match[2]!) + 1) * 12,
          string.midiNote,
          reason: '${tuning.displayName} string ${string.stringNumber}',
        );
      }
    }
  });

  // An import picks the preset by its open strings, so two presets with the
  // same strings would make the choice depend on their order.
  test('no two presets share their open strings or their title', () {
    expect({
      for (final name in TuningName.values) _midi(name).join(','),
    }, hasLength(TuningName.values.length));
    expect({
      for (final tuning in tunings.values) tuning.displayName,
    }, hasLength(TuningName.values.length));
    for (final name in TuningName.values) {
      expect(muzicianExchangeTuning(_midi(name)), name);
    }
  });

  test('groups follow the structure of the strings', () {
    List<int> steps(List<int> midi) => [
      for (var i = 1; i < midi.length; i++) midi[i] - midi[i - 1],
    ];
    Iterable<TuningName> group(TuningCategory category) =>
        tunings.values.where((t) => t.category == category).map((t) => t.name);

    for (final name in group(TuningCategory.standard)) {
      expect(steps(_midi(name)), [5, 5, 5, 4, 5], reason: name.name);
    }
    for (final name in group(TuningCategory.drop)) {
      expect(
        steps(_midi(name)),
        name == TuningName.doubleDropD ? [7, 5, 5, 4, 3] : [7, 5, 5, 4, 5],
        reason: name.name,
      );
    }
    for (final name in group(TuningCategory.open)) {
      expect(
        _midi(name).map((m) => m % 12).toSet(),
        hasLength(3),
        reason: '${name.name} rings one triad',
      );
    }
    for (final category in TuningCategory.values) {
      expect(group(category).length, greaterThan(1));
    }
  });

  test('names stored in existing Saves stay available', () {
    expect(
      TuningName.values.map((t) => t.name),
      containsAll([
        'standard', 'dropD', 'ebStandard', 'dStandard', 'dropC', 'dropB', //
        'openD', 'openG', 'dadgad', 'facgce',
      ]),
    );
  });
}
