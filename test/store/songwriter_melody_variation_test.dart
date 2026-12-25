import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:muzician/models/arrangement_content.dart';
import 'package:muzician/models/fretboard.dart';
import 'package:muzician/models/harmony_lane_instrument.dart';
import 'package:muzician/models/project_config.dart';
import 'package:muzician/models/save_system.dart';
import 'package:muzician/models/songwriter.dart';
import 'package:muzician/schema/rules/save_system_rules.dart';
import 'package:muzician/schema/rules/songwriter_rules.dart';
import 'package:muzician/store/fretboard_store.dart';
import 'package:muzician/store/save_system_store.dart';
import 'package:muzician/store/songwriter_sessions_store.dart';
import 'package:muzician/store/songwriter_store.dart';
import 'package:muzician/store/writer_save_sync_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Storage extends SharedPreferencesWriterSaveSyncStorage {
  bool rejectJournal = false;
  bool rejectDraft = false;
  int journalWrites = 0;

  @override
  Future<bool> write(String key, String value) {
    if (key == writerSaveSyncJournalStorageKey) {
      journalWrites++;
      if (rejectJournal) {
        return Future.value(false);
      }
    }
    if (rejectDraft && key == songwriterSessionsStorageKey) {
      return Future.value(false);
    }
    return super.write(key, value);
  }
}

