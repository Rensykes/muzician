import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:muzician/features/instrument_shared/instrument_screen.dart';
import 'package:muzician/features/instrument_shared/linked_edit.dart';
import 'package:muzician/main.dart';
import 'package:muzician/models/app_theme_variant.dart';
import 'package:muzician/models/fretboard.dart';
import 'package:muzician/models/harmony_lane_instrument.dart';
import 'package:muzician/models/project_config.dart';
import 'package:muzician/models/save_system.dart';
import 'package:muzician/models/songwriter.dart';
import 'package:muzician/store/fretboard_store.dart';
import 'package:muzician/store/piano_store.dart';
import 'package:muzician/store/save_system_store.dart';
import 'package:muzician/store/settings_store.dart';
import 'package:muzician/store/songwriter_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/studio_host.dart';

Finder _byKey(String name) => find.byKey(Key(name));
final _writer = _byKey('addInstrumentSelectionToWriter');
final _confirm = _byKey('confirmWriterImportName');
final _strip = _byKey('linkedEditStrip');

/// The app in a Studio theme, on the workspace of one instrument, with a
/// project open.
Future<ProviderContainer> _openApp(
  WidgetTester tester, {
  required bool guitar,
  Size size = const Size(390, 844),
  double scale = 1,
}) async {
  SharedPreferences.setMockInitialValues({});
  await tester.runAsync(loadAppFont);
  useWindow(tester, size);
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  final container = ProviderContainer();
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(container: container, child: const MuzicianApp()),
  );
  await tester.pumpAndSettle();
  await container
      .read(settingsProvider.notifier)
      .setThemeVariant(
        guitar ? AppThemeVariant.flowLime : AppThemeVariant.flowMint,
      );
  final saves = container.read(saveSystemProvider.notifier);
  saves.selectProject(
    saves.createProject(
      'Night song',
      ProjectConfig(
        defaultHarmonyInstrument: guitar
            ? HarmonyLaneInstrument.fretboard
            : HarmonyLaneInstrument.piano,
      ),
    ),
  );
  await tester.pumpAndSettle();
  container
      .read(songwriterProvider.notifier)
      .addSection(label: 'Part 1', lengthBars: 8);
  await _tap(tester, _byKey(guitar ? 'nav_Fretboard' : 'nav_Piano'));
  return container;
}

void _selectC(ProviderContainer container, {required bool guitar}) {
  if (guitar) {
    container.read(fretboardProvider.notifier)
      ..setInputMode(FretboardInputMode.chord)
      ..loadVoicing(
        const ChordVoicing(positions: [0, 1, 0, 2, 3, null], baseFret: 1),
      );
  } else {
    container.read(pianoProvider.notifier).loadExactMidis([60, 64, 67]);
  }
}

/// Another shape of the same C.
void _moveC(ProviderContainer container, {required bool guitar}) => guitar
    ? container
          .read(fretboardProvider.notifier)
          .loadVoicing(
            const ChordVoicing(positions: [8, 8, 9, 10, 10, 8], baseFret: 8),
          )
    : container.read(pianoProvider.notifier).loadExactMidis([64, 67, 72, 76]);

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

int _tab(WidgetTester tester) =>
    tester.widget<IndexedStack>(find.byType(IndexedStack).first).index!;

SongLane _lane(ProviderContainer container) =>
    container.read(songwriterProvider).sections.single.lanes.first;

SaveEntry _save(ProviderContainer container, SongBlock block) => container
    .read(saveSystemProvider)
    .saves
    .singleWhere((save) => save.id == block.saveId);

/// Adds the C on the instrument to bar 1, then opens it from Writer.
Future<void> _editFromWriter(WidgetTester tester) async {
  final container = ProviderScope.containerOf(
    tester.element(find.byType(IndexedStack).first),
  );
  await _tap(tester, _writer);
  await _tap(tester, _confirm);
  await _openBarInInstrument(tester, container);
}

Future<void> _openBarInInstrument(
  WidgetTester tester,
  ProviderContainer container,
) async {
  await _tap(tester, _byKey('nav_Writer'));
  await _tap(tester, _byKey('writerHarmonyCell_${_lane(container).id}_0_0'));
  await _tap(tester, _byKey('barActionEditInstrument'));
}

