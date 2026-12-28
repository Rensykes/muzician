/// Isolated Piano Roll editor host for one Writer melody pattern.
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/piano_roll.dart';
import '../../models/arrangement_content.dart';
import '../../models/songwriter.dart';
import '../../schema/rules/piano_roll_rules.dart' as piano_roll_rules;
import '../../schema/rules/pattern_bridge_rules.dart' as bridge;
import '../../schema/rules/save_system_rules.dart' show isValidSaveName;
import '../../schema/rules/songwriter_rules.dart'
    show melodyMaxBars, quantizeMelodyPatternLength;
import '../../store/piano_roll_store.dart';
import '../../store/settings_store.dart';
import '../../store/songwriter_store.dart';
import '../../theme/studio_theme.dart';
import '../../ui/core/muzician_dialog.dart';
import '../piano_roll/piano_roll_screen_v2.dart';
import 'songwriter_phrase_explorer.dart';

/// Identifies the one just-created Writer placement eligible for its initial
/// Piano Roll duration expansion. Existing-pattern editors should omit it.
class SongwriterMelodyInitialPlacement {
  const SongwriterMelodyInitialPlacement({
    required this.sectionId,
    required this.laneId,
    required this.blockId,
  });

  final String sectionId;
  final String laneId;
  final String blockId;
}

class _SeededPianoRollNotifier extends PianoRollNotifier {
  _SeededPianoRollNotifier(this.seedState);
  final PianoRollState seedState;

  @override
  PianoRollState build() => seedState;
}

Future<void> showSongwriterMelodyPatternEditor({
  required BuildContext context,
  required String patternId,
  SongwriterMelodyInitialPlacement? initialPlacement,
  ({String sectionId, String laneId, String blockId})? source,
}) => Navigator.of(context).push(
  MaterialPageRoute<void>(
    fullscreenDialog: true,
    builder: StudioRouteTheme.builder(
      context,
      (_) => _SongwriterMelodyPatternEditor(
        patternId: patternId,
        initialPlacement: initialPlacement,
        source: source,
      ),
    ),
  ),
);

class _SongwriterMelodyPatternEditor extends ConsumerStatefulWidget {
  const _SongwriterMelodyPatternEditor({
    required this.patternId,
    this.initialPlacement,
    this.source,
  });

  final String patternId;
  final SongwriterMelodyInitialPlacement? initialPlacement;
  final ({String sectionId, String laneId, String blockId})? source;

  @override
  ConsumerState<_SongwriterMelodyPatternEditor> createState() =>
      _SongwriterMelodyPatternEditorState();
}

