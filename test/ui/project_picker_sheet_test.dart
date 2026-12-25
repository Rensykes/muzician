import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:muzician/models/app_theme_variant.dart';
import 'package:muzician/models/harmony_lane_instrument.dart';
import 'package:muzician/models/project_config.dart';
import 'package:muzician/models/save_system.dart';
import 'package:muzician/store/save_system_store.dart';
import 'package:muzician/store/settings_store.dart';
import 'package:muzician/store/songwriter_sessions_store.dart';
import 'package:muzician/store/songwriter_store.dart';
import 'package:muzician/store/workspace_navigation_store.dart';
import 'package:muzician/ui/project_chip.dart';
import 'package:muzician/ui/project_config_sheet.dart';
import 'package:muzician/ui/project_picker_sheet.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/studio_host.dart';
import '../support/writer_actions.dart';

/// Picks the FACGCE exchange file, or nothing.
class _Picker extends FilePicker {
  _Picker({this.cancels = false});
  final bool cancels;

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
    if (cancels) return null;
    final bytes = File('test/fixtures/muzician_exchange_facgce.json')
        .readAsBytesSync();
    return FilePickerResult([
      PlatformFile(name: 'song.json', size: bytes.length, bytes: bytes),
    ]);
  }
}

void main() {
  setUpAll(loadAppFont);
  setUp(() => SharedPreferences.setMockInitialValues({}));

  ProviderContainer makeContainer() {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    return container;
  }

  SaveSystemNotifier saves(ProviderContainer container) =>
      container.read(saveSystemProvider.notifier);

  String project(
    ProviderContainer container,
    String name, [
    ProjectConfig config = const ProjectConfig(),
  ]) => saves(container).createProject(name, config)!;

  String? openId(ProviderContainer container) =>
      container.read(saveSystemProvider).selectedProjectId;

  void addVerse(ProviderContainer container, [String label = 'Verse']) =>
      container
          .read(songwriterProvider.notifier)
          .addSection(label: label, lengthBars: 4);

  List<String?> song(ProviderContainer container) => [
    for (final section in container.read(songwriterProvider).sections)
      section.label,
  ];

  /// The picker as the instrument screens open it, from their project chip.
  Future<void> pumpChip(
    WidgetTester tester,
    ProviderContainer container, {
    bool allowDump = true,
    Size size = const Size(390, 844),
    double scale = 1,
  }) async {
    useWindow(tester, size);
    // The Writer keeps the song while another screen shows.
    container.listen(songwriterProvider, (_, _) {});
    await pumpStudio(
      tester,
      container,
      scale: scale,
      child: Center(child: ProjectChip(allowDump: allowDump)),
    );
  }

  Future<void> tapKey(WidgetTester tester, String key) async {
    final target = find.byKey(Key(key));
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  Future<void> openPicker(WidgetTester tester) async {
    await tester.tap(find.byType(ProjectChip));
    await tester.pumpAndSettle();
    expect(find.byType(ProjectPickerSheet), findsOneWidget);
  }

  Future<void> settleDrafts(WidgetTester tester) async {
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pumpAndSettle();
  }

  testWidgets('the open project comes first, the others keep their order', (
    tester,
  ) async {
    final container = makeContainer();
    final alpha = project(container, 'Alpha');
    final beta = project(
      container,
      'Beta',
      const ProjectConfig(keyRootPc: 9, keyScaleName: 'minor', tempo: 159),
    );
    final gamma = project(container, 'Gamma');
    saves(container).selectProject(beta);
    await pumpChip(tester, container);
    await openPicker(tester);

    expect(find.text('Projects'), findsOneWidget);
    double top(String key) => tester.getTopLeft(find.byKey(Key(key))).dy;
    final tops = [
      top('projectPickerNew'),
      for (final id in [beta, alpha, gamma]) top('projectRow_$id'),
      top('projectRow_dump'),
    ];
    expect(tops, [...tops]..sort());
    expect(top('projectPickerImport'), tops.first);
    expect(
      find.descendant(
        of: find.byKey(Key('projectRow_$beta')),
        matching: find.byIcon(Icons.check_rounded),
      ),
      findsOneWidget,
    );
    expect(find.byIcon(Icons.check_rounded), findsOneWidget);
    expect(find.text('A minor · 159 · 4/4'), findsOneWidget);
    expect(find.text('120 · 4/4'), findsNWidgets(2));
    expect(find.text('Ideas outside any project'), findsOneWidget);
  });

  testWidgets('two taps change project and each song keeps its draft', (
    tester,
  ) async {
    final container = makeContainer();
    final alpha = project(container, 'Alpha');
    final beta = project(container, 'Beta');
    saves(container).selectProject(alpha);
    await pumpChip(tester, container);
    addVerse(container);
    await settleDrafts(tester);

    await tester.tap(find.byType(ProjectChip));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(Key('projectRow_$beta')));
    await tester.pumpAndSettle();
    expect(find.byType(ProjectPickerSheet), findsNothing);
    expect(openId(container), beta);
    expect(song(container), isEmpty);

    await openPicker(tester);
    await tapKey(tester, 'projectRow_$alpha');
    expect(song(container), ['Verse']);
  });

  testWidgets('the Dump opens, is created when missing, and can be left out', (
    tester,
  ) async {
    final container = makeContainer();
    final alpha = project(container, 'Alpha');
    saves(container).selectProject(alpha);
    expect(container.read(dumpFolderProvider), isNull);
    await pumpChip(tester, container);
    await openPicker(tester);
    await tapKey(tester, 'projectRow_dump');
    expect(openId(container), container.read(dumpFolderProvider)!.id);

    await pumpChip(tester, container, allowDump: false);
    await openPicker(tester);
    expect(find.byKey(const Key('projectRow_dump')), findsNothing);
    expect(find.byKey(Key('projectRow_$alpha')), findsOneWidget);
  });

  group('actions of a project', () {
    testWidgets('nothing on the row deletes; ••• lists what does', (
      tester,
    ) async {
      final container = makeContainer();
      final alpha = project(container, 'Alpha');
      saves(container).selectProject(alpha);
      await pumpChip(tester, container);
      await openPicker(tester);
      expect(find.byIcon(Icons.delete_outline), findsNothing);
      expect(
        find.descendant(
          of: find.byKey(Key('projectRow_$alpha')),
          matching: find.byType(IconButton),
        ),
        findsOneWidget,
      );
      expect(find.byTooltip('Actions for Alpha'), findsOneWidget);
      await tapKey(tester, 'projectActions_$alpha');
      expect(find.text('Project settings…'), findsOneWidget);
      expect(find.text('Rename…'), findsOneWidget);
      expect(find.text('Delete project…'), findsOneWidget);

      await tapKey(tester, 'projectSettings');
      expect(find.byType(ProjectConfigSheet), findsOneWidget);
      expect(find.text('Project settings'), findsOneWidget);
    });

    testWidgets('Rename starts from the name and needs a valid one', (
      tester,
    ) async {
      final container = makeContainer();
      final alpha = project(container, 'Alpha');
      await pumpChip(tester, container);
      await openPicker(tester);
      await tapKey(tester, 'projectActions_$alpha');
      await tapKey(tester, 'projectRename');
      final field = find.byKey(const Key('projectRenameField'));
      expect(tester.widget<TextField>(field).controller!.text, 'Alpha');

      await tester.enterText(field, '   ');
      await tester.pumpAndSettle();
      await tapKey(tester, 'projectRenameConfirm');
      expect(field, findsOneWidget);

      await tester.enterText(field, ' Omega ');
      await tester.pumpAndSettle();
      await tapKey(tester, 'projectRenameConfirm');
      expect(container.read(projectsListProvider).single.name, 'Omega');
      expect(find.text('Omega'), findsOneWidget);
    });

    testWidgets('Delete counts what goes and Cancel keeps it', (tester) async {
      final container = makeContainer();
      final alpha = project(container, 'Alpha');
      final beta = project(container, 'Beta');
      saves(container).selectProject(alpha);
      await pumpChip(tester, container);
      addVerse(container);
      addVerse(container, 'Chorus');
      await settleDrafts(tester);
      final riffs = saves(container).createSaveFolder('Riffs', alpha)!;
      saves(container).saveSnapshot(
        'Line',
        riffs,
        PianoRollSnapshot(
          tempo: 120,
          numerator: 4,
          denominator: 4,
          totalMeasures: 1,
          notes: const [],
          pitchRangeStart: 48,
          pitchRangeEnd: 84,
          snapTicks: 1,
          highlightedNotes: const [],
        ),
      );

      await openPicker(tester);
      await tapKey(tester, 'projectActions_$alpha');
      await tapKey(tester, 'projectDelete');
      expect(find.text('Delete “Alpha”?'), findsOneWidget);
      // The folders the Writer keeps for the two sections are not counted.
      expect(
        find.textContaining(
          'its Writer song (2 sections), 1 saved idea and 1 folder.',
        ),
        findsOneWidget,
      );
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(container.read(projectsListProvider), hasLength(2));
      expect(song(container), ['Verse', 'Chorus']);

      await tapKey(tester, 'projectActions_$alpha');
      await tapKey(tester, 'projectDelete');
      await tapKey(tester, 'projectDeleteConfirm');
      expect(container.read(projectsListProvider).single.id, beta);
      expect(openId(container), isNull);

      // The deleted song is gone for good: choosing a project asks nothing.
      await tapKey(tester, 'projectRow_$beta');
      expect(openId(container), beta);
    });

    testWidgets('Delete of an empty project says so', (tester) async {
      final container = makeContainer();
      final alpha = project(container, 'Alpha');
      await pumpChip(tester, container);
      await openPicker(tester);
      await tapKey(tester, 'projectActions_$alpha');
      await tapKey(tester, 'projectDelete');
      expect(find.textContaining('The project is empty.'), findsOneWidget);
    });
  });

  group('a song without a project', () {
    /// A song on screen, no project open and one to go to.
    Future<(ProviderContainer, String)> pumpSong(WidgetTester tester) async {
      final container = makeContainer();
      final alpha = project(container, 'Alpha');
      await pumpChip(tester, container);
      addVerse(container);
      container.read(songwriterProvider.notifier).setTempo(159);
      await settleDrafts(tester);
      expect(openId(container), isNull);
      return (container, alpha);
    }

    testWidgets('is still there after Cancel', (tester) async {
      final (container, alpha) = await pumpSong(tester);
      for (final target in [
        'projectRow_$alpha',
        'projectRow_dump',
        'projectPickerNew',
      ]) {
        await openPicker(tester);
        await tapKey(tester, target);
        expect(
          find.text('This song has no project yet'),
          findsOneWidget,
          reason: target,
        );
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        expect(openId(container), isNull, reason: target);
        expect(song(container), ['Verse'], reason: target);
        await closeSheet(tester);
      }
      expect(container.read(projectsListProvider), hasLength(1));
    });

    testWidgets('moves to a project of its own, then the chosen one opens', (
      tester,
    ) async {
      final (container, alpha) = await pumpSong(tester);
      await openPicker(tester);
      await tapKey(tester, 'projectRow_$alpha');
      await tapKey(tester, 'writerGateKeepSong');
      await tester.enterText(
        find.byKey(const Key('writerGateProjectName')),
        'Kept song',
      );
      await tester.pump();
      await tapKey(tester, 'writerGateCreate');
      await settleDrafts(tester);

      expect(find.byType(ProjectPickerSheet), findsNothing);
      expect(openId(container), alpha);
      expect(song(container), isEmpty);
      final kept = container
          .read(projectsListProvider)
          .singleWhere((project) => project.name == 'Kept song');
      expect(kept.projectConfig?.tempo, 159);
      expect(
        container
            .read(songwriterSessionsProvider)[kept.id]
            ?.sections
            .single
            .label,
        'Verse',
      );
      saves(container).selectProject(kept.id);
      expect(song(container), ['Verse']);
    });

    testWidgets('is replaced only when the user says so', (tester) async {
      final (container, alpha) = await pumpSong(tester);
      await openPicker(tester);
      await tapKey(tester, 'projectRow_$alpha');
      await tapKey(tester, 'writerGateReplaceSong');
      expect(openId(container), alpha);
      expect(song(container), isEmpty);
      expect(container.read(projectsListProvider), hasLength(1));
    });

    testWidgets('can move into the project New project creates', (
      tester,
    ) async {
      final (container, _) = await pumpSong(tester);
      await openPicker(tester);
      await tapKey(tester, 'projectPickerNew');
      await tapKey(tester, 'writerGateKeepSong');
      expect(
        find.text('The song on screen moves into this project.'),
        findsOneWidget,
      );
      await tester.enterText(
        find.byKey(const Key('writerProjectNameField')),
        'Moved',
      );
      await tapKey(tester, 'writerProjectInstrument_piano');
      await tapKey(tester, 'writerProjectDetailsContinue');
      await settleDrafts(tester);

      final opened = container.read(selectedProjectProvider)!;
      expect(opened.name, 'Moved');
      expect(opened.projectConfig?.tempo, 159);
      expect(song(container), ['Verse']);
    });
  });

  group('New project', () {
    testWidgets('asks name and instrument in one sheet and opens it', (
      tester,
    ) async {
      final container = makeContainer();
      final alpha = project(container, 'Alpha');
      saves(container).selectProject(alpha);
      await pumpChip(tester, container);
      addVerse(container);
      await settleDrafts(tester);
      await openPicker(tester);
      await tapKey(tester, 'projectPickerNew');
      await tester.enterText(
        find.byKey(const Key('writerProjectNameField')),
        'Piano project',
      );
      // No instrument is preselected until Settings has one.
      await tapKey(tester, 'writerProjectDetailsContinue');
      expect(find.text('Choose Guitar or Piano to continue.'), findsOneWidget);
      await tapKey(tester, 'writerProjectInstrument_piano');
      await tapKey(tester, 'writerProjectDetailsContinue');

      expect(find.byType(ProjectPickerSheet), findsNothing);
      final created = container.read(selectedProjectProvider)!;
      expect(created.name, 'Piano project');
      expect(
        created.projectConfig?.defaultHarmonyInstrument,
        HarmonyLaneInstrument.piano,
      );
      expect(
        container.read(settingsProvider).defaultNewProjectHarmonyInstrument,
        HarmonyLaneInstrument.piano,
      );
      // It stays where the user is, and the project left keeps its draft.
      expect(container.read(workspaceNavigationProvider), isNull);
      saves(container).selectProject(alpha);
      expect(song(container), ['Verse']);
    });

    testWidgets('keeps the default instrument chosen in Settings', (
      tester,
    ) async {
      final container = makeContainer();
      await container
          .read(settingsProvider.notifier)
          .setDefaultNewProjectHarmonyInstrument(HarmonyLaneInstrument.piano);
      await pumpChip(tester, container);
      await openPicker(tester);
      expect(find.text('No projects yet.'), findsOneWidget);
      await tapKey(tester, 'projectPickerNew');
      await tester.enterText(
        find.byKey(const Key('writerProjectNameField')),
        'One off',
      );
      await tapKey(tester, 'writerProjectInstrument_fretboard');
      await tapKey(tester, 'writerProjectDetailsContinue');

      expect(
        container
            .read(selectedProjectProvider)
            ?.projectConfig
            ?.defaultHarmonyInstrument,
        HarmonyLaneInstrument.fretboard,
      );
      expect(
        container.read(settingsProvider).defaultNewProjectHarmonyInstrument,
        HarmonyLaneInstrument.piano,
      );
    });

    testWidgets('Cancel creates nothing and goes back to the picker', (
      tester,
    ) async {
      final container = makeContainer();
      await pumpChip(tester, container);
      await openPicker(tester);
      await tapKey(tester, 'projectPickerNew');
      await tapKey(tester, 'writerProjectDetailsCancel');
      expect(container.read(projectsListProvider), isEmpty);
      expect(
        container.read(settingsProvider).defaultNewProjectHarmonyInstrument,
        isNull,
      );
      expect(find.byType(ProjectPickerSheet), findsOneWidget);
    });
  });

  group('Import a song', () {
    testWidgets('creates the project and opens the Writer', (tester) async {
      FilePicker.platform = _Picker();
      final container = makeContainer();
      final alpha = project(container, 'Alpha');
      saves(container).selectProject(alpha);
      await pumpChip(tester, container);
      addVerse(container);
      await settleDrafts(tester);
      await openPicker(tester);
      await tester.tap(find.byKey(const Key('projectPickerImport')));
      // The bundled schema and the save transaction are real I/O.
      for (var attempt = 0; attempt < 40; attempt++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 25)),
        );
        await tester.pump(const Duration(milliseconds: 100));
        if (container.read(workspaceNavigationProvider) != null) break;
      }
      await tester.pumpAndSettle();

      expect(
        container.read(workspaceNavigationProvider)?.workspace,
        AppWorkspace.writer,
      );
      expect(find.byType(ProjectPickerSheet), findsNothing);
      expect(openId(container), isNot(alpha));
      expect(song(container), hasLength(4));
      saves(container).selectProject(alpha);
      expect(song(container), ['Verse']);
      await tester.pump(const Duration(seconds: 10));
      await tester.pumpAndSettle();
    });

    testWidgets('changes nothing when no file is chosen', (tester) async {
      FilePicker.platform = _Picker(cancels: true);
      final container = makeContainer();
      final alpha = project(container, 'Alpha');
      saves(container).selectProject(alpha);
      await pumpChip(tester, container);
      addVerse(container);
      await settleDrafts(tester);
      final folders = container.read(saveSystemProvider).folders;
      await openPicker(tester);
      await tapKey(tester, 'projectPickerImport');

      expect(container.read(workspaceNavigationProvider), isNull);
      expect(find.byType(ProjectPickerSheet), findsOneWidget);
      expect(container.read(saveSystemProvider).folders, folders);
      expect(openId(container), alpha);
      expect(song(container), ['Verse']);
    });
  });

  for (final (size, scale) in [
    (const Size(390, 844), 1.0),
    (const Size(844, 390), 1.5),
    (const Size(1024, 768), 1.0),
    (const Size(320, 568), 1.0),
    (const Size(320, 568), 1.5),
  ]) {
    for (final variant in [
      AppThemeVariant.flowMint,
      AppThemeVariant.flowLime,
    ]) {
      testWidgets('fits $size at $scale (${variant.name})', (tester) async {
        final container = makeContainer();
        await container
            .read(settingsProvider.notifier)
            .setThemeVariant(variant);
        final id = project(
          container,
          'A project with a name that takes more than a line to read',
          const ProjectConfig(
            keyRootPc: 1,
            keyScaleName: 'major pentatonic',
            beatsPerBar: 12,
            beatUnit: 8,
          ),
        );
        saves(container).selectProject(id);
        await pumpChip(tester, container, size: size, scale: scale);
        await openPicker(tester);
        expect(tester.takeException(), isNull);
        for (final key in [
          'projectPickerNew',
          'projectPickerImport',
          'projectRow_$id',
          'projectActions_$id',
          'projectRow_dump',
        ]) {
          final target = find.byKey(Key(key));
          await tester.ensureVisible(target);
          await tester.pumpAndSettle();
          final rect = tester.getRect(target);
          expect(rect.height, greaterThanOrEqualTo(44), reason: key);
          expect(rect.right, lessThanOrEqualTo(size.width), reason: key);
        }

        await tapKey(tester, 'projectPickerNew');
        expect(tester.takeException(), isNull);
        await tapKey(tester, 'writerProjectDetailsCancel');
        await tapKey(tester, 'projectActions_$id');
        await tapKey(tester, 'projectSettings');
        expect(tester.takeException(), isNull);
        await tester.ensureVisible(find.text('Apply'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      });
    }
  }
}
