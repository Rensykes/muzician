/// GuitarFretboard – CustomPainter-driven fretboard rendering all note names
/// across 6 strings and up to 24 frets. Dimensions calculated mathematically.
library;

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/fretboard.dart';
import '../../schema/rules/fretboard_rules.dart';
import '../../models/save_system.dart';
import '../../store/fretboard_store.dart';
import '../../store/save_system_store.dart';
import '../../store/settings_store.dart';
import '../../theme/studio_theme.dart';
import '../../ui/core/out_of_key_dialog.dart';
import '../../ui/core/project_off_scale_dialog.dart';
import '../../utils/note_player.dart';
import '../../utils/note_utils.dart' as note_utils;
import '../../utils/pointer_buttons.dart';

// ─── Layout Constants ──────────────────────────────────────────────────────────

const double _labelW = 32;
const double _openColW = 52;
const double _nutW = 7;
const double _fretW = 66;
const double _stringH = 42;
const double _headerH = 30;
const double _vPad = 14;
const int _numStrings = 6;

/// Height the board needs to render every string without clipping: the
/// painter's intrinsic height (`_headerH + _numStrings * _stringH + _vPad`)
/// plus the glass-frame margin/padding and the horizontal scroll view's
/// vertical padding the host wraps it in. Pin the board to this so the low-E
/// row is always visible and the detection area takes the remaining space.
const double fretboardBoardHeight =
    _headerH + _numStrings * _stringH + _vPad + 32;

double _stringY(int idx) => _headerH + idx * _stringH + _stringH / 2;
double _noteX(int fret) {
  if (fret == 0) return _labelW + _openColW / 2;
  return _labelW + _openColW + _nutW + (fret - 1) * _fretW + _fretW / 2;
}

double _fretWireX(int fretIndex) {
  if (fretIndex == 0) return _labelW + _openColW;
  return _labelW + _openColW + _nutW + fretIndex * _fretW;
}

/// Returns the horizontal scroll offset that places [fret] at ~8 px from the
/// left viewport edge (accounting for the 16 px content padding).
double _scrollOffsetForFret(int fret) {
  if (fret <= 0) return 0;
  return _fretWireX(fret - 1) + 8.0;
}

/// Visual palette for the fretboard surface. Lets the V2 redesign trade
/// the traditional brown mahogany for a cool palette that fits the dark
/// glassmorphism theme.
enum FretboardPalette {
  /// Original mahogany — warm brown wood + gold strings.
  wood,

  /// Dark navy → indigo gradient, silver strings. Matches the V2 theme.
  midnight,

  /// Neutral graphite gradient with silver strings.
  graphite,
}

/// A read-only marker for a note owned by another feature, such as Writer.
class FretboardOverlayNote {
  final int midiNote;
  final int stringIndex;
  final int fret;

  const FretboardOverlayNote({
    required this.midiNote,
    required this.stringIndex,
    required this.fret,
  });
}

class _PaletteSpec {
  final Color boardDark;
  final Color boardMid;
  final Color stringBase;
  const _PaletteSpec({
    required this.boardDark,
    required this.boardMid,
    required this.stringBase,
  });

  static const _all = <FretboardPalette, _PaletteSpec>{
    FretboardPalette.wood: _PaletteSpec(
      boardDark: Color(0xFF1A0D00),
      boardMid: Color(0xFF3D1F00),
      stringBase: Color(0xFFC8A050),
    ),
    FretboardPalette.midnight: _PaletteSpec(
      boardDark: Color(0xFF0A1024),
      boardMid: Color(0xFF1A1F3A),
      stringBase: Color(0xFFB8C2D6),
    ),
    FretboardPalette.graphite: _PaletteSpec(
      boardDark: Color(0xFF11141C),
      boardMid: Color(0xFF22293A),
      stringBase: Color(0xFFAFB7C2),
    ),
  };

  static _PaletteSpec of(FretboardPalette p) => _all[p]!;
}

