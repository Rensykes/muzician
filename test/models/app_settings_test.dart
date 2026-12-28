import 'package:flutter_test/flutter_test.dart';
import 'package:muzician/models/app_theme_variant.dart';
import 'package:muzician/models/guitar_sound.dart';
import 'package:muzician/models/save_system.dart';
import 'package:muzician/utils/note_utils.dart' show NoteSpelling;

void main() {
  test('guitar tone defaults to clean and both sounds round-trip', () {
    expect(const AppSettings().guitarTone, GuitarTone.clean);
    for (final tone in GuitarTone.values) {
      final settings = const AppSettings(noteVolume: 0.35)
          .copyWith(guitarTone: tone);
      final restored = AppSettings.fromJson(settings.toJson());
      expect(restored.guitarTone, tone);
      expect(restored.noteVolume, 0.35);
      expect(restored.copyWith(noteVolume: 0.7).guitarTone, tone);
    }
  });

  test('old or invalid guitar tone settings retain other preferences', () {
    for (final raw in [null, 'acoustic', 2]) {
      final restored = AppSettings.fromJson({
        'guitarTone': ?raw,
        'noteVolume': 0.35,
        'noteSpelling': 'flats',
      });
      expect(restored.guitarTone, GuitarTone.clean);
      expect(restored.noteVolume, 0.35);
      expect(restored.noteSpelling, NoteSpelling.flats);
    }
  });

  test('theme variant defaults to Lime and both options round-trip', () {
    expect(const AppSettings().themeVariant, AppThemeVariant.flowLime);

    for (final variant in AppThemeVariant.values) {
      final restored = AppSettings.fromJson(
        const AppSettings().copyWith(themeVariant: variant).toJson(),
      );
      expect(restored.themeVariant, variant);
    }
  });

  test('missing, unknown or invalid theme variants become Lime', () {
    final cases = <Map<String, dynamic>>[
      {'noteVolume': 0.4},
      {'themeVariant': 'unknown', 'noteVolume': 0.7},
      {'themeVariant': 2, 'noteVolume': 0.35},
    ];

    for (final json in cases) {
      final restored = AppSettings.fromJson(json);
      expect(restored.themeVariant, AppThemeVariant.flowLime);
      expect(restored.noteVolume, json['noteVolume']);
    }
  });

  test('retired theme variants stay Mint', () {
    for (final name in ['studio', 'studioMuzician']) {
      final restored = AppSettings.fromJson({'themeVariant': name});
      expect(restored.themeVariant, AppThemeVariant.flowMint);
    }
  });

  test('copyWith changes theme while preserving other settings', () {
    const original = AppSettings(
      noteVolume: 0.35,
      noteSpelling: NoteSpelling.flats,
    );

    final updated = original.copyWith(themeVariant: AppThemeVariant.flowLime);

    expect(updated.themeVariant, AppThemeVariant.flowLime);
    expect(updated.noteVolume, 0.35);
    expect(updated.noteSpelling, NoteSpelling.flats);
  });

  test('note spelling defaults to sharps and round-trips', () {
    const defaults = AppSettings();
    expect(defaults.noteSpelling, NoteSpelling.sharps);

    final restored = AppSettings.fromJson(
      defaults.copyWith(noteSpelling: NoteSpelling.flats).toJson(),
    );
    expect(restored.noteSpelling, NoteSpelling.flats);
  });

  test('missing or unknown spelling falls back to sharps', () {
    expect(AppSettings.fromJson(const {}).noteSpelling, NoteSpelling.sharps);
    expect(
      AppSettings.fromJson(const {'noteSpelling': 'doubleAccidentals'})
          .noteSpelling,
      NoteSpelling.sharps,
    );
  });

  test('last content workspace defaults to Writer and round-trips', () {
    const defaults = AppSettings();
    expect(defaults.lastContentWorkspace, isNull);

    final restored = AppSettings.fromJson(
      defaults.copyWith(lastContentWorkspace: () => 'piano').toJson(),
    );
    expect(restored.lastContentWorkspace, 'piano');
  });

  test('record-monitor fields default OFF', () {
    const s = AppSettings();
    expect(s.recordMonitorBacking, isFalse);
    expect(s.recordMonitorMetronome, isFalse);
    expect(s.recordCountIn, isFalse);
  });

  test('record-monitor fields survive json round-trip', () {
    const s = AppSettings(
      recordMonitorBacking: true,
      recordMonitorMetronome: true,
      recordCountIn: true,
    );
    final back = AppSettings.fromJson(s.toJson());
    expect(back.recordMonitorBacking, isTrue);
    expect(back.recordMonitorMetronome, isTrue);
    expect(back.recordCountIn, isTrue);
  });

  test('legacy json without the fields defaults them OFF', () {
    final back = AppSettings.fromJson(const {'metronomeEnabled': true});
    expect(back.recordMonitorBacking, isFalse);
    expect(back.recordMonitorMetronome, isFalse);
    expect(back.recordCountIn, isFalse);
  });
}
