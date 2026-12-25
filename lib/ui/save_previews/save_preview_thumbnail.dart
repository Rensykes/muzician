/// Compact previews for every InstrumentSnapshot type, used by the Library and
/// by Writer's block details.
///
/// Each painter is pure, scales to the size it is given and depends only on the
/// snapshot, so it can be reused freely inside lists.
library;

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../models/arrangement_content.dart';
import '../../models/save_system.dart';
import '../../models/songwriter.dart';
import '../../schema/rules/fretboard_rules.dart' show tunings;
import '../../theme/studio_theme.dart';
import '../../utils/note_utils.dart';

const double kSavePreviewWidth = 64;
const double kSavePreviewHeight = 56;

class SavePreviewThumbnail extends StatelessWidget {
  final InstrumentSnapshot snapshot;
  final double width;
  final double height;

  /// Draws the drawing's own background. Off when it sits on a card.
  final bool framed;

  const SavePreviewThumbnail({
    super.key,
    required this.snapshot,
    this.width = kSavePreviewWidth,
    this.height = kSavePreviewHeight,
    this.framed = true,
  });

  @override
  Widget build(BuildContext context) {
    final palette = StudioPalette.of(context);
    final painter = _painterFor(snapshot, palette);
    final drawing = painter == null
        ? Center(
            child: Icon(
              _iconFor(snapshot),
              color: palette.textMuted,
              size: math.min(height * .45, 40),
            ),
          )
        : CustomPaint(painter: painter, size: Size.infinite);
    return ExcludeSemantics(
      child: Container(
        width: width,
        height: height,
        clipBehavior: Clip.hardEdge,
        padding: framed
            ? EdgeInsets.all(math.min(width, height) * .07)
            : EdgeInsets.zero,
        decoration: BoxDecoration(
          color: framed ? palette.surface : null,
          borderRadius: BorderRadius.circular(framed ? 8 : 0),
        ),
        child: drawing,
      ),
    );
  }

  static CustomPainter? _painterFor(
    InstrumentSnapshot snapshot,
    StudioPalette palette,
  ) {
    switch (snapshot) {
      case HarmonyChordSnapshot(:final instrumentState):
        return _painterFor(instrumentState, palette);
      case FretboardSnapshot():
        return _FretShapePainter(snapshot, palette);
      case PianoSnapshot():
        return _KeysPainter({
          for (final key in snapshot.selectedKeys) key.midiNote,
        }, palette);
      case PianoRollSnapshot():
        return _NotesPainter(
          [
            for (final note in snapshot.notes)
              (
                start: note['startTick'] as int? ?? 0,
                length: note['durationTicks'] as int? ?? 1,
                midi: note['midiNote'] as int? ?? 60,
              ),
          ],
          snapshot.numerator * 16 ~/ math.max(1, snapshot.denominator),
          palette,
        );
      case DrumLoopSnapshot(:final pattern):
        return _DrumsPainter(pattern, palette);
      case SongwriterProjectSnapshot(:final sections):
        return sections.isEmpty ? null : _SongPainter(sections, palette);
      case WriterBlockSnapshot(:final drumPattern?):
        return _DrumsPainter(drumPattern, palette);
      case WriterBlockSnapshot(:final melodyPattern?):
        return _NotesPainter(
          [
            for (final note in melodyPattern.notes)
              (
                start: note.startTick,
                length: note.durationTicks,
                midi: note.midiNote,
              ),
          ],
          16,
          palette,
        );
      case WriterBlockSnapshot(:final chordNotes) when chordNotes.isNotEmpty:
        return _KeysPainter(_stack(chordNotes), palette);
      default:
        return null;
    }
  }

  /// Chord tones without a register, stacked up from middle C.
  static Set<int> _stack(List<String> notes) {
    final midis = <int>{};
    var midi = 59;
    for (final note in notes) {
      final pc = noteToPC[toSharp(note)];
      if (pc != null) midis.add(midi += 1 + (pc - midi - 1) % 12);
    }
    return midis;
  }

  static IconData _iconFor(InstrumentSnapshot snapshot) => switch (snapshot) {
    WriterBlockSnapshot(laneKind: SongLaneKind.audio) => Icons.graphic_eq,
    WriterBlockSnapshot(laneKind: SongLaneKind.guitarStrum) => Icons.swap_vert,
    WriterBlockSnapshot(isSilent: true) => Icons.lyrics_outlined,
    SongwriterProjectSnapshot() => Icons.library_music_outlined,
    _ => Icons.music_note,
  };
}

