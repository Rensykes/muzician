import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:muzician/features/piano_roll/piano_roll_save_stack_loader.dart';
import 'package:muzician/models/fretboard.dart';
import 'package:muzician/models/harmony_lane_instrument.dart';
import 'package:muzician/models/piano_roll.dart';
import 'package:muzician/models/project_config.dart';
import 'package:muzician/models/save_system.dart';
import 'package:muzician/models/songwriter.dart';
import 'package:muzician/store/piano_roll_store.dart';
import 'package:muzician/store/save_system_store.dart';
import 'package:muzician/ui/library_sheet.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/studio_host.dart';

const _openC = [(4, 3, 'C'), (3, 2, 'E'), (2, 0, 'G'), (1, 1, 'C')];

FretboardSnapshot _shape(List<(int, int, String)> cells) => FretboardSnapshot(
  tuning: TuningName.standard,
  numFrets: 12,
  capo: 0,
  selectedCells: [
    for (final (string, fret, note) in cells)
      FretCoordinate(stringIndex: string, fret: fret, noteName: note),
  ],
  selectedNotes: {for (final (_, _, note) in cells) note}.toList(),
  viewMode: FretboardViewMode.exact,
);

/// Two projects: the open one holds chords, a Writer chord, a phrase and an
/// empty shape; the other one holds a single chord.
class _Fixture {
  _Fixture() {
    SharedPreferences.setMockInitialValues({});
    final other = saves.createProject('Older song', const ProjectConfig())!;
    saves.saveSnapshot('Old chord', other, _shape(_openC));
    final riva = saves.createProject('Riva', const ProjectConfig())!;
    saves.selectProject(riva);
    saves.saveSnapshot('Open C', riva, _shape(_openC));
    saves.saveSnapshot('Nothing', riva, _shape(const []));
    saves.saveSnapshot(
      'For Writer',
      riva,
      HarmonyChordSnapshot(
        harmonyInstrument: HarmonyLaneInstrument.fretboard,
        writerBlock: const WriterBlockSnapshot(
          laneKind: SongLaneKind.harmony,
          chordSymbol: 'C',
          chordQuality: '',
          chordRootPc: 0,
          chordNotes: ['C', 'E', 'G'],
        ),
        instrumentState: _shape(_openC),
      ),
    );
    saves.saveSnapshot(
      'A phrase',
      riva,
      PianoRollSnapshot(
        tempo: state.config.tempo,
        key: state.config.key,
        numerator: state.config.timeSignature.beatsPerMeasure,
        denominator: state.config.timeSignature.beatUnit,
        totalMeasures: state.config.totalMeasures,
        pitchRangeStart: 48,
        pitchRangeEnd: 72,
        snapTicks: state.snapTicks,
        notes: const [],
        highlightedNotes: const [],
      ),
    );
    roll.setPitchRange(48, 72);
  }

  final container = ProviderContainer();
  var added = 0;

  SaveSystemNotifier get saves => container.read(saveSystemProvider.notifier);
  PianoRollNotifier get roll => container.read(pianoRollProvider.notifier);
  PianoRollState get state => container.read(pianoRollProvider);

  /// Notes of the roll as (MIDI, tick).
  Set<(int, int)> get notes => {
    for (final note in state.notes) (note.midiNote, note.startTick),
  };