class GuitarFretboard extends ConsumerStatefulWidget {
  /// When true, suppress the built-in input-mode + view-mode toolbars. The
  /// V2 shell renders an equivalent segmented control above the canvas.
  final bool hideToolbar;

  /// Color palette for the board surface and strings. Defaults to the
  /// original mahogany; the V2 mockup overrides with [FretboardPalette.midnight].
  final FretboardPalette palette;

  /// Replaces global selection appearance with [controlledNotes]. In this mode
  /// tapping cannot change the shared Fretboard selection.
  final bool controlledMode;
  final List<FretboardOverlayNote> controlledNotes;
  final int? selectableMidiNote;
  final ValueChanged<FretCoordinate>? onControlledPositionSelected;

  const GuitarFretboard({
    super.key,
    this.hideToolbar = false,
    this.palette = FretboardPalette.wood,
    this.controlledMode = false,
    this.controlledNotes = const [],
    this.selectableMidiNote,
    this.onControlledPositionSelected,
  });

  @override
  ConsumerState<GuitarFretboard> createState() => _GuitarFretboardState();
}

class _GuitarFretboardState extends ConsumerState<GuitarFretboard> {
  bool get _compact =>
      StudioPalette.of(context).isStudio &&
      widget.hideToolbar &&
      !widget.controlledMode;
  double _rowY(int index) => _compact ? 22 + index * 28 + 14 : _stringY(index);

  // Track pointer movement to distinguish tap from scroll-drag.
  Offset? _pointerDownLocal;
  static const _scrollThreshold = 6.0;

