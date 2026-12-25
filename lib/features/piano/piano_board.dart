/// PianoBoard – the Piano page board: the playable keyboard and, in Studio
/// Flow, an overview strip of the whole range that shows and moves the visible
/// octaves.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../schema/rules/piano_rules.dart';
import '../../store/piano_store.dart';
import '../../theme/studio_theme.dart';
import '../../utils/note_utils.dart' show formatMidiNoteLabel;
import '../_mockup_shell.dart' show GlassFrame;
import 'piano_keyboard.dart';

const double _overviewHeight = 44;

/// Height the overview strip adds to the board in Studio Flow. The keyboard
/// frame leaves 6px unused at its standard height, so the strip costs less
/// than its own touch target.
const double pianoOverviewExtraHeight = _overviewHeight - 6;

class PianoBoard extends StatefulWidget {
  const PianoBoard({super.key});

  @override
  State<PianoBoard> createState() => _PianoBoardState();
}

class _PianoBoardState extends State<PianoBoard> {
  final _scrollController = ScrollController();

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: GlassFrame(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
            child: PianoKeyboard(
              hideToolbar: true,
              scrollController: _scrollController,
            ),
          ),
        ),
        if (StudioPalette.of(context).isStudio)
          _PianoOverview(controller: _scrollController),
      ],
    );
  }
}

class _PianoOverview extends ConsumerWidget {
  const _PianoOverview({required this.controller});

  final ScrollController controller;

  /// Keyboard width including the part scrolled out of view.
  double get _contentWidth =>
      controller.position.maxScrollExtent +
      controller.position.viewportDimension;

  void _scrollTo(double offset) =>
      controller.jumpTo(offset.clamp(0.0, controller.position.maxScrollExtent));

  /// Centers the visible keys on [fraction] of the range.
  void _centerOn(double fraction) {
    if (!controller.hasClients) return;
    _scrollTo(
      fraction * _contentWidth - controller.position.viewportDimension / 2,
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = StudioPalette.of(context);
    final range =
        pianoRanges[ref.watch(pianoProvider.select((s) => s.currentRange))]!;
    final selected = ref.watch(pianoProvider.select((s) => s.selectedKeys));
    final whiteKeys = [
      for (var midi = range.startMidi; midi <= range.endMidi; midi++)
        if (!isBlackMidiKey(midi)) midi,
    ];
    final labelStyle = TextStyle(color: palette.textSecondary, fontSize: 12);

    void scrollByOctave(int direction) {
      if (!controller.hasClients) return;
      _scrollTo(
        controller.offset + direction * 7 * _contentWidth / whiteKeys.length,
      );
    }

    return SizedBox(
      height: _overviewHeight,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: MediaQuery.withClampedTextScaling(
          maxScaleFactor: 1.5,
          child: Row(
            children: [
              ExcludeSemantics(
                child: Text(
                  formatMidiNoteLabel(range.startMidi),
                  style: labelStyle,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final width = constraints.maxWidth;
                    return ListenableBuilder(
                      listenable: controller,
                      builder: (context, child) {
                        final first =
                            controller.hasClients &&
                                controller.position.hasContentDimensions
                            ? (controller.offset /
                                      _contentWidth *
                                      whiteKeys.length)
                                  .round()
                            : 0;
                        String from(int index) =>
                            'From ${formatMidiNoteLabel(whiteKeys[index.clamp(0, whiteKeys.length - 1)])}';
                        return Semantics(
                          slider: true,
                          label: 'Visible keys',
                          value: from(first),
                          increasedValue: from(first + 7),
                          decreasedValue: from(first - 7),
                          onIncrease: () => scrollByOctave(1),
                          onDecrease: () => scrollByOctave(-1),
                          child: child,
                        );
                      },
                      child: GestureDetector(
                        key: const Key('pianoOverview'),
                        behavior: HitTestBehavior.opaque,
                        excludeFromSemantics: true,
                        onTapUp: (d) => _centerOn(d.localPosition.dx / width),
                        onHorizontalDragUpdate: (d) =>
                            _centerOn(d.localPosition.dx / width),
                        child: CustomPaint(
                          size: Size(width, _overviewHeight),
                          painter: _PianoOverviewPainter(
                            colors: palette,
                            controller: controller,
                            startMidi: range.startMidi,
                            whiteKeyCount: whiteKeys.length,
                            selectedMidis: {
                              for (final key in selected) key.midiNote,
                            },
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(width: 10),
              ExcludeSemantics(
                child: Text(
                  formatMidiNoteLabel(range.endMidi),
                  style: labelStyle,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PianoOverviewPainter extends CustomPainter {
  _PianoOverviewPainter({
    required this.colors,
    required this.controller,
    required this.startMidi,
    required this.whiteKeyCount,
    required this.selectedMidis,
  }) : super(repaint: controller);

  final StudioPalette colors;
  final ScrollController controller;
  final int startMidi;
  final int whiteKeyCount;
  final Set<int> selectedMidis;

  @override
  void paint(Canvas canvas, Size size) {
    final middle = size.height / 2;
    final keyWidth = size.width / whiteKeyCount;
    RRect band(double left, double right, double height) => RRect.fromLTRBR(
      left,
      middle - height / 2,
      right,
      middle + height / 2,
      const Radius.circular(3),
    );

    canvas.drawRRect(band(0, size.width, 16), Paint()..color = colors.dialogBg);
    final tick = Paint()
      ..color = colors.textSecondary.withValues(alpha: .3)
      ..strokeWidth = 1;
    for (var i = 1; i < whiteKeyCount; i++) {
      canvas.drawLine(
        Offset(i * keyWidth, middle - 7),
        Offset(i * keyWidth, middle + 7),
        tick,
      );
    }

    // The keyboard is laid out before anything paints, so its extents are
    // already those of this frame.
    if (controller.hasClients && controller.position.hasContentDimensions) {
      final position = controller.position;
      final content = position.maxScrollExtent + position.viewportDimension;
      final left = position.pixels.clamp(0.0, position.maxScrollExtent);
      final window = band(
        (left / content * size.width) + .75,
        ((left + position.viewportDimension) / content * size.width) - .75,
        20,
      );
      canvas.drawRRect(
        window,
        Paint()..color = colors.sky.withValues(alpha: .16),
      );
      canvas.drawRRect(
        window,
        Paint()
          ..color = colors.sky
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5,
      );
    }

    final mark = Paint()..color = colors.sky;
    var whiteIndex = 0;
    for (var midi = startMidi; whiteIndex < whiteKeyCount; midi++) {
      final black = isBlackMidiKey(midi);
      if (selectedMidis.contains(midi)) {
        final center = (whiteIndex + (black ? 0 : .5)) * keyWidth;
        final half = (keyWidth * .3).clamp(1.5, 5.0);
        canvas.drawRRect(
          RRect.fromLTRBR(
            center - half,
            middle - 5,
            center + half,
            middle + 5,
            const Radius.circular(1),
          ),
          mark,
        );
      }
      if (!black) whiteIndex++;
    }
  }

  @override
  bool shouldRepaint(_PianoOverviewPainter old) =>
      old.colors != colors ||
      old.controller != controller ||
      old.startMidi != startMidi ||
      old.whiteKeyCount != whiteKeyCount ||
      old.selectedMidis.length != selectedMidis.length ||
      !old.selectedMidis.containsAll(selectedMidis);
}
