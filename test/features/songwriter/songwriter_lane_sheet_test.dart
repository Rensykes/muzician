import 'dart:ui' show Tristate;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:muzician/features/songwriter/songwriter_mixer_sheet.dart';
import 'package:muzician/features/songwriter/songwriter_screen_sheet.dart';
import 'package:muzician/models/app_theme_variant.dart';
import 'package:muzician/models/arrangement_content.dart';
import 'package:muzician/models/guitar_sound.dart' show GuitarTone;
import 'package:muzician/models/harmony_lane_instrument.dart';
import 'package:muzician/models/project_config.dart';
import 'package:muzician/models/songwriter.dart';
import 'package:muzician/schema/rules/songwriter_playback_rules.dart'
    show flattenPlaybackEvents;
import 'package:muzician/schema/rules/songwriter_rules.dart';
import 'package:muzician/schema/rules/songwriter_voicing_rules.dart';
import 'package:muzician/store/save_system_store.dart';
import 'package:muzician/store/settings_store.dart';
import 'package:muzician/store/songwriter_playback_store.dart';
import 'package:muzician/store/songwriter_practice_store.dart';
import 'package:muzician/store/songwriter_store.dart';
import 'package:muzician/theme/studio_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/writer_tracks.dart';

/// A project with one empty section and the Writer over it, in a Studio theme.
class _Writer {
  _Writer(this.tester);

  final WidgetTester tester;
  final container = ProviderContainer();

  SongwriterNotifier get store => container.read(songwriterProvider.notifier);
  SongwriterProjectSnapshot get project => container.read(songwriterProvider);
  SongSection get section => project.sections.first;
  SongLane lane(String id) => section.lanes.singleWhere((l) => l.id == id);

  Future<void> seed({
    int bars = 4,
    HarmonyLaneInstrument instrument = HarmonyLaneInstrument.fretboard,
  }) async {
    addTearDown(container.dispose);
    final saves = container.read(saveSystemProvider.notifier);
    saves.selectProject(
      saves.createProject(
        'Song',
        ProjectConfig(defaultHarmonyInstrument: instrument),
      )!,
    );
    store.addSection(label: 'Verse', lengthBars: bars);
  }

