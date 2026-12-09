/// A bar with several chords, drawn like a lead sheet: each chord as wide as
/// it lasts, separated by thin rules, over a strip of beat marks. The bar
/// cell, the chord preview and play along share the beat strip.
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/songwriter.dart';
import '../../schema/rules/songwriter_bar_split_rules.dart';
import '../../store/settings_store.dart';
import '../../store/songwriter_playback_store.dart';
import '../../theme/studio_theme.dart';
import '../../utils/note_utils.dart' show NoteSpelling;
import 'songwriter_chord_preview.dart' show displayChordSymbol;

/// Narrowest a slot can be and still carry its chord name side by side with
/// the others; below it the names stack, each with the beat it starts on.
const double kSplitBarMinSlotWidth = 44;

/// Beat marks along [totalTicks]: one mark per beat, cut again where a slot
/// starts off the beat, with a wider gap at each slot boundary. Marks of
/// [activeSlot] use the accent; with [progressTick], marks before it are
/// lit, the one under it is bright and the rest stay dim.
class BeatStrip extends StatelessWidget {
  const BeatStrip({
    super.key,
    required this.totalTicks,
    required this.beatTicks,
    this.slotStarts = const [],
    this.activeSlot,
    this.progressTick,
    this.height = 3,
    this.accent,
    this.slotGap = 2.5,
  });

  final int totalTicks;
  final int beatTicks;

  /// Where each slot starts, block-local; 0 may be included or not.
  final List<int> slotStarts;
  final int? activeSlot;
  final int? progressTick;
  final double height;

  /// Overrides the palette's accent (primary) colour.
  final Color? accent;

  /// Space on each side of a slot boundary; beats are 1px apart.
  final double slotGap;

  @override
  Widget build(BuildContext context) {
    final palette = StudioPalette.of(context);
    return SizedBox(
      height: height,
      width: double.infinity,
      child: CustomPaint(
        painter: _BeatStripPainter(
          totalTicks: totalTicks,
          beatTicks: beatTicks,
          slotStarts: slotStarts,
          activeSlot: activeSlot,
          progressTick: progressTick,
          dim: palette.glassBorder,
          accent: accent ?? palette.sky,
          slotGap: slotGap,
        ),
      ),
    );
  }
}

class _BeatStripPainter extends CustomPainter {
  _BeatStripPainter({
    required this.totalTicks,
    required this.beatTicks,
    required this.slotStarts,
    required this.activeSlot,
    required this.progressTick,
    required this.dim,
    required this.accent,
    required this.slotGap,
  });

  final int totalTicks;
  final int beatTicks;
  final List<int> slotStarts;
  final int? activeSlot;
  final int? progressTick;
  final Color dim;
  final Color accent;
  final double slotGap;

  @override
  void paint(Canvas canvas, Size size) {
    if (totalTicks <= 0 || size.width <= 0) return;
    final slotCuts = {
      for (final start in slotStarts)
        if (start > 0 && start < totalTicks) start,
    };
    final cuts = <int>{
      0,
      totalTicks,
      ...slotCuts,
      if (beatTicks > 0)
        for (var t = beatTicks; t < totalTicks; t += beatTicks) t,
    }.toList()..sort();
    final sortedSlots = ([0, ...slotCuts]..sort());
    int slotOf(int tick) {
      var index = 0;
      for (var i = 0; i < sortedSlots.length; i++) {
        if (tick >= sortedSlots[i]) index = i;
      }
      return index;
    }

    final scale = size.width / totalTicks;
    final radius = Radius.circular(size.height / 2);
    for (var i = 0; i + 1 < cuts.length; i++) {
      final from = cuts[i];
      final to = cuts[i + 1];
      final left = from * scale + (slotCuts.contains(from) ? slotGap : 1);
      final right = to * scale - (slotCuts.contains(to) ? slotGap : 1);
      if (right <= left) continue;
      final Color color;
      final progress = progressTick;
      if (progress != null) {
        color = progress >= to
            ? accent.withValues(alpha: 0.45)
            : progress >= from
            ? accent
            : dim;
      } else {
        color = activeSlot != null && slotOf(from) == activeSlot ? accent : dim;
      }
      canvas.drawRRect(
        RRect.fromLTRBR(left, 0, right, size.height, radius),
        Paint()..color = color,
      );
    }
  }

  @override
  bool shouldRepaint(_BeatStripPainter old) =>
      old.totalTicks != totalTicks ||
      old.beatTicks != beatTicks ||
      old.activeSlot != activeSlot ||
      old.progressTick != progressTick ||
      old.dim != dim ||
      old.accent != accent ||
      old.slotGap != slotGap ||
      !_sameList(old.slotStarts, slotStarts);
}

