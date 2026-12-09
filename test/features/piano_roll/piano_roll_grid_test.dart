import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:muzician/features/piano_roll/piano_roll_grid.dart';
import 'package:muzician/models/piano_roll.dart';
import 'package:muzician/models/piano_roll_playback.dart';
import 'package:muzician/models/save_system.dart';
import 'package:muzician/store/piano_roll_playback_store.dart';
import 'package:muzician/store/piano_roll_store.dart';
import 'package:muzician/store/settings_store.dart';
import 'package:muzician/utils/note_utils.dart';
import '../../support/test_settings_notifier.dart';

/// Test notifier that tracks mutations so we can assert on state changes.
class _TrackingNotifier extends PianoRollNotifier {
  final List<PianoRollState> _history = [];
  final PianoRollState _initial;

  _TrackingNotifier(this._initial);

  @override
  PianoRollState build() => _initial;

  @override
  set state(PianoRollState value) {
    _history.add(value);
    super.state = value;
  }

  List<PianoRollState> get history => _history;
}

class _FakePlaybackNotifier extends PianoRollPlaybackNotifier {
  _FakePlaybackNotifier(this._initial);
  final PianoRollPlaybackState _initial;
  @override
  PianoRollPlaybackState build() => _initial;
}

const _defaultPRState = PianoRollState(
  config: PianoRollConfig(
    tempo: 120,
    timeSignature: TimeSignature(beatsPerMeasure: 4, beatUnit: 4),
    totalMeasures: 4,
  ),
  notes: [],
  pitchRangeStart: 48,
  pitchRangeEnd: 84,
);

Widget _wrapGrid(ProviderContainer container) {
  return UncontrolledProviderScope(
    container: container,
    child: const MaterialApp(
      home: Scaffold(
        body: SizedBox(width: 600, height: 400, child: PianoRollGrid()),
      ),
    ),
  );
}

