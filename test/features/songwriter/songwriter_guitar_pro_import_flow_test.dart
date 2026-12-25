import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:muzician/features/songwriter/songwriter_import_flow.dart';
import 'package:muzician/features/songwriter/songwriter_screen_sheet.dart';
import 'package:muzician/models/app_theme_variant.dart';
import 'package:muzician/models/fretboard.dart';
import 'package:muzician/models/harmony_lane_instrument.dart';
import 'package:muzician/models/project_config.dart';
import 'package:muzician/models/save_system.dart';
import 'package:muzician/models/songwriter.dart';
import 'package:muzician/schema/rules/guitar_pro_import_rules.dart';
import 'package:muzician/schema/rules/songwriter_play_along_rules.dart';
import 'package:muzician/store/fretboard_store.dart';
import 'package:muzician/store/save_system_store.dart';
import 'package:muzician/store/settings_store.dart';
import 'package:muzician/store/songwriter_playback_store.dart';
import 'package:muzician/store/songwriter_practice_store.dart';
import 'package:muzician/store/songwriter_store.dart';
import 'package:muzician/store/writer_save_sync_store.dart';
import 'package:muzician/theme/studio_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/guitar_pro_binary_fixtures.dart';
import '../../support/guitar_pro_fixtures.dart';

class _MemoryStorage implements WriterSaveSyncStorage {
  final values = <String, String>{};
  bool refuseJournal = false;

  @override
  Future<String?> read(String key) async => values[key];

  @override
  Future<bool> write(String key, String value) async {
    if (refuseJournal && key == writerSaveSyncJournalStorageKey) {
      return false;
    }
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
/// only pitches (as in a GP 6 file), and a tempo change, so the preview has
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

  final preview = find.byKey(const Key('writerGuitarProPreview'));
  final createWriter = find.text('Create & open Writer');
  final createPractice = find.text('Create & practice');

  void usePhoneView(WidgetTester tester) {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
  }

  Future<ProviderContainer> pumpWriter(
    WidgetTester tester,
    FilePicker picker, {
    Widget body = const SongwriterScreenSheet(),
  }) async {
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
        child: MaterialApp(
          theme: StudioTheme.data(AppThemeVariant.flowMint),
          home: Scaffold(body: body),
        ),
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
      if (finder.evaluate().isNotEmpty) {
        await tester.pumpAndSettle();
        return;
      }
    }
    fail('Timed out waiting for $finder.');
  }

