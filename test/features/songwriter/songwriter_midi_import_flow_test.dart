import 'dart:typed_data';

import 'package:dart_midi_pro/dart_midi_pro.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:muzician/features/songwriter/songwriter_import_flow.dart';
import 'package:muzician/features/songwriter/songwriter_screen_sheet.dart';
import 'package:muzician/models/save_system.dart';
import 'package:muzician/models/songwriter.dart';
import 'package:muzician/store/save_system_store.dart';
import 'package:muzician/store/songwriter_store.dart';
import 'package:muzician/store/writer_save_sync_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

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

/// A 2-bar song (120 BPM, then 60: 90 BPM on average) with a melody and a kick, 2/4, in D minor, with a
/// tempo change and an off-grid note so the summary has losses to list.
Uint8List _song() {
  MidiEvent on(int delta, int pitch, {int channel = 0}) => NoteOnEvent()
    ..deltaTime = delta
    ..noteNumber = pitch
    ..channel = channel
    ..velocity = 80;
  MidiEvent off(int delta, int pitch, {int channel = 0}) => NoteOffEvent()
    ..deltaTime = delta
    ..noteNumber = pitch
    ..channel = channel;
  final conductor = <MidiEvent>[
    SetTempoEvent()
      ..deltaTime = 0
      ..microsecondsPerBeat = 500000, // 120 BPM
    SetTempoEvent()
      ..deltaTime = 960
      ..microsecondsPerBeat = 1000000, // 60 BPM
    TimeSignatureEvent()
      ..deltaTime = 0
      ..numerator = 2
      ..denominator = 4,
    KeySignatureEvent()
      ..deltaTime = 0
      ..key = -1
      ..scale = 1,
    EndOfTrackEvent()..deltaTime = 0,
  ];
  final lead = <MidiEvent>[
    TrackNameEvent()
      ..deltaTime = 0
      ..text = 'Lead',
    on(0, 62),
    off(480, 62),
    on(0, 64),
    off(160, 64), // a triplet eighth: off the grid
    on(320, 65),
    off(480, 65),
    EndOfTrackEvent()..deltaTime = 0,
  ];
  final drums = <MidiEvent>[
    on(0, 36, channel: 9),
    off(120, 36, channel: 9),
    on(840, 36, channel: 9),
    off(120, 36, channel: 9),
    EndOfTrackEvent()..deltaTime = 0,
  ];
  return Uint8List.fromList(
    MidiWriter().writeMidiToBuffer(
      MidiFile([
        conductor,
        lead,
        drums,
      ], MidiHeader(format: 1, numTracks: 3, ticksPerBeat: 480)),
    ),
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

  testWidgets('Import opens a .mid as a project and lists what was lost', (
    tester,
  ) async {
    final picker = _Picker('My_demo song.mid', _song());
    final container = await pumpWriter(tester, picker);

    await tapImportAndWaitFor(
      tester,
      find.byKey(const Key('writerMidiImportSummary')),
    );

    expect(picker.lastAllowedExtensions, containsAll(['json', 'mid', 'midi']));
    expect(find.text('Imported “My demo song”'), findsOneWidget);
    final summary = find.byKey(const Key('writerMidiImportSummary'));
    String textOf(Finder f) => tester
        .widgetList<Text>(find.descendant(of: f, matching: find.byType(Text)))
        .map((t) => t.data)
        .join('\n');
    final shown = textOf(summary);
    expect(
      shown,
      contains(
        '5 of the file\'s 5 notes imported, in 2 lanes, 2 bars over 1 section.',
      ),
    );
    expect(shown, contains('tempo 1 time'));
    expect(
      shown,
      contains(
        '1 of the file\'s 5 notes (drums included) started or ended between Writer grid steps',
      ),
    );
    expect(shown, contains('No chords were detected'));
    expect(shown, contains('Velocity, pitch bend'));

    final saveState = container.read(saveSystemProvider);
    final folder = saveState.folders.singleWhere(
      (f) => f.id == saveState.selectedProjectId,
    );
    expect(folder.kind, SaveFolderKind.project);
    expect(folder.name, 'My demo song');
    expect(folder.projectConfig?.tempo, 90);
    expect(folder.projectConfig?.beatsPerBar, 2);
    expect(folder.projectConfig?.keyRootPc, 2);
    expect(folder.projectConfig?.keyScaleName, 'minor');

    final writer = container.read(songwriterProvider);
    expect(writer.sections, hasLength(1));
    expect(writer.sections.single.lanes.map((l) => l.kind), [
      SongLaneKind.melody,
      SongLaneKind.drum,
    ]);
    expect(writer.melodyPatterns.single.notes, hasLength(3));
    expect(writer.drumPatterns, hasLength(1));

    await tester.tap(find.byKey(const Key('writerMidiImportSummaryOk')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('writerMidiImportSummary')), findsNothing);
  });

  testWidgets('a corrupt .mid is refused and the project stays untouched', (
    tester,
  ) async {
    final corrupt = Uint8List.fromList(_song().sublist(0, 30));
    final container = await pumpWriter(tester, _Picker('broken.mid', corrupt));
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

  testWidgets('a text file named .mid is refused as not MIDI', (tester) async {
    final container = await pumpWriter(
      tester,
      _Picker('notes.mid', Uint8List.fromList('hello'.codeUnits)),
    );
    final before = container.read(saveSystemProvider);

    await tapImportAndWaitFor(tester, find.text('Could not import this file'));

    expect(find.textContaining('not a Standard MIDI file'), findsOneWidget);
    expect(
      container.read(saveSystemProvider).folders.length,
      before.folders.length,
    );
  });

  testWidgets('a picked file with no bytes is reported as unreadable', (
    tester,
  ) async {
    // withData did not deliver the file (a platform that gives only a path).
    final container = await pumpWriter(tester, _Picker('song.mid', null));
    final before = container.read(saveSystemProvider);

    await tapImportAndWaitFor(tester, find.text('Could not import this file'));

    expect(find.text('The selected file could not be read.'), findsOneWidget);
    expect(find.text('Your current project is unchanged.'), findsOneWidget);
    await tester.tap(find.byKey(const Key('writerImportErrorOk')));
    await tester.pumpAndSettle();
    final after = container.read(saveSystemProvider);
    expect(after.selectedProjectId, before.selectedProjectId);
    expect(after.folders.length, before.folders.length);
    expect(container.read(songwriterProvider).sections, isEmpty);
  });

  test('the reader is chosen by extension, then by the MThd header', () {
    final midi = _song();
    final json = Uint8List.fromList('{"format":"muzician-exchange"}'.codeUnits);
    expect(isMidiImportFile('a.MID', json), isTrue);
    expect(isMidiImportFile('a.midi', json), isTrue);
    expect(isMidiImportFile('a.muzician.json', midi), isFalse);
    expect(isMidiImportFile('download', midi), isTrue);
    expect(isMidiImportFile('download', json), isFalse);
  });

  test('a project name comes from the file name', () {
    expect(midiImportProjectName('Bach_BWV 846.mid'), 'Bach BWV 846');
    expect(midiImportProjectName('.mid'), 'Imported MIDI');
    expect(midiImportProjectName('x.MIDI'), 'x');
  });
}
