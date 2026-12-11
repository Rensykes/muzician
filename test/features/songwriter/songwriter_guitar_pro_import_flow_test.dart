import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:muzician/features/songwriter/songwriter_import_flow.dart';
import 'package:muzician/features/songwriter/songwriter_screen_sheet.dart';
import 'package:muzician/models/fretboard.dart';
import 'package:muzician/models/harmony_lane_instrument.dart';
import 'package:muzician/models/save_system.dart';
import 'package:muzician/store/fretboard_store.dart';
import 'package:muzician/store/save_system_store.dart';
import 'package:muzician/store/songwriter_store.dart';
import 'package:muzician/store/writer_save_sync_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/guitar_pro_fixtures.dart';

class _MemoryStorage implements WriterSaveSyncStorage {
  final values = <String, String>{};

  @override
  Future<String?> read(String key) async => values[key];

  @override
  Future<bool> write(String key, String value) async {
    values[key] = value;
    return true;
  }

  @override
  Future<bool> remove(String key) async {
    values.remove(key);
    return true;
  }
}

/// Picks one in-memory file, as the system file picker would.
class _Picker extends FilePicker {
  _Picker(this.name, this.bytes);

  final String name;
  final Uint8List? bytes;
  List<String>? lastAllowedExtensions;

  @override
  Future<FilePickerResult?> pickFiles({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    bool allowCompression = true,
    int compressionQuality = 30,
    bool allowMultiple = false,
    bool withData = false,
    bool withReadStream = false,
    bool lockParentWindow = false,
    bool readSequential = false,
  }) async {
    lastAllowedExtensions = allowedExtensions;
    expect(withData, isTrue, reason: 'web needs the bytes in memory');
    return FilePickerResult([
      PlatformFile(name: name, size: bytes?.length ?? 0, bytes: bytes),
    ]);
  }
}

const _dStandard = [38, 43, 48, 53, 57, 62];

