import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:muzician/features/songwriter/songwriter_screen_sheet.dart';
import 'package:muzician/models/project_config.dart';
import 'package:muzician/models/save_system.dart';
import 'package:muzician/schema/rules/songwriter_rules.dart';
import 'package:muzician/store/save_system_store.dart';
import 'package:muzician/store/songwriter_store.dart';
import 'package:muzician/ui/project_config_sheet.dart';
import 'package:muzician/ui/project_picker_sheet.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/studio_host.dart';
import '../../support/writer_actions.dart';

void main() {
  setUpAll(loadAppFont);
  setUp(() => SharedPreferences.setMockInitialValues({}));

  ProviderContainer makeContainer() {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    return container;
  }

  String openProject(ProviderContainer container, String name) {
    final saves = container.read(saveSystemProvider.notifier);
    final id = saves.createProject(name, const ProjectConfig())!;
    saves.selectProject(id);
    return id;
  }

  /// A song with one chordless section, typed while no project is open.
  void writeSong(ProviderContainer container) {
    container.read(songwriterProvider.notifier)
      ..addSection(label: 'Verse', lengthBars: 4)
      ..setTempo(159);
  }

  List<String?> labels(ProviderContainer container) => [
    for (final section in container.read(songwriterProvider).sections)
      section.label,
  ];

  testWidgets('the title is the open project and opens the picker', (
    tester,
  ) async {
    useWindow(tester, const Size(390, 844));
    final container = makeContainer();
    openProject(container, 'Song A');
    await pumpStudio(tester, container, child: const SongwriterScreenSheet());
    expect(find.text('Song A'), findsOneWidget);

    await tester.tap(find.byKey(const Key('writerProjectPicker')));
    await tester.pumpAndSettle();
    expect(find.byType(ProjectPickerSheet), findsOneWidget);
  });

  testWidgets('a project is renamed in Project settings', (tester) async {
    useWindow(tester, const Size(390, 844));
    final container = makeContainer();
    final id = openProject(container, 'Song A');
    writeSong(container);
    await pumpStudio(tester, container, child: const SongwriterScreenSheet());

    await tapWriterMenu(tester, 'project_settings');
    expect(find.byType(ProjectConfigSheet), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, 'Song B');
    await tester.ensureVisible(find.text('Apply'));
    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 600));

    expect(
      container
          .read(saveSystemProvider)
          .folders
          .singleWhere((folder) => folder.id == id)
          .name,
      'Song B',
    );
    expect(find.text('Song B'), findsOneWidget);
  });

  testWidgets('with no song and no project the title opens the picker', (
    tester,
  ) async {
    useWindow(tester, const Size(390, 844));
    await pumpStudio(
      tester,
      makeContainer(),
      child: const SongwriterScreenSheet(),
    );
    await tester.tap(find.byKey(const Key('writerProjectPicker')));
    await tester.pumpAndSettle();
    expect(find.byType(ProjectPickerSheet), findsOneWidget);
  });

  testWidgets('a song without a project is offered one before it is replaced', (
    tester,
  ) async {
    useWindow(tester, const Size(390, 844));
    final container = makeContainer();
    final other = container
        .read(saveSystemProvider.notifier)
        .createProject('Other song', const ProjectConfig())!;
    writeSong(container);
    await pumpStudio(tester, container, child: const SongwriterScreenSheet());

    await tester.tap(find.byKey(const Key('writerProjectPicker')));
    await tester.pumpAndSettle();
    expect(find.byType(ProjectPickerSheet), findsOneWidget);
    expect(find.text('This song has no project yet'), findsNothing);
    await tester.tap(find.byKey(Key('projectRow_$other')));
    await tester.pumpAndSettle();
    expect(find.text('This song has no project yet'), findsOneWidget);
    expect(
      find.textContaining('Opening another project replaces the song.'),
      findsOneWidget,
    );

    // Cancel changes nothing.
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(labels(container), ['Verse']);
    expect(container.read(selectedProjectProvider), isNull);

    // Keep: the song moves into a project with its tempo, and the project
    // that was chosen opens.
    expect(find.byType(ProjectPickerSheet), findsOneWidget);
    await tester.tap(find.byKey(Key('projectRow_$other')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('writerGateKeepSong')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('writerGateProjectName')),
      'Kept song',
    );
    await tester.pump();
    await tester.tap(find.byKey(const Key('writerGateCreate')));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pumpAndSettle();

    expect(find.byType(ProjectPickerSheet), findsNothing);
    expect(container.read(selectedProjectProvider)?.id, other);
    expect(labels(container), isEmpty);

    final kept = container
        .read(projectsListProvider)
        .singleWhere((project) => project.name == 'Kept song');
    expect(kept.kind, SaveFolderKind.project);
    expect(kept.projectConfig?.tempo, 159);
    await tester.tap(find.byKey(const Key('writerProjectPicker')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(Key('projectRow_${kept.id}')));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pumpAndSettle();
    expect(labels(container), ['Verse']);
    expect(container.read(songwriterProvider).config.tempo, 159);
    expect(find.text('Kept song'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Save version without a project says why it needs one', (
    tester,
  ) async {
    useWindow(tester, const Size(390, 844));
    final container = makeContainer();
    writeSong(container);
    await pumpStudio(tester, container, child: const SongwriterScreenSheet());
    await tapWriterMenu(tester, 'save_version');
    expect(
      find.textContaining('Versions are kept inside a project.'),
      findsOneWidget,
    );
    expect(find.byKey(const Key('writerGateKeepSong')), findsOneWidget);
  });

  testWidgets('a Dump song can be copied to a project and stays in the Dump', (
    tester,
  ) async {
    useWindow(tester, const Size(390, 844));
    final container = makeContainer();
    final saves = container.read(saveSystemProvider.notifier);
    final dump = saves.ensureDumpFolder();
    saves.selectProject(dump);
    await pumpStudio(tester, container, child: const SongwriterScreenSheet());
    writeSong(container);
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pumpAndSettle();

    final verse = container.read(songwriterProvider).sections.single;
    container
        .read(songwriterProvider.notifier)
        .addHarmonyChord(
          sectionId: verse.id,
          laneId: verse.lanes.single.id,
          block: makeHarmonyBlock(
            startBar: 0,
            spanBars: 1,
            chordSymbol: 'Am',
            chordQuality: 'm',
            chordRootPc: 9,
            chordNotes: const ['A', 'C', 'E'],
          ),
        );
    List<String?> chords() => [
      for (final lane
          in container.read(songwriterProvider).sections.single.lanes)
        for (final block in lane.blocks) block.chordSymbol,
    ];
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pumpAndSettle();
    expect(chords(), ['Am']);

    await tapWriterMenu(tester, 'save_version');
    expect(find.text('This song is in the Dump'), findsOneWidget);
    await tester.tap(find.text('Copy to new project'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('writerGateProjectName')),
      'From the Dump',
    );
    await tester.pump();
    await tester.tap(find.byKey(const Key('writerGateCreate')));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pumpAndSettle();
    expect(container.read(selectedProjectProvider)?.name, 'From the Dump');
    expect(labels(container), ['Verse']);
    expect(chords(), ['Am']);

    saves.selectProject(dump);
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pumpAndSettle();
    expect(labels(container), ['Verse']);
    expect(chords(), ['Am']);
  });
}
