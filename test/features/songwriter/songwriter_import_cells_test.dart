import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:muzician/features/songwriter/songwriter_import_flow.dart';
import 'package:muzician/features/songwriter/songwriter_screen_sheet.dart';
import 'package:muzician/models/fretboard.dart';
import 'package:muzician/models/harmony_lane_instrument.dart';
import 'package:muzician/models/project_config.dart';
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

MuzicianExchangeImport importFacgce() => importMuzicianExchange(
  File('test/fixtures/muzician_exchange_facgce.json').readAsStringSync(),
  schema:
      jsonDecode(
            File('schemas/muzician-exchange.v1.schema.json').readAsStringSync(),
          )
          as Map<String, dynamic>,
);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('imported sub-bar chords render on compact and wide layouts', (
    tester,
  ) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    await container
        .read(songwriterProvider.notifier)
        .loadProject(importFacgce().project);

    // Compact phone: the first section is on screen, with two chords in one bar.
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: Scaffold(body: SongwriterScreenSheet())),
      ),
    );
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pumpAndSettle();

    // Strofa plays twice: each pass shows both chords of its first bar.
    expect(find.text('AbMaj9'), findsNWidgets(2));
    expect(find.text('Fsus13/Bb'), findsNWidgets(2));
    expect(find.text('IVmaj9'), findsNWidgets(2));
    // Literal Roman numerals, including one the app could not derive.
    expect(find.text('Vadd11 (basso sul 7)'), findsNWidgets(2));
    expect(tester.takeException(), isNull);

    // Wide and tall: every section is laid out, including the bars that hold a
    // single chord.
    tester.view.physicalSize = const Size(1280, 2400);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: Scaffold(body: SongwriterScreenSheet())),
      ),
    );
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pumpAndSettle();

    expect(find.text('Ebmaj7'), findsNWidgets(2)); // Ritornello, two passes
    expect(find.text('Abm6'), findsOneWidget); // Bridge
    expect(find.text('Vadd11 (basso sul 7)'), findsNWidgets(4));
    expect(tester.takeException(), isNull);
  });

  testWidgets('each chord of an imported bar opens its shape in Fretboard', (
    tester,
  ) async {
    final container = ProviderContainer(
      overrides: [
        writerSaveSyncStorageProvider.overrideWithValue(_MemoryStorage()),
      ],
    );
    addTearDown(container.dispose);
    final saves = container.read(saveSystemProvider.notifier);
    saves.selectProject(
      saves.createProject('Current project', const ProjectConfig())!,
    );
    final exchange = importFacgce();
    final writer = container.read(songwriterProvider.notifier);
    late WriterProjectCreationResult result;
    await tester.runAsync(() async {
      result = await writer.createSaveProject(
        name: 'FACGCE',
        defaultHarmonyInstrument: HarmonyLaneInstrument.fretboard,
        initialSession: exchange.project,
        initialLibrary: muzicianExchangeLibrarySeed(exchange),
      );
    });
    expect(result.succeeded, isTrue);

    final shown = <SaveEntry>[];
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: Scaffold(
            body: SongwriterScreenSheet(onShowInstrumentSave: shown.add),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pumpAndSettle();

    // The Strofa's second bar holds three chords, two of them one beat long.
    final bar = container
        .read(songwriterProvider)
        .sections
        .first
        .lanes
        .single
        .blocks[1];
    await tester.tap(find.text('Ebsus2').first);
    await tester.pumpAndSettle();

    for (final (segment, position) in [
      (bar.chordSegments[0], 'Cmadd11 · bar 2, beat 1'),
      (bar.chordSegments[1], 'Ebsus2 · bar 2, beat 3'),
      (bar.chordSegments[2], 'F7sus/D · bar 2, beat 4'),
    ]) {
      for (final (instrument, label) in [
        ('fretboard', 'Fretboard: $position'),
        ('piano', 'Piano: $position'),
      ]) {
        expect(
          find.descendant(
            of: find.byKey(
              Key('barActionShowSegment_${segment.id}_$instrument'),
            ),
            matching: find.text(label),
          ),
          findsOneWidget,
        );
      }
    }

    final f7sus = bar.chordSegments[2].id;
    await tester.ensureVisible(
      find.byKey(Key('barActionShowSegment_${f7sus}_fretboard')),
    );
    await tester.tap(
      find.byKey(Key('barActionShowSegment_${f7sus}_fretboard')),
    );
    await tester.pumpAndSettle();

    expect(shown, hasLength(1));
    expect(shown.single.name, 'F7sus/D');
    final shape =
        (shown.single.snapshot as HarmonyChordSnapshot).instrumentState
            as FretboardSnapshot;
    expect(shape.tuning, TuningName.facgce);
    expect(shape.capo, 3);
    expect(shape.selectedCells.map((cell) => (cell.stringIndex, cell.fret)), [
      (1, 3),
      (2, 10),
      (3, 10),
      (5, 9),
    ]);

    // The same chord on the Piano: the file's pitches.
    await tester.tap(find.text('Ebsus2').first);
    await tester.pumpAndSettle();
    await tester.ensureVisible(
      find.byKey(Key('barActionShowSegment_${f7sus}_piano')),
    );
    await tester.tap(find.byKey(Key('barActionShowSegment_${f7sus}_piano')));
    await tester.pumpAndSettle();

    expect(shown, hasLength(2));
    expect(shown.last.name, 'F7sus/D');
    final keys =
        (shown.last.snapshot as HarmonyChordSnapshot).instrumentState
            as PianoSnapshot;
    expect(keys.selectedKeys.map((key) => key.midiNote), [50, 58, 63, 65]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Preview steps through the chords of an imported bar', (
    tester,
  ) async {
    final container = ProviderContainer(
      overrides: [
        writerSaveSyncStorageProvider.overrideWithValue(_MemoryStorage()),
      ],
    );
    addTearDown(container.dispose);
    final saves = container.read(saveSystemProvider.notifier);
    saves.selectProject(
      saves.createProject('Current project', const ProjectConfig())!,
    );
    final exchange = importFacgce();
    final writer = container.read(songwriterProvider.notifier);
    late WriterProjectCreationResult result;
    await tester.runAsync(() async {
      result = await writer.createSaveProject(
        name: 'FACGCE',
        defaultHarmonyInstrument: HarmonyLaneInstrument.fretboard,
        initialSession: exchange.project,
        initialLibrary: muzicianExchangeLibrarySeed(exchange),
      );
    });
    expect(result.succeeded, isTrue);

    final shown = <SaveEntry>[];
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: Scaffold(
            body: SongwriterScreenSheet(onShowInstrumentSave: shown.add),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Ebsus2').first);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('barActionPreviewChord')));
    await tester.pumpAndSettle();

    // One chip per chord of the bar; the first is shown.
    for (var i = 0; i < 3; i++) {
      expect(find.byKey(Key('chordPreviewChord_$i')), findsOneWidget);
    }
    expect(find.text('Fretboard · bar 2, beat 1'), findsOneWidget);

    await tester.tap(find.byKey(const Key('chordPreviewChord_2')));
    await tester.pumpAndSettle();
    expect(
      tester.widget<Text>(find.byKey(const Key('chordPreviewTitle'))).data,
      'F7sus/D',
    );
    expect(find.text('Fretboard · bar 2, beat 4'), findsOneWidget);
    expect(
      tester.widget<Text>(find.byKey(const Key('chordPreviewCaption'))).data,
      startsWith('This bar'),
    );
    // The imported FACGCE shape (capo 3), low string to high, in sharps.
    expect(
      tester.widget<Text>(find.byKey(const Key('chordPreviewNotes'))).data,
      'D A# F D#',
    );

    await tester.tap(find.byKey(const Key('chordPreviewOpen')));
    await tester.pumpAndSettle();
    expect(shown.single.name, 'F7sus/D');
    expect(tester.takeException(), isNull);
  });
}
