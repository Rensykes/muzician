import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:muzician/features/fretboard/fretboard_save_panel.dart';
import 'package:muzician/models/fretboard.dart';
import 'package:muzician/models/project_config.dart';
import 'package:muzician/models/save_system.dart';
import 'package:muzician/schema/rules/save_audition_rules.dart';
import 'package:muzician/store/save_system_store.dart';
import 'package:muzician/ui/library_sheet.dart';
import 'package:muzician/ui/save_browser_panel.dart';
import 'package:muzician/ui/save_library_widgets.dart';
import 'package:muzician/utils/save_audition_player.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _openC = [(4, 3, 'C'), (3, 2, 'E'), (2, 0, 'G'), (1, 1, 'C')];
const _openEm = [(5, 0, 'E'), (4, 2, 'B'), (3, 2, 'E'), (2, 0, 'G')];
const _twoNotes = [(5, 1, 'F'), (4, 0, 'A')];

FretboardSnapshot _shape(
  List<(int, int, String)> cells, {
  FretboardInputMode mode = FretboardInputMode.chord,
}) => FretboardSnapshot(
  tuning: TuningName.standard,
  numFrets: 12,
  capo: 0,
  selectedCells: [
    for (final (string, fret, note) in cells)
      FretCoordinate(stringIndex: string, fret: fret, noteName: note),
  ],
  selectedNotes: {for (final (_, _, note) in cells) note}.toList(),
  viewMode: FretboardViewMode.exact,
  inputMode: mode,
);

/// A project with three loose shapes and an `Ideas` folder holding one more.
class _Fixture {
  _Fixture() {
    SharedPreferences.setMockInitialValues({});
    projectId = saves.createProject('Riva', const ProjectConfig())!;
    saves.selectProject(projectId);
    ideasId = saves.createSaveFolder('Ideas', projectId)!;
    openC = saves.saveSnapshot('Open C', projectId, _shape(_openC))!;
    softEm = saves.saveSnapshot('Soft', projectId, _shape(_openEm))!;
    sketch = saves.saveSnapshot(
      'Sketch',
      projectId,
      _shape(_twoNotes, mode: FretboardInputMode.free),
    )!;
    filed = saves.saveSnapshot('Filed', ideasId, _shape(_openC))!;
  }

  final played = <SaveAuditionEvent>[];
  late final container = ProviderContainer(
    overrides: [
      saveAuditionSinkProvider.overrideWithValue(
        (event, level) => played.add(event),
      ),
    ],
  );
  late final String projectId, ideasId, openC, softEm, sketch, filed;

  SaveSystemNotifier get saves => container.read(saveSystemProvider.notifier);
  SaveSystemState get state => container.read(saveSystemProvider);

  SaveEntry save(String id) => state.saves.singleWhere((s) => s.id == id);

  List<String> namesIn(String folderId) => [
    for (final save
        in state.saves.where((s) => s.folderId == folderId).toList()
          ..sort((a, b) => a.order.compareTo(b.order)))
      save.name,
  ];

