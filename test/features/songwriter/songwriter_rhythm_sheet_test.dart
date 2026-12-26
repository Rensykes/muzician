import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:muzician/features/songwriter/guitar_strum_pattern_sheet.dart';
import 'package:muzician/features/songwriter/songwriter_rhythm_sheet.dart';
import 'package:muzician/features/songwriter/songwriter_strokes.dart';
import 'package:muzician/features/songwriter/songwriter_track.dart';
import 'package:muzician/models/harmony_lane_instrument.dart';
import 'package:muzician/models/songwriter.dart';
import 'package:muzician/schema/rules/songwriter_rhythm_rules.dart';
import 'package:muzician/store/playback_voice_prepare_sink.dart';
import 'package:muzician/store/songwriter_playback_store.dart';
import 'package:muzician/store/songwriter_rhythm_preview_store.dart';
import 'package:muzician/store/songwriter_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/studio_host.dart';

const _guitar = HarmonyLaneInstrument.fretboard;

SongLane _chords(
  String id,
  String trackId, {
  HarmonyLaneInstrument instrument = _guitar,
}) => SongLane(
  id: id,
  trackId: trackId,
  kind: SongLaneKind.harmony,
  order: 0,
  harmonyInstrument: instrument,
  blocks: [
    SongBlock(
      id: '$id-c',
      startBar: 0,
      spanBars: 4,
      chordRootPc: 0,
      chordQuality: '',
    ),
  ],
);

SongLane _rhythm(
  String anchor,
  String patternId, {
  bool? replaces = true,
  int repeat = 1,
  int span = 4,
}) => SongLane(
  id: '$anchor-rhythm',
  kind: SongLaneKind.guitarStrum,
  order: 1,
  anchorLaneId: anchor,
  rhythmReplacesHit: replaces,
  repeat: repeat,
  blocks: [
    SongBlock(
      id: '$anchor-r',
      startBar: 0,
      spanBars: span,
      patternId: patternId,
    ),
  ],
);

GuitarStrumPattern _pattern(
  String id, {
  String? name,
  int bars = 1,
}) => GuitarStrumPattern(
  id: id,
  name: name ?? id,
  lengthTicks: 16 * bars,
  events: [
    for (var bar = 0; bar < bars; bar++) ...[
      GuitarStrumEvent(tick: bar * 16, direction: GuitarStrumDirection.down),
      GuitarStrumEvent(tick: bar * 16 + 6, direction: GuitarStrumDirection.up),
    ],
  ],
);

/// A verse and a chorus of four bars, with the lanes a test gives them.
class _Song {
  _Song(this.tester);

  final WidgetTester tester;
  late final ProviderContainer container;
  var heard = 0;

  SongwriterNotifier get writer => container.read(songwriterProvider.notifier);
  SongwriterProjectSnapshot get project => container.read(songwriterProvider);

  Future<void> open({
    required List<SongLane> verse,
    List<SongLane> chorus = const [],
    List<GuitarStrumPattern> patterns = const [],
    RhythmBarRange? bars,
    String laneId = 'v',
    Size size = const Size(390, 844),
    double scale = 1,
  }) async {
    useWindow(tester, size);
    container = ProviderContainer(
      overrides: [
        playbackVoicePrepareSinkProvider.overrideWithValue(
          (voices, {int? sequencedPlayers}) async {},
        ),
        songwriterGuitarStrokeSinkProvider.overrideWithValue(
          ({required strings, required volume, required pan, guitarTone}) =>
              heard++,
        ),
        songwriterGuitarNoteSinkProvider.overrideWithValue(
          (notes, volume, pan, {duration, guitarTone}) => heard++,
        ),
        songwriterSequencedNoteStopSinkProvider.overrideWithValue(() {}),
      ],
    );
    addTearDown(container.dispose);
    await writer.loadProject(
      SongwriterProjectSnapshot(
        config: const SongwriterConfig(tempo: 120, beatsPerBar: 4, beatUnit: 4),
        sections: [
          for (final (index, (id, lanes)) in [
            ('verse', verse),
            if (chorus.isNotEmpty) ('chorus', chorus),
          ].indexed)
            SongSection(id: id, lengthBars: 4, order: index, lanes: lanes),
        ],
        guitarStrumPatterns: patterns,
      ),
    );
    await pumpStudio(
      tester,
      container,
      scale: scale,
      child: Consumer(
        builder: (context, ref, _) => TextButton(
          onPressed: () {
            final section = project.sections.first;
            showRhythmSheet(
              context,
              SongTrack(
                project: project,
                section: section,
                lane: section.lanes.singleWhere((lane) => lane.id == laneId),
                defaultInstrument: _guitar,
              ),
              bars: bars,
            );
          },
          child: const Text('Open'),
        ),
      ),
    );
    await tap(find.text('Open'));
  }

