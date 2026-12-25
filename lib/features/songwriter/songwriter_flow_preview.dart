import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../models/arrangement_content.dart';
import '../../theme/studio_theme.dart';

double flowPreviewHeight(BuildContext context) {
  final size = MediaQuery.sizeOf(context);
  if (size.height < 500) return 48;
  return size.width >= 1100 ? 76 : 60;
}

void paintFlowBarLines(Canvas canvas, Size size, int bars, Color color) {
  final rule = Paint()..color = color;
  for (var i = 1; i < bars; i++) {
    final x = i * size.width / bars;
    for (var y = 0.0; y < size.height; y += 6) {
      canvas.drawLine(Offset(x, y), Offset(x, y + 3), rule);
    }
  }
}

/// Draw each audible sequence on its own row, tiling short drum patterns.
class FlowDrumPainter extends CustomPainter {
  const FlowDrumPainter({
    required this.pattern,
    required this.bars,
    required this.measureTicks,
    required this.palette,
    this.soundingTick,
  });

  final DrumPattern pattern;
  final int bars;
  final int measureTicks;
  final StudioPalette palette;

  /// When set, draws only the hits struck at this tick, emphasised, to lay over
  /// the full preview while the pattern plays.
  final int? soundingTick;

  @override
  void paint(Canvas canvas, Size size) {
    final ticks = bars * measureTicks;
    if (size.isEmpty || ticks <= 0 || pattern.lengthTicks <= 0) return;
    final rows = pattern.lanes
        .where((l) => l.activeTicks.isNotEmpty)
        .toList()
        .reversed;
    if (rows.isEmpty) return;
    final sounding = soundingTick;
    if (sounding == null) {
      paintFlowBarLines(canvas, size, bars, palette.glassBorder);
    }
    final rowHeight = size.height / rows.length;
    final step = size.width / ticks;
    // Struck hits are bigger as well as brighter, so the cue is not colour
    // alone.
    final width = math.max(1.0, step * 1.35) + (sounding == null ? 0 : 3);
    final height = sounding == null
        ? math.min(8.0, rowHeight * .51)
        : math.min(12.0, rowHeight * .9);
    final paint = Paint()
      ..color = sounding == null ? palette.orange : palette.textPrimary;
    final divider = Paint()..color = palette.glassBorder.withValues(alpha: .5);
    for (final (index, row) in rows.indexed) {
      final y = index * rowHeight;
      if (index > 0 && sounding == null) {
        canvas.drawLine(Offset(0, y), Offset(size.width, y), divider);
      }
      for (var start = 0; start < ticks; start += pattern.lengthTicks) {
        for (final tick in row.activeTicks) {
          if (sounding != null && start + tick != sounding) continue;
          final x = (start + tick) * step;
          if (tick < 0 || tick >= pattern.lengthTicks || x >= size.width) {
            continue;
          }
          final rect = Rect.fromLTWH(
            x,
            y + (rowHeight - height) / 2,
            math.min(width, size.width - x),
            height,
          );
          canvas.drawRRect(
            RRect.fromRectAndRadius(rect, const Radius.circular(1.5)),
            paint,
          );
        }
      }
    }
  }

  @override
  bool shouldRepaint(FlowDrumPainter oldDelegate) =>
      oldDelegate.pattern != pattern ||
      oldDelegate.bars != bars ||
      oldDelegate.measureTicks != measureTicks ||
      oldDelegate.soundingTick != soundingTick ||
      oldDelegate.palette != palette;
}

/// Decorative motif for the empty score, never shown as playable content.
class FlowStaffPainter extends CustomPainter {
  const FlowStaffPainter(this.palette);
  final StudioPalette palette;

  @override
  void paint(Canvas canvas, Size size) {
    final lines = Paint()..color = palette.glassBorder.withValues(alpha: .65);
    for (var i = 0; i <= 4; i++) {
      final x = size.width * i / 4;
      final y = size.height * i / 4;
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), lines);
      canvas.drawLine(Offset(0, y), Offset(size.width, y), lines);
    }
    final paint = Paint()
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 6
      ..color = palette.sky;
    for (final (start, end, row) in const [
      (1, 9, 6),
      (12, 19, 4),
      (25, 35, 2),
      (37, 41, 4),
      (45, 51, 5),
      (54, 60, 4),
      (64, 72, 2),
      (75, 80, 1),
    ]) {
      final y = size.height * row / 8;
      canvas.drawLine(
        Offset(size.width * start / 82, y),
        Offset(size.width * end / 82, y),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(FlowStaffPainter oldDelegate) =>
      oldDelegate.palette != palette;
}