/// A 2-bar song in D standard: a guitar on string and fret, a voice that has
/// only pitches (as in a GP 6 file), and a tempo change, so the summary has
/// something to say about both.
String _song() {
  FxBeat q(FxNote n) => FxBeat([n]);
  return gpif(
    gp6: true,
    tempos: const [FxTempo(0, 120), FxTempo(1, 60)],
    masterBars: const [
      FxMasterBar(sharps: 2, time: '4/4'),
      FxMasterBar(sharps: 2),
    ],
    tracks: [
      FxTrack(
        'Rhythm',
        [
          FxBar.of([
            q(const FxNote.tab6(0, 0)),
            q(const FxNote.tab6(1, 2)),
            q(const FxNote.tab6(5, 3)),
            q(const FxNote.tab6(5, 0)),
          ]),
          FxBar.of([q(const FxNote.tab6(2, 4))]),
        ],
        tuning: _dStandard,
        program: 29,
      ),
      FxTrack('Voice', [
        FxBar.of([q(const FxNote.pitch6(5, 2)), q(const FxNote.pitch6(5, 4))]),
        FxBar.of([q(const FxNote.pitch6(5, 6))]),
      ], program: 54),
    ],
  );
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<ProviderContainer> pumpWriter(
    WidgetTester tester,
    FilePicker picker,
  ) async {
    FilePicker.platform = picker;
    final container = ProviderContainer(
      overrides: [
        writerSaveSyncStorageProvider.overrideWithValue(_MemoryStorage()),
      ],
    );
    addTearDown(container.dispose);
    final saves = container.read(saveSystemProvider.notifier);
    saves.selectProject(saves.ensureDumpFolder());
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: Scaffold(body: SongwriterScreenSheet())),
      ),
    );
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pumpAndSettle();
    return container;
  }

  Future<void> tapImportAndWaitFor(WidgetTester tester, Finder finder) async {
    await tester.tap(find.byKey(const Key('writerMenuButton')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('writerMenuTile_import')));
    for (var attempt = 0; attempt < 30; attempt++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump(const Duration(milliseconds: 100));
      if (finder.evaluate().isNotEmpty) return;
    }
    fail('Timed out waiting for $finder.');
  }

  String textOf(WidgetTester tester, Finder f) => tester
      .widgetList<Text>(find.descendant(of: f, matching: find.byType(Text)))
      .map((t) => t.data)
      .join('\n');

  testWidgets('Import opens a .gpx with string and fret, and lists the rest', (
    tester,
  ) async {
    final picker = _Picker('My_demo tab.gpx', gpxFile(_song()));
    final container = await pumpWriter(tester, picker);
    expect(
      container.read(fretboardProvider).currentTuning,
      TuningName.standard,
    );

    await tapImportAndWaitFor(
      tester,
      find.byKey(const Key('writerImportSummary')),
    );

    expect(
      picker.lastAllowedExtensions,
      containsAll(['json', 'mid', 'midi', 'gp', 'gpx']),
    );
    expect(find.text('Imported “My demo tab”'), findsOneWidget);
    final shown = textOf(tester, find.byKey(const Key('writerImportSummary')));
    expect(
      shown,
      contains(
        '8 of the file\'s 8 notes imported, in 2 lanes, 2 bars over 1 section. '
        '5 keep their string and fret.',
      ),
    );
    expect(
      shown,
      contains('The Fretboard tuning was changed from EADGBE to D Standard'),
      reason: 'the dialog says it changed the Fretboard',
    );
    expect(shown, contains('Restore EADGBE'));
    // What is kept is listed apart from what is lost.
    final carried = shown.indexOf('How it came across:');
    final lost = shown.indexOf('Not carried over:');
    expect(carried, greaterThan(-1));
    expect(lost, greaterThan(carried));
    expect(
      shown.indexOf('3 notes have no string and fret'),
      inExclusiveRange(carried, lost),
      reason: 'notes kept by pitch are not a loss',
    );
    expect(shown.indexOf('tempo 1 time'), greaterThan(lost));
    expect(find.byKey(const Key('writerImportRestoreTuning')), findsOneWidget);
    expect(shown, contains('3 notes have no string and fret in the file'));
    expect(shown, contains('exact pitch'));
    expect(
      shown,
      contains('The file starts at 120 BPM and changes tempo 1 time'),
    );
    expect(shown, contains('No chords were detected'));

    // The Fretboard follows the file's guitar tuning: D standard.
    expect(
      container.read(fretboardProvider).currentTuning,
      TuningName.dStandard,
    );

    final saveState = container.read(saveSystemProvider);
    final folder = saveState.folders.singleWhere(
      (f) => f.id == saveState.selectedProjectId,
    );
    expect(folder.kind, SaveFolderKind.project);
    expect(folder.name, 'My demo tab');
    expect(folder.projectConfig?.tempo, 80);
    expect(folder.projectConfig?.keyRootPc, 2); // two sharps: D major
    expect(folder.projectConfig?.keyScaleName, 'major');

    final writer = container.read(songwriterProvider);
    expect(writer.sections, hasLength(1));
    expect(writer.sections.single.lanes.map((l) => l.label), [
      'Rhythm',
      'Voice',
    ]);
    // Playing the Rhythm lane on the Fretboard shows the original string/fret.
    final rhythm = writer.melodyPatterns.firstWhere((p) => p.name == 'Rhythm');
    final performance = writer.melodyPerformancesByPatternId[rhythm.id]!;
    expect(performance.instrument, HarmonyLaneInstrument.fretboard);
    final byStart = {
      for (final note in rhythm.notes)
        note.startTick: performance.fretboardPositionsByNoteId[note.id]!,
    };
    expect(
      [for (final p in byStart.values) (p.stringIndex, p.fret)],
      [(5, 0), (4, 2), (0, 3), (0, 0), (3, 4)],
    );
    final voice = writer.melodyPatterns.firstWhere((p) => p.name == 'Voice');
    expect(writer.melodyPerformancesByPatternId.containsKey(voice.id), isFalse);
    expect([for (final n in voice.notes) n.midiNote], [62, 64, 66]);

    await tester.tap(find.byKey(const Key('writerImportSummaryOk')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('writerImportSummary')), findsNothing);
  });

  testWidgets('Restore puts the previous Fretboard tuning back', (
    tester,
  ) async {
    final container = await pumpWriter(
      tester,
      _Picker('tab.gpx', gpxFile(_song())),
    );
    container.read(fretboardProvider.notifier).setTuning(TuningName.dropD);

    await tapImportAndWaitFor(
      tester,
      find.byKey(const Key('writerImportSummary')),
    );
    expect(
      container.read(fretboardProvider).currentTuning,
      TuningName.dStandard,
    );
    expect(find.text('Restore Drop D'), findsOneWidget);

    await tester.tap(find.byKey(const Key('writerImportRestoreTuning')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('writerImportSummary')), findsNothing);
    expect(container.read(fretboardProvider).currentTuning, TuningName.dropD);
    // The project keeps its strings and frets: only the Fretboard setting moved.
    final writer = container.read(songwriterProvider);
    final rhythm = writer.melodyPatterns.firstWhere((p) => p.name == 'Rhythm');
    expect(
      writer
          .melodyPerformancesByPatternId[rhythm.id]!
          .fretboardPositionsByNoteId,
      hasLength(5),
    );
  });

  testWidgets('a .gp file is read by its extension too', (tester) async {
    final gp7 = gpif(
      masterBars: const [FxMasterBar()],
      tracks: [
        FxTrack(
          'Lead',
          [
            FxBar.of([
              FxBeat([FxNote.tab(5, 0, midi: 64)]),
            ]),
          ],
          tuning: const [40, 45, 50, 55, 59, 64],
          program: 25,
        ),
      ],
    );
    final container = await pumpWriter(tester, _Picker('x.gp', gpZip(gp7)));

    await tapImportAndWaitFor(
      tester,
      find.byKey(const Key('writerImportSummary')),
    );

    expect(find.text('Imported “x”'), findsOneWidget);
    // The tuning did not change, so there is nothing to restore or announce.
    expect(find.byKey(const Key('writerImportRestoreTuning')), findsNothing);
    expect(find.textContaining('tuning was changed'), findsNothing);
    expect(container.read(songwriterProvider).melodyPatterns, hasLength(1));
    expect(
      container.read(fretboardProvider).currentTuning,
      TuningName.standard,
    );
  });

  testWidgets('a Guitar Pro 5 file is refused with what to do instead', (
    tester,
  ) async {
    final gp5 = Uint8List.fromList([
      24,
      ...'FICHIER GUITAR PRO v5.00'.codeUnits,
      ...List.filled(60, 0),
    ]);
    final container = await pumpWriter(tester, _Picker('old.gp5', gp5));
    final before = container.read(saveSystemProvider);

    await tapImportAndWaitFor(tester, find.text('Could not import this file'));

    expect(find.textContaining('Guitar Pro 3, 4 or 5'), findsOneWidget);
    expect(find.textContaining('save it as .gp'), findsOneWidget);
    expect(find.text('Your current project is unchanged.'), findsOneWidget);
    await tester.tap(find.byKey(const Key('writerImportErrorOk')));
    await tester.pumpAndSettle();
    final after = container.read(saveSystemProvider);
    expect(after.selectedProjectId, before.selectedProjectId);
    expect(after.folders.length, before.folders.length);
    expect(container.read(songwriterProvider).sections, isEmpty);
    expect(
      container.read(fretboardProvider).currentTuning,
      TuningName.standard,
    );
  });

  testWidgets('a damaged .gpx is refused and the project stays untouched', (
    tester,
  ) async {
    final gpx = gpxFile(_song());
    final container = await pumpWriter(
      tester,
      _Picker(
        'broken.gpx',
        Uint8List.fromList(gpx.sublist(0, gpx.length ~/ 2)),
      ),
    );
    final before = container.read(saveSystemProvider);

    await tapImportAndWaitFor(tester, find.text('Could not import this file'));

    expect(find.textContaining('damaged or truncated'), findsOneWidget);
    expect(find.text('Your current project is unchanged.'), findsOneWidget);
    await tester.tap(find.byKey(const Key('writerImportErrorOk')));
    await tester.pumpAndSettle();
    final after = container.read(saveSystemProvider);
    expect(after.selectedProjectId, before.selectedProjectId);
    expect(after.folders.length, before.folders.length);
    expect(container.read(songwriterProvider).sections, isEmpty);
  });

  test('the reader is chosen by extension, then by the container header', () {
    final gpx = gpxFile(_song());
    final json = Uint8List.fromList('{"format":"muzician-exchange"}'.codeUnits);
    for (final name in ['a.gp', 'a.GPX', 'a.gp3', 'a.gp4', 'a.gp5']) {
      expect(isGuitarProImportFile(name, json), isTrue, reason: name);
    }
    expect(isGuitarProImportFile('a.muzician.json', gpx), isFalse);
    expect(isGuitarProImportFile('a.mid', gpx), isFalse);
    expect(isGuitarProImportFile('download', gpx), isTrue);
    expect(isGuitarProImportFile('download', json), isFalse);
    expect(isMidiImportFile('a.gpx', gpx), isFalse);
  });

  test('a project name comes from the file name', () {
    expect(
      guitarProImportProjectName('Nightwish_The crow.gpx'),
      'Nightwish The crow',
    );
    expect(guitarProImportProjectName('.gp'), 'Imported Guitar Pro');
    expect(guitarProImportProjectName('x.GP5'), 'x');
  });
}
