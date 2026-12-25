/// Playback feedback on melody, drum and strum lanes: one playhead on the row
/// that plays, and the notes, hits or stroke sounding at that tick.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:muzician/features/songwriter/songwriter_flow_preview.dart';
import 'package:muzician/features/songwriter/songwriter_melody_preview.dart';
import 'package:muzician/features/songwriter/songwriter_playhead.dart';
import 'package:muzician/features/songwriter/songwriter_screen_sheet.dart';
import 'package:muzician/models/app_theme_variant.dart';
import 'package:muzician/models/arrangement_content.dart';
import 'package:muzician/models/songwriter.dart';
import 'package:muzician/schema/rules/songwriter_playback_rules.dart';
import 'package:muzician/store/songwriter_playback_store.dart';
import 'package:muzician/store/songwriter_store.dart';
import 'package:muzician/theme/studio_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Position extends Notifier<SongwriterActivePosition?> {
  @override
  SongwriterActivePosition? build() => null;
  void set(SongwriterActivePosition? value) => state = value;
}

class _Tick extends Notifier<int> {
  @override
  int build() => 0;
  void set(int value) => state = value;
}

final _position = NotifierProvider<_Position, SongwriterActivePosition?>(
  _Position.new,
);
final _tick = NotifierProvider<_Tick, int>(_Tick.new);

typedef _Fixture = ({
  ProviderContainer container,
  SongwriterNotifier writer,
  String sectionId,
});

_Fixture _setUp({int bars = 8}) {
  final container = ProviderContainer(
    overrides: [
      songwriterActivePositionProvider.overrideWith(
        (ref) => ref.watch(_position),
      ),
      songwriterTickInBarProvider.overrideWith((ref) => ref.watch(_tick)),
    ],
  );
  addTearDown(container.dispose);
  final writer = container.read(songwriterProvider.notifier);
  writer.addSection(lengthBars: bars);
  return (
    container: container,
    writer: writer,
    sectionId: container.read(songwriterProvider).sections.single.id,
  );
}

Future<void> _pump(WidgetTester tester, _Fixture f) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(440, 1800);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: f.container,
      child: MaterialApp(
        theme: StudioTheme.data(AppThemeVariant.flowLime),
        home: const Scaffold(body: SongwriterScreenSheet()),
      ),
    ),
  );
  await tester.pump(const Duration(milliseconds: 600));
}

