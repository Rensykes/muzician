import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:muzician/features/songwriter/songwriter_guitar_pro_preview.dart';
import 'package:muzician/features/songwriter/songwriter_play_along.dart';
import 'package:muzician/features/songwriter/songwriter_screen_sheet.dart';
import 'package:muzician/models/app_theme_variant.dart';
import 'package:muzician/models/fretboard.dart';
import 'package:muzician/models/songwriter.dart';
import 'package:muzician/schema/rules/guitar_pro_import_rules.dart';
import 'package:muzician/schema/rules/songwriter_play_along_rules.dart';
import 'package:muzician/store/fretboard_store.dart';
import 'package:muzician/store/settings_store.dart';
import 'package:muzician/store/songwriter_playback_store.dart';
import 'package:muzician/store/songwriter_practice_store.dart';
import 'package:muzician/store/songwriter_store.dart';
import 'package:muzician/theme/studio_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/guitar_pro_fixtures.dart';

GuitarProImport _band({bool extraParts = false}) {
  FxBar bar(FxNote note) => FxBar.of([
    FxBeat([note]),
  ]);
  return importGuitarProFile(
    gpZip(
      gpif(
        tempos: const [FxTempo(0, 100)],
        masterBars: const [
          FxMasterBar(marker: 'Verse'),
          FxMasterBar(marker: 'Bridge'),
        ],
        tracks: [
          FxTrack(
            'Lead Guitar',
            [
              bar(const FxNote.tab(3, 5, midi: 60)),
              bar(const FxNote.tab(4, 3, midi: 62)),
            ],
            tuning: const [40, 45, 50, 55, 59, 64],
            program: 25,
          ),
          FxTrack('Keys', [
            bar(const FxNote.pitch(67)),
            bar(const FxNote.pitch(69)),
          ], program: 0),
          FxTrack('Kit', [
            bar(const FxNote.pitch(36)),
            bar(const FxNote.pitch(38)),
          ], drumKit: true),
          if (extraParts)
            for (final name in ['Strings', 'Synth', 'Viola'])
              FxTrack(name, [
                bar(const FxNote.pitch(59)),
                bar(const FxNote.pitch(64)),
              ], program: 0),
        ],
      ),
    ),
    name: 'Harbour',
  );
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  late ValueNotifier<AppThemeVariant> theme;
  late ProviderContainer container;
  late GuitarProImport band;
  GuitarProPreviewChoice? choice;

  Future<void> open(
    WidgetTester tester, {
    required bool preview,
    Size? writerSize,
    bool extraParts = false,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = writerSize ?? const Size(390, 844);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    theme = ValueNotifier(AppThemeVariant.flowMint);
    addTearDown(theme.dispose);
    container = ProviderContainer();
    addTearDown(container.dispose);
    band = _band(extraParts: extraParts);
    if (!preview) {
      await container
          .read(songwriterProvider.notifier)
          .loadProject(band.project);
      await container
          .read(settingsProvider.notifier)
          .setPlayAlongTutorialSeen(true);
      container.read(songwriterPracticeProvider.notifier)
        ..setFollowedLane(SongLaneKind.melody, 0)
        ..setFollowedView(PlayAlongView.fretboard);
    }
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: ValueListenableBuilder(
          valueListenable: theme,
          builder: (_, variant, child) => StudioThemeSource(
            variant: variant,
            child: MaterialApp(theme: StudioTheme.data(variant), home: child),
          ),
          child: Scaffold(
            body: writerSize != null
                ? const SongwriterScreenSheet()
                : Consumer(
                    builder: (context, ref, _) => TextButton(
                      onPressed: () async {
                        if (preview) {
                          choice =
                              await showStudioDialog<GuitarProPreviewChoice>(
                                context: context,
                                builder: (_) => GuitarProImportPreview(
                                  fileName: 'Harbour.gp',
                                  imported: band,
                                ),
                              );
                        } else {
                          togglePlayAlongOpen(context, ref);
                        }
                      },
                      child: const Text('Open'),
                    ),
                  ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      writerSize == null
          ? find.text('Open')
          : find.byKey(const Key('songwriterPlayAlong')),
    );
    await tester.pumpAndSettle();
  }

  Finder key(String name) => find.byKey(Key(name));

  Future<void> tap(WidgetTester tester, Finder target) async {
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  testWidgets('Flow follows live tab, pitch and drum steps across resize', (
    tester,
  ) async {
    await open(tester, preview: false);
    final project = container.read(songwriterProvider);
    expect(find.text('Back to Writer'), findsOneWidget);
    expect(find.text('Harbour · Verse'), findsOneWidget);
    expect(find.text('Clean guitar'), findsOneWidget);
    expect(find.text('C4'), findsOneWidget);
    expect(find.text('String 3 · fret 5'), findsOneWidget);
    expect(find.text('Bar 1 / 2 · 100 BPM'), findsOneWidget);
    expect(tester.getRect(key('playAlongBarPosition')).left, 16);
    final strip = key('playAlongPhrase');
    final board = key('playAlongFretboardScene');
    final play = key('playAlongPlay');
    expect(
      tester.getBottomLeft(strip).dy,
      lessThan(tester.getTopLeft(board).dy),
    );
    final playY = tester.getTopLeft(play).dy;
    await tap(tester, key('practiceTempoMinus'));
    expect(find.text('Bar 1 / 2 · 90 BPM'), findsOneWidget);
    await tap(tester, key('playAlongView'));
    await tap(tester, key('playAlongView_piano'));
    expect(find.text('Clean guitar'), findsOneWidget);
    expect(find.text('String 3 · fret 5'), findsOneWidget);
    expect(key('playAlongPianoScene'), findsOneWidget);
    expect(tester.getTopLeft(play).dy, playY);
    container.read(songwriterStartTickProvider.notifier).setTick(16);
    theme.value = AppThemeVariant.flowLime;
    tester.view.physicalSize = const Size(844, 390);
    await tester.pumpAndSettle();
    expect(find.text('Harbour · Bridge'), findsOneWidget);
    expect(find.text('String 2 · fret 3'), findsOneWidget);
    expect(
      tester.getRect(strip).right,
      lessThan(tester.getRect(key('playAlongPianoScene')).left),
    );
    expect(key('practiceTempoPlus').hitTestable(), findsOneWidget);
    await tap(tester, key('playAlongLane_drum_0'));
    expect(key('playAlongView'), findsNothing);
    expect(find.text('Snare'), findsOneWidget);
    expect(find.text('Step 1 of 16'), findsOneWidget);
    expect(key('playAlongDrumSequencer'), findsOneWidget);
    await tap(tester, key('practiceLoop'));
    expect(key('practiceLoopSection').hitTestable(), findsOneWidget);
    expect(play.hitTestable(), findsOneWidget);
    tester.view.physicalSize = const Size(1200, 800);
    await tester.pumpAndSettle();
    await tap(tester, key('playAlongLane_melody_1'));
    expect(find.text('Pitch only'), findsOneWidget);
    expect(key('playAlongPianoScene'), findsOneWidget);
    await tap(tester, key('playAlongLane_melody_0'));
    expect(tester.getRect(strip).right, lessThan(tester.getRect(board).left));
    expect(container.read(songwriterPracticeProvider).tempoPercent, 90);
    expect(container.read(songwriterProvider), same(project));
    expect(tester.takeException(), isNull);
    await tap(tester, key('playAlongFullScreenClose'));
    expect(container.read(songwriterPracticeProvider).open, isFalse);
  });

  testWidgets(
    'Flow preview discloses every warning and keeps the chosen start and lane',
    (tester) async {
      await open(tester, preview: true);
      expect(find.text('Notes, not chord symbols'), findsOneWidget);
      expect(find.text('3 tracks'), findsOneWidget);
      expect(find.text('Create & practice').hitTestable(), findsOneWidget);
      await tap(tester, find.text('Drums'));
      await tap(tester, find.textContaining('Verse').first);
      await tap(
        tester,
        find.widgetWithText(CheckedPopupMenuItem<int>, 'Bridge'),
      );
      await tap(tester, key('guitarProImportDetails'));
      theme.value = AppThemeVariant.flowLime;
      for (final size in const [
        Size(844, 390),
        Size(1024, 768),
        Size(320, 568),
      ]) {
        tester.view.physicalSize = size;
        tester.platformDispatcher.textScaleFactorTestValue = size.width == 320
            ? 1.5
            : 1;
        await tester.pumpAndSettle();
        for (final line in [...band.report.carried, ...band.report.losses]) {
          expect(find.textContaining(line), findsOneWidget);
        }
        final last = find.textContaining(band.report.losses.last);
        await Scrollable.ensureVisible(tester.element(last), alignment: .5);
        await tester.pumpAndSettle();
        expect(
          last.hitTestable(),
          findsOneWidget,
          reason: '$size: ${tester.getRect(last)}',
        );
        expect(find.text('Create & open Writer').hitTestable(), findsOneWidget);
        expect(find.text('Create & practice').hitTestable(), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
      await tap(tester, find.text('Create & practice'));
      expect(choice?.practice, isTrue);
      expect(choice?.lane.kind, SongLaneKind.drum);
      expect(choice?.startTick, 16);
      expect(container.read(songwriterProvider).sections, isEmpty);
    },
  );

  testWidgets('Flow Writer opens the performance surface directly on desktop', (
    tester,
  ) async {
    await open(tester, preview: false, writerSize: const Size(1200, 800));
    final full = key('playAlongFullScreenView');
    expect(full, findsOneWidget);
    await tap(
      tester,
      find.descendant(of: full, matching: key('playAlongLane_melody_1')),
    );
    await tap(tester, find.descendant(of: full, matching: key('practiceLoop')));
    for (final size in const [
      Size(764, 370),
      Size(375, 667),
      Size(1024, 768),
    ]) {
      tester.view.physicalSize = size;
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: full, matching: key('playAlongPianoScene')),
        findsOneWidget,
      );
      expect(key('playAlongPlay').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
    await tap(tester, key('playAlongFullScreenClose'));
    expect(key('playAlongPanel'), findsOneWidget);
    expect(container.read(songwriterPracticeProvider).open, isTrue);
  });

  testWidgets('Flow preview flags a retune beside Create and preserves Keep', (
    tester,
  ) async {
    await open(tester, preview: true, extraParts: true);
    container.read(fretboardProvider.notifier).setTuning(TuningName.dropD);
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Changes tuning to E Standard').hitTestable(),
      findsOneWidget,
    );
    await tap(tester, find.text('Keep Drop D'));
    theme.value = AppThemeVariant.flowMint;
    await tester.pumpAndSettle();
    theme.value = AppThemeVariant.flowLime;
    await tester.pumpAndSettle();
    expect(find.textContaining('Changes tuning to E Standard'), findsNothing);
    await tap(tester, find.text('Create & open Writer'));
    expect(choice?.practice, isFalse);
    expect(choice?.tuning, isNull);
    expect(container.read(fretboardProvider).currentTuning, TuningName.dropD);
  });

  testWidgets('Flow keeps the transport in reach at large text sizes', (
    tester,
  ) async {
    await open(tester, preview: false);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    for (final size in const [Size(320, 568), Size(640, 320)]) {
      tester.view.physicalSize = size;
      await tester.pumpAndSettle();
      await tap(tester, key('practiceLoop'));
      await tap(tester, key('playAlongView'));
      await tap(tester, key('playAlongView_pianoRoll'));
      expect(key('playAlongPlay').hitTestable(), findsOneWidget);
      expect(key('playAlongPianoRoll'), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('Flow keeps labelled shortcuts and promotes a track from More', (
    tester,
  ) async {
    await open(tester, preview: false, extraParts: true);
    expect(key('playAlongLane_melody_0').hitTestable(), findsOneWidget);
    await tap(tester, find.byTooltip('More tracks'));
    await tap(tester, key('playAlongLane_drum_0'));
    expect(key('playAlongLaneLabel'), findsOneWidget);
    expect(find.text('Drums'), findsWidgets);
    expect(find.text('Step 1 of 16'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Flow preview stays readable in short landscape at 2× type', (
    tester,
  ) async {
    await open(tester, preview: true);
    tester.view.physicalSize = const Size(640, 320);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    await tester.pumpAndSettle();
    await tap(tester, key('guitarProImportDetails'));
    expect(find.textContaining('voices are merged'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tap(tester, find.text('Cancel'));
    expect(key('writerGuitarProPreview'), findsNothing);
  });
}