// ─── Fretboard ───────────────────────────────────────────────────────────────

/// A chord box: nut on top, lowest string on the left. A selection wider than
/// a hand turns on its side so that the frets stay apart.
class _FretShapePainter extends CustomPainter {
  _FretShapePainter(this.snapshot, this.palette);
  final FretboardSnapshot snapshot;
  final StudioPalette palette;

  @override
  void paint(Canvas canvas, Size size) {
    final strings = tunings[snapshot.tuning]?.strings.length ?? 6;
    final capo = snapshot.capo;
    // Frets are counted from the capo: 0 rings open.
    final cells = [
      for (final cell in snapshot.selectedCells)
        if (cell.stringIndex >= 0 &&
            cell.stringIndex < strings &&
            cell.fret >= capo)
          (string: cell.stringIndex, fret: cell.fret - capo),
    ];
    final fretted = [
      for (final cell in cells)
        if (cell.fret > 0) cell.fret,
    ];
    final highest = fretted.isEmpty ? 0 : fretted.reduce(math.max);
    final first = highest <= 5 ? 1 : fretted.reduce(math.min);
    final frets = math.max(4, highest - first + 1);
    final sideways = frets > 6;
    final chordShaped =
        cells.isNotEmpty &&
        cells.map((cell) => cell.string).toSet().length == cells.length;
    final atNut = first == 1;

    // Room for the marks before the nut and for the fret number beside it.
    final mark = math.min(
      sideways ? size.width * .06 : size.height * .17,
      26.0,
    );
    final acrossSpace = sideways ? size.height : size.width;
    final alongSpace = (sideways ? size.width : size.height) - mark;
    final numberSpace = sideways ? 0.0 : acrossSpace * .12;
    final stringGap = math.min(
      (acrossSpace - numberSpace * 2) / strings,
      sideways ? double.infinity : alongSpace / frets * 1.15,
    );
    final fretGap = alongSpace / (frets + .25);
    final across = stringGap * (strings - 1);
    final along = fretGap * frets;
    final origin = (acrossSpace - across) / 2;

    // [s] counts strings from the lowest, [f] frets from the nut.
    Offset at(double s, double f) {
      final a = origin + s * stringGap;
      final b = mark + f * fretGap;
      return sideways ? Offset(b, size.height - a) : Offset(a, b);
    }

    final line = Paint()
      ..color = palette.textMuted.withValues(alpha: .55)
      ..strokeWidth = math.max(.7, size.shortestSide * .008);
    for (var s = 0; s < strings; s++) {
      canvas.drawLine(
        at(s.toDouble(), 0),
        at(s.toDouble(), along / fretGap),
        line,
      );
    }
    for (var f = 0; f <= frets; f++) {
      canvas.drawLine(
        at(0, f.toDouble()),
        at(strings - 1.0, f.toDouble()),
        line,
      );
    }
    if (atNut) {
      canvas.drawLine(
        at(0, 0),
        at(strings - 1.0, 0),
        Paint()
          ..color = capo > 0 ? palette.emerald : palette.textSecondary
          ..strokeWidth = math.max(2, size.shortestSide * .035),
      );
    }
    // The first fret shown when away from the nut, or where the capo sits.
    final number = atNut ? (capo > 0 ? capo : null) : capo + first;
    if (number != null) {
      final fontSize = (size.shortestSide * .15).clamp(7.0, 15.0);
      final text = TextPainter(
        text: TextSpan(
          text: '$number',
          style: TextStyle(
            fontFamily: palette.fontFamily,
            color: atNut ? palette.emerald : palette.textMuted,
            fontSize: fontSize,
            fontWeight: FontWeight.w600,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final edge = at(0, atNut ? 0 : .5);
      text.paint(
        canvas,
        sideways
            ? Offset(0, 0)
            : Offset(
                math.max(0, edge.dx - stringGap * .6 - text.width),
                edge.dy - text.height / 2,
              ),
      );
      text.dispose();
    }

    final radius = math.min(stringGap, fretGap) * .36;
    final dot = Paint()..color = palette.sky;
    for (final cell in cells) {
      if (cell.fret == 0) continue;
      canvas.drawCircle(
        at(strings - 1.0 - cell.string, cell.fret - first + .5),
        radius,
        dot,
      );
    }
    final small = math.min(radius, mark * .3);
    final open = Paint()
      ..color = palette.textSecondary
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(1, small * .4);
    for (var string = 0; string < strings; string++) {
      final center = at(strings - 1.0 - string, -mark / fretGap * .5);
      if (cells.any((cell) => cell.string == string && cell.fret == 0)) {
        canvas.drawCircle(center, small, open);
      } else if (chordShaped && !cells.any((cell) => cell.string == string)) {
        final arm = Offset(small * .85, small * .85);
        final flipped = Offset(arm.dx, -arm.dy);
        canvas.drawLine(center - arm, center + arm, open);
        canvas.drawLine(center - flipped, center + flipped, open);
      }
    }
  }

  @override
  bool shouldRepaint(_FretShapePainter old) =>
      old.palette != palette || old.snapshot != snapshot;
}

// ─── Piano ───────────────────────────────────────────────────────────────────

class _KeysPainter extends CustomPainter {
  _KeysPainter(this.midis, this.palette);
  final Set<int> midis;
  final StudioPalette palette;

  static bool _isWhite(int midi) =>
      const {0, 2, 4, 5, 7, 9, 11}.contains(midi % 12);

  @override
  void paint(Canvas canvas, Size size) {
    var low = midis.isEmpty ? 60 : midis.reduce(math.min);
    var high = midis.isEmpty ? 60 : midis.reduce(math.max);
    if (!_isWhite(low)) low--;
    if (!_isWhite(high)) high++;
    // Only the stretch in use, with some keyboard around a close voicing.
    var whites = 0;
    for (var midi = low; midi <= high; midi++) {
      if (_isWhite(midi)) whites++;
    }
    for (var above = true; whites < 10; above = !above) {
      do {
        above ? high++ : low--;
      } while (!_isWhite(above ? high : low));
      whites++;
    }
    final width = size.width / whites;
    // Keys keep a keyboard's proportions in tall frames.
    final height = math.min(size.height, width * 6);
    final top = (size.height - height) / 2;
    final chosen = Paint()..color = palette.sky;
    final dot = Paint()..color = palette.onAccent;
    final radius = Radius.circular(width * .18);

    var x = 0.0;
    final blacks = <(int, double)>[];
    for (var midi = low; midi <= high; midi++) {
      if (!_isWhite(midi)) {
        blacks.add((midi, x));
        continue;
      }
      final key = RRect.fromRectAndCorners(
        Rect.fromLTWH(x, top, width - math.max(.6, width * .06), height),
        bottomLeft: radius,
        bottomRight: radius,
      );
      final selected = midis.contains(midi);
      canvas.drawRRect(
        key,
        selected ? chosen : (Paint()..color = const Color(0xFFE9EDEC)),
      );
      // A dot as well, so the choice is not colour alone.
      if (selected) {
        canvas.drawCircle(
          Offset(key.center.dx, key.bottom - width * .6),
          width * .22,
          dot,
        );
      }
      x += width;
    }
    for (final (midi, edge) in blacks) {
      final key = RRect.fromRectAndCorners(
        Rect.fromLTWH(edge - width * .33, top, width * .62, height * .6),
        bottomLeft: radius,
        bottomRight: radius,
      );
      canvas.drawRRect(key, Paint()..color = const Color(0xFF13191E));
      if (midis.contains(midi)) {
        canvas.drawRRect(key.deflate(math.max(.5, width * .07)), chosen);
      }
    }
  }

  @override
  bool shouldRepaint(_KeysPainter old) =>
      old.palette != palette ||
      old.midis.length != midis.length ||
      !old.midis.containsAll(midis);
}

// ─── Phrases ─────────────────────────────────────────────────────────────────

/// Notes of a roll or melody, cropped to the bars and pitches they use.
class _NotesPainter extends CustomPainter {
  _NotesPainter(this.notes, this.barTicks, this.palette);
  final List<({int start, int length, int midi})> notes;
  final int barTicks;
  final StudioPalette palette;

  @override
  void paint(Canvas canvas, Size size) {
    final bar = math.max(1, barTicks);
    var from = 0;
    var to = bar;
    var low = 60;
    var high = 71;
    if (notes.isNotEmpty) {
      from = notes.map((n) => n.start).reduce(math.min) ~/ bar * bar;
      final end = notes.map((n) => n.start + n.length).reduce(math.max);
      to = math.max(from + bar, (end + bar - 1) ~/ bar * bar);
      low = notes.map((n) => n.midi).reduce(math.min);
      high = notes.map((n) => n.midi).reduce(math.max);
      // A narrow phrase stays centred instead of filling the frame.
      final spare = math.max(0, 11 - (high - low));
      low -= spare ~/ 2;
      high += spare - spare ~/ 2;
    }
    final tick = size.width / (to - from);
    final row = size.height / (high - low + 1);
    final line = Paint()
      ..color = palette.glassBorder
      ..strokeWidth = .8;
    if ((to - from) ~/ bar <= 16) {
      for (var t = from + bar; t < to; t += bar) {
        final x = (t - from) * tick;
        canvas.drawLine(Offset(x, 0), Offset(x, size.height), line);
      }
    }
    if (notes.isEmpty) {
      canvas.drawLine(
        Offset(0, size.height / 2),
        Offset(size.width, size.height / 2),
        line,
      );
      return;
    }
    final height = row.clamp(1.5, size.height * .12);
    final paint = Paint()..color = palette.sky;
    for (final note in notes) {
      final x = (note.start - from) * tick;
      final y = (high - note.midi + .5) * row - height / 2;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(x, y, math.max(1.2, note.length * tick - .8), height),
          Radius.circular(height * .3),
        ),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_NotesPainter old) =>
      old.palette != palette || old.barTicks != barTicks || old.notes != notes;
}

class _DrumsPainter extends CustomPainter {
  _DrumsPainter(this.pattern, this.palette);
  final DrumPattern pattern;
  final StudioPalette palette;

  @override
  void paint(Canvas canvas, Size size) {
    // Kick at the bottom, like Writer's drum rows.
    final rows = [
      for (final lane in pattern.lanes.reversed)
        if (lane.activeTicks.isNotEmpty) lane,
    ];
    if (rows.isEmpty) {
      // An empty pattern still reads as drum rows waiting for hits.
      rows.addAll(pattern.lanes.reversed.take(3));
    }
    if (rows.isEmpty || pattern.lengthTicks <= 0) return;
    final row = math.min(size.height / rows.length, size.height / 3);
    final top = (size.height - row * rows.length) / 2;
    final step = size.width / pattern.lengthTicks;
    final height = math.min(row * .6, 14.0);
    final line = Paint()
      ..color = palette.glassBorder
      ..strokeWidth = .8;
    final hit = Paint()..color = palette.orange;
    for (final (i, lane) in rows.indexed) {
      final y = top + (i + .5) * row;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), line);
      for (final tick in lane.activeTicks) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(
              tick * step,
              y - height / 2,
              math.max(1.5, step * .75),
              height,
            ),
            const Radius.circular(1.5),
          ),
          hit,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_DrumsPainter old) =>
      old.palette != palette || old.pattern != pattern;
}

/// A whole song: one column per section, one line per lane.
class _SongPainter extends CustomPainter {
  _SongPainter(this.sections, this.palette);
  final List<SongSection> sections;
  final StudioPalette palette;

