import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:muzician/models/fretboard.dart';
import 'package:muzician/models/save_system.dart';
import 'package:muzician/models/songwriter.dart';
import 'package:muzician/schema/rules/save_system_rules.dart';
import 'package:muzician/store/save_system_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

SaveFolder _folder(
  String id, {
  String? parent = 'p',
  String? section,
  SongLaneKind? lane,
}) => SaveFolder(
  id: id,
  name: id,
  parentId: parent,
  createdAt: 1,
  order: 0,
  kind: parent == null ? SaveFolderKind.project : SaveFolderKind.normal,
  writerSectionId: section,
  writerLaneKind: lane,
);

SaveEntry _save(String id, String folder, int order) => SaveEntry(
  id: id,
  name: id,
  folderId: folder,
  snapshot: FretboardSnapshot(
    tuning: TuningName.standard,
    numFrets: 12,
    capo: 0,
    selectedCells: const [],
    selectedNotes: const ['C'],
    viewMode: FretboardViewMode.exact,
  ),
  createdAt: order,
  updatedAt: order,
  order: order,
);

final _seed = SaveSystemState(
  folders: [
    _folder('p', parent: null),
    _folder('other', parent: null),
    _folder('ideas'),
    _folder('verse', section: 's'),
    _folder(
      'verse-harmony',
      parent: 'verse',
      section: 's',
      lane: SongLaneKind.harmony,
    ),
  ],
  saves: [
    _save('a', 'p', 0),
    _save('b', 'p', 1),
    _save('c', 'p', 2),
    _save('kept', 'ideas', 4),
    _save('linked', 'verse-harmony', 0),
  ],
  writerLinks: const [
    WriterSaveLink(
      blockId: 'b1',
      sectionId: 's',
      folderId: 'verse-harmony',
      saveId: 'linked',
      laneKind: SongLaneKind.harmony,
    ),
    WriterSaveLink(
      blockId: 'b2',
      sectionId: 's',
      folderId: 'verse-harmony',
      saveId: 'c',
      laneKind: SongLaneKind.harmony,
    ),
  ],
  hydrated: true,
  selectedProjectId: 'p',
  activeSession: const ActiveSession(saveId: 'a', folderId: 'p'),
);

class _Seeded extends SaveSystemNotifier {
  @override
  SaveSystemState build() => _seed;
}

void main() {
  late ProviderContainer container;
  late SaveSystemNotifier saves;
  SaveSystemState state() => container.read(saveSystemProvider);
  List<String> inFolder(String id) => [
    for (final save in getSavesInFolder(state().saves, id)) save.id,
  ];

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    container = ProviderContainer(
      overrides: [saveSystemProvider.overrideWith(_Seeded.new)],
    );
    saves = container.read(saveSystemProvider.notifier);
  });
  tearDown(() => container.dispose());

  test('moveSaves files saves after the ones already there', () {
    expect(saves.moveSaves(['b', 'a'], 'ideas'), isTrue);
    expect(inFolder('p'), ['c']);
    expect(inFolder('ideas'), ['kept', 'b', 'a']);
    // The loaded save is still the loaded save.
    expect(state().activeSession!.folderId, 'ideas');
  });

  test('moveSaves refuses Writer folders and what Writer keeps', () {
    expect(saves.moveSaves(['a'], 'verse'), isFalse);
    expect(saves.moveSaves(['a', 'linked'], 'ideas'), isFalse);
    expect(saves.lastMutationError, 'Writer keeps “linked” in its section.');
    expect(saves.moveSaves(['a'], 'missing'), isFalse);
    expect(state().saves, _seed.saves);
  });

  test('a linked save outside its section moves inside the project only', () {
    expect(saves.moveSaves(['c'], 'ideas'), isTrue);
    expect(saves.moveSaves(['c'], 'other'), isFalse);
    expect(inFolder('ideas'), ['kept', 'c']);
  });

  test('reorderSave places a save before another or last', () {
    expect(saves.reorderSave('c', beforeId: 'a'), isTrue);
    expect(inFolder('p'), ['c', 'a', 'b']);
    expect(saves.reorderSave('c'), isTrue);
    expect(inFolder('p'), ['a', 'b', 'c']);
    expect(saves.reorderSave('a', beforeId: 'kept'), isFalse);
    expect(saves.reorderSave('linked'), isFalse);
  });

  test('deleteSaves removes all of them or none', () {
    expect(saves.deleteSaves(['a', 'c']), isFalse);
    expect(state().saves, _seed.saves);
    expect(saves.deleteSaves(['a', 'b']), isTrue);
    expect(inFolder('p'), ['c']);
    expect(state().activeSession, isNull);
  });
}