  Future<void> tapVisible(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  /// Opens the full list of what came across and what did not.
  Future<void> openDetails(WidgetTester tester) =>
      tapVisible(tester, find.byKey(const Key('guitarProImportDetails')));

  String textOf(WidgetTester tester, Finder f) => tester
      .widgetList<Text>(find.descendant(of: f, matching: find.byType(Text)))
      .map((t) => t.data)
      .join('\n');

  for (final cancelAtPrompt in [false, true]) {
    testWidgets(
      'cancelling at ${cancelAtPrompt ? 'draft confirmation' : 'preview'} '
      'keeps the draft, tuning and practice choices',
      (tester) async {
        final container = await pumpWriter(
          tester,
          _Picker('tab.gpx', gpxFile(_song())),
        );
        final saves = container.read(saveSystemProvider.notifier);
        final id = saves.createProject('Draft', const ProjectConfig())!;
        saves.selectProject(id);
        container
            .read(songwriterProvider.notifier)
            .addSection(label: 'My verse', lengthBars: 4);
        container.read(songwriterStartTickProvider.notifier).setTick(16);
        await tester.pumpAndSettle();
        final before = container.read(saveSystemProvider);
        final draft = container.read(songwriterProvider).toJson();
        final practice = container.read(songwriterPracticeProvider);
        await tapImportAndWaitFor(tester, preview);
        expect(find.text('Changes in this Writer session'), findsNothing);
        await tapVisible(tester, find.text('Voice'));
        if (cancelAtPrompt) {
          await tapVisible(tester, createPractice);
          expect(
            find.byKey(const Key('writerProjectDispositionKeep')),
            findsOneWidget,
          );
          expect(
            find.byKey(const Key('writerProjectDispositionDiscard')),
            findsOneWidget,
          );
          await tapVisible(
            tester,
            find.byKey(const Key('writerProjectDispositionCancel')),
          );
        } else {
          await tapVisible(tester, find.text('Cancel'));
        }
        expect(preview, findsNothing);
        expect(container.read(saveSystemProvider).folders, before.folders);
        expect(container.read(saveSystemProvider).selectedProjectId, id);
        expect(container.read(songwriterProvider).toJson(), draft);
        expect(
          container.read(fretboardProvider).currentTuning,
          TuningName.standard,
        );
        expect(container.read(songwriterPracticeProvider), same(practice));
        expect(container.read(songwriterStartTickProvider), 16);
      },
    );
  }

  testWidgets('failed project creation never retunes or starts practice', (
    tester,
  ) async {
    final container = await pumpWriter(
      tester,
      _Picker('tab.gpx', gpxFile(_song())),
    );
    final practice = container.read(songwriterPracticeProvider);
    final before = container.read(saveSystemProvider);
    await tapImportAndWaitFor(tester, preview);
    final storage =
        container.read(writerSaveSyncStorageProvider) as _MemoryStorage;
    storage.refuseJournal = true;
    await tapVisible(tester, createPractice);
    expect(find.text('Could not create Writer project'), findsOneWidget);
    expect(container.read(saveSystemProvider).folders, before.folders);
    expect(container.read(songwriterProvider).sections, isEmpty);
    expect(container.read(songwriterPracticeProvider), same(practice));
    expect(
      container.read(fretboardProvider).currentTuning,
      TuningName.standard,
    );
  });

  testWidgets(
    'starts the chosen section after repeats and follows drums by kind',
    (tester) async {
      FxBar bar(int midi) => FxBar.of([
        FxBeat([FxNote(midi: midi)]),
      ]);
      final song = gpif(
        masterBars: const [
          FxMasterBar(marker: 'Intro', repeatStart: true, repeatEnd: true),
          FxMasterBar(marker: 'Bridge'),
        ],
        tracks: [
          FxTrack('Keys', [bar(60), bar(65)], program: 0),
          FxTrack('Kit', [bar(36), bar(38)], drumKit: true),
        ],
      );
      final container = await pumpWriter(
        tester,
        _Picker('band.gp', gpZip(song)),
      );
      await container
          .read(settingsProvider.notifier)
          .setPlayAlongTutorialSeen(true);
      await tapImportAndWaitFor(tester, preview);
      await tapVisible(tester, find.textContaining('Intro').first);
      await tapVisible(tester, find.textContaining('Bridge').last);
      await tapVisible(tester, find.text('Drums'));
      expect(container.read(songwriterStartTickProvider), 0);
      await tapVisible(tester, createPractice);
      final practice = container.read(songwriterPracticeProvider);
      expect(practice.open, isTrue);
      expect(practice.followedLaneKind, SongLaneKind.drum);
      expect(practice.followedLaneIndex, 0);
      expect(practice.followedView, PlayAlongView.sequencer);
      final project = container.read(songwriterProvider);
      expect(project.sections.map((s) => s.label), ['Intro', 'Bridge']);
      expect(project.sections.first.repeat, 2);
      expect(
        container.read(songwriterStartTickProvider),
        2 * project.config.measureTicks,
      );
      expect(project.sections.last.lanes, hasLength(2));
      expect(
        container.read(fretboardProvider).currentTuning,
        TuningName.standard,
      );
    },
  );

  testWidgets('responsive preview keeps controls and long warnings reachable', (
    tester,
  ) async {
    usePhoneView(tester);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final showLauncher = ValueNotifier(true);
    addTearDown(showLauncher.dispose);
    final container = await pumpWriter(
      tester,
      _Picker('${'Long_title_' * 8}.gpx', gpxFile(_song())),
      body: ValueListenableBuilder(
        valueListenable: showLauncher,
        builder: (_, visible, _) => visible
            ? Consumer(
                builder: (context, ref, _) => TextButton(
                  onPressed: () => showWriterImportFlow(context, ref),
                  child: const Text('Pick tab'),
                ),
              )
            : const SizedBox.shrink(),
      ),
    );
    await tapVisible(tester, find.text('Pick tab'));
    expect(preview, findsOneWidget);
    await openDetails(tester);
    for (final size in const [
      Size(390, 844),
      Size(844, 390),
      Size(1024, 768),
      Size(320, 568),
    ]) {
      tester.platformDispatcher.textScaleFactorTestValue = size.width == 320
          ? 1.5
          : 1;
      tester.view.physicalSize = size;
      await tester.pumpAndSettle();
      expect(MediaQuery.sizeOf(tester.element(preview)), size);
      for (final label in [createWriter, createPractice, find.text('Cancel')]) {
        final button = find.ancestor(
          of: label,
          matching: find.byWidgetPredicate(
            (widget) => widget is ButtonStyleButton,
          ),
        );
        expect(tester.getSize(button).height, greaterThanOrEqualTo(44));
        expect(label.hitTestable(), findsOneWidget);
      }
      final lastWarning = find.textContaining('voices are merged');
      await tester.ensureVisible(lastWarning);
      await tester.pumpAndSettle();
      // Large type can make the text taller than the pane; it still scrolls.
      expect(lastWarning.hitTestable(at: Alignment.topCenter), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
    // The dialog may outlive the initiating widget. A stale result cannot
    // start project creation with a disposed WidgetRef.
    showLauncher.value = false;
    await tester.pumpAndSettle();
    await tapVisible(tester, createPractice);
    expect(container.read(songwriterProvider).sections, isEmpty);
    expect(container.read(songwriterPracticeProvider).open, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('previews the complete .gpx report before creating in Writer', (
    tester,
  ) async {
    final picker = _Picker('My_demo tab.gpx', gpxFile(_song()));
    final container = await pumpWriter(tester, picker);
    expect(
      container.read(fretboardProvider).currentTuning,
      TuningName.standard,
    );

    final before = container.read(saveSystemProvider);
    await tapImportAndWaitFor(tester, preview);

    expect(
      picker.lastAllowedExtensions,
      containsAll(['json', 'mid', 'midi', 'gp', 'gpx']),
    );
    expect(container.read(saveSystemProvider).folders, before.folders);
    expect(container.read(songwriterProvider).sections, isEmpty);
    expect(
      container.read(fretboardProvider).currentTuning,
      TuningName.standard,
    );
    expect(textOf(tester, preview), isNot(contains('Not carried over:')));
    await openDetails(tester);
    final shown = textOf(tester, preview);
    expect(shown, contains('MY_DEMO TAB.GPX'));
    expect(shown, contains('My demo tab'));
    expect(shown, contains('80 BPM · 4/4 · D major'));
    expect(shown, contains('8 / 8\nnotes ready'));
    expect(shown, contains('2 bars'));
    expect(shown, contains('1 section'));
    expect(shown, contains('All 2 tracks included'));
    expect(shown, contains('5 notes keep their string and fret'));
    expect(shown, contains('D Standard'));
    expect(shown, contains('Keep E Standard'));
    final report = importGuitarProFile(
      picker.bytes!,
      name: 'My demo tab',
    ).report;
    for (final line in [...report.carried, ...report.losses]) {
      expect(shown, contains(line));
    }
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
    expect(shown, contains('3 notes have no string and fret in the file'));
    expect(shown, contains('exact pitch'));
    expect(
      shown,
      contains('The file starts at 120 BPM and changes tempo 1 time'),
    );
    expect(shown, contains('No chords were detected'));

    await tapVisible(tester, createWriter);
    expect(preview, findsNothing);
    expect(find.byKey(const Key('writerImportSummary')), findsNothing);
    final practice = container.read(songwriterPracticeProvider);
    expect(practice.open, isFalse);
    expect(practice.followedLaneKind, SongLaneKind.melody);
    expect(practice.followedLaneIndex, 0);
    expect(practice.followedView, PlayAlongView.fretboard);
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
  });

  testWidgets(
    'keep tuning and practice a pitch-only lane without dropping tab',
    (tester) async {
      final container = await pumpWriter(
        tester,
        _Picker('tab.gpx', gpxFile(_song())),
      );
      container.read(fretboardProvider.notifier).setTuning(TuningName.dropD);
      await container
          .read(settingsProvider.notifier)
          .setPlayAlongTutorialSeen(true);
      final tunings = <TuningName>[];
      container.listen(fretboardProvider.select((s) => s.currentTuning), (
        _,
        next,
      ) {
        tunings.add(next);
      });
      await tapImportAndWaitFor(tester, preview);
      await tapVisible(tester, find.text('Keep Drop D'));
      await tapVisible(tester, find.text('Voice'));
      expect(
        container.read(songwriterPracticeProvider).followedLaneKind,
        SongLaneKind.harmony,
      );
      await tapVisible(tester, createPractice);
      expect(preview, findsNothing);
      expect(find.byKey(const Key('writerImportSummary')), findsNothing);
      expect(find.byKey(const Key('playAlongPanel')), findsOneWidget);
      final practice = container.read(songwriterPracticeProvider);
      expect(practice.open, isTrue);
      expect(practice.followedLaneKind, SongLaneKind.melody);
      expect(practice.followedLaneIndex, 1);
      expect(practice.followedView, PlayAlongView.piano);
      expect(tunings, isEmpty);
      expect(container.read(fretboardProvider).currentTuning, TuningName.dropD);
      final writer = container.read(songwriterProvider);
      expect(writer.sections.single.lanes, hasLength(2));
      final rhythm = writer.melodyPatterns.firstWhere(
        (p) => p.name == 'Rhythm',
      );
      expect(
        writer
            .melodyPerformancesByPatternId[rhythm.id]!
            .fretboardPositionsByNoteId,
        hasLength(5),
      );
    },
  );

  testWidgets('a .gp file opens full-screen practice on a compact phone', (
    tester,
  ) async {
    usePhoneView(tester);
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
    await container
        .read(settingsProvider.notifier)
        .setPlayAlongTutorialSeen(true);

    await tapImportAndWaitFor(tester, preview);
    expect(find.text('x'), findsOneWidget);
    expect(find.text('1 / 1'), findsOneWidget);
    expect(find.text('note ready'), findsOneWidget);
    expect(find.textContaining('E Standard'), findsWidgets);
    expect(find.text('Keep E Standard'), findsNothing);
    await tapVisible(tester, createPractice);
    expect(find.byKey(const Key('playAlongFullScreenView')), findsOneWidget);
    expect(
      container.read(songwriterPracticeProvider).followedView,
      PlayAlongView.fretboard,
    );
    expect(container.read(songwriterProvider).melodyPatterns, hasLength(1));
    expect(
      container.read(fretboardProvider).currentTuning,
      TuningName.standard,
    );
    tester.view.physicalSize = const Size(844, 390);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('playAlongFullScreenView')), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tapVisible(tester, find.byKey(const Key('playAlongFullScreenClose')));
  });

  testWidgets('a Guitar Pro 5 file is imported with its strings and frets', (
    tester,
  ) async {
    // D standard, highest string first as the binary file lists it.
    const dStd = [62, 57, 53, 48, 43, 38];
    final gp5 = guitarProBinary(
      version: '5.10',
      tempo: 90,
      songKey: 2,
      tracks: const [BinTrack('Rhythm', tuning: dStd, program: 29)],
      bars: [
        BinBar.of([
          const BinBeat([BinNote(6, 0)]),
          const BinBeat([BinNote(5, 2)]),
          const BinBeat([BinNote(1, 3)], tempo: 120),
          const BinBeat([BinNote(1, 0)]),
        ]),
        BinBar.of([
          const BinBeat([BinNote(4, 4)]),
        ]),
      ],
    );
    final container = await pumpWriter(tester, _Picker('My old tab.gp5', gp5));
    container.read(fretboardProvider.notifier).setTuning(TuningName.dropD);

    await tapImportAndWaitFor(tester, preview);
    expect(find.text('My old tab'), findsOneWidget);
    expect(find.text('Keep Drop D'), findsOneWidget);
    expect(container.read(fretboardProvider).currentTuning, TuningName.dropD);
    await tapVisible(tester, createWriter);
    expect(
      container.read(fretboardProvider).currentTuning,
      TuningName.dStandard,
    );
    final writer = container.read(songwriterProvider);
    final rhythm = writer.melodyPatterns.firstWhere((p) => p.name == 'Rhythm');
    final performance = writer.melodyPerformancesByPatternId[rhythm.id]!;
    expect(performance.instrument, HarmonyLaneInstrument.fretboard);
    final positions = {
      for (final note in rhythm.notes)
        note.startTick: performance.fretboardPositionsByNoteId[note.id]!,
    };
    expect(
      [for (final p in positions.values) (p.stringIndex, p.fret)],
      [(5, 0), (4, 2), (0, 3), (0, 0), (3, 4)],
    );
    final saveState = container.read(saveSystemProvider);
    final folder = saveState.folders.singleWhere(
      (f) => f.id == saveState.selectedProjectId,
    );
    expect(folder.name, 'My old tab');
    expect(folder.projectConfig?.keyRootPc, 2);

    expect(preview, findsNothing);
  });

  for (final (name, bytes, message) in [
    (
      'cut.gp4',
      truncated(
        guitarProBinary(
          version: '4.06',
          tracks: const [BinTrack('Lead')],
          bars: [
            BinBar.of([
              const BinBeat([BinNote(1, 0)]),
            ]),
          ],
        ),
        300,
      ),
      'damaged or truncated',
    ),
    (
      'future.gp5',
      Uint8List.fromList([
        24,
        ...'FICHIER GUITAR PRO v5.30'.codeUnits,
        ...List.filled(66, 0),
      ]),
      'version the Writer cannot read',
    ),
  ]) {
    testWidgets('a binary Guitar Pro file that cannot be read ($name)', (
      tester,
    ) async {
      final container = await pumpWriter(tester, _Picker(name, bytes));
      final before = container.read(saveSystemProvider);

      await tapImportAndWaitFor(
        tester,
        find.text('Could not import this file'),
      );

      expect(find.textContaining(message), findsOneWidget);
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
  }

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
