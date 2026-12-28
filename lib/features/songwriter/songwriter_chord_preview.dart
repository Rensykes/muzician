/// Read-only preview of a Writer bar's chords on its Harmony lane's
/// instrument: the shape the bar plays first, then other voicings of the same
/// chord, without leaving the Writer.
library;

import 'package:flutter/foundation.dart' show listEquals, setEquals;
import 'package:material_ui/material_ui.dart';

import '../../models/fretboard.dart';
import '../../models/harmony_lane_instrument.dart';
import '../../models/save_system.dart';
import '../../models/songwriter.dart';
import '../../schema/rules/fretboard_rules.dart' show tunings;
import '../../schema/rules/save_system_rules.dart' show resolveSaveInProject;
import '../../schema/rules/songwriter_bar_split_rules.dart' show barBeatLabel;
import '../../schema/rules/songwriter_chord_preview_rules.dart';
import '../../schema/rules/songwriter_playback_rules.dart'
    show chordMidiNotes, chordSegmentMidiNotes, snapshotMidiNotes;
import '../../theme/studio_theme.dart';
import '../../ui/core/muzician_dialog.dart';
import '../../utils/note_utils.dart';
import '../fretboard/chord_diagram.dart';
import '../piano/piano_chord_diagram.dart';
import 'songwriter_block_preview.dart' show writerSaveEntryForBlock;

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
    this.numeral,
    this.startLabel,
    this.spanTicks,
  });

  /// Chord symbol as the bar shows it.
  final String label;

  /// Roman numeral as the bar shows it, literal; null when unknown.
  final String? numeral;

  /// The beat a sub-bar chord starts on in its bar (`3`); null for a whole bar.
  final String? startLabel;

  /// How long a sub-bar chord lasts, in ticks; null for a whole bar.
  final int? spanTicks;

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

/// The chord a whole Writer bar plays, for the preview on [instrument]. Its
/// Harmony save's native shape (the block's own copy when the save is gone) is
/// the bar's shape when it is for that instrument; [onEdit] opens it there.
ChordPreviewChord previewChordForBlock({
  required SongBlock block,
  required SaveSystemState saveState,
  required HarmonyLaneInstrument instrument,
  required NoteSpelling spelling,
  ValueChanged<SaveEntry>? onEdit,
}) {
  final entry = writerSaveEntryForBlock(saveState, block);
  final save = entry?.snapshot ?? block.embedded;
  final label = displayChordSymbol(
    block.chordSymbol,
    block.chordRootPc,
    block.chordQuality,
    spelling,
  );
  final root = _rootName(block.chordRootPc);
  if (save is HarmonyChordSnapshot && save.harmonyInstrument == instrument) {
    return ChordPreviewChord(
      label: label ?? entry?.name ?? 'Chord',
      numeral: block.romanNumeral,
      root: root,
      quality: block.chordQuality,
      native: save.instrumentState,
      barMidis: snapshotMidiNotes(save.instrumentState),
      onOpen: entry == null || onEdit == null ? null : () => onEdit(entry),
    );
  }
  return ChordPreviewChord(
    label: label ?? 'Chord',
    numeral: block.romanNumeral,
    root: root,
    quality: block.chordQuality,
    barMidis: chordMidiNotes(block),
  );
}

/// One sub-bar chord of an imported bar, for the preview on [instrument]: its
/// library shape for that instrument when there is one, which [onShow] opens.
/// A part of a split bar that still plays the bar's chord has the bar's shape.
ChordPreviewChord previewChordForSegment({
  required SongBlock block,
  required ChordSegment segment,
  required SaveSystemState saveState,
  required HarmonyLaneInstrument instrument,
  required NoteSpelling spelling,
  required SongwriterConfig config,
  ValueChanged<SaveEntry>? onShow,
}) {
  final save = librarySavesForSegment(
    saveState,
    segment,
  ).where((save) => save.instrument == instrument).firstOrNull;
  final native =
      (save?.entry.snapshot as HarmonyChordSnapshot?)?.instrumentState ??
      _barShapeOfSegment(block, segment, saveState, instrument);
  return ChordPreviewChord(
    // Imported names stay literal, as the bar cell shows them; chords split
    // in the Writer follow the Sharps/Flats preference.
    label:
        (segment.authored
            ? displayChordSymbol(
                segment.chordSymbol,
                segment.chordRootPc,
                segment.chordQuality,
                spelling,
              )
            : segment.chordSymbol) ??
        save?.entry.name ??
        'Chord',
    position: segmentPositionLabel(block, segment, config),
    numeral: segment.romanNumeral,
    startLabel: barBeatLabel(
      segment.startTick,
      beatTicks: config.ticksPerBeat,
      measureTicks: config.measureTicks,
    ),
    spanTicks: segment.spanTicks,
    root: _rootName(segment.chordRootPc),
    quality: segment.chordQuality,
    native: native,
    barMidis: native == null
        ? chordSegmentMidiNotes(segment)
        : snapshotMidiNotes(native),
    onOpen: save == null || onShow == null ? null : () => onShow(save.entry),
  );
}