class _SongwriterMelodyPatternEditorState
    extends ConsumerState<_SongwriterMelodyPatternEditor> {
  ProviderContainer? _isolatedContainer;
  ProviderSubscription<PianoRollState>? _barSubscription;
  int? _barCount;
  int? _projectMeasureTicks;
  String? _draftName;
  bool _saving = false;

  @override
  void dispose() {
    _barSubscription?.close();
    _isolatedContainer?.dispose();
    super.dispose();
  }

  void _ensureContainer(NotePattern pattern, SongwriterConfig config) {
    if (_isolatedContainer != null) return;
    final seedState = bridge.pianoRollStateFromNotePattern(
      pattern,
      tempo: config.tempo,
      timeSignature: TimeSignature(
        beatsPerMeasure: config.beatsPerBar,
        beatUnit: config.beatUnit,
      ),
    );
    _barCount = seedState.config.totalMeasures;
    _projectMeasureTicks = config.measureTicks;
    _draftName = pattern.name;
    final app = ProviderScope.containerOf(context, listen: false);
    final container = ProviderContainer(
      overrides: [
        pianoRollProvider.overrideWith(
          () => _SeededPianoRollNotifier(seedState),
        ),
        settingsProvider.overrideWith(() => SharedSettingsNotifier(app)),
      ],
    );
    _barSubscription = container.listen(pianoRollProvider, (previous, next) {
      final measures = next.config.totalMeasures;
      final minimumBars = _lastNoteBar(next);
      final previousMinimumBars = previous == null
          ? null
          : _lastNoteBar(previous);
      if (!mounted) return;
      if (measures != _barCount || minimumBars != previousMinimumBars) {
        setState(() => _barCount = measures);
      }
    });
    _isolatedContainer = container;
  }

  int _lastNoteBar(PianoRollState state) {
    // The embedded roll can change its own time signature, so the guard must
    // follow the roll's live bar size rather than the host project's.
    final measureTicks = piano_roll_rules.ticksPerMeasure(
      state.config.timeSignature,
    );
    if (measureTicks <= 0) return 1;
    var furthestEndTick = 0;
    for (final note in state.notes) {
      final endTick = note.startTick + note.durationTicks;
      if (endTick > furthestEndTick) furthestEndTick = endTick;
    }
    if (furthestEndTick <= 0) return 1;
    final bars = (furthestEndTick + measureTicks - 1) ~/ measureTicks;
    return bars.clamp(1, melodyMaxBars);
  }

  void _setBars(int bars) {
    final container = _isolatedContainer;
    if (container == null) return;
    final minimumBars = _lastNoteBar(container.read(pianoRollProvider));
    final nextBars = bars.clamp(minimumBars, melodyMaxBars);
    container.read(pianoRollProvider.notifier).setTotalMeasures(nextBars);
  }

  Future<void> _rename(NotePattern pattern) async {
    final name = await showStudioDialog<String>(
      context: context,
      builder: (_) =>
          _MelodyNameDialog(initialName: _draftName ?? pattern.name),
    );
    if (!mounted || name == null || name.isEmpty) return;
    setState(() => _draftName = name);
  }

  NotePattern _draft(NotePattern pattern) {
    final state = _isolatedContainer!.read(pianoRollProvider);
    final measureTicks =
        _projectMeasureTicks ??
        ref.read(songwriterProvider).config.measureTicks;
    final draftedName = (_draftName ?? pattern.name).trim();
    return quantizeMelodyPatternLength(
      bridge.notePatternFromPianoRollState(
        state,
        patternId: pattern.id,
        patternName: draftedName.isEmpty ? pattern.name : draftedName,
        minimumLengthTicks: pattern.lengthTicks,
        highlightedNotesOverride: pattern.highlightedNotes,
      ),
      measureTicks,
    );
  }

  void _explore(NotePattern pattern) {
    final roll = _isolatedContainer!.read(pianoRollProvider);
    final project = ref.read(songwriterProvider);
    final selected = roll.selectedNoteIds;
    final scope = selected.isEmpty
        ? roll.notes
        : roll.notes.where((n) => selected.contains(n.id));
    final tick =
        (selected.isEmpty ? roll.selectedColumnTick : null) ??
        (scope.isEmpty
            ? 0
            : scope.map((n) => n.startTick).reduce((a, b) => a < b ? a : b));
    final bars = roll.config.totalMeasures;
    final draft = _draft(pattern);
    final flow = StudioPalette.of(context).isStudio;
    showStudioModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      constraints: flow
          ? const BoxConstraints(maxWidth: 1000)
          : BoxConstraints(
              maxHeight: MediaQuery.sizeOf(context).height * .94,
              maxWidth: 680,
            ),
      builder: (_) => SongwriterPhraseExplorer(
        pattern: draft,
        performance: project.melodyPerformancesByPatternId[pattern.id],
        config: project.config,
        selectedIds: selected,
        bars: bars,
        initialBar: (tick ~/ project.config.measureTicks).clamp(0, bars - 1),
      ),
    );
  }

  void _save(NotePattern pattern) {
    final updated = _draft(pattern);
    ref
        .read(songwriterProvider.notifier)
        .saveMelodyPattern(
          updated,
          initialPlacement: widget.initialPlacement == null
              ? null
              : (
                  sectionId: widget.initialPlacement!.sectionId,
                  laneId: widget.initialPlacement!.laneId,
                  blockId: widget.initialPlacement!.blockId,
                ),
        );
    Navigator.pop(context);
  }

  Future<void> _saveVariation(NotePattern pattern) async {
    final source = widget.source!;
    final draft = _draft(pattern);
    if (draft.notes.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Add notes before saving a variation.')),
      );
      return;
    }
    final name = await showStudioDialog<String>(
      context: context,
      builder: (_) => _MelodyNameDialog(
        initialName: '${draft.name} variation',
        variation: true,
      ),
    );
    if (name == null || !mounted) return;
    setState(() => _saving = true);
    final writer = ref.read(songwriterProvider.notifier);
    final bool saved;
    try {
      saved = await writer.saveMelodyVariation(
        sectionId: source.sectionId,
        laneId: source.laneId,
        blockId: source.blockId,
        variation: draft.copyWith(name: name),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    if (!saved) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            writer.lastHarmonyMutationError ??
                'Could not save the variation. Your edits are still here.',
          ),
        ),
      );
      return;
    }
    Navigator.pop(context);
    messenger.showSnackBar(
      SnackBar(
        content: Text('Saved “$name” on a muted track. Use Mixer to compare.'),
      ),
    );
  }

  Widget _barsHeader(StudioPalette palette, int bars, int minimumBars) {
    final valueStyle = TextStyle(
      color: palette.textPrimary,
      fontSize: 15,
      fontWeight: FontWeight.w700,
      fontFeatures: palette.isStudio
          ? const [FontFeature.tabularFigures()]
          : null,
    );
    final canDecrease = bars > minimumBars;
    final canIncrease = bars < melodyMaxBars;
    final hint = !canDecrease
        ? 'Minimum $minimumBars, maximum $melodyMaxBars. '
              'Cannot decrease because the melody reaches bar $minimumBars.'
        : !canIncrease
        ? 'Minimum $minimumBars, maximum $melodyMaxBars. '
              'Cannot increase beyond $melodyMaxBars.'
        : 'Minimum $minimumBars, maximum $melodyMaxBars.';
    return Semantics(
      key: const Key('melodyBarsSemantics'),
      container: true,
      label: 'Bars',
      value: '$bars of $melodyMaxBars',
      hint: hint,
      increasedValue: canIncrease ? '${bars + 1}' : null,
      decreasedValue: canDecrease ? '${bars - 1}' : null,
      onIncrease: canIncrease ? () => _setBars(bars + 1) : null,
      onDecrease: canDecrease ? () => _setBars(bars - 1) : null,
      child: Container(
        decoration: palette.isStudio
            ? null
            : BoxDecoration(
                color: palette.surface,
                border: Border(bottom: BorderSide(color: palette.glassBorder)),
              ),
        padding: palette.isStudio
            ? null
            : const EdgeInsets.symmetric(horizontal: 4),
        child: Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 2,
          runSpacing: 2,
          children: [
            ExcludeSemantics(
              child: Text(
                'Bars',
                key: const Key('melodyBarsLabel'),
                style: TextStyle(
                  color: palette.textSecondary,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            IconButton(
              key: const Key('melodyBarsDecrease'),
              onPressed: canDecrease ? () => _setBars(bars - 1) : null,
              tooltip: 'Fewer bars',
              icon: const Icon(Icons.remove_rounded, size: 20),
              color: palette.textPrimary,
              disabledColor: palette.textDim,
            ),
            ExcludeSemantics(
              child: Text(
                '$bars',
                key: const Key('melodyBarsValue'),
                style: valueStyle,
              ),
            ),
            IconButton(
              key: const Key('melodyBarsIncrease'),
              onPressed: canIncrease ? () => _setBars(bars + 1) : null,
              tooltip: 'More bars',
              icon: const Icon(Icons.add_rounded, size: 20),
              color: palette.textPrimary,
              disabledColor: palette.textDim,
            ),
          ],
        ),
      ),
    );
  }

  Widget _flowHeader(
    StudioPalette palette,
    NotePattern pattern,
    Widget bars,
    bool canSaveCopy,
  ) {
    final name = _draftName ?? pattern.name;
    final title = Row(
      children: [
        const CloseButton(),
        Flexible(
          child: Tooltip(
            message: name,
            child: Text(
              name,
              key: const Key('melodyEditorName'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: palette.textPrimary,
                fontSize: 22,
                fontWeight: FontWeight.w700,
                letterSpacing: -.6,
              ),
            ),
          ),
        ),
        IconButton(
          key: const Key('renameWriterMelodyPattern'),
          onPressed: () => _rename(pattern),
          tooltip: 'Rename melody',
          icon: const Icon(Icons.edit_outlined, size: 18),
          color: palette.textMuted,
        ),
      ],
    );
    final explore = TextButton.icon(
      key: const Key('exploreWriterPhrase'),
      onPressed: () => _explore(pattern),
      style: TextButton.styleFrom(
        backgroundColor: palette.dialogBg,
        foregroundColor: palette.sky,
      ),
      icon: const Icon(Icons.travel_explore, size: 18),
      label: const Text('Explore'),
    );
    final save = Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 8,
      children: [
        if (canSaveCopy)
          Flexible(
            flex: 4,
            child: Tooltip(
              message: 'Save as variation',
              child: OutlinedButton(
                key: const Key('saveWriterVariation'),
                onPressed: () => _saveVariation(pattern),
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  side: BorderSide(color: palette.glassBorder),
                ),
                child: const Text('Save copy', textAlign: TextAlign.center),
              ),
            ),
          ),
        Flexible(
          flex: 3,
          child: FilledButton(
            key: const Key('saveWriterMelodyPattern'),
            onPressed: () => _save(pattern),
            child: Text(canSaveCopy ? 'Update' : 'Save'),
          ),
        ),
      ],
    );
    return LayoutBuilder(
      builder: (context, bounds) {
        final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
        final wide = bounds.maxWidth >= 760 * scale;
        final inset = wide ? 24.0 : 16.0;
        final separateSave = bounds.maxWidth < 364 * scale;
        return DecoratedBox(
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: palette.glassBorder)),
          ),
          child: Padding(
            padding: EdgeInsets.fromLTRB(inset, 8, inset, 8),
            child: Column(
              spacing: 8,
              children: [
                Row(
                  spacing: 12,
                  children: [
                    Expanded(child: title),
                    if (wide) bars,
                    if (!separateSave) explore,
                    if (wide) save,
                  ],
                ),
                if (separateSave)
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    runSpacing: 8,
                    children: [bars, explore, save],
                  )
                else if (!wide)
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      bars,
                      Flexible(child: save),
                    ],
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final project = ref.watch(songwriterProvider);
    final pattern = project.melodyPatterns
        .where((candidate) => candidate.id == widget.patternId)
        .firstOrNull;
    if (pattern == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) Navigator.pop(context);
      });
      return const Scaffold(body: SizedBox.shrink());
    }
    _ensureContainer(pattern, project.config);
    final palette = StudioPalette.of(context);
    final rollState = _isolatedContainer!.read(pianoRollProvider);
    final minimumBars = _lastNoteBar(rollState);
    final storedBars = _barCount ?? rollState.config.totalMeasures;
    final bars = storedBars < minimumBars ? minimumBars : storedBars;
    final canSaveCopy = widget.source != null && pattern.notes.isNotEmpty;
    final flow = palette.isStudio;

    return PopScope(
      canPop: !_saving,
      child: Scaffold(
        backgroundColor: flow ? palette.scaffoldBg : palette.surface,
        // Only the name dialog accepts text. Keep the canvas behind it stable
        // when the landscape keyboard takes up most of the screen.
        resizeToAvoidBottomInset: !flow,
        appBar: flow
            ? null
            : AppBar(
                backgroundColor: palette.surface,
                title: Text(
                  _draftName ?? pattern.name,
                  key: const Key('melodyEditorName'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                actions: [
                  IconButton(
                    key: const Key('renameWriterMelodyPattern'),
                    onPressed: _saving ? null : () => _rename(pattern),
                    tooltip: 'Rename melody',
                    icon: const Icon(Icons.edit_outlined, size: 20),
                    color: palette.textSecondary,
                  ),
                  TextButton.icon(
                    key: const Key('saveWriterMelodyPattern'),
                    onPressed: _saving ? null : () => _save(pattern),
                    icon: const Icon(Icons.save_outlined, size: 18),
                    label: Text(canSaveCopy ? 'Update' : 'Save'),
                    style: TextButton.styleFrom(foregroundColor: palette.sky),
                  ),
                  const SizedBox(width: 4),
                ],
              ),
        body: AbsorbPointer(
          absorbing: _saving,
          child: UncontrolledProviderScope(
            container: _isolatedContainer!,
            child: SafeArea(
              top: flow,
              bottom: flow,
              left: flow,
              right: flow,
              maintainBottomViewPadding: flow,
              child: Column(
                children: [
                  if (flow)
                    _flowHeader(
                      palette,
                      pattern,
                      _barsHeader(palette, bars, minimumBars),
                      canSaveCopy,
                    )
                  else
                    Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      alignment: WrapAlignment.spaceBetween,
                      children: [
                        _barsHeader(palette, bars, minimumBars),
                        TextButton.icon(
                          key: const Key('exploreWriterPhrase'),
                          onPressed: () => _explore(pattern),
                          style: TextButton.styleFrom(
                            minimumSize: const Size(44, 44),
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                          ),
                          icon: const Icon(Icons.travel_explore, size: 18),
                          label: const Text('Explore'),
                        ),
                        if (canSaveCopy)
                          Tooltip(
                            message: 'Save as variation',
                            child: TextButton(
                              key: const Key('saveWriterVariation'),
                              onPressed: () => _saveVariation(pattern),
                              style: TextButton.styleFrom(
                                minimumSize: const Size(44, 44),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                ),
                              ),
                              child: const Text('Save copy'),
                            ),
                          ),
                      ],
                    ),
                  if (_saving) const LinearProgressIndicator(),
                  const Expanded(
                    child: PianoRollScreenV2(
                      showScale: false,
                      showSavePanels: false,
                      showBackground: false,
                      lockTiming: true,
                      showSound: false,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _MelodyNameDialog extends StatefulWidget {
  const _MelodyNameDialog({required this.initialName, this.variation = false});

  final String initialName;
  final bool variation;

  @override
  State<_MelodyNameDialog> createState() => _MelodyNameDialogState();
}

class _MelodyNameDialogState extends State<_MelodyNameDialog> {
  late final TextEditingController _controller;
  String? _error;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialName);
    _controller.selection = TextSelection(
      baseOffset: 0,
      extentOffset: widget.initialName.length,
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _controller.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Enter a melody name.');
      return;
    }
    if (widget.variation && !isValidSaveName(name)) {
      setState(() => _error = 'Use at most 80 characters.');
      return;
    }
    Navigator.pop(context, name);
  }

  @override
  Widget build(BuildContext context) {
    final palette = StudioPalette.of(context);
    return MuzicianDialog(
      title: widget.variation ? 'Save as variation' : 'Rename melody',
      content: TextField(
        key: const Key('melodyNameField'),
        controller: _controller,
        autofocus: true,
        textCapitalization: TextCapitalization.sentences,
        textInputAction: TextInputAction.done,
        style: TextStyle(color: palette.textPrimary),
        decoration: InputDecoration(
          hintText: 'Melody name',
          helperText: widget.variation
              ? 'Save the entire edited phrase on a new muted track. The original and linked copies stay unchanged.'
              : null,
          helperMaxLines: 6,
          hintStyle: TextStyle(color: palette.textMuted),
          errorText: _error,
        ),
        onChanged: (_) {
          if (_error != null) setState(() => _error = null);
        },
        onSubmitted: (_) => _submit(),
      ),
      actions: [
        MuzicianDialogButton(
          'Cancel',
          buttonKey: const Key('melodyNameCancel'),
          onPressed: () => Navigator.pop(context),
        ),
        MuzicianDialogButton(
          widget.variation ? 'Save copy' : 'Save',
          emphasis: MuzicianDialogEmphasis.primary,
          buttonKey: const Key('melodyNameApply'),
          onPressed: _submit,
        ),
      ],
    );
  }
}