  Future<void> open(WidgetTester tester, {double scale = 1}) async {
    await pumpStudio(
      tester,
      container,
      scale: scale,
      child: Builder(
        builder: (context) => TextButton(
          onPressed: () => showLibrarySheet(
            context: context,
            child: PianoRollSaveStackLoader(onStackAdded: () => added++),
          ),
          child: const Text('Open'),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
  }
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

final _add = find.byKey(const Key('rollStackAdd'));

void main() {
  setUpAll(loadAppFont);

  testWidgets('offers the chords of every project, the open one first', (
    tester,
  ) async {
    useWindow(tester, const Size(390, 844));
    final fixture = _Fixture();
    addTearDown(fixture.container.dispose);
    await fixture.open(tester);

    expect(find.textContaining('Add from Library'), findsOneWidget);
    expect(find.text('Open C'), findsOneWidget);
    expect(find.text('For Writer'), findsOneWidget);
    expect(find.text('Nothing'), findsNothing);
    expect(find.text('A phrase'), findsNothing);
    expect(
      tester.getTopLeft(find.text('Open C')).dy,
      lessThan(tester.getTopLeft(find.text('Old chord')).dy),
    );
    // Browsing here offers no edits.
    expect(find.byKey(const Key('libraryOrganise')), findsNothing);
    expect(find.byKey(const Key('libraryOrganiseSave')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('adds the notes as saved at the selected column and closes', (
    tester,
  ) async {
    useWindow(tester, const Size(390, 844));
    final fixture = _Fixture();
    addTearDown(fixture.container.dispose);
    fixture.roll.selectColumn(16);
    await fixture.open(tester);

    await _tap(tester, find.text('Open C'));
    expect(find.text('Add stack at 2.1.0'), findsOneWidget);
    await _tap(tester, _add);
    expect(fixture.notes, {(48, 16), (52, 16), (55, 16), (60, 16)});
    expect(fixture.state.selectedColumnTick, 16);
    expect(fixture.added, 1);
    expect(find.textContaining('Add from Library'), findsNothing);
    expect(_add, findsNothing);
  });

  testWidgets('a chord kept for Writer keeps its exact positions', (
    tester,
  ) async {
    useWindow(tester, const Size(390, 844));
    final fixture = _Fixture();
    addTearDown(fixture.container.dispose);
    fixture.roll.selectColumn(0);
    await fixture.open(tester);

    await _tap(tester, find.text('For Writer'));
    await _tap(tester, _add);
    expect(fixture.notes, {(48, 0), (52, 0), (55, 0), (60, 0)});
  });

  testWidgets('says which notes the visible range leaves out', (tester) async {
    useWindow(tester, const Size(390, 844));
    final fixture = _Fixture();
    addTearDown(fixture.container.dispose);
    fixture.roll
      ..setPitchRange(54, 78)
      ..selectColumn(0);
    await fixture.open(tester);

    await _tap(tester, find.text('Open C'));
    expect(
      find.text('2 notes outside the visible range will be left out.'),
      findsOneWidget,
    );
    await _tap(tester, find.text('Pitch Class'));
    expect(find.textContaining('left out'), findsNothing);
    await _tap(tester, _add);
    expect(fixture.notes.map((n) => n.$1 % 12).toSet(), {0, 4, 7});
    expect(fixture.notes, hasLength(3));
    expect(fixture.notes.every((n) => n.$1 >= 54 && n.$1 <= 78), isTrue);
  });

  testWidgets('starts in Pitch Class when no saved position is visible', (
    tester,
  ) async {
    useWindow(tester, const Size(390, 844));
    final fixture = _Fixture();
    addTearDown(fixture.container.dispose);
    fixture.roll.setPitchRange(72, 96);
    await fixture.open(tester);

    await _tap(tester, find.text('Open C'));
    expect(tester.widget<FilledButton>(_add).onPressed, isNotNull);
    await _tap(tester, find.text('Exact MIDI'));
    expect(
      find.text('No exact positions in the visible range. Try Pitch Class.'),
      findsOneWidget,
    );
    expect(tester.widget<FilledButton>(_add).onPressed, isNull);
  });

  testWidgets('asks before touching the notes already in the column', (
    tester,
  ) async {
    useWindow(tester, const Size(390, 844));
    for (final (answer, expected) in <(String, Set<(int, int)>)>[
      ('Cancel', {(62, 0)}),
      ('Keep both', {(62, 0), (48, 0), (52, 0), (55, 0), (60, 0)}),
      ('Overwrite', {(48, 0), (52, 0), (55, 0), (60, 0)}),
    ]) {
      final fixture = _Fixture();
      fixture.roll
        ..addNote(62, 0, 4)
        ..selectColumn(0);
      await fixture.open(tester);
      await _tap(tester, find.text('Open C'));
      await _tap(tester, _add);
      expect(find.text('Notes already present'), findsOneWidget);
      await _tap(tester, find.text(answer));
      expect(fixture.notes, expected, reason: answer);
      expect(_add, answer == 'Cancel' ? findsOneWidget : findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
      fixture.container.dispose();
    }
  });

  testWidgets('Back returns to the same search', (tester) async {
    useWindow(tester, const Size(390, 844));
    final fixture = _Fixture();
    addTearDown(fixture.container.dispose);
    await fixture.open(tester);

    await tester.enterText(find.byKey(const Key('librarySearch')), 'open');
    await tester.pumpAndSettle();
    await _tap(tester, find.text('Open C'));
    expect(_add, findsOneWidget);
    await _tap(tester, find.byKey(const Key('rollStackBack')));
    expect(_add, findsNothing);
    expect(find.text('Open C'), findsOneWidget);
    expect(find.text('Old chord'), findsNothing);
  });

  testWidgets('list and placement fit every window and text size', (
    tester,
  ) async {
    for (final size in const [
      Size(390, 844),
      Size(844, 390),
      Size(1024, 768),
      Size(320, 568),
    ]) {
      for (final scale in const [1.0, 1.5]) {
        final reason = '$size × $scale';
        useWindow(tester, size);
        final fixture = _Fixture();
        await fixture.open(tester, scale: scale);
        expect(tester.takeException(), isNull, reason: reason);
        await _tap(tester, find.text('Open C'));
        expect(tester.takeException(), isNull, reason: 'placement, $reason');
        await _tap(tester, _add);
        expect(fixture.notes, isNotEmpty, reason: reason);
        await tester.pumpWidget(const SizedBox.shrink());
        fixture.container.dispose();
      }
    }
  });
}