  Future<void> pump(
    WidgetTester tester,
    Widget child, {
    Size size = const Size(390, 844),
    double textScale = 1,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          home: Scaffold(body: child),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Widget panel({void Function(InstrumentSnapshot)? onLoad}) => SaveBrowserPanel(
    rootFolderId: projectId,
    instrumentFilter: 'fretboard',
    captureSnapshot: () => _shape(_openEm),
    onLoad: onLoad ?? (_) {},
  );
}

Finder _saveFinder(String id) => find.byKey(Key('librarySave-$id'));

final _libraryTitle = find.textContaining(RegExp('^Library'));

Future<void> _tapKey(WidgetTester tester, String key) async {
  await tester.tap(find.byKey(Key(key)));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('one tap plays a save and shows its actions; another ends both', (
    tester,
  ) async {
    final fixture = _Fixture();
    addTearDown(fixture.container.dispose);
    await fixture.pump(tester, fixture.panel());
    expect(find.text('4 shapes'), findsOneWidget);
    expect(find.byKey(const Key('libraryLoad')), findsNothing);

    await tester.tap(_saveFinder(fixture.openC));
    await tester.pumpAndSettle();
    expect(fixture.played, isNotEmpty);
    expect(find.byKey(const Key('libraryLoad')), findsOneWidget);
    expect(find.text('Riva'), findsOneWidget);

    // Moving to a filed save tells where it lives.
    await tester.tap(_saveFinder(fixture.filed));
    await tester.pumpAndSettle();
    expect(find.text('Riva › Ideas'), findsOneWidget);

    await tester.tap(_saveFinder(fixture.filed));
    await tester.pumpAndSettle();
    final count = fixture.played.length;
    await tester.pump(const Duration(seconds: 5));
    expect(fixture.played, hasLength(count));
    expect(find.byKey(const Key('libraryLoad')), findsNothing);
    expect(find.byKey(const Key('saveBrowserSaveHere')), findsOneWidget);
  });

  testWidgets('search finds names, chords and notes; filters narrow the list', (
    tester,
  ) async {
    final fixture = _Fixture();
    addTearDown(fixture.container.dispose);
    await fixture.pump(tester, fixture.panel());

    Future<List<String>> search(String text) async {
      await tester.enterText(find.byKey(const Key('librarySearch')), text);
      await tester.pumpAndSettle();
      return [
        for (final row in tester.widgetList<SaveRow>(find.byType(SaveRow)))
          row.description.save.name,
      ];
    }

    expect(await search('Em'), ['Soft'], reason: 'by chord');
    expect(await search('sketch'), ['Sketch'], reason: 'by name');
    expect(await search('F A'), ['Sketch'], reason: 'by notes');
    expect(find.textContaining('contains F A'), findsOneWidget);
    expect(await search('zzz'), isEmpty);
    expect(find.text('Nothing matches “zzz”.'), findsOneWidget);
    await tester.tap(find.text('Show all'));
    await tester.pumpAndSettle();

    await _tapKey(tester, 'libraryFilter-chords');
    expect(_saveFinder(fixture.sketch), findsNothing);
    expect(_saveFinder(fixture.openC), findsOneWidget);
  });

  testWidgets('saving offers a name and a folder and shows the new save', (
    tester,
  ) async {
    final fixture = _Fixture();
    addTearDown(fixture.container.dispose);
    await fixture.pump(tester, fixture.panel());

    await _tapKey(tester, 'saveBrowserSaveHere');
    await tester.enterText(
      find.byKey(const Key('libraryNameField')),
      'Fresh idea',
    );
    await _tapKey(tester, 'librarySaveFolder');
    await tester.tap(find.text('Ideas').last);
    await tester.pumpAndSettle();
    await _tapKey(tester, 'libraryNameConfirm');

    expect(fixture.namesIn(fixture.ideasId), ['Filed', 'Fresh idea']);
    expect(find.byKey(const Key('libraryLoad')), findsOneWidget);
    expect(find.text('Riva › Ideas'), findsOneWidget);
  });

  testWidgets('Organise moves several saves into a folder made on the spot', (
    tester,
  ) async {
    final fixture = _Fixture();
    addTearDown(fixture.container.dispose);
    await fixture.pump(tester, fixture.panel());
    await _tapKey(tester, 'libraryOrganise');

    OutlinedButton button(String label) => tester.widget<OutlinedButton>(
      find.byKey(Key('libraryOrganise-$label')),
    );
    expect(button('Move').onPressed, isNull);
    await tester.tap(find.text('Open C'));
    await tester.pumpAndSettle();
    expect(button('Rename').onPressed, isNotNull);
    await tester.tap(find.text('Sketch'));
    await tester.pumpAndSettle();
    expect(find.textContaining('2 selected'), findsOneWidget);
    expect(button('Rename').onPressed, isNull);

    await _tapKey(tester, 'libraryOrganise-Move');
    await _tapKey(tester, 'libraryMoveToNew');
    await tester.enterText(find.byKey(const Key('libraryNameField')), 'Bridge');
    await tester.pump();
    await _tapKey(tester, 'libraryNameConfirm');

    final bridge = fixture.state.folders.singleWhere((f) => f.name == 'Bridge');
    expect(fixture.namesIn(bridge.id), ['Open C', 'Sketch']);
    expect(fixture.namesIn(fixture.projectId), ['Soft']);
    expect(find.textContaining('2 selected'), findsNothing);
  });

  testWidgets('Organise reorders by dragging and deletes after confirming', (
    tester,
  ) async {
    final fixture = _Fixture();
    addTearDown(fixture.container.dispose);
    await fixture.pump(tester, fixture.panel());
    await _tapKey(tester, 'libraryOrganise');

    final handle = find.byKey(Key('libraryDrag-${fixture.openC}'));
    final drag = await tester.startGesture(tester.getCenter(handle));
    await tester.pump(const Duration(milliseconds: 100));
    for (var i = 0; i < 6; i++) {
      await drag.moveBy(const Offset(0, 9));
      await tester.pump(const Duration(milliseconds: 20));
    }
    await drag.up();
    await tester.pumpAndSettle();
    expect(fixture.namesIn(fixture.projectId), ['Soft', 'Open C', 'Sketch']);

    await tester.tap(find.text('Soft'));
    await tester.tap(find.text('Filed'));
    await tester.pumpAndSettle();
    await _tapKey(tester, 'libraryOrganise-Delete');
    expect(find.text('Delete 2 shapes?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(fixture.state.saves, hasLength(4));
    await _tapKey(tester, 'libraryOrganise-Delete');
    await _tapKey(tester, 'libraryConfirmDelete');
    expect(fixture.namesIn(fixture.projectId), ['Open C', 'Sketch']);
    expect(fixture.namesIn(fixture.ideasId), isEmpty);
  });

  testWidgets('browsing edits nothing: Organise… opens on the save it was '
      'tapped for', (tester) async {
    for (final size in const [Size(390, 844), Size(1180, 820)]) {
      final fixture = _Fixture();
      for (var i = 0; i < 30; i++) {
        fixture.saves.saveSnapshot(
          'Take $i',
          fixture.projectId,
          _shape(_openC),
        );
      }
      final last = fixture.state.saves.last;
      await fixture.pump(tester, fixture.panel(), size: size);
      await tester.enterText(find.byKey(const Key('librarySearch')), last.name);
      await tester.pumpAndSettle();
      await tester.tap(find.byType(SaveRow));
      await tester.pumpAndSettle();
      for (final edit in ['Rename', 'Delete', 'Move']) {
        expect(find.textContaining(edit), findsNothing, reason: '$size');
      }

      await _tapKey(tester, 'libraryOrganiseSave');
      expect(find.textContaining('1 selected'), findsOneWidget);
      final row = find
          .byKey(Key('libraryRow-${fixture.projectId}-${last.id}'))
          .hitTestable();
      expect(row, findsOneWidget, reason: 'scrolled to, $size');
      await _tapKey(tester, 'libraryOrganise-Rename');
      await tester.enterText(
        find.byKey(const Key('libraryNameField')),
        'Keeper',
      );
      await tester.pump();
      await _tapKey(tester, 'libraryNameConfirm');
      expect(fixture.save(last.id).name, 'Keeper');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      fixture.container.dispose();
    }
  });

  testWidgets('a folder has its actions in a sheet with its name', (
    tester,
  ) async {
    final fixture = _Fixture();
    addTearDown(fixture.container.dispose);
    final riffs = fixture.saves.createSaveFolder('Riffs', fixture.projectId)!;
    fixture.saves.saveSnapshot('Riff', riffs, _shape(_openC));
    await fixture.pump(tester, fixture.panel());
    await _tapKey(tester, 'libraryOrganise');

    List<String> folders() => [
      for (final folder
          in fixture.state.folders
              .where((f) => f.parentId == fixture.projectId)
              .toList()
            ..sort((a, b) => a.order.compareTo(b.order)))
        folder.name,
    ];
    Future<void> act(String id, String label) async {
      final menu = find.byKey(Key('libraryFolderMenu-$id'));
      await tester.ensureVisible(menu);
      await tester.pumpAndSettle();
      await tester.tap(menu);
      await tester.pumpAndSettle();
      final entry = find.text(label);
      await tester.ensureVisible(entry);
      await tester.pumpAndSettle();
      await tester.tap(entry);
      await tester.pumpAndSettle();
    }

    expect(folders(), ['Ideas', 'Riffs']);
    expect(find.byTooltip('Actions for Ideas'), findsOneWidget);
    await tester.tap(find.byKey(Key('libraryFolderMenu-${fixture.ideasId}')));
    await tester.pumpAndSettle();
    expect(find.text('Already the first folder'), findsOneWidget);
    await tester.tap(find.text('Move down'));
    await tester.pumpAndSettle();
    expect(folders(), ['Riffs', 'Ideas']);
    await act(fixture.ideasId, 'Move up');
    expect(folders(), ['Ideas', 'Riffs']);

    await act(riffs, 'Rename…');
    await tester.enterText(find.byKey(const Key('libraryNameField')), 'Licks');
    await tester.pump();
    await _tapKey(tester, 'libraryNameConfirm');
    expect(folders(), ['Ideas', 'Licks']);

    await act(riffs, 'Delete folder…');
    expect(find.text('Delete “Licks” and the 1 save in it?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(folders(), ['Ideas', 'Licks']);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a wide Library shows folders, saves and details side by side', (
    tester,
  ) async {
    final fixture = _Fixture();
    addTearDown(fixture.container.dispose);
    await fixture.pump(tester, fixture.panel(), size: const Size(1180, 820));

    await tester.tap(_saveFinder(fixture.openC));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('libraryLoad')), findsOneWidget);
    final folder = find.byKey(Key('libraryFolder-${fixture.ideasId}'));
    final card = _saveFinder(fixture.openC);
    final load = find.byKey(const Key('libraryLoad'));
    expect(tester.getRect(folder).right, lessThan(tester.getRect(card).left));
    expect(tester.getRect(card).right, lessThan(tester.getRect(load).left));

    await tester.tap(folder);
    await tester.pumpAndSettle();
    expect(card, findsNothing);
    expect(_saveFinder(fixture.filed), findsOneWidget);
    expect(load, findsNothing, reason: 'the chosen save is out of view');
    await _tapKey(tester, 'libraryFolder-all');
    expect(card, findsOneWidget);
  });

  testWidgets('a folder chosen in the wide layout does not hide saves once '
      'the folder column is gone', (tester) async {
    final fixture = _Fixture();
    addTearDown(fixture.container.dispose);
    await fixture.pump(tester, fixture.panel(), size: const Size(844, 390));
    await _tapKey(tester, 'libraryFolder-${fixture.ideasId}');
    expect(_saveFinder(fixture.openC), findsNothing);

    tester.view.physicalSize = const Size(390, 844);
    await tester.pumpAndSettle();
    expect(
      find.byKey(Key('libraryFolder-${fixture.ideasId}')),
      findsNothing,
      reason: 'the compact layout has no folder column',
    );
    expect(_saveFinder(fixture.openC), findsOneWidget);
    expect(_saveFinder(fixture.filed), findsOneWidget);
  });

  testWidgets('Load restores the save and closes the Library', (tester) async {
    final fixture = _Fixture();
    addTearDown(fixture.container.dispose);
    InstrumentSnapshot? loaded;
    await fixture.pump(
      tester,
      Builder(
        builder: (context) => TextButton(
          onPressed: () => showLibrarySheet(
            context: context,
            child: fixture.panel(onLoad: (snapshot) => loaded = snapshot),
          ),
          child: const Text('Open'),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(_libraryTitle, findsOneWidget);
    expect(find.textContaining('Riva · 4 shapes'), findsOneWidget);

    await tester.tap(_saveFinder(fixture.softEm));
    await tester.pumpAndSettle();
    await _tapKey(tester, 'libraryLoad');
    expect((loaded! as FretboardSnapshot).selectedNotes, ['E', 'B', 'G']);
    expect(fixture.state.activeSession?.saveId, fixture.softEm);
    expect(_libraryTitle, findsNothing);

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.text('Loaded'), findsOneWidget);
  });

  testWidgets('without a project the Library asks for one', (tester) async {
    final fixture = _Fixture();
    addTearDown(fixture.container.dispose);
    fixture.saves.selectProject(null);
    await fixture.pump(tester, const FretboardSavePanel());
    expect(find.byType(LibraryProjectRequired), findsOneWidget);
    expect(find.byType(SaveBrowserPanel), findsNothing);
  });

  testWidgets('small, short and large-text screens never overflow', (
    tester,
  ) async {
    for (final (size, scale) in const [
      (Size(320, 568), 1.0),
      (Size(320, 568), 2.0),
      (Size(390, 844), 2.0),
      (Size(844, 390), 1.0),
      (Size(844, 390), 1.6),
      (Size(768, 1024), 1.3),
      (Size(1280, 800), 2.0),
    ]) {
      final reason = '$size × $scale';
      final fixture = _Fixture();
      await fixture.pump(tester, fixture.panel(), size: size, textScale: scale);
      expect(tester.takeException(), isNull, reason: reason);
      await tester.tap(find.byType(SaveCard).first);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'selected, $reason');
      expect(find.byKey(const Key('libraryLoad')), findsOneWidget);
      await _tapKey(tester, 'libraryOrganise');
      expect(tester.takeException(), isNull, reason: 'organise, $reason');
      await tester.pumpWidget(const SizedBox.shrink());
      fixture.container.dispose();
    }
  });
}
