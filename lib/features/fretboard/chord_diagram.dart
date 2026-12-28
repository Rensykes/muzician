/// ChordDiagram – compact CustomPainter chord diagram showing 6 strings × 4 frets (more for a wider shape).
library;

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../models/fretboard.dart';
import '../../theme/studio_theme.dart';

const double _svgW = 80;
const double _svgH = 98;
const double _ml = 12;
const double _mr = 12;
const double _mt = 22;
const double _mb = 6;
const int _strings = 6;
const int _minSlots = 4;
final double _sg = (_svgW - _ml - _mr) / (_strings - 1);

double _colX(int col) => _ml + col * _sg;
int _stringToCol(int stringIndex) => _strings - 1 - stringIndex;

class ChordDiagram extends StatelessWidget {
  final ChordVoicing voicing;
  final String? rootNote;
  final List<String> openNotes;
  final bool isSelected;
  final VoidCallback onPress;

  /// Optional chord-degree label per string index (R, 3, ♭7…), drawn inside
  /// fretted dots and in place of the open-string mark.
  final List<String?>? labels;

  const ChordDiagram({
    super.key,
    required this.voicing,
    this.rootNote,
    required this.openNotes,
    required this.isSelected,
    required this.onPress,
    this.labels,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onPress,
      child: Container(
        width: _svgW,
        height: _svgH,
        margin: StudioPalette.of(context).isStudio
            ? null
            : const EdgeInsets.only(right: 8),
        decoration: StudioPalette.of(context).isStudio
            ? null
            : BoxDecoration(
                borderRadius: BorderRadius.circular(10),
                color: isSelected
                    ? StudioPalette.of(context).sky.withValues(alpha: 0.08)
                    : Colors.white.withValues(alpha: 0.04),
                border: Border.all(
                  color: isSelected
                      ? StudioPalette.of(context).sky.withValues(alpha: 0.5)
                      : Colors.white.withValues(alpha: 0.1),
                  width: isSelected ? 1.5 : 0.5,
                ),
              ),
        child: CustomPaint(
          size: const Size(_svgW, _svgH),
          painter: _ChordDiagramPainter(
            colors: StudioPalette.of(context),
            voicing: voicing,
            rootNote: rootNote,
            openNotes: openNotes,
            labels: labels,
          ),
        ),
      ),
    );
  }
}

class _ChordDiagramPainter extends CustomPainter {
  final StudioPalette colors;
  final ChordVoicing voicing;
  final String? rootNote;
  final List<String> openNotes;
  final List<String?>? labels;

  _ChordDiagramPainter({
    required this.colors,
    required this.voicing,
    this.rootNote,
    required this.openNotes,
    this.labels,
  });

  String? _labelFor(int stringIndex) {
    final values = labels;
    if (values == null || stringIndex >= values.length) return null;
    return values[stringIndex];
  }

  @override
  void paint(Canvas canvas, Size size) {
    // Border insets can make the paint bounds smaller than the nominal card.
    // Keep the strings centered within those actual bounds as well.
    canvas.save();
    canvas.translate((size.width - _svgW) / 2, (size.height - _svgH) / 2);
    final displayBase = voicing.baseFret < 1 ? 1 : voicing.baseFret;
    final isOpen = voicing.baseFret <= 1;
    // Four frets, or as many as a wider shape needs to show every note.
    final slots = voicing.positions.fold(
      _minSlots,
      (most, fret) => math.max(most, (fret ?? 0) - displayBase + 1),
    );
    final fg = (_svgH - _mt - _mb) / slots;
    double wireY(int slot) => _mt + slot * fg;

    // Fret label
    if (!isOpen) {
      final tp = TextPainter(
        text: TextSpan(
          text: '$displayBase',
          style: TextStyle(
            fontFamily: colors.fontFamily,
            color: colors.textMuted,
            fontSize: 8,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(_ml - 2 - tp.width, wireY(0)));
      tp.dispose();
    }

    // Fret wires
    for (int i = 0; i <= slots; i++) {
      canvas.drawLine(
        Offset(_ml, wireY(i)),
        Offset(_ml + (_strings - 1) * _sg, wireY(i)),
        Paint()
          ..color = (i == 0 && isOpen)
              ? const Color(0xFFCBD5E1)
              : Colors.white.withValues(alpha: colors.isStudio ? .5 : 0.18)
          ..strokeWidth = (i == 0 && isOpen) ? 3 : 0.75
          ..strokeCap = StrokeCap.round,
      );
    }

    // String lines
    for (int col = 0; col < _strings; col++) {
      canvas.drawLine(
        Offset(_colX(col), wireY(0)),
        Offset(_colX(col), wireY(slots)),
        Paint()
          ..color = Colors.white.withValues(alpha: colors.isStudio ? .5 : 0.20)
          ..strokeWidth = 0.75,
      );
    }

    // Per-string marks
    for (int si = 0; si < voicing.positions.length; si++) {
      final fret = voicing.positions[si];
      final col = _stringToCol(si);
      final cx = _colX(col);

      if (fret == null) {
        // Muted
        final tp = TextPainter(
          text: TextSpan(
            text: '×',
            style: TextStyle(
              color: colors.isStudio ? colors.textSecondary : colors.red,
              fontSize: 10,
              fontWeight: FontWeight.w700,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        tp.paint(canvas, Offset(cx - tp.width / 2, _mt - 7 - tp.height));
      } else if (fret == 0) {
        // Open
        final openNote = si < openNotes.length ? openNotes[si] : '';
        final isRoot = rootNote != null && openNote == rootNote;
        final tp = TextPainter(
          text: TextSpan(
            text: _labelFor(si) ?? '○',
            style: TextStyle(
              color: isRoot ? colors.sky : colors.textSecondary,
              fontSize: 10,
              fontWeight: FontWeight.w700,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        tp.paint(canvas, Offset(cx - tp.width / 2, _mt - 7 - tp.height));
      } else {
        // Fretted dot
        final cy = wireY(fret - displayBase) + fg / 2;
        if (cy < _mt) continue;
        final fill =
            (rootNote != null &&
                si < openNotes.length &&
                openNotes[si] == rootNote)
            ? colors.sky
            : colors.isStudio
            ? colors.textPrimary
            : colors.violet;
        final label = _labelFor(si);
        canvas.drawCircle(
          Offset(cx, cy),
          fg * (label == null ? 0.32 : 0.42),
          Paint()..color = fill,
        );
        if (label != null) {
          final tp = TextPainter(
            text: TextSpan(
              text: label,
              style: TextStyle(
                fontFamily: colors.fontFamily,
                color: colors.onAccent,
                fontSize: label.length > 2 ? 5.5 : 7,
                fontWeight: FontWeight.w700,
              ),
            ),
            textDirection: TextDirection.ltr,
          )..layout();
          tp.paint(canvas, Offset(cx - tp.width / 2, cy - tp.height / 2));
          tp.dispose();
        }
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _ChordDiagramPainter old) =>
      old.colors != colors ||
      old.voicing != voicing ||
      old.rootNote != rootNote ||
      old.openNotes != openNotes ||
      old.labels != labels;
}
