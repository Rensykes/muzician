import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:muzician/features/piano/piano_keyboard.dart';
import 'package:muzician/features/piano_roll/piano_roll_grid.dart';
import 'package:muzician/features/piano_roll/piano_roll_screen_v2.dart';
import 'package:muzician/features/piano_roll/piano_roll_stack_builder.dart';
import 'package:muzician/features/songwriter/songwriter_melody_pattern_editor.dart';
import 'package:muzician/features/songwriter/songwriter_phrase_explorer.dart';
import 'package:muzician/models/app_theme_variant.dart';
import 'package:muzician/models/arrangement_content.dart';
import 'package:muzician/models/piano_roll.dart';
import 'package:muzician/models/songwriter.dart';
import 'package:muzician/store/piano_roll_store.dart';
import 'package:muzician/store/songwriter_store.dart';
import 'package:muzician/theme/studio_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<({ProviderContainer writer, ValueNotifier<AppThemeVariant> theme})>
_openEditor(
  WidgetTester tester,
  Size size,
  AppThemeVariant variant, {
  double scale = 1,
  bool empty = false,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  final parent = ProviderContainer();
  final theme = ValueNotifier(variant);
  addTearDown(parent.dispose);
  addTearDown(theme.dispose);
  final writer = parent.read(songwriterProvider.notifier);
  writer.setKey(0, 'major');
  writer.addSection(lengthBars: 4);
  final section = parent.read(songwriterProvider).sections.single;
  final lane = writer.addLane(sectionId: section.id, kind: SongLaneKind.melody);
  final id = writer.addMelodyPattern(name: 'Lead Guitar', lengthTicks: 32);
  if (!empty) {
    writer.saveMelodyPattern(
      parent
          .read(songwriterProvider)
          .melodyPatterns
          .single
          .copyWith(
            notes: const [
              NotePatternNote(
                id: 'c',
                midiNote: 60,
                startTick: 0,
                durationTicks: 4,
              ),
              NotePatternNote(
                id: 'e',
                midiNote: 64,
                startTick: 4,
                durationTicks: 4,
              ),
              NotePatternNote(
                id: 'g',
                midiNote: 67,
                startTick: 8,
                durationTicks: 4,
              ),
              NotePatternNote(
                id: 'a',
                midiNote: 69,
                startTick: 16,
                durationTicks: 4,
              ),
            ],
          ),
    );
  }
  writer.addMelodyBlock(
    sectionId: section.id,
    laneId: lane,
    patternId: id,
    startBar: 0,
    spanBars: 1,
  );
  final block = parent
      .read(songwriterProvider)
      .sections
      .single
      .lanes
      .last
      .blocks
      .single;
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: parent,
      child: ValueListenableBuilder(
        valueListenable: theme,
        builder: (context, variant, _) => StudioThemeSource(
          variant: variant,
          child: MaterialApp(
            theme: StudioTheme.data(variant),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: TextScaler.linear(scale)),
              child: child!,
            ),
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () => showSongwriterMelodyPatternEditor(
                    context: context,
                    patternId: id,
                    source: (
                      sectionId: section.id,
                      laneId: lane,
                      blockId: block.id,
                    ),
                  ),
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.text('Open'));
  await tester.pumpAndSettle();
  return (writer: parent, theme: theme);
}

void _target(WidgetTester tester, Finder finder) {
  expect(finder.hitTestable(), findsOneWidget);
  final size = tester.getSize(finder);
  expect(size.shortestSide, greaterThanOrEqualTo(44), reason: '$finder');
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  for (final theme in [AppThemeVariant.flowMint, AppThemeVariant.flowLime]) {
    for (final size in const [
      Size(390, 844),
      Size(844, 390),
      Size(1024, 768),
    ]) {
      final wide = size.width > 700;
      testWidgets('Writer ${theme.name} prioritizes the grid at $size', (
        tester,
      ) async {
        await _openEditor(tester, size, theme);
        expect(find.text('Piano Roll'), findsNothing);
        expect(find.widgetWithText(FilledButton, 'Update'), findsOneWidget);
        expect(
          find.widgetWithText(OutlinedButton, 'Save copy'),
          findsOneWidget,
        );
        for (final key in [
          'renameWriterMelodyPattern',
          'melodyBarsIncrease',
          'melodyBarsDecrease',
          'exploreWriterPhrase',
          'saveWriterMelodyPattern',
          'saveWriterVariation',
          'studio-roll-snap',
          'studio-inspector-0',
          'studio-inspector-1',
        ]) {
          _target(tester, find.byKey(Key(key)));
        }
        for (final label in [
          'Piano Roll help',
          'Roll Settings',
          'Quick',
          'Hum recorder',
        ]) {
          expect(find.byTooltip(label).hitTestable(), findsOneWidget);
        }
        expect(find.text('Hum recorder'), findsOneWidget);
        final grid = tester.getRect(find.byType(PianoRollGrid));
        expect(grid.height, greaterThan(size.height * .55));
        if (wide) {
          expect(
            tester.getCenter(find.text('Explore')).dy,
            closeTo(tester.getCenter(find.text('Update')).dy, 2),
          );
          expect(
            tester
                .getTopLeft(find.byKey(const Key('studio-roll-inspector')))
                .dx,
            greaterThan(grid.right),
          );
        }
        expect(tester.takeException(), isNull);
      });

      testWidgets(
        'Explore ${theme.name} keeps pitches and audition accessible at $size',
        (tester) async {
          final host = await _openEditor(tester, size, theme);
          final original = host.writer.read(songwriterProvider).toJson();
          await tester.tap(find.byKey(const Key('exploreWriterPhrase')));
          await tester.pumpAndSettle();
          final sheet = find.byType(SongwriterPhraseExplorer);
          final close = tester.getRect(find.byTooltip('Close exploration'));
          // The IconButton tooltip is inset by 2px inside the tap target.
          expect(
            tester.getRect(sheet).right - close.right,
            closeTo(wide ? 24 : 16, 2),
          );
          expect(
            find.descendant(of: sheet, matching: find.byType(ChoiceChip)),
            findsNothing,
          );
          expect(
            find.descendant(of: sheet, matching: find.byType(FilterChip)),
            findsNothing,
          );
          final piano = find.byType(PianoKeyboard);
          final pitch = find.byKey(const Key('phrasePitch_67'));
          final chord = find.byKey(const Key('phraseChord_C:'));
          _target(tester, pitch);
          _target(tester, chord);
          expect(
            find.descendant(
              of: chord,
              matching: find.byIcon(Icons.volume_up_outlined),
            ),
            findsOneWidget,
          );
          final board = tester.getRect(piano);
          final pitches = tester.getRect(pitch);
          if (wide) {
            expect(board.right, lessThan(pitches.left));
          } else {
            expect(board.bottom, lessThan(pitches.top));
            expect(
              tester.getCenter(find.byTooltip('Next bar')).dy,
              closeTo(tester.getCenter(find.text('Piano')).dy, 2),
            );
          }
          await tester.tap(pitch);
          await tester.pumpAndSettle();
          expect(find.text('C4 – E4'), findsOneWidget);
          expect(tester.widget<PianoKeyboard>(piano).controlledMidiNotes, {
            60,
            64,
          });
          await tester.tap(find.text('Fretboard'));
          await tester.pumpAndSettle();
          expect(find.byKey(const Key('phraseFretboard')), findsOneWidget);
          expect(find.textContaining('String '), findsOneWidget);
          expect(find.textContaining('  /  '), findsNothing);
          await tester.tap(find.byTooltip('Next bar'));
          await tester.pumpAndSettle();
          expect(find.byKey(const Key('phrasePitch_69')), findsOneWidget);
          await tester.tap(find.byTooltip('Close exploration'));
          await tester.pumpAndSettle();
          expect(host.writer.read(songwriterProvider).toJson(), original);
          expect(tester.takeException(), isNull);
        },
      );
    }
  }

  testWidgets(
    'Draft, inspector content and grid survive rotation and theme changes',
    (tester) async {
      final host = await _openEditor(
        tester,
        const Size(390, 844),
        AppThemeVariant.flowMint,
      );
      final roll = find.byType(PianoRollScreenV2);
      final local = ProviderScope.containerOf(tester.element(roll));
      final editor = local.read(pianoRollProvider.notifier);
      editor.addNote(72, 12, 4);
      editor.setActiveTool(PianoRollTool.select);
      editor.setSelection({'c', 'e'});
      await tester.pumpAndSettle();
      final draft = local.read(pianoRollProvider);
      final grid = tester.state(find.byType(PianoRollGrid));
      await tester.tap(find.byKey(const Key('studio-inspector-0')));
      await tester.pumpAndSettle();
      final builder = tester.state(find.byType(PianoRollStackBuilder));
      await tester.tap(find.text('Custom'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('studio-inspector-1')));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Collapse inspector'));
      await tester.pumpAndSettle();
      tester.view.physicalSize = const Size(844, 390);
      host.theme.value = AppThemeVariant.flowLime;
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Expand inspector'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('studio-roll-selection')), findsOneWidget);
      await tester.tap(find.byKey(const Key('studio-inspector-0')));
      await tester.pumpAndSettle();
      expect(tester.state(find.byType(PianoRollStackBuilder)), same(builder));
      expect(tester.state(find.byType(PianoRollGrid)), same(grid));
      await tester.tap(find.text('Explore'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<PianoKeyboard>(find.byType(PianoKeyboard))
            .controlledMidiNotes,
        {60, 64},
      );
      await tester.tap(find.byKey(const Key('phrasePitch_60')));
      host.theme.value = AppThemeVariant.flowMint;
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<PianoKeyboard>(find.byType(PianoKeyboard))
            .controlledMidiNotes,
        {64},
      );
      await tester.tap(find.byTooltip('Close exploration'));
      await tester.pumpAndSettle();
      expect(local.read(pianoRollProvider), same(draft));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Empty melody keeps Save and Explore at scaled 320px', (
    tester,
  ) async {
    await _openEditor(
      tester,
      const Size(320, 844),
      AppThemeVariant.flowMint,
      scale: 1.5,
      empty: true,
    );
    expect(find.widgetWithText(FilledButton, 'Save'), findsOneWidget);
    expect(find.text('Save copy'), findsNothing);
    await tester.tap(find.text('Explore'));
    await tester.pumpAndSettle();
    expect(find.textContaining('No notes here.'), findsOneWidget);
  });

  testWidgets('Large type reflows the populated editor and Explore', (
    tester,
  ) async {
    await _openEditor(
      tester,
      const Size(320, 844),
      AppThemeVariant.flowLime,
      scale: 1.5,
    );
    _target(tester, find.byKey(const Key('saveWriterVariation')));
    await tester.tap(find.byKey(const Key('exploreWriterPhrase')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Fretboard'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byTooltip('Next fingering'));
    await tester.tap(find.byTooltip('Next fingering'));
    await tester.pumpAndSettle();
    expect(find.text('E4'), findsNWidgets(2));
    tester.view.physicalSize = const Size(844, 390);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Close exploration'));
    await tester.pumpAndSettle();
    expect(find.byType(PianoRollGrid), findsOneWidget);
  });

  testWidgets('Cancelling Save copy leaves the draft available for Update', (
    tester,
  ) async {
    final host = await _openEditor(
      tester,
      const Size(390, 844),
      AppThemeVariant.flowLime,
    );
    final local = ProviderScope.containerOf(
      tester.element(find.byType(PianoRollScreenV2)),
    );
    local.read(pianoRollProvider.notifier).addNote(72, 12, 4);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save copy'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('melodyNameCancel')));
    await tester.pumpAndSettle();
    expect(
      host.writer.read(songwriterProvider).melodyPatterns.single.notes,
      hasLength(4),
    );
    await tester.tap(find.text('Update'));
    await tester.pumpAndSettle();
    expect(
      host.writer.read(songwriterProvider).melodyPatterns.single.notes,
      hasLength(5),
    );
  });

  testWidgets(
    'Scrolling a long list of suggestions keeps the keyboard in view on landscape',
    (tester) async {
      await _openEditor(tester, const Size(844, 390), AppThemeVariant.flowMint);
      await tester.tap(find.text('Explore'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Next bar'));
      await tester.pumpAndSettle();
      final piano = find.byType(PianoKeyboard);
      final board = tester.getRect(piano);
      final suggestions = find.byIcon(Icons.volume_up_outlined);
      expect(suggestions, findsNWidgets(8));
      await tester.ensureVisible(suggestions.last);
      await tester.pumpAndSettle();
      expect(suggestions.last.hitTestable(), findsOneWidget);
      expect(tester.getRect(piano), board);
    },
  );

  testWidgets('Landscape rename does not squash the Roll behind the dialog', (
    tester,
  ) async {
    await _openEditor(tester, const Size(844, 390), AppThemeVariant.flowMint);
    final before = tester.getRect(find.byType(PianoRollGrid));
    await tester.tap(find.byKey(const Key('renameWriterMelodyPattern')));
    await tester.pumpAndSettle();
    tester.view.viewInsets = const FakeViewPadding(bottom: 216);
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpAndSettle();
    expect(tester.getRect(find.byType(PianoRollGrid)), before);
    await tester.enterText(
      find.byKey(const Key('melodyNameField')),
      'New take',
    );
    await tester.testTextInput.receiveAction(TextInputAction.done);
    tester.view.resetViewInsets();
    await tester.pumpAndSettle();
    expect(find.text('New take'), findsOneWidget);
  });
}
