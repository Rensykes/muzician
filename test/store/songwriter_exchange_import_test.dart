import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:muzician/features/songwriter/songwriter_import_flow.dart';
import 'package:muzician/models/harmony_lane_instrument.dart';
import 'package:muzician/models/project_config.dart';
import 'package:muzician/models/save_system.dart';
import 'package:muzician/schema/rules/muzician_exchange_import_rules.dart';
import 'package:muzician/schema/rules/save_system_rules.dart'
    show resolveSaveInProject;
import 'package:muzician/schema/rules/songwriter_playback_rules.dart';
import 'package:muzician/schema/rules/songwriter_rules.dart'
    show hasHarmonyContent, isWriterEligibleHarmonySnapshot;
import 'package:muzician/store/save_system_store.dart';
import 'package:muzician/store/songwriter_sessions_store.dart';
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

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('importing an exchange file opens it as a new Writer project', () async {
    final container = ProviderContainer(
      overrides: [
        writerSaveSyncStorageProvider.overrideWithValue(_MemoryStorage()),
      ],
    );
    addTearDown(container.dispose);

    final saves = container.read(saveSystemProvider.notifier);
    final outgoingId = saves.createProject(
      'Current project',
      const ProjectConfig(tempo: 108),
    )!;
    saves.selectProject(outgoingId);
    final writer = container.read(songwriterProvider.notifier);

    final schema =
        jsonDecode(
              File(
                'schemas/muzician-exchange.v1.schema.json',
              ).readAsStringSync(),
            )
            as Map<String, dynamic>;
    final exchange = importMuzicianExchange(
      File('test/fixtures/muzician_exchange_facgce.json').readAsStringSync(),
      schema: schema,
    );
    final imported = exchange.project;

    final result = await writer.createSaveProject(
      name: muzicianExchangeProjectName(imported.name),
      defaultHarmonyInstrument: HarmonyLaneInstrument.fretboard,
      projectConfig: ProjectConfig(
        keyRootPc: imported.config.keyRoot,
        keyScaleName: imported.config.keyScaleName,
        tempo: imported.config.tempo,
        beatsPerBar: imported.config.beatsPerBar,
        beatUnit: imported.config.beatUnit,
        defaultHarmonyInstrument: HarmonyLaneInstrument.fretboard,
      ),
      initialSession: imported,
      initialLibrary: muzicianExchangeLibrarySeed(exchange),
    );

    expect(result.status, WriterProjectCreationStatus.created);
    final state = container.read(songwriterProvider);
    expect(state.name, 'FACGCE riff – sviluppo in quattro sezioni');
    expect(state.config.tempo, 86);
    expect(state.config.keyRoot, 3);
    expect(state.config.keyScaleName, 'major');
    expect(state.sections.map((section) => section.label).toList(), [
      'Strofa',
      'Pre-ritornello',
      'Ritornello',
      'Bridge',
    ]);
    expect(
      state.sections.first.lanes.single.blocks.first.chordSymbol,
      'AbMaj9',
    );

    final saveState = container.read(saveSystemProvider);
    final projectId = saveState.selectedProjectId!;
    expect(projectId, result.projectId);
    final folder = saveState.folders
        .where((candidate) => candidate.id == projectId)
        .single;
    expect(folder.kind, SaveFolderKind.project);
    expect(folder.projectConfig?.tempo, 86);
    expect(folder.projectConfig?.keyRootPc, 3);
    expect(folder.projectConfig?.keyScaleName, 'major');
    // The imported session materialized its Writer structure.
    expect(
      saveState.folders.where(
        (candidate) =>
            candidate.writerSectionId == state.sections.first.id &&
            candidate.parentId == projectId,
      ),
      isNotEmpty,
    );
    // The outgoing project keeps its own session.
    expect(saveState.folders.any((f) => f.id == outgoingId), isTrue);

    // Every chord shape is in the project's Harmony library, in one folder.
    final libraryFolder = saveState.folders.singleWhere(
      (candidate) =>
          candidate.parentId == projectId &&
          candidate.name == muzicianExchangeLibraryFolderName,
    );
    final library = saveState.saves
        .where((save) => save.folderId == libraryFolder.id)
        .toList();
    expect(library, hasLength(24));
    for (final save in library) {
      final snapshot = save.snapshot as HarmonyChordSnapshot;
      expect(hasHarmonyContent(snapshot.writerBlock), isTrue);
      expect(isWriterEligibleHarmonySnapshot(snapshot), isTrue);
    }
    for (final instrument in HarmonyLaneInstrument.values) {
      expect(
        library.where(
          (save) =>
              (save.snapshot as HarmonyChordSnapshot).harmonyInstrument ==
              instrument,
        ),
        hasLength(12),
      );
    }
    // Each sub-bar chord resolves to its Fretboard and Piano saves.
    for (final section in state.sections) {
      for (final block in section.lanes.single.blocks) {
        for (final segment in block.chordSegments) {
          final resolved = [
            for (final id in segment.librarySaveIds)
              resolveSaveInProject(saveState, projectId, id)!,
          ];
          expect(resolved.map((save) => save.name), [
            segment.chordSymbol,
            segment.chordSymbol,
          ]);
          expect(
            resolved.map(
              (save) =>
                  (save.snapshot as HarmonyChordSnapshot).harmonyInstrument,
            ),
            HarmonyLaneInstrument.values,
          );
        }
      }
    }
    // Playback sounds the library shapes, on the file's beats.
    final events = flattenPlaybackEvents(
      state,
      saveState.saves,
      projectId: projectId,
      folders: saveState.folders,
    );
    expect(events.first.tick, 0);
    expect(events.first.midiNotes, [44, 48, 51, 58, 63, 67]);
    expect(events[1].tick, 8);
    expect(events[1].midiNotes, [46, 53, 62, 63]); // Fsus13/Bb shape

    // A later key change keeps the numerals written in the file.
    writer.syncProjectConfig(
      tempo: 86,
      beatsPerBar: 4,
      beatUnit: 4,
      keyRoot: 0,
      keyScaleName: 'major',
    );
    await container.read(writerSaveSyncProvider.notifier).drain();
    await Future<void>.delayed(Duration.zero);
    final rekeyed = container.read(songwriterProvider);
    expect(rekeyed.config.keyRoot, 0);
    final ritornello = rekeyed.sections[2].lanes.single.blocks;
    expect(ritornello.first.romanNumeral, 'Imaj7');
    expect(ritornello[1].romanNumeral, 'Vadd11 (basso sul 7)');
    expect(
      rekeyed.sections.first.lanes.single.blocks.first.chordSegments
          .map((segment) => segment.romanNumeral)
          .toList(),
      ['IVmaj9', 'Vadd11'],
    );
  });

  group('an import needs no project to start from', () {
    Future<WriterProjectCreationResult> importFacgce(
      ProviderContainer container,
    ) {
      final exchange = importMuzicianExchange(
        File('test/fixtures/muzician_exchange_facgce.json').readAsStringSync(),
        schema:
            jsonDecode(
                  File(
                    'schemas/muzician-exchange.v1.schema.json',
                  ).readAsStringSync(),
                )
                as Map<String, dynamic>,
      );
      final config = exchange.project.config;
      return container
          .read(songwriterProvider.notifier)
          .createSaveProject(
            name: 'FACGCE',
            defaultHarmonyInstrument: HarmonyLaneInstrument.fretboard,
            projectConfig: ProjectConfig(
              keyRootPc: config.keyRoot,
              keyScaleName: config.keyScaleName,
              tempo: config.tempo,
              beatsPerBar: config.beatsPerBar,
              beatUnit: config.beatUnit,
            ),
            initialSession: exchange.project,
            initialLibrary: muzicianExchangeLibrarySeed(exchange),
            requireSelectedProject: false,
          );
    }

    test('with the Dump selected, it keeps the Dump sketch', () async {
      final container = ProviderContainer(
        overrides: [
          writerSaveSyncStorageProvider.overrideWithValue(_MemoryStorage()),
        ],
      );
      addTearDown(container.dispose);
      final saves = container.read(saveSystemProvider.notifier);
      final dumpId = saves.ensureDumpFolder();
      saves.selectProject(dumpId);
      final writer = container.read(songwriterProvider.notifier);
      writer.addSection(label: 'Dump idea', lengthBars: 2);
      await container.read(writerSaveSyncProvider.notifier).drain();
      final dumpSketch = container.read(songwriterProvider);

      final result = await importFacgce(container);

      expect(result.status, WriterProjectCreationStatus.created);
      final saveState = container.read(saveSystemProvider);
      expect(saveState.selectedProjectId, result.projectId);
      expect(
        saveState.folders
            .singleWhere((folder) => folder.id == result.projectId)
            .kind,
        SaveFolderKind.project,
      );
      expect(container.read(songwriterProvider).sections, hasLength(4));
      expect(
        container
            .read(songwriterSessionsProvider)[dumpId]
            ?.sections
            .map((section) => section.label),
        dumpSketch.sections.map((section) => section.label),
      );
    });

    test('with nothing selected, it still creates the project', () async {
      final container = ProviderContainer(
        overrides: [
          writerSaveSyncStorageProvider.overrideWithValue(_MemoryStorage()),
        ],
      );
      addTearDown(container.dispose);
      expect(container.read(saveSystemProvider).selectedProjectId, isNull);

      final result = await importFacgce(container);

      expect(result.status, WriterProjectCreationStatus.created);
      expect(
        container.read(saveSystemProvider).selectedProjectId,
        result.projectId,
      );
      expect(container.read(songwriterProvider).config.tempo, 86);
    });

    test('New project still needs a project to start from', () async {
      final container = ProviderContainer(
        overrides: [
          writerSaveSyncStorageProvider.overrideWithValue(_MemoryStorage()),
        ],
      );
      addTearDown(container.dispose);

      final result = await container
          .read(songwriterProvider.notifier)
          .createSaveProject(
            name: 'Blank',
            defaultHarmonyInstrument: HarmonyLaneInstrument.fretboard,
          );

      expect(result.status, WriterProjectCreationStatus.noSelectedProject);
    });
  });
}
