import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:muzician/features/_mockup_shell.dart' show ModeSegment;
import 'package:muzician/features/fretboard/chord_diagram.dart';
import 'package:muzician/features/instrument_shared/instrument_screen.dart';
import 'package:muzician/features/piano/piano_chord_diagram.dart';
import 'package:muzician/features/piano/piano_keyboard.dart';
import 'package:muzician/main.dart';
import 'package:muzician/models/app_theme_variant.dart';
import 'package:muzician/models/fretboard.dart';
import 'package:muzician/models/piano.dart';
import 'package:muzician/store/fretboard_store.dart';
import 'package:muzician/store/piano_store.dart';
import 'package:muzician/store/settings_store.dart';
import 'package:muzician/theme/studio_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

Finder _byKey(String name) => find.byKey(Key(name));

Future<ProviderContainer> _open(
  WidgetTester tester, {
  required bool guitar,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(390, 844);
  tester.view.padding = const FakeViewPadding(top: 46, bottom: 34);
  addTearDown(tester.view.resetPadding);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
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
  await tester.pumpAndSettle();
  await tester.tap(_byKey(guitar ? 'nav_Fretboard' : 'nav_Piano'));
  await tester.pumpAndSettle();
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

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  final save = _byKey('instrumentSaveIdea');
  final writer = _byKey('addInstrumentSelectionToWriter');
  final details = _byKey('instrumentSelectionActions');

  testWidgets('Flow Piano overview moves the visible octaves only', (
    tester,
  ) async {
    final container = await _open(tester, guitar: false);
    _selectC(container, guitar: false);
    await tester.pumpAndSettle();
    final strip = _byKey('pianoOverview');
    final before = container.read(pianoProvider).selectedKeys;
    ScrollPosition keys() => tester
        .state<ScrollableState>(
          find
              .descendant(
                of: find.byType(PianoKeyboard),
                matching: find.byType(Scrollable),
              )
              .first,
        )
        .position;

    expect(tester.getSize(strip).height, greaterThanOrEqualTo(44));
    await tester.tapAt(tester.getTopRight(strip) + const Offset(-2, 22));
    await tester.pumpAndSettle();
    expect(keys().pixels, keys().maxScrollExtent);
    await tester.dragFrom(
      tester.getCenter(strip),
      Offset(-tester.getSize(strip).width / 2, 0),
    );
    await tester.pumpAndSettle();
    expect(keys().pixels, 0);
    expect(container.read(pianoProvider).selectedKeys, before);

    final semantics = tester.ensureSemantics();
    await tester.pumpAndSettle();
    final slider = find.bySemanticsLabel('Visible keys');
    expect(tester.getSemantics(slider).value, 'From C2');
    tester.semantics.increase(find.semantics.byLabel('Visible keys'));
    await tester.pumpAndSettle();
    expect(tester.getSemantics(slider).value, 'From C3');
    semantics.dispose();

    final offset = keys().pixels;
    await container
        .read(settingsProvider.notifier)
        .setThemeVariant(AppThemeVariant.flowMint);
    await tester.pumpAndSettle();
    expect(strip, findsOneWidget);
    expect(keys().pixels, offset);
    expect(tester.takeException(), isNull);
  });

  for (final guitar in [false, true]) {
    final title = guitar ? 'Fretboard' : 'Piano';
    testWidgets('Flow $title shows one inline C handoff and exact details', (
      tester,
    ) async {
      final container = await _open(tester, guitar: guitar);
      _selectC(container, guitar: guitar);
      await tester.pumpAndSettle();

      final symbol = tester.widget<Text>(_byKey('instrumentSelectionTitle'));
      expect(symbol.data, 'C');
      expect(symbol.style!.fontSize, greaterThanOrEqualTo(40));
      expect(
        find.descendant(
          of: details,
          matching: find.text(guitar ? 'C · E · G' : 'C4 · E4 · G4'),
        ),
        findsOneWidget,
      );
      expect(find.text(guitar ? '5 notes' : '3 notes'), findsOneWidget);
      expect(find.byTooltip('Save idea'), findsOneWidget);
      expect(
        find.descendant(
          of: writer,
          matching: find.byIcon(Icons.arrow_forward_rounded),
        ),
        findsOneWidget,
      );
      expect(
        tester.getCenter(details).dy,
        closeTo(tester.getCenter(writer).dy, 1),
      );
      expect(tester.getCenter(save).dx, lessThan(tester.getCenter(writer).dx));
      for (final control in [
        details,
        save,
        writer,
        _byKey('instrumentViewMode'),
      ]) {
        expect(tester.getSize(control).shortestSide, greaterThanOrEqualTo(44));
      }
      final fill = tester.widget<Material>(
        find.descendant(of: writer, matching: find.byType(Material)).first,
      );
      expect(
        fill.color,
        (guitar ? StudioPalette.flowLime : StudioPalette.flowMint).sky,
      );

      await tester.tap(details);
      await tester.pumpAndSettle();
      final sheet = _byKey('instrumentSelectionSheet');
      expect(
        find.descendant(of: sheet, matching: find.textContaining('C4')),
        findsOneWidget,
      );
      expect(find.descendant(of: sheet, matching: writer), findsNothing);
      expect(find.descendant(of: sheet, matching: save), findsNothing);
      await tester.tap(find.byTooltip('Close selection details'));
      await tester.pumpAndSettle();
      await tester.tap(_byKey('instrumentInspectorToggle'));
      await tester.pumpAndSettle();
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(find.textContaining('Save this idea'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tester.tap(writer);
      await tester.pumpAndSettle();
      expect(find.text('Add C as harmony'), findsOneWidget);
      expect(find.text('Add exact notes as Harmony'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'Flow $title keeps the toolbar compact and three diagrams above the footer',
      (tester) async {
        final container = await _open(tester, guitar: guitar);
        _selectC(container, guitar: guitar);
        final scale = guitar ? activeScaleProvider : pianoActiveScaleProvider;
        container.read(scale.notifier).state = (root: 'C', scaleName: 'major');
        await tester.pumpAndSettle();
        final header = find.descendant(
          of: find.byType(InstrumentScreen),
          matching: find.text(title),
        );
        expect(
          tester.getCenter(_byKey('instrumentViewMode')).dy,
          closeTo(tester.getCenter(header).dy, 2),
        );
        final diagrams = find.byType(guitar ? ChordDiagram : PianoChordDiagram);
        final viewport = tester.getRect(
          _byKey('instrumentInspectorVoicingsScroll'),
        );
        final third = tester.getRect(diagrams.at(2));
        expect(third.right, lessThanOrEqualTo(viewport.right + 1));
        expect(third.bottom, lessThanOrEqualTo(viewport.bottom + 1));
        expect(
          tester.getBottomLeft(_byKey('voicingCarousel')).dy,
          lessThanOrEqualTo(viewport.bottom + 1),
          reason: 'Keep the applied marker and inversion/position visible.',
        );
        expect(
          tester.getBottomLeft(_byKey('instrumentLibrary')).dy,
          lessThanOrEqualTo(tester.getTopLeft(_byKey('studioBottomNavBar')).dy),
        );
        expect(find.byType(ModeSegment<FretboardInputMode>), findsNothing);
        expect(find.byType(ModeSegment<PianoViewMode>), findsNothing);
        final query = tester.widget<Text>(_byKey('voicingNoteQuery')).data;
        expect(query, contains('C major'));
        expect(
          tester.getSize(_byKey('voicingsUseCurrentNotes')).shortestSide,
          greaterThanOrEqualTo(44),
        );
        await tester.tapAt(tester.getCenter(diagrams.at(1)));
        await tester.pumpAndSettle();
        expect(tester.widget<Text>(_byKey('voicingNoteQuery')).data, query);
        expect(find.textContaining('Applied'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'Flow Writer gate follows Free and invalid Chord positions, even for exact notes',
    (tester) async {
      final container = await _open(tester, guitar: true);
      final fretboard = container.read(fretboardProvider.notifier);
      fretboard
        ..setInputMode(FretboardInputMode.free)
        ..toggleCell(0, 0, 'E')
        ..toggleCell(0, 1, 'F');
      await tester.pumpAndSettle();
      expect(tester.widget<FilledButton>(writer).onPressed, isNull);
      expect(tester.widget<IconButton>(save).onPressed, isNotNull);
      expect(find.textContaining('Switch to Chord mode'), findsOneWidget);
      fretboard.setInputMode(FretboardInputMode.chord);
      await tester.pumpAndSettle();
      expect(tester.widget<FilledButton>(writer).onPressed, isNull);
      expect(find.textContaining('one valid note per string'), findsOneWidget);
      fretboard
        ..clearSelectedNotes()
        ..toggleCell(0, 0, 'E');
      await tester.pumpAndSettle();
      await tester.tap(writer);
      await tester.pumpAndSettle();
      expect(find.text('Add exact notes as Harmony'), findsOneWidget);
      expect(find.text('Detected harmony'), findsNothing);
    },
  );

  testWidgets(
    'Flow Piano range opens Setup and invalidates Writer without clearing exact keys',
    (tester) async {
      final container = await _open(tester, guitar: false);
      final piano = container.read(pianoProvider.notifier);
      piano.loadExactMidis([96]);
      await tester.pumpAndSettle();
      expect(tester.widget<FilledButton>(writer).onPressed, isNotNull);
      await tester.tap(_byKey('instrumentRange'));
      await tester.pumpAndSettle();
      expect(_byKey('instrumentInspectorSetupScroll'), findsOneWidget);
      piano.setRange(PianoRangeName.key49);
      await tester.pumpAndSettle();
      expect(tester.widget<FilledButton>(writer).onPressed, isNull);
      expect(container.read(pianoProvider).selectedKeys.single.midiNote, 96);
      await container
          .read(settingsProvider.notifier)
          .setThemeVariant(AppThemeVariant.flowMint);
      await tester.pumpAndSettle();
      expect(_byKey('instrumentInspectorSetupScroll'), findsOneWidget);
      expect(tester.widget<FilledButton>(writer).onPressed, isNull);
      expect(save, findsOneWidget);
      await tester.tap(details);
      await tester.pumpAndSettle();
      expect(find.text('Selection details'), findsOneWidget);
    },
  );

  testWidgets(
    'Flow desktop opens straight onto the three dock columns and keeps scale filtering',
    (tester) async {
      final container = await _open(tester, guitar: false);
      tester.view.resetPadding();
      tester.view.physicalSize = const Size(1280, 800);
      _selectC(container, guitar: false);
      final scale = container.read(pianoActiveScaleProvider.notifier);
      scale.state = (root: 'C', scaleName: 'major');
      await tester.pumpAndSettle();
      final dock = _byKey('instrumentDock');
      final heading = find.descendant(
        of: dock,
        matching: find.text('Voicings'),
      );
      expect(
        tester.getTopLeft(heading).dy - tester.getTopLeft(dock).dy,
        lessThan(24),
      );
      expect(
        tester.widget<Text>(_byKey('voicingNoteQuery')).data,
        contains('C major'),
      );
      expect(
        find.descendant(
          of: _byKey('instrumentScale'),
          matching: find.text('Scale'),
        ),
        findsOneWidget,
      );
      expect(find.byType(PianoChordDiagram), findsWidgets);
      scale.state = (root: 'C', scaleName: 'minor');
      await tester.pumpAndSettle();
      expect(find.textContaining('No complete voicings'), findsOneWidget);
      await tester.tap(find.text('From notes'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('By chord'));
      await tester.pumpAndSettle();
      expect(find.byType(PianoChordDiagram), findsWidgets);
      await tester.tap(_byKey('instrumentInspectorToggle'));
      await tester.pumpAndSettle();
      expect(_byKey('instrumentLibrary').hitTestable(), findsOneWidget);
      expect(_byKey('instrumentScale').hitTestable(), findsOneWidget);
      expect(writer.hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  for (final guitar in [true, false]) {
    testWidgets('an applied scale marks the Scale button on '
        '${guitar ? 'Fretboard' : 'Piano'}', (tester) async {
      final container = await _open(tester, guitar: guitar);
      final palette = StudioPalette.of(
        tester.element(_byKey('instrumentScale')),
      );
      Color? foreground() => tester
          .widget<TextButton>(_byKey('instrumentScale'))
          .style!
          .foregroundColor!
          .resolve({});
      final height = tester.getSize(_byKey('instrumentScale')).height;
      expect(foreground(), palette.textSecondary);
      expect(_byKey('instrumentScaleActive'), findsNothing);

      container
          .read(
            (guitar ? activeScaleProvider : pianoActiveScaleProvider).notifier,
          )
          .state = (
        root: 'F',
        scaleName: 'major',
      );
      await tester.pumpAndSettle();
      expect(foreground(), palette.emerald);
      expect(_byKey('instrumentScaleActive'), findsOneWidget);
      // The footer keeps its height and its full touch target.
      expect(tester.getSize(_byKey('instrumentScale')).height, height);
      expect(height, greaterThanOrEqualTo(44));
    });
  }

  testWidgets(
    'Flow short windows keep the native board and actions reachable',
    (tester) async {
      final container = await _open(tester, guitar: false);
      _selectC(container, guitar: false);
      tester.view.resetPadding();
      tester.view.physicalSize = const Size(568, 320);
      await tester.pumpAndSettle();
      final canvas = _byKey('studioInstrumentCanvas');
      expect(tester.getSize(canvas).height, greaterThanOrEqualTo(220));
      await tester.ensureVisible(writer);
      await tester.pumpAndSettle();
      expect(writer.hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Flow retains query mode and selection across rail, dock, scaled phone and theme changes',
    (tester) async {
      final container = await _open(tester, guitar: true);
      _selectC(container, guitar: true);
      await tester.pumpAndSettle();
      await tester.tap(find.text('From notes'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Shapes'));
      await tester.pumpAndSettle();
      expect(_byKey('shapeSlideUp'), findsOneWidget);
      final selection = container.read(fretboardProvider).selectedCells;
      tester.view.resetPadding();
      tester.view.physicalSize = const Size(844, 390);
      await tester.pumpAndSettle();
      expect(_byKey('instrumentInspector'), findsNothing);
      expect(tester.getBottomRight(writer).dy, lessThanOrEqualTo(390));
      await tester.tap(_byKey('instrumentLandscapeInspectorToggle'));
      await tester.pumpAndSettle();
      expect(_byKey('shapeSlideUp'), findsOneWidget);
      tester.view.physicalSize = const Size(1280, 800);
      await tester.pumpAndSettle();
      expect(_byKey('instrumentDock'), findsOneWidget);
      expect(_byKey('shapeSlideUp'), findsOneWidget);
      await container
          .read(settingsProvider.notifier)
          .setThemeVariant(AppThemeVariant.flowMint);
      await tester.pumpAndSettle();
      tester.view.physicalSize = const Size(320, 568);
      tester.platformDispatcher.textScaleFactorTestValue = 1.5;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpAndSettle();
      await tester.ensureVisible(writer);
      await tester.pumpAndSettle();
      expect(writer.hitTestable(), findsOneWidget);
      expect(container.read(fretboardProvider).selectedCells, same(selection));
      expect(_byKey('shapeSlideUp'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
