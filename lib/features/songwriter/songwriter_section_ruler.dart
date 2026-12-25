import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/songwriter.dart' show SongSection;
import '../../schema/rules/songwriter_playback_rules.dart'
    show activePositionForBar, sectionBarGlobalTick;
import '../../store/songwriter_playback_store.dart';
import '../../store/songwriter_store.dart';
import '../../theme/studio_theme.dart';
import 'songwriter_playhead.dart';

/// A bar ruler at the top of a section card. Tapping/dragging parks the playback
/// start ([songwriterStartTickProvider]); the header Play button resumes from
/// it. Draws a parked marker at the set bar and overlays the live
/// [SongwriterRowPlayhead] during playback.
class SongwriterSectionRuler extends ConsumerWidget {
  const SongwriterSectionRuler({
    super.key,
    required this.section,
    required this.instanceIndex,
  });
  final SongSection section;
  final int instanceIndex;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sections = ref.watch(songwriterProvider.select((p) => p.sections));
    final config = ref.watch(songwriterProvider.select((p) => p.config));
    final startTick = ref.watch(songwriterStartTickProvider);
    final bars = section.lengthBars < 1 ? 1 : section.lengthBars;
    final measureTicks = config.measureTicks;
    final flow = StudioPalette.of(context).isStudio;
    final firstBar = flow
        ? sectionBarGlobalTick(
                    sections,
                    config,
                    section.id,
                    0,
                    instanceIndex: instanceIndex,
                  ) ~/
                  measureTicks +
              1
        : 1;

    int? markerBar;
    final pos = activePositionForBar(sections, startTick ~/ measureTicks);
    if (pos != null &&
        pos.sectionId == section.id &&
        pos.instanceIndex == instanceIndex) {
      markerBar = pos.localBar;
    }

    void setStartFromDx(double dx, double width) {
      final cell = width / bars;
      final b = (dx / cell).floor().clamp(0, bars - 1);
      ref
          .read(songwriterStartTickProvider.notifier)
          .setTick(
            sectionBarGlobalTick(
              sections,
              config,
              section.id,
              b,
              instanceIndex: instanceIndex,
            ),
          );
    }

    return LayoutBuilder(
      builder: (context, cons) {
        final w = cons.maxWidth;
        final cell = w / bars;
        return GestureDetector(
          key: Key('sectionRuler_${section.id}_$instanceIndex'),
          behavior: HitTestBehavior.opaque,
          onTapDown: (d) => setStartFromDx(d.localPosition.dx, w),
          onHorizontalDragUpdate: (d) => setStartFromDx(d.localPosition.dx, w),
          child: SizedBox(
            height: flow ? 22 : 18,
            width: w,
            child: Stack(
              children: [
                Positioned.fill(
                  child: CustomPaint(
                    painter: _RulerPainter(
                      bars: bars,
                      flow: flow,
                      firstBar: firstBar,
                      lineColor: StudioPalette.of(context).textPrimary
                          .withValues(alpha: 0.18),
                      numberColor: StudioPalette.of(context).textMuted,
                      fontFamily: StudioPalette.of(context).fontFamily,
                    ),
                  ),
                ),
                if (markerBar != null)
                  Positioned(
                    left: markerBar * cell,
                    top: 0,
                    bottom: 0,
                    child: SizedBox(
                      key: const Key('sectionRulerMarker'),
                      width: 10,
                      child: CustomPaint(
                        painter: _MarkerPainter(StudioPalette.of(context).sky),
                      ),
                    ),
                  ),
                Positioned.fill(
                  child: SongwriterRowPlayhead(
                    sectionId: section.id,
                    instanceIndex: instanceIndex,
                    rowStartBar: 0,
                    barsInRow: bars,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _RulerPainter extends CustomPainter {
  _RulerPainter({
    required this.bars,
    required this.flow,
    required this.firstBar,
    required this.lineColor,
    required this.numberColor,
    this.fontFamily,
  });
  final int bars;
  final bool flow;
  final int firstBar;
  final Color lineColor;
  final Color numberColor;
  final String? fontFamily;

  @override
  void paint(Canvas canvas, Size size) {
    final n = bars < 1 ? 1 : bars;
    final cell = size.width / n;
    final line = Paint()
      ..color = lineColor
      ..strokeWidth = 1;
    final step = flow && cell > 0 ? (28 / cell).ceil().clamp(1, n) : 1;
    for (var i = 0; i < n; i += step) {
      final x = i * cell;
      if (i > 0) canvas.drawLine(Offset(x, 0), Offset(x, size.height), line);
      final tp = TextPainter(
        text: TextSpan(
          text: '${firstBar + i}',
          style: TextStyle(
            fontFamily: fontFamily,
            color: numberColor,
            fontSize: flow ? 12 : 9,
            fontWeight: flow ? FontWeight.w600 : FontWeight.w400,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(x + (flow ? 9 : 2), 2));
    }
  }

  @override
  bool shouldRepaint(_RulerPainter old) =>
      old.bars != bars ||
      old.flow != flow ||
      old.firstBar != firstBar ||
      old.fontFamily != fontFamily ||
      old.lineColor != lineColor ||
      old.numberColor != numberColor;
}

class _MarkerPainter extends CustomPainter {
  const _MarkerPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()..color = color;
    // A small downward flag at the top-left plus a full-height line.
    final path = Path()
      ..moveTo(0, 0)
      ..lineTo(8, 0)
      ..lineTo(0, 7)
      ..close();
    canvas.drawPath(path, p);
    canvas.drawLine(
      const Offset(0, 0),
      Offset(0, size.height),
      p..strokeWidth = 1.5,
    );
  }

  @override
  bool shouldRepaint(_MarkerPainter old) => color != old.color;
}