  final _scrollController = ScrollController();

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _animateToFret(int fret) {
    if (!_scrollController.hasClients) return;
    _scrollController.animateTo(
      _scrollOffsetForFret(fret)
          .clamp(0.0, _scrollController.position.maxScrollExtent),
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeInOut,
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(fretboardProvider);
    final spelling = ref.watch(
      settingsProvider.select((settings) => settings.noteSpelling),
    );
    final notifier = ref.read(fretboardProvider.notifier);
    final tuning = tunings[state.currentTuning]!;
    final cells = notifier.getFretCells();
    final numFrets = state.numFrets;
    final capo = state.capo;

    ref.listen(fretboardProvider.select((s) => s.capo), (_, next) {
      _animateToFret(next);
    });

    if (!widget.controlledMode) {
      ref.listen(scrollToFretProvider, (_, next) {
        if (next == null) return;
        _animateToFret(next);
        ref.read(scrollToFretProvider.notifier).state = null;
      });
    }

    final svgWidth = _labelW + _openColW + _nutW + numFrets * _fretW + 12;
    final svgHeight = _compact
        ? 196.0
        : _headerH + _numStrings * _stringH + _vPad;

    return Column(
      children: [
        if (!widget.hideToolbar) ...[
          _InputModeBar(
            current: state.inputMode,
            onSelect: notifier.setInputMode,
          ),
          const SizedBox(height: 4),
          _ViewModeBar(current: state.viewMode, onSelect: notifier.setViewMode),
          const SizedBox(height: 4),
        ],
        Expanded(
          child: SingleChildScrollView(
            controller: _scrollController,
            scrollDirection: Axis.horizontal,
            padding: EdgeInsets.symmetric(
              horizontal: _compact ? 4 : 16,
              vertical: _compact ? 2 : 8,
            ),
            child: Listener(
              onPointerDown: (e) {
                if (!isPrimaryPointerButton(e)) return;
                _pointerDownLocal = e.localPosition;
              },
              onPointerUp: (e) {
                final down = _pointerDownLocal;
                if (down == null) return;
                final delta = (e.localPosition - down).distance;
                if (delta >= _scrollThreshold) return;
                if (widget.controlledMode) {
                  final callback = widget.onControlledPositionSelected;
                  if (callback != null) {
                    _handleControlledTap(
                      e.localPosition,
                      cells,
                      capo,
                      widget.selectableMidiNote,
                      callback,
                    );
                  }
                  return;
                }
                _handleTap(e.localPosition, cells, numFrets, capo, notifier);
              },
              onPointerCancel: (_) => _pointerDownLocal = null,
              child: CustomPaint(
                size: Size(svgWidth, svgHeight),
                painter: _FretboardPainter(
                  colors: StudioPalette.of(context),
                  compact: _compact,
                  tuning: tuning,
                  cells: cells,
                  numFrets: numFrets,
                  capo: capo,
                  highlightedNotes: widget.controlledMode
                      ? const []
                      : state.highlightedNotes,
                  selectedNotes: widget.controlledMode
                      ? const []
                      : state.selectedNotes,
                  selectedCells: widget.controlledMode
                      ? const []
                      : state.selectedCells,
                  viewMode: state.viewMode,
                  focusedNotes: widget.controlledMode
                      ? const {}
                      : state.focusedNotes,
                  palette: widget.palette,
                  controlledMode: widget.controlledMode,
                  controlledNotes: widget.controlledNotes,
                  selectableMidiNote: widget.selectableMidiNote,
                  spelling: spelling,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  void _handleControlledTap(
    Offset pos,
    List<List<FretCell>> cells,
    int capo,
    int? selectableMidiNote,
    ValueChanged<FretCoordinate> onSelected,
  ) {
    if (selectableMidiNote == null) return;
    const hitRadius = 18.0;
    for (final stringCells in cells) {
      for (final cell in stringCells) {
        if (cell.fret < capo || cell.midiNote != selectableMidiNote) continue;
        final dx = pos.dx - _noteX(cell.fret);
        final dy = pos.dy - _rowY(cell.stringIndex);
        if (_compact
            ? dx.abs() <= hitRadius && dy.abs() <= 14
            : math.sqrt(dx * dx + dy * dy) <= hitRadius) {
          onSelected(
            FretCoordinate(
              stringIndex: cell.stringIndex,
              fret: cell.fret,
              noteName: cell.noteName,
            ),
          );
          return;
        }
      }
    }
  }

  void _handleTap(
    Offset pos,
    List<List<FretCell>> cells,
    int numFrets,
    int capo,
    FretboardNotifier notifier,
  ) {
    const hitRadius = 18.0;
    for (final stringCells in cells) {
      for (final cell in stringCells) {
        if (capo > 0 && cell.fret < capo) continue;
        final cx = _noteX(cell.fret);
        final cy = _rowY(cell.stringIndex);
        final dx = pos.dx - cx;
        final dy = pos.dy - cy;
        if (_compact
            ? dx.abs() <= hitRadius && dy.abs() <= 14
            : math.sqrt(dx * dx + dy * dy) <= hitRadius) {
          final settings = ref.read(settingsProvider);
          NotePlayer.instance.previewGuitarNote(
            cell.midiNote,
            tone: settings.guitarTone,
            volume: settings.noteVolume,
          );
          _guardOutOfKey(
            noteName: cell.noteName,
            onConfirmed: () =>
                notifier.toggleCell(cell.stringIndex, cell.fret, cell.noteName),
            notifier: notifier,
          );
          return;
        }
      }
    }
  }

  Future<void> _guardOutOfKey({
    required String noteName,
    required VoidCallback onConfirmed,
    required FretboardNotifier notifier,
  }) async {
    final highlighted = ref.read(fretboardProvider).highlightedNotes;
    if (highlighted.isEmpty || highlighted.contains(noteName)) {
      onConfirmed();
      return;
    }

    final project = ref.read(selectedProjectProvider);
    if (project != null && project.kind == SaveFolderKind.project) {
      if (!mounted) return;
      final decision = await showStudioDialog<ProjectOffScaleDecision>(
        context: context,
        builder: (ctx) => ProjectOffScaleDialog(
          projectName: project.name,
          keyLabel: _keyLabelFor(
            project,
            ref.read(settingsProvider).noteSpelling,
          ),
          noteName: note_utils.formatRootChoiceLabel(
            noteName,
            spelling: ref.read(settingsProvider).noteSpelling,
          ),
        ),
      );
      if (decision != ProjectOffScaleDecision.switchToDump) return;
      final dumpId = ref.read(saveSystemProvider.notifier).ensureDumpFolder();
      ref.read(saveSystemProvider.notifier).selectProject(dumpId);
      notifier.setHighlightedNotes([]);
      onConfirmed();
      return;
    }

    final suppress = ref.read(settingsProvider).suppressOutOfKeyAlert;
    if (suppress) {
      notifier.setHighlightedNotes([]);
      onConfirmed();
      return;
    }

    if (!mounted) return;
    final result = await showStudioDialog<OutOfKeyResult>(
      context: context,
      builder: (ctx) => const OutOfKeyDialog(),
    );
    if (result == null) return; // user dismissed
    if (result.suppress) {
      await ref.read(settingsProvider.notifier).setSuppressOutOfKeyAlert(true);
    }
    notifier.setHighlightedNotes([]);
    onConfirmed();
  }

  String _keyLabelFor(SaveFolder project, note_utils.NoteSpelling spelling) {
    final cfg = project.projectConfig;
    if (cfg?.keyRootPc == null) return 'the project key';
    final root = note_utils.formatRootChoiceLabel(
      note_utils.chromaticNotes[cfg!.keyRootPc!],
      spelling: spelling,
    );
    final scale = cfg.keyScaleName ?? '';
    return '$root $scale'.trim();
  }
}

// ─── Input Mode Bar ───────────────────────────────────────────────────────────

class _InputModeBar extends StatelessWidget {
  final FretboardInputMode current;
  final void Function(FretboardInputMode) onSelect;

  const _InputModeBar({required this.current, required this.onSelect});

  static const _modes = [
    (FretboardInputMode.free, 'Free', 'Multiple notes per string'),
    (FretboardInputMode.chord, 'Chord', 'One note per string'),
  ];

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Row(
        children: _modes.map((m) {
          final active = current == m.$1;
          return Expanded(
            child: GestureDetector(
              onTap: () {
                onSelect(m.$1);
                HapticFeedback.lightImpact();
              },
              child: Container(
                margin: const EdgeInsets.symmetric(horizontal: 2),
                padding: const EdgeInsets.symmetric(vertical: 6),
                decoration: BoxDecoration(
                  color: active
                      ? StudioPalette.of(context).sky.withValues(alpha: 0.12)
                      : Colors.white.withValues(alpha: 0.03),
                  border: Border.all(
                    color: active
                        ? StudioPalette.of(context).sky.withValues(alpha: 0.4)
                        : Colors.white.withValues(alpha: 0.08),
                    width: 0.5,
                  ),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Column(
                  children: [
                    Text(
                      m.$2,
                      style: TextStyle(
                        color: active
                            ? StudioPalette.of(context).sky
                            : StudioPalette.of(context).textSecondary,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 1),
                    Text(
                      m.$3,
                      style: TextStyle(
                        color: active
                            ? StudioPalette.of(context).sky
                                  .withValues(alpha: 0.6)
                            : StudioPalette.of(context).textMuted,
                        fontSize: 8,
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }
}

// ─── View Mode Bar ─────────────────────────────────────────────────────────────

class _ViewModeBar extends StatelessWidget {
  final FretboardViewMode current;
  final void Function(FretboardViewMode) onSelect;

  const _ViewModeBar({required this.current, required this.onSelect});

  static const _modes = [
    (FretboardViewMode.exact, 'Full', 'All note labels'),
    (FretboardViewMode.exactFocus, 'Solo', 'Selected note labels'),
  ];

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Row(
        children: _modes.map((m) {
          final active = current == m.$1;
          return Expanded(
            child: GestureDetector(
              onTap: () {
                onSelect(m.$1);
                HapticFeedback.lightImpact();
              },
              child: Container(
                margin: const EdgeInsets.symmetric(horizontal: 2),
                padding: const EdgeInsets.symmetric(vertical: 6),
                decoration: BoxDecoration(
                  color: active
                      ? StudioPalette.of(context).sky.withValues(alpha: 0.12)
                      : Colors.white.withValues(alpha: 0.03),
                  border: Border.all(
                    color: active
                        ? StudioPalette.of(context).sky.withValues(alpha: 0.4)
                        : Colors.white.withValues(alpha: 0.08),
                    width: 0.5,
                  ),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Column(
                  children: [
                    Text(
                      m.$2,
                      style: TextStyle(
                        color: active
                            ? StudioPalette.of(context).sky
                            : StudioPalette.of(context).textSecondary,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 1),
                    Text(
                      m.$3,
                      style: TextStyle(
                        color: active
                            ? StudioPalette.of(context).sky
                                  .withValues(alpha: 0.6)
                            : StudioPalette.of(context).textMuted,
                        fontSize: 8,
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }
}

// ─── Painter ───────────────────────────────────────────────────────────────────

class _FretboardPainter extends CustomPainter {
  final StudioPalette colors;
  final bool compact;
  double get stringHeight => compact ? 28 : _stringH;
  double get headerHeight => compact ? 22 : _headerH;
  double _stringY(int index) =>
      headerHeight + index * stringHeight + stringHeight / 2;
  final Tuning tuning;
  final List<List<FretCell>> cells;
  final int numFrets;
  final int capo;
  final List<String> highlightedNotes;
  final List<String> selectedNotes;
  final List<FretCoordinate> selectedCells;
  final FretboardViewMode viewMode;
  final Set<String> focusedNotes;
  final bool controlledMode;
  final List<FretboardOverlayNote> controlledNotes;
  final int? selectableMidiNote;
  final note_utils.NoteSpelling spelling;

  final FretboardPalette palette;

  _FretboardPainter({
    required this.colors,
    this.compact = false,
    required this.tuning,
    required this.cells,
    required this.numFrets,
    required this.capo,
    required this.highlightedNotes,
    required this.selectedNotes,
    required this.selectedCells,
    required this.viewMode,
    this.focusedNotes = const {},
    this.palette = FretboardPalette.wood,
    this.controlledMode = false,
    this.controlledNotes = const [],
    this.selectableMidiNote,
    this.spelling = note_utils.NoteSpelling.sharps,
  });

  Color get _naturalColor => colors.isStudio ? colors.teal : colors.sky;
  Color get _accidentalColor => colors.purple;
  Color get _boardDark =>
      colors.isStudio && palette == FretboardPalette.graphite
      ? colors.surface
      : _PaletteSpec.of(palette).boardDark;
  Color get _boardMid => colors.isStudio && palette == FretboardPalette.graphite
      ? colors.dialogBg
      : _PaletteSpec.of(palette).boardMid;
  Color get _stringBase => _PaletteSpec.of(palette).stringBase;
  static const _fretWireColor = Color(0xFF9AA5AE);
  static const _nutColor = Color(0xFFE8E4D8);
  static const _markerFill = Color(0x1AFFFFFF);
  Color get _stringLabel => colors.textSecondary;
  Color get _fretNumber => colors.textMuted;
  static const _stringWidths = [0.8, 1.0, 1.3, 1.7, 2.1, 2.6];

  @override
  void paint(Canvas canvas, Size size) {
    _drawBoard(canvas, size);
    _drawFretWires(canvas);
    _drawCapo(canvas);
    _drawPositionMarkers(canvas);
    _drawStrings(canvas, size);
    _drawStringLabels(canvas);
    _drawFretNumbers(canvas);
    _drawNoteBubbles(canvas);
  }

  @override
  SemanticsBuilderCallback get semanticsBuilder =>
      (Size size) => [
        for (final stringCells in cells)
          for (final cell in stringCells)
            CustomPainterSemantics(
              rect: Rect.fromCircle(
                center: Offset(_noteX(cell.fret), _stringY(cell.stringIndex)),
                radius: 16,
              ),
              properties: SemanticsProperties(
                label:
                    '${note_utils.formatMidiNoteLabel(cell.midiNote, spelling: spelling)}, '
                    'string ${cell.stringIndex + 1}, fret ${cell.fret}',
                selected: selectedCells.any(
                  (selected) =>
                      selected.stringIndex == cell.stringIndex &&
                      selected.fret == cell.fret,
                ),
                textDirection: TextDirection.ltr,
              ),
            ),
      ];

  void _drawBoard(Canvas canvas, Size size) {
    final rect = Rect.fromLTWH(
      _labelW,
      headerHeight,
      size.width - _labelW,
      _numStrings * stringHeight,
    );
    final gradient = LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [_boardMid, _boardDark],
    );
    final paint = Paint()..shader = gradient.createShader(rect);
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, const Radius.circular(4)),
      paint,
    );
  }

  void _drawFretWires(Canvas canvas) {
    for (int i = 0; i <= numFrets; i++) {
      final x = _fretWireX(i);
      final isNut = i == 0;
      final paint = Paint()
        ..color = isNut ? _nutColor : _fretWireColor
        ..style = PaintingStyle.fill;
      canvas.drawRect(
        Rect.fromLTWH(
          x,
          headerHeight,
          isNut ? _nutW : 1.5,
          _numStrings * stringHeight,
        ),
        paint,
      );
    }
  }

  void _drawCapo(Canvas canvas) {
    if (capo <= 0) return;
    final x = _fretWireX(capo);
    // Glow
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(
          x - 3,
          headerHeight - 2,
          14,
          _numStrings * stringHeight + 4,
        ),
        const Radius.circular(4),
      ),
      Paint()..color = colors.orange.withValues(alpha: 0.18),
    );
    // Bar
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(
          x - 1,
          headerHeight,
          10,
          _numStrings * stringHeight.toDouble(),
        ),
        const Radius.circular(3),
      ),
      Paint()..color = colors.orange.withValues(alpha: 0.92),
    );
    // Label
    final tp = TextPainter(
      text: TextSpan(
        text: 'CAPO $capo',
        style: TextStyle(
          fontFamily: colors.fontFamily,
          color: colors.orange,
          fontSize: 8,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.5,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(
      canvas,
      Offset(x + 4 - tp.width / 2, headerHeight - 9 - tp.height),
    );
  }

  void _drawPositionMarkers(Canvas canvas) {
    final midY = headerHeight + (_numStrings * stringHeight) / 2;
    final paint = Paint()..color = _markerFill;
    for (final fret in positionMarkerFrets) {
      if (fret > numFrets) continue;
      final x = _noteX(fret);
      if (fret % doubleMarkerFret == 0) {
        canvas.drawCircle(Offset(x, midY - stringHeight * 1.5), 5, paint);
        canvas.drawCircle(Offset(x, midY + stringHeight * 1.5), 5, paint);
      } else {
        canvas.drawCircle(Offset(x, midY), 5, paint);
      }
    }
  }

  void _drawStrings(Canvas canvas, Size size) {
    for (int si = 0; si < tuning.strings.length; si++) {
      final y = _stringY(si);
      canvas.drawLine(
        Offset(_labelW, y),
        Offset(size.width - 6, y),
        Paint()
          ..color = _stringBase.withValues(alpha: 0.75)
          ..strokeWidth = _stringWidths[si],
      );
    }
  }

  void _drawStringLabels(Canvas canvas) {
    for (int si = 0; si < tuning.strings.length; si++) {
      final pitchClass = ((tuning.strings[si].midiNote % 12) + 12) % 12;
      final label = note_utils.formatRootChoiceLabel(
        note_utils.chromaticNotes[pitchClass],
        spelling: spelling,
      );
      final tp = TextPainter(
        text: TextSpan(
          text: label,
          style: TextStyle(
            fontFamily: colors.fontFamily,
            color: _stringLabel,
            fontSize: 11,
            fontWeight: FontWeight.w600,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(
        canvas,
        Offset(_labelW / 2 - tp.width / 2, _stringY(si) - tp.height / 2),
      );
    }
  }

  void _drawFretNumbers(Canvas canvas) {
    for (int fret = 0; fret <= numFrets; fret++) {
      if (colors.isStudio && capo > 0 && fret == capo) continue;
      final showLabel =
          colors.isStudio || fret == 0 || positionMarkerFrets.contains(fret);
      if (!showLabel) continue;
      final text = fret == 0 ? 'Open' : '$fret';
      final tp = TextPainter(
        text: TextSpan(
          text: text,
          style: TextStyle(
            fontFamily: colors.fontFamily,
            color: _fretNumber,
            fontSize: colors.isStudio ? 12 : 10,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(
        canvas,
        Offset(_noteX(fret) - tp.width / 2, headerHeight - 8 - tp.height),
      );
    }
  }

  void _drawNoteBubbles(Canvas canvas) {
    for (final stringCells in cells) {
      for (final cell in stringCells) {
        final cx = _noteX(cell.fret);
        final cy = _stringY(cell.stringIndex);
        final r = compact
            ? 10.5
            : cell.fret == 0
            ? 13.0
            : 15.0;
        final fs = colors.isStudio
            ? 11.0
            : cell.fret == 0
            ? 8.0
            : 9.0;
        final behindCapo = capo > 0 && cell.fret < capo;

        final isSelectedExact = selectedCells.any(
          (c) => c.stringIndex == cell.stringIndex && c.fret == cell.fret,
        );
        final isPatternPosition = controlledNotes.any(
          (note) =>
              note.stringIndex == cell.stringIndex &&
              note.fret == cell.fret &&
              note.midiNote == cell.midiNote,
        );
        final isSelectablePosition =
            selectableMidiNote == cell.midiNote && !behindCapo;
        final isSelected = isSelectedExact || isPatternPosition;

        // focusedNotes: pitch classes tapped in the detection panel.
        final isFocusedPitchClass = focusedNotes.contains(cell.noteName);

        // View alone controls label visibility, independently of input mode
        // and pitch-class focus. The board itself remains playable in Solo.
        if (!controlledMode &&
            viewMode == FretboardViewMode.exactFocus &&
            !isSelectedExact) {
          continue;
        }

        final isHighlighted =
            highlightedNotes.isNotEmpty &&
            highlightedNotes.contains(cell.noteName);
        final quiet =
            colors.isStudio &&
            !isSelected &&
            !isFocusedPitchClass &&
            !isSelectablePosition &&
            !isHighlighted;

        final baseColor = behindCapo
            ? colors.textMuted
            : (cell.isNatural ? _naturalColor : _accidentalColor);

        // Selected (exact tap): white fill, coloured stroke.
        // Focused pitch class (panel tap): coloured fill, white stroke.
        final Color bubbleFill;
        final Color bubbleStroke;
        final double strokeWidth;
        final Color textColor;
        if (quiet) {
          bubbleFill = colors.surface;
          bubbleStroke = Colors.transparent;
          strokeWidth = 0;
          textColor = colors.textSecondary;
        } else if (isPatternPosition) {
          bubbleFill = colors.emerald;
          bubbleStroke = Colors.white;
          strokeWidth = 2.5;
          textColor = colors.isStudio
              ? colors.onAccent
              : const Color(0xFF052E2B);
        } else if (isSelected) {
          bubbleFill = colors.isStudio ? colors.sky : Colors.white;
          bubbleStroke = colors.isStudio ? colors.sky : baseColor;
          strokeWidth = colors.isStudio ? 1.3 : 2.5;
          textColor = colors.isStudio ? colors.onAccent : baseColor;
        } else if (isSelectablePosition) {
          bubbleFill = baseColor;
          bubbleStroke = colors.sky;
          strokeWidth = 3;
          textColor = colors.isStudio ? colors.onAccent : Colors.white;
        } else if (isFocusedPitchClass) {
          bubbleFill = baseColor;
          bubbleStroke = Colors.white;
          strokeWidth = 2.0;
          textColor = colors.isStudio ? colors.onAccent : Colors.white;
        } else {
          bubbleFill = baseColor;
          bubbleStroke = cell.fret == 0
              ? const Color(0x40FFFFFF)
              : Colors.transparent;
          strokeWidth = cell.fret == 0 ? 1.0 : 0.0;
          textColor = colors.isStudio ? colors.onAccent : Colors.white;
        }

        final opacity = behindCapo
            ? 0.18
            : (isSelected || isSelectablePosition || isFocusedPitchClass)
            ? 1.0
            : controlledMode
            ? 0.48
            : focusedNotes.isNotEmpty
            ? 0.18
            : highlightedNotes.isEmpty
            ? 0.88
            : (isHighlighted ? 1.0 : 0.25);

        // Draw circle
        final fillPaint = Paint()
          ..color = quiet && !behindCapo
              ? bubbleFill
              : bubbleFill.withValues(alpha: 0.95 * opacity);
        canvas.drawCircle(Offset(cx, cy), r, fillPaint);

        if (strokeWidth > 0) {
          final strokePaint = Paint()
            ..color = bubbleStroke.withValues(alpha: opacity)
            ..style = PaintingStyle.stroke
            ..strokeWidth = strokeWidth;
          canvas.drawCircle(
            Offset(cx, cy),
            colors.isStudio && isSelectedExact ? r + 2.5 : r,
            strokePaint,
          );
        }

        // Draw text
        final tp = TextPainter(
          text: TextSpan(
            text: note_utils.formatRootChoiceLabel(
              cell.noteName,
              spelling: spelling,
            ),
            style: TextStyle(
              fontFamily: colors.fontFamily,
              color: textColor.withValues(
                alpha: quiet && !behindCapo
                    ? (focusedNotes.isEmpty && highlightedNotes.isEmpty
                          ? 1
                          : .65)
                    : opacity,
              ),
              fontSize: fs,
              fontWeight: quiet ? FontWeight.w500 : FontWeight.w700,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        tp.paint(canvas, Offset(cx - tp.width / 2, cy - tp.height / 2));
      }
    }
  }

  @override
  bool shouldRepaint(covariant _FretboardPainter old) =>
      old.colors != colors ||
      old.compact != compact ||
      old.numFrets != numFrets ||
      old.capo != capo ||
      old.tuning.name != tuning.name ||
      old.viewMode != viewMode ||
      old.palette != palette ||
      old.selectedNotes != selectedNotes ||
      old.selectedCells != selectedCells ||
      old.highlightedNotes != highlightedNotes ||
      old.focusedNotes != focusedNotes ||
      old.controlledMode != controlledMode ||
      old.spelling != spelling ||
      !_sameOverlayNotes(old.controlledNotes, controlledNotes) ||
      old.selectableMidiNote != selectableMidiNote;
}

bool _sameOverlayNotes(
  List<FretboardOverlayNote> left,
  List<FretboardOverlayNote> right,
) {
  if (identical(left, right)) return true;
  if (left.length != right.length) return false;
  for (var index = 0; index < left.length; index++) {
    final a = left[index];
    final b = right[index];
    if (a.midiNote != b.midiNote ||
        a.stringIndex != b.stringIndex ||
        a.fret != b.fret) {
      return false;
    }
  }
  return true;
}
