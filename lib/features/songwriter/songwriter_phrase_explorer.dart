import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../models/arrangement_content.dart';
import '../../models/harmonic_analysis.dart';
import '../../models/songwriter.dart';
import '../../schema/rules/instrument_voicing_search_rules.dart';
import '../../schema/rules/songwriter_play_along_notes_rules.dart';
import '../../store/fretboard_store.dart';
import '../../store/settings_store.dart';
import '../../theme/studio_theme.dart';
import '../../utils/note_player.dart';
import '../../utils/note_utils.dart';
import '../piano/piano_keyboard.dart';
import 'songwriter_play_along.dart';

/// A read-only snapshot of the unsaved roll, not a performance-target edit.
class SongwriterPhraseExplorer extends ConsumerStatefulWidget {
  const SongwriterPhraseExplorer({
    super.key,
    required this.pattern,
    required this.config,
    required this.performance,
    required this.selectedIds,
    required this.bars,
    required this.initialBar,
  });

  final NotePattern pattern;
  final SongwriterConfig config;
  final WriterMelodyPerformance? performance;
  final Set<String> selectedIds;
  final int bars;
  final int initialBar;

  @override
  ConsumerState<SongwriterPhraseExplorer> createState() =>
      _PhraseExplorerState();
}

class _PhraseExplorerState extends ConsumerState<SongwriterPhraseExplorer> {
  late int _bar = widget.initialBar;
  late bool _selection = widget.selectedIds.isNotEmpty;
  late bool _guitar =
      widget.performance?.fretboardPositionsByNoteId.isNotEmpty ?? false;
  final _excluded = <int>{};
  int _position = 0;

  void _changeScope(int bar, {bool selection = false}) {
    if (!mounted) return;
    setState(() {
      _bar = bar;
      _selection = selection;
      _excluded.clear();
      _position = 0;
    });
  }

  void _togglePitch(int midi) {
    if (!mounted) return;
    setState(() {
      if (!_excluded.remove(midi)) _excluded.add(midi);
      _position = 0;
    });
  }

  void _showGuitar(bool guitar) {
    if (mounted) setState(() => _guitar = guitar);
  }

