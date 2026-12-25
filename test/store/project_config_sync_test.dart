import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:muzician/models/project_config.dart';
import 'package:muzician/models/songwriter.dart';
import 'package:muzician/store/fretboard_store.dart';
import 'package:muzician/store/piano_roll_store.dart';
import 'package:muzician/store/project_config_sync.dart';
import 'package:muzician/store/save_system_store.dart';
import 'package:muzician/store/songwriter_sessions_store.dart';
import 'package:muzician/store/songwriter_store.dart';
import 'package:muzician/store/writer_save_sync_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  /// A selected project with the sync mounted, as `main.dart` leaves it.
  Future<(ProviderContainer, String)> openProject({
    ProjectConfig config = const ProjectConfig(
      tempo: 120,
      keyRootPc: 0,
      keyScaleName: 'major',
    ),
  }) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final saveSystem = container.read(saveSystemProvider.notifier);
    final projectId = saveSystem.createProject('Song', config)!;
    saveSystem.selectProject(projectId);
    container.read(projectConfigSyncProvider);
    await Future<void>.delayed(Duration.zero);
    return (container, projectId);
  }

  /// Writes everything [container] still holds, then starts a new app on the
  /// same storage.
  Future<ProviderContainer> restart(ProviderContainer container) async {
    await container.read(songwriterSessionsProvider.notifier).flush();
    await container.read(writerSaveSyncProvider.notifier).drain();
    final next = ProviderContainer();
    addTearDown(next.dispose);
    await next.read(saveSystemProvider.notifier).hydrate();
    await next.read(songwriterSessionsProvider.notifier).hydrate();
    next.read(songwriterProvider);
    next.read(projectConfigSyncProvider);
    await Future<void>.delayed(Duration.zero);
    return next;
  }

  ProjectConfig configOf(ProviderContainer container, String projectId) =>
      container
          .read(saveSystemProvider)
          .folders
          .singleWhere((folder) => folder.id == projectId)
          .projectConfig!;

  test(
    'a Writer tempo is stored in the project and survives a restart',
    () async {
      final (container, projectId) = await openProject();
      final writer = container.read(songwriterProvider.notifier);

      writer.setTempo(159);
      await Future<void>.delayed(Duration.zero);
      expect(container.read(songwriterProvider).config.tempo, 159);
      expect(configOf(container, projectId).tempo, 159);
      expect(container.read(pianoRollProvider).config.tempo, 159);

      final next = await restart(container);
      expect(next.read(songwriterProvider).config.tempo, 159);
      expect(configOf(next, projectId).tempo, 159);
    },
  );

  test('a key change keeps the Writer tempo and its Undo', () async {
    final (container, projectId) = await openProject();
    final writer = container.read(songwriterProvider.notifier);
    writer.addSection(label: 'Verse', lengthBars: 4);
    writer.setTempo(159);
    await Future<void>.delayed(Duration.zero);

    await container
        .read(saveSystemProvider.notifier)
        .applyProjectConfig(
          projectId,
          configOf(
            container,
            projectId,
          ).copyWith(keyRootPc: 9, keyScaleName: 'minor'),
          retrofit: true,
        );
    await Future<void>.delayed(Duration.zero);

    expect(container.read(songwriterProvider).config.tempo, 159);
    expect(container.read(songwriterProvider).config.keyRoot, 9);
    expect(writer.canUndo, isTrue);
    expect(writer.undo(), isTrue);
    await Future<void>.delayed(Duration.zero);
    expect(container.read(songwriterProvider).sections, isEmpty);
    expect(container.read(songwriterProvider).config.tempo, 159);
    expect(container.read(songwriterProvider).config.keyRoot, 9);
    expect(configOf(container, projectId).tempo, 159);
  });

  test('a Writer meter is stored in the project', () async {
    final (container, projectId) = await openProject();
    container
        .read(songwriterProvider.notifier)
        .setMeter(beatsPerBar: 6, beatUnit: 8);
    await Future<void>.delayed(Duration.zero);

    final config = configOf(container, projectId);
    expect((config.beatsPerBar, config.beatUnit), (6, 8));
    expect(config.tempo, 120);
    final writerConfig = container.read(songwriterProvider).config;
    expect((writerConfig.beatsPerBar, writerConfig.beatUnit), (6, 8));
  });

  test('a rename outside the Writer reaches it and survives Undo', () async {
    final (container, projectId) = await openProject();
    final writer = container.read(songwriterProvider.notifier);
    writer.addSection(label: 'Verse', lengthBars: 4);

    container
        .read(saveSystemProvider.notifier)
        .renameProject(projectId, 'Renamed');
    await Future<void>.delayed(Duration.zero);
    expect(container.read(songwriterProvider).name, 'Renamed');

    expect(writer.undo(), isTrue);
    await Future<void>.delayed(Duration.zero);
    expect(container.read(songwriterProvider).sections, isEmpty);
    expect(container.read(songwriterProvider).name, 'Renamed');
    expect(container.read(selectedProjectProvider)!.name, 'Renamed');

    final next = await restart(container);
    expect(next.read(songwriterProvider).name, 'Renamed');
  });

  test('a Writer tempo leaves the instrument scale highlight alone', () async {
    final (container, _) = await openProject();
    expect(container.read(fretboardProvider).highlightedNotes, isNotEmpty);
    // The user turned the highlight off on the Fretboard.
    container.read(fretboardProvider.notifier).setHighlightedNotes(const []);
    container.read(activeScaleProvider.notifier).state = null;

    container.read(songwriterProvider.notifier).setTempo(159);
    await Future<void>.delayed(Duration.zero);

    expect(container.read(fretboardProvider).highlightedNotes, isEmpty);
    expect(container.read(activeScaleProvider), isNull);
  });

  test(
    'startup sync: the project config wins over a stale draft, no history',
    () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final saveSystem = container.read(saveSystemProvider.notifier);
      const authoritative = ProjectConfig(
        tempo: 120,
        beatsPerBar: 4,
        beatUnit: 4,
        keyRootPc: 0,
        keyScaleName: 'major',
      );
      final projectId = saveSystem.createProject('Writer', authoritative)!;
      saveSystem.selectProject(projectId);

      // A draft written before the Writer stored its tempo in the project.
      final writerSessions = container.read(
        songwriterSessionsProvider.notifier,
      );
      writerSessions.put(
        projectId,
        const SongwriterProjectSnapshot(
          name: 'Old name',
          config: SongwriterConfig(
            tempo: 137,
            beatsPerBar: 3,
            beatUnit: 4,
            keyRoot: 2,
            keyScaleName: 'minor',
          ),
        ),
      );

      final writer = container.read(songwriterProvider.notifier);
      expect(container.read(songwriterProvider).config.tempo, 137);

      container.read(projectConfigSyncProvider);
      await Future<void>.delayed(Duration.zero);

      final writerConfig = container.read(songwriterProvider).config;
      expect(writerConfig.tempo, 120);
      expect(writerConfig.beatsPerBar, 4);
      expect(writerConfig.keyRoot, 0);
      expect(writerConfig.keyScaleName, 'major');
      expect(container.read(songwriterProvider).name, 'Writer');
      expect(writer.canUndo, isFalse);
    },
  );

  test('tempo and key changes keep Undo, a meter change clears it', () async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final saveSystem = container.read(saveSystemProvider.notifier);
    const initial = ProjectConfig(
      tempo: 120,
      keyRootPc: 0,
      keyScaleName: 'major',
    );
    final projectId = saveSystem.createProject('Writer', initial)!;
    saveSystem.selectProject(projectId);
    container.read(projectConfigSyncProvider);
    await Future<void>.delayed(Duration.zero);

    final writer = container.read(songwriterProvider.notifier);
    writer.addSection(label: 'Verse', lengthBars: 4);
    expect(writer.canUndo, isTrue);

    saveSystem.updateProjectConfig(projectId, initial);
    await Future<void>.delayed(Duration.zero);
    expect(writer.canUndo, isTrue);

    const retimed = ProjectConfig(
      tempo: 96,
      keyRootPc: 2,
      keyScaleName: 'minor',
    );
    saveSystem.updateProjectConfig(projectId, retimed);
    await Future<void>.delayed(Duration.zero);
    expect(container.read(songwriterProvider).config.tempo, 96);
    expect(container.read(songwriterProvider).config.keyRoot, 2);
    expect(writer.undoCount, 1);

    saveSystem.updateProjectConfig(projectId, retimed.copyWith(beatsPerBar: 3));
    await Future<void>.delayed(Duration.zero);
    expect(container.read(songwriterProvider).config.beatsPerBar, 3);
    expect(writer.canUndo, isFalse);
    expect(writer.undo(), isFalse);
  });
}
