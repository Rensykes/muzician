import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../schema/rules/songwriter_playback_rules.dart';
import '../../store/songwriter_playback_store.dart';
import '../../theme/studio_theme.dart';

/// The bar [position] plays when it falls inside `[startBar, endBar)` of this
/// section pass, else null.
int? songwriterBarInRow(
  SongwriterActivePosition? position, {
  required String sectionId,
  required int instanceIndex,
  required int startBar,
  required int endBar,
}) =>
    position != null &&
        position.sectionId == sectionId &&
        position.instanceIndex == instanceIndex &&
        position.localBar >= startBar &&
        position.localBar < endBar
    ? position.localBar
    : null;

/// Vertical playhead line over one horizontal bar-row during playback.
///
/// Renders only while this row holds the active playback bar. The active
/// section/instance/bar comes from [songwriterActivePositionProvider] (bar
/// resolution); the within-bar fraction comes from
/// [songwriterPlayheadFracProvider] (per-tick) so the line sweeps smoothly.
/// Wrapped in [IgnorePointer] so it never steals taps from the row's cells.
///
/// [rowStartBar]/[barsInRow] describe this row's slice of the section: the
/// chord grid wraps at 4 bars per row, so it passes a slice; the audio lane is
/// a single flat row, so it passes `rowStartBar: 0, barsInRow: <section bars>`.
class SongwriterRowPlayhead extends ConsumerWidget {
  const SongwriterRowPlayhead({
    super.key,
    required this.sectionId,
    required this.instanceIndex,
    required this.rowStartBar,
    required this.barsInRow,
    this.highlightActiveBar = false,
  });
  final String sectionId;
  final int instanceIndex;
  final int rowStartBar;
  final int barsInRow;

  /// When true, also tints the active bar's full-height column. Used by the
  /// audio lane (whose clip tiles have no per-bar cell highlight of their own);
  /// the chord grid leaves it false since its cells already highlight.
  final bool highlightActiveBar;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Select this row's bar only: the other rows of a long import must not
    // rebuild while the playhead is elsewhere.
    final localBar = ref.watch(
      songwriterActivePositionProvider.select(
        (p) => songwriterBarInRow(
          p,
          sectionId: sectionId,
          instanceIndex: instanceIndex,
          startBar: rowStartBar,
          endBar: rowStartBar + barsInRow,
        ),
      ),
    );
    if (localBar == null) return const SizedBox.shrink();
    final frac = ref.watch(songwriterPlayheadFracProvider);
    final col = (localBar - rowStartBar) + frac;
    return IgnorePointer(
      child: RepaintBoundary(
        child: CustomPaint(
          painter: _PlayheadLinePainter(
            col: col,
            barsInRow: barsInRow,
            color: StudioPalette.of(context).sky,
            highlightActiveBar: highlightActiveBar,
          ),
        ),
      ),
    );
  }
}

/// One wrapped row of lane cells with the playhead sweeping over it.
class SongwriterPlayheadRow extends StatelessWidget {
  const SongwriterPlayheadRow({
    super.key,
    required this.sectionId,
    required this.instanceIndex,
    required this.rowStartBar,
    required this.barsInRow,
    required this.child,
  });
  final String sectionId;
  final int instanceIndex;
  final int rowStartBar;
  final int barsInRow;
  final Widget child;

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      child,
      Positioned.fill(
        child: SongwriterRowPlayhead(
          sectionId: sectionId,
          instanceIndex: instanceIndex,
          rowStartBar: rowStartBar,
          barsInRow: barsInRow,
        ),
      ),
    ],
  );
}

/// Builds [builder] with the playing tick, counted from [originBar], while the
/// playhead is inside `[startBar, endBar)`; builds nothing otherwise.
///
/// Only the segment holding the playhead listens to the tick, so a long import
/// repaints one overlay per lane.
class SongwriterPlayingTick extends ConsumerWidget {
  const SongwriterPlayingTick({
    super.key,
    required this.sectionId,
    required this.instanceIndex,
    required this.startBar,
    required this.endBar,
    required this.originBar,
    required this.measureTicks,
    required this.builder,
  });
  final String sectionId;
  final int instanceIndex;
  final int startBar;
  final int endBar;

  /// First bar of the placement the tick is relative to.
  final int originBar;
  final int measureTicks;
  final Widget Function(BuildContext context, int tick) builder;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final localBar = ref.watch(
      songwriterActivePositionProvider.select(
        (p) => songwriterBarInRow(
          p,
          sectionId: sectionId,
          instanceIndex: instanceIndex,
          startBar: startBar,
          endBar: endBar,
        ),
      ),
    );
    if (localBar == null) return const SizedBox.shrink();
    final tickInBar = ref.watch(songwriterTickInBarProvider);
    final tick = (localBar - originBar) * measureTicks + tickInBar;
    return IgnorePointer(
      child: ExcludeSemantics(
        child: RepaintBoundary(child: builder(context, tick)),
      ),
    );
  }
}

class _PlayheadLinePainter extends CustomPainter {
  _PlayheadLinePainter({
    required this.col,
    required this.barsInRow,
    required this.color,
    required this.highlightActiveBar,
  });
  final double col;
  final int barsInRow;
  final Color color;
  final bool highlightActiveBar;

  @override
  void paint(Canvas canvas, Size size) {
    final bars = barsInRow < 1 ? 1 : barsInRow;
    final barWidth = size.width / bars;
    if (highlightActiveBar) {
      final bandX = col.floor() * barWidth;
      canvas.drawRect(
        Rect.fromLTWH(bandX, 0, barWidth, size.height),
        Paint()..color = color.withValues(alpha: 0.18),
      );
    }
    final x = (col / bars) * size.width;
    canvas.drawLine(
      Offset(x, 0),
      Offset(x, size.height),
      Paint()
        ..color = color
        ..strokeWidth = 2,
    );
  }

  @override
  bool shouldRepaint(_PlayheadLinePainter old) =>
      old.col != col ||
      old.barsInRow != barsInRow ||
      old.color != color ||
      old.highlightActiveBar != highlightActiveBar;
}
