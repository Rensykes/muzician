import 'package:flutter_test/flutter_test.dart';
import 'package:muzician/models/fretboard.dart';
import 'package:muzician/models/piano.dart';
import 'package:muzician/models/save_system.dart';
import 'package:muzician/models/songwriter.dart';
import 'package:muzician/schema/rules/save_library_rules.dart';
import 'package:muzician/utils/note_utils.dart';

const _project = SaveFolder(
  id: 'p',
  name: 'Riva',
  createdAt: 1,
  order: 0,
  kind: SaveFolderKind.project,
);
const _verse = SaveFolder(
  id: 'verse',
  name: 'Verse',
  parentId: 'p',
  createdAt: 2,
  order: 0,
  writerSectionId: 's1',
);
const _verseHarmony = SaveFolder(
  id: 'verse-harmony',
  name: 'Harmony',
  parentId: 'verse',
  createdAt: 3,
  order: 0,
  writerSectionId: 's1',
  writerLaneKind: SongLaneKind.harmony,
);
const _chorus = SaveFolder(
  id: 'chorus',
  name: 'Chorus',
  parentId: 'p',
  createdAt: 4,
  order: 1,
  writerSectionId: 's2',
);
const _chorusHarmony = SaveFolder(
  id: 'chorus-harmony',
  name: 'Harmony',
  parentId: 'chorus',
  createdAt: 5,
  order: 0,
  writerSectionId: 's2',
  writerLaneKind: SongLaneKind.harmony,
);
const _ideas = SaveFolder(
  id: 'ideas',
  name: 'Ideas',
  parentId: 'p',
  createdAt: 6,
  order: 2,
);
const _intro = SaveFolder(
  id: 'intro',
  name: 'Intro',
  parentId: 'ideas',
  createdAt: 7,
  order: 0,
);

FretboardSnapshot _shape(List<String> notes, {PendingChord? chord}) =>
    FretboardSnapshot(
      tuning: TuningName.standard,
      numFrets: 12,
      capo: 0,
      selectedCells: const [],
      selectedNotes: notes,
      viewMode: FretboardViewMode.exact,
      pendingChord: chord,
    );

SaveEntry _save(
  String id,
  String folderId, {
  String? name,
  InstrumentSnapshot? snapshot,
  int order = 0,
}) => SaveEntry(
  id: id,
  name: name ?? id,
  folderId: folderId,
  snapshot: snapshot ?? _shape(const ['C', 'E', 'G']),
  createdAt: order,
  updatedAt: order,
  order: order,
);

WriterSaveLink _link(String saveId, String section, String folder) =>
    WriterSaveLink(
      blockId: '$section-$saveId',
      sectionId: section,
      folderId: folder,
      saveId: saveId,
      laneKind: SongLaneKind.harmony,
    );

SaveSystemState _state(
  List<SaveEntry> saves, {
  List<WriterSaveLink> links = const [],
}) => SaveSystemState(
  folders: const [
    _project,
    _verse,
    _verseHarmony,
    _chorus,
    _chorusHarmony,
    _ideas,
    _intro,
  ],
  saves: saves,
  writerLinks: links,
  hydrated: true,
  selectedProjectId: 'p',
);

Map<String, List<String>> _layout(List<SaveLibraryGroup> groups) => {
  for (final group in groups)
    group.title: [for (final save in group.saves) save.id],
};

