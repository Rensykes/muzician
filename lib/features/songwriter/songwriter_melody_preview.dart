import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../models/arrangement_content.dart';
import '../../theme/studio_theme.dart';
import 'songwriter_flow_preview.dart';

typedef MelodyPreviewNote = ({int startTick, int endTick, int midiNote});

class SongwriterMelodyPreview extends StatelessWidget {
  const SongwriterMelodyPreview({
    super.key,
    required this.pattern,
    required this.segmentStartTick,
    required this.segmentEndTick,
    this.barCount,
    this.followed = false,
    this.soundingTick,
  });
  final NotePattern pattern;
  final int segmentStartTick;
  final int segmentEndTick;
  final int? barCount;
  final bool followed;

  /// When set, draws only the notes sounding at this pattern tick, emphasised,
  /// to lay over the full preview while the melody plays.
  final int? soundingTick;
  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: _MelodyPreviewPainter(
      pattern: pattern,
      segmentStartTick: segmentStartTick,
      segmentEndTick: segmentEndTick,
      palette: StudioPalette.of(context),
      barCount: barCount,
      followed: followed,
      soundingTick: soundingTick,
    ),
    child: const SizedBox.expand(),
  );
}

class _MelodyPreviewPainter extends CustomPainter {
  _MelodyPreviewPainter({
    required this.pattern,
    required this.segmentStartTick,
    required this.segmentEndTick,
    required this.palette,
    required this.barCount,
    required this.followed,
    required this.soundingTick,
  });

  final NotePattern pattern;
  final int segmentStartTick;
  final int segmentEndTick;
  final StudioPalette palette;
  final int? barCount;
  final bool followed;
  final int? soundingTick;

  @override
  void paint(Canvas canvas, Size size) {
    final notes = melodyPreviewNotes(
      pattern: pattern,
      segmentStartTick: segmentStartTick,
      segmentEndTick: segmentEndTick,
    );
    if (notes.isEmpty || size.isEmpty) return;
    final pitches = pattern.notes
        .where(
          (note) => note.startTick >= 0 && note.startTick < pattern.lengthTicks,
        )
        .map((note) => note.midiNote);
    final low = pitches.reduce(math.min);
    final high = pitches.reduce(math.max);
    final range = high - low + 1;
    final rowHeight = (size.height - 6).clamp(0.0, double.infinity) / range;
    // Wide ranges cannot fit a distinct 2px row per semitone; preserve pitch
    // centers and allow adjacent bars to overlap rather than becoming invisible.
    final height = math.min(
      size.height,
      math.max(barCount == null ? 2.0 : 3.5, math.min(5.0, rowHeight * .75)),
    );
    final sounding = soundingTick;
    if (barCount case final count? when sounding == null) {
      paintFlowBarLines(canvas, size, count, palette.glassBorder);
    }
    final paint = Paint()
      ..color = sounding != null
          ? palette.orange
          : barCount == null
          ? palette.teal.withValues(alpha: .8)
          : followed
          ? palette.sky
          : palette.textPrimary;
    // Bigger as well as brighter, so the cue is not colour alone.
    final grow = sounding == null ? 0.0 : 1.5;
    for (final note in notes) {
      if (sounding != null &&
          (note.startTick > sounding || note.endTick <= sounding)) {
        continue;
      }
      final x =
          size.width *
          (note.startTick - segmentStartTick) /
          (segmentEndTick - segmentStartTick);
      final right =
          size.width *
          (note.endTick - segmentStartTick) /
          (segmentEndTick - segmentStartTick);
      final y = 3 + (high - note.midiNote + .5) * rowHeight - height / 2;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTRB(
            x,
            y - grow,
            barCount == null ? right : math.max(x + 1, right - 2),
            y + height + grow,
          ),
          const Radius.circular(1),
        ),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _MelodyPreviewPainter oldDelegate) =>
      oldDelegate.pattern != pattern ||
      oldDelegate.segmentStartTick != segmentStartTick ||
      oldDelegate.segmentEndTick != segmentEndTick ||
      oldDelegate.barCount != barCount ||
      oldDelegate.followed != followed ||
      oldDelegate.soundingTick != soundingTick ||
      oldDelegate.palette != palette;
}

List<MelodyPreviewNote> melodyPreviewNotes({
  required NotePattern pattern,
  required int segmentStartTick,
  required int segmentEndTick,
}) {
  final length = pattern.lengthTicks;
  if (length <= 0 ||
      pattern.notes.isEmpty ||
      segmentEndTick <= segmentStartTick ||
      segmentEndTick <= 0) {
    return [];
  }
  final windowStart = segmentStartTick < 0 ? 0 : segmentStartTick;
  final windowEnd = segmentEndTick < length ? segmentEndTick : length;
  if (windowStart >= windowEnd) return [];
  final result = <MelodyPreviewNote>[];
  for (final note in pattern.notes) {
    if (note.startTick < 0 || note.startTick >= length) continue;
    final start = note.startTick;
    final noteEnd = start + (note.durationTicks < 1 ? 1 : note.durationTicks);
    final end = noteEnd < length ? noteEnd : length;
    final visibleStart = start < windowStart ? windowStart : start;
    final visibleEnd = end < windowEnd ? end : windowEnd;
    if (visibleStart < visibleEnd) {
      result.add((
        startTick: visibleStart,
        endTick: visibleEnd,
        midiNote: note.midiNote,
      ));
    }
  }
  return result;
}