  Future<void> tap(Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> tapKey(String key) => tap(find.byKey(Key(key)));

  bool chosen(String id) =>
      tester
          .widget<Icon>(
            find
                .descendant(
                  of: find.byKey(Key('rhythmChoice_$id')),
                  matching: find.byType(Icon),
                )
                .first,
          )
          .icon ==
      Icons.radio_button_checked;

  SwitchListTile get alsoHit =>
      tester.widget(find.byKey(const Key('rhythmAlsoHit')));

  /// What each bar of the chord track of a section plays, by pattern name;
  /// `-` for once per bar.
  List<String> bars(int section) {
    final at = project.sections[section];
    final names = {
      for (final pattern in project.guitarStrumPatterns)
        pattern.id: pattern.name,
    };
    return [
      for (var bar = 0; bar < at.lengthBars; bar++)
        rhythmsPlayed(
          project,
          at,
          at.lanes.first.id,
          projectDefault: _guitar,
          fromBar: bar,
          toBarExclusive: bar + 1,
        ).map((id) => id == null ? '-' : names[id]!).join('+'),
    ];
  }

  /// Runs [change], which must be one undo step that takes everything back.
  Future<void> oneStep(Future<void> Function() change) async {
    final before = project;
    final steps = writer.undoCount;
    await change();
    expect(writer.undoCount, steps + 1);
    final after = project;
    expect(writer.undo(), isTrue);
    expect(project.toJson(), before.toJson());
    expect(writer.redo(), isTrue);
    expect(project.toJson(), after.toJson());
    await tester.pumpAndSettle();
  }
}

void main() {
  setUpAll(loadAppFont);
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('opening it and listening leave the song as it is', (
    tester,
  ) async {
    final song = _Song(tester);
    await song.open(verse: [_chords('v', 'guitar')]);
    final before = song.project;
    final steps = song.writer.undoCount;
    expect(find.text('Rhythm · Guitar chords'), findsOneWidget);
    expect(song.chosen('once'), isTrue);
    expect(find.text('In this project'), findsNothing);
    // One section has the track: nowhere else to write the choice.
    expect(find.byKey(const Key('trackScope_song')), findsNothing);
    expect(song.alsoHit.onChanged, isNull);

    await tester.tap(find.byKey(const Key('rhythmListen_starter-folk')));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byTooltip('Stop Folk'), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    expect(find.byTooltip('Stop Folk'), findsNothing);
    expect(song.heard, 6);

    // Closing the sheet cuts a rhythm short.
    await tester.tap(find.byKey(const Key('rhythmListen_starter-eighths')));
    await tester.pump(const Duration(milliseconds: 100));
    song.heard = 0;
    await tester.tap(find.byIcon(Icons.close_rounded));
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(song.container.exists(rhythmPreviewProvider), isFalse);
    expect(song.heard, lessThan(3));

    expect(song.project, same(before));
    expect(song.writer.undoCount, steps);
  });

  testWidgets('a choice is one step, stays on its row and can be taken back', (
    tester,
  ) async {
    final song = _Song(tester);
    await song.open(verse: [_chords('v', 'guitar')]);

    await song.oneStep(() => song.tapKey('rhythmChoice_starter-folk'));
    expect(song.bars(0), ['Folk', 'Folk', 'Folk', 'Folk']);
    expect(song.chosen('starter-folk'), isTrue);
    expect(song.chosen('once'), isFalse);
    // Choosing it again changes nothing.
    final steps = song.writer.undoCount;
    await song.tapKey('rhythmChoice_starter-folk');
    expect(song.writer.undoCount, steps);

    await song.oneStep(() => song.tapKey('rhythmChoice_starter-eighths'));
    await song.oneStep(() => song.tapKey('rhythmChoice_once'));
    expect(song.bars(0), ['-', '-', '-', '-']);
    expect(song.project.guitarStrumPatterns.map((pattern) => pattern.name), [
      'Folk',
      'Eighths',
    ]);
  });

  testWidgets('This section is the default, Whole song reaches them all', (
    tester,
  ) async {
    final song = _Song(tester);
    await song.open(
      verse: [_chords('v', 'guitar')],
      chorus: [
        _chords('c', 'guitar'),
        _chords('other', 'second'),
        _rhythm('other', 'mine'),
      ],
      patterns: [_pattern('mine', name: 'Mine')],
    );
    await song.oneStep(() => song.tapKey('rhythmChoice_mine'));
    expect(song.bars(0), everyElement('Mine'));
    expect(song.bars(1), everyElement('-'));

    await song.tapKey('trackScope_song');
    // The sections do not agree, so no row is the choice.
    expect(song.chosen('mine'), isFalse);
    expect(song.chosen('once'), isFalse);
    await song.oneStep(() => song.tapKey('rhythmChoice_starter-off-beat'));
    expect(song.bars(0), everyElement('Off-beat'));
    expect(song.bars(1), everyElement('Off-beat'));
    expect(song.chosen('starter-off-beat'), isTrue);
    // The other track of the chorus is not touched.
    expect(
      song.project.sections.last.lanes
          .singleWhere((lane) => lane.id == 'other-rhythm')
          .blocks
          .single
          .patternId,
      'mine',
    );

    await song.oneStep(() => song.tapKey('rhythmAlsoHit'));
    for (final section in song.project.sections) {
      expect(rhythmKeepsHit(section, section.lanes.first.id), isTrue);
    }
    await song.oneStep(() => song.tapKey('rhythmChoice_once'));
    expect(song.bars(1), everyElement('-'));
  });

  testWidgets('some bars: the others play what they played', (tester) async {
    final song = _Song(tester);
    await song.open(
      verse: [_chords('v', 'guitar'), _rhythm('v', 'mine')],
      patterns: [_pattern('mine', name: 'Mine')],
      bars: (from: 1, to: 2),
    );
    await song.oneStep(() => song.tapKey('rhythmChoice_once'));
    expect(song.bars(0), ['Mine', '-', 'Mine', 'Mine']);

    await song.tapKey('rhythmToBar');
    await song.tap(find.text('3').last);
    // Bars 2 and 3 do not play the same.
    expect(song.chosen('mine') || song.chosen('once'), isFalse);
    await song.oneStep(() => song.tapKey('rhythmChoice_starter-folk'));
    expect(song.bars(0), ['Mine', 'Folk', 'Folk', 'Mine']);
  });

  testWidgets(
    'some bars of a rhythm that repeats are refused with the reason',
    (tester) async {
      final song = _Song(tester);
      await song.open(
        verse: [
          _chords('v', 'guitar'),
          _rhythm('v', 'mine', repeat: 2, span: 2),
        ],
        patterns: [_pattern('mine', name: 'Mine')],
        bars: (from: 1, to: 2),
      );
      final before = song.project;
      expect(find.byKey(const Key('rhythmProblem')), findsOneWidget);
      expect(find.textContaining('repeats over the section'), findsOneWidget);
      await song.tapKey('rhythmChoice_starter-folk');
      await song.tapKey('rhythmNew');
      expect(song.project, same(before));

      // All the bars are the whole section, which can change.
      await song.tapKey('rhythmFromBar');
      await song.tap(find.text('1').last);
      await song.tapKey('rhythmToBar');
      await song.tap(find.text('4').last);
      expect(find.byKey(const Key('rhythmProblem')), findsNothing);
      await song.oneStep(() => song.tapKey('rhythmChoice_starter-folk'));
      expect(song.bars(0), everyElement('Folk'));
    },
  );

  testWidgets('a rhythm of an earlier version keeps its hit, and is named', (
    tester,
  ) async {
    final song = _Song(tester);
    await song.open(
      verse: [_chords('v', 'guitar'), _rhythm('v', 'old', replaces: null)],
      patterns: [_pattern('old', name: 'Strum')],
    );
    final before = song.project;
    expect(song.chosen('old'), isTrue);
    expect(find.text('Rhythm'), findsOneWidget);
    expect(find.textContaining('Strum'), findsNothing);
    expect(find.text('Source'), findsNothing);
    expect(song.alsoHit.value, isTrue);
    expect(song.project, same(before));

    // A choice of another rhythm does not take the hit away either.
    await song.tapKey('rhythmChoice_starter-folk');
    expect(song.alsoHit.value, isTrue);
    await song.oneStep(() => song.tapKey('rhythmAlsoHit'));
    expect(song.alsoHit.value, isFalse);
    expect(song.project.sections.first.lanes.last.rhythmReplacesHit, isTrue);
  });

  testWidgets('a silent rhythm on Piano counts as none until one is chosen', (
    tester,
  ) async {
    final song = _Song(tester);
    await song.open(
      verse: [
        _chords('v', 'keys', instrument: HarmonyLaneInstrument.piano),
        _rhythm('v', 'old', replaces: null),
      ],
      patterns: [_pattern('old', name: 'Old')],
    );
    expect(find.text('Rhythm · Piano chords'), findsOneWidget);
    expect(song.chosen('once'), isTrue);
    expect(song.alsoHit.onChanged, isNull);
    await song.oneStep(() => song.tapKey('rhythmChoice_old'));
    expect(song.bars(0), everyElement('Old'));
    expect(song.chosen('old'), isTrue);
    // Full chords: a dot for each, no arrows.
    expect(find.byIcon(Icons.arrow_downward_rounded), findsNothing);
    expect(find.byIcon(Icons.circle), findsWidgets);
  });

  testWidgets('a new rhythm is given and opened in one step, then named', (
    tester,
  ) async {
    final song = _Song(tester);
    await song.open(verse: [_chords('v', 'guitar')]);
    await song.oneStep(() => song.tapKey('rhythmNew'));
    expect(song.bars(0), everyElement('Rhythm'));
    expect(find.text('Edit rhythm'), findsOneWidget);
    // Alone in the song: nothing to warn about.
    expect(find.byKey(const Key('rhythmPlaces')), findsNothing);

    await song.oneStep(() async {
      await tester.enterText(find.byKey(const Key('rhythmName')), 'Bossa');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
    });
    expect(song.project.guitarStrumPatterns.single.name, 'Bossa');
    await song.oneStep(() => song.tapKey('rhythmClear'));
    expect(song.project.guitarStrumPatterns.single.events, isEmpty);
    await song.oneStep(() => song.tapKey('guitarStrumStep_2'));
    expect(
      song.project.guitarStrumPatterns.single.events.single.direction,
      GuitarStrumDirection.down,
    );

    // A name left in the field is kept when the editor closes.
    await tester.enterText(find.byKey(const Key('rhythmName')), 'Bossa 2');
    await tester.tap(find.byIcon(Icons.close_rounded).last);
    await tester.pumpAndSettle();
    expect(song.project.guitarStrumPatterns.single.name, 'Bossa 2');
    expect(find.text('Bossa 2'), findsOneWidget);
  });

  testWidgets('an edit is heard wherever the rhythm is used, a copy is not', (
    tester,
  ) async {
    final song = _Song(tester);
    await song.open(
      verse: [
        _chords('v', 'guitar'),
        _rhythm('v', 'mine'),
        _chords('w', 'second'),
        _rhythm('w', 'mine'),
      ],
      chorus: [_chords('c', 'guitar'), _rhythm('c', 'mine')],
      patterns: [_pattern('mine', name: 'Mine')],
    );
    await song.tapKey('rhythmEdit_mine');
    expect(find.textContaining('Used in 3 places'), findsOneWidget);

    await song.oneStep(() => song.tapKey('rhythmEditCopy'));
    // The field shows the copy, and so do the steps from here on.
    expect(find.text('Mine copy'), findsWidgets);
    expect(find.byKey(const Key('rhythmPlaces')), findsNothing);
    await song.tapKey('guitarStrumStep_3');
    expect(song.bars(0), everyElement('Mine copy'));
    expect(song.bars(1), everyElement('Mine'));
    final [original, copy] = song.project.guitarStrumPatterns;
    expect([for (final event in original.events) event.tick], [0, 6]);
    expect(copy.events, hasLength(3));
    expect(
      song.project.sections.first.lanes.last.blocks.single.patternId,
      original.id,
    );
  });

  testWidgets('on Piano a step is on or off, and keeps its direction', (
    tester,
  ) async {
    final song = _Song(tester);
    await song.open(
      verse: [
        _chords('v', 'keys', instrument: HarmonyLaneInstrument.piano),
        _rhythm('v', 'mine'),
      ],
      patterns: [_pattern('mine')],
    );
    await song.tapKey('rhythmEdit_mine');
    expect(find.text('↑'), findsNothing);
    List<(int, GuitarStrumDirection)> strokes() => [
      for (final event in song.project.guitarStrumPatterns.single.events)
        (event.tick, event.direction),
    ];
    // Another step leaves the up stroke of a guitar alone.
    await song.tapKey('guitarStrumStep_4');
    expect(strokes(), [
      (0, GuitarStrumDirection.down),
      (4, GuitarStrumDirection.down),
      (6, GuitarStrumDirection.up),
    ]);
    await song.tapKey('guitarStrumStep_6');
    await song.tapKey('guitarStrumStep_4');
    expect(strokes(), [(0, GuitarStrumDirection.down)]);
  });

  group('a rhythm of 3 bars, as a cut section used to leave', () {
    Future<_Song> openEditor(WidgetTester tester) async {
      final song = _Song(tester);
      await song.open(
        verse: [_chords('v', 'guitar'), _rhythm('v', 'cut', span: 3)],
        patterns: [_pattern('cut', bars: 3)],
      );
      return song;
    }

    testWidgets('opens whole, and a step changes only that step', (
      tester,
    ) async {
      final song = await openEditor(tester);
      final before = song.project.guitarStrumPatterns.single;
      expect(find.text('cut · 3 bars'), findsOneWidget);
      await song.tapKey('rhythmEdit_cut');
      expect(tester.takeException(), isNull);
      expect(find.text('3 bars'), findsOneWidget);
      expect(song.project.guitarStrumPatterns.single, same(before));

      await song.oneStep(() => song.tapKey('guitarStrumStep_40'));
      final after = song.project.guitarStrumPatterns.single;
      expect(after.lengthTicks, 48);
      expect(after.events, hasLength(before.events.length + 1));
    });

    testWidgets('can become 2 bars and 3 again', (tester) async {
      final song = await openEditor(tester);
      await song.tapKey('rhythmEdit_cut');
      await song.oneStep(() async {
        await song.tapKey('guitarStrumPatternLength');
        await song.tap(find.text('2 bars').last);
      });
      expect(song.project.guitarStrumPatterns.single.lengthTicks, 32);
      await song.tapKey('guitarStrumPatternLength');
      expect(find.text('3 bars'), findsWidgets);
      await song.tap(find.text('3 bars').last);
      expect(song.project.guitarStrumPatterns.single.lengthTicks, 48);
    });

    testWidgets('opens without a track too, also at an odd length', (
      tester,
    ) async {
      useWindow(tester, const Size(390, 844));
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final writer = container.read(songwriterProvider.notifier);
      final id = writer.addGuitarStrumPattern(lengthTicks: 16 + 4 + 1);
      await pumpStudio(
        tester,
        container,
        child: Builder(
          builder: (context) => TextButton(
            onPressed: () =>
                showGuitarStrumPatternSheet(context: context, patternId: id),
            child: const Text('Open'),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('21 steps'), findsOneWidget);
    });
  });

  testWidgets('a stroke that sounds is drawn bigger', (tester) async {
    await pumpStudio(
      tester,
      ProviderContainer(),
      child: StrokeStrip(
        strokes: _pattern('p').events,
        lengthTicks: 16,
        beatTicks: 4,
        onGuitar: true,
        current: 6,
      ),
    );
    double size(IconData icon) => tester.widget<Icon>(find.byIcon(icon)).size!;
    expect(
      size(Icons.arrow_upward_rounded),
      greaterThan(size(Icons.arrow_downward_rounded)),
    );
  });

  testWidgets('a stroke on the beat stands on its line all along the bar', (
    tester,
  ) async {
    await pumpStudio(
      tester,
      ProviderContainer(),
      child: StrokeStrip(
        strokes: [
          for (final tick in const [0, 4, 8, 12])
            GuitarStrumEvent(tick: tick, direction: GuitarStrumDirection.down),
        ],
        lengthTicks: 16,
        beatTicks: 4,
        onGuitar: true,
      ),
    );
    final strip = find.byType(StrokeStrip);
    final icons = find.descendant(of: strip, matching: find.byType(Icon));
    final lines = paints;
    for (var beat = 0; beat < 4; beat++) {
      final left =
          tester.getTopLeft(icons.at(beat)).dx - tester.getTopLeft(strip).dx;
      lines.something((method, arguments) {
        if (method != #drawLine) return false;
        expect((arguments.first as Offset).dx, closeTo(left, .01));
        return true;
      });
    }
    expect(
      find.descendant(of: strip, matching: find.byType(CustomPaint)),
      lines,
    );
  });

  for (final (size, scale) in const [
    (Size(390, 844), 1.0),
    (Size(844, 390), 1.0),
    (Size(1024, 768), 1.0),
    (Size(320, 568), 1.0),
    (Size(320, 568), 1.5),
    (Size(390, 844), 1.5),
  ]) {
    testWidgets('fits ${size.width.round()} at $scale', (tester) async {
      final song = _Song(tester);
      await song.open(
        size: size,
        scale: scale,
        verse: [_chords('v', 'guitar'), _rhythm('v', 'long')],
        chorus: [_chords('c', 'guitar'), _rhythm('c', 'long')],
        patterns: [
          _pattern('long', name: 'A rhythm with quite a long name', bars: 4),
        ],
      );
      expect(tester.takeException(), isNull);
      for (final key in const [
        'rhythmChoice_long',
        'rhythmListen_long',
        'rhythmEdit_long',
        'trackScope_section',
        'trackScope_song',
        'rhythmNew',
      ]) {
        final target = tester.getSize(find.byKey(Key(key)));
        expect(target.height, greaterThanOrEqualTo(44), reason: key);
        expect(target.width, greaterThanOrEqualTo(44), reason: key);
      }
      await song.tapKey('rhythmEdit_long');
      expect(tester.takeException(), isNull);
      for (final key in const [
        'rhythmEditCopy',
        'rhythmEditorListen',
        'rhythmClear',
        'guitarStrumStep_0',
      ]) {
        final target = tester.getSize(find.byKey(Key(key)));
        expect(target.height, greaterThanOrEqualTo(44), reason: key);
        expect(target.width, greaterThanOrEqualTo(44), reason: key);
      }
      await tester.ensureVisible(find.byKey(const Key('guitarStrumStep_63')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }
}