bool _sameList(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// The chords of a split bar cell. Side by side when every slot is at least
/// [kSplitBarMinSlotWidth] wide, else stacked with their start beats. While
/// the bar plays ([activeBarOffset] is the playing bar within the block), the
/// sounding chord is tinted and its beat marks lit.
class SplitBarChords extends ConsumerWidget {
  const SplitBarChords({
    super.key,
    required this.block,
    required this.visibleBars,
    required this.beatTicks,
    required this.measureTicks,
    required this.instanceIndex,
    this.activeBarOffset,
  });

  final SongBlock block;
  final int visibleBars;
  final int beatTicks;
  final int measureTicks;
  final int instanceIndex;
  final int? activeBarOffset;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = StudioPalette.of(context);
    final spelling = ref.watch(settingsProvider.select((s) => s.noteSpelling));
    final total = visibleBars * measureTicks;
    final slots = barChordSlots(block, total);
    final offset = activeBarOffset;
    // Rebuilds once per chord change, not per tick.
    final activeSlot = offset == null
        ? null
        : ref.watch(
            songwriterPlaybackProvider.select((p) {
              final tick = p.currentTick;
              if (tick == null || measureTicks <= 0) return null;
              return barChordSlotAt(
                slots,
                offset * measureTicks + tick % measureTicks,
              );
            }),
          );
    return LayoutBuilder(
      builder: (context, constraints) {
        final narrowest = slots.fold<int>(
          total,
          (min, slot) => slot.span < min ? slot.span : min,
        );
        final sideBySide =
            total > 0 &&
            constraints.maxWidth * narrowest / total >= kSplitBarMinSlotWidth;
        final strip = Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 6),
          child: BeatStrip(
            totalTicks: total,
            beatTicks: beatTicks,
            slotStarts: [for (final slot in slots) slot.start],
            activeSlot: activeSlot,
          ),
        );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: sideBySide
                  ? _sideBySide(palette, slots, total, activeSlot, spelling)
                  : _stacked(
                      palette,
                      slots,
                      activeSlot,
                      spelling,
                      showNumerals: constraints.maxWidth >= 120,
                    ),
            ),
            strip,
          ],
        );
      },
    );
  }

  /// A chord authored in the Writer follows the Sharps/Flats preference; an
  /// imported one stays as its file writes it.
  static String segmentLabel(ChordSegment segment, NoteSpelling spelling) =>
      (segment.authored
          ? displayChordSymbol(
              segment.chordSymbol,
              segment.chordRootPc,
              segment.chordQuality,
              spelling,
            )
          : segment.chordSymbol) ??
      '?';

  Widget _sideBySide(
    StudioPalette palette,
    List<BarChordSlot> slots,
    int total,
    int? activeSlot,
    NoteSpelling spelling,
  ) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 4, 4, 4),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < slots.length; i++)
          Expanded(
            flex: slots[i].span,
            child: Container(
              decoration: BoxDecoration(
                color: i == activeSlot
                    ? palette.sky.withValues(alpha: 0.12)
                    : null,
                borderRadius: BorderRadius.circular(5),
                border: i == 0 || i == activeSlot || i - 1 == activeSlot
                    ? null
                    : Border(
                        left: BorderSide(
                          color: palette.glassBorder.withValues(alpha: 0.8),
                        ),
                      ),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 3),
              child: slots[i].segment == null
                  ? const SizedBox.shrink()
                  : Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            segmentLabel(slots[i].segment!, spelling),
                            key: Key(
                              'writerChordSegment_${slots[i].segment!.id}_$instanceIndex',
                            ),
                            maxLines: 1,
                            style: TextStyle(
                              color: palette.textPrimary,
                              fontWeight: FontWeight.w700,
                              fontSize: 15,
                              height: 1.15,
                            ),
                          ),
                        ),
                        if ((slots[i].segment!.romanNumeral ?? '').isNotEmpty)
                          Text(
                            slots[i].segment!.romanNumeral!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: palette.violet,
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              height: 1.2,
                            ),
                          ),
                      ],
                    ),
            ),
          ),
      ],
    ),
  );

  Widget _stacked(
    StudioPalette palette,
    List<BarChordSlot> slots,
    int? activeSlot,
    NoteSpelling spelling, {
    required bool showNumerals,
  }) => Padding(
    padding: const EdgeInsets.fromLTRB(6, 3, 6, 3),
    child: Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < slots.length; i++)
          if (slots[i].segment case final segment?)
            Row(
              children: [
                SizedBox(
                  width: 16,
                  child: Text(
                    barBeatLabel(
                      slots[i].start,
                      beatTicks: beatTicks,
                      measureTicks: measureTicks,
                    ),
                    maxLines: 1,
                    style: TextStyle(
                      color: i == activeSlot ? palette.sky : palette.textMuted,
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                      height: 1.5,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      segmentLabel(segment, spelling),
                      key: Key(
                        'writerChordSegment_${segment.id}_$instanceIndex',
                      ),
                      maxLines: 1,
                      style: TextStyle(
                        color: i == activeSlot
                            ? palette.sky
                            : palette.textPrimary,
                        fontWeight: FontWeight.w700,
                        fontSize: 13,
                        height: 1.15,
                      ),
                    ),
                  ),
                ),
                if (showNumerals &&
                    (segment.romanNumeral ?? '').isNotEmpty) ...[
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      segment.romanNumeral!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: palette.violet,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w600,
                        height: 1.4,
                      ),
                    ),
                  ),
                ],
              ],
            ),
      ],
    ),
  );
}