/// The native shape of [block]'s own chord when [segment] sounds exactly its
/// pitches, as the parts of a split bar do until they are changed.
InstrumentSnapshot? _barShapeOfSegment(
  SongBlock block,
  ChordSegment segment,
  SaveSystemState saveState,
  HarmonyLaneInstrument instrument,
) {
  final save =
      writerSaveEntryForBlock(saveState, block)?.snapshot ?? block.embedded;
  if (save is! HarmonyChordSnapshot || save.harmonyInstrument != instrument) {
    return null;
  }
  final midis = snapshotMidiNotes(save.instrumentState);
  return midis.isNotEmpty && listEquals(midis, [...segment.midiNotes]..sort())
      ? save.instrumentState
      : null;
}

/// The shape on [instrument] of the first of [voicings] that plays the notes
/// of [chord], or null. A voicing left on a bar whose chord has changed since,
/// or one that adds other notes (a third above), is not the chord's shape.
InstrumentSnapshot? attachedVoicingShape({
  required ChordPreviewChord chord,
  required List<SongBlock> voicings,
  required SaveSystemState saveState,
  required HarmonyLaneInstrument instrument,
}) {
  final pitchClasses = {for (final midi in chord.barMidis) midi % 12};
  for (final voicing in voicings) {
    final snapshot =
        writerSaveEntryForBlock(saveState, voicing)?.snapshot ??
        voicing.embedded;
    final native = snapshot is HarmonyChordSnapshot
        ? snapshot.instrumentState
        : snapshot;
    if (native == null || native.instrument != instrument.name) continue;
    if (setEquals(pitchClasses, {
      for (final midi in snapshotMidiNotes(native)) midi % 12,
    })) {
      return native;
    }
  }
  return null;
}

String? _rootName(int? pc) => pc == null ? null : chromaticNotes[pc % 12];

/// The Harmony library saves of a sub-bar chord that still resolve in the
/// selected project, Fretboard before Piano.
List<({HarmonyLaneInstrument instrument, SaveEntry entry})>
librarySavesForSegment(SaveSystemState state, ChordSegment segment) {
  final projectId = state.selectedProjectId;
  if (projectId == null) return const [];
  final found = [
    for (final saveId in {...segment.librarySaveIds, ?segment.saveId})
      if (resolveSaveInProject(state, projectId, saveId) case final entry?)
        if (entry.snapshot case final HarmonyChordSnapshot snapshot)
          (instrument: snapshot.harmonyInstrument, entry: entry),
  ];
  return [
    for (final instrument in HarmonyLaneInstrument.values)
      ...found.where((save) => save.instrument == instrument).take(1),
  ];
}

/// Where a sub-bar chord starts, as the section's bar and the beat in it:
/// `bar 1, beat 3`, or `beat 2.5` for an off-beat chord.
String segmentPositionLabel(
  SongBlock block,
  ChordSegment segment,
  SongwriterConfig config,
) {
  final bar = block.startBar + segment.startTick ~/ config.measureTicks + 1;
  final beat =
      (segment.startTick % config.measureTicks) / config.ticksPerBeat + 1;
  final beatLabel = beat == beat.roundToDouble()
      ? beat.toInt().toString()
      : beat.toStringAsFixed(2).replaceFirst(RegExp(r'0+$'), '');
  return 'bar $bar, beat $beatLabel';
}

/// A Writer chord symbol in the Sharps/Flats preference; literal names pass
/// through unchanged.
String? displayChordSymbol(
  String? symbol,
  int? rootPc,
  String? quality,
  NoteSpelling spelling,
) {
  if (symbol == null) return null;
  return formatRecognizedChordLabel(
    symbol: symbol,
    rootPc: rootPc ?? -1,
    quality: quality ?? '',
    spelling: spelling,
  );
}

