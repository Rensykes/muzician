/// Read-only preview of a Writer bar's chords on its Harmony lane's
/// instrument: the shape the bar plays first, then other voicings of the same
/// chord, without leaving the Writer.
library;

import 'package:flutter/material.dart';

import '../../models/fretboard.dart';
import '../../models/harmony_lane_instrument.dart';
import '../../models/save_system.dart';
import '../../schema/rules/fretboard_rules.dart' show tunings;
import '../../schema/rules/songwriter_chord_preview_rules.dart';
import '../../theme/studio_theme.dart';
import '../../ui/core/muzician_dialog.dart';
import '../../utils/note_utils.dart';
import '../fretboard/chord_diagram.dart';
import '../piano/piano_chord_diagram.dart';

/// One chord of a bar, as the preview shows it.
class ChordPreviewChord {
  const ChordPreviewChord({
    required this.label,
    this.position,
    this.root,
    this.quality,
    this.native,
    this.barMidis = const [],
    this.onOpen,
  });

  /// Chord symbol as the bar shows it.
  final String label;

  /// Where a sub-bar chord starts (`bar 2, beat 3`); null for a whole bar.
  final String? position;

  /// Root note name and quality, when the chord is a recognized one.
  final String? root;
  final String? quality;

  /// The native Fretboard or Piano selection the bar plays, if any.
  final InstrumentSnapshot? native;

  /// The pitches the bar plays, lowest first.
  final List<int> barMidis;

  /// Opens the chord in its instrument screen; null hides the action.
  final VoidCallback? onOpen;
}

/// Shows [chords] on [instrument] in a dialog that stays open until the user
/// taps outside it or closes it. Fretboard alternatives use [tuning], [capo]
/// and [numFrets] when a chord has no fretboard shape of its own.
Future<void> showChordPreview({
  required BuildContext context,
  required HarmonyLaneInstrument instrument,
  required List<ChordPreviewChord> chords,
  required NoteSpelling spelling,
  required TuningName tuning,
  required int capo,
  required int numFrets,
}) => showStudioDialog<void>(
  context: context,
  builder: (context) => ChordPreviewDialog(
    instrument: instrument,
    chords: chords,
    spelling: spelling,
    tuning: tuning,
    capo: capo,
    numFrets: numFrets,
  ),
);

class ChordPreviewDialog extends StatefulWidget {
  const ChordPreviewDialog({
    super.key,
    required this.instrument,
    required this.chords,
    required this.spelling,
    required this.tuning,
    required this.capo,
    required this.numFrets,
  });

  final HarmonyLaneInstrument instrument;
  final List<ChordPreviewChord> chords;
  final NoteSpelling spelling;
  final TuningName tuning;
  final int capo;
  final int numFrets;

  @override
  State<ChordPreviewDialog> createState() => _ChordPreviewDialogState();
}

class _ChordPreviewDialogState extends State<ChordPreviewDialog> {
  int _chord = 0;
  int _shape = 0;
  final _fretboard = <int, List<FretboardPreviewShape>>{};
  final _piano = <int, List<PianoPreviewShape>>{};

  bool get _isPiano => widget.instrument == HarmonyLaneInstrument.piano;

  List<FretboardPreviewShape> _fretboardShapes(int index) =>
      _fretboard.putIfAbsent(index, () {
        final chord = widget.chords[index];
        return fretboardPreviewShapes(
          native: chord.native is FretboardSnapshot
              ? chord.native as FretboardSnapshot
              : null,
          root: chord.root,
          quality: chord.quality,
          tuning: widget.tuning,
          capo: widget.capo,
          numFrets: widget.numFrets,
        );
      });

  List<PianoPreviewShape> _pianoShapes(int index) =>
      _piano.putIfAbsent(index, () {
        final chord = widget.chords[index];
        return pianoPreviewShapes(
          barMidis: chord.barMidis,
          root: chord.root,
          quality: chord.quality,
        );
      });

  int _shapeCount(int index) =>
      _isPiano ? _pianoShapes(index).length : _fretboardShapes(index).length;

  void _selectChord(int index) => setState(() {
    _chord = index;
    _shape = 0;
  });

  void _step(int delta) {
    final count = _shapeCount(_chord);
    if (count < 2) return;
    setState(() => _shape = (_shape + delta) % count);
  }

  String _note(int midi) => formatRootChoiceLabel(
    chromaticNotes[midi % 12],
    spelling: widget.spelling,
  );