void main() {
  group('buildSaveLibrary', () {
    test('lists folders in order, sections flattened, empty ones left out', () {
      final groups = buildSaveLibrary(
        _state(
          [
            _save('loose', 'p'),
            _save('b', 'verse-harmony', order: 1),
            _save('a', 'verse-harmony'),
            _save('riff', 'intro'),
          ],
          links: [
            _link('a', 's1', 'verse-harmony'),
            _link('b', 's1', 'verse-harmony'),
          ],
        ),
        rootFolderId: 'p',
        accepts: (_) => true,
      );

      expect(_layout(groups), {
        'Unfiled': ['loose'],
        'Verse': ['a', 'b'],
        'Ideas › Intro': ['riff'],
      });
      expect(groups.first.isRoot, isTrue);
      expect(groups[1].isWriterSection, isTrue);
      expect(groups[1].folderId, 'verse');
      expect(groups.last.isWriterSection, isFalse);
    });

    test('a save shared by two sections is under both, once in each', () {
      final groups = buildSaveLibrary(
        _state(
          [_save('shared', 'verse-harmony')],
          links: [
            _link('shared', 's1', 'verse-harmony'),
            _link('shared', 's2', 'chorus-harmony'),
          ],
        ),
        rootFolderId: 'p',
        accepts: (_) => true,
      );
      expect(_layout(groups), {
        'Verse': ['shared'],
        'Chorus': ['shared'],
      });
    });

    test('a linked save of the project root is not listed as unfiled', () {
      final groups = buildSaveLibrary(
        _state(
          [_save('root', 'p'), _save('filed', 'ideas')],
          links: [
            _link('root', 's2', 'chorus-harmony'),
            _link('filed', 's2', 'chorus-harmony'),
          ],
        ),
        rootFolderId: 'p',
        accepts: (_) => true,
      );
      // A save the user filed stays in that folder as well.
      expect(_layout(groups), {
        'Chorus': ['root', 'filed'],
        'Ideas': ['filed'],
      });
    });

    test('hidden saves are counted, never listed', () {
      final state = _state([
        _save('shape', 'p'),
        _save(
          'keys',
          'ideas',
          snapshot: PianoSnapshot(
            currentRange: PianoRangeName.key49,
            selectedKeys: const [],
            selectedNotes: const ['C'],
            viewMode: PianoViewMode.exact,
          ),
        ),
      ]);
      bool isShape(SaveEntry save) => save.snapshot.instrument == 'fretboard';
      expect(
        _layout(buildSaveLibrary(state, rootFolderId: 'p', accepts: isShape)),
        {
          'Unfiled': ['shape'],
        },
      );
      final all = buildSaveLibrary(
        state,
        rootFolderId: 'p',
        accepts: isShape,
        includeEmpty: true,
      );
      expect(all.singleWhere((g) => g.title == 'Ideas').otherSaves, 1);
      expect(all.map((g) => g.title), contains('Ideas › Intro'));
    });

    test('without a root it lists every project', () {
      expect(
        _layout(
          buildSaveLibrary(
            _state([_save('loose', 'p')]),
            rootFolderId: null,
            accepts: (_) => true,
          ),
        ),
        {
          'Riva': ['loose'],
        },
      );
    });
  });

  test('without a root the chosen folder is listed first', () {
    const other = SaveFolder(id: 'q', name: 'Other', createdAt: 9, order: 1);
    final state = _state([_save('a', 'p'), _save('b', 'q')]);
    final both = state.copyWith(folders: [...state.folders, other]);
    List<String> titles(String? first) => [
      for (final group in buildSaveLibrary(
        both,
        rootFolderId: null,
        firstFolderId: first,
        accepts: (_) => true,
      ))
        group.title,
    ];
    expect(titles(null), ['Riva', 'Other']);
    expect(titles('q'), ['Other', 'Riva']);
    expect(titles('gone'), ['Riva', 'Other']);
  });

  group('description', () {
    test('names the chord only when the save name does not', () {
      final am = _shape(const ['E', 'A', 'C']);
      expect(
        saveSubtitle(
          _save('x', 'p', name: 'Verse', snapshot: am),
          NoteSpelling.sharps,
        ),
        'Am · A·C·E',
      );
      expect(
        saveSubtitle(
          _save('x', 'p', name: 'Am', snapshot: am),
          NoteSpelling.sharps,
        ),
        'A·C·E',
      );
    });

    test('follows the spelling preference', () {
      final save = _save(
        'x',
        'p',
        name: 'Voicing',
        snapshot: _shape(const [
          'A#',
          'D',
          'F',
        ], chord: const PendingChord(root: 'A#', quality: '', symbol: 'A#')),
      );
      expect(saveSubtitle(save, NoteSpelling.sharps), 'A# · A#·D·F');
      expect(saveSubtitle(save, NoteSpelling.flats), 'Bb · Bb·D·F');
    });

    test('an exact Harmony keeps its literal name', () {
      final facts = saveFacts(
        const WriterBlockSnapshot(
          laneKind: SongLaneKind.harmony,
          chordSymbol: 'Cloud',
          chordNotes: ['C', 'E', 'G'],
        ),
      );
      expect(facts.symbol, 'Cloud');
      expect(facts.rootPc, isNull);
    });

    test('a save with nothing on it says so', () {
      expect(
        saveSubtitle(
          _save('x', 'p', snapshot: _shape(const [])),
          NoteSpelling.sharps,
        ),
        'No notes',
      );
    });
  });

  group('filters', () {
    final chord = _save('chord', 'p');
    final notes = _save('notes', 'p', snapshot: _shape(const ['C', 'D']));

    test('only the ones that change the list are offered', () {
      expect(usefulSaveFilters([chord], const {}), isEmpty);
      expect(usefulSaveFilters([chord, notes], const {}), [
        SaveLibraryFilter.all,
        SaveLibraryFilter.chords,
      ]);
      expect(usefulSaveFilters([chord, notes], const {'chord'}), [
        SaveLibraryFilter.all,
        SaveLibraryFilter.chords,
        SaveLibraryFilter.free,
        SaveLibraryFilter.inWriter,
      ]);
    });

    test('the active one stays so that it can be turned off', () {
      expect(
        usefulSaveFilters(
          [chord],
          const {},
          current: SaveLibraryFilter.inWriter,
        ),
        [SaveLibraryFilter.all, SaveLibraryFilter.inWriter],
      );
    });
  });

  group('matchSave', () {
    SaveEntry named(String name, List<String> notes) =>
        _save(name, 'p', name: name, snapshot: _shape(notes));
    final c = named('C', const ['C', 'E', 'G']);
    final openC = named('Open C', const ['C', 'D', 'E', 'G']);
    final verse = named('Verse Am', const ['A', 'C', 'E']);
    final chorus = named('Chorus', const ['G', 'B', 'D']);
    final flat = named('Dark', const ['A#', 'D', 'F']);

    List<String> search(String query) {
      final hits = [
        for (final save in [chorus, verse, openC, c, flat])
          if (matchSave(save, query) case final match?)
            (name: save.name, rank: match.rank),
      ];
      hits.sort((a, b) => a.rank.compareTo(b.rank));
      return [for (final hit in hits) hit.name];
    }

    test('a note finds its chord first, then what contains it', () {
      expect(search('C'), ['C', 'Open C', 'Verse Am']);
      expect(matchSave(verse, 'c'), (rank: 5, byNotes: true));
    });

    test('names match anywhere, whatever the case', () {
      expect(search('vers'), ['Verse Am']);
      expect(search('CHOR'), ['Chorus']);
    });

    test('chords match in either spelling', () {
      expect(search('Bb'), ['Dark']);
      expect(search('a#'), ['Dark']);
      expect(search('am'), ['Verse Am']);
      expect(search('Cadd9'), ['Open C']);
      expect(search('cm'), isEmpty);
    });

    test('several notes must all be there', () {
      expect(search('C E'), unorderedEquals(['C', 'Open C', 'Verse Am']));
      expect(search('C D'), ['Open C']);
      expect(search('C F#'), isEmpty);
    });
  });
}