void main() {
  group('saveMelodyVariation', () {
    late ProviderContainer container;
    late SongwriterNotifier writer;
    late _Storage storage;
    late String projectId;
    late NotePattern variation;

    SongwriterProjectSnapshot project() => container.read(songwriterProvider);
    SaveSystemState library() => container.read(saveSystemProvider);
    SongLane sourceLane() => project().sections.single.lanes.first;

    Future<bool> save({
      String sectionId = 'verse',
      String laneId = 'guitar',
      String blockId = 'riff',
      NotePattern? pattern,
    }) => writer.saveMelodyVariation(
      sectionId: sectionId,
      laneId: laneId,
      blockId: blockId,
      variation: pattern ?? variation,
    );

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      storage = _Storage();
      container = ProviderContainer(
        overrides: [writerSaveSyncStorageProvider.overrideWithValue(storage)],
      );
      final saves = container.read(saveSystemProvider.notifier);
      projectId = saves.createProject('Import', const ProjectConfig())!;
      saves.selectProject(projectId);
      writer = container.read(songwriterProvider.notifier);
      final pattern = makeMelodyPattern(name: 'Lead', lengthTicks: 32).copyWith(
        notes: const [
          NotePatternNote(
            id: 'g',
            midiNote: 67,
            startTick: 0,
            durationTicks: 2,
          ),
          NotePatternNote(
            id: 'e',
            midiNote: 40,
            startTick: 4,
            durationTicks: 2,
          ),
          NotePatternNote(
            id: 'f',
            midiNote: 41,
            startTick: 16,
            durationTicks: 2,
          ),
        ],
      );
      final lane = SongLane(
        id: 'guitar',
        kind: SongLaneKind.melody,
        order: 0,
        label: 'Lead',
        volume: 0.7,
        pan: -0.3,
        melodySound: MelodyLaneSound.distortedGuitar,
        blocks: [
          SongBlock(
            id: 'riff',
            patternId: pattern.id,
            startBar: 1,
            spanBars: 1,
          ),
        ],
      );
      await writer.loadProject(
        project().copyWith(
          sections: [
            SongSection(id: 'verse', lengthBars: 8, order: 0, lanes: [lane]),
          ],
          melodyPatterns: [pattern],
          melodyPerformancesByPatternId: {
            pattern.id: const WriterMelodyPerformance(
              instrument: HarmonyLaneInstrument.fretboard,
              fretboardPositionsByNoteId: {
                'g': FretboardNotePosition(stringIndex: 0, fret: 3),
                'e': FretboardNotePosition(stringIndex: 5, fret: 0),
                'f': FretboardNotePosition(stringIndex: 5, fret: 1),
              },
            ),
          },
        ),
      );
      expect(
        writer.repeatMelodyBlock(
          sectionId: 'verse',
          laneId: 'guitar',
          blockId: 'riff',
          startBar: 3,
        ),
        isTrue,
      );
      writer.setLaneRepeat(sectionId: 'verse', laneId: 'guitar', repeat: 2);
      await container.read(writerSaveSyncProvider.notifier).drain();
      // The low open string now matches the changed E→D, not the original E.
      container.read(fretboardProvider.notifier).setTuning(TuningName.dropD);
      variation = pattern.copyWith(
        name: 'Lead reworked',
        lengthTicks: 48,
        notes: [
          pattern.notes.first.copyWith(startTick: 2, onsetOffsetMs: 15),
          pattern.notes[1].copyWith(midiNote: 38),
          pattern.notes.last,
        ],
      );
    });

    tearDown(() async {
      await container.read(writerSaveSyncProvider.notifier).drain();
      container.dispose();
    });

    test('saves a full muted take independent of every linked use', () async {
      final original = sourceLane().toJson();
      final originalSave = library().saves.single;
      final writes = storage.journalWrites;
      expect(await save(), isTrue);
      expect(writer.lastHarmonyMutationError, isNull);
      expect(storage.journalWrites, writes + 1);
      expect(project().sections.single.lanes, hasLength(2));
      final lane = project().sections.single.lanes.last;
      final block = lane.blocks.single;
      expect(lane.id, isNot('guitar'));
      expect(lane.kind, SongLaneKind.melody);
      expect(lane.label, variation.name);
      expect(lane.order, 1);
      expect(lane.muted, isTrue);
      expect(lane.repeat, 1);
      expect(lane.melodySound, MelodyLaneSound.distortedGuitar);
      expect((lane.volume, lane.pan), (0.7, -0.3));
      expect((block.startBar, block.spanBars), (1, 2));
      expect(block.patternId, isNot(variation.id));
      expect(block.saveId, isNot(originalSave.id));
      final copy = project().melodyPatterns.singleWhere(
        (pattern) => pattern.id == block.patternId,
      );
      expect(
        copy.toJson(),
        variation.copyWith(id: copy.id, lengthTicks: 32).toJson(),
      );
      final performance = project().melodyPerformancesByPatternId[copy.id]!;
      expect(performance.instrument, HarmonyLaneInstrument.fretboard);
      expect(performance.fretboardPositionsByNoteId.keys, ['g']);
      expect(performance.fretboardPositionsByNoteId['g']!.fret, 3);
      final saved = writer.canonicalSaveForBlock(block.id)!;
      expect(saved.id, block.saveId);
      expect(saved.origin, SaveOrigin.writer);
      expect(saved.folderId, originalSave.folderId);
      expect(saved.name, variation.name);
      final snapshot = saved.snapshot as WriterBlockSnapshot;
      expect(snapshot.melodyPattern!.toJson(), copy.toJson());
      expect(snapshot.melodyPerformance!.toJson(), performance.toJson());
      expect(block.embedded!.toJson(), snapshot.toJson());
      expect(
        library().writerLinks.where((l) => l.saveId == saved.id).single.blockId,
        block.id,
      );
      expect(
        library().writerLinks.where((l) => l.saveId == originalSave.id),
        hasLength(2),
      );

      writer.saveMelodyPattern(copy.copyWith(notes: [copy.notes.last]));
      final edited =
          writer.canonicalSaveForBlock(block.id)!.snapshot
              as WriterBlockSnapshot;
      expect(edited.melodyPattern!.notes, hasLength(1));
      expect(sourceLane().toJson(), original);
      expect(
        writer.canonicalSaveForBlock('riff')!.toJson(),
        originalSave.toJson(),
      );
      expect(
        project()
            .melodyPerformancesByPatternId[variation.id]!
            .fretboardPositionsByNoteId,
        hasLength(3),
      );
    });

    test('round-trips through the journal and undoes in one step', () async {
      final before = project().toJson();
      final history = writer.undoCount;
      expect(await save(), isTrue);
      final after = project().toJson();
      final block = project().sections.single.lanes.last.blocks.single;
      final saved = writer.canonicalSaveForBlock(block.id)!;
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.containsKey(writerSaveSyncJournalStorageKey), isFalse);
      final stored = deserialiseState(prefs.getString(saveSystemStorageKey)!)!;
      expect(
        stored.saves.singleWhere((s) => s.id == block.saveId).snapshot.toJson(),
        block.embedded!.toJson(),
      );
      final reopened = ProviderContainer();
      addTearDown(reopened.dispose);
      await reopened.read(songwriterSessionsProvider.notifier).hydrate();
      expect(
        reopened.read(songwriterSessionsProvider)[projectId]!.toJson(),
        after,
      );

      expect(writer.undoCount, history + 1);
      expect(writer.undo(), isTrue);
      expect(project().toJson(), before);
      expect(library().writerLinks.any((l) => l.blockId == block.id), isFalse);
      // Undo unlinks the placement; the library retains the Save in its
      // original category as long as that folder exists.
      expect(
        library().saves.singleWhere((s) => s.id == block.saveId).toJson(),
        saved.toJson(),
      );
      expect(writer.redo(), isTrue);
      expect(project().toJson(), after);
      expect(writer.canonicalSaveForBlock(block.id)!.id, block.saveId);
      expect(library().saves, hasLength(2));
    });

    test(
      'refuses stale targets, empty or invalid takes and a write fence',
      () async {
        final before = project();
        final saves = library();
        final revision = writer.historyRevision;
        final writes = storage.journalWrites;
        for (final attempt in [
          () => save(sectionId: 'missing'),
          () => save(laneId: 'missing'),
          () => save(blockId: 'missing'),
          () => save(pattern: variation.copyWith(id: 'different')),
          () => save(pattern: variation.copyWith(name: '  ')),
          () => save(pattern: variation.copyWith(notes: [])),
          () => save(pattern: variation.copyWith(lengthTicks: 0)),
          () => save(pattern: variation.copyWith(lengthTicks: 33 * 16)),
          () => save(
            pattern: variation.copyWith(
              notes: [
                ...variation.notes,
                variation.notes.first.copyWith(midiNote: 65),
              ],
            ),
          ),
          () => save(
            pattern: variation.copyWith(
              notes: [variation.notes.first.copyWith(midiNote: 128)],
            ),
          ),
          () => save(
            pattern: variation.copyWith(
              notes: [variation.notes.first.copyWith(durationTicks: 0)],
            ),
          ),
        ]) {
          expect(await attempt(), isFalse);
          expect(writer.lastHarmonyMutationError, isNotEmpty);
        }
        final fence = container.read(writerProjectWriteFenceProvider.notifier);
        fence.state = true;
        expect(await save(), isFalse);
        expect(fence.state, isTrue);
        fence.state = false;
        expect(project(), same(before));
        expect(library(), same(saves));
        expect(writer.historyRevision, revision);
        expect(storage.journalWrites, writes);
        expect(await save(), isTrue);
        expect(writer.lastHarmonyMutationError, isNull);
      },
    );

    test(
      'does not clip the last note at the section or editor limit',
      () async {
        for (final (bars, endTick) in [(8, 7 * 16 + 1), (40, 32 * 16 + 1)]) {
          writer.setSectionLength('verse', bars);
          final before = project();
          final saves = library();
          final revision = writer.historyRevision;
          final tooLong = variation.copyWith(
            notes: [
              variation.notes.first.copyWith(
                startTick: 0,
                durationTicks: endTick,
              ),
            ],
          );
          expect(await save(pattern: tooLong), isFalse);
          expect(writer.lastHarmonyMutationError, isNotEmpty);
          expect(project(), same(before));
          expect(library(), same(saves));
          expect(writer.historyRevision, revision);
        }
      },
    );

    test('rejects an unresolved source even with a cached pattern', () async {
      final saves = container.read(saveSystemProvider.notifier);
      saves.state = library().copyWith(saves: []);
      final before = project();
      expect(await save(), isFalse);
      expect(writer.lastHarmonyMutationError, isNotEmpty);
      expect(project(), same(before));
      expect(library().saves, isEmpty);
    });

    test(
      'does not reconcile a changed canonical melody over the source',
      () async {
        final before = project();
        final saveEntry = library().saves.single;
        final canonical = saveEntry.snapshot as WriterBlockSnapshot;
        final changed = saveEntry.copyWith(
          snapshot: WriterBlockSnapshot(
            laneKind: SongLaneKind.melody,
            melodyPattern: canonical.melodyPattern!.copyWith(
              name: 'New version',
            ),
            melodyPerformance: canonical.melodyPerformance,
          ),
        );
        final stale = library().copyWith(saves: [changed]);
        container.read(saveSystemProvider.notifier).state = stale;
        expect(await save(), isFalse);
        expect(writer.lastHarmonyMutationError, isNotEmpty);
        expect(project(), same(before));
        expect(library(), same(stale));
      },
    );

    test('a rejected journal publishes no copy and permits retry', () async {
      final before = project();
      final saves = library();
      final revision = writer.historyRevision;
      storage.rejectJournal = true;
      expect(await save(), isFalse);
      expect(writer.lastHarmonyMutationError, isNotEmpty);
      expect(project(), same(before));
      expect(library(), same(saves));
      expect(writer.historyRevision, revision);
      expect(container.read(writerProjectWriteFenceProvider), isFalse);
      storage.rejectJournal = false;
      expect(await save(), isTrue);
      expect(library().saves, hasLength(2));
    });

    test(
      'keeps an accepted journal for startup if replay also fails',
      () async {
        final before = project();
        storage.rejectDraft = true;
        expect(await save(), isFalse);
        expect(writer.lastHarmonyMutationError, contains('Restart'));
        expect(project(), same(before));
        expect(container.read(writerProjectWriteFenceProvider), isTrue);
        final prefs = await SharedPreferences.getInstance();
        final journal = prefs.getString(writerSaveSyncJournalStorageKey)!;
        expect(isValidWriterSaveSyncJournal(journal), isTrue);
        expect(await save(), isFalse);
        expect(prefs.getString(writerSaveSyncJournalStorageKey), journal);
      },
    );
  });
}
