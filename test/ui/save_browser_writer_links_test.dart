import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:muzician/models/save_system.dart';
import 'package:muzician/models/songwriter.dart';
import 'package:muzician/store/save_system_store.dart';
import 'package:muzician/ui/save_browser_panel.dart';
import 'package:muzician/ui/save_library_widgets.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('Writer links appear once, under their section', (tester) async {
    final state = _stateWithSectionSave();
    final container = ProviderContainer(
      overrides: [
        saveSystemProvider.overrideWith(() => _SeededSaveSystemNotifier(state)),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: Scaffold(
            body: SaveBrowserPanel(
              rootFolderId: 'project',
              allowedInstruments: const {'writer_block'},
              onRenameLinkedSave: (_, _) => true,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(_heading('Verse'), findsOneWidget);
    expect(
      find.text('Harmony'),
      findsNothing,
      reason: 'lane folders are an implementation detail of Writer',
    );
    expect(find.text('Shared chord'), findsOneWidget);
    expect(find.byIcon(libraryWriterIcon), findsOneWidget);
  });

  testWidgets('cross-section link displays the canonical source save once', (
    tester,
  ) async {
    final source = _stateWithSectionSave();
    const chorus = SaveFolder(
      id: 'chorus-folder',
      name: 'Chorus',
      parentId: 'project',
      createdAt: 4,
      order: 1,
      writerSectionId: 'chorus',
    );
    const chorusHarmony = SaveFolder(
      id: 'chorus-harmony-folder',
      name: 'Harmony',
      parentId: 'chorus-folder',
      createdAt: 5,
      order: 0,
      writerSectionId: 'chorus',
      writerLaneKind: SongLaneKind.harmony,
    );
    final state = source.copyWith(
      folders: [...source.folders, chorus, chorusHarmony],
      writerLinks: [
        ...source.writerLinks,
        const WriterSaveLink(
          blockId: 'chorus-block',
          sectionId: 'chorus',
          folderId: 'chorus-harmony-folder',
          saveId: 'save',
          laneKind: SongLaneKind.harmony,
        ),
      ],
    );
    final container = ProviderContainer(
      overrides: [
        saveSystemProvider.overrideWith(() => _SeededSaveSystemNotifier(state)),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: Scaffold(
            body: SaveBrowserPanel(
              rootFolderId: 'project',
              allowedInstruments: const {'writer_block'},
              onRenameLinkedSave: (_, _) => true,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(_heading('Verse'), findsOneWidget);
    expect(_heading('Chorus'), findsOneWidget);
    expect(
      find.text('Shared chord'),
      findsNWidgets(2),
      reason: 'the same save is listed once in each section that uses it',
    );
    await tester.enterText(find.byKey(const Key('librarySearch')), 'shared');
    await tester.pumpAndSettle();
    expect(find.text('Shared chord'), findsOneWidget);
    expect(find.textContaining('Project › Verse, Chorus'), findsOneWidget);
    expect(
      container
          .read(saveSystemProvider)
          .saves
          .singleWhere((save) => save.id == 'save')
          .folderId,
      'harmony-folder',
    );
  });

  testWidgets('managed folder controls stay locked and linked rename routes', (
    tester,
  ) async {
    final state = _stateWithSectionSave();
    final container = ProviderContainer(
      overrides: [
        saveSystemProvider.overrideWith(() => _SeededSaveSystemNotifier(state)),
      ],
    );
    addTearDown(container.dispose);

    String? renamedId;
    String? renamedName;
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: Scaffold(
            body: SaveBrowserPanel(
              rootFolderId: 'project',
              allowedInstruments: const {'writer_block'},
              onRenameLinkedSave: (saveId, name) {
                renamedId = saveId;
                renamedName = name;
                return true;
              },
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('libraryOrganise')));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.lock_outline), findsOneWidget);
    expect(
      find.byKey(const Key('libraryFolderMenu-section-folder')),
      findsNothing,
      reason: 'managed folder names are controlled by Writer',
    );

    await tester.tap(find.text('Shared chord'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('libraryOrganise-Rename')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('libraryNameField')),
      'Renamed chord',
    );
    await tester.tap(find.byKey(const Key('libraryNameConfirm')));
    await tester.pumpAndSettle();

    expect(renamedId, 'save');
    expect(renamedName, 'Renamed chord');
  });

  testWidgets('an ordinary folder can be deleted from a 44px menu', (
    tester,
  ) async {
    final container = ProviderContainer(
      overrides: [
        saveSystemProvider.overrideWith(
          () => _SeededSaveSystemNotifier(_stateWithOrdinaryFolder()),
        ),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          home: Scaffold(body: SaveBrowserPanel(rootFolderId: 'project')),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('libraryOrganise')));
    await tester.pumpAndSettle();

    final menu = find.byKey(const Key('libraryFolderMenu-ordinary-folder'));
    final size = tester.getSize(menu);
    expect(size.width, greaterThanOrEqualTo(44));
    expect(size.height, greaterThanOrEqualTo(44));
    await tester.tap(menu);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete folder…'));
    await tester.pumpAndSettle();
    expect(find.text('Delete “Ordinary folder”?'), findsOneWidget);
    await tester.tap(find.byKey(const Key('libraryConfirmDelete')));
    await tester.pumpAndSettle();

    expect(
      container.read(saveSystemProvider).folders.map((folder) => folder.id),
      ['project'],
    );
  });

  testWidgets('linked saves explain Writer-owned rename and delete guards', (
    tester,
  ) async {
    final container = ProviderContainer(
      overrides: [
        saveSystemProvider.overrideWith(
          () => _SeededSaveSystemNotifier(_stateWithSectionSave()),
        ),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: Scaffold(
            body: SaveBrowserPanel(
              rootFolderId: 'project',
              allowedInstruments: const {'writer_block'},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('libraryOrganise')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Shared chord'));
    await tester.pumpAndSettle();

    for (final (action, message) in [
      ('Rename', 'Rename this linked save from Writer.'),
      ('Delete', 'Remove linked Writer blocks before deleting this save.'),
      ('Move', 'Writer keeps “Shared chord” in its section.'),
    ]) {
      await tester.tap(find.byKey(Key('libraryOrganise-$action')));
      await tester.pumpAndSettle();
      expect(find.text(message), findsOneWidget);
    }
    expect(container.read(saveSystemProvider).saves, hasLength(1));
  });
}

Finder _heading(String title) =>
    find.widgetWithText(LibraryGroupHeading, title);

SaveSystemState _stateWithOrdinaryFolder() {
  const project = SaveFolder(
    id: 'project',
    name: 'Project',
    createdAt: 1,
    order: 0,
    kind: SaveFolderKind.project,
  );
  const ordinaryFolder = SaveFolder(
    id: 'ordinary-folder',
    name: 'Ordinary folder',
    parentId: 'project',
    createdAt: 2,
    order: 0,
  );
  return const SaveSystemState(
    folders: [project, ordinaryFolder],
    saves: [],
    hydrated: true,
    selectedProjectId: 'project',
  );
}

SaveSystemState _stateWithSectionSave() {
  const project = SaveFolder(
    id: 'project',
    name: 'Project',
    createdAt: 1,
    order: 0,
    kind: SaveFolderKind.project,
  );
  const sectionFolder = SaveFolder(
    id: 'section-folder',
    name: 'Verse',
    parentId: 'project',
    createdAt: 2,
    order: 0,
    writerSectionId: 'section',
  );
  const laneFolder = SaveFolder(
    id: 'harmony-folder',
    name: 'Harmony',
    parentId: 'section-folder',
    createdAt: 3,
    order: 0,
    writerSectionId: 'section',
    writerLaneKind: SongLaneKind.harmony,
  );
  const block = WriterBlockSnapshot(
    laneKind: SongLaneKind.harmony,
    chordSymbol: 'Am7',
    chordNotes: ['A', 'C', 'E', 'G'],
  );
  const save = SaveEntry(
    id: 'save',
    name: 'Shared chord',
    folderId: 'harmony-folder',
    snapshot: block,
    createdAt: 3,
    updatedAt: 3,
    order: 0,
    origin: SaveOrigin.writer,
  );
  const link = WriterSaveLink(
    blockId: 'block',
    sectionId: 'section',
    folderId: 'harmony-folder',
    saveId: 'save',
    laneKind: SongLaneKind.harmony,
  );
  return const SaveSystemState(
    folders: [project, sectionFolder, laneFolder],
    saves: [save],
    writerLinks: [link],
    hydrated: true,
    selectedProjectId: 'project',
  );
}

class _SeededSaveSystemNotifier extends SaveSystemNotifier {
  final SaveSystemState seed;

  _SeededSaveSystemNotifier(this.seed);

  @override
  SaveSystemState build() => seed;
}
