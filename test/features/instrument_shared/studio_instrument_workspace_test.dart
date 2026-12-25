import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:muzician/features/_mockup_shell.dart';
import 'package:muzician/features/fretboard/fretboard_feature.dart';
import 'package:muzician/features/instrument_shared/instrument_screen.dart';
import 'package:muzician/features/instrument_shared/scaled_instrument_board.dart';
import 'package:muzician/features/instrument_shared/shared_detection_panel.dart';
import 'package:muzician/features/instrument_shared/chord_picker_parts.dart';
import 'package:muzician/features/piano/piano_chord_diagram.dart';
import 'package:muzician/features/instrument_shared/harmony_save_edit_dialog.dart';
import 'package:muzician/features/piano/piano_feature.dart';
import 'package:muzician/models/app_theme_variant.dart';
import 'package:muzician/models/fretboard.dart';
import 'package:muzician/models/project_config.dart';
import 'package:muzician/store/fretboard_store.dart';
import 'package:muzician/store/piano_store.dart';
import 'package:muzician/store/save_system_store.dart';
import 'package:muzician/theme/studio_theme.dart';
import 'package:muzician/ui/project_chip.dart';
import 'package:shared_preferences/shared_preferences.dart';

Widget _screen({
  required bool guitar,
  VoidCallback? onSave,
  VoidCallback? onScale,
}) => Consumer(
  builder: (context, ref, _) {
    final fret = ref.watch(fretboardProvider);
    return InstrumentScreen(
      binding: guitar ? fretboardBinding : pianoBinding,
      title: guitar ? 'Fretboard' : 'Piano',
      appBarChipLabel: null,
      appBarActions: const [],
      projectContext: const ProjectChip(),
      modeSegment: guitar
          ? ModeSegment<FretboardInputMode>(
              current: fret.inputMode,
              onSelect: ref.read(fretboardProvider.notifier).setInputMode,
              options: const [
                (FretboardInputMode.free, Icons.touch_app, 'Free'),
                (FretboardInputMode.chord, Icons.library_music, 'Chord'),
              ],
            )
          : null,
      board: GlassFrame(
        padding: const EdgeInsets.all(4),
        child: guitar
            ? const GuitarFretboard(
                hideToolbar: true,
                palette: FretboardPalette.graphite,
              )
            : const PianoKeyboard(hideToolbar: true),
      ),
      boardHeight: guitar ? fretboardBoardHeight : pianoKeyboardHeight,
      emptyTitle: guitar
          ? 'Tap the fretboard to begin'
          : 'Tap the keyboard to begin',
      emptySubtitle:
          'Selected notes turn into detected chords and scales here.',
      onChordPanelRequested: () {},
      onScalePanelRequested: onScale ?? () {},
      onSaveRequested: onSave ?? () {},
      scaleHasValue: false,
      chordHasValue: false,
      detectionKey: ValueKey(guitar ? 'fret-detect' : 'piano-detect'),
      voicingsBuilder: (_) =>
          guitar ? const ChordVoicingPicker() : const PianoChordPicker(),
      setupBuilder: (_) => Padding(
        padding: const EdgeInsets.all(16),
        child: guitar
            ? const Column(children: [TuningSelector(), CapoControl()])
            : const PianoRangeSelector(),
      ),
    );
  },
);