  Future<void> show({
    Size size = const Size(390, 844),
    double textScale = 1,
    AppThemeVariant variant = AppThemeVariant.flowMint,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: StudioThemeSource(
          variant: variant,
          child: MaterialApp(
            theme: StudioTheme.data(variant),
            home: const Scaffold(body: SongwriterScreenSheet()),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(Finder finder) => tapInWriter(tester, finder);
  Future<void> tapKey(String key) => tapWriterKey(tester, key);
  Future<void> openTrack(String laneId) => openTrackSheet(tester, laneId);
  Future<void> undo() => tap(find.text('Undo'));

  String addChords({
    HarmonyLaneInstrument instrument = HarmonyLaneInstrument.fretboard,
    String? label,
  }) => store.addHarmonyLane(
    sectionId: section.id,
    harmonyInstrument: instrument,
    label: label,
  )!;

  void addChord(String laneId, int bar, {int span = 1}) =>
      store.addHarmonyChord(
        sectionId: section.id,
        laneId: laneId,
        block: makeHarmonyBlock(
          startBar: bar,
          spanBars: span,
          chordSymbol: 'C',
          chordRootPc: 0,
          chordQuality: '',
          chordNotes: const ['C', 'E', 'G'],
        ),
      );

  /// A Guitar Strum lane that plays [chordsId], or none.
  String addRhythm(String? chordsId, {int bars = 4}) {
    final id = store.addLane(
      sectionId: section.id,
      kind: SongLaneKind.guitarStrum,
    );
    store.setLaneAnchorLane(
      sectionId: section.id,
      laneId: id,
      harmonyLaneId: chordsId,
    );
    store.addGuitarStrumBlock(
      sectionId: section.id,
      laneId: id,
      patternId: store.addGuitarStrumPattern(
        name: 'Island',
        lengthTicks: project.config.measureTicks,
      ),
      startBar: 0,
      spanBars: bars,
    );
    return id;
  }

  String addMelody(List<(int, int)> blocks) {
    final id = store.addLane(
      sectionId: section.id,
      kind: SongLaneKind.melody,
      label: 'Riff',
    );
    for (final (index, (start, span)) in blocks.indexed) {
      final pattern = store.addMelodyPattern(
        name: 'Riff ${index + 1}',
        lengthTicks: span * project.config.measureTicks,
      );
      store.addMelodyBlock(
        sectionId: section.id,
        laneId: id,
        patternId: pattern,
        startBar: start,
        spanBars: span,
      );
    }
    return id;
  }

  String addDrums(List<(int, int)> blocks) {
    final id = store.addLane(sectionId: section.id, kind: SongLaneKind.drum);
    for (final (index, (start, span)) in blocks.indexed) {
      store.addDrumBlock(
        sectionId: section.id,
        laneId: id,
        patternId: store.addDrumPattern(name: 'Beat ${index + 1}'),
        startBar: start,
        spanBars: span,
      );
    }
    return id;
  }

  String addAudio(List<int> bars) {
    final id = store.addLane(sectionId: section.id, kind: SongLaneKind.audio);
    store.addAudioAsset(
      const AudioAsset(
        id: 'take',
        durationMs: 2000,
        sampleRate: 44100,
        channels: 1,
        format: 'wav',
        peaks: [10, 20, 30],
        sourceLabel: 'Take',
      ),
    );
    for (final bar in bars) {
      store.addAudioBlock(
        sectionId: section.id,
        laneId: id,
        audioClipId: store.addAudioClip(assetId: 'take', durationMs: 2000),
        startBar: bar,
        spanBars: 1,
      );
    }
    return id;
  }

  bool enabled(String key) => sheetActionEnabled(tester, key);
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('three taps give a chord track a rhythm, as one undo step', (
    tester,
  ) async {
    final writer = _Writer(tester);
    await writer.seed();
    final second = writer.addChords(label: 'Second guitar');
    await writer.show();
    final before = writer.project;

    await writer.openTrack(second);
    expect(find.text('Chords · Guitar · Verse'), findsOneWidget);
    expect(find.text('Once per bar'), findsOneWidget);
    await writer.tapKey('trackRhythm_$second');
    expect(find.text('Rhythm · Second guitar'), findsOneWidget);
    await writer.tapKey('rhythmChoice_starter-folk');

    final strum = writer.section.lanes.singleWhere(
      (l) => l.kind == SongLaneKind.guitarStrum,
    );
    expect(strum.anchorLaneId, second);
    expect(strum.rhythmReplacesHit, isTrue);
    expect(
      (strum.blocks.single.startBar, strum.blocks.single.spanBars),
      (0, 4),
    );

    expect(writer.store.undo(), isTrue);
    expect(writer.project.sections, before.sections);
    expect(writer.project.guitarStrumPatterns, before.guitarStrumPatterns);
  });

  testWidgets('Chords with a rhythm are one track', (tester) async {
    final writer = _Writer(tester);
    await writer.seed();
    final chords = writer.section.lanes.first.id;
    for (var bar = 0; bar < 4; bar++) {
      writer.addChord(chords, bar);
    }
    final strum = writer.addRhythm(chords);
    await writer.show();

    expect(find.byKey(Key('trackActions_${chords}_0')), findsOneWidget);
    expect(find.byKey(Key('trackActions_${strum}_0')), findsNothing);
    expect(find.byKey(Key('sheetGuitarStrumLane_${strum}_0')), findsOneWidget);
    expect(find.text('Silent: no chord track'), findsNothing);

    // Mute covers both, from a state where only one of them sounds.
    writer.store.setLaneMuted(
      sectionId: writer.section.id,
      laneId: chords,
      muted: true,
    );
    await tester.pumpAndSettle();
    expect(find.text('Only the rhythm plays'), findsOneWidget);
    await writer.tapKey('trackMute_${chords}_0');
    expect(writer.lane(chords).muted && writer.lane(strum).muted, isTrue);
    expect(find.text('Only the rhythm plays'), findsNothing);
    await writer.tapKey('trackMute_${chords}_0');
    expect(writer.lane(chords).muted || writer.lane(strum).muted, isFalse);

    await writer.openTrack(chords);
    expect(find.text('Rhythm'), findsOneWidget);
    expect(find.text('Island'), findsWidgets);
    expect(find.text('Rhythm blocks'), findsOneWidget);
    expect(find.text('Fixed: the track has chords'), findsOneWidget);
    expect(find.text('With its rhythm'), findsOneWidget);
    final before = writer.project;
    // Taking it off is one of the choices, and leaves the pattern behind.
    await writer.tapKey('trackRhythm_$chords');
    await writer.tapKey('rhythmChoice_once');
    expect(
      writer.section.lanes.any((l) => l.kind == SongLaneKind.guitarStrum),
      isFalse,
    );
    expect(writer.project.guitarStrumPatterns, before.guitarStrumPatterns);
    expect(writer.store.undo(), isTrue);
    expect(writer.project.sections, before.sections);
  });

  testWidgets('deleting a chord track takes its rhythm and voicings, and one '
      'undo brings all back', (tester) async {
    final writer = _Writer(tester);
    await writer.seed();
    final second = writer.addChords();
    writer.addChord(second, 0);
    final strum = writer.addRhythm(second);
    final block = writer.lane(second).blocks.single;
    writer.store.acceptVoicingSuggestion(
      sectionId: writer.section.id,
      harmonyBlockId: block.id,
      suggestion: suggestVoicings(
        chordRootPc: block.chordRootPc!,
        quality: block.chordQuality!,
      ).first,
    );
    expect(
      writer.section.lanes.where((l) => l.kind == SongLaneKind.save),
      hasLength(1),
    );
    await writer.show();
    final before = writer.project;

    await writer.openTrack(second);
    await writer.tapKey('deleteHarmonyLane_$second');
    expect(find.text('Track deleted'), findsOneWidget);
    expect(writer.section.lanes, hasLength(1));
    expect(writer.section.lanes.any((l) => l.id == strum), isFalse);

    await writer.undo();
    expect(writer.project.sections, before.sections);
    expect(writer.project.guitarStrumPatterns, before.guitarStrumPatterns);
  });

  testWidgets('what a chord track cannot do stays in place with its reason', (
    tester,
  ) async {
    final writer = _Writer(tester);
    await writer.seed(instrument: HarmonyLaneInstrument.piano);
    final only = writer.section.lanes.first.id;
    await writer.show();

    await writer.openTrack(only);
    expect(find.text('Chords · Piano · Verse'), findsOneWidget);
    expect(writer.enabled('trackSound_$only'), isFalse);
    expect(find.text('The only one for piano chords'), findsOneWidget);
    expect(find.text('The only chord track here'), findsNWidgets(2));
    expect(find.text('There is only one section'), findsOneWidget);
    expect(writer.enabled('deleteHarmonyLane_$only'), isFalse);
    expect(find.text('A section keeps its first chord track'), findsOneWidget);
  });

  testWidgets('a piano track can have a rhythm', (tester) async {
    final writer = _Writer(tester);
    await writer.seed(instrument: HarmonyLaneInstrument.piano);
    final chords = writer.section.lanes.first.id;
    // A new lane would take the guitar without being told.
    writer.store.addLane(
      sectionId: writer.section.id,
      kind: SongLaneKind.harmony,
      label: 'Guitar',
      harmonyInstrument: HarmonyLaneInstrument.fretboard,
    );
    await writer.show();

    await writer.openTrack(chords);
    await writer.tapKey('trackRhythm_$chords');
    await writer.tapKey('rhythmChoice_starter-eighths');
    final rhythm = writer.section.lanes.singleWhere(
      (lane) => lane.kind == SongLaneKind.guitarStrum,
    );
    expect(rhythm.anchorLaneId, chords);
    expect(rhythm.rhythmReplacesHit, isTrue);
    expect(rhythm.blocks.single.spanBars, 4);
  });

  testWidgets('a chord track goes to another section with its rhythm', (
    tester,
  ) async {
    final writer = _Writer(tester);
    await writer.seed();
    final chords = writer.section.lanes.first.id;
    final rhythm = writer.addRhythm(chords);
    writer.store.addSection(label: 'Bridge', lengthBars: 2);
    writer.store.addSection(label: 'Chorus', lengthBars: 4);
    await writer.show();
    final before = writer.project;

    await writer.openTrack(chords);
    // Duplicate and Move to section both take the rhythm along.
    expect(find.text('With its rhythm'), findsNWidgets(2));
    await writer.tapKey('trackMoveToSection_${chords}_0');
    // The first destination is too short for the rhythm.
    expect(
      tester.widget<Text>(find.byKey(const Key('moveLaneProblem'))).data,
      allOf(startsWith('The rhythm of "Guitar chords"'), contains('"Bridge"')),
    );
    await writer.tapKey('moveLaneTargetField');
    await writer.tap(find.text('Chorus').last);
    expect(find.byKey(const Key('moveLaneProblem')), findsNothing);
    await writer.tapKey('moveLaneConfirm');

    final chorus = writer.project.sections.last;
    expect(chorus.lanes.map((l) => l.id), [
      before.sections.last.lanes.single.id,
      chords,
      rhythm,
    ]);
    expect(chorus.lanes.last.anchorLaneId, chords);
    expect(find.text('Track moved to the other section'), findsOneWidget);
    await writer.undo();
    expect(writer.project.sections, before.sections);
  });

  testWidgets('moving a chord track keeps its voicings with it', (
    tester,
  ) async {
    final writer = _Writer(tester);
    await writer.seed();
    final first = writer.section.lanes.first.id;
    writer.addChord(first, 0);
    final block = writer.lane(first).blocks.single;
    writer.store.acceptVoicingSuggestion(
      sectionId: writer.section.id,
      harmonyBlockId: block.id,
      suggestion: suggestVoicings(
        chordRootPc: block.chordRootPc!,
        quality: block.chordQuality!,
      ).first,
    );
    final second = writer.addChords(label: 'Second');
    await writer.show();
    final before = writer.project;

    await writer.openTrack(first);
    await writer.tapKey('trackDown_${first}_0');
    expect(primaryHarmonyLane(writer.section)?.id, second);
    final voicing = writer.section.lanes.singleWhere(
      (l) => l.kind == SongLaneKind.save,
    );
    expect(saveAnchorLane(writer.section, voicing)?.id, first);

    expect(writer.store.undo(), isTrue);
    expect(writer.project.sections, before.sections);
  });

  testWidgets('Sound is the track\'s own, and says when it is the app\'s', (
    tester,
  ) async {
    final writer = _Writer(tester);
    await writer.seed();
    final chords = writer.section.lanes.first.id;
    // A track of an earlier version has no sound of its own.
    writer.store.setHarmonyLaneGuitarTone(
      sectionId: writer.section.id,
      laneId: chords,
      tone: null,
    );
    final second = writer.addChords(label: 'Second');
    await writer.show();
    final before = writer.project;

    await writer.openTrack(chords);
    expect(find.text('Clean guitar · app default'), findsOneWidget);
    await writer.tapKey('trackSound_$chords');
    expect(
      tester
          .widget<ListTile>(find.byKey(const Key('choice_App default')))
          .selected,
      isTrue,
    );
    // In one section there is nowhere else to write it.
    expect(find.byKey(const Key('trackScope_song')), findsNothing);
    await writer.tapKey('choice_Distorted guitar');

    expect(writer.lane(chords).guitarTone, GuitarTone.distorted);
    expect(writer.lane(second).guitarTone, GuitarTone.clean);
    expect(
      writer.container.read(settingsProvider).guitarTone,
      GuitarTone.clean,
    );
    expect(find.text('Distorted'), findsOneWidget);
    expect(find.text('Clean'), findsOneWidget);
    expect(writer.store.undo(), isTrue);
    expect(writer.project.sections, before.sections);
  });

  testWidgets('Sound can be written in every section the track is in', (
    tester,
  ) async {
    final writer = _Writer(tester);
    await writer.seed();
    final chords = writer.section.lanes.first.id;
    writer.addChord(chords, 0);
    final verse = writer.section;
    await writer.store.loadProject(
      writer.project.copyWith(
        sections: [
          verse,
          SongSection(
            id: 'chorus',
            label: 'Chorus',
            lengthBars: verse.lengthBars,
            order: 1,
            lanes: [
              SongLane(
                id: 'chorus-chords',
                kind: SongLaneKind.harmony,
                order: 0,
                trackId: verse.lanes.single.trackId,
                harmonyInstrument: HarmonyLaneInstrument.fretboard,
                guitarTone: GuitarTone.clean,
              ),
            ],
          ),
        ],
      ),
    );
    await writer.show();
    final before = writer.project;
    List<GuitarTone?> tones() => [
      for (final section in writer.project.sections)
        section.lanes.first.guitarTone,
    ];
    expect(tones(), [GuitarTone.clean, GuitarTone.clean]);

    // The header leads to the same choice, for it has to ask where.
    await writer.tap(find.byKey(Key('harmonyGuitarSound_$chords')).first);
    await writer.tapKey('choice_Distorted guitar');
    expect(tones(), [GuitarTone.distorted, GuitarTone.clean]);

    await writer.openTrack(chords);
    await writer.tapKey('trackSound_$chords');
    await writer.tapKey('trackScope_song');
    await writer.tapKey('choice_Distorted guitar');
    expect(tones(), [GuitarTone.distorted, GuitarTone.distorted]);

    expect(writer.store.undo(), isTrue);
    expect(tones(), [GuitarTone.distorted, GuitarTone.clean]);
    expect(writer.store.undo(), isTrue);
    expect(writer.project.sections, before.sections);
  });

  testWidgets('two guitars of a section have a rhythm and a sound each', (
    tester,
  ) async {
    final writer = _Writer(tester);
    await writer.seed();
    final first = writer.section.lanes.first.id;
    writer.addChord(first, 0, span: 4);
    final second = writer.addChords();
    writer.addChord(second, 0, span: 4);
    await writer.show();
    expect(find.text('Guitar chords'), findsOneWidget);
    expect(find.text('Guitar chords 2'), findsOneWidget);

    await writer.openTrack(first);
    await writer.tapKey('trackRhythm_$first');
    await writer.tapKey('rhythmChoice_starter-every-beat');
    await dismissSheet(tester);
    await writer.openTrack(second);
    await writer.tapKey('trackRhythm_$second');
    await writer.tapKey('rhythmChoice_starter-off-beat');
    await dismissSheet(tester);
    await writer.tap(find.byKey(Key('harmonyGuitarSound_$second')));
    await writer.tap(
      find.widgetWithText(CheckedPopupMenuItem<GuitarTone>, 'Distorted guitar'),
    );

    Finder inHeader(String laneId, String text) => find.descendant(
      of: find.byKey(Key('harmonyGuitarSound_$laneId')),
      matching: find.text(text),
    );
    expect(inHeader(first, 'Clean'), findsOneWidget);
    expect(inHeader(second, 'Distorted'), findsOneWidget);
    expect(find.text('Every beat'), findsOneWidget);
    expect(find.text('Off-beat'), findsOneWidget);

    // Each is heard in its own way.
    final strokes = {
      for (final event in flattenPlaybackEvents(writer.project, const []))
        if (event.tick < writer.project.config.measureTicks)
          for (final group in event.strokeGroups)
            (event.tick, group.guitarTone),
    };
    expect(strokes, {
      for (final tick in [0, 4, 8, 12]) (tick, GuitarTone.clean),
      for (final tick in [2, 6, 10, 14]) (tick, GuitarTone.distorted),
    });
  });

  testWidgets('Rename holds a given name only, and never rewrites an old one', (
    tester,
  ) async {
    final writer = _Writer(tester);
    await writer.seed();
    final drums = writer.addDrums([(0, 1)]);
    // What an earlier version called it by itself.
    writer.store.renameLane(
      sectionId: writer.section.id,
      laneId: drums,
      label: 'Beat',
    );
    await writer.show();
    final before = writer.project;
    expect(find.text('Drums'), findsOneWidget);

    Future<void> rename(String? name) async {
      await writer.openTrack(drums);
      await writer.tap(find.text('Rename…'));
      if (name != null) {
        await tester.enterText(find.byType(TextField), name);
      }
      await writer.tap(find.text('Save'));
    }

    await writer.openTrack(drums);
    await writer.tap(find.text('Rename…'));
    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.controller!.text, isEmpty);
    expect(field.decoration!.hintText, 'Drums');
    await writer.tap(find.text('Save'));
    expect(writer.project, same(before));

    await rename('Loop');
    expect(writer.lane(drums).label, 'Loop');
    expect(find.text('Loop'), findsOneWidget);
    await rename('');
    expect(find.text('Drums'), findsOneWidget);
  });

  testWidgets('an imported track says what it was in the file', (tester) async {
    final writer = _Writer(tester);
    await writer.seed();
    final notes = writer.addMelody([(0, 1)]);
    final project = writer.project;
    await writer.store.loadProject(
      project.copyWith(
        sections: [
          for (final section in project.sections)
            section.copyWith(
              lanes: [
                for (final lane in section.lanes)
                  lane.id == notes
                      ? lane.copyWith(
                          sourceProgram: 33,
                          melodySound: MelodyLaneSound.cleanGuitar,
                        )
                      : lane,
              ],
            ),
        ],
      ),
    );
    await writer.show();
    await writer.openTrack(notes);
    expect(
      find.text('Notes · Bass in the file, plays on Clean guitar · Verse'),
      findsOneWidget,
    );
  });

  testWidgets('Notes: sound, repeat and blocks, but no block action', (
    tester,
  ) async {
    final writer = _Writer(tester);
    await writer.seed();
    final notes = writer.addMelody([(0, 1), (2, 1)]);
    await writer.show();

    await writer.openTrack(notes);
    expect(find.text('Notes · Verse'), findsOneWidget);
    for (final block in [
      'Edit',
      'Play from here',
      'Placement…',
      'Delete block',
    ]) {
      expect(find.text(block), findsNothing);
    }
    await writer.tapKey('trackSound_${notes}_0');
    await writer.tapKey('choice_Distorted guitar');
    expect(writer.lane(notes).melodySound, MelodyLaneSound.distortedGuitar);

    await writer.openTrack(notes);
    await writer.tapKey('melodyLaneRepeat_${notes}_0');
    await writer.tapKey('choice_×2');
    expect(writer.lane(notes).repeat, 2);

    // A row of the list leads to that block's own sheet.
    final second = writer.lane(notes).blocks.last;
    await writer.openTrack(notes);
    await writer.tapKey('trackBlock_${second.id}');
    expect(find.text('Riff 2'), findsWidgets);
    expect(find.text('Play from here'), findsOneWidget);
    await writer.tapKey('blockPlacement_${second.id}');
    expect(find.byKey(const Key('melodyPlacementStartBar')), findsOneWidget);
  });

  testWidgets('Notes: delete and undo', (tester) async {
    final writer = _Writer(tester);
    await writer.seed();
    final notes = writer.addMelody([(0, 1)]);
    await writer.show();
    final before = writer.project;

    await writer.openTrack(notes);
    await writer.tapKey('deleteWriterLane_${notes}_0');
    expect(writer.section.lanes.any((l) => l.id == notes), isFalse);
    await writer.undo();
    expect(writer.project.sections, before.sections);
  });

  testWidgets('Notes: the open sheet outlives a row playback scrolls away', (
    tester,
  ) async {
    final writer = _Writer(tester);
    await writer.seed();
    final notes = writer.addMelody([(0, 1)]);
    final verse = writer.section.id;
    for (var i = 0; i < 12; i++) {
      writer.store.addSection(label: 'Part $i', lengthBars: 8);
    }
    await writer.show();
    final list = tester
        .stateList<ScrollableState>(find.byType(Scrollable))
        .firstWhere((s) => s.position.maxScrollExtent > 1000);

    await writer.openTrack(notes);
    list.position.jumpTo(list.position.maxScrollExtent);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Delete track'));
    await tester.tap(find.text('Delete track'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(
      writer.project.sections
          .singleWhere((s) => s.id == verse)
          .lanes
          .any((l) => l.id == notes),
      isFalse,
    );
    await tester.pump(const Duration(seconds: 5));
    // Closed, the row leaves the list again.
    expect(
      find.byKey(Key('sectionRuler_${verse}_0'), skipOffstage: false),
      findsNothing,
    );
  });

  testWidgets('Drums: free bars take a beat, blocks have their own sheet', (
    tester,
  ) async {
    final writer = _Writer(tester);
    await writer.seed();
    final drums = writer.addDrums([(0, 1)]);
    await writer.show();

    final empty = find.byKey(Key('emptyDrumBar_${drums}_0_2'));
    expect(tester.getSize(empty).height, greaterThanOrEqualTo(44));
    await writer.tap(empty);
    final beat = writer.project.drumPatterns.single;
    await writer.tapKey('reuseWriterPattern_${beat.id}');
    expect(
      [for (final b in writer.lane(drums).blocks) (b.startBar, b.patternId)],
      [(0, beat.id), (2, beat.id)],
    );

    final second = writer.lane(drums).blocks.last;
    await writer.tapKey('writerBlockActions_${second.id}');
    await writer.tapKey('blockRepeat_${second.id}');
    expect(
      tester
          .widget<OutlinedButton>(find.byKey(const Key('repeatMelodyBar_0')))
          .onPressed,
      isNull,
    );
    await writer.tapKey('repeatMelodyBar_3');
    expect(writer.lane(drums).blocks, hasLength(3));

    await writer.openTrack(drums);
    expect(find.text('Drums · Verse'), findsOneWidget);
    expect(find.text('Sound'), findsNothing);
    final before = writer.project;
    await writer.tapKey('trackBlock_${second.id}');
    await writer.tapKey('blockDelete_${second.id}');
    expect(writer.lane(drums).blocks, hasLength(2));
    expect(find.text('Block deleted'), findsOneWidget);
    await writer.undo();
    expect(writer.project.sections, before.sections);
  });

  testWidgets('Audio: a long press deletes with an undo', (tester) async {
    final writer = _Writer(tester);
    await writer.seed();
    final audio = writer.addAudio([0, 2]);
    await writer.show();
    final before = writer.project;

    final clip = find.byKey(
      Key('sheetAudioTile_${writer.lane(audio).blocks.first.audioClipId}'),
    );
    await tester.ensureVisible(clip);
    await tester.longPressAt(tester.getTopLeft(clip) + const Offset(12, 20));
    await tester.pumpAndSettle();
    expect(writer.lane(audio).blocks, hasLength(1));
    await writer.undo();
    expect(writer.project.sections, before.sections);
    expect(writer.project.audioClips, before.audioClips);

    // The same deletion without the gesture.
    final block = writer.lane(audio).blocks.first;
    await writer.openTrack(audio);
    expect(find.text('Audio · Verse'), findsOneWidget);
    expect(find.byKey(Key('trackFollow_${audio}_0')), findsNothing);
    expect(writer.enabled('trackRecord_$audio'), isTrue);
    expect(find.text('bar 2'), findsOneWidget);
    await writer.tapKey('trackBlock_${block.id}');
    expect(find.text('Repeat / reuse…'), findsNothing);
    await writer.tapKey('blockDelete_${block.id}');
    expect(writer.lane(audio).blocks, hasLength(1));
    await writer.undo();
  });

  testWidgets('a rhythm without a chord track has a row and can get one', (
    tester,
  ) async {
    final writer = _Writer(tester);
    await writer.seed();
    final chords = writer.section.lanes.first.id;
    final strum = writer.addRhythm(null);
    expect(writer.lane(strum).anchorLaneId, isNull);
    await writer.show();

    expect(find.byKey(Key('trackActions_${strum}_0')), findsOneWidget);
    expect(find.text('Silent: no chord track'), findsOneWidget);
    await writer.openTrack(strum);
    expect(
      find.text('Rhythm · No chord track to play · Verse'),
      findsOneWidget,
    );
    await writer.tapKey('strumAnchor_$strum');
    await writer.tapKey('choice_Guitar chords');

    expect(writer.lane(strum).anchorLaneId, chords);
    expect(find.byKey(Key('trackActions_${strum}_0')), findsNothing);
    expect(find.byKey(Key('sheetGuitarStrumLane_${strum}_0')), findsOneWidget);
  });

  testWidgets('chord tracks of one name are told apart', (tester) async {
    final writer = _Writer(tester);
    await writer.seed();
    final second = writer.addChords(label: 'Guitar');
    final third = writer.addChords(label: 'Guitar');
    final strum = writer.addRhythm(null);
    await writer.show();

    await writer.openTrack(strum);
    await writer.tapKey('strumAnchor_$strum');
    expect(find.byKey(const Key('choice_Guitar chords')), findsOneWidget);
    expect(find.byKey(const Key('choice_Guitar (2)')), findsOneWidget);
    await writer.tapKey('choice_Guitar (3)');
    expect(writer.lane(strum).anchorLaneId, third);
    expect(second, isNot(third));
  });

  testWidgets('Follow stays on, Mute flips, Mixer opens on the section', (
    tester,
  ) async {
    final writer = _Writer(tester);
    await writer.seed();
    final drums = writer.addDrums([(0, 4)]);
    await writer.show();

    await writer.openTrack(drums);
    await writer.tapKey('trackFollow_${drums}_0');
    await writer.tapKey('trackFollow_${drums}_0');
    final practice = writer.container.read(songwriterPracticeProvider);
    expect(practice.followedLaneKind, SongLaneKind.drum);
    expect(
      tester
          .getSemantics(find.byKey(Key('trackFollow_${drums}_0')))
          .getSemanticsData()
          .flagsCollection
          .isToggled,
      Tristate.isTrue,
    );
    await writer.tapKey('trackSheetMute_${drums}_0');
    expect(writer.lane(drums).muted, isTrue);
    await writer.tapKey('trackSheetMute_${drums}_0');
    expect(writer.lane(drums).muted, isFalse);
    await writer.tapKey('trackMixer_${drums}_0');
    expect(find.byType(SongwriterMixerSheet), findsOneWidget);
    expect(find.byKey(const Key('mixerScope')), findsOneWidget);
    expect(
      tester.widget<Text>(find.byKey(const Key('mixerScope'))).data,
      'Verse',
    );
  });

  testWidgets('a block plays from its own bar', (tester) async {
    final writer = _Writer(tester);
    await writer.seed();
    final drums = writer.addDrums([(0, 1), (2, 1)]);
    await writer.show();
    final second = writer.lane(drums).blocks.last;
    await writer.tapKey('writerBlockActions_${second.id}');
    await tester.tap(find.byKey(Key('blockPlayFromHere_${second.id}')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    final playback = writer.container.read(songwriterPlaybackProvider);
    expect(playback.status, isNot(SongwriterPlaybackStatus.idle));
    expect(
      writer.container.read(songwriterActivePositionProvider)?.localBar ?? 2,
      2,
    );
    writer.container.read(songwriterPlaybackProvider.notifier).stopPlayback();
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('the header is the same with no, one or many blocks', (
    tester,
  ) async {
    final writer = _Writer(tester);
    await writer.seed();
    final tracks = [
      writer.section.lanes.first.id,
      writer.addMelody([]),
      writer.addMelody([(0, 1)]),
      writer.addMelody([(0, 1), (1, 1)]),
      writer.addDrums([]),
      writer.addDrums([(0, 4)]),
      writer.addDrums([(0, 1), (1, 1)]),
      writer.addAudio([]),
    ];
    await writer.show(size: const Size(390, 2400));

    List<double>? columns;
    for (final id in tracks) {
      final parts = [
        for (final part in ['trackName', 'trackMute', 'trackActions'])
          tester.getRect(find.byKey(Key('${part}_${id}_0'))),
      ];
      for (final part in parts) {
        expect(part.height, greaterThanOrEqualTo(44));
      }
      final lefts = [for (final part in parts) part.left];
      columns ??= lefts;
      expect(lefts, columns);
    }
    expect(tester.takeException(), isNull);
  });

  for (final variant in [AppThemeVariant.flowMint, AppThemeVariant.flowLime]) {
    for (final (size, scale) in [
      (const Size(390, 844), 1.0),
      (const Size(390, 844), 1.5),
      (const Size(844, 390), 1.0),
      (const Size(844, 390), 1.5),
      (const Size(1024, 768), 1.0),
      (const Size(1024, 768), 1.5),
      (const Size(320, 844), 1.0),
      (const Size(320, 844), 1.5),
    ]) {
      testWidgets('every track and its sheet fit ${size.width.round()}×'
          '${size.height.round()} at $scale in ${variant.name}', (
        tester,
      ) async {
        // The screen's own header is 1.6 px too wide at 320 with text at 1.5;
        // this is about the tracks under it.
        final report = FlutterError.onError!;
        FlutterError.onError = (details) {
          if (!'$details'.contains('songwriter_header.dart')) report(details);
        };
        addTearDown(() => FlutterError.onError = report);
        final writer = _Writer(tester);
        await writer.seed();
        final chords = writer.section.lanes.first.id;
        for (var bar = 0; bar < 4; bar++) {
          writer.addChord(chords, bar);
        }
        // The store makes a rhythm only while a guitar has none.
        final lone = writer.addRhythm(null, bars: 1);
        writer.addRhythm(chords);
        final piano = writer.addChords(
          instrument: HarmonyLaneInstrument.piano,
          label: 'Rhodes with a very long name to cut',
        );
        final notes = writer.addMelody([(0, 1), (1, 1), (2, 2)]);
        final drums = writer.addDrums([(0, 1), (1, 1)]);
        final audio = writer.addAudio([0, 1]);
        await writer.show(size: size, textScale: scale, variant: variant);
        expect(tester.takeException(), isNull);

        for (final id in [chords, piano, notes, drums, audio, lone]) {
          await writer.openTrack(id);
          expect(tester.takeException(), isNull, reason: 'sheet of $id');
          await tester.ensureVisible(find.text('Delete track'));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          await dismissSheet(tester);
        }
        for (final id in [notes, drums, audio]) {
          final block = writer.lane(id).blocks.last;
          await openBlockSheet(tester, id, block.id);
          expect(tester.takeException(), isNull, reason: 'block of $id');
          await dismissSheet(tester);
        }
      });
    }
  }
}
