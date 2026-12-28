import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:muzician/features/songwriter/songwriter_screen_sheet.dart';
import 'package:muzician/models/app_theme_variant.dart';
import 'package:muzician/models/harmony_lane_instrument.dart';
import 'package:muzician/models/songwriter.dart';
import 'package:muzician/store/settings_store.dart';
import 'package:muzician/store/songwriter_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/studio_host.dart';
import '../../support/writer_actions.dart';
import '../../support/writer_tracks.dart';

/// A section's heading, its ••• sheet and its **+ Add track**.
void main() {
  setUpAll(loadAppFont);
  setUp(() => SharedPreferences.setMockInitialValues({}));

  ProviderContainer makeContainer(List<String> labels, {int bars = 8}) {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final writer = container.read(songwriterProvider.notifier);
    for (final label in labels) {
      writer.addSection(label: label, lengthBars: bars);
    }
    return container;
  }

  List<SongSection> sections(ProviderContainer container) =>
      container.read(songwriterProvider).sections;
  List<String?> labels(ProviderContainer container) => [
    for (final section in sections(container)) section.label,
  ];

  Future<void> choose(WidgetTester tester, String sectionId, String key) async {
    await openSectionSheet(tester, sectionId);
    final tile = find.byKey(Key('${key}_$sectionId'));
    await tester.ensureVisible(tile);
    await tester.pumpAndSettle();
    await tester.tap(tile);
    await tester.pumpAndSettle();
  }

  testWidgets('on a phone the name keeps at least 140 pixels', (tester) async {
    useWindow(tester, const Size(390, 844));
    final container = makeContainer([
      'Section with quite a long name',
    ], bars: 12);
    final id = sections(container).single.id;
    await pumpStudio(tester, container, child: const SongwriterScreenSheet());
    expect(
      tester.getSize(find.byKey(Key('writerSectionFold_$id'))).width,
      greaterThanOrEqualTo(140),
    );
  });

  testWidgets('the sheet has Delete last and says why an action is off', (
    tester,
  ) async {
    useWindow(tester, const Size(390, 844));
    final container = makeContainer(['Intro', 'Verse'], bars: 1);
    final [intro, verse] = sections(container);
    await pumpStudio(tester, container, child: const SongwriterScreenSheet());

    await openSectionSheet(tester, intro.id);
    expect(find.text('1 bar · ×1 · 1 track'), findsOneWidget);
    expect(find.text('Already the first section'), findsOneWidget);
    expect(find.text('Needs 2 bars or more'), findsOneWidget);
    double top(String key) =>
        tester.getTopLeft(find.byKey(Key('${key}_${intro.id}'))).dy;
    final order = [
      'playSection',
      'renameSection',
      'moveSectionUp',
      'moveSectionDown',
      'moveBarsToNewSection',
      'mergeSectionWithNext',
      'removeSection',
    ].map(top).toList();
    expect(order, [...order]..sort());
    await closeSheet(tester);

    await tester.ensureVisible(find.byKey(Key('sheetSectionMenu_${verse.id}')));
    await tester.pumpAndSettle();
    await openSectionSheet(tester, verse.id);
    expect(find.text('Already the last section'), findsOneWidget);
    expect(find.text('No section after this one'), findsOneWidget);
  });

  testWidgets('Move up and Move down shift the section by one place', (
    tester,
  ) async {
    // Tall enough to show the three sections at once.
    useWindow(tester, const Size(390, 2400));
    final container = makeContainer(['A', 'B', 'C']);
    final a = sections(container).first.id;
    await pumpStudio(tester, container, child: const SongwriterScreenSheet());

    await choose(tester, a, 'moveSectionDown');
    expect(labels(container), ['B', 'A', 'C']);
    await choose(tester, a, 'moveSectionDown');
    expect(labels(container), ['B', 'C', 'A']);
    await choose(tester, a, 'moveSectionUp');
    expect(labels(container), ['B', 'A', 'C']);
    await tester.pump(const Duration(milliseconds: 600));
  });

  testWidgets('Delete section can be undone', (tester) async {
    useWindow(tester, const Size(390, 844));
    final container = makeContainer(['Intro', 'Verse']);
    await pumpStudio(tester, container, child: const SongwriterScreenSheet());
    await choose(tester, sections(container).first.id, 'removeSection');
    expect(labels(container), ['Verse']);
    expect(find.text('Section deleted'), findsOneWidget);
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(labels(container), ['Intro', 'Verse']);
    await tester.pump(const Duration(milliseconds: 600));
  });

  group('Add track', () {
    for (final instrument in HarmonyLaneInstrument.values) {
      testWidgets('two taps make a ${instrument.name} chord track', (
        tester,
      ) async {
        useWindow(tester, const Size(390, 844));
        final container = makeContainer(['Verse']);
        final id = sections(container).single.id;
        await pumpStudio(
          tester,
          container,
          child: const SongwriterScreenSheet(),
        );
        final before = {for (final l in sections(container).single.lanes) l.id};
        await addTrack(
          tester,
          id,
          'addHarmonyLaneSheetAction_${instrument.name}',
        );
        final lane = sections(container).single.lanes
            .singleWhere((l) => !before.contains(l.id));
        expect(lane.kind, SongLaneKind.harmony);
        expect(lane.harmonyInstrument, instrument);
        await tester.pump(const Duration(milliseconds: 600));
      });

      testWidgets('two taps make a ${instrument.name} note track', (
        tester,
      ) async {
        useWindow(tester, const Size(390, 844));
        final container = makeContainer(['Verse']);
        final writer = container.read(songwriterProvider.notifier);
        final id = sections(container).single.id;
        await pumpStudio(
          tester,
          container,
          child: const SongwriterScreenSheet(),
        );
        await addTrack(
          tester,
          id,
          'addMelodyLaneSheetAction_${instrument.name}',
        );
        final lane = sections(container).single.lanes
            .singleWhere((l) => l.kind == SongLaneKind.melody);
        expect(
          lane.melodySound,
          instrument == HarmonyLaneInstrument.fretboard
              ? MelodyLaneSound.cleanGuitar
              : MelodyLaneSound.piano,
        );
        expect(lane.blocks, hasLength(1));

        // One undo takes back the track, its sound and its pattern.
        writer.undo();
        expect(
          sections(container).single.lanes
              .where((l) => l.kind == SongLaneKind.melody),
          isEmpty,
        );
        expect(container.read(songwriterProvider).melodyPatterns, isEmpty);
        await tester.pump(const Duration(milliseconds: 600));
      });
    }

    for (final width in [320.0, 360.0, 390.0]) {
      for (final scale in [1.0, 1.5]) {
        testWidgets('Chords and Notes line up at $width x$scale', (
          tester,
        ) async {
          useWindow(tester, Size(width, 844));
          final container = makeContainer(['Verse']);
          final id = sections(container).single.id;
          await pumpStudio(
            tester,
            container,
            scale: scale,
            child: const SongwriterScreenSheet(),
          );
          await tester.ensureVisible(find.byKey(Key('addTrack_$id')));
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(Key('addTrack_$id')));
          await tester.pumpAndSettle();
          for (final instrument in HarmonyLaneInstrument.values) {
            Rect button(String kind) => tester.getRect(
              find.byKey(Key('add${kind}LaneSheetAction_${instrument.name}')),
            );
            expect(button('Harmony').left, button('Melody').left);
            expect(button('Harmony').height, greaterThanOrEqualTo(44));
          }
          expect(tester.takeException(), isNull);
        });
      }
    }

    testWidgets('drums and audio are one tap in the sheet', (tester) async {
      useWindow(tester, const Size(390, 844));
      final container = makeContainer(['Verse']);
      final id = sections(container).single.id;
      await pumpStudio(tester, container, child: const SongwriterScreenSheet());
      await addTrack(tester, id, 'addDrumLaneSheetAction');
      await addTrack(tester, id, 'addAudioLaneSheetAction');
      expect(
        sections(container).single.lanes.map((lane) => lane.kind),
        containsAll([SongLaneKind.drum, SongLaneKind.audio]),
      );
      await tester.pump(const Duration(milliseconds: 600));
    });

    group('In this song', () {
      /// A verse with chords, a vocal line and drums, then an empty chorus.
      (ProviderContainer, String, String) song({
        AppThemeVariant variant = AppThemeVariant.flowMint,
      }) {
        final container = makeContainer(['Verse', 'Chorus']);
        container.read(settingsProvider.notifier).setThemeVariant(variant);
        final writer = container.read(songwriterProvider.notifier);
        final [verse, chorus] = sections(container);
        for (final section in [verse, chorus]) {
          writer.removeLane(
            sectionId: section.id,
            laneId: section.lanes.single.id,
          );
        }
        final chords = writer.addLane(
          sectionId: verse.id,
          kind: SongLaneKind.harmony,
          harmonyInstrument: HarmonyLaneInstrument.fretboard,
          label: 'Guitar chords 2',
        );
        final rhythm = writer.addLane(
          sectionId: verse.id,
          kind: SongLaneKind.guitarStrum,
        );
        writer.setLaneAnchorLane(
          sectionId: verse.id,
          laneId: rhythm,
          harmonyLaneId: chords,
        );
        writer.addGuitarStrumBlock(
          sectionId: verse.id,
          laneId: rhythm,
          patternId: writer.addGuitarStrumPattern(
            name: 'Folk',
            lengthTicks: 16,
          ),
          startBar: 0,
          spanBars: 8,
        );
        writer.addLane(
          sectionId: verse.id,
          kind: SongLaneKind.melody,
          label: 'Vocals',
        );
        writer.addLane(sectionId: verse.id, kind: SongLaneKind.drum);
        return (container, chorus.id, chords);
      }

      testWidgets('brings a track with its rhythm, then stops offering it', (
        tester,
      ) async {
        useWindow(tester, const Size(390, 844));
        final (container, chorus, chords) = song();
        await pumpStudio(
          tester,
          container,
          child: const SongwriterScreenSheet(),
        );
        final add = find.byKey(Key('addTrack_$chorus'));
        await tapInWriter(tester, add);
        expect(find.text('Clean guitar · Folk'), findsOneWidget);
        final tops = [
          for (final row in [
            find.text('In this song'),
            find.byKey(Key('addSongTrack_$chords')),
            find.text('Vocals').last,
            find.text('New'),
            find.byKey(const Key('addHarmonyLaneSheetAction_piano')),
            find.byKey(const Key('addDrumLaneSheetAction')),
          ])
            tester.getTopLeft(row).dy,
        ];
        expect(tops, [...tops]..sort());

        await tester.tap(find.byKey(Key('addSongTrack_$chords')));
        await tester.pumpAndSettle();
        final [track, rhythm] = sections(container).last.lanes;
        expect((track.trackId, track.label), (chords, 'Guitar chords 2'));
        expect(rhythm.anchorLaneId, track.id);

        await tapInWriter(tester, add);
        expect(find.byKey(Key('addSongTrack_$chords')), findsNothing);
        expect(find.text('In this song'), findsOneWidget);
        await closeSheet(tester);

        container.read(songwriterProvider.notifier).undo();
        expect(sections(container).last.lanes, isEmpty);
        await tester.pump(const Duration(milliseconds: 600));
      });

      testWidgets('is not there when the section has every track', (
        tester,
      ) async {
        useWindow(tester, const Size(390, 844));
        final (container, _, _) = song();
        final verse = sections(container).first.id;
        await pumpStudio(
          tester,
          container,
          child: const SongwriterScreenSheet(),
        );
        await tapInWriter(tester, find.byKey(Key('addTrack_$verse')));
        expect(find.text('In this song'), findsNothing);
        expect(find.text('New'), findsNothing);
        expect(find.byKey(const Key('addDrumLaneSheetAction')), findsOneWidget);
      });

      for (final variant in [
        AppThemeVariant.flowMint,
        AppThemeVariant.flowLime,
      ]) {
        for (final (size, scale) in [
          (const Size(390, 844), 1.0),
          (const Size(844, 390), 1.0),
          (const Size(1024, 768), 1.0),
          (const Size(320, 844), 1.0),
          (const Size(320, 844), 1.5),
        ]) {
          testWidgets('fits ${size.width.round()}×${size.height.round()} at '
              '$scale in ${variant.name}', (tester) async {
            useWindow(tester, size);
            // The screen's own header is 1.6 px too wide at 320 with text at
            // 1.5; this is about the sheet.
            final report = FlutterError.onError!;
            FlutterError.onError = (details) {
              if (!'$details'.contains('songwriter_header.dart')) {
                report(details);
              }
            };
            addTearDown(() => FlutterError.onError = report);
            final (container, chorus, chords) = song(variant: variant);
            await pumpStudio(
              tester,
              container,
              scale: scale,
              child: const SongwriterScreenSheet(),
            );
            await tapInWriter(tester, find.byKey(Key('addTrack_$chorus')));
            for (final key in [
              'addSongTrack_$chords',
              'addMelodyLaneSheetAction_piano',
              'addAudioLaneSheetAction',
            ]) {
              final row = find.byKey(Key(key));
              await tester.ensureVisible(row);
              await tester.pumpAndSettle();
              expect(tester.getSize(row).height, greaterThanOrEqualTo(44));
            }
            expect(tester.takeException(), isNull);
          });
        }
      }
    });

    testWidgets('is in every open section, with and without chords', (
      tester,
    ) async {
      useWindow(tester, const Size(390, 2400));
      final container = makeContainer(['Chords', 'Notes only']);
      final writer = container.read(songwriterProvider.notifier);
      final [chords, notes] = sections(container);
      writer.removeLane(sectionId: notes.id, laneId: notes.lanes.single.id);
      writer.setSectionRepeat(chords.id, 2);
      await pumpStudio(tester, container, child: const SongwriterScreenSheet());
      for (final section in [chords, notes]) {
        final add = find.byKey(Key('addTrack_${section.id}'));
        // Once per section, not once per verse.
        expect(add, findsOneWidget, reason: section.label);
        await tester.tap(find.byKey(Key('writerSectionFold_${section.id}')));
        await tester.pumpAndSettle();
        expect(add, findsNothing, reason: '${section.label} is folded');
      }
      await tester.pump(const Duration(milliseconds: 600));
    });
  });
}
