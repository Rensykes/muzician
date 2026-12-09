import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:muzician/features/songwriter/songwriter_screen_sheet.dart';
import 'package:muzician/models/save_system.dart';
import 'package:muzician/schema/rules/muzician_exchange_import_rules.dart';
import 'package:muzician/store/save_system_store.dart';
import 'package:muzician/store/songwriter_store.dart';
import 'package:muzician/store/writer_save_sync_store.dart';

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

/// Picks the FACGCE exchange file, as the system file picker would.
class _FacgcePicker extends FilePicker {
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
    final bytes = File(
      'test/fixtures/muzician_exchange_facgce.json',
    ).readAsBytesSync();
    return FilePickerResult([
      PlatformFile(
        name: 'facgce.muzician.json',
        size: bytes.length,
        bytes: bytes,
      ),
    ]);
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('Import creates the song project without one selected', (
    tester,
  ) async {
    FilePicker.platform = _FacgcePicker();
    final container = ProviderContainer(
      overrides: [
        writerSaveSyncStorageProvider.overrideWithValue(_MemoryStorage()),
      ],
    );
    addTearDown(container.dispose);
    // A fresh install: only the spare Dump folder, no project.
    final saves = container.read(saveSystemProvider.notifier);
    saves.selectProject(saves.ensureDumpFolder());

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: Scaffold(body: SongwriterScreenSheet())),
      ),
    );
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('writerMenuButton')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('writerMenuTile_import')));
    // The picker, the bundled schema and the save transaction are real I/O.
    for (var attempt = 0; attempt < 20; attempt++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump(const Duration(milliseconds: 100));
      if (find.textContaining('Imported “').evaluate().isNotEmpty) break;
    }

    expect(find.textContaining('Could not'), findsNothing);
    expect(
      find.textContaining(
        'Imported “FACGCE riff – sviluppo in quattro sezioni”. '
        '12 Fretboard and 12 Piano shapes added to the Harmony library',
      ),
      findsOneWidget,
    );
    final saveState = container.read(saveSystemProvider);
    final project = saveState.folders.singleWhere(
      (folder) => folder.id == saveState.selectedProjectId,
    );
    expect(project.kind, SaveFolderKind.project);
    expect(project.name, 'FACGCE riff – sviluppo in quattro sezioni');
    expect(project.projectConfig?.tempo, 86);
    expect(
      saveState.folders.where(
        (folder) =>
            folder.parentId == project.id &&
            folder.name == muzicianExchangeLibraryFolderName,
      ),
      hasLength(1),
    );
    expect(container.read(songwriterProvider).sections, hasLength(4));
    await tester.pump(const Duration(seconds: 10));
    await tester.pumpAndSettle();
  });
}
