import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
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
import 'package:muzician/store/songwriter_playback_store.dart';
import 'package:muzician/store/songwriter_store.dart';
import 'package:muzician/store/writer_save_sync_store.dart';
import 'package:muzician/theme/studio_theme.dart';

/// Lets a test put the transport anywhere without running the clock.
class _FakeTransport extends SongwriterPlaybackNotifier {
  void put(SongwriterPlaybackState next) => state = next;
}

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
    // On a narrow cell a one-beat chord cannot sit beside the others: the
    // three chords of the second bar stack, each after the beat it starts on.
    final narrow = [
      for (final name in ['Cmadd11', 'Ebsus2', 'F7sus/D'])
        tester.getTopLeft(find.text(name).first),
    ];
    expect(narrow[0].dx, narrow[1].dx);
    expect(narrow[1].dx, narrow[2].dx);
    expect(narrow[0].dy, lessThan(narrow[1].dy));
    expect(narrow[1].dy, lessThan(narrow[2].dy));
    // Its numerals stay on one line each, so the cell keeps the usual height.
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

    // A wide cell lays the chords side by side, each as wide as it lasts:
    // Cmadd11 holds two beats, Ebsus2 and F7sus/D one each.
    final wide = [
      for (final name in ['Cmadd11', 'Ebsus2', 'F7sus/D'])
        tester.getCenter(find.text(name).first),
    ];
    expect(wide[0].dy, wide[1].dy);
    expect(wide[1].dy, wide[2].dy);
    final twoBeats = wide[1].dx - wide[0].dx;
    final oneBeat = wide[2].dx - wide[1].dx;
    expect(twoBeats / oneBeat, closeTo(1.5, 0.1));
    expect(tester.takeException(), isNull);
  });

  testWidgets('the sounding chord of a split bar is lit while it plays', (
    tester,
  ) async {
    final container = ProviderContainer(
      overrides: [
        songwriterPlaybackProvider.overrideWith(() => _FakeTransport()),
      ],
    );
    addTearDown(container.dispose);
    await container
        .read(songwriterProvider.notifier)
        .loadProject(importFacgce().project);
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

    Color? colorOf(String name) =>
        tester.widget<Text>(find.text(name).first).style?.color;
    final idle = colorOf('Ebsus2');

    // Bar 2, beat 3 of the Strofa's first pass: Ebsus2 sounds.
    (container.read(songwriterPlaybackProvider.notifier) as _FakeTransport).put(
      const SongwriterPlaybackState(
        status: SongwriterPlaybackStatus.playing,
        currentTick: 16 + 8,
        totalTicks: 16 * 30,
        measureTicks: 16,
      ),
    );
    await tester.pump();
    expect(colorOf('Ebsus2'), StudioPalette.legacy.sky);
    expect(colorOf('Cmadd11'), idle);

    // Beat 4: the change moves to F7sus/D.
    (container.read(songwriterPlaybackProvider.notifier) as _FakeTransport).put(
      const SongwriterPlaybackState(
        status: SongwriterPlaybackStatus.playing,
        currentTick: 16 + 12,
        totalTicks: 16 * 30,
        measureTicks: 16,
      ),
    );
    await tester.pump();
    expect(colorOf('Ebsus2'), idle);
    expect(colorOf('F7sus/D'), StudioPalette.legacy.sky);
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

    // The sheet lists the bar's chords in order, each with where it starts,
    // how long it lasts and a button per instrument it opens in.
    expect(find.text('Bar 2'), findsOneWidget);
    expect(find.text('Chords in this bar'), findsOneWidget);
    for (final (segment, detail) in [
      (bar.chordSegments[0], 'Beat 1 · 2 beats'),
      (bar.chordSegments[1], 'Beat 3 · 1 beat'),
      (bar.chordSegments[2], 'Beat 4 · 1 beat'),
    ]) {
      expect(find.textContaining(detail, findRichText: true), findsOneWidget);
      for (final (instrument, label) in [
        ('fretboard', 'Fretboard'),
        ('piano', 'Piano'),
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

    // Imported names stay as the file writes them, whatever the spelling
    // preference.
    await tester.tap(find.byKey(const Key('chordPreviewChord_1')));
    await tester.pumpAndSettle();
    expect(
      tester.widget<Text>(find.byKey(const Key('chordPreviewTitle'))).data,
      'Ebsus2',
    );

    await tester.tap(find.byKey(const Key('chordPreviewChord_2')));
    await tester.pumpAndSettle();
    expect(
      tester.widget<Text>(find.byKey(const Key('chordPreviewTitle'))).data,
      'F7sus/D',
    );
    expect(
      tester.widget<Text>(find.byKey(const Key('chordPreviewNumeral'))).data,
      'Vadd11 (basso sul 7)',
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