void main() {
  for (final guitar in [true, false]) {
    final title = guitar ? 'Fretboard' : 'Piano';
    final tab = guitar ? 0 : 1;

    testWidgets('$title fills four bars without leaving the instrument', (
      tester,
    ) async {
      final container = await _openApp(tester, guitar: guitar);
      _selectC(container, guitar: guitar);
      await tester.pumpAndSettle();

      for (var bar = 0; bar < 4; bar++) {
        // Two taps for each chord, the notice of the last one still showing.
        await tester.tap(_writer);
        await tester.pumpAndSettle();
        await tester.tap(_confirm);
        await tester.pumpAndSettle();
        expect(find.text('Added C · Part 1, bar ${bar + 1}'), findsOneWidget);
        expect(_tab(tester), tab);
      }
      expect(_lane(container).blocks.map((block) => block.startBar), [
        0,
        1,
        2,
        3,
      ]);

      final cells = container.read(fretboardProvider).selectedCells;
      final keys = container.read(pianoProvider).selectedKeys;
      await _tap(tester, find.text('Open Writer'));
      expect(_tab(tester), 3);
      await _tap(tester, _byKey('nav_$title'));
      expect(container.read(fretboardProvider).selectedCells, cells);
      expect(container.read(pianoProvider).selectedKeys, keys);
      expect(guitar ? cells : keys, isNotEmpty);
      expect(tester.takeException(), isNull);
    });

    testWidgets('$title edits a Writer chord and goes back', (tester) async {
      final container = await _openApp(tester, guitar: guitar);
      _selectC(container, guitar: guitar);
      await tester.pumpAndSettle();
      await _editFromWriter(tester);
      expect(_tab(tester), tab);
      expect(find.text('Editing C from Writer'), findsOneWidget);

      _moveC(container, guitar: guitar);
      await tester.pumpAndSettle();
      final live = guitar
          ? fretboardBinding.exactNotes
          : pianoBinding.exactNotes;
      final edited = container.read(live).length;

      // Going back first loses nothing: the edit is there on return.
      await _tap(tester, _byKey('linkedEditBack'));
      expect(_tab(tester), 3);
      expect(find.textContaining('Writer still has the old C'), findsOneWidget);
      await _tap(tester, _byKey('nav_$title'));
      expect(_strip, findsOneWidget);
      expect(container.read(live), hasLength(edited));

      await _tap(tester, _byKey('linkedEditUpdate'));
      expect(find.text('Updated C in Writer.'), findsOneWidget);
      final save = _save(container, _lane(container).blocks.single);
      final native = (save.snapshot as HarmonyChordSnapshot).instrumentState;
      if (native is FretboardSnapshot) {
        expect(native.selectedCells.map((cell) => cell.fret), contains(10));
      } else {
        expect(
          (native as PianoSnapshot).selectedKeys.map((key) => key.midiNote),
          [64, 67, 72, 76],
        );
      }

      await _tap(tester, _byKey('linkedEditBack'));
      expect(_tab(tester), 3);
      await _tap(tester, _byKey('nav_$title'));
      expect(_strip, findsNothing);
      expect(container.read(live), hasLength(edited));
      expect(tester.takeException(), isNull);
    });

    testWidgets('$title saves an idea with a name and a folder', (
      tester,
    ) async {
      final container = await _openApp(tester, guitar: guitar);
      _selectC(container, guitar: guitar);
      final saves = container.read(saveSystemProvider.notifier);
      final projectId = container.read(saveSystemProvider).selectedProjectId!;
      final folderId = saves.createSaveFolder('Riffs', projectId)!;
      await tester.pumpAndSettle();

      await _tap(tester, _byKey('instrumentSaveIdea'));
      expect(find.text('Save idea'), findsOneWidget);
      expect(
        tester.widget<TextField>(_byKey('libraryNameField')).controller!.text,
        'C',
      );
      // Writer's own folders are not offered.
      await _tap(tester, _byKey('librarySaveFolder'));
      expect(find.text('Part 1'), findsNothing);
      await _tap(tester, find.text('Riffs').last);
      await tester.enterText(_byKey('libraryNameField'), 'Verse riff');
      await tester.pumpAndSettle();
      await _tap(tester, _byKey('libraryNameConfirm'));

      final save = container.read(saveSystemProvider).saves.single;
      expect((save.name, save.folderId), ('Verse riff', folderId));
      expect(
        save.snapshot,
        guitar ? isA<FretboardSnapshot>() : isA<PianoSnapshot>(),
      );
      expect(find.text('Saved “Verse riff” in Riffs.'), findsOneWidget);
      expect(_tab(tester), tab);
      expect(tester.takeException(), isNull);
    });

    testWidgets('$title names its help and keeps Setup in one place', (
      tester,
    ) async {
      await _openApp(tester, guitar: guitar);
      final semantics = tester.ensureSemantics();
      expect(find.bySemanticsLabel('$title help'), findsOneWidget);
      semantics.dispose();
      expect(
        find.byWidgetPredicate(
          (widget) => widget is Tooltip && widget.message == '$title help',
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byType(InstrumentScreen),
          matching: find.byIcon(Icons.tune_rounded),
        ),
        findsNothing,
      );
      expect(_byKey('instrumentInspectorSetup'), findsOneWidget);
    });
  }

  testWidgets('the notice leaves by itself', (tester) async {
    final container = await _openApp(tester, guitar: false);
    _selectC(container, guitar: false);
    await tester.pumpAndSettle();
    await _tap(tester, _writer);
    await _tap(tester, _confirm);
    expect(find.text('Open Writer'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(find.text('Open Writer'), findsNothing);
  });

  testWidgets('Save idea asks for a project first when none is open', (
    tester,
  ) async {
    final container = await _openApp(tester, guitar: false);
    container.read(saveSystemProvider.notifier).selectProject(null);
    _selectC(container, guitar: false);
    await tester.pumpAndSettle();

    await _tap(tester, _byKey('instrumentSaveIdea'));
    expect(_byKey('libraryNameField'), findsNothing);
    await _tap(tester, find.text('Night song').last);
    expect(_byKey('libraryNameField'), findsOneWidget);
    await _tap(tester, _byKey('libraryNameConfirm'));
    final state = container.read(saveSystemProvider);
    expect(state.saves.single.folderId, state.selectedProjectId);
    expect(find.text('Saved “C” to Library.'), findsOneWidget);
  });

  testWidgets('Save idea keeps a song that has no project', (tester) async {
    final container = await _openApp(tester, guitar: false);
    container.read(saveSystemProvider.notifier).selectProject(null);
    await tester.pumpAndSettle();
    container
        .read(songwriterProvider.notifier)
        .addSection(label: 'Loose', lengthBars: 4);
    _selectC(container, guitar: false);
    await tester.pumpAndSettle();

    await _tap(tester, _byKey('instrumentSaveIdea'));
    expect(_byKey('writerGateKeepSong'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(_byKey('libraryNameField'), findsNothing);
    expect(container.read(saveSystemProvider).saves, isEmpty);
    expect(container.read(songwriterProvider).sections.map((s) => s.label), [
      'Loose',
    ]);
  });

  testWidgets('a chord used twice asks before changing every copy', (
    tester,
  ) async {
    final container = await _openApp(tester, guitar: true);
    _selectC(container, guitar: true);
    await tester.pumpAndSettle();
    await _tap(tester, _writer);
    await _tap(tester, _confirm);
    final section = container.read(songwriterProvider).sections.single;
    final source = _lane(container).blocks.single;
    expect(
      container
          .read(songwriterProvider.notifier)
          .insertWriterBlockFromSave(
            saveId: source.saveId!,
            sectionId: section.id,
            laneKind: SongLaneKind.harmony,
            startBar: 1,
            laneId: _lane(container).id,
          ),
      isTrue,
    );
    await _openBarInInstrument(tester, container);
    _moveC(container, guitar: true);
    await tester.pumpAndSettle();
    final before = _save(container, source);

    await _tap(tester, _byKey('linkedEditUpdate'));
    await _tap(tester, find.text('Save a copy to Library…'));
    await tester.enterText(_byKey('standaloneHarmonySaveNameField'), 'Open C');
    await tester.pumpAndSettle();
    await _tap(tester, _byKey('confirmStandaloneHarmonySave'));

    final saves = container.read(saveSystemProvider).saves;
    expect(saves, hasLength(2));
    expect(saves.map((save) => save.name), contains('Open C'));
    expect(_save(container, source).snapshot, same(before.snapshot));
    // What is on the instrument is now the copy, not the Writer chord.
    expect(_strip, findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('notes that are another chord are refused, and stay', (
    tester,
  ) async {
    final container = await _openApp(tester, guitar: false);
    _selectC(container, guitar: false);
    await tester.pumpAndSettle();
    await _editFromWriter(tester);
    container.read(pianoProvider.notifier).loadExactMidis([62, 65, 69]);
    await tester.pumpAndSettle();
    final before = _save(container, _lane(container).blocks.single);

    await _tap(tester, _byKey('linkedEditUpdate'));
    expect(find.text('The instrument notes must match C.'), findsOneWidget);
    expect(_strip, findsOneWidget);
    expect(container.read(pianoProvider).selectedKeys, hasLength(3));
    expect(
      _save(container, _lane(container).blocks.single).snapshot,
      same(before.snapshot),
    );
  });

  testWidgets('the notice leaves Add to Writer free on a phone on its side', (
    tester,
  ) async {
    for (final scale in [1.0, 1.5]) {
      final container = await _openApp(
        tester,
        guitar: true,
        size: const Size(844, 390),
        scale: scale,
      );
      _selectC(container, guitar: true);
      await tester.pumpAndSettle();
      await tester.tap(_writer);
      await tester.pumpAndSettle();
      await tester.tap(_confirm);
      await tester.pumpAndSettle();
      expect(find.text('Open Writer').hitTestable(), findsOneWidget);
      expect(_writer.hitTestable(), findsOneWidget, reason: '$scale');
      await tester.pumpWidget(const SizedBox.shrink());
    }
  });

  testWidgets('Stop editing leaves the notes and the Writer chord alone', (
    tester,
  ) async {
    final container = await _openApp(tester, guitar: false);
    _selectC(container, guitar: false);
    await tester.pumpAndSettle();
    await _editFromWriter(tester);
    container.read(pianoProvider.notifier).loadExactMidis([60, 65]);
    await tester.pumpAndSettle();
    final before = _save(container, _lane(container).blocks.single);

    await _tap(tester, _byKey('linkedEditEnd'));
    expect(_strip, findsNothing);
    expect(_tab(tester), 1);
    expect(container.read(pianoProvider).selectedKeys, hasLength(2));
    expect(
      _save(container, _lane(container).blocks.single).snapshot,
      same(before.snapshot),
    );
  });

  testWidgets('the strip shows only on the instrument of the chord', (
    tester,
  ) async {
    final container = await _openApp(tester, guitar: true);
    _selectC(container, guitar: true);
    await tester.pumpAndSettle();
    await _editFromWriter(tester);
    expect(_strip, findsOneWidget);
    await _tap(tester, _byKey('nav_Piano'));
    expect(_strip, findsNothing);
    await _tap(tester, _byKey('nav_Fretboard'));
    expect(_strip, findsOneWidget);
  });

  for (final (size, scale) in const [
    (Size(390, 844), 1.0),
    (Size(390, 844), 1.5),
    (Size(844, 390), 1.0),
    (Size(844, 390), 1.5),
    (Size(1024, 768), 1.0),
    (Size(1024, 768), 1.5),
    (Size(320, 844), 1.0),
    (Size(320, 844), 1.5),
  ]) {
    for (final guitar in [true, false]) {
      testWidgets(
        'the ${guitar ? 'Fretboard' : 'Piano'} strip fits $size at $scale',
        (tester) async {
          final container = await _openApp(
            tester,
            guitar: guitar,
            size: size,
            scale: scale,
          );
          _selectC(container, guitar: guitar);
          await tester.pumpAndSettle();
          await _editFromWriter(tester);
          expect(tester.takeException(), isNull);
          final context = tester.element(_strip);
          expect(
            tester.getSize(_strip).height,
            lessThanOrEqualTo(
              LinkedEditStrip.heightFor(
                context,
                tester.getSize(_strip).width + 32,
              ),
            ),
          );
          for (final key in [
            'linkedEditUpdate',
            'linkedEditBack',
            'linkedEditEnd',
          ]) {
            final target = _byKey(key);
            expect(target.hitTestable(), findsOneWidget, reason: key);
            expect(
              tester.getSize(target).height,
              greaterThanOrEqualTo(44),
              reason: key,
            );
          }
          await tester.ensureVisible(_writer);
          await tester.pumpAndSettle();
          expect(_writer.hitTestable(), findsOneWidget);
          expect(tester.takeException(), isNull);
        },
      );
    }
  }
}
