/// PianoRollGrid – CustomPainter-based grid with synchronized scrolling,
/// tap-to-toggle, drag-to-move, and edge-to-resize.
library;

import 'dart:async';
import 'dart:math';

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/piano_roll.dart';
import '../../models/piano_roll_playback.dart';
import '../../store/piano_roll_playback_store.dart';
import '../../store/piano_roll_store.dart';
import '../../schema/rules/piano_roll_rules.dart' as rules;
import '../../store/settings_store.dart';
import '../../theme/studio_theme.dart';
import '../../utils/note_player.dart';
import '../../utils/note_utils.dart';
import '../../utils/pointer_buttons.dart';

// ── Layout constants ────────────────────────────────────────────────────────

const double _pitchLabelWidth = 44;
const double _rulerHeight = 28;
const double _cellWidth = 28;
const double _rowHeight = 18;

// ── Helpers ─────────────────────────────────────────────────────────────────

bool _isBlackKey(int midi) {
  const black = {1, 3, 6, 8, 10};
  return black.contains(midi % 12);
}

Color _noteColor(
  PianoRollNote note,
  Set<String> selectedNoteIds,
  int? selectedColumnTick,
  StudioPalette palette,
) {
  if (selectedNoteIds.contains(note.id)) {
    return selectedNoteIds.length > 1 ? palette.violet : palette.sky;
  }
  if (selectedColumnTick != null &&
      note.startTick <= selectedColumnTick &&
      selectedColumnTick < note.startTick + note.durationTicks) {
    return palette.isStudio ? palette.sky : palette.emerald;
  }
  return palette.isStudio ? palette.sky : palette.teal;
}

// ── Grid Painter ────────────────────────────────────────────────────────────

class _GridPainter extends CustomPainter {
  final StudioPalette palette;
  final PianoRollState state;
  final int totalTicks;
  final TimeSignature timeSig;
  final double cellW;
  final double rowH;
  final int? playbackTick;
  final double? scissorsCursorX;
  final Set<String> previewSelectedNoteIds;
  final NoteSpelling spelling;

  _GridPainter({
    required this.palette,
    required this.state,
    required this.totalTicks,
    required this.timeSig,
    required this.cellW,
    required this.rowH,
    this.playbackTick,
    this.scissorsCursorX,
    this.previewSelectedNoteIds = const <String>{},
    this.spelling = NoteSpelling.sharps,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final rangeSize = state.pitchRangeEnd - state.pitchRangeStart + 1;
    if (rangeSize <= 0 || totalTicks <= 0) return;

    // Background rows
    final highlightSet = state.highlightedNotes.toSet();
    for (int i = 0; i < rangeSize; i++) {
      final midi = state.pitchRangeEnd - i;
      final y = i * rowH;
      final isBlack = _isBlackKey(midi);
      final pc = rules.midiToPitchClass(midi);
      final isHighlighted = highlightSet.contains(pc);
      canvas.drawRect(
        Rect.fromLTWH(0, y, totalTicks * cellW, rowH),
        Paint()
          ..color = isHighlighted
              ? (palette.isStudio ? palette.teal : palette.emerald).withValues(
                  alpha: palette.isStudio ? 0.065 : 0.09,
                )
              : isBlack
              ? (palette.isStudio ? palette.textPrimary : Colors.white)
                    .withValues(alpha: palette.isStudio ? .042 : 0.03)
              : (palette.isStudio ? palette.textPrimary : Colors.white)
                    .withValues(alpha: palette.isStudio ? 0 : 0.015),
      );
    }

    // Horizontal grid lines
    final hLinePaint = Paint()
      ..color = (palette.isStudio ? palette.textPrimary : Colors.white)
          .withValues(alpha: 0.05)
      ..strokeWidth = 0.5;
    for (int i = 0; i <= rangeSize; i++) {
      final y = i * rowH;
      canvas.drawLine(Offset(0, y), Offset(totalTicks * cellW, y), hLinePaint);
    }

    // Vertical grid lines
    final beatTicks = timeSig.ticksPerBeat;
    final measureTicks = rules.ticksPerMeasure(timeSig);
    for (int tick = 0; tick <= totalTicks; tick++) {
      final x = tick * cellW;
      final isMeasure = tick % measureTicks == 0;
      final isBeat = tick % beatTicks == 0;
      final paint = Paint()
        ..color = isMeasure
            ? (palette.isStudio ? palette.textPrimary : Colors.white)
                  .withValues(alpha: palette.isStudio ? 0.38 : 0.18)
            : isBeat
            ? (palette.isStudio ? palette.textPrimary : Colors.white)
                  .withValues(alpha: palette.isStudio ? 0.22 : 0.09)
            : (palette.isStudio ? palette.textPrimary : Colors.white)
                  .withValues(alpha: palette.isStudio ? 0.07 : 0.035)
        ..strokeWidth = isMeasure ? 1.0 : 0.5;
      canvas.drawLine(Offset(x, 0), Offset(x, rangeSize * rowH), paint);
    }

    // Selected column highlight stays visible only when playback is idle.
    if (playbackTick == null && state.selectedColumnTick != null) {
      final x = state.selectedColumnTick! * cellW;
      canvas.drawRect(
        Rect.fromLTWH(x, 0, cellW, rangeSize * rowH),
        Paint()..color = palette.sky.withValues(alpha: 0.08),
      );
    }

    // Playback column highlight
    if (playbackTick != null) {
      final x = playbackTick! * cellW;
      canvas.drawRect(
        Rect.fromLTWH(x, 0, cellW, rangeSize * rowH),
        Paint()..color = palette.orange.withValues(alpha: 0.12),
      );
    }

    // Notes
    for (final note in state.notes) {
      final midi = note.midiNote;
      if (midi < state.pitchRangeStart || midi > state.pitchRangeEnd) continue;
      final rowIdx = state.pitchRangeEnd - midi;
      final x = note.startTick * cellW;
      final y = rowIdx * rowH;
      final w = note.durationTicks * cellW;

      final effectiveSelectedIds = previewSelectedNoteIds.isNotEmpty
          ? previewSelectedNoteIds
          : state.selectedNoteIds;
      final isSelected = effectiveSelectedIds.contains(note.id);
      final isMulti = isSelected && effectiveSelectedIds.length > 1;
      final color = _noteColor(
        note,
        effectiveSelectedIds,
        state.selectedColumnTick,
        palette,
      );
      final rrect = RRect.fromRectAndRadius(
        Rect.fromLTWH(x + 1, y + 1, w - 2, rowH - 2),
        const Radius.circular(4),
      );

      // Multi-selection outer glow
      if (isMulti) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(x - 1, y - 1, w + 2, rowH + 2),
            const Radius.circular(6),
          ),
          Paint()
            ..color = color.withValues(alpha: 0.35)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.5,
        );
      }

      canvas.drawRRect(
        rrect,
        Paint()
          ..color = color.withValues(
            alpha: palette.isStudio
                ? (isSelected ? 1 : .84)
                : (isSelected ? 0.5 : 0.35),
          ),
      );
      canvas.drawRRect(
        rrect,
        Paint()
          ..color = palette.isStudio && isSelected
              ? palette.textPrimary
              : color.withValues(alpha: isSelected ? 0.9 : 0.7)
          ..style = PaintingStyle.stroke
          ..strokeWidth = palette.isStudio && isSelected
              ? 2
              : (isMulti ? 1.5 : 1),
      );

