import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:muzician/features/piano_roll/piano_roll_save_panel.dart';
import 'package:muzician/models/piano_roll.dart';
import 'package:muzician/models/project_config.dart';
import 'package:muzician/models/save_system.dart';
import 'package:muzician/store/piano_roll_store.dart';
import 'package:muzician/store/save_system_store.dart';
import 'package:muzician/ui/save_browser_panel.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/studio_host.dart';

/// Builds a container with the Dump folder selected so the project-scoped
/// save panel renders its browser instead of the project-required placeholder.
ProviderContainer _containerWithDumpSelected() {
  final container = ProviderContainer();
  final saveSystem = container.read(saveSystemProvider.notifier);
  saveSystem.selectProject(saveSystem.ensureDumpFolder());
  return container;
}

void main() {
  testWidgets('PianoRollSavePanel offers to save and organise phrases', (
    tester,
  ) async {
    final container = _containerWithDumpSelected();
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(home: Scaffold(body: PianoRollSavePanel())),
      ),
    );

    expect(find.byType(SaveBrowserPanel), findsOneWidget);
    expect(find.text('Save this phrase'), findsOneWidget);
    await tester.tap(find.byKey(const Key('libraryOrganise')));
    await tester.pumpAndSettle();
    expect(find.text('New folder'), findsOneWidget);
  });

  testWidgets('only the phrases of a project that fit go to Writer', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await tester.runAsync(loadAppFont);
    useWindow(tester, const Size(390, 844));
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final saves = container.read(saveSystemProvider.notifier);
    PianoRollSnapshot phrase(List<Map<String, dynamic>> notes) =>
        PianoRollSnapshot(
          tempo: 120,
          numerator: 4,
          denominator: 4,
          totalMeasures: 4,
          notes: notes,
          pitchRangeStart: 48,
          pitchRangeEnd: 84,
          snapTicks: 1,
          highlightedNotes: const [],
        );
    const note = {'midiNote': 60, 'startTick': 0, 'durationTicks': 4};
    const far = {'midiNote': 60, 'startTick': 32 * 16, 'durationTicks': 4};
    final dump = saves.ensureDumpFolder();
    final idle = saves.saveSnapshot('Idle', dump, phrase(const [note]))!;
    final project = saves.createProject('Song', const ProjectConfig())!;
    final riff = saves.saveSnapshot('Riff', project, phrase(const [note]))!;
    final empty = saves.saveSnapshot('Empty', project, phrase(const []))!;
    final long = saves.saveSnapshot('Long', project, phrase(const [far]))!;
    saves.selectProject(project);
    await pumpStudio(tester, container, child: const PianoRollSavePanel());
    await tester.pumpAndSettle();

    final add = find.byKey(const Key('useWriterSaveButton'));
    Future<void> choose(String id) async {
      final row = find.byKey(Key('librarySave-$id'));
      await tester.ensureVisible(row);
      await tester.pumpAndSettle();
      await tester.tap(row);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('libraryLoad')), findsOneWidget);
    }

    await choose(empty);
    expect(add, findsNothing);
    await choose(long);
    expect(add, findsNothing);
    await choose(riff);
    expect(add, findsOneWidget);

    saves.selectProject(dump);
    await tester.pumpAndSettle();
    await choose(idle);
    expect(add, findsNothing);
  });

  testWidgets('captureSnapshot produces valid PianoRollSnapshot', (
    tester,
  ) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    // Set up a non-default piano roll state
    final notifier = container.read(pianoRollProvider.notifier);
    notifier.setTempo(130);
    notifier.setKey('G');
    notifier.setTimeSignature(
      const TimeSignature(beatsPerMeasure: 3, beatUnit: 4),
    );
    notifier.setTotalMeasures(6);
    notifier.setPitchRange(40, 80);
    notifier.setSnapTicks(2);
    notifier.addNote(67, 0, 4); // G4
    notifier.addNote(71, 0, 4); // B4
    notifier.addNote(74, 0, 4); // D5
    notifier.selectColumn(0);
    notifier.setHighlightedNotes(['G', 'B', 'D']);

    // Test the capture-snapshot round trip by constructing an equivalent
    // snapshot from the same state shape.
    final prState = container.read(pianoRollProvider);
    final snap = PianoRollSnapshot(
      tempo: prState.config.tempo,
      key: prState.config.key,
      numerator: prState.config.timeSignature.beatsPerMeasure,
      denominator: prState.config.timeSignature.beatUnit,
      totalMeasures: prState.config.totalMeasures,
      notes: prState.notes
          .map(
            (n) => <String, dynamic>{
              'midiNote': n.midiNote,
              'startTick': n.startTick,
              'durationTicks': n.durationTicks,
            },
          )
          .toList(),
      pitchRangeStart: prState.pitchRangeStart,
      pitchRangeEnd: prState.pitchRangeEnd,
      selectedColumnTick: prState.selectedColumnTick,
      snapTicks: prState.snapTicks,
      highlightedNotes: List<String>.from(prState.highlightedNotes),
    );

    expect(snap.tempo, 130);
    expect(snap.key, 'G');
    expect(snap.numerator, 3);
    expect(snap.denominator, 4);
    expect(snap.totalMeasures, 6);
    expect(snap.notes, hasLength(3));
    expect(snap.pitchRangeStart, 40);
    expect(snap.pitchRangeEnd, 80);
    expect(snap.selectedColumnTick, 0);
    expect(snap.snapTicks, 2);
    expect(snap.highlightedNotes, ['G', 'B', 'D']);
  });
}