  @override
  Widget build(BuildContext context) {
    final palette = StudioPalette.of(context);
    final chord = widget.chords[_chord];
    final count = _shapeCount(_chord);
    final instrumentName = _isPiano ? 'Piano' : 'Fretboard';
    final (diagram, caption, notes) = count == 0
        ? (null, null, null)
        : _isPiano
        ? _pianoView(chord, _pianoShapes(_chord)[_shape])
        : _fretboardView(chord, _fretboardShapes(_chord)[_shape]);

    return MuzicianDialog(
      key: const Key('chordPreviewDialog'),
      titleWidget: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(chord.label, key: const Key('chordPreviewTitle')),
          Text(
            [instrumentName, ?chord.position].join(' · '),
            style: TextStyle(color: palette.textSecondary, fontSize: 12),
          ),
        ],
      ),
      content: SizedBox(
        width: 300,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (widget.chords.length > 1) ...[
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    for (var i = 0; i < widget.chords.length; i++)
                      ChoiceChip(
                        key: Key('chordPreviewChord_$i'),
                        label: Text(widget.chords[i].label),
                        selected: i == _chord,
                        onSelected: (_) => _selectChord(i),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
              ],
              if (diagram == null)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 24),
                  child: Text(
                    'No $instrumentName shape for this chord.',
                    key: const Key('chordPreviewEmpty'),
                    textAlign: TextAlign.center,
                    style: TextStyle(color: palette.textSecondary),
                  ),
                )
              else ...[
                SizedBox(
                  height: _isPiano ? 150 : 190,
                  child: FittedBox(child: diagram),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    IconButton(
                      key: const Key('chordPreviewPrevious'),
                      tooltip: 'Previous voicing',
                      onPressed: count > 1 ? () => _step(-1) : null,
                      icon: const Icon(Icons.chevron_left),
                    ),
                    Expanded(
                      child: Column(
                        children: [
                          Text(
                            caption!,
                            key: const Key('chordPreviewCaption'),
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: palette.textPrimary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          Text(
                            '${_shape + 1} of $count',
                            key: const Key('chordPreviewCount'),
                            style: TextStyle(
                              color: palette.textSecondary,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      key: const Key('chordPreviewNext'),
                      tooltip: 'Next voicing',
                      onPressed: count > 1 ? () => _step(1) : null,
                      icon: const Icon(Icons.chevron_right),
                    ),
                  ],
                ),
                if (notes != null)
                  Text(
                    notes,
                    key: const Key('chordPreviewNotes'),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: palette.textSecondary,
                      fontSize: 12,
                    ),
                  ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        if (chord.onOpen != null)
          MuzicianDialogButton(
            'Open in $instrumentName',
            buttonKey: const Key('chordPreviewOpen'),
            onPressed: () {
              Navigator.of(context).pop();
              chord.onOpen!();
            },
          ),
        MuzicianDialogButton(
          'Close',
          buttonKey: const Key('chordPreviewClose'),
          emphasis: MuzicianDialogEmphasis.primary,
          onPressed: () => Navigator.of(context).pop(),
        ),
      ],
    );
  }

  (Widget, String, String?) _fretboardView(
    ChordPreviewChord chord,
    FretboardPreviewShape shape,
  ) {
    final strings = tunings[shape.tuning]!.strings;
    final capo = shape.capo;
    // The diagram draws an open nut: show the capo as that nut, as the
    // Fretboard voicing cards do.
    final diagram = ChordDiagram(
      voicing: ChordVoicing(
        positions: [
          for (final fret in shape.voicing.positions)
            fret == null ? null : fret - capo,
        ],
        baseFret: shape.voicing.baseFret > capo
            ? shape.voicing.baseFret - capo
            : 0,
      ),
      rootNote: chord.root == null ? null : toSharp(chord.root!),
      openNotes: [
        for (final string in strings)
          chromaticNotes[(string.midiNote + capo) % 12],
      ],
      isSelected: shape.fromBar,
      onPress: () {},
      labels: fretboardPreviewLabels(
        shape,
        root: chord.root,
        quality: chord.quality,
      ),
    );
    // Read like the diagram: a shape that reaches the nut (or the capo) with
    // open strings is in open position, anything else starts at its fret.
    final reachesNut = shape.voicing.baseFret <= capo + 1;
    final where = reachesNut && shape.voicing.positions.contains(capo)
        ? (capo == 0 ? 'open position' : 'open at capo $capo')
        : 'fret ${shape.voicing.baseFret}';
    final caption = shape.fromBar ? 'This bar · $where' : 'Voicing · $where';
    final midis = [
      for (var index = strings.length - 1; index >= 0; index--)
        if (index < shape.voicing.positions.length)
          if (shape.voicing.positions[index] case final fret?)
            strings[index].midiNote + fret,
    ];
    return (diagram, caption, midis.map(_note).join(' '));
  }

  /// The keyboard card already lists the notes, so no separate notes line.
  (Widget, String, String?) _pianoView(
    ChordPreviewChord chord,
    PianoPreviewShape shape,
  ) {
    final noteLabels = shape.midis.map(_note).toList();
    final diagram = PianoChordDiagram(
      midis: shape.midis,
      rootPc: chord.root == null ? null : noteToPC[toSharp(chord.root!)],
      label: chord.label,
      noteLabels: noteLabels,
      isSelected: shape.fromBar,
      onPress: () {},
    );
    final bass = formatMidiNoteLabel(
      shape.midis.first,
      spelling: widget.spelling,
    );
    final caption = shape.fromBar
        ? 'This bar · $bass'
        : '${shape.inversion == 0 ? 'Root position' : 'Inversion ${shape.inversion}'} · $bass';
    return (diagram, caption, null);
  }
}