      // Note label
      final tp = TextPainter(
        text: TextSpan(
          text: palette.isStudio && w >= 36
              ? formatMidiNoteLabel(note.midiNote, spelling: spelling)
              : formatRootChoiceLabel(note.pitchClass, spelling: spelling),
          style: TextStyle(
            fontFamily: palette.fontFamily,
            color: palette.isStudio ? palette.onAccent : color,
            fontSize: palette.isStudio ? 11 : 9,
            fontWeight: FontWeight.w700,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: w - 4);
      if (tp.width < w - 4) {
        tp.paint(canvas, Offset(x + 3, y + (rowH - tp.height) / 2));
      }

      // Resize handle (right-edge, 16 px zone)
      if (w > 8) {
        canvas.drawRect(
          Rect.fromLTWH(x + w - 8, y + 3, 5, rowH - 6),
          Paint()..color = color.withValues(alpha: 0.6),
        );
      }
    }

    // Playback playhead
    if (playbackTick != null) {
      final x = playbackTick! * cellW + cellW / 2;
      canvas.drawLine(
        Offset(x, 0),
        Offset(x, rangeSize * rowH),
        Paint()
          ..color = palette.orange
          ..strokeWidth = 2,
      );
    }

    // Scissors cut-line cursor
    if (scissorsCursorX != null) {
      canvas.drawLine(
        Offset(scissorsCursorX!, 0),
        Offset(scissorsCursorX!, rangeSize * rowH),
        Paint()
          ..color = palette.orange.withValues(alpha: 0.8)
          ..strokeWidth = 1.5,
      );
    }
  }

  @override
  SemanticsBuilderCallback get semanticsBuilder =>
      (Size size) => [
        for (final note in state.notes)
          if (note.midiNote >= state.pitchRangeStart &&
              note.midiNote <= state.pitchRangeEnd)
            CustomPainterSemantics(
              rect: Rect.fromLTWH(
                note.startTick * cellW,
                (state.pitchRangeEnd - note.midiNote) * rowH,
                note.durationTicks * cellW,
                rowH,
              ),
              properties: SemanticsProperties(
                label:
                    '${formatMidiNoteLabel(note.midiNote, spelling: spelling)}, '
                    'tick ${note.startTick}',
                selected: state.selectedNoteIds.contains(note.id),
                textDirection: TextDirection.ltr,
              ),
            ),
      ];

  @override
  bool shouldRepaint(covariant _GridPainter old) =>
      old.palette != palette ||
      old.state != state ||
      old.totalTicks != totalTicks ||
      old.timeSig != timeSig ||
      old.cellW != cellW ||
      old.rowH != rowH ||
      old.playbackTick != playbackTick ||
      old.scissorsCursorX != scissorsCursorX ||
      old.previewSelectedNoteIds != previewSelectedNoteIds ||
      old.spelling != spelling;
}

// ── Ruler Painter ───────────────────────────────────────────────────────────

class _RulerPainter extends CustomPainter {
  final StudioPalette palette;
  final TimeSignature timeSig;
  final int totalTicks;
  final int? selectedColumnTick;
  final int? playbackTick;
  final double cellW;

