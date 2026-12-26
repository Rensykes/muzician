import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:muzician/features/songwriter/songwriter_mixer_sheet.dart';
import 'package:muzician/models/songwriter.dart';
import 'package:muzician/store/songwriter_store.dart';

void main() {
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
}