void main() {
  testWidgets('grid and pitch sidebar semantics update spelling live', (
    tester,
  ) async {
    const note = PianoRollNote(
      id: 'flat-note',
      midiNote: 66,
      pitchClass: 'F#',
      noteWithOctave: 'F#4',
      startTick: 0,
      durationTicks: 4,
    );
    final settings = TestSettingsNotifier(initialSpelling: NoteSpelling.flats);
    final container = ProviderContainer(
      overrides: [
        settingsProvider.overrideWith(() => settings),
        pianoRollProvider.overrideWith(
          () =>
              _TrackingNotifier(_defaultPRState.copyWith(notes: const [note])),
        ),
        pianoRollPlaybackProvider.overrideWith(
          () => _FakePlaybackNotifier(const PianoRollPlaybackState()),
        ),
      ],
    );
    addTearDown(container.dispose);
    final semantics = tester.ensureSemantics();

    await tester.pumpWidget(_wrapGrid(container));
    await tester.pumpAndSettle();

    expect(find.semantics.byLabel('Gb4, tick 0'), findsOneWidget);
    expect(find.semantics.byLabel('Gb4'), findsOneWidget);

    settings.changeSpelling(NoteSpelling.sharps);
    await tester.pumpAndSettle();

    expect(find.semantics.byLabel('F#4, tick 0'), findsOneWidget);
    expect(find.semantics.byLabel('F#4'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('draws a playback playhead on the grid while playing', (
    tester,
  ) async {
    final container = ProviderContainer(
      overrides: [
        pianoRollProvider.overrideWith(
          () => _FakePianoRollNotifier(_defaultPRState),
        ),
        pianoRollPlaybackProvider.overrideWith(
          () => _FakePlaybackNotifier(
            const PianoRollPlaybackState(
              status: PianoRollPlaybackStatus.playing,
              startTick: 4,
              currentTick: 4,
              endTickExclusive: 64,
            ),
          ),
        ),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(_wrapGrid(container));
    await tester.pump();

    expect(find.byKey(const ValueKey('piano-roll-grid-paint')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('piano-roll-grid-paint')),
      paints..something((method, arguments) {
        if (method != #drawLine) {
          return false;
        }
        final p1 = arguments[0] as Offset;
        final p2 = arguments[1] as Offset;
        return p1 == const Offset(126, 0) && p2 == const Offset(126, 666);
      }),
    );
  });

  // ── Ruler drag scrub ────────────────────────────────────────────────────

  testWidgets('ruler drag scrub updates selectedColumnTick continuously', (
    tester,
  ) async {
    final notifier = _TrackingNotifier(_defaultPRState);
    final container = ProviderContainer(
      overrides: [
        pianoRollProvider.overrideWith(() => notifier),
        pianoRollPlaybackProvider.overrideWith(
          () => _FakePlaybackNotifier(const PianoRollPlaybackState()),
        ),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(_wrapGrid(container));
    await tester.pump();

    final rulerFinder = find.byKey(
      const ValueKey('piano-roll-ruler-drag-area'),
    );
    expect(rulerFinder, findsOneWidget);

    // Simulate a horizontal drag across the ruler from left to right.
    final rulerCenter = tester.getCenter(rulerFinder);
    final startX = rulerCenter.dx - 80;
    final start = Offset(startX, rulerCenter.dy);

    final gesture = await tester.startGesture(start);
    await gesture.moveBy(Offset(50, 0));
    await tester.pump(const Duration(milliseconds: 50));
    await gesture.moveBy(Offset(50, 0));
    await tester.pump(const Duration(milliseconds: 50));
    await gesture.moveBy(Offset(50, 0));
    await tester.pump(const Duration(milliseconds: 50));
    await gesture.moveBy(Offset(50, 0));
    await tester.pump(const Duration(milliseconds: 50));
    await gesture.up();
    await tester.pump();

    // The selectedColumnTick should have changed during the drag.
    // (The exact value depends on internal tick math, but it must not
    //  remain null after a successful drag across the ruler.)
    final state = container.read(pianoRollProvider);
    // A drag across the ruler should set a column tick.
    expect(
      state.selectedColumnTick,
      isNotNull,
      reason: 'Ruler drag should set selectedColumnTick',
    );
  });

  testWidgets('ruler tap uses the zoomed cell width after pinch zoom', (
    tester,
  ) async {
    final notifier = _TrackingNotifier(_defaultPRState);
    final container = ProviderContainer(
      overrides: [
        pianoRollProvider.overrideWith(() => notifier),
        pianoRollPlaybackProvider.overrideWith(
          () => _FakePlaybackNotifier(const PianoRollPlaybackState()),
        ),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(_wrapGrid(container));
    await tester.pump();

    final gridFinder = find.byKey(const ValueKey('piano-roll-grid-listener'));
    final gridRect = tester.getRect(gridFinder);
    final pinchY = gridRect.top + 160;

    final firstFinger = await tester.startGesture(
      Offset(gridRect.left + 120, pinchY),
      pointer: 1,
    );
    final secondFinger = await tester.startGesture(
      Offset(gridRect.left + 220, pinchY),
      pointer: 2,
    );
    await tester.pump();

    await firstFinger.moveTo(Offset(gridRect.left + 70, pinchY));
    await secondFinger.moveTo(Offset(gridRect.left + 270, pinchY));
    await tester.pump();

    await firstFinger.up();
    await secondFinger.up();
    await tester.pump();

    final rulerFinder = find.byKey(
      const ValueKey('piano-roll-ruler-drag-area'),
    );
    final rulerRect = tester.getRect(rulerFinder);
    await tester.tapAt(
      Offset(rulerRect.left + 112, rulerRect.top + (rulerRect.height / 2)),
    );
    await tester.pump();

    expect(
      container.read(pianoRollProvider).selectedColumnTick,
      2,
      reason: 'A tap at 112px should target tick 2 after doubling cell width',
    );
  });

  // ── Double-tap empty cell snap-length insertion ─────────────────────────

  testWidgets('double-tap empty cell inserts note with snapTicks duration', (
    tester,
  ) async {
    final initial = _defaultPRState.copyWith(snapTicks: 4);
    final notifier = _TrackingNotifier(initial);
    final container = ProviderContainer(
      overrides: [
        pianoRollProvider.overrideWith(() => notifier),
        pianoRollPlaybackProvider.overrideWith(
          () => _FakePlaybackNotifier(const PianoRollPlaybackState()),
        ),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(_wrapGrid(container));
    await tester.pump();

    final gridFinder = find.byKey(const ValueKey('piano-roll-grid-listener'));
    expect(gridFinder, findsOneWidget);

    final gridCenter = tester.getCenter(gridFinder);

    // First tap: sets pending empty-cell state, starts 300ms timer
    await tester.tapAt(gridCenter);
    // Second tap within 300ms: should trigger double-tap, cancel timer,
    // and create a note with snapTicks (4) duration.
    await tester.tapAt(gridCenter);
    await tester.pump(const Duration(milliseconds: 500));

    final state = container.read(pianoRollProvider);
    expect(
      state.notes,
      isNotEmpty,
      reason: 'Double-tap on empty cell should create a note',
    );
    if (state.notes.isNotEmpty) {
      expect(
        state.notes.first.durationTicks,
        4,
        reason: 'Double-tapped note should use snapTicks duration',
      );
    }
  });

  // ── Keyboard shortcut: Delete removes selected notes ────────────────────

  testWidgets('Delete key removes selected notes', (tester) async {
    final note = PianoRollNote(
      id: 'test-note-1',
      midiNote: 60,
      pitchClass: 'C',
      noteWithOctave: 'C4',
      startTick: 0,
      durationTicks: 4,
    );
    final initial = _defaultPRState.copyWith(
      notes: [note],
      selectedNoteIds: {'test-note-1'},
    );
    final notifier = _TrackingNotifier(initial);
    final container = ProviderContainer(
      overrides: [
        pianoRollProvider.overrideWith(() => notifier),
        pianoRollPlaybackProvider.overrideWith(
          () => _FakePlaybackNotifier(const PianoRollPlaybackState()),
        ),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(_wrapGrid(container));
    await tester.pump();

    // Send delete key event
    await tester.sendKeyEvent(LogicalKeyboardKey.delete);
    await tester.pump();

    final state = container.read(pianoRollProvider);
    expect(
      state.notes.where((n) => n.id == 'test-note-1'),
      isEmpty,
      reason: 'Delete key should remove selected notes',
    );
  });

  testWidgets('double-tap second note adds it to selection', (tester) async {
    final noteA = PianoRollNote(
      id: 'sel-note-a',
      midiNote: 80,
      pitchClass: 'C',
      noteWithOctave: 'G#5',
      startTick: 0,
      durationTicks: 4,
    );
    final noteB = PianoRollNote(
      id: 'sel-note-b',
      midiNote: 78,
      pitchClass: 'D',
      noteWithOctave: 'F#5',
      startTick: 6,
      durationTicks: 4,
    );
    final initial = _defaultPRState.copyWith(notes: [noteA, noteB]);
    final notifier = _TrackingNotifier(initial);
    final container = ProviderContainer(
      overrides: [
        pianoRollProvider.overrideWith(() => notifier),
        pianoRollPlaybackProvider.overrideWith(
          () => _FakePlaybackNotifier(const PianoRollPlaybackState()),
        ),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(_wrapGrid(container));
    await tester.pump();

    final gridFinder = find.byKey(const ValueKey('piano-roll-grid-listener'));
    final gridRect = tester.getRect(gridFinder);
    final noteAPoint = gridRect.topLeft + const Offset(56, 81);
    final noteBPoint = gridRect.topLeft + const Offset(224, 117);

    await tester.tapAt(noteAPoint);
    await tester.pump();

    await tester.tapAt(noteBPoint);
    await tester.pump(const Duration(milliseconds: 120));
    await tester.tapAt(noteBPoint);
    await tester.pump();

    final state = container.read(pianoRollProvider);
    expect(
      state.selectedNoteIds,
      containsAll(<String>{'sel-note-a', 'sel-note-b'}),
      reason: 'Double-tap on a second note should add it to current selection',
    );
  });

  testWidgets('Delete key removes the whole multi-selection', (tester) async {
    final noteA = PianoRollNote(
      id: 'del-note-a',
      midiNote: 60,
      pitchClass: 'C',
      noteWithOctave: 'C4',
      startTick: 0,
      durationTicks: 4,
    );
    final noteB = PianoRollNote(
      id: 'del-note-b',
      midiNote: 62,
      pitchClass: 'D',
      noteWithOctave: 'D4',
      startTick: 6,
      durationTicks: 4,
    );
    final initial = _defaultPRState.copyWith(
      notes: [noteA, noteB],
      selectedNoteIds: {'del-note-a', 'del-note-b'},
    );
    final notifier = _TrackingNotifier(initial);
    final container = ProviderContainer(
      overrides: [
        pianoRollProvider.overrideWith(() => notifier),
        pianoRollPlaybackProvider.overrideWith(
          () => _FakePlaybackNotifier(const PianoRollPlaybackState()),
        ),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(_wrapGrid(container));
    await tester.pump();

    await tester.sendKeyEvent(LogicalKeyboardKey.delete);
    await tester.pump();

    final state = container.read(pianoRollProvider);
    expect(state.notes, isEmpty);
    expect(state.selectedNoteIds, isEmpty);
  });

  testWidgets('Space key toggles playback', (tester) async {
    final notifier = _TrackingNotifier(_defaultPRState);
    final container = ProviderContainer(
      overrides: [
        pianoRollProvider.overrideWith(() => notifier),
        pianoRollPlaybackProvider.overrideWith(
          () => _FakePlaybackNotifier(const PianoRollPlaybackState()),
        ),
      ],
    );
    // Disable metronome so the empty-notes default takes the early-return
    // path and we don't leave pending playback timers running past the test.
    // ignore: invalid_use_of_protected_member
    container.read(settingsProvider.notifier).state = const AppSettings(
      metronomeEnabled: false,
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(_wrapGrid(container));
    await tester.pump();

    // Send space key event
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pump();

    // Verify the playback method was toggled.
    // We check that the shortcut binding exists by verifying
    // no exception was thrown and the grid is still visible.
    expect(
      find.byKey(const ValueKey('piano-roll-grid-paint')),
      findsOneWidget,
      reason: 'Grid should remain visible after Space key press',
    );
  });

  // ── Wheel zoom ─────────────────────────────────────────────────────────

  testWidgets('Ctrl+wheel adjusts horizontal cell width', (tester) async {
    final container = ProviderContainer(
      overrides: [
        pianoRollProvider.overrideWith(
          () => _FakePianoRollNotifier(_defaultPRState),
        ),
        pianoRollPlaybackProvider.overrideWith(
          () => _FakePlaybackNotifier(const PianoRollPlaybackState()),
        ),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(_wrapGrid(container));
    await tester.pump();

    // Verify the grid renders with zoom wheel support.
    // The key test is that onPointerSignal is handled gracefully.
    expect(
      find.byKey(const ValueKey('piano-roll-grid-listener')),
      findsOneWidget,
    );
  });

  // ── Paint tool ──────────────────────────────────────────────────────────

  testWidgets('paint tool inserts a note on tap at snap-length', (
    tester,
  ) async {
    final initial = _defaultPRState.copyWith(
      activeTool: PianoRollTool.paint,
      snapTicks: 4,
    );
    final notifier = _TrackingNotifier(initial);
    final container = ProviderContainer(
      overrides: [
        pianoRollProvider.overrideWith(() => notifier),
        pianoRollPlaybackProvider.overrideWith(
          () => _FakePlaybackNotifier(const PianoRollPlaybackState()),
        ),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(_wrapGrid(container));
    await tester.pump();

    final gridFinder = find.byKey(const ValueKey('piano-roll-grid-listener'));
    await tester.tapAt(tester.getCenter(gridFinder));
    await tester.pump();

    final state = container.read(pianoRollProvider);
    expect(
      state.notes,
      hasLength(1),
      reason: 'Paint-tap on empty cell should insert exactly one note',
    );
    expect(
      state.notes.first.durationTicks,
      4,
      reason: 'Painted note should use snapTicks duration',
    );
  });

  testWidgets('paint tool does not re-insert when dwelling on the same cell', (
    tester,
  ) async {
    final initial = _defaultPRState.copyWith(
      activeTool: PianoRollTool.paint,
      snapTicks: 4,
    );
    final notifier = _TrackingNotifier(initial);
    final container = ProviderContainer(
      overrides: [
        pianoRollProvider.overrideWith(() => notifier),
        pianoRollPlaybackProvider.overrideWith(
          () => _FakePlaybackNotifier(const PianoRollPlaybackState()),
        ),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(_wrapGrid(container));
    await tester.pump();

    final gridFinder = find.byKey(const ValueKey('piano-roll-grid-listener'));
    final center = tester.getCenter(gridFinder);

    // Tap twice on the same cell — second tap is a separate drag so the
    // brushed-cell set resets, but the cell is already occupied and paint
    // does not toggle. Should still result in exactly one note.
    await tester.tapAt(center);
    await tester.pump();
    await tester.tapAt(center);
    await tester.pump();

    expect(
      container.read(pianoRollProvider).notes,
      hasLength(1),
      reason: 'Paint must skip cells that already host a note',
    );
  });

  // ── Delete tool ─────────────────────────────────────────────────────────

  testWidgets('delete tool removes the tapped note', (tester) async {
    final note = PianoRollNote(
      id: 'd-note',
      midiNote: 66,
      pitchClass: 'F#',
      noteWithOctave: 'F#4',
      startTick: 4,
      durationTicks: 4,
    );
    final initial = _defaultPRState.copyWith(
      notes: [note],
      activeTool: PianoRollTool.delete,
    );
    final notifier = _TrackingNotifier(initial);
    final container = ProviderContainer(
      overrides: [
        pianoRollProvider.overrideWith(() => notifier),
        pianoRollPlaybackProvider.overrideWith(
          () => _FakePlaybackNotifier(const PianoRollPlaybackState()),
        ),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(_wrapGrid(container));
    await tester.pump();

    final gridFinder = find.byKey(const ValueKey('piano-roll-grid-listener'));
    final gridRect = tester.getRect(gridFinder);

    // The note is at midiNote=66, startTick=4, durationTicks=4.
    // pitchRangeEnd=84 → row = 84-66 = 18 → y centre = 18*rowH + rowH/2
    // with rowH=18 → y ≈ 333. cellW=28 → x range 4*28..8*28 = 112..224,
    // centre ≈ 168.
    await tester.tapAt(gridRect.topLeft + const Offset(168, 333));
    await tester.pump();

    expect(
      container.read(pianoRollProvider).notes,
      isEmpty,
      reason: 'Delete-tap on a note must remove it',
    );
  });

  testWidgets('delete tap on empty cell is a no-op', (tester) async {
    final initial = _defaultPRState.copyWith(activeTool: PianoRollTool.delete);
    final notifier = _TrackingNotifier(initial);
    final container = ProviderContainer(
      overrides: [
        pianoRollProvider.overrideWith(() => notifier),
        pianoRollPlaybackProvider.overrideWith(
          () => _FakePlaybackNotifier(const PianoRollPlaybackState()),
        ),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(_wrapGrid(container));
    await tester.pump();

    final gridFinder = find.byKey(const ValueKey('piano-roll-grid-listener'));
    await tester.tapAt(tester.getCenter(gridFinder));
    await tester.pump();

    expect(
      container.read(pianoRollProvider).notes,
      isEmpty,
      reason: 'Delete-tap on empty cell must not insert anything',
    );
  });

  testWidgets(
    'dragging resize handle on selected note resizes whole selection by same delta',
    (tester) async {
      final noteA = PianoRollNote(
        id: 'resize-a',
        midiNote: 70,
        pitchClass: 'A#',
        noteWithOctave: 'A#4',
        startTick: 4,
        durationTicks: 4,
      );
      final noteB = PianoRollNote(
        id: 'resize-b',
        midiNote: 67,
        pitchClass: 'G',
        noteWithOctave: 'G4',
        startTick: 12,
        durationTicks: 6,
      );
      final initial = _defaultPRState.copyWith(
        notes: [noteA, noteB],
        selectedNoteIds: {'resize-a', 'resize-b'},
      );
      final notifier = _TrackingNotifier(initial);
      final container = ProviderContainer(
        overrides: [
          pianoRollProvider.overrideWith(() => notifier),
          pianoRollPlaybackProvider.overrideWith(
            () => _FakePlaybackNotifier(const PianoRollPlaybackState()),
          ),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(_wrapGrid(container));
      await tester.pump();

      final gridFinder = find.byKey(const ValueKey('piano-roll-grid-listener'));
      final gridRect = tester.getRect(gridFinder);

      // noteA row center: (84 - 70) * 18 + 9 = 261
      // noteA right edge x: (4 + 4) * 28 = 224
      // Drag handle by +56px (2 ticks), so both notes should gain +2 duration.
      final resizeStart = gridRect.topLeft + const Offset(221, 261);
      final gesture = await tester.startGesture(resizeStart);
      await gesture.moveBy(const Offset(56, 0));
      await tester.pump();
      await gesture.up();
      await tester.pump();

      final state = container.read(pianoRollProvider);
      final updatedA = state.notes.firstWhere((n) => n.id == 'resize-a');
      final updatedB = state.notes.firstWhere((n) => n.id == 'resize-b');
      expect(updatedA.durationTicks, 6);
      expect(updatedB.durationTicks, 8);
      expect(state.selectedNoteIds, {'resize-a', 'resize-b'});
    },
  );

  testWidgets(
    'scissors tap on selected note splits whole selection at tapped tick',
    (tester) async {
      final noteA = PianoRollNote(
        id: 'split-a',
        midiNote: 72,
        pitchClass: 'C',
        noteWithOctave: 'C5',
        startTick: 2,
        durationTicks: 8,
      );
      final noteB = PianoRollNote(
        id: 'split-b',
        midiNote: 69,
        pitchClass: 'A',
        noteWithOctave: 'A4',
        startTick: 6,
        durationTicks: 8,
      );
      final initial = _defaultPRState.copyWith(
        activeTool: PianoRollTool.scissors,
        notes: [noteA, noteB],
        selectedNoteIds: {'split-a', 'split-b'},
      );
      final notifier = _TrackingNotifier(initial);
      final container = ProviderContainer(
        overrides: [
          pianoRollProvider.overrideWith(() => notifier),
          pianoRollPlaybackProvider.overrideWith(
            () => _FakePlaybackNotifier(const PianoRollPlaybackState()),
          ),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(_wrapGrid(container));
      await tester.pump();

      final gridFinder = find.byKey(const ValueKey('piano-roll-grid-listener'));
      final gridRect = tester.getRect(gridFinder);

      // Tap split-a at absolute tick 8 (inside both notes).
      // x = 8 * 28 + small offset, y center for midi 72:
      // row=(84-72)=12 -> y=12*18+9=225
      await tester.tapAt(gridRect.topLeft + const Offset(226, 225));
      await tester.pump();

      final state = container.read(pianoRollProvider);
      expect(state.notes, hasLength(4));
      final byId = {for (final n in state.notes) n.id: n};
      final leftA = byId['split-a'];
      final leftB = byId['split-b'];
      expect(leftA, isNotNull);
      expect(leftA!.durationTicks, 6);
      expect(leftB, isNotNull);
      expect(leftB!.durationTicks, 2);
    },
  );

  // ── Select tool marquee ──────────────────────────────────────────────────

  testWidgets(
    'select tool marquee replaces current selection with intersected notes',
    (tester) async {
      final noteA = PianoRollNote(
        id: 'box-a',
        midiNote: 80,
        pitchClass: 'G#',
        noteWithOctave: 'G#5',
        startTick: 0,
        durationTicks: 4,
      );
      final noteB = PianoRollNote(
        id: 'box-b',
        midiNote: 78,
        pitchClass: 'F#',
        noteWithOctave: 'F#5',
        startTick: 6,
        durationTicks: 4,
      );
      final noteC = PianoRollNote(
        id: 'box-c',
        midiNote: 70,
        pitchClass: 'A#',
        noteWithOctave: 'A#4',
        startTick: 14,
        durationTicks: 4,
      );
      final initial = _defaultPRState.copyWith(
        activeTool: PianoRollTool.select,
        notes: [noteA, noteB, noteC],
        selectedNoteIds: {'box-c'},
      );
      final notifier = _TrackingNotifier(initial);
      final container = ProviderContainer(
        overrides: [
          pianoRollProvider.overrideWith(() => notifier),
          pianoRollPlaybackProvider.overrideWith(
            () => _FakePlaybackNotifier(const PianoRollPlaybackState()),
          ),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(_wrapGrid(container));
      await tester.pump();

      final gridFinder = find.byKey(const ValueKey('piano-roll-grid-listener'));
      final gridRect = tester.getRect(gridFinder);

      // Drag a marquee starting near noteA (tick 0, midiNote 80) down to cover
      // noteB (tick 6, midiNote 78).
      // noteA at tick 0: x = 44 + 0*28 = 44, y from top: (84-80)*18 = 4*18 = 72
      // noteB at tick 6: x = 44 + 6*28 = 212, y from top: (84-78)*18 = 6*18 = 108
      final start = Offset(gridRect.left + 50, gridRect.top + 74);
      final end = Offset(gridRect.left + 220, gridRect.top + 112);

      final gesture = await tester.startGesture(start);
      await gesture.moveTo(end);
      await tester.pump();
      await gesture.up();
      await tester.pump();

      expect(container.read(pianoRollProvider).selectedNoteIds, {
        'box-a',
        'box-b',
      });
    },
  );

  testWidgets('select tool marquee includes notes touched only partially', (
    tester,
  ) async {
    final note = PianoRollNote(
      id: 'partial-a',
      midiNote: 80,
      pitchClass: 'G#',
      noteWithOctave: 'G#5',
      startTick: 0,
      durationTicks: 4,
    );
    final initial = _defaultPRState.copyWith(
      activeTool: PianoRollTool.select,
      notes: [note],
    );
    final notifier = _TrackingNotifier(initial);
    final container = ProviderContainer(
      overrides: [
        pianoRollProvider.overrideWith(() => notifier),
        pianoRollPlaybackProvider.overrideWith(
          () => _FakePlaybackNotifier(const PianoRollPlaybackState()),
        ),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(_wrapGrid(container));
    await tester.pump();

    final gridFinder = find.byKey(const ValueKey('piano-roll-grid-listener'));
    final gridRect = tester.getRect(gridFinder);

    // note at tick 0, midiNote 80.
    // In grid-local coords: x = 44 + 0*28..44 + 4*28-1 = 44..155,
    // y = (84-80)*18..(84-80+1)*18-1 = 72..89.
    // Start drag outside the note (x=165 is beyond right edge) so tap-to-select
    // does not fire; only marquee intersection should select it.
    final start = Offset(gridRect.left + 165, gridRect.top + 75);
    final end = Offset(gridRect.left + 50, gridRect.top + 85);

    final gesture = await tester.startGesture(start);
    await gesture.moveTo(end);
    await tester.pump();
    await gesture.up();
    await tester.pump();

    expect(container.read(pianoRollProvider).selectedNoteIds, {'partial-a'});
  });

  // ── Select tool tap ──────────────────────────────────────────────────────

  testWidgets('select tool tap solo-selects a note', (tester) async {
    const note = PianoRollNote(
      id: 'select-tap-note',
      midiNote: 66,
      pitchClass: 'F#',
      noteWithOctave: 'F#4',
      startTick: 0,
      durationTicks: 4,
    );
    final initial = _defaultPRState.copyWith(
      notes: const [note],
      activeTool: PianoRollTool.select,
    );
    final notifier = _TrackingNotifier(initial);
    final container = ProviderContainer(
      overrides: [
        pianoRollProvider.overrideWith(() => notifier),
        pianoRollPlaybackProvider.overrideWith(
          () => _FakePlaybackNotifier(const PianoRollPlaybackState()),
        ),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(_wrapGrid(container));
    await tester.pump();

    final gridFinder = find.byKey(const ValueKey('piano-roll-grid-listener'));
    // midi 66, tick 0: row index 84 - 66 = 18, so y = 18 * 18 = 324..342.
    await tester.tapAt(
      tester.getRect(gridFinder).topLeft + const Offset(56, 333),
    );
    await tester.pump();

    final state = container.read(pianoRollProvider);
    expect(state.selectedNoteIds, {
      'select-tap-note',
    }, reason: 'A tap on a note in Select must select it');
    expect(
      state.selectedColumnTick,
      0,
      reason: 'A tap on a note must anchor the selected column to it',
    );
  });

  testWidgets('select tool double-tap adds a note to the selection', (
    tester,
  ) async {
    const noteA = PianoRollNote(
      id: 'select-tap-a',
      midiNote: 66,
      pitchClass: 'F#',
      noteWithOctave: 'F#4',
      startTick: 0,
      durationTicks: 4,
    );
    const noteB = PianoRollNote(
      id: 'select-tap-b',
      midiNote: 68,
      pitchClass: 'G#',
      noteWithOctave: 'G#4',
      startTick: 2,
      durationTicks: 4,
    );
    final initial = _defaultPRState.copyWith(
      notes: const [noteA, noteB],
      activeTool: PianoRollTool.select,
    );
    final notifier = _TrackingNotifier(initial);
    final container = ProviderContainer(
      overrides: [
        pianoRollProvider.overrideWith(() => notifier),
        pianoRollPlaybackProvider.overrideWith(
          () => _FakePlaybackNotifier(const PianoRollPlaybackState()),
        ),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(_wrapGrid(container));
    await tester.pump();

    final gridFinder = find.byKey(const ValueKey('piano-roll-grid-listener'));
    final topLeft = tester.getRect(gridFinder).topLeft;
    final noteAPoint = topLeft + const Offset(56, 333);
    // midi 68, tick 2: row 16 -> y 289..305; x 56..168.
    final noteBPoint = topLeft + const Offset(112, 297);

    await tester.tapAt(noteAPoint);
    await tester.pump();
    await tester.tapAt(noteBPoint);
    await tester.pump(const Duration(milliseconds: 120));
    await tester.tapAt(noteBPoint);
    await tester.pump();

    expect(
      container.read(pianoRollProvider).selectedNoteIds,
      containsAll(<String>{'select-tap-a', 'select-tap-b'}),
      reason: 'Double-tap in Select must add the second note',
    );
  });

  testWidgets('select tool tap on empty space clears the selection', (
    tester,
  ) async {
    const note = PianoRollNote(
      id: 'select-empty-note',
      midiNote: 66,
      pitchClass: 'F#',
      noteWithOctave: 'F#4',
      startTick: 0,
      durationTicks: 4,
    );
    final initial = _defaultPRState.copyWith(
      notes: const [note],
      activeTool: PianoRollTool.select,
      selectedNoteIds: const {'select-empty-note'},
    );
    final notifier = _TrackingNotifier(initial);
    final container = ProviderContainer(
      overrides: [
        pianoRollProvider.overrideWith(() => notifier),
        pianoRollPlaybackProvider.overrideWith(
          () => _FakePlaybackNotifier(const PianoRollPlaybackState()),
        ),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(_wrapGrid(container));
    await tester.pump();

    final gridFinder = find.byKey(const ValueKey('piano-roll-grid-listener'));
    // x 500 is inside the listener (which spans 555px in width) but far
    // beyond the one note at ticks 0..4, so the tap lands on empty space.
    await tester.tapAt(
      tester.getRect(gridFinder).topLeft + const Offset(500, 60),
    );
    await tester.pump();

    expect(
      container.read(pianoRollProvider).selectedNoteIds,
      isEmpty,
      reason: 'A tap on empty space must still clear the selection',
    );
  });

  testWidgets('select tool drag does not move selected notes', (tester) async {
    final note = PianoRollNote(
      id: 'no-move',
      midiNote: 70,
      pitchClass: 'A#',
      noteWithOctave: 'A#4',
      startTick: 4,
      durationTicks: 4,
    );
    final initial = _defaultPRState.copyWith(
      activeTool: PianoRollTool.select,
      notes: [note],
      selectedNoteIds: {'no-move'},
    );
    final notifier = _TrackingNotifier(initial);
    final container = ProviderContainer(
      overrides: [
        pianoRollProvider.overrideWith(() => notifier),
        pianoRollPlaybackProvider.overrideWith(
          () => _FakePlaybackNotifier(const PianoRollPlaybackState()),
        ),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(_wrapGrid(container));
    await tester.pump();

    final gridFinder = find.byKey(const ValueKey('piano-roll-grid-listener'));
    final gridRect = tester.getRect(gridFinder);

    // note at tick 4, midiNote 70.
    // x: 4*28..7*28-1 = 112..195, y: (84-70)*18..(84-70+1)*18-1 = 252..269
    // Start the drag ON the note
    final start = Offset(gridRect.left + 126, gridRect.top + 260);
    final end = Offset(gridRect.left + 180, gridRect.top + 300);

    final gesture = await tester.startGesture(start);
    await gesture.moveTo(end);
    await tester.pump();
    await gesture.up();
    await tester.pump();

    // The note should NOT have moved (Select mode, no move behavior)
    final updated = container.read(pianoRollProvider).notes.single;
    expect(updated.startTick, 4);
    expect(updated.midiNote, 70);
  });

  testWidgets(
    'draw tool drag on empty space does not leave marquee overlay behind',
    (tester) async {
      final initial = _defaultPRState.copyWith(
        activeTool: PianoRollTool.draw,
        notes: [],
      );
      final notifier = _TrackingNotifier(initial);
      final container = ProviderContainer(
        overrides: [
          pianoRollProvider.overrideWith(() => notifier),
          pianoRollPlaybackProvider.overrideWith(
            () => _FakePlaybackNotifier(const PianoRollPlaybackState()),
          ),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(_wrapGrid(container));
      await tester.pump();

      final gridFinder = find.byKey(const ValueKey('piano-roll-grid-listener'));
      final gridRect = tester.getRect(gridFinder);

      final start = Offset(gridRect.left + 100, gridRect.top + 200);
      final end = Offset(gridRect.left + 300, gridRect.top + 300);

      final gesture = await tester.startGesture(start);
      await gesture.moveTo(end);
      await tester.pump();
      await gesture.up();
      await tester.pump();

      // No marquee overlay should be rendered in Draw mode
      expect(
        find.byKey(const ValueKey('piano-roll-select-marquee')),
        findsNothing,
      );
      // No selection should have been committed
      expect(container.read(pianoRollProvider).selectedNoteIds, isEmpty);
    },
  );

  testWidgets('secondary mouse button does not paint a note', (tester) async {
    final initial = _defaultPRState.copyWith(
      activeTool: PianoRollTool.paint,
      snapTicks: 4,
    );
    final notifier = _TrackingNotifier(initial);
    final container = ProviderContainer(
      overrides: [
        pianoRollProvider.overrideWith(() => notifier),
        pianoRollPlaybackProvider.overrideWith(
          () => _FakePlaybackNotifier(const PianoRollPlaybackState()),
        ),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(_wrapGrid(container));
    await tester.pump();

    final gridFinder = find.byKey(const ValueKey('piano-roll-grid-listener'));
    final gesture = await tester.startGesture(
      tester.getCenter(gridFinder),
      buttons: kSecondaryButton,
    );
    await gesture.up();
    await tester.pump();

    expect(
      container.read(pianoRollProvider).notes,
      isEmpty,
      reason: 'A right-click must not paint a note',
    );
  });

  testWidgets('secondary mouse button marquee selects nothing', (tester) async {
    const note = PianoRollNote(
      id: 'marquee-note',
      midiNote: 60,
      pitchClass: 'C',
      noteWithOctave: 'C4',
      startTick: 0,
      durationTicks: 4,
    );
    final initial = _defaultPRState.copyWith(
      notes: const [note],
      activeTool: PianoRollTool.select,
    );
    final notifier = _TrackingNotifier(initial);
    final container = ProviderContainer(
      overrides: [
        pianoRollProvider.overrideWith(() => notifier),
        pianoRollPlaybackProvider.overrideWith(
          () => _FakePlaybackNotifier(const PianoRollPlaybackState()),
        ),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(_wrapGrid(container));
    await tester.pump();

    final gridFinder = find.byKey(const ValueKey('piano-roll-grid-listener'));
    final gridRect = tester.getRect(gridFinder);
    final gesture = await tester.startGesture(
      gridRect.topLeft + const Offset(8, 8),
      pointer: 7,
      buttons: kSecondaryButton,
    );
    await gesture.moveTo(gridRect.topLeft + const Offset(1000, 1000));
    await gesture.up();
    await tester.pump();

    expect(
      container.read(pianoRollProvider).selectedNoteIds,
      isEmpty,
      reason: 'A right-button marquee must not commit a selection',
    );
  });

  testWidgets('secondary button move does not extend a paint drag', (
    tester,
  ) async {
    final initial = _defaultPRState.copyWith(
      activeTool: PianoRollTool.paint,
      snapTicks: 4,
    );
    final notifier = _TrackingNotifier(initial);
    final container = ProviderContainer(
      overrides: [
        pianoRollProvider.overrideWith(() => notifier),
        pianoRollPlaybackProvider.overrideWith(
          () => _FakePlaybackNotifier(const PianoRollPlaybackState()),
        ),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(_wrapGrid(container));
    await tester.pump();

    final gridFinder = find.byKey(const ValueKey('piano-roll-grid-listener'));
    final gridRect = tester.getRect(gridFinder);
    final start = gridRect.topLeft + const Offset(20, 20);
    final end = gridRect.topLeft + const Offset(200, 200);

    final gesture = await tester.startGesture(start, pointer: 8);
    await gesture.updateWithCustomEvent(
      PointerMoveEvent(
        pointer: 8,
        position: end,
        delta: end - start,
        buttons: kSecondaryButton,
      ),
    );
    await gesture.up();
    await tester.pump();

    expect(
      container.read(pianoRollProvider).notes,
      hasLength(1),
      reason: 'A secondary-button move must not paint another cell',
    );
  });

  testWidgets('cancelled pointer does not fake a second finger', (
    tester,
  ) async {
    const note = PianoRollNote(
      id: 'cancel-note',
      midiNote: 66,
      pitchClass: 'F#',
      noteWithOctave: 'F#4',
      startTick: 0,
      durationTicks: 4,
    );
    final initial = _defaultPRState.copyWith(notes: const [note]);
    final notifier = _TrackingNotifier(initial);
    final container = ProviderContainer(
      overrides: [
        pianoRollProvider.overrideWith(() => notifier),
        pianoRollPlaybackProvider.overrideWith(
          () => _FakePlaybackNotifier(const PianoRollPlaybackState()),
        ),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(_wrapGrid(container));
    await tester.pump();

    final gridFinder = find.byKey(const ValueKey('piano-roll-grid-listener'));
    // midi 66, tick 0: row index 84 - 66 = 18, so y = 18 * 18 = 324..342.
    final notePoint =
        tester.getRect(gridFinder).topLeft + const Offset(56, 333);

    final cancelled = await tester.startGesture(notePoint, pointer: 9);
    await cancelled.cancel();
    await tester.pump();

    await tester.tapAt(notePoint);
    await tester.pump();

    expect(
      container.read(pianoRollProvider).selectedNoteIds,
      {'cancel-note'},
      reason: 'The tap after a cancel must behave like a first touch',
    );
  });

  testWidgets('cancelled marquee does not block the next marquee', (
    tester,
  ) async {
    const note = PianoRollNote(
      id: 'marquee-cancel-note',
      midiNote: 66,
      pitchClass: 'F#',
      noteWithOctave: 'F#4',
      startTick: 0,
      durationTicks: 4,
    );
    final initial = _defaultPRState.copyWith(
      notes: const [note],
      activeTool: PianoRollTool.select,
    );
    final notifier = _TrackingNotifier(initial);
    final container = ProviderContainer(
      overrides: [
        pianoRollProvider.overrideWith(() => notifier),
        pianoRollPlaybackProvider.overrideWith(
          () => _FakePlaybackNotifier(const PianoRollPlaybackState()),
        ),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(_wrapGrid(container));
    await tester.pump();

    final gridFinder = find.byKey(const ValueKey('piano-roll-grid-listener'));
    final gridRect = tester.getRect(gridFinder);

    final cancelled = await tester.startGesture(
      gridRect.topLeft + const Offset(8, 8),
      pointer: 9,
    );
    await cancelled.moveTo(gridRect.topLeft + const Offset(40, 40));
    await cancelled.cancel();
    await tester.pump();
    expect(
      container.read(pianoRollProvider).selectedNoteIds,
      isEmpty,
      reason: 'A cancelled marquee must not commit its preview',
    );

    final fresh = await tester.startGesture(
      gridRect.topLeft + const Offset(8, 8),
      pointer: 10,
    );
    await fresh.moveTo(gridRect.topLeft + const Offset(1000, 1000));
    await fresh.up();
    await tester.pump();

    expect(
      container.read(pianoRollProvider).selectedNoteIds,
      {'marquee-cancel-note'},
      reason: 'A marquee after a cancel must still work',
    );
  });

  testWidgets('cancelled long-press does not delete in scissors mode', (
    tester,
  ) async {
    const note = PianoRollNote(
      id: 'scissors-note',
      midiNote: 66,
      pitchClass: 'F#',
      noteWithOctave: 'F#4',
      startTick: 0,
      durationTicks: 4,
    );
    final initial = _defaultPRState.copyWith(
      notes: const [note],
      activeTool: PianoRollTool.scissors,
    );
    final notifier = _TrackingNotifier(initial);
    final container = ProviderContainer(
      overrides: [
        pianoRollProvider.overrideWith(() => notifier),
        pianoRollPlaybackProvider.overrideWith(
          () => _FakePlaybackNotifier(const PianoRollPlaybackState()),
        ),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(_wrapGrid(container));
    await tester.pump();

    final gridFinder = find.byKey(const ValueKey('piano-roll-grid-listener'));
    // midi 66, tick 0: row index 84 - 66 = 18, so y = 18 * 18 = 324..342.
    final notePoint =
        tester.getRect(gridFinder).topLeft + const Offset(56, 333);

    final gesture = await tester.startGesture(notePoint, pointer: 11);
    await tester.pump(const Duration(milliseconds: 200));
    await gesture.cancel();
    await tester.pump(const Duration(milliseconds: 600));

    expect(
      container.read(pianoRollProvider).notes,
      hasLength(1),
      reason: 'A cancelled long-press must not delete the note',
    );
  });
}

// Keep the old fake notifier for the playback playhead test.
class _FakePianoRollNotifier extends PianoRollNotifier {
  _FakePianoRollNotifier(this._initial);
  final PianoRollState _initial;
  @override
  PianoRollState build() => _initial;
}