  @override
  Widget build(BuildContext context) {
    final palette = StudioPalette.of(context);
    final spelling = ref.watch(settingsProvider.select((s) => s.noteSpelling));
    String label(int midi) => formatMidiNoteLabel(midi, spelling: spelling);
    final ticks = widget.config.measureTicks;
    final start = _bar * ticks;
    final notes = widget.pattern.notes
        .where(
          (n) => _selection
              ? widget.selectedIds.contains(n.id)
              : n.startTick < start + ticks &&
                    n.startTick + n.durationTicks > start,
        )
        .toList();
    final pitches = notes.map((n) => n.midiNote).toSet().toList()..sort();
    final active = pitches.where((m) => !_excluded.contains(m)).toSet();
    final root = widget.config.keyRoot;
    final scale = widget.config.keyScaleName;
    final suggestions = chordCandidatesContainingPitchClasses(
      active.map((m) => chromaticNotes[m % 12]),
      scaleRoot: root == null ? null : chromaticNotes[root],
      scaleName: scale,
    );
    final keyLabel = root == null || scale == null
        ? null
        : '${formatRootChoiceLabel(chromaticNotes[root], spelling: spelling)} $scale';
    String symbol(ChordSearchIdentity chord) => formatChordSymbol(
      ChordDetectionResult(root: chord.root, quality: chord.quality),
      spelling: spelling,
    );
    final preview = pitches.isEmpty
        ? null
        : _guitar
        ? _fretboard(
            notes.where((n) => active.contains(n.midiNote)).toList(),
            label,
          )
        : _piano(pitches, active, notes, label);

    if (palette.isStudio) {
      return _flowSheet(
        palette,
        preview: preview,
        controls: _flowControls(
          palette,
          pitches: pitches,
          active: active,
          label: label,
          keyLabel: keyLabel,
          suggestions: suggestions,
          symbol: symbol,
        ),
      );
    }

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Explore phrase',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
                IconButton(
                  tooltip: 'Close exploration',
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            Flexible(
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Wrap(
                      alignment: WrapAlignment.center,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (widget.selectedIds.isNotEmpty)
                          ChoiceChip(
                            label: const Text('Selection'),
                            selected: _selection,
                            onSelected: (value) =>
                                _changeScope(_bar, selection: value),
                          ),
                        IconButton(
                          tooltip: 'Previous bar',
                          onPressed: _bar > 0
                              ? () => _changeScope(_bar - 1)
                              : null,
                          icon: const Icon(Icons.chevron_left),
                        ),
                        TextButton(
                          onPressed: _selection
                              ? () => _changeScope(_bar)
                              : null,
                          child: Text(
                            'Bar ${_bar + 1} / ${widget.bars}',
                            style: TextStyle(color: palette.textPrimary),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Next bar',
                          onPressed: _bar + 1 < widget.bars
                              ? () => _changeScope(_bar + 1)
                              : null,
                          icon: const Icon(Icons.chevron_right),
                        ),
                      ],
                    ),
                    if (preview == null)
                      const Text(
                        'No notes here. Choose another bar or draw notes in the roll.',
                      )
                    else ...[
                      Wrap(
                        alignment: WrapAlignment.center,
                        spacing: 8,
                        children: [
                          for (final guitar in [false, true])
                            ChoiceChip(
                              label: Text(guitar ? 'Fretboard' : 'Piano'),
                              selected: _guitar == guitar,
                              onSelected: (_) => _showGuitar(guitar),
                            ),
                        ],
                      ),
                      preview,
                      Text(
                        'Include pitches',
                        style: TextStyle(color: palette.textSecondary),
                      ),
                      Wrap(
                        spacing: 6,
                        children: [
                          for (final midi in pitches)
                            FilterChip(
                              key: Key('phrasePitch_$midi'),
                              label: Text(label(midi)),
                              selected: active.contains(midi),
                              onSelected: (_) => _togglePitch(midi),
                            ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Text(
                        keyLabel == null
                            ? 'Harmony ideas'
                            : 'Harmony ideas · $keyLabel',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      if (active.isEmpty)
                        const Text('Include a pitch to see suggestions.')
                      else if (suggestions.isEmpty)
                        const Text(
                          'No chord fits these pitches and the current key. Try fewer pitches.',
                        )
                      else ...[
                        const Text(
                          'Tap to listen. Nothing is added to Writer.',
                        ),
                        Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          children: [
                            for (final chord in suggestions.take(8))
                              OutlinedButton.icon(
                                key: Key('phraseChord_${chord.id}'),
                                onPressed: () => _audition(chord),
                                icon: const Icon(
                                  Icons.volume_up_outlined,
                                  size: 17,
                                ),
                                label: Text(symbol(chord)),
                              ),
                          ],
                        ),
                      ],
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _flowScope(StudioPalette p) {
    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 8,
      children: [
        if (widget.selectedIds.isNotEmpty)
          Semantics(
            selected: _selection,
            child: TextButton(
              style: _pitchStyle(p, _selection),
              onPressed: () => _changeScope(_bar, selection: !_selection),
              child: const Text('Selection'),
            ),
          ),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              tooltip: 'Previous bar',
              onPressed: _bar > 0 ? () => _changeScope(_bar - 1) : null,
              icon: const Icon(Icons.chevron_left_rounded),
            ),
            Flexible(
              child: TextButton(
                onPressed: _selection ? () => _changeScope(_bar) : null,
                style: TextButton.styleFrom(
                  foregroundColor: p.textSecondary,
                  disabledForegroundColor: p.textPrimary,
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                ),
                child: Text(
                  'Bar ${_bar + 1} / ${widget.bars}',
                  style: const TextStyle(
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ),
            IconButton(
              tooltip: 'Next bar',
              onPressed: _bar + 1 < widget.bars
                  ? () => _changeScope(_bar + 1)
                  : null,
              icon: const Icon(Icons.chevron_right_rounded),
            ),
          ],
        ),
      ],
    );
  }

  Widget _flowViews(StudioPalette p) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: p.scaffoldBg,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          for (final guitar in [false, true])
            Expanded(
              child: Semantics(
                selected: _guitar == guitar,
                child: TextButton(
                  style: TextButton.styleFrom(
                    foregroundColor: _guitar == guitar
                        ? p.onAccent
                        : p.textSecondary,
                    backgroundColor: _guitar == guitar ? p.sky : p.scaffoldBg,
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                  ),
                  onPressed: () => _showGuitar(guitar),
                  child: Text(guitar ? 'Fretboard' : 'Piano'),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _flowTitle(StudioPalette p, bool short) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          widget.pattern.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: p.sky,
            fontSize: 12,
            fontWeight: FontWeight.w700,
            letterSpacing: 1,
          ),
        ),
        Text(
          'Explore phrase',
          style: TextStyle(
            fontSize: short ? 22 : 26,
            fontWeight: FontWeight.w700,
            letterSpacing: -.8,
            color: p.textPrimary,
          ),
        ),
      ],
    );
  }

  Widget _flowSheet(
    StudioPalette p, {
    required Widget? preview,
    required Widget controls,
  }) {
    final scope = _flowScope(p);
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * .94,
      ),
      child: ColoredBox(
        color: p.surface,
        child: SafeArea(
          child: LayoutBuilder(
            builder: (context, bounds) {
              final wide = bounds.maxWidth >= 660;
              final inset = wide ? 24.0 : 16.0;
              final short = bounds.maxHeight < 440;
              final inline =
                  !wide &&
                  preview != null &&
                  widget.selectedIds.isEmpty &&
                  bounds.maxWidth >=
                      380 * MediaQuery.textScalerOf(context).scale(14) / 14;
              final instrument = Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: short ? 8 : 12,
                children: [
                  if (!wide && !inline) scope,
                  if (preview == null)
                    Text(
                      'No notes here. Choose another bar or draw notes in the roll.',
                      style: TextStyle(color: p.textSecondary),
                    )
                  else ...[
                    if (inline)
                      Row(
                        spacing: 8,
                        children: [
                          Expanded(child: scope),
                          Expanded(child: _flowViews(p)),
                        ],
                      )
                    else
                      _flowViews(p),
                    preview,
                  ],
                ],
              );
              Widget scroll(Widget child) => SingleChildScrollView(
                primary: false,
                padding: EdgeInsets.only(bottom: short ? 4 : 24),
                child: child,
              );
              // The wide preview stays in place while the musician browses
              // suggestions. On a phone the whole sheet has one scroll axis.
              final body = wide && preview != null
                  ? Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 24,
                      children: [
                        Expanded(flex: 11, child: scroll(instrument)),
                        Expanded(flex: 9, child: scroll(controls)),
                      ],
                    )
                  : scroll(
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        spacing: 16,
                        children: [instrument, if (preview != null) controls],
                      ),
                    );
              return Padding(
                padding: EdgeInsets.fromLTRB(inset, short ? 4 : 16, inset, 0),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(child: _flowTitle(p, short)),
                        if (wide)
                          ConstrainedBox(
                            constraints: BoxConstraints(
                              maxWidth: bounds.maxWidth * .52,
                            ),
                            child: scope,
                          ),
                        IconButton(
                          tooltip: 'Close exploration',
                          onPressed: () => Navigator.pop(context),
                          icon: const Icon(Icons.close_rounded),
                        ),
                      ],
                    ),
                    SizedBox(height: short ? 4 : 16),
                    Flexible(child: body),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  ButtonStyle _pitchStyle(StudioPalette p, bool included) =>
      TextButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 10),
        backgroundColor: included ? p.dialogBg : p.scaffoldBg,
        foregroundColor: included ? p.sky : p.textSecondary,
        side: BorderSide(color: included ? p.sky : p.glassBorder),
      );

  Widget _flowControls(
    StudioPalette p, {
    required List<int> pitches,
    required Set<int> active,
    required String Function(int) label,
    required String? keyLabel,
    required List<ChordSearchIdentity> suggestions,
    required String Function(ChordSearchIdentity) symbol,
  }) {
    final heading = TextStyle(
      fontFamily: p.fontFamily,
      color: p.textPrimary,
      fontWeight: FontWeight.w700,
      letterSpacing: -.4,
      fontSize: 19,
    );
    final detail = TextStyle(
      color: p.textSecondary,
      fontSize: 13,
      height: 1.4,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          alignment: WrapAlignment.spaceBetween,
          spacing: 8,
          children: [
            Text('Include pitches', style: heading),
            Text('${active.length} / ${pitches.length}', style: detail),
          ],
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final midi in pitches)
              Semantics(
                selected: active.contains(midi),
                child: TextButton.icon(
                  key: Key('phrasePitch_$midi'),
                  style: _pitchStyle(p, active.contains(midi)),
                  icon: Icon(
                    active.contains(midi)
                        ? Icons.check_rounded
                        : Icons.add_rounded,
                    size: 16,
                  ),
                  label: Text(label(midi)),
                  onPressed: () => _togglePitch(midi),
                ),
              ),
          ],
        ),
        Divider(height: 32, color: p.glassBorder),
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          children: [
            Text('Harmony ideas', style: heading),
            if (keyLabel != null)
              Text(
                keyLabel,
                style: detail.copyWith(
                  color: p.orange,
                  fontWeight: FontWeight.w600,
                ),
              ),
          ],
        ),
        const SizedBox(height: 4),
        if (active.isEmpty)
          Text('Include a pitch to see suggestions.', style: detail)
        else if (suggestions.isEmpty)
          Text(
            'No chord fits these pitches and the current key. Try fewer pitches.',
            style: detail,
          )
        else ...[
          Text('Tap to listen. Nothing is added to Writer.', style: detail),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final chord in suggestions.take(8))
                TextButton.icon(
                  key: Key('phraseChord_${chord.id}'),
                  onPressed: () => _audition(chord),
                  style: TextButton.styleFrom(
                    minimumSize: const Size(88, 48),
                    backgroundColor: p.dialogBg,
                    foregroundColor: p.textPrimary,
                    textStyle: heading,
                  ),
                  icon: Icon(Icons.volume_up_outlined, size: 18, color: p.sky),
                  label: Text(
                    symbol(chord),
                    semanticsLabel: 'Listen to ${symbol(chord)}',
                  ),
                ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _piano(
    List<int> pitches,
    Set<int> active,
    List<NotePatternNote> notes,
    String Function(int) label,
  ) {
    final range = melodyPianoRange(pitches.first, pitches.last);
    final keyboard = PianoKeyboard(
      key: ValueKey(range),
      hideToolbar: true,
      controlledMidiNotes: active,
      controlledRangeStartMidi: range.start,
      controlledRangeEndMidi: range.end,
    );
    if (!StudioPalette.of(context).isStudio) {
      return SizedBox(height: pianoKeyboardHeight, child: keyboard);
    }
    final count = notes.where((n) => active.contains(n.midiNote)).length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        keyboard,
        if (active.isNotEmpty)
          _readout(
            active.length == 1
                ? label(active.first)
                : '${label(active.first)} – ${label(active.last)}',
            count == 1 ? '1 note' : '$count notes',
          ),
      ],
    );
  }

  Widget _fretboard(List<NotePatternNote> notes, String Function(int) label) {
    final fitted = fitFretboardPositions(
      pattern: widget.pattern.copyWith(notes: notes),
      savedPositions:
          widget.performance?.fretboardPositionsByNoteId ?? const {},
      state: ref.watch(fretboardProvider),
    );
    final p = StudioPalette.of(context);
    final board = MelodyFretboardView(
      key: const Key('phraseFretboard'),
      height: 200,
      fitted: fitted,
    );
    if (p.isStudio) {
      // A pitch can have several saved fingerings. Keep each distinct one
      // available without turning a long passage into a paragraph of frets.
      final fingerings = {
        for (final note in fitted)
          (
            '${label(note.midiNote)}${note.octaveShift == 0 ? '' : ' → ${label(note.displayedMidiNote)}'}',
            'String ${note.position.stringIndex + 1} · fret ${note.position.fret}',
          ),
      }.toList();
      if (fingerings.isEmpty) return board;
      final index = _position.clamp(0, fingerings.length - 1);
      final (pitch, location) = fingerings[index];
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          board,
          _readout(pitch, location, index: index, positions: fingerings.length),
        ],
      );
    }
    final positions = <String>{
      for (final note in fitted)
        '${label(note.midiNote)}${note.octaveShift == 0 ? '' : ' → ${label(note.displayedMidiNote)}'}'
            ' · string ${note.position.stringIndex + 1}, fret ${note.position.fret}',
    };
    return Column(
      children: [
        board,
        if (positions.isNotEmpty)
          Text(
            positions.join('  /  '),
            style: Theme.of(context).textTheme.bodySmall,
          ),
        const SizedBox(height: 12),
      ],
    );
  }

  Widget _readout(
    String pitch,
    String detail, {
    int index = 0,
    int positions = 1,
  }) {
    final p = StudioPalette.of(context);
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 48),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              liveRegion: true,
              child: Wrap(
                spacing: 12,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    pitch,
                    style: TextStyle(
                      color: p.sky,
                      fontSize: 24,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -.6,
                    ),
                  ),
                  Text(
                    detail,
                    style: TextStyle(color: p.textSecondary, fontSize: 14),
                  ),
                ],
              ),
            ),
          ),
          if (positions > 1)
            for (final delta in [-1, 1])
              IconButton(
                tooltip: delta < 0 ? 'Previous fingering' : 'Next fingering',
                onPressed: index + delta < 0 || index + delta >= positions
                    ? null
                    : () {
                        if (mounted) setState(() => _position = index + delta);
                      },
                icon: Icon(
                  delta < 0
                      ? Icons.chevron_left_rounded
                      : Icons.chevron_right_rounded,
                ),
              ),
        ],
      ),
    );
  }

  void _audition(ChordSearchIdentity chord) {
    final volume = ref.read(settingsProvider).noteVolume;
    final root = 48 + noteToPC[chord.root]!;
    for (final interval in chordIntervals[chord.quality]!) {
      NotePlayer.instance.previewNote(root + interval, volume: volume);
    }
  }
}