Future<void> _pump(
  WidgetTester tester,
  ProviderContainer container, {
  required Size size,
  required bool guitar,
  double textScale = 1,
  ValueNotifier<AppThemeVariant>? variant,
  VoidCallback? onSave,
  VoidCallback? onScale,
  bool openLandscapeInspector = true,
  EdgeInsets padding = EdgeInsets.zero,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final theme = variant ?? ValueNotifier(AppThemeVariant.flowMint);
  if (variant == null) addTearDown(theme.dispose);
  final screen = _screen(guitar: guitar, onSave: onSave, onScale: onScale);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: ValueListenableBuilder<AppThemeVariant>(
        valueListenable: theme,
        builder: (_, value, _) => StudioThemeSource(
          variant: value,
          child: MaterialApp(
            theme: StudioTheme.data(value),
            home: MediaQuery(
              data: MediaQueryData(
                size: size,
                padding: padding,
                viewPadding: padding,
                textScaler: TextScaler.linear(textScale),
              ),
              child: Scaffold(body: screen),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  // Board-first landscape keeps the inspector in a collapsible side panel,
  // closed by default; most tests exercise the inspector, so open it.
  if (openLandscapeInspector &&
      instrumentLayoutTier(size) == InstrumentLayoutTier.boardFirstLandscape) {
    await tester.tap(
      find.byKey(const Key('instrumentLandscapeInspectorToggle')),
    );
    await tester.pumpAndSettle();
  }
}

Future<void> _tap(WidgetTester tester, Key key) async {
  final finder = find.byKey(key);
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  for (final guitar in [true, false]) {
    for (final size in [
      const Size(390, 844),
      const Size(844, 390),
      const Size(1024, 768),
      const Size(760, 768),
    ]) {
      testWidgets(
        '${guitar ? 'Fretboard' : 'Piano'} Studio fits $size and inspector stays usable',
        (tester) async {
          final container = ProviderContainer();
          addTearDown(container.dispose);
          await _pump(tester, container, size: size, guitar: guitar);
          expect(find.text(guitar ? 'Fretboard' : 'Piano'), findsOneWidget);
          final tier = instrumentLayoutTier(size);
          final dock = tier == InstrumentLayoutTier.dock;
          final baseHeight = guitar ? 212.0 : 226.0;
          expect(
            tester
                .getSize(find.byKey(const Key('studioInstrumentCanvas')))
                .height,
            closeTo(
              dock ? baseHeight * dockCanvasScale(size.height) : baseHeight,
              0.01,
            ),
          );
          expect(
            find.byType(guitar ? ChordVoicingPicker : PianoChordPicker),
            findsOneWidget,
          );
          if (dock) {
            expect(
              find.byKey(const Key('studioInstrumentDockLayout')),
              findsOneWidget,
            );
            expect(
              find.byKey(const Key('studioInstrumentContentScroll')),
              findsNothing,
            );
          } else if (size.width >= 700 ||
              (size.width > size.height && size.height < 500)) {
            expect(
              find.byKey(const Key('studioInstrumentContentScroll')),
              findsOneWidget,
            );
            expect(
              find.byKey(const Key('studioInstrumentCompactLayout')),
              findsNothing,
            );
          } else {
            expect(
              find.byKey(const Key('studioInstrumentCompactLayout')),
              findsOneWidget,
            );
          }
          expect(
            find.byKey(const Key('studioInstrumentPageScroll')),
            findsNothing,
          );
          expect(
            find.byKey(const Key('instrumentInspectorVoicingsScroll')),
            findsOneWidget,
          );
          await _tap(tester, const Key('instrumentInspectorSetup'));
          expect(
            find.byType(guitar ? CapoControl : PianoRangeSelector),
            findsOneWidget,
          );
          if (guitar) {
            await tester.ensureVisible(find.byTooltip('Raise capo'));
            await tester.tap(find.byTooltip('Raise capo'));
            await tester.pumpAndSettle();
            expect(container.read(fretboardProvider).capo, 1);
          }
          if (tier == InstrumentLayoutTier.boardFirstLandscape) {
            // The header toggle owns open/close; no second collapse control.
            expect(
              find.byKey(const Key('instrumentInspectorToggle')),
              findsNothing,
            );
          } else {
            await _tap(tester, const Key('instrumentInspectorToggle'));
            expect(
              find.byType(guitar ? CapoControl : PianoRangeSelector),
              findsNothing,
            );
            await _tap(tester, const Key('instrumentInspectorToggle'));
            expect(
              find.byType(guitar ? CapoControl : PianoRangeSelector),
              findsOneWidget,
            );
          }
          await _tap(tester, const Key('instrumentInspectorNotes'));
          expect(
            find.text(
              'Select notes on the instrument to inspect chords and compatible scales.',
            ),
            findsOneWidget,
          );
          expect(tester.takeException(), isNull);
        },
      );
    }
  }

  group('board-first landscape layout', () {
    double boardViewportWidth(WidgetTester tester) => tester
        .getSize(
          find
              .descendant(
                of: find.byKey(const Key('studioInstrumentCanvas')),
                matching: find.byType(Scrollable),
              )
              .first,
        )
        .width;

    Finder boardScrollable() => find
        .descendant(
          of: find.byKey(const Key('studioInstrumentCanvas')),
          matching: find.byType(Scrollable),
        )
        .first;

    const landscapePhones = [
      Size(764, 390),
      Size(844, 390),
      Size(874, 402),
      Size(932, 430),
    ];

    test('tier function: both sides of every threshold', () {
      InstrumentLayoutTier t(double w, double h) =>
          instrumentLayoutTier(Size(w, h));
      expect(t(390, 844), InstrumentLayoutTier.compact);
      expect(t(320, 844), InstrumentLayoutTier.compact);
      // short landscape: height < 500 and wider than tall, width >= 600
      expect(t(599, 390), InstrumentLayoutTier.compact);
      expect(t(600, 390), InstrumentLayoutTier.boardFirstLandscape);
      expect(t(932, 499), InstrumentLayoutTier.boardFirstLandscape);
      expect(t(932, 500), InstrumentLayoutTier.wideRow);
      // wide row vs dock at body height 640
      expect(t(760, 639), InstrumentLayoutTier.wideRow);
      expect(t(760, 640), InstrumentLayoutTier.dock);
      expect(t(1024, 768), InstrumentLayoutTier.dock);
      // wide threshold at 700 in non-short windows
      expect(t(699, 600), InstrumentLayoutTier.compact);
      expect(t(700, 600), InstrumentLayoutTier.wideRow);
    });

    for (final guitar in [true, false]) {
      final name = guitar ? 'Fretboard' : 'Piano';
      for (final size in landscapePhones) {
        testWidgets(
          '$name at $size: board is >= 1.5x wider than with the old permanent '
          'inspector, canvas not clipped, no overflow at text scale 1.6',
          (tester) async {
            final container = ProviderContainer();
            addTearDown(container.dispose);
            await _pump(
              tester,
              container,
              size: size,
              guitar: guitar,
              textScale: 1.6,
              openLandscapeInspector: false,
              padding: size == const Size(874, 402)
                  ? const EdgeInsets.fromLTRB(62, 0, 62, 20.5)
                  : EdgeInsets.zero,
            );
            expect(
              find.byKey(const Key('studioInstrumentLandscapeLayout')),
              findsOneWidget,
            );
            final closed = boardViewportWidth(tester);
            // Opening the side panel reproduces the previous layout (content
            // column + permanent 316/360 px inspector).
            await tester.tap(
              find.byKey(const Key('instrumentLandscapeInspectorToggle')),
            );
            await tester.pumpAndSettle();
            final open = boardViewportWidth(tester);
            // ignore: avoid_print
            print(
              'MEASURE $name $size viewport closed=${closed.toStringAsFixed(1)} '
              'open(old)=${open.toStringAsFixed(1)} '
              'ratio=${(closed / open).toStringAsFixed(2)}',
            );
            expect(closed / open, greaterThanOrEqualTo(1.5));
            // Canvas stays inside the screen horizontally.
            final canvas = tester.getRect(
              find.byKey(const Key('studioInstrumentCanvas')),
            );
            expect(canvas.left, greaterThanOrEqualTo(0));
            expect(canvas.right, lessThanOrEqualTo(size.width));
            expect(tester.takeException(), isNull);
          },
        );
      }

      testWidgets('$name 764x390: more board than portrait 390x844', (
        tester,
      ) async {
        final container = ProviderContainer();
        addTearDown(container.dispose);
        await _pump(
          tester,
          container,
          size: const Size(390, 844),
          guitar: guitar,
        );
        final portrait = boardViewportWidth(tester);
        await _pump(
          tester,
          container,
          size: const Size(764, 390),
          guitar: guitar,
          openLandscapeInspector: false,
        );
        final landscape = boardViewportWidth(tester);
        // ignore: avoid_print
        print(
          'MEASURE $name portrait=${portrait.toStringAsFixed(1)} '
          'landscape(764x390)=${landscape.toStringAsFixed(1)}',
        );
        expect(landscape, greaterThan(portrait * 1.5));
        expect(tester.takeException(), isNull);
      });

      testWidgets('$name inspector reachable at 764x390 via the side panel', (
        tester,
      ) async {
        final container = ProviderContainer();
        addTearDown(container.dispose);
        await _pump(
          tester,
          container,
          size: const Size(764, 390),
          guitar: guitar,
          openLandscapeInspector: false,
        );
        expect(find.byKey(const Key('instrumentInspector')), findsNothing);
        await tester.tap(
          find.byKey(const Key('instrumentLandscapeInspectorToggle')),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('instrumentInspector')), findsOneWidget);
        expect(
          tester.getRect(find.byKey(const Key('instrumentInspector'))).right,
          lessThanOrEqualTo(764),
        );
        await _tap(tester, const Key('instrumentInspectorSetup'));
        expect(
          find.byType(guitar ? CapoControl : PianoRangeSelector),
          findsOneWidget,
        );
        await tester.tap(
          find.byKey(const Key('instrumentLandscapeInspectorToggle')),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('instrumentInspector')), findsNothing);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets(
      'fretboard taps in landscape stay in unscaled coordinates, also scrolled',
      (tester) async {
        final container = ProviderContainer();
        addTearDown(container.dispose);
        await _pump(
          tester,
          container,
          size: const Size(764, 390),
          guitar: true,
          openLandscapeInspector: false,
        );
        final painter = find.byWidgetPredicate(
          (w) =>
              w is CustomPaint &&
              w.painter.runtimeType.toString() == '_FretboardPainter',
        );
        final origin = tester.getTopLeft(painter);
        await tester.tapAt(origin + const Offset(58, 36));
        await tester.pumpAndSettle();
        await tester.tapAt(origin + const Offset(58, 176));
        await tester.pumpAndSettle();
        expect(
          container
              .read(fretboardProvider)
              .selectedCells
              .map((c) => c.stringIndex)
              .toSet(),
          {0, 5},
        );
        // Scroll the neck and tap the same screen point: another fret.
        final before = container.read(fretboardProvider).selectedCells.length;
        tester.state<ScrollableState>(boardScrollable()).position.jumpTo(330);
        await tester.pumpAndSettle();
        final scrolledOrigin = tester.getTopLeft(painter);
        expect(scrolledOrigin.dx, lessThan(origin.dx));
        await tester.tapAt(origin + const Offset(58, 36));
        await tester.pumpAndSettle();
        // Scrolled by 330 px the tapped painter-local x is 58 + 330 = 388,
        // which is exactly the centre of fret 5 (32 + 52 + 7 + 4 * 66 + 33).
        final cells = container.read(fretboardProvider).selectedCells;
        expect(cells.length, before + 1);
        final hit = cells.last;
        expect((hit.stringIndex, hit.fret), (0, 5));
        // The two unscrolled taps landed on the open column (fret 0).
        expect(cells.take(before).map((c) => c.fret).toSet(), {0});
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('piano key tap in landscape selects the pressed key', (
      tester,
    ) async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      await _pump(
        tester,
        container,
        size: const Size(764, 390),
        guitar: false,
        openLandscapeInspector: false,
      );
      final key = find.byWidgetPredicate(
        (w) => w is Semantics && w.properties.label == 'C2, MIDI 36',
      );
      expect(key, findsWidgets);
      await tester.tapAt(tester.getCenter(key.first) + const Offset(0, 30));
      await tester.pumpAndSettle();
      final keys = container.read(pianoProvider).selectedKeys;
      expect(keys.length, 1);
      expect(keys.single.midiNote, 36);
      expect(keys.single.noteName, 'C');
      expect(tester.takeException(), isNull);
    });

    for (final guitar in [true, false]) {
      testWidgets(
        '${guitar ? 'Fretboard' : 'Piano'} landscape panel has one collapse '
        'control and never shows an empty 316px column',
        (tester) async {
          final container = ProviderContainer();
          addTearDown(container.dispose);
          const size = Size(764, 390);
          // Collapse the inspector in portrait, then rotate: the landscape
          // panel must still open with its content, not as an empty column.
          await _pump(
            tester,
            container,
            size: const Size(390, 844),
            guitar: guitar,
          );
          await _tap(tester, const Key('instrumentInspectorToggle'));
          tester.view.physicalSize = size;
          await tester.pumpAndSettle();

          // Closed: no side column at all, the canvas spans the width.
          expect(find.byKey(const Key('instrumentInspector')), findsNothing);
          final canvas = find.byKey(const Key('studioInstrumentCanvas'));
          expect(tester.getRect(canvas).width, size.width);

          await tester.tap(
            find.byKey(const Key('instrumentLandscapeInspectorToggle')),
          );
          await tester.pumpAndSettle();
          // Open: no inner chevron, tabs + panel content + footer are shown.
          expect(
            find.byKey(const Key('instrumentInspectorToggle')),
            findsNothing,
          );
          final panel = tester.getRect(
            find.byKey(const Key('instrumentInspector')),
          );
          expect(panel.width, 316);
          expect(
            find.byKey(const Key('instrumentInspectorVoicingsScroll')),
            findsOneWidget,
          );
          expect(find.byKey(const Key('instrumentScale')), findsOneWidget);
          expect(find.byKey(const Key('instrumentLibrary')), findsOneWidget);
          final voicings = tester.getRect(
            find.byKey(const Key('instrumentInspectorVoicingsScroll')),
          );
          expect(voicings.height, greaterThan(100));

          // The label is visible and the icon is the same in both states.
          expect(
            find.descendant(
              of: find.byKey(const Key('instrumentLandscapeInspectorToggle')),
              matching: find.text('Inspector'),
            ),
            findsOneWidget,
          );
          await tester.tap(
            find.byKey(const Key('instrumentLandscapeInspectorToggle')),
          );
          await tester.pumpAndSettle();
          expect(find.byKey(const Key('instrumentInspector')), findsNothing);
          expect(tester.getRect(canvas).width, size.width);
          expect(tester.takeException(), isNull);
        },
      );
    }

    for (final guitar in [true, false]) {
      testWidgets('${guitar ? 'Fretboard' : 'Piano'} rotation keeps selection, '
          'inspector tab and board scroll', (tester) async {
        final container = ProviderContainer();
        addTearDown(container.dispose);
        if (guitar) {
          container.read(fretboardProvider.notifier)
            ..setInputMode(FretboardInputMode.chord)
            ..toggleCell(0, 8, 'C');
        } else {
          container.read(pianoProvider.notifier).loadExactMidis([60, 64]);
        }
        await _pump(
          tester,
          container,
          size: const Size(390, 844),
          guitar: guitar,
        );
        await _tap(tester, const Key('instrumentInspectorSetup'));
        tester.state<ScrollableState>(boardScrollable()).position.jumpTo(200);
        await tester.pumpAndSettle();
        final selected = container.read(
          guitar ? fretboardBinding.selectedNotes : pianoBinding.selectedNotes,
        );
        final setupPanel = tester.state(
          find.byType(guitar ? CapoControl : PianoRangeSelector),
        );

        // Rotate to landscape (inspector closed) and back.
        tester.view.physicalSize = const Size(764, 390);
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('studioInstrumentLandscapeLayout')),
          findsOneWidget,
        );
        expect(
          tester.state<ScrollableState>(boardScrollable()).position.pixels,
          200,
        );
        expect(
          container.read(
            guitar
                ? fretboardBinding.selectedNotes
                : pianoBinding.selectedNotes,
          ),
          selected,
        );
        await tester.tap(
          find.byKey(const Key('instrumentLandscapeInspectorToggle')),
        );
        await tester.pumpAndSettle();
        // Setup tab (and its state) survived the tier switch.
        expect(
          tester.state(find.byType(guitar ? CapoControl : PianoRangeSelector)),
          same(setupPanel),
        );

        expect(find.byKey(const Key('instrumentInspector')), findsOneWidget);

        tester.view.physicalSize = const Size(390, 844);
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('studioInstrumentCompactLayout')),
          findsOneWidget,
        );
        expect(
          tester.state<ScrollableState>(boardScrollable()).position.pixels,
          200,
        );
        expect(
          tester.state(find.byType(guitar ? CapoControl : PianoRangeSelector)),
          same(setupPanel),
        );

        // Back to landscape: the side panel is still open (_sideOpen kept).
        tester.view.physicalSize = const Size(764, 390);
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('studioInstrumentLandscapeLayout')),
          findsOneWidget,
        );
        expect(find.byKey(const Key('instrumentInspector')), findsOneWidget);
        expect(
          tester.state(find.byType(guitar ? CapoControl : PianoRangeSelector)),
          same(setupPanel),
        );
        expect(
          tester.state<ScrollableState>(boardScrollable()).position.pixels,
          200,
        );
        expect(tester.takeException(), isNull);
      });
    }
  });

  testWidgets(
    'narrow large text keeps long project, full title and piano controls reachable',
    (tester) async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final saves = container.read(saveSystemProvider.notifier);
      final id = saves.createProject(
        'A very long rehearsal project name for the autumn sessions',
        const ProjectConfig(),
      )!;
      saves.selectProject(id);
      container.read(pianoProvider.notifier).loadExactMidis([60, 64, 67]);
      await _pump(
        tester,
        container,
        size: const Size(320, 844),
        guitar: false,
        textScale: 1.5,
      );
      expect(find.text('Piano'), findsOneWidget);
      await _tap(tester, const Key('instrumentInspectorSetup'));
      await tester.ensureVisible(find.byType(PianoRangeSelector));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );

  for (final guitar in [true, false]) {
    for (final size in [
      const Size(390, 844),
      const Size(844, 390),
      const Size(1024, 768),
      const Size(320, 844),
    ]) {
      testWidgets(
        '${guitar ? 'Fretboard' : 'Piano'} populated Studio fits $size',
        (tester) async {
          final container = ProviderContainer();
          addTearDown(container.dispose);
          if (guitar) {
            final fret = container.read(fretboardProvider.notifier);
            fret.setInputMode(FretboardInputMode.chord);
            fret.toggleCell(0, 8, 'C');
            fret.toggleCell(2, 0, 'G');
            fret.toggleCell(3, 2, 'E');
          } else {
            container.read(pianoProvider.notifier).loadExactMidis([60, 64, 67]);
          }
          await _pump(
            tester,
            container,
            size: size,
            guitar: guitar,
            textScale: size.width == 320 ? 1.5 : 1,
          );
          expect(
            find.byKey(const Key('instrumentSelectionTitle')),
            findsOneWidget,
          );
          if (size == const Size(390, 844)) {
            final canvas = find.byKey(const Key('studioInstrumentCanvas'));
            final before = tester.getRect(canvas);
            final preview = find
                .byType(guitar ? ChordDiagram : PianoChordDiagram)
                .first;
            await tester.ensureVisible(preview);
            await tester.pumpAndSettle();
            expect(tester.getRect(canvas), before);
            expect(find.text('INSPECTOR'), findsNothing);
            await _tap(tester, const Key('voicingModeMenu'));
            await tester.tap(find.text('By chord').last);
            await tester.pumpAndSettle();
            expect(find.byType(StudioChordSelectors), findsOneWidget);
          }
          await _tap(tester, const Key('instrumentInspectorNotes'));
          await tester.ensureVisible(find.text('DETECTION'));
          await tester.pumpAndSettle();
          expect(find.text('DETECTION'), findsOneWidget);
          final detection = find.byType(SharedDetectionPanel);
          expect(
            find.descendant(
              of: detection,
              matching: find.byWidgetPredicate(
                (widget) =>
                    widget is SingleChildScrollView &&
                    widget.scrollDirection == Axis.vertical,
              ),
            ),
            findsNothing,
          );
          final lastResultRow = find
              .descendant(
                of: detection,
                matching: find.byType(SingleChildScrollView),
              )
              .last;
          expect(
            tester.getBottomLeft(detection).dy -
                tester.getBottomLeft(lastResultRow).dy,
            closeTo(8, 0.01),
          );
          await tester.ensureVisible(find.text('Clear'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Clear'));
          await tester.pumpAndSettle();
          expect(
            container.read(
              guitar
                  ? fretboardBinding.selectedNotes
                  : pianoBinding.selectedNotes,
            ),
            isEmpty,
          );
          expect(tester.takeException(), isNull);
        },
      );
    }
  }

  testWidgets(
    'instrument name dialog stays live and preserves input through theme change',
    (tester) async {
      final variant = ValueNotifier(AppThemeVariant.flowMint);
      addTearDown(variant.dispose);
      await tester.pumpWidget(
        ValueListenableBuilder<AppThemeVariant>(
          valueListenable: variant,
          builder: (_, value, _) => StudioThemeSource(
            variant: value,
            child: MaterialApp(
              theme: StudioTheme.data(value),
              home: Scaffold(
                body: Builder(
                  builder: (context) => TextButton(
                    onPressed: () => showHarmonySaveCopyDialog(
                      context,
                      initialName: 'Exact rehearsal',
                    ),
                    child: const Text('Open'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      final input = find.byKey(const Key('standaloneHarmonySaveNameField'));
      await tester.enterText(input, 'My exact notes');
      final element = input.evaluate().single;
      variant.value = AppThemeVariant.flowLime;
      await tester.pumpAndSettle();
      expect(input.evaluate().single, same(element));
      expect(
        tester.widget<TextField>(input).controller!.text,
        'My exact notes',
      );
      expect(StudioPalette.of(element), StudioPalette.flowLime);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Free explains handoff and Chord enables exact transfer without clearing selection',
    (tester) async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      container
          .read(fretboardProvider.notifier)
          .setInputMode(FretboardInputMode.free);
      container.read(fretboardProvider.notifier).toggleCell(0, 0, 'E');
      final saves = container.read(saveSystemProvider.notifier);
      saves.selectProject(saves.createProject('Song', const ProjectConfig())!);
      var libraries = 0;
      var scales = 0;
      await _pump(
        tester,
        container,
        size: const Size(390, 844),
        guitar: true,
        onSave: () => libraries++,
        onScale: () => scales++,
      );
      expect(
        find.byKey(const Key('writerHandoffUnavailableReason')),
        findsOneWidget,
      );
      expect(
        tester
            .widget<FilledButton>(
              find.byKey(const Key('addInstrumentSelectionToWriter')),
            )
            .onPressed,
        isNull,
      );
      await _tap(tester, const Key('instrumentLibrary'));
      expect(libraries, 1);
      await _tap(tester, const Key('instrumentSaveIdea'));
      expect(libraries, 1);
      await _tap(tester, const Key('libraryNameConfirm'));
      expect(container.read(saveSystemProvider).saves, hasLength(1));
      // The notice covers the footer until it goes.
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      await _tap(tester, const Key('instrumentScale'));
      expect(scales, 1);
      final cells = container.read(fretboardProvider).selectedCells;
      container
          .read(fretboardProvider.notifier)
          .setInputMode(FretboardInputMode.chord);
      await tester.pumpAndSettle();
      expect(container.read(fretboardProvider).selectedCells, same(cells));
      expect(
        tester
            .widget<FilledButton>(
              find.byKey(const Key('addInstrumentSelectionToWriter')),
            )
            .onPressed,
        isNotNull,
      );
      await _tap(tester, const Key('addInstrumentSelectionToWriter'));
      expect(find.text('Exact notes'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'compact piano carousel and utility footer stay reachable above navigation',
    (tester) async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      container.read(pianoProvider.notifier).loadExactMidis([60, 64, 67]);
      await _pump(tester, container, size: const Size(402, 722), guitar: false);
      final canvas = find.byKey(const Key('studioInstrumentCanvas'));
      final before = tester.getRect(canvas);
      await tester.ensureVisible(find.byType(PianoChordDiagram).first);
      await tester.pumpAndSettle();
      expect(tester.getRect(canvas), before);
      expect(
        tester.getBottomRight(find.byKey(const Key('instrumentLibrary'))).dy,
        lessThanOrEqualTo(722),
      );
      expect(
        tester
            .widget<ListView>(find.byKey(const Key('voicingCarousel')))
            .scrollDirection,
        Axis.horizontal,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'compact fretboard maps first and last string taps and rejects scroll drags',
    (tester) async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      await _pump(tester, container, size: const Size(390, 844), guitar: true);
      final canvas = find.byWidgetPredicate(
        (w) =>
            w is CustomPaint &&
            w.painter.runtimeType.toString() == '_FretboardPainter',
      );
      final origin = tester.getTopLeft(canvas);
      await tester.tapAt(origin + const Offset(58, 36));
      await tester.pumpAndSettle();
      await tester.tapAt(origin + const Offset(58, 176));
      await tester.pumpAndSettle();
      expect(
        container
            .read(fretboardProvider)
            .selectedCells
            .map((c) => c.stringIndex)
            .toSet(),
        {0, 5},
      );
      final before = container.read(fretboardProvider).selectedCells;
      await tester.dragFrom(
        origin + const Offset(220, 92),
        const Offset(-140, 0),
      );
      await tester.pumpAndSettle();
      expect(container.read(fretboardProvider).selectedCells, same(before));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Studio scale filtering keeps physical black keys opaque', (
    tester,
  ) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    container.read(pianoProvider.notifier).setHighlightedNotes(['C', 'E', 'G']);
    await _pump(tester, container, size: const Size(390, 844), guitar: false);
    final blackKey = find.byWidgetPredicate(
      (w) => w is Semantics && w.properties.label == 'C#2, MIDI 37',
    );
    final opacity = find
        .ancestor(of: blackKey, matching: find.byType(Opacity))
        .first;
    expect(tester.widget<Opacity>(opacity).opacity, 1);
    final keyBody = find
        .descendant(
          of: blackKey,
          matching: find.byWidgetPredicate(
            (w) => w is Container && w.decoration is BoxDecoration,
          ),
        )
        .first;
    expect(
      (tester.widget<Container>(keyBody).decoration! as BoxDecoration).color!
          .toARGB32(),
      0xFF13191E,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'theme switch repaints fretboard and retains picker, notes and focus',
    (tester) async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final theme = ValueNotifier(AppThemeVariant.flowMint);
      addTearDown(theme.dispose);
      final notifier = container.read(fretboardProvider.notifier);
      notifier.setInputMode(FretboardInputMode.chord);
      notifier.toggleCell(0, 0, 'E');
      notifier.toggleFocusedNote('E');
      await _pump(
        tester,
        container,
        size: const Size(1024, 768),
        guitar: true,
        variant: theme,
      );
      final pickerState = tester.state(find.byType(ChordVoicingPicker));
      final state = container.read(fretboardProvider);
      final paintFinder = find.byWidgetPredicate(
        (w) =>
            w is CustomPaint &&
            w.painter.runtimeType.toString() == '_FretboardPainter',
      );
      final oldPainter = tester.widget<CustomPaint>(paintFinder).painter!;
      theme.value = AppThemeVariant.flowLime;
      await tester.pumpAndSettle();
      final newPainter = tester.widget<CustomPaint>(paintFinder).painter!;
      expect(newPainter.shouldRepaint(oldPainter), isTrue);
      expect(container.read(fretboardProvider), same(state));
      expect(tester.state(find.byType(ChordVoicingPicker)), same(pickerState));
      expect(tester.takeException(), isNull);
    },
  );
}
