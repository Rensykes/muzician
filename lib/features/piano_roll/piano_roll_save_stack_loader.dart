/// PianoRollSaveStackLoader – picks a save from the Library and stacks its
/// notes in the piano roll.
library;

import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../models/piano_roll.dart';
import '../../models/save_system.dart';
import '../../models/songwriter.dart' show SongwriterProjectSnapshot;
import '../../schema/rules/piano_roll_import_rules.dart' as import_rules;
import '../../schema/rules/piano_roll_rules.dart' as rules;
import '../../schema/rules/save_library_rules.dart';
import '../../store/piano_roll_store.dart';
import '../../store/save_system_store.dart';
import '../../store/settings_store.dart';
import '../../theme/studio_theme.dart';
import '../../ui/core/muzician_dialog.dart';
import '../../ui/library_sheet.dart';
import '../../ui/save_browser_panel.dart';
import '../../ui/save_library_dialogs.dart' show LibraryChip;
import '../../ui/save_previews/save_preview_thumbnail.dart';
import '../../ui/transport_strip.dart' show tickToBarBeatDisplay;
import '../../utils/note_utils.dart';

const _stackTicks = 4;

/// MIDI notes [save] adds between [lo] and [hi]: as saved when [exact],
/// otherwise one of each note, moved inside the range.
List<int> _stackMidis(
  SaveEntry save, {
  required bool exact,
  int lo = 0,
  int hi = 127,
}) {
  final snapshot = save.snapshot;
  return import_rules.extractSnapshotImportMidis(
        // A chord kept for Writer holds its shape one level down.
        snapshot is HarmonyChordSnapshot ? snapshot.instrumentState : snapshot,
        exactPitchClassMode: exact,
        lo: lo,
        hi: hi,
      ) ??
      const [];
}

/// Whether [save] is something to stack. Phrases are loaded whole from the
/// Library, and a version is a whole song.
bool _canStack(SaveEntry save) => switch (save.snapshot) {
  PianoRollSnapshot() || SongwriterProjectSnapshot() => false,
  final snapshot =>
    snapshot.selectedNotes.isNotEmpty ||
        _stackMidis(save, exact: true).isNotEmpty,
};

class PianoRollSaveStackLoader extends ConsumerStatefulWidget {
  final VoidCallback? onStackAdded;
  const PianoRollSaveStackLoader({super.key, this.onStackAdded});

  @override
  ConsumerState<PianoRollSaveStackLoader> createState() =>
      _PianoRollSaveStackLoaderState();
}

