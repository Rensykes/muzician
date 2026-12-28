import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:muzician/features/songwriter/songwriter_mixer_sheet.dart';
import 'package:muzician/features/songwriter/songwriter_screen_sheet.dart';
import 'package:muzician/models/harmony_lane_instrument.dart';
import 'package:muzician/models/project_config.dart';
import 'package:muzician/models/songwriter.dart';
import 'package:muzician/schema/rules/songwriter_rhythm_rules.dart';
import 'package:muzician/schema/rules/songwriter_rules.dart';
import 'package:muzician/schema/rules/songwriter_track_rules.dart';
import 'package:muzician/store/save_system_store.dart';
import 'package:muzician/store/songwriter_store.dart';

import '../../support/studio_host.dart';
import '../../support/writer_actions.dart';
import '../../support/writer_tracks.dart';

void main() {
  setUpAll(loadAppFont);
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  Future<(ProviderContainer, String, List<String>)> pumpMixer(
    WidgetTester tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(400, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final n = container.read(songwriterProvider.notifier);
    n.addSection(label: 'Verse', lengthBars: 4);
    final sectionId = container.read(songwriterProvider).sections.single.id;
    final h = container
        .read(songwriterProvider)
        .sections
        .single
        .lanes
        .singleWhere((lane) => lane.kind == SongLaneKind.harmony)
        .id;
    final d = n.addLane(
      sectionId: sectionId,
      kind: SongLaneKind.drum,
      label: 'Beat',
    );

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                key: const Key('openMixer'),
                onPressed: () =>
                    showSongwriterMixerSheet(context, sectionId: sectionId),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const Key('openMixer')));
    await tester.pumpAndSettle();
    return (container, sectionId, [h, d]);
  }

  testWidgets('renders one strip per lane', (tester) async {
    await pumpMixer(tester);
    expect(find.text('Guitar chords'), findsOneWidget);
    expect(find.text('Drums'), findsOneWidget);
  });

  testWidgets('save lane gets no strip when a harmony lane exists', (
    tester,
  ) async {
    final (container, sectionId, _) = await pumpMixer(tester);
    // pumpMixer's section already has a harmony lane; add a save lane.
    container
        .read(songwriterProvider.notifier)
        .addLane(
          sectionId: sectionId,
          kind: SongLaneKind.save,
          label: 'Save lane',
        );
    await tester.pumpAndSettle();
    expect(find.text('Save lane'), findsNothing);
    expect(find.text('Guitar chords'), findsOneWidget);
  });

  testWidgets('strips follow the sheet, the rhythm under its chords', (
    tester,
  ) async {
    final (container, sectionId, lanes) = await pumpMixer(tester);
    final writer = container.read(songwriterProvider.notifier);
    final notes = writer.addLane(
      sectionId: sectionId,
      kind: SongLaneKind.melody,
      label: 'Riff',
    );
    writer.addLane(sectionId: sectionId, kind: SongLaneKind.guitarStrum);
    await tester.pumpAndSettle();
    expect(find.text('Rhythm'), findsOneWidget);
    double top(String text) => tester.getTopLeft(find.text(text)).dy;
    expect(
      [top('Guitar chords'), top('Rhythm'), top('Riff'), top('Drums')],
      orderedEquals(
        [top('Guitar chords'), top('Rhythm'), top('Riff'), top('Drums')]
          ..sort(),
      ),
    );
    expect(
      tester.getTopLeft(find.text('Rhythm')).dx,
      greaterThan(tester.getTopLeft(find.text('Guitar chords')).dx),
    );
    expect(find.byKey(Key('mixerMute_$notes')), findsOneWidget);
    expect(find.byKey(Key('mixerMute_${lanes.last}')), findsOneWidget);
  });

  testWidgets('volume slider writes lane volume', (tester) async {
    final (container, sectionId, laneIds) = await pumpMixer(tester);
    final slider = find.byKey(Key('mixerVolume_${laneIds.first}'));
    expect(slider, findsOneWidget);
    // Drag fully left → volume 0.
    await tester.drag(slider, const Offset(-300, 0));
    await tester.pumpAndSettle();
    final lane = container
        .read(songwriterProvider)
        .sections
        .single
        .lanes
        .firstWhere((l) => l.id == laneIds.first);
    expect(lane.volume, 0.0);
  });

  testWidgets('pan slider snaps near-center to 0', (tester) async {
    final (container, sectionId, laneIds) = await pumpMixer(tester);
    final slider = find.byKey(Key('mixerPan_${laneIds.first}'));
    // Tiny nudge stays snapped at center.
    await tester.drag(slider, const Offset(4, 0));
    await tester.pumpAndSettle();
    final lane = container
        .read(songwriterProvider)
        .sections
        .single
        .lanes
        .firstWhere((l) => l.id == laneIds.first);
    expect(lane.pan, 0.0);
  });

  testWidgets('tapping the strip label renames the lane', (tester) async {
    final (container, sectionId, laneIds) = await pumpMixer(tester);

    await tester.tap(find.byKey(Key('mixerRename_${laneIds.first}')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('laneRenameField')),
      'Lead guitar',
    );
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    final lane = container
        .read(songwriterProvider)
        .sections
        .single
        .lanes
        .firstWhere((l) => l.id == laneIds.first);
    expect(lane.label, 'Lead guitar');
    // Mixer strip reflects the new name live.
    expect(find.text('Lead guitar'), findsOneWidget);
  });

  testWidgets('mute toggle flips lane.muted', (tester) async {
    final (container, sectionId, laneIds) = await pumpMixer(tester);
    await tester.tap(find.byKey(Key('mixerMute_${laneIds.last}')));
    await tester.pumpAndSettle();
    SongLane lane() => container
        .read(songwriterProvider)
        .sections
        .single
        .lanes
        .firstWhere((l) => l.id == laneIds.last);
    expect(lane().muted, true);
    await tester.tap(find.byKey(Key('mixerMute_${laneIds.last}')));
    await tester.pumpAndSettle();
    expect(lane().muted, false);
  });

  group('Whole song', () {
    late ProviderContainer container;
    SongwriterNotifier writer() => container.read(songwriterProvider.notifier);
    SongwriterProjectSnapshot project() => container.read(songwriterProvider);
    List<SongSection> sections() => project().sections;

    /// The lanes of the track first played by [laneId], section by section.
    List<SongLane> track(String laneId) {
      for (final section in sections()) {
        for (final lane in section.lanes) {
          if (lane.id == laneId) {
            return [
              for (final place in trackLanes(sections(), section, lane))
                place.lane,
            ];
          }
        }
      }
      return const [];
    }

    String keyOf(String action, String laneId) => 'mixer${action}_$laneId';

    /// The Writer over [count] sections, each with the song's guitar chords
    /// (with a rhythm where [rhythmIn] says so) and a Notes track, Riff.
    Future<({String chords, String riff})> show(
      WidgetTester tester, {
      int count = 8,
      bool Function(int section)? rhythmIn,
      Size size = const Size(390, 844),
      double scale = 1,
    }) async {
      useWindow(tester, size);
      container = ProviderContainer();
      addTearDown(container.dispose);
      final saves = container.read(saveSystemProvider.notifier);
      saves.selectProject(
        saves.createProject(
          'Song',
          const ProjectConfig(
            defaultHarmonyInstrument: HarmonyLaneInstrument.fretboard,
          ),
        )!,
      );
      for (var i = 0; i < count; i++) {
        writer().addSection(label: 'Part ${i + 1}', lengthBars: 4);
        final section = sections().last;
        writer().addHarmonyChord(
          sectionId: section.id,
          laneId: section.lanes.first.id,
          block: makeHarmonyBlock(
            startBar: 0,
            spanBars: 4,
            chordSymbol: 'C',
            chordRootPc: 0,
            chordQuality: '',
            chordNotes: const ['C', 'E', 'G'],
          ),
        );
        writer().addLane(
          sectionId: section.id,
          kind: SongLaneKind.melody,
          label: 'Riff',
        );
        if (rhythmIn?.call(i) ?? false) {
          writer().assignRhythm(
            sectionId: section.id,
            harmonyLaneId: section.lanes.first.id,
            pattern: starterRhythms(project().config).first,
          );
        }
      }
      await pumpStudio(
        tester,
        container,
        scale: scale,
        child: const SongwriterScreenSheet(),
      );
      SongLane first(SongLaneKind kind) =>
          sections().first.lanes.firstWhere((lane) => lane.kind == kind);
      return (
        chords: first(SongLaneKind.harmony).id,
        riff: first(SongLaneKind.melody).id,
      );
    }

    testWidgets('three taps silence a track in eight sections, one Undo', (
      tester,
    ) async {
      final song = await show(tester);
      final undos = writer().undoCount;

      await tester.tap(find.byKey(const Key('writerMenuButton')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('writerMenuTile_mixer')));
      await tester.pumpAndSettle();
      expect(find.text('All 8 sections'), findsOneWidget);
      expect(find.byKey(const Key('trackScope_song')), findsNothing);
      await tester.tap(find.byKey(Key(keyOf('Mute', song.riff))));
      await tester.pumpAndSettle();

      expect(track(song.riff), hasLength(8));
      expect(track(song.riff).every((lane) => lane.muted), isTrue);
      expect(track(song.chords).any((lane) => lane.muted), isFalse);
      expect(writer().undoCount, undos + 1);
      expect(writer().undo(), isTrue);
      await tester.pumpAndSettle();
      expect(track(song.riff).any((lane) => lane.muted), isFalse);
    });

    testWidgets('muting chords takes their rhythms along, in one Undo', (
      tester,
    ) async {
      final song = await show(
        tester,
        count: 3,
        rhythmIn: (section) => section > 0,
      );
      final rhythm = sections()[1].lanes.last;
      expect(rhythm.kind, SongLaneKind.guitarStrum);
      final undos = writer().undoCount;

      await tapWriterMenu(tester, 'mixer');
      expect(find.text('Rhythm'), findsOneWidget);
      await tester.tap(find.byKey(Key(keyOf('Mute', song.chords))));
      await tester.pumpAndSettle();
      expect(track(rhythm.id), hasLength(2));
      expect(
        [...track(song.chords), ...track(rhythm.id)].every((l) => l.muted),
        isTrue,
      );
      expect(writer().undoCount, undos + 1);

      // The rhythm's own mute is for the rhythm alone.
      await tester.tap(find.byKey(Key(keyOf('Mute', rhythm.id))));
      await tester.pumpAndSettle();
      expect(track(rhythm.id).any((lane) => lane.muted), isFalse);
      expect(track(song.chords).every((lane) => lane.muted), isTrue);
      expect(find.text('Muted in 1 of 3 sections'), findsOneWidget);
    });

    testWidgets('opening it changes nothing, and differences read as Mixed', (
      tester,
    ) async {
      final song = await show(tester, count: 3);
      final second = track(song.riff)[1];
      writer()
        ..setLaneVolume(
          sectionId: sections()[1].id,
          laneId: second.id,
          volume: 0.4,
        )
        ..setLaneMuted(
          sectionId: sections()[1].id,
          laneId: second.id,
          muted: true,
        );
      await tester.pumpAndSettle();
      final before = project();
      final undos = writer().undoCount;

      await tapWriterMenu(tester, 'mixer');
      expect(find.text('Mixed'), findsOneWidget);
      expect(find.text('Muted in 1 of 3 sections'), findsOneWidget);
      final volume = find.byKey(Key(keyOf('Volume', song.riff)));
      expect(tester.widget<Slider>(volume).value, closeTo(0.8, 1e-9));
      // A touch on the thumb that moves nothing keeps the differences.
      final slider = tester.widget<Slider>(volume);
      slider.onChangeEnd!(slider.value);
      await closeSheet(tester);
      expect(project(), same(before));
      expect(writer().undoCount, undos);

      await tapWriterMenu(tester, 'mixer');
      await tester.drag(volume, const Offset(-400, 0));
      await tester.pumpAndSettle();
      expect(track(song.riff).map((lane) => lane.volume).toSet(), {0.0});
      expect(find.text('Mixed'), findsNothing);
      expect(writer().undoCount, undos + 1);
      writer().undo();
      expect(track(song.riff).map((lane) => lane.volume), [1, 0.4, 1]);
    });

    testWidgets('a section can be widened to the song and back', (
      tester,
    ) async {
      final song = await show(tester, count: 2);
      await tapWriterKey(tester, 'sectionMixer_${sections().first.id}');
      expect(
        tester.widget<Text>(find.byKey(const Key('mixerScope'))).data,
        'Part 1',
      );
      await tester.tap(find.byKey(Key(keyOf('Mute', song.riff))));
      await tester.pumpAndSettle();
      expect(track(song.riff).map((lane) => lane.muted), [true, false]);

      await tester.tap(find.byKey(const Key('trackScope_song')));
      await tester.pumpAndSettle();
      expect(find.text('Muted in 1 of 2 sections'), findsOneWidget);
      // The first tap silences what still sounds.
      await tester.tap(find.byKey(Key(keyOf('Mute', song.riff))));
      await tester.pumpAndSettle();
      expect(track(song.riff).map((lane) => lane.muted), [true, true]);
      await tester.drag(
        find.byKey(Key(keyOf('Pan', song.riff))),
        const Offset(400, 0),
      );
      await tester.pumpAndSettle();
      expect(track(song.riff).map((lane) => lane.pan), [1, 1]);

      await tester.tap(find.byKey(const Key('trackScope_section')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(Key(keyOf('Mute', song.riff))));
      await tester.pumpAndSettle();
      expect(track(song.riff).map((lane) => lane.muted), [false, true]);
    });

    testWidgets('a name goes to one section or to the whole song', (
      tester,
    ) async {
      final song = await show(tester, count: 3);
      Future<void> rename(String name, {String? scope}) async {
        if (scope != null) {
          await tester.tap(find.byKey(Key('trackScope_$scope')));
          await tester.pumpAndSettle();
        }
        await tester.enterText(find.byKey(const Key('laneRenameField')), name);
        await tester.tap(find.text('Save'));
        await tester.pumpAndSettle();
      }

      List<String?> names() => [
        for (final lane in track(song.riff)) lane.label,
      ];

      await openTrackSheet(tester, song.riff);
      await tapInWriter(tester, find.text('Rename…'));
      await rename('Solo');
      expect(names(), ['Solo', 'Riff', 'Riff']);

      final undos = writer().undoCount;
      await openTrackSheet(tester, song.riff);
      await tapInWriter(tester, find.text('Rename…'));
      await rename('Lead', scope: 'song');
      expect(names(), ['Lead', 'Lead', 'Lead']);
      expect(writer().undoCount, undos + 1);

      // From the song's Mixer the name starts out for the song.
      await tapWriterMenu(tester, 'mixer');
      await tapWriterKey(tester, keyOf('Rename', song.riff));
      await rename('Hook');
      expect(names(), ['Hook', 'Hook', 'Hook']);
    });

    testWidgets('a track of one section is renamed without a question', (
      tester,
    ) async {
      final song = await show(tester, count: 1);
      await openTrackSheet(tester, song.riff);
      await tapInWriter(tester, find.text('Rename…'));
      expect(find.byKey(const Key('trackScope_song')), findsNothing);
      expect(find.byKey(const Key('laneRenameField')), findsOneWidget);
    });

    testWidgets('fits narrow, short and wide screens with large text', (
      tester,
    ) async {
      for (final size in const [
        Size(320, 844),
        Size(390, 844),
        Size(844, 390),
        Size(1024, 768),
      ]) {
        for (final scale in [1.0, 1.5]) {
          final song = await show(
            tester,
            count: 3,
            rhythmIn: (section) => section == 1,
            size: size,
            scale: scale,
          );
          writer()
            ..setLaneVolume(
              sectionId: sections()[1].id,
              laneId: track(song.riff)[1].id,
              volume: 0.4,
            )
            ..setLaneMuted(
              sectionId: sections()[1].id,
              laneId: track(song.riff)[1].id,
              muted: true,
            );
          await tapWriterMenu(tester, 'mixer');
          expect(tester.takeException(), isNull, reason: '$size ×$scale');
          await tapWriterKey(tester, keyOf('Rename', song.riff));
          expect(tester.takeException(), isNull, reason: '$size ×$scale');
          expect(find.byKey(const Key('trackScope_song')), findsOneWidget);
          await tester.pumpWidget(const SizedBox());
        }
      }
    });
  });
}