  _RulerPainter({
    required this.palette,
    required this.timeSig,
    required this.totalTicks,
    required this.cellW,
    this.selectedColumnTick,
    this.playbackTick,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final measureTicks = rules.ticksPerMeasure(timeSig);
    final beatTicks = timeSig.ticksPerBeat;

    for (int tick = 0; tick < totalTicks; tick++) {
      final x = tick * cellW;
      final isMeasure = tick % measureTicks == 0;
      final isBeat = tick % beatTicks == 0;

      if (isMeasure) {
        final measure = tick ~/ measureTicks + 1;
        final tp = TextPainter(
          text: TextSpan(
            text: palette.isStudio ? '$measure:1' : '$measure',
            style: TextStyle(
              fontFamily: palette.fontFamily,
              color: palette.textSecondary,
              fontSize: palette.isStudio ? 11 : 10,
              fontWeight: FontWeight.w700,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        tp.paint(canvas, Offset(x + 3, (_rulerHeight - tp.height) / 2));
      } else if (isBeat && palette.isStudio && cellW * beatTicks >= 30) {
        final beat = (tick % measureTicks) ~/ beatTicks + 1;
        final tp = TextPainter(
          text: TextSpan(
            text: '$beat',
            style: TextStyle(
              fontFamily: palette.fontFamily,
              color: palette.textSecondary,
              fontSize: 11,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        tp.paint(canvas, Offset(x + 3, (_rulerHeight - tp.height) / 2));
        tp.dispose();
      } else if (isBeat) {
        canvas.drawCircle(
          Offset(x + cellW / 2, _rulerHeight / 2),
          1.5,
          Paint()..color = palette.textMuted,
        );
      }

      // Tick line
      final lineH = isMeasure
          ? _rulerHeight * 0.6
          : (isBeat ? _rulerHeight * 0.35 : 0);
      if (lineH > 0) {
        canvas.drawLine(
          Offset(x, _rulerHeight - lineH),
          Offset(x, _rulerHeight),
          Paint()
            ..color = isMeasure
                ? (palette.isStudio ? palette.textPrimary : Colors.white)
                      .withValues(alpha: 0.3)
                : (palette.isStudio ? palette.textPrimary : Colors.white)
                      .withValues(alpha: 0.12)
            ..strokeWidth = 0.5,
        );
      }
    }

    // Selected column marker
    if (playbackTick == null && selectedColumnTick != null) {
      final x = selectedColumnTick! * cellW + cellW / 2;
      canvas.drawCircle(
        Offset(x, _rulerHeight - 4),
        3,
        Paint()..color = palette.sky,
      );
    }

    if (playbackTick != null) {
      final x = playbackTick! * cellW + cellW / 2;
      canvas.drawLine(
        Offset(x, 0),
        Offset(x, _rulerHeight),
        Paint()
          ..color = palette.orange
          ..strokeWidth = 2,
      );
      canvas.drawCircle(
        Offset(x, _rulerHeight - 4),
        3,
        Paint()..color = palette.orange,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _RulerPainter old) =>
      old.palette != palette ||
      old.timeSig != timeSig ||
      old.totalTicks != totalTicks ||
      old.cellW != cellW ||
      old.selectedColumnTick != selectedColumnTick ||
      old.playbackTick != playbackTick;
}

// ── Pitch Sidebar Painter ───────────────────────────────────────────────────

class _PitchSidebarPainter extends CustomPainter {
  final StudioPalette palette;
  final int rangeStart;
  final int rangeEnd;
  final double rowH;
  final NoteSpelling spelling;

  _PitchSidebarPainter({
    required this.palette,
    required this.rangeStart,
    required this.rangeEnd,
    required this.rowH,
    this.spelling = NoteSpelling.sharps,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final rangeSize = rangeEnd - rangeStart + 1;
    for (int i = 0; i < rangeSize; i++) {
      final midi = rangeEnd - i;
      final y = i * rowH;
      final isBlack = _isBlackKey(midi);

      if (isBlack) {
        canvas.drawRect(
          Rect.fromLTWH(0, y, _pitchLabelWidth, rowH),
          Paint()
            ..color = (palette.isStudio ? palette.textPrimary : Colors.white)
                .withValues(alpha: 0.03),
        );
      }

      if (palette.isStudio) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(1, y + 1, _pitchLabelWidth - 3, rowH - 2),
            const Radius.circular(2),
          ),
          Paint()
            ..color = isBlack
                ? palette.surface
                : palette.textPrimary.withValues(alpha: .88),
        );
      }
      final label = formatMidiNoteLabel(midi, spelling: spelling);
      final tp = TextPainter(
        text: TextSpan(
          text: label,
          style: TextStyle(
            fontFamily: palette.fontFamily,
            color: palette.isStudio && !isBlack
                ? palette.onAccent
                : palette.textSecondary,
            fontSize: palette.isStudio ? 10 : 9,
            fontWeight: FontWeight.w600,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(
        canvas,
        Offset(_pitchLabelWidth - tp.width - 4, y + (rowH - tp.height) / 2),
      );
    }
  }

  @override
  SemanticsBuilderCallback get semanticsBuilder =>
      (Size size) => [
        for (var i = 0; i < rangeEnd - rangeStart + 1; i++)
          CustomPainterSemantics(
            rect: Rect.fromLTWH(0, i * rowH, _pitchLabelWidth, rowH),
            properties: SemanticsProperties(
              label: formatMidiNoteLabel(rangeEnd - i, spelling: spelling),
              textDirection: TextDirection.ltr,
            ),
          ),
      ];

  @override
  bool shouldRepaint(covariant _PitchSidebarPainter old) =>
      old.palette != palette ||
      rangeStart != old.rangeStart ||
      rangeEnd != old.rangeEnd ||
      rowH != old.rowH ||
      spelling != old.spelling;
}

// ── Main Widget ─────────────────────────────────────────────────────────────

enum _DragMode {
  none,
  moveNote,
  resizeNote,
  paintBrush,
  deleteBrush,
  marqueeSelect,
}

class PianoRollGrid extends ConsumerStatefulWidget {
  const PianoRollGrid({super.key, this.revealFirstNote = false});

  final bool revealFirstNote;

  @override
  ConsumerState<PianoRollGrid> createState() => _PianoRollGridState();
}

class _PianoRollGridState extends ConsumerState<PianoRollGrid> {
  final _hScroll = ScrollController();
  final _vScroll = ScrollController();
  final _sidebarVScroll = ScrollController();
  final _rulerHScroll = ScrollController();

  _DragMode _dragMode = _DragMode.none;
  String? _dragNoteId;
  int _dragStartMidi = 0;
  int _noteOriginalStartTick = 0;
  int _noteOriginalMidi = 0;
  int _grabOffsetTicks = 0;
  Offset _totalPointerDelta = Offset.zero;
  bool _movedBeyondSlop = false;
  bool _longPressConsumed = false;
  Timer? _longPressTimer;

  // Zoom state — mutable cell width and row height driven by pinch.
  double _cellW = _cellWidth;
  double _rowH = _rowHeight;
  // Pinch tracking (two-pointer raw events).
  bool _pinching = false;
  final Map<int, Offset> _pointers = {};
  double _pinchInitHDist = 1.0;
  double _pinchInitVDist = 1.0;
  double _pinchInitCellW = _cellWidth;
  double _pinchInitRowH = _rowHeight;

  // Marquee selection state (Select tool)
  Offset? _marqueeStart;
  Offset? _marqueeCurrent;
  Rect? _marqueeRect;
  Set<String> _marqueePreviewIds = const <String>{};

  // Mouse cursor (desktop)
  SystemMouseCursor _cursor = SystemMouseCursors.basic;
  double? _scissorsCursorX;

  // Double-tap detection
  DateTime? _lastTapTime;
  String? _lastTapNoteId;
  Set<String> _preTapSelection = const {};

  // Empty-cell double-tap detection (snap-length insertion)
  int? _pendingEmptyTick;
  int? _pendingEmptyMidi;
  Timer? _emptyTapTimer;

  // Ruler drag state
  bool _rulerDragging = false;

  // Keyboard focus node
  final FocusNode _focusNode = FocusNode();

  // Multi-note drag: original positions snapshot keyed by note id
  Map<String, ({int startTick, int midiNote})> _multiDragOriginals = {};
  // Multi-note resize: original durations snapshot keyed by note id.
  Map<String, int> _multiResizeOriginalDurations = {};

  // Paint brush — cells already painted during the active drag, encoded as
  // `midi * 10000 + tick`. Prevents re-toggling a cell when the finger
  // dwells. Null when not painting.
  Set<int>? _paintBrushedCells;
  // Delete brush — note ids removed during the active drag. Null when not
  // deleting.
  Set<String>? _deleteBrushedNoteIds;

  @override
  void initState() {
    super.initState();
    // Synchronize scroll positions
    _vScroll.addListener(_syncVertical);
    _hScroll.addListener(_syncHorizontal);
    if (widget.revealFirstNote) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_vScroll.hasClients || !_hScroll.hasClients) return;
        final state = ref.read(pianoRollProvider);
        if (state.notes.isEmpty) return;
        final first = state.notes.reduce(
          (a, b) => a.startTick <= b.startTick ? a : b,
        );
        final rect = _noteRect(first, state);
        _vScroll.jumpTo(
          (rect.center.dy - _vScroll.position.viewportDimension / 2).clamp(
            0.0,
            _vScroll.position.maxScrollExtent,
          ),
        );
        _hScroll.jumpTo(
          (rect.left - _cellW).clamp(0.0, _hScroll.position.maxScrollExtent),
        );
      });
    }
  }

  void _syncVertical() {
    if (_sidebarVScroll.hasClients &&
        _sidebarVScroll.offset != _vScroll.offset) {
      _sidebarVScroll.jumpTo(_vScroll.offset);
    }
  }

  void _syncHorizontal() {
    if (_rulerHScroll.hasClients && _rulerHScroll.offset != _hScroll.offset) {
      _rulerHScroll.jumpTo(_hScroll.offset);
    }
  }

  @override
  void dispose() {
    _longPressTimer?.cancel();
    _emptyTapTimer?.cancel();
    _focusNode.dispose();
    _vScroll.removeListener(_syncVertical);
    _hScroll.removeListener(_syncHorizontal);
    _hScroll.dispose();
    _vScroll.dispose();
    _sidebarVScroll.dispose();
    _rulerHScroll.dispose();
    super.dispose();
  }

  // ── Hit Testing ─────────────────────────────────────────────────────────

  PianoRollNote? _hitTestNote(Offset pos, PianoRollState state) {
    for (final note in state.notes.reversed) {
      if (note.midiNote < state.pitchRangeStart ||
          note.midiNote > state.pitchRangeEnd) {
        continue;
      }
      final rowIdx = state.pitchRangeEnd - note.midiNote;
      final x = note.startTick * _cellW;
      final y = rowIdx * _rowH;
      final w = note.durationTicks * _cellW;
      final rect = Rect.fromLTWH(x, y, w, _rowH);
      if (rect.contains(pos)) return note;
    }
    return null;
  }

  bool _isResizeHit(Offset pos, PianoRollNote note, PianoRollState state) {
    final x = note.startTick * _cellW;
    final w = note.durationTicks * _cellW;
    return pos.dx > x + w - 16;
  }

  ({int tick, int midi}) _posToTickMidi(Offset pos, PianoRollState state) {
    final tick = (pos.dx / _cellW).floor();
    final rowIdx = (pos.dy / _rowH).floor();
    final midi = state.pitchRangeEnd - rowIdx;
    return (tick: tick, midi: midi);
  }

  Rect _noteRect(PianoRollNote note, PianoRollState state) {
    final rowIdx = state.pitchRangeEnd - note.midiNote;
    return Rect.fromLTWH(
      note.startTick * _cellW + 1,
      rowIdx * _rowH + 1,
      note.durationTicks * _cellW - 2,
      _rowH - 2,
    );
  }

  Rect _marqueeFromPoints(Offset a, Offset b) => Rect.fromPoints(a, b);

  Set<String> _intersectedNoteIds(Rect marquee, PianoRollState state) => {
    for (final note in state.notes)
      if (_noteRect(note, state).overlaps(marquee)) note.id,
  };

  // ── Paint / Delete brush helpers ─────────────────────────────────────────

  /// Paints (= inserts) a note at the snap-aligned cell under [pos] if no
  /// note already occupies that exact (midi, snappedTick). Records the cell
  /// in [_paintBrushedCells] so the same cell is not re-painted while the
  /// finger dwells. No-op outside the timeline / pitch window.
  void _paintAt(Offset pos, PianoRollState state) {
    final brushed = _paintBrushedCells;
    if (brushed == null) return;
    final coord = _posToTickMidi(pos, state);
    final maxTick = rules.totalTicks(
      state.config.timeSignature,
      state.config.totalMeasures,
    );
    if (coord.tick < 0 || coord.tick >= maxTick) return;
    if (coord.midi < state.pitchRangeStart ||
        coord.midi > state.pitchRangeEnd) {
      return;
    }
    final snapped = _snapToBeat(coord.tick, state.snapTicks);
    final key = coord.midi * 10000 + snapped;
    if (brushed.contains(key)) return;
    brushed.add(key);
    // Skip the cell if a note is already anchored there — paint never
    // removes; that's what the Delete tool is for.
    final exists = state.notes.any(
      (n) => n.midiNote == coord.midi && n.startTick == snapped,
    );
    if (exists) return;
    ref
        .read(pianoRollProvider.notifier)
        .addNote(coord.midi, snapped, state.snapTicks);
    NotePlayer.instance.previewTimbre(
      ref.read(pianoRollProvider).sound,
      coord.midi,
      volume: ref.read(settingsProvider).noteVolume,
    );
  }

  /// Removes the note under [pos] (if any) unless it was already removed
  /// during this drag. Tracks removed ids in [_deleteBrushedNoteIds].
  void _deleteAt(Offset pos, PianoRollState state) {
    final brushed = _deleteBrushedNoteIds;
    if (brushed == null) return;
    final hit = _hitTestNote(pos, state);
    if (hit == null || brushed.contains(hit.id)) return;
    brushed.add(hit.id);
    ref.read(pianoRollProvider.notifier).removeNote(hit.id);
  }

  // ── Beat-grid snapping ────────────────────────────────────────────────

  int _snapToBeat(int tick, int beatTicks) =>
      ((tick / beatTicks).round() * beatTicks).clamp(0, 1 << 20);

  // ── Gesture Handlers ──────────────────────────────────────────────────

  void _onRulerTap(TapUpDetails details, PianoRollState state) {
    final tick = ((details.localPosition.dx + _rulerHScroll.offset) / _cellW)
        .floor();
    final maxTick = rules.totalTicks(
      state.config.timeSignature,
      state.config.totalMeasures,
    );
    if (tick >= 0 && tick < maxTick) {
      ref.read(pianoRollProvider.notifier).selectColumn(tick);
      HapticFeedback.selectionClick();
    }
  }

  void _onRulerDragStart(DragStartDetails details) {
    _rulerDragging = true;
  }

  void _onRulerDragUpdate(DragUpdateDetails details, PianoRollState state) {
    if (!_rulerDragging) return;
    final absX = details.localPosition.dx;
    final tick = ((absX + _rulerHScroll.offset) / _cellW).floor();
    final maxTick = rules.totalTicks(
      state.config.timeSignature,
      state.config.totalMeasures,
    );
    if (tick >= 0 && tick < maxTick) {
      ref.read(pianoRollProvider.notifier).selectColumn(tick);
    }
  }

  void _onRulerDragEnd(DragEndDetails details) {
    _rulerDragging = false;
    HapticFeedback.selectionClick();
  }

  // ── Keyboard shortcuts ──────────────────────────────────────────────

  void _togglePlayback() {
    final playbackState = ref.read(pianoRollPlaybackProvider);
    if (playbackState.status == PianoRollPlaybackStatus.playing) {
      ref.read(pianoRollPlaybackProvider.notifier).stopPlayback();
    } else {
      ref.read(pianoRollPlaybackProvider.notifier).startPlayback();
    }
  }

  void _deleteSelectedNotes() {
    final state = ref.read(pianoRollProvider);
    if (state.selectedNoteIds.isEmpty) return;
    ref.read(pianoRollProvider.notifier).deleteSelectedNotes();
    HapticFeedback.mediumImpact();
  }

  // ── Wheel zoom (desktop / web) ────────────────────────────────────────

  void _onPointerSignal(PointerSignalEvent event, PianoRollState state) {
    if (event is! PointerScrollEvent) return;
    final keys = HardwareKeyboard.instance.logicalKeysPressed;
    final isCtrl =
        keys.contains(LogicalKeyboardKey.control) ||
        keys.contains(LogicalKeyboardKey.meta);
    final isAlt = keys.contains(LogicalKeyboardKey.alt);
    final delta = event.scrollDelta.dy;

    if (isCtrl && mounted) {
      setState(() {
        _cellW = (_cellW + delta * 0.5).clamp(10.0, 80.0);
      });
    }
    if (isAlt && mounted) {
      setState(() {
        _rowH = (_rowH + delta * 0.5).clamp(10.0, 40.0);
      });
    }
  }

  // ── Raw pointer handlers (bypasses gesture arena — reliable on iOS) ──────

  void _onPointerDown(PointerDownEvent event, PianoRollState state) {
    if (!isPrimaryPointerButton(event)) return;
    _pointers[event.pointer] = event.localPosition;

    if (state.activeTool == PianoRollTool.select && _pointers.length < 2) {
      _pinching = false;
      _longPressTimer?.cancel();
      _dragMode = _DragMode.marqueeSelect;
      _dragNoteId = null;
      _multiDragOriginals = {};
      _multiResizeOriginalDurations = {};
      _movedBeyondSlop = false;
      _marqueeStart = _localToGrid(event.localPosition);
      _marqueeCurrent = _marqueeStart;
      _marqueeRect = Rect.fromPoints(_marqueeStart!, _marqueeCurrent!);
      _marqueePreviewIds = const <String>{};
      return;
    }

    if (_pointers.length >= 2) {
      // Second finger down — switch to pinch-zoom mode.
      _pinching = true;
      _longPressTimer?.cancel();
      _dragMode = _DragMode.none;
      _dragNoteId = null;
      _multiDragOriginals = {};
      _multiResizeOriginalDurations = {};
      _movedBeyondSlop = false;
      final positions = _pointers.values.toList();
      _pinchInitHDist = max(1.0, (positions[0].dx - positions[1].dx).abs());
      _pinchInitVDist = max(1.0, (positions[0].dy - positions[1].dy).abs());
      _pinchInitCellW = _cellW;
      _pinchInitRowH = _rowH;
      return;
    }

    // Single-touch — existing logic.
    _pinching = false;
    final pos = _localToGrid(event.localPosition);
    final hit = _hitTestNote(pos, state);
    _totalPointerDelta = Offset.zero;
    _movedBeyondSlop = false;
    _longPressConsumed = false;

    // ── Paint / Delete brush tools ────────────────────────────────────────
    // These act immediately on pointer-down and continue painting/deleting
    // as the finger drags. No long-press, no multi-select, no scroll-on-drag.
    if (state.activeTool == PianoRollTool.paint) {
      _paintBrushedCells = <int>{};
      _deleteBrushedNoteIds = null;
      _dragMode = _DragMode.paintBrush;
      _dragNoteId = null;
      _paintAt(pos, state);
      HapticFeedback.selectionClick();
      return;
    }
    if (state.activeTool == PianoRollTool.delete) {
      _deleteBrushedNoteIds = <String>{};
      _paintBrushedCells = null;
      _dragMode = _DragMode.deleteBrush;
      _dragNoteId = null;
      if (hit != null) {
        _deleteAt(pos, state);
        HapticFeedback.selectionClick();
      }
      return;
    }

    if (hit != null) {
      _dragNoteId = hit.id;
      if (state.activeTool == PianoRollTool.scissors) {
        // Scissors mode: arm long-press delete only, no move/resize drag.
        _dragMode = _DragMode.none;
      } else {
        final coord = _posToTickMidi(pos, state);
        _dragStartMidi = coord.midi;
        _noteOriginalStartTick = hit.startTick;
        _noteOriginalMidi = hit.midiNote;
        _grabOffsetTicks = coord.tick - hit.startTick;
        _dragMode = _isResizeHit(pos, hit, state)
            ? _DragMode.resizeNote
            : _DragMode.moveNote;
        if (state.selectedNoteIds.contains(hit.id) &&
            state.selectedNoteIds.length > 1) {
          if (_dragMode == _DragMode.moveNote) {
            _multiDragOriginals = {
              for (final n in state.notes)
                if (state.selectedNoteIds.contains(n.id))
                  n.id: (startTick: n.startTick, midiNote: n.midiNote),
            };
            _multiResizeOriginalDurations = {};
          } else if (_dragMode == _DragMode.resizeNote) {
            _multiResizeOriginalDurations = {
              for (final n in state.notes)
                if (state.selectedNoteIds.contains(n.id)) n.id: n.durationTicks,
            };
            _multiDragOriginals = {};
          }
        } else {
          _multiDragOriginals = {};
          _multiResizeOriginalDurations = {};
        }
      }
      _longPressTimer?.cancel();
      _longPressTimer = Timer(const Duration(milliseconds: 500), () {
        if (!_movedBeyondSlop && _dragNoteId != null) {
          ref.read(pianoRollProvider.notifier).removeNote(_dragNoteId!);
          HapticFeedback.mediumImpact();
          _dragNoteId = null;
          _dragMode = _DragMode.none;
          _longPressConsumed = true;
        }
      });
    } else {
      _dragMode = _DragMode.none;
      _dragNoteId = null;
      _multiDragOriginals = {};
      _multiResizeOriginalDurations = {};
    }
  }

  void _onPointerMove(PointerMoveEvent event, PianoRollState state) {
    if (!_pointers.containsKey(event.pointer)) return;
    if (!isPrimaryPointerButton(event)) return;
    _pointers[event.pointer] = event.localPosition;

    if (_pinching && _pointers.length >= 2) {
      // Pinch-zoom: scale cellW horizontally, rowH vertically.
      final positions = _pointers.values.toList();
      final hDist = max(1.0, (positions[0].dx - positions[1].dx).abs());
      final vDist = max(1.0, (positions[0].dy - positions[1].dy).abs());
      if (!mounted) return;
      setState(() {
        _cellW = (_pinchInitCellW * (hDist / _pinchInitHDist)).clamp(
          10.0,
          80.0,
        );
        _rowH = (_pinchInitRowH * (vDist / _pinchInitVDist)).clamp(10.0, 40.0);
      });
      return;
    }

    _totalPointerDelta += event.delta;

    if (_dragMode == _DragMode.marqueeSelect) {
      // The shared slop gate below is skipped in marquee mode, so gate the
      // drag distinction here: a tap-select on pointer-up is only valid for
      // gestures that never left the 8 px slop radius.
      if (!_movedBeyondSlop && _totalPointerDelta.distance > 8.0) {
        _movedBeyondSlop = true;
      }
      final gridPos = _localToGrid(event.localPosition);
      final rect = _marqueeFromPoints(_marqueeStart!, gridPos);
      setState(() {
        _marqueeCurrent = gridPos;
        _marqueeRect = rect;
        _marqueePreviewIds = _intersectedNoteIds(rect, state);
      });
      return;
    }

    // Paint / Delete brushes respond on every move regardless of slop —
    // they're "continuous" tools, not move-or-tap.
    if (_dragMode == _DragMode.paintBrush) {
      _paintAt(_localToGrid(event.localPosition), state);
      return;
    }
    if (_dragMode == _DragMode.deleteBrush) {
      _deleteAt(_localToGrid(event.localPosition), state);
      return;
    }

    if (!_movedBeyondSlop && _totalPointerDelta.distance > 8.0) {
      _movedBeyondSlop = true;
      _longPressTimer?.cancel();
      if (_dragNoteId != null &&
          state.activeTool != PianoRollTool.scissors &&
          _multiDragOriginals.isEmpty &&
          _multiResizeOriginalDurations.isEmpty) {
        ref.read(pianoRollProvider.notifier).selectNote(_dragNoteId!);
      }
    }
    if (!_movedBeyondSlop) return;

    if (_dragMode == _DragMode.none) {
      _manualScroll(event.delta);
      return;
    }
    if (_dragNoteId == null) return;
    final notifier = ref.read(pianoRollProvider.notifier);
    final pos = _localToGrid(event.localPosition);
    final coord = _posToTickMidi(pos, state);

    if (_dragMode == _DragMode.moveNote) {
      final rawStart = (pos.dx / _cellW).floor() - _grabOffsetTicks;
      final snappedStart = _snapToBeat(rawStart, state.snapTicks);
      final midiDelta = coord.midi - _dragStartMidi;
      if (_multiDragOriginals.isNotEmpty) {
        final tickDelta = snappedStart - _noteOriginalStartTick;
        notifier.moveNotesBatch([
          for (final e in _multiDragOriginals.entries)
            (
              id: e.key,
              startTick: e.value.startTick + tickDelta,
              midiNote: e.value.midiNote + midiDelta,
            ),
        ]);
      } else {
        notifier.moveNote(
          _dragNoteId!,
          snappedStart,
          _noteOriginalMidi + midiDelta,
        );
      }
    } else if (_dragMode == _DragMode.resizeNote) {
      final cursorTick = (pos.dx / _cellW).floor();
      final newDuration = max(1, cursorTick - _noteOriginalStartTick + 1);
      if (_multiResizeOriginalDurations.length > 1 &&
          _multiResizeOriginalDurations.containsKey(_dragNoteId)) {
        final anchorOriginal = _multiResizeOriginalDurations[_dragNoteId!]!;
        final durationDelta = newDuration - anchorOriginal;
        notifier.resizeNotesBatch([
          for (final entry in _multiResizeOriginalDurations.entries)
            (id: entry.key, durationTicks: max(1, entry.value + durationDelta)),
        ]);
      } else {
        notifier.resizeNote(_dragNoteId!, newDuration);
      }
    }
  }

  /// Handles a stationary tap on a note for `draw` / `select`: auditions the
  /// pitch, solo-selects or refines the selection via the 300 ms double-tap
  /// window, and anchors the detection column to the note's start tick.
  void _handleNoteTap(PianoRollNote hit, PianoRollState state) {
    NotePlayer.instance.previewTimbre(
      ref.read(pianoRollProvider).sound,
      hit.midiNote,
      volume: ref.read(settingsProvider).noteVolume,
    );
    final now = DateTime.now();
    final isDoubleTap =
        _lastTapNoteId == hit.id &&
        _lastTapTime != null &&
        now.difference(_lastTapTime!).inMilliseconds < 300;
    final notifier = ref.read(pianoRollProvider.notifier);
    if (isDoubleTap) {
      // Restore the selection that existed before the first tap,
      // then toggle this note in/out of it.
      final toggled = _preTapSelection.contains(hit.id)
          ? _preTapSelection.difference({hit.id})
          : {..._preTapSelection, hit.id};
      notifier.setSelection(toggled.isEmpty ? {hit.id} : toggled);
      notifier.selectColumn(hit.startTick);
      HapticFeedback.mediumImpact();
      _lastTapTime = null;
      _lastTapNoteId = null;
    } else {
      _preTapSelection = state.selectedNoteIds;
      final isAlreadySolo =
          state.selectedNoteIds.length == 1 &&
          state.selectedNoteIds.contains(hit.id);
      notifier.selectNote(isAlreadySolo ? null : hit.id);
      notifier.selectColumn(hit.startTick);
      HapticFeedback.selectionClick();
      _lastTapTime = now;
      _lastTapNoteId = hit.id;
    }
  }

  void _onPointerUp(PointerUpEvent event, PianoRollState state) {
    if (!_pointers.containsKey(event.pointer)) return;
    final wasPinching = _pinching;
    _pointers.remove(event.pointer);
    _longPressTimer?.cancel();

    if (_dragMode == _DragMode.marqueeSelect) {
      if (!_movedBeyondSlop) {
        final hit = _hitTestNote(_localToGrid(event.localPosition), state);
        if (hit != null) {
          _handleNoteTap(hit, state);
          setState(() {
            _marqueeStart = null;
            _marqueeCurrent = null;
            _marqueeRect = null;
            _marqueePreviewIds = const <String>{};
          });
          _dragMode = _DragMode.none;
          _movedBeyondSlop = false;
          _totalPointerDelta = Offset.zero;
          return;
        }
      }
      ref.read(pianoRollProvider.notifier).setSelection(_marqueePreviewIds);
      HapticFeedback.selectionClick();
      setState(() {
        _marqueeStart = null;
        _marqueeCurrent = null;
        _marqueeRect = null;
        _marqueePreviewIds = const <String>{};
      });
      _dragMode = _DragMode.none;
      _movedBeyondSlop = false;
      _totalPointerDelta = Offset.zero;
      return;
    }

    if (wasPinching) {
      if (_pointers.isEmpty) _pinching = false;
      // Don't fire tap after a pinch gesture.
      _dragMode = _DragMode.none;
      _dragNoteId = null;
      _multiDragOriginals = {};
      _multiResizeOriginalDurations = {};
      _movedBeyondSlop = false;
      _totalPointerDelta = Offset.zero;
      return;
    }
    // Paint/Delete brushes already acted on down/move — finalise and skip
    // the tap-handling branch below.
    if (_dragMode == _DragMode.paintBrush ||
        _dragMode == _DragMode.deleteBrush) {
      _paintBrushedCells = null;
      _deleteBrushedNoteIds = null;
      _dragMode = _DragMode.none;
      _dragNoteId = null;
      _multiDragOriginals = {};
      _multiResizeOriginalDurations = {};
      _movedBeyondSlop = false;
      _totalPointerDelta = Offset.zero;
      return;
    }

    if (!_movedBeyondSlop && !_longPressConsumed) {
      final pos = _localToGrid(event.localPosition);
      final hit = _hitTestNote(pos, state);
      final notifier = ref.read(pianoRollProvider.notifier);
      if (hit != null) {
        if (state.activeTool == PianoRollTool.scissors) {
          final coord = _posToTickMidi(pos, state);
          if (state.selectedNoteIds.length > 1 &&
              state.selectedNoteIds.contains(hit.id)) {
            notifier.splitSelectedNotesAtTick(coord.tick);
          } else {
            notifier.splitNote(hit.id, coord.tick);
          }
          HapticFeedback.lightImpact();
        } else {
          _handleNoteTap(hit, state);
        }
      } else {
        if (state.activeTool != PianoRollTool.scissors) {
          final coord = _posToTickMidi(pos, state);
          final maxTick = rules.totalTicks(
            state.config.timeSignature,
            state.config.totalMeasures,
          );
          if (coord.tick >= 0 &&
              coord.tick < maxTick &&
              coord.midi >= state.pitchRangeStart &&
              coord.midi <= state.pitchRangeEnd) {
            NotePlayer.instance.previewTimbre(
              ref.read(pianoRollProvider).sound,
              coord.midi,
              volume: ref.read(settingsProvider).noteVolume,
            );
            // Double-tap detection on empty cell for snap-length insertion.
            final isDoubleTap =
                _pendingEmptyTick == coord.tick &&
                _pendingEmptyMidi == coord.midi;
            if (isDoubleTap) {
              // Cancel the deferred 1-tick creation and create snap-tick.
              _emptyTapTimer?.cancel();
              _emptyTapTimer = null;
              _pendingEmptyTick = null;
              _pendingEmptyMidi = null;
              notifier.toggleCellNote(coord.midi, coord.tick, state.snapTicks);
              HapticFeedback.mediumImpact();
            } else {
              // Cancel any previous pending tap, then start deferred timer.
              _emptyTapTimer?.cancel();
              _pendingEmptyTick = coord.tick;
              _pendingEmptyMidi = coord.midi;
              _emptyTapTimer = Timer(const Duration(milliseconds: 300), () {
                if (!mounted) return;
                ref
                    .read(pianoRollProvider.notifier)
                    .toggleCellNote(coord.midi, coord.tick, 1);
                _pendingEmptyTick = null;
                _pendingEmptyMidi = null;
              });
              HapticFeedback.lightImpact();
            }
            notifier.selectColumn(coord.tick);
          }
        }
      }
    } else if (_dragMode != _DragMode.none) {
      HapticFeedback.lightImpact();
    }
    _dragMode = _DragMode.none;
    _dragNoteId = null;
    _multiDragOriginals = {};
    _multiResizeOriginalDurations = {};
    _movedBeyondSlop = false;
    _totalPointerDelta = Offset.zero;
  }

  void _onPointerCancel(PointerCancelEvent event) {
    if (!_pointers.containsKey(event.pointer)) return;
    _pointers.remove(event.pointer);
    _longPressTimer?.cancel();
    _dragMode = _DragMode.none;
    _dragNoteId = null;
    _multiDragOriginals = {};
    _multiResizeOriginalDurations = {};
    _pinching = false;
    _movedBeyondSlop = false;
    _longPressConsumed = false;
    _totalPointerDelta = Offset.zero;
    if (!mounted) return;
    setState(() {
      _marqueeStart = null;
      _marqueeCurrent = null;
      _marqueeRect = null;
      _marqueePreviewIds = const <String>{};
      _paintBrushedCells = null;
      _deleteBrushedNoteIds = null;
    });
  }

  void _manualScroll(Offset delta) {
    if (_hScroll.hasClients) {
      final newH = (_hScroll.offset - delta.dx).clamp(
        0.0,
        _hScroll.position.maxScrollExtent,
      );
      _hScroll.jumpTo(newH);
    }
    if (_vScroll.hasClients) {
      final newV = (_vScroll.offset - delta.dy).clamp(
        0.0,
        _vScroll.position.maxScrollExtent,
      );
      _vScroll.jumpTo(newV);
    }
  }

  void _onHover(PointerHoverEvent event, PianoRollState state) {
    if (state.activeTool == PianoRollTool.select) {
      if (_cursor != SystemMouseCursors.precise && mounted) {
        setState(() => _cursor = SystemMouseCursors.precise);
      }
      return;
    }
    final pos = _localToGrid(event.localPosition);
    final hit = _hitTestNote(pos, state);
    final tool = state.activeTool;
    final isScissors = tool == PianoRollTool.scissors;
    final SystemMouseCursor next;
    if (tool == PianoRollTool.paint) {
      next = SystemMouseCursors.precise;
    } else if (tool == PianoRollTool.delete) {
      next = hit != null
          ? SystemMouseCursors.precise
          : SystemMouseCursors.forbidden;
    } else if (hit == null) {
      next = SystemMouseCursors.basic;
    } else if (isScissors) {
      next = SystemMouseCursors.precise;
    } else {
      next = _isResizeHit(pos, hit, state)
          ? SystemMouseCursors.resizeRight
          : SystemMouseCursors.move;
    }
    final newScissorX = (isScissors && hit != null) ? pos.dx : null;
    if ((next != _cursor || newScissorX != _scissorsCursorX) && mounted) {
      setState(() {
        _cursor = next;
        _scissorsCursorX = newScissorX;
      });
    }
  }

  Offset _localToGrid(Offset local) {
    // GestureDetector is placed after the sidebar and below the ruler,
    // so localPosition is already relative to the grid area.
    return Offset(local.dx + _hScroll.offset, local.dy + _vScroll.offset);
  }

  void _revealAddedNotes(List<PianoRollNote> previous, PianoRollState state) {
    if (_pointers.isNotEmpty) return;
    final oldIds = previous.map((note) => note.id).toSet();
    final added = state.notes
        .where((note) => !oldIds.contains(note.id))
        .toList();
    if (added.isEmpty) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _pointers.isNotEmpty || !_vScroll.hasClients) return;
      final highest = added.map((note) => note.midiNote).reduce(max);
      final lowest = added.map((note) => note.midiNote).reduce(min);
      final top = (state.pitchRangeEnd - highest) * _rowH;
      final bottom = (state.pitchRangeEnd - lowest + 1) * _rowH;
      final viewport = _vScroll.position.viewportDimension;
      var offset = _vScroll.offset;
      final margin = max(0.0, min(_rowH, (viewport - (bottom - top)) / 2));
      if (bottom > offset + viewport) offset = bottom - viewport + margin;
      if (top < offset + margin) offset = max(0, top - margin);
      _vScroll.jumpTo(offset.clamp(0.0, _vScroll.position.maxScrollExtent));
    });
  }

  @override
  Widget build(BuildContext context) {
    final palette = StudioPalette.of(context);
    final state = ref.watch(pianoRollProvider);
    ref.listen(pianoRollProvider.select((state) => state.notes), (previous, _) {
      if (palette.isStudio && previous != null) {
        _revealAddedNotes(previous, ref.read(pianoRollProvider));
      }
    });
    final spelling = ref.watch(
      settingsProvider.select((settings) => settings.noteSpelling),
    );
    final playbackTick = ref.watch(
      pianoRollPlaybackProvider.select((playbackState) {
        return playbackState.status == PianoRollPlaybackStatus.playing
            ? playbackState.currentTick
            : null;
      }),
    );
    ref.listen(
      pianoRollPlaybackProvider.select((playbackState) {
        return playbackState.status == PianoRollPlaybackStatus.playing
            ? playbackState.currentTick
            : null;
      }),
      (_, tick) {
        if (tick == null || !_hScroll.hasClients) return;
        final targetX = tick * _cellW + (_cellW / 2);
        final viewport = _hScroll.position.viewportDimension;
        final leftBound = _hScroll.offset + viewport * 0.2;
        final rightBound = _hScroll.offset + viewport * 0.8;

        if (targetX < leftBound || targetX > rightBound) {
          final nextOffset = (targetX - viewport * 0.4).clamp(
            0.0,
            _hScroll.position.maxScrollExtent,
          );
          _hScroll.jumpTo(nextOffset);
        }
      },
    );
    ref.listen(pianoRollScrollToTickProvider, (_, tick) {
      if (tick == null || !_hScroll.hasClients) return;
      final targetX = tick * _cellW;
      if (targetX >
          _hScroll.offset + (_hScroll.position.viewportDimension / 2)) {
        _hScroll.animateTo(
          (targetX - _hScroll.position.viewportDimension / 4).clamp(
            0.0,
            _hScroll.position.maxScrollExtent,
          ),
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOutCubic,
        );
      }
      ref.read(pianoRollScrollToTickProvider.notifier).state = null;
    });
    final rangeSize = state.pitchRangeEnd - state.pitchRangeStart + 1;
    final totalTicks = rules.totalTicks(
      state.config.timeSignature,
      state.config.totalMeasures,
    );
    final gridW = totalTicks * _cellW;
    final gridH = rangeSize * _rowH;

    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        LogicalKeySet(LogicalKeyboardKey.space): _togglePlayback,
        LogicalKeySet(LogicalKeyboardKey.delete): _deleteSelectedNotes,
        LogicalKeySet(LogicalKeyboardKey.backspace): _deleteSelectedNotes,
      },
      child: Focus(
        autofocus: true,
        focusNode: _focusNode,
        child: Container(
          decoration: BoxDecoration(
            color: palette.isStudio ? palette.surface : palette.glassBg,
            border: Border.all(color: palette.glassBorder, width: 0.5),
            borderRadius: BorderRadius.circular(palette.isStudio ? 8 : 16),
          ),
          clipBehavior: Clip.hardEdge,
          child: Column(
            children: [
              // ── Top row: corner + ruler ──
              SizedBox(
                height: _rulerHeight,
                child: Row(
                  children: [
                    // Corner
                    Container(width: _pitchLabelWidth, color: palette.surface),
                    // Ruler (synced horizontally) — tap/drag to select column
                    Expanded(
                      child: GestureDetector(
                        key: const ValueKey('piano-roll-ruler-drag-area'),
                        behavior: HitTestBehavior.opaque,
                        onTapUp: (d) => _onRulerTap(d, state),
                        onHorizontalDragStart: _onRulerDragStart,
                        onHorizontalDragUpdate: (d) =>
                            _onRulerDragUpdate(d, state),
                        onHorizontalDragEnd: _onRulerDragEnd,
                        child: SingleChildScrollView(
                          controller: _rulerHScroll,
                          scrollDirection: Axis.horizontal,
                          physics: const NeverScrollableScrollPhysics(),
                          child: CustomPaint(
                            key: const ValueKey('piano-roll-ruler-paint'),
                            size: Size(gridW, _rulerHeight),
                            painter: _RulerPainter(
                              palette: palette,
                              timeSig: state.config.timeSignature,
                              totalTicks: totalTicks,
                              cellW: _cellW,
                              selectedColumnTick: state.selectedColumnTick,
                              playbackTick: playbackTick,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              // ── Main area: sidebar + grid ──
              Expanded(
                child: Row(
                  crossAxisAlignment: palette.isStudio
                      ? CrossAxisAlignment.stretch
                      : CrossAxisAlignment.center,
                  children: [
                    // Pitch sidebar (synced vertically)
                    SizedBox(
                      width: _pitchLabelWidth,
                      child: SingleChildScrollView(
                        controller: _sidebarVScroll,
                        physics: const NeverScrollableScrollPhysics(),
                        child: CustomPaint(
                          size: Size(_pitchLabelWidth, gridH),
                          painter: _PitchSidebarPainter(
                            palette: palette,
                            rangeStart: state.pitchRangeStart,
                            rangeEnd: state.pitchRangeEnd,
                            rowH: _rowH,
                            spelling: spelling,
                          ),
                        ),
                      ),
                    ),

                    // Grid — raw Listener bypasses gesture arena
                    Expanded(
                      child: MouseRegion(
                        cursor: _cursor,
                        onHover: (e) => _onHover(e, state),
                        onExit: (_) {
                          if (_scissorsCursorX != null && mounted) {
                            setState(() => _scissorsCursorX = null);
                          }
                        },
                        child: Stack(
                          children: [
                            Listener(
                              key: const ValueKey('piano-roll-grid-listener'),
                              behavior: HitTestBehavior.opaque,
                              onPointerDown: (e) => _onPointerDown(e, state),
                              onPointerMove: (e) => _onPointerMove(e, state),
                              onPointerUp: (e) => _onPointerUp(e, state),
                              onPointerCancel: _onPointerCancel,
                              onPointerSignal: (e) =>
                                  _onPointerSignal(e, state),
                              child: SingleChildScrollView(
                                controller: _vScroll,
                                physics: const NeverScrollableScrollPhysics(),
                                child: SingleChildScrollView(
                                  controller: _hScroll,
                                  scrollDirection: Axis.horizontal,
                                  physics: const NeverScrollableScrollPhysics(),
                                  child: RepaintBoundary(
                                    child: CustomPaint(
                                      key: const ValueKey(
                                        'piano-roll-grid-paint',
                                      ),
                                      size: Size(gridW, gridH),
                                      painter: _GridPainter(
                                        palette: palette,
                                        state: state,
                                        totalTicks: totalTicks,
                                        timeSig: state.config.timeSignature,
                                        cellW: _cellW,
                                        rowH: _rowH,
                                        playbackTick: playbackTick,
                                        scissorsCursorX: _scissorsCursorX,
                                        previewSelectedNoteIds:
                                            _marqueePreviewIds,
                                        spelling: spelling,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            if (_marqueeRect != null)
                              Positioned(
                                key: const ValueKey(
                                  'piano-roll-select-marquee',
                                ),
                                left: _marqueeRect!.left - _hScroll.offset,
                                top: _marqueeRect!.top - _vScroll.offset,
                                width: _marqueeRect!.width,
                                height: _marqueeRect!.height,
                                child: IgnorePointer(
                                  child: Semantics(
                                    label:
                                        '${_marqueePreviewIds.length} ${_marqueePreviewIds.length == 1 ? "note" : "notes"} selected',
                                    child: DecoratedBox(
                                      decoration: BoxDecoration(
                                        color: palette.sky.withValues(
                                          alpha: 0.12,
                                        ),
                                        border: Border.all(
                                          color: palette.sky.withValues(
                                            alpha: 0.85,
                                          ),
                                          width: 1.5,
                                        ),
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            if (state.selectedNoteIds.length > 1)
                              Positioned(
                                top: 8,
                                right: 8,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 8,
                                  ),
                                  decoration: BoxDecoration(
                                    color: palette.violet.withValues(
                                      alpha: 0.2,
                                    ),
                                    border: Border.all(
                                      color: palette.violet.withValues(
                                        alpha: 0.6,
                                      ),
                                      width: 1,
                                    ),
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        '${state.selectedNoteIds.length} selected',
                                        style: TextStyle(
                                          color: palette.violet,
                                          fontSize: 11,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      TextButton(
                                        onPressed: () {
                                          ref
                                              .read(pianoRollProvider.notifier)
                                              .clearSelection();
                                          HapticFeedback.selectionClick();
                                        },
                                        style: TextButton.styleFrom(
                                          minimumSize: const Size(64, 40),
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 10,
                                            vertical: 8,
                                          ),
                                        ),
                                        child: const Text(
                                          'Clear',
                                          style: TextStyle(fontSize: 11),
                                        ),
                                      ),
                                      TextButton(
                                        onPressed: () {
                                          _deleteSelectedNotes();
                                        },
                                        style: TextButton.styleFrom(
                                          minimumSize: const Size(64, 40),
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 10,
                                            vertical: 8,
                                          ),
                                        ),
                                        child: const Text(
                                          'Delete',
                                          style: TextStyle(fontSize: 11),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
