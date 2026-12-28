/// The strokes of a rhythm drawn on the time they take: arrows on a guitar,
/// dots on a piano, which plays the same chord either way.
library;

import 'package:material_ui/material_ui.dart';

import '../../models/songwriter.dart';
import '../../theme/studio_theme.dart';

/// How a stroke is drawn on this instrument.
IconData strokeIcon(GuitarStrumDirection direction, {required bool onGuitar}) =>
    !onGuitar
    ? Icons.circle
    : direction == GuitarStrumDirection.down
    ? Icons.arrow_downward_rounded
    : Icons.arrow_upward_rounded;

/// `down, up, up`, or `3 chords` on a piano.
String strokesInWords(
  List<GuitarStrumEvent> strokes, {
  required bool onGuitar,
}) => strokes.isEmpty
    ? 'no strokes'
    : onGuitar
    ? strokes.map((stroke) => stroke.direction.name).join(', ')
    : '${strokes.length} ${strokes.length == 1 ? 'chord' : 'chords'}';

class StrokeStrip extends StatelessWidget {
  const StrokeStrip({
    super.key,
    required this.strokes,
    required this.lengthTicks,
    required this.beatTicks,
    required this.onGuitar,
    this.current,
    this.height = 26,
    this.size = 14,
    this.color,
  });

  /// The strokes, with ticks between 0 and [lengthTicks].
  final List<GuitarStrumEvent> strokes;
  final int lengthTicks;

  /// The grid behind them has a line on every beat.
  final int beatTicks;
  final bool onGuitar;

  /// Tick of the stroke that sounds now: bigger as well as brighter, so the cue
  /// is not colour alone.
  final int? current;
  final double height;
  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final palette = StudioPalette.of(context);
    final length = lengthTicks < 1 ? 1 : lengthTicks;
    final glyph = onGuitar ? size : size * .6;
    final ordered = [...strokes]..sort((a, b) => a.tick.compareTo(b.tick));
    return ExcludeSemantics(
      child: SizedBox(
        height: height,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth;
            final room = (width - size - 2).clamp(0.0, double.infinity);
            return Stack(
              clipBehavior: Clip.hardEdge,
              children: [
                Positioned.fill(
                  child: CustomPaint(
                    painter: _BeatLinesPainter(
                      width: room,
                      lengthTicks: length,
                      beatTicks: beatTicks,
                      color: palette.textMuted,
                    ),
                  ),
                ),
                for (final stroke in ordered)
                  Positioned(
                    left: room * stroke.tick.clamp(0, length) / length,
                    top: 0,
                    bottom: 0,
                    width: size,
                    child: OverflowBox(
                      maxWidth: size * 2,
                      child: Icon(
                        strokeIcon(stroke.direction, onGuitar: onGuitar),
                        size: stroke.tick == current
                            ? (glyph * 1.45).roundToDouble()
                            : glyph,
                        color: stroke.tick == current
                            ? palette.orange
                            : color ?? palette.sky,
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _BeatLinesPainter extends CustomPainter {
  const _BeatLinesPainter({
    required this.width,
    required this.lengthTicks,
    required this.beatTicks,
    required this.color,
  });

  /// What [lengthTicks] take, the same as for the strokes, so that one on the
  /// beat always stands right after its line.
  final double width;
  final Color color;
  final int lengthTicks;
  final int beatTicks;

  @override
  void paint(Canvas canvas, Size size) {
    final line = Paint()
      ..color = color.withValues(alpha: 0.38)
      ..strokeWidth = 1;
    final ticksPerBeat = beatTicks < 1 ? 1 : beatTicks;
    final beatCount = (lengthTicks + ticksPerBeat - 1) ~/ ticksPerBeat;
    final lineStride = beatCount > 16 ? (beatCount / 16).ceil() : 1;
    for (var beat = 0; beat <= beatCount; beat += lineStride) {
      final tick = (beat * ticksPerBeat).clamp(0, lengthTicks);
      final x = width * tick / lengthTicks;
      canvas.drawLine(Offset(x, 3), Offset(x, size.height - 3), line);
    }
  }

  @override
  bool shouldRepaint(_BeatLinesPainter oldDelegate) =>
      width != oldDelegate.width ||
      lengthTicks != oldDelegate.lengthTicks ||
      beatTicks != oldDelegate.beatTicks ||
      color != oldDelegate.color;
}