/// One diagram of the preview with its caption and, for the fretboard, its
/// notes from the low string up.
typedef ChordPreviewView = ({Widget diagram, String caption, String? notes});

/// The bar's own shape of [chord] on [instrument] (or its first alternative),
/// as play-along draws it; null when there is nothing to draw. [voicing], a
/// shape attached to the bar, is drawn in place of the bar's own.
ChordPreviewView? chordPreviewBarView({
  required ChordPreviewChord chord,
  InstrumentSnapshot? voicing,
  required HarmonyLaneInstrument instrument,
  required NoteSpelling spelling,
  required TuningName tuning,
  required int capo,
  required int numFrets,
}) {
  final native = voicing ?? chord.native;
  if (instrument == HarmonyLaneInstrument.piano) {
    final shapes = pianoPreviewShapes(
      barMidis: voicing == null ? chord.barMidis : snapshotMidiNotes(voicing),
      root: chord.root,
      quality: chord.quality,
    );
    return shapes.isEmpty
        ? null
        : chordPreviewPianoView(chord, shapes.first, spelling);
  }
  final shapes = fretboardPreviewShapes(
    native: native is FretboardSnapshot ? native : null,
    root: chord.root,
    quality: chord.quality,
    tuning: tuning,
    capo: capo,
    numFrets: numFrets,
  );
  return shapes.isEmpty
      ? null
      : chordPreviewFretboardView(chord, shapes.first, spelling);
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

  @override
  Widget build(BuildContext context) {
    final palette = StudioPalette.of(context);
    final chord = widget.chords[_chord];
    final count = _shapeCount(_chord);
    final instrumentName = _isPiano ? 'Piano' : 'Fretboard';
    final view = count == 0
        ? null
        : _isPiano
        ? chordPreviewPianoView(
            chord,
            _pianoShapes(_chord)[_shape],
            widget.spelling,
          )
        : chordPreviewFretboardView(
            chord,
            _fretboardShapes(_chord)[_shape],
            widget.spelling,
          );

    return MuzicianDialog(
      key: const Key('chordPreviewDialog'),
      titleWidget: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 10,
            crossAxisAlignment: WrapCrossAlignment.end,
            children: [
              Text(chord.label, key: const Key('chordPreviewTitle')),
              if ((chord.numeral ?? '').isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 3),
                  child: Text(
                    chord.numeral!,
                    key: const Key('chordPreviewNumeral'),
                    style: TextStyle(
                      color: palette.violet,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            [instrumentName, ?chord.position].join(' · '),
            style: TextStyle(
              color: palette.textSecondary,
              fontSize: 12,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: 320,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (widget.chords.length > 1) ...[
                _ChordSlotSelector(
                  chords: widget.chords,
                  selected: _chord,
                  onSelect: _selectChord,
                ),
                const SizedBox(height: 16),
              ],
              if (view == null)
                Container(
                  padding: const EdgeInsets.symmetric(vertical: 32),
                  decoration: BoxDecoration(
                    color: palette.surface,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    'No $instrumentName shape for this chord.',
                    key: const Key('chordPreviewEmpty'),
                    textAlign: TextAlign.center,
                    style: TextStyle(color: palette.textSecondary),
                  ),
                )
              else ...[
                SizedBox(
                  height: _isPiano ? 150 : 200,
                  child: FittedBox(child: view.diagram),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    _StepButton(
                      buttonKey: const Key('chordPreviewPrevious'),
                      tooltip: 'Previous voicing',
                      icon: Icons.chevron_left,
                      onPressed: count > 1 ? () => _step(-1) : null,
                    ),
                    Expanded(
                      child: Column(
                        children: [
                          Text(
                            view.caption,
                            key: const Key('chordPreviewCaption'),
                            textAlign: TextAlign.center,
                            maxLines: 2,
                            style: TextStyle(
                              color: palette.textPrimary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${_shape + 1} of $count',
                            key: const Key('chordPreviewCount'),
                            style: TextStyle(
                              color: palette.textMuted,
                              fontSize: 12,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    _StepButton(
                      buttonKey: const Key('chordPreviewNext'),
                      tooltip: 'Next voicing',
                      icon: Icons.chevron_right,
                      onPressed: count > 1 ? () => _step(1) : null,
                    ),
                  ],
                ),
                if (view.notes case final notes?) ...[
                  const SizedBox(height: 8),
                  Text(
                    notes,
                    key: const Key('chordPreviewNotes'),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: palette.textSecondary,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 1.5,
                      wordSpacing: 4,
                    ),
                  ),
                ],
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
}

/// The chords of a split bar as one segmented control, each segment as wide
/// as its chord lasts, labelled with the beat it starts on.
class _ChordSlotSelector extends StatelessWidget {
  const _ChordSlotSelector({
    required this.chords,
    required this.selected,
    required this.onSelect,
  });

  final List<ChordPreviewChord> chords;
  final int selected;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final palette = StudioPalette.of(context);
    return Container(
      height: 56,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: palette.glassBorder),
      ),
      clipBehavior: Clip.antiAlias,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < chords.length; i++)
            Expanded(
              flex: chords[i].spanTicks ?? 1,
              child: Semantics(
                selected: i == selected,
                button: true,
                label:
                    '${chords[i].label}'
                    '${chords[i].startLabel == null ? '' : ', beat ${chords[i].startLabel}'}',
                excludeSemantics: true,
                child: InkWell(
                  key: Key('chordPreviewChord_$i'),
                  onTap: () => onSelect(i),
                  child: Container(
                    decoration: BoxDecoration(
                      color: i == selected
                          ? palette.sky.withValues(alpha: 0.14)
                          : null,
                      border: Border(
                        left: i == 0
                            ? BorderSide.none
                            : BorderSide(color: palette.glassBorder),
                        bottom: BorderSide(
                          color: i == selected
                              ? palette.sky
                              : Colors.transparent,
                          width: 3,
                        ),
                      ),
                    ),
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            chords[i].label,
                            maxLines: 1,
                            style: TextStyle(
                              color: i == selected
                                  ? palette.sky
                                  : palette.textPrimary,
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        if (chords[i].startLabel case final beat?)
                          Text(
                            'beat $beat',
                            maxLines: 1,
                            overflow: TextOverflow.fade,
                            softWrap: false,
                            style: TextStyle(
                              color: palette.textMuted,
                              fontSize: 11,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// A 44px square step button with a visible outline.
class _StepButton extends StatelessWidget {
  const _StepButton({
    required this.buttonKey,
    required this.tooltip,
    required this.icon,
    required this.onPressed,
  });

  final Key buttonKey;
  final String tooltip;
  final IconData icon;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final palette = StudioPalette.of(context);
    return IconButton(
      key: buttonKey,
      tooltip: tooltip,
      onPressed: onPressed,
      icon: Icon(icon),
      style: IconButton.styleFrom(
        fixedSize: const Size(44, 44),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(8),
          side: BorderSide(
            color: onPressed == null
                ? palette.glassBorder.withValues(alpha: 0.5)
                : palette.glassBorder,
          ),
        ),
      ),
    );
  }
}

/// [shape] of [chord] as a fretboard diagram, with its caption and notes.
ChordPreviewView chordPreviewFretboardView(
  ChordPreviewChord chord,
  FretboardPreviewShape shape,
  NoteSpelling spelling,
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
  return (
    diagram: diagram,
    caption: caption,
    notes: midis.map((m) => _noteName(m, spelling)).join(' '),
  );
}

/// [shape] of [chord] as a keyboard card with its caption; the card already
/// lists the notes, so there is no separate notes line.
ChordPreviewView chordPreviewPianoView(
  ChordPreviewChord chord,
  PianoPreviewShape shape,
  NoteSpelling spelling,
) {
  final noteLabels = [for (final m in shape.midis) _noteName(m, spelling)];
  final diagram = PianoChordDiagram(
    midis: shape.midis,
    rootPc: chord.root == null ? null : noteToPC[toSharp(chord.root!)],
    label: chord.label,
    noteLabels: noteLabels,
    isSelected: shape.fromBar,
    onPress: () {},
  );
  final bass = formatMidiNoteLabel(shape.midis.first, spelling: spelling);
  final caption = shape.fromBar
      ? 'This bar · $bass'
      : '${shape.inversion == 0 ? 'Root position' : 'Inversion ${shape.inversion}'} · $bass';
  return (diagram: diagram, caption: caption, notes: null);
}

String _noteName(int midi, NoteSpelling spelling) =>
    formatRootChoiceLabel(chromaticNotes[midi % 12], spelling: spelling);