class _PianoRollSaveStackLoaderState
    extends ConsumerState<PianoRollSaveStackLoader> {
  String? _pickedId;
  bool _exact = true;

  void _pick(SaveEntry save) {
    HapticFeedback.selectionClick();
    FocusScope.of(context).unfocus();
    final roll = ref.read(pianoRollProvider);
    setState(() {
      _pickedId = save.id;
      // Start from what works: a shape can lie outside the visible range.
      _exact = _visibleMidis(save, roll, exact: true).isNotEmpty;
    });
  }

  List<int> _visibleMidis(
    SaveEntry save,
    PianoRollState roll, {
    required bool exact,
  }) => _stackMidis(
    save,
    exact: exact,
    lo: roll.pitchRangeStart,
    hi: roll.pitchRangeEnd,
  );

  /// The selected column, else right after the last note.
  int _startTick(PianoRollState roll) {
    final selected = roll.selectedColumnTick;
    if (selected != null) return selected;
    final lastTick =
        rules.totalTicks(roll.config.timeSignature, roll.config.totalMeasures) -
        1;
    final end = roll.notes.fold<int>(
      0,
      (acc, note) => max(acc, note.startTick + note.durationTicks),
    );
    return end.clamp(0, lastTick);
  }

  Future<void> _add(SaveEntry save) async {
    final roll = ref.read(pianoRollProvider);
    final notifier = ref.read(pianoRollProvider.notifier);
    final midis = _visibleMidis(save, roll, exact: _exact);
    if (midis.isEmpty) return;
    final startTick = _startTick(roll);
    final close = LibrarySheetScope.maybeOf(context)?.close;

    final conflicting = [
      for (final note in roll.notes)
        if (note.startTick == startTick) note,
    ];
    if (conflicting.isNotEmpty) {
      final overwrite = await _askAboutConflict(conflicting.length);
      if (overwrite == null || !mounted) return;
      if (overwrite) {
        for (final note in conflicting) {
          notifier.removeNote(note.id);
        }
      }
    }

    notifier.addNoteStack(midis, startTick, _stackTicks);
    notifier.selectColumn(startTick);

    // Centre the visible range on the added notes.
    final center = ((midis.reduce(min) + midis.reduce(max)) / 2).round();
    final span = roll.pitchRangeEnd - roll.pitchRangeStart;
    final rangeStart = max(rules.minMidi, center - span ~/ 2);
    notifier.setPitchRange(rangeStart, min(rules.maxMidi, rangeStart + span));

    HapticFeedback.mediumImpact();
    widget.onStackAdded?.call();
    // The stack is what the user came for: show it.
    if (close != null) {
      close();
    } else {
      setState(() => _pickedId = null);
    }
  }

  /// True to replace the notes already in the column, false to keep them, null
  /// to add nothing.
  Future<bool?> _askAboutConflict(int count) => showStudioDialog<bool>(
    context: context,
    builder: (ctx) => MuzicianDialog(
      title: 'Notes already present',
      content: Text(
        '$count note${count == 1 ? '' : 's'} already exist at this column. '
        'What would you like to do?',
      ),
      actions: [
        MuzicianDialogButton('Cancel', onPressed: () => Navigator.pop(ctx)),
        MuzicianDialogButton(
          'Keep both',
          emphasis: MuzicianDialogEmphasis.primary,
          onPressed: () => Navigator.pop(ctx, false),
        ),
        MuzicianDialogButton(
          'Overwrite',
          color: StudioPalette.of(ctx).orange,
          onPressed: () => Navigator.pop(ctx, true),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final picked = ref.watch(
      saveSystemProvider.select(
        (state) => state.saves.where((s) => s.id == _pickedId).firstOrNull,
      ),
    );
    return Stack(
      fit: StackFit.passthrough,
      children: [
        // Kept while a save is placed, so that going back finds the same list.
        Offstage(
          offstage: picked != null,
          child: SaveBrowserPanel(
            title: 'Add from Library',
            accepts: _canStack,
            emptyMessage:
                'No chords to add yet.\n'
                'Save one on Fretboard or Piano to find it here.',
            onPick: _pick,
          ),
        ),
        if (picked != null) _buildPlacement(context, picked),
      ],
    );
  }

  Widget _buildPlacement(BuildContext context, SaveEntry save) {
    final palette = StudioPalette.of(context);
    final roll = ref.watch(pianoRollProvider);
    final spelling = ref.watch(settingsProvider.select((s) => s.noteSpelling));
    final midis = _visibleMidis(save, roll, exact: _exact);
    final left = _exact
        ? _stackMidis(save, exact: true).length - midis.length
        : 0;
    final scale = save.snapshot.pendingScale;
    final muted = TextStyle(color: palette.textMuted, fontSize: 13);
    final warning = TextStyle(color: palette.orange, fontSize: 13);
    Widget content({required bool short}) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // A short sheet keeps its height for the choices.
        if (!short) ...[
          SavePreviewThumbnail(
            snapshot: save.snapshot,
            width: double.infinity,
            height: 120,
          ),
          const SizedBox(height: 12),
        ],
        Text(
          saveSubtitle(save, spelling),
          style: TextStyle(color: palette.textSecondary, fontSize: 15),
        ),
        if (scale != null)
          Text(
            'Scale: ${formatRootChoiceLabel(scale.root, spelling: spelling)} '
            '${scale.scaleName}',
            style: muted,
          ),
        const SizedBox(height: 16),
        Semantics(
          header: true,
          child: Text(
            'Placement',
            style: TextStyle(
              color: palette.textPrimary,
              fontSize: 14,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        const SizedBox(height: 4),
        Wrap(
          spacing: 8,
          children: [
            for (final (label, exact) in const [
              ('Exact MIDI', true),
              ('Pitch Class', false),
            ])
              LibraryChip(
                label: label,
                selected: _exact == exact,
                onTap: () => setState(() => _exact = exact),
              ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          _exact
              ? 'The notes as they were saved, octaves included.'
              : 'One of each note, inside the visible range.',
          style: muted,
        ),
        const SizedBox(height: 12),
        if (midis.isEmpty)
          Text(
            _exact
                ? 'No exact positions in the visible range. Try Pitch Class.'
                : 'No notes fit the visible range.',
            style: warning,
          )
        else
          Text(
            [
              for (final midi in midis)
                formatMidiNoteLabel(midi, spelling: spelling),
            ].join(' · '),
            style: TextStyle(color: palette.textPrimary, fontSize: 15),
          ),
        if (midis.isNotEmpty && left > 0)
          Text(
            '$left note${left == 1 ? '' : 's'} outside the visible range will '
            'be left out.',
            style: warning,
          ),
      ],
    );
    final position = tickToBarBeatDisplay(
      _startTick(roll),
      roll.config.timeSignature,
    );
    return LayoutBuilder(
      builder: (context, box) {
        Widget centred(Widget child) => Center(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: child,
          ),
        );
        final body = Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
          child: centred(
            content(short: box.hasBoundedHeight && box.maxHeight < 420),
          ),
        );
        return Column(
          mainAxisSize: box.hasBoundedHeight
              ? MainAxisSize.max
              : MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const SizedBox(width: 6),
                IconButton(
                  key: const Key('rollStackBack'),
                  tooltip: 'Back to the Library',
                  onPressed: () => setState(() => _pickedId = null),
                  icon: Icon(
                    Icons.arrow_back_rounded,
                    size: 22,
                    color: palette.textSecondary,
                  ),
                ),
                Expanded(child: LibraryHeader(title: save.name)),
              ],
            ),
            if (box.hasBoundedHeight)
              Expanded(child: SingleChildScrollView(child: body))
            else
              body,
            Padding(
              padding: EdgeInsets.fromLTRB(
                16,
                8,
                16,
                max(12, MediaQuery.paddingOf(context).bottom),
              ),
              child: centred(
                FilledButton(
                  key: const Key('rollStackAdd'),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(46),
                  ),
                  onPressed: midis.isEmpty ? null : () => _add(save),
                  child: Text('Add stack at $position'),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}