Future<void> _playAt(
  WidgetTester tester,
  _Fixture f, {
  required int bar,
  int tick = 0,
}) async {
  f.container.read(_tick.notifier).set(tick);
  f.container
      .read(_position.notifier)
      .set(
        SongwriterActivePosition(
          sectionId: f.sectionId,
          instanceIndex: 0,
          localBar: bar,
        ),
      );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

/// The playhead rows of [lane] that draw a line now.
List<int> _activeRows(WidgetTester tester, Finder lane) => [
  for (final row in tester.widgetList<SongwriterRowPlayhead>(
    find.descendant(of: lane, matching: find.byType(SongwriterRowPlayhead)),
  ))
    if (find
        .descendant(of: find.byWidget(row), matching: find.byType(CustomPaint))
        .evaluate()
        .isNotEmpty)
      row.rowStartBar,
];

String _addMelody(_Fixture f) {
  final laneId = f.writer.addLane(
    sectionId: f.sectionId,
    kind: SongLaneKind.melody,
  );
  final patternId = f.writer.addMelodyPattern(lengthTicks: 128);
  f.writer
    ..updateMelodyPattern(
      f.writer.state.melodyPatterns
          .singleWhere((p) => p.id == patternId)
          .copyWith(
            notes: const [
              NotePatternNote(
                id: 'a',
                midiNote: 60,
                startTick: 0,
                durationTicks: 4,
              ),
              NotePatternNote(
                id: 'b',
                midiNote: 64,
                startTick: 84,
                durationTicks: 4,
              ),
              NotePatternNote(
                id: 'end',
                midiNote: 67,
                startTick: 124,
                durationTicks: 4,
              ),
            ],
          ),
    )
    ..addMelodyBlock(
      sectionId: f.sectionId,
      laneId: laneId,
      patternId: patternId,
      startBar: 0,
      spanBars: 8,
    );
  return laneId;
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('melody: playhead and sounding notes on the active row only', (
    tester,
  ) async {
    final f = _setUp();
    final laneId = _addMelody(f);
    await _pump(tester, f);
    final lane = find.byKey(Key('sheetMelodyLane_${laneId}_0'));
    expect(_activeRows(tester, lane), isEmpty);
    Finder sounding() => find.descendant(
      of: lane,
      matching: find.byWidgetPredicate(
        (w) => w is SongwriterMelodyPreview && w.soundingTick != null,
      ),
    );
    expect(sounding(), findsNothing);

    await _playAt(tester, f, bar: 5, tick: 6);
    expect(_activeRows(tester, lane), [4]);
    // Bar 5 of a 16-tick bar, tick 6: the second note, 84..88, is sounding.
    final overlay = tester.widget<SongwriterMelodyPreview>(sounding());
    expect(overlay.soundingTick, 86);
    expect(overlay.segmentStartTick, 64);

    await _playAt(tester, f, bar: 0);
    expect(_activeRows(tester, lane), [0]);
    expect(
      tester.widget<SongwriterMelodyPreview>(sounding()).segmentStartTick,
      0,
    );
  });

  testWidgets('a muted melody keeps the playhead and lights no note', (
    tester,
  ) async {
    final f = _setUp();
    final laneId = _addMelody(f);
    f.writer.setLaneMuted(sectionId: f.sectionId, laneId: laneId, muted: true);
    await _pump(tester, f);
    await _playAt(tester, f, bar: 1);
    final lane = find.byKey(Key('sheetMelodyLane_${laneId}_0'));
    expect(_activeRows(tester, lane), [0]);
    expect(
      find.byWidgetPredicate(
        (w) => w is SongwriterMelodyPreview && w.soundingTick != null,
      ),
      findsNothing,
    );
  });

  testWidgets('drums: playhead and struck hits, one block or several', (
    tester,
  ) async {
    final f = _setUp();
    final patternId = f.writer.addDrumPattern();
    f.writer.updateDrumPattern(
      f.writer.state.drumPatterns.single.copyWith(
        lanes: const [
          DrumLaneSequence(laneId: DrumLaneId.kick, activeTicks: [0, 8]),
        ],
      ),
    );
    String addLane(List<(int, int)> blocks) {
      final id = f.writer.addLane(
        sectionId: f.sectionId,
        kind: SongLaneKind.drum,
      );
      for (final (start, span) in blocks) {
        f.writer.addDrumBlock(
          sectionId: f.sectionId,
          laneId: id,
          patternId: patternId,
          startBar: start,
          spanBars: span,
        );
      }
      return id;
    }

    final single = addLane([(0, 8)]);
    final several = addLane([(0, 4), (4, 4)]);
    await _pump(tester, f);
    await _playAt(tester, f, bar: 6, tick: 8);

    final strip = find.byKey(Key('sheetDrumLane_${single}_0'));
    expect(_activeRows(tester, strip), [0]);
    final painters = tester
        .widgetList<CustomPaint>(
          find.descendant(of: strip, matching: find.byType(CustomPaint)),
        )
        .map((paint) => paint.painter)
        .whereType<FlowDrumPainter>();
    expect(painters.map((p) => p.soundingTick), [null, 6 * 16 + 8]);
    final lane = find.byKey(Key('sheetDrumLane_${several}_0'));
    expect(_activeRows(tester, lane), [4]);

    // The hits span the block, so each one sits under the playhead when struck.
    final tile = tester.getRect(
      find
          .descendant(
            of: lane,
            matching: find.byKey(Key('sheetDrumTile_$patternId')),
          )
          .first,
    );
    final hits = tester.getRect(
      find
          .descendant(
            of: lane,
            matching: find.byWidgetPredicate(
              (w) => w is CustomPaint && w.painter is FlowDrumPainter,
            ),
          )
          .first,
    );
    expect(hits.left, closeTo(tile.left, 4));
    expect(hits.right, closeTo(tile.right, 4));
  });

  testWidgets('guitar strum: playhead and the ringing stroke stand out', (
    tester,
  ) async {
    final f = _setUp();
    final laneId = f.writer.addLane(
      sectionId: f.sectionId,
      kind: SongLaneKind.guitarStrum,
    );
    final patternId = f.writer.addGuitarStrumPattern(lengthTicks: 16);
    f.writer
      ..updateGuitarStrumPattern(
        f.writer.state.guitarStrumPatterns.single.copyWith(
          events: const [
            GuitarStrumEvent(tick: 0, direction: GuitarStrumDirection.down),
            GuitarStrumEvent(tick: 8, direction: GuitarStrumDirection.up),
          ],
        ),
      )
      ..addGuitarStrumBlock(
        sectionId: f.sectionId,
        laneId: laneId,
        patternId: patternId,
        startBar: 0,
        spanBars: 8,
      );
    await _pump(tester, f);
    final lane = find.byKey(Key('sheetGuitarStrumLane_${laneId}_0'));
    List<double?> strokes() => [
      for (final icon in tester.widgetList<Icon>(
        find.descendant(
          of: lane,
          matching: find.byWidgetPredicate(
            (w) =>
                w is Icon &&
                (w.icon == Icons.arrow_downward_rounded ||
                    w.icon == Icons.arrow_upward_rounded),
          ),
        ),
      ))
        icon.size,
    ];
    expect(strokes(), [14, 14, 14, 14]);

    // Bar 5 is on the second row; tick 9 is inside the up stroke's gate.
    await _playAt(tester, f, bar: 5, tick: 9);
    expect(_activeRows(tester, lane), [4]);
    expect(strokes(), [14, 14, 14, 20]);

    // Past the gate nothing rings.
    await _playAt(tester, f, bar: 5, tick: 12);
    expect(strokes(), [14, 14, 14, 14]);
  });
}
