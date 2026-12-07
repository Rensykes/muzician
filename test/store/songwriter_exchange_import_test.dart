import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:muzician/models/harmony_lane_instrument.dart';
import 'package:muzician/models/project_config.dart';
import 'package:muzician/models/save_system.dart';
import 'package:muzician/schema/rules/muzician_exchange_import_rules.dart';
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
    final imported = importMuzicianExchange(
      File('test/fixtures/muzician_exchange_facgce.json').readAsStringSync(),
      schema: schema,
    );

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
}