  @override
  void paint(Canvas canvas, Size size) {
    final ordered = [...sections]..sort((a, b) => a.order.compareTo(b.order));
    int bars(SongSection s) => math.max(1, s.lengthBars * s.repeat);
    final total = ordered.fold(0, (sum, s) => sum + bars(s));
    final lanes = ordered
        .map((s) => s.lanes.length)
        .reduce(math.max)
        .clamp(1, 8);
    final gap = ordered.length > 12 ? 1.0 : 3.0;
    final unit = (size.width - gap * (ordered.length - 1)) / total;
    if (unit <= 0) return;
    final row = size.height / lanes;
    final height = math.min(row * .62, 9.0);
    var x = 0.0;
    for (final section in ordered) {
      final width = bars(section) * unit;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(x, 0, width, size.height),
          const Radius.circular(3),
        ),
        Paint()..color = palette.glassBorder.withValues(alpha: .55),
      );
      final kinds = [...section.lanes]
        ..sort((a, b) => a.order.compareTo(b.order));
      for (final (i, lane) in kinds.take(lanes).indexed) {
        if (lane.blocks.isEmpty) continue;
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(
              x + width * .08,
              (i + .5) * row - height / 2,
              width * .84,
              height,
            ),
            const Radius.circular(2),
          ),
          Paint()
            ..color = lane.kind == SongLaneKind.drum
                ? palette.orange
                : palette.sky,
        );
      }
      x += width + gap;
    }
  }

  @override
  bool shouldRepaint(_SongPainter old) =>
      old.palette != palette || old.sections != sections;
}
