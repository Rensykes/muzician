import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:muzician/features/songwriter/songwriter_header.dart';
import 'package:muzician/models/project_config.dart';
import 'package:muzician/store/project_config_sync.dart';
import 'package:muzician/store/save_system_store.dart';
import 'package:muzician/store/settings_store.dart';
import 'package:muzician/store/songwriter_store.dart';
import 'package:muzician/ui/project_config_sheet.dart';
import 'package:muzician/ui/transport_strip.dart';
import 'package:muzician/utils/note_utils.dart' show NoteSpelling;
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/studio_host.dart';

void main() {
  setUpAll(loadAppFont);
  setUp(() => SharedPreferences.setMockInitialValues({}));

  ProviderContainer makeContainer({
    ProjectConfig? config = const ProjectConfig(),
  }) {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    if (config != null) {
      final saves = container.read(saveSystemProvider.notifier);
      saves.selectProject(saves.createProject('Key test', config)!);
      container.read(projectConfigSyncProvider);
    }
    container
        .read(songwriterProvider.notifier)
        .addSection(label: 'Verse', lengthBars: 4);
    return container;
  }

  for (final target in ['writerKey', 'writerMeter']) {
    testWidgets('$target opens Project settings', (tester) async {
      useWindow(tester, const Size(390, 844));
      await pumpStudio(
        tester,
        makeContainer(),
        child: const SongwriterHeader(),
      );
      await tester.tap(find.byKey(Key(target)));
      await tester.pumpAndSettle();
      expect(find.byType(ProjectConfigSheet), findsOneWidget);
    });
  }

  testWidgets('a key set in Project settings reaches header and song', (
    tester,
  ) async {
    useWindow(tester, const Size(390, 844));
    final container = makeContainer();
    await pumpStudio(tester, container, child: const SongwriterHeader());
    expect(find.text('Key'), findsOneWidget);

    await tester.tap(find.byKey(const Key('writerKey')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('C'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('minor'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Apply'));
    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();
    // A new key asks first; Cancel changes nothing and stays in the settings.
    expect(find.text('Set project key?'), findsOneWidget);
    await tester.tap(find.text('Cancel').last);
    await tester.pumpAndSettle();
    expect(find.byType(ProjectConfigSheet), findsOneWidget);
    expect(container.read(songwriterProvider).config.keyRoot, isNull);

    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Set key'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 600));

    expect(find.byType(ProjectConfigSheet), findsNothing);
    expect(container.read(songwriterProvider).config.keyRoot, 0);
    expect(find.text('Cm'), findsOneWidget);
  });

  testWidgets('a new tempo is applied without a question', (tester) async {
    useWindow(tester, const Size(390, 844));
    final container = makeContainer();
    await pumpStudio(tester, container, child: const SongwriterHeader());
    await tester.tap(find.byKey(const Key('writerMeter')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, '97');
    await tester.ensureVisible(find.text('Apply'));
    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 600));

    expect(find.byType(ProjectConfigSheet), findsNothing);
    expect(container.read(selectedProjectProvider)?.projectConfig?.tempo, 97);
    expect(container.read(songwriterProvider).config.tempo, 97);
  });

  testWidgets('without a project the key offers one instead of doing nothing', (
    tester,
  ) async {
    useWindow(tester, const Size(390, 844));
    await pumpStudio(
      tester,
      makeContainer(config: null),
      child: const SongwriterHeader(),
    );
    await tester.tap(find.byKey(const Key('writerKey')));
    await tester.pumpAndSettle();
    expect(find.text('This song has no project yet'), findsOneWidget);
    expect(
      find.textContaining('Name, meter and key belong to a project.'),
      findsOneWidget,
    );
  });

  testWidgets('the key follows the spelling and the room there is', (
    tester,
  ) async {
    useWindow(tester, const Size(844, 390));
    final container = makeContainer(config: null);
    container.read(songwriterProvider.notifier).setKey(3, 'minor');
    final settings = container.read(settingsProvider.notifier);
    await settings.setNoteSpelling(NoteSpelling.flats);
    await pumpStudio(tester, container, child: const SongwriterHeader());
    expect(find.text('Eb minor'), findsOneWidget);

    await settings.setNoteSpelling(NoteSpelling.sharps);
    await tester.pumpAndSettle();
    expect(find.text('D# minor'), findsOneWidget);
    expect(container.read(songwriterProvider).config.keyRoot, 3);

    tester.view.physicalSize = const Size(390, 844);
    await tester.pumpAndSettle();
    expect(find.text('D#m'), findsOneWidget);
    expect(find.bySemanticsLabel('Key: D# minor'), findsOneWidget);

    // A lone letter after the meter would read as a time signature.
    container.read(songwriterProvider.notifier).setKey(0, 'major');
    await tester.pumpAndSettle();
    expect(find.text('C maj'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 600));
  });

  testWidgets('BPM opens the Roll\'s tempo sheet on the song', (tester) async {
    useWindow(tester, const Size(390, 844));
    final container = makeContainer(config: const ProjectConfig(tempo: 159));
    await pumpStudio(tester, container, child: const SongwriterHeader());
    await tester.tap(find.byKey(const Key('writerTempo')));
    await tester.pumpAndSettle();
    expect(find.byType(BpmSheet), findsOneWidget);

    // A drag writes the tempo once, when the finger leaves.
    final revisions = <int>[];
    container.listen(
      songwriterProvider.select((p) => p.config.tempo),
      (_, tempo) => revisions.add(tempo),
    );
    await tester.drag(find.byType(Slider), const Offset(60, 0));
    await tester.pumpAndSettle();
    expect(revisions, hasLength(1));
    expect(revisions.single, greaterThan(159));
    await tester.pump(const Duration(milliseconds: 600));
  });
}
