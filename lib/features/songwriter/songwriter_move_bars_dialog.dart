/// "Move bars to new section" — choose a bar interval of a section and move
/// it, with every lane's content, into a new section placed right after it.
///
/// Bar numbers in the dialog are 1-based and inclusive ("from bar" … "to
/// bar"); the store takes the 0-based half-open interval. Refusals from
/// `barIntervalMoveProblem` print under the fields and disable Move, so an
/// interval that would cut an audio clip or a repeating pattern lane is
/// explained before anything changes.
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../schema/rules/songwriter_section_split_rules.dart';
import '../../store/songwriter_store.dart';
import '../../theme/studio_theme.dart';
import '../../ui/core/muzician_dialog.dart';
import 'songwriter_undo.dart';

/// Shows the dialog for [sectionId]; on Move, applies the move through the
/// store and shows the shared Undo snackbar. Returns without touching the
/// project when cancelled.
Future<void> showMoveBarsToNewSectionDialog(
  BuildContext context,
  WidgetRef ref, {
  required String sectionId,
}) async {
  final moved = await showStudioDialog<bool>(
    context: context,
    builder: (_) => _MoveBarsDialog(sectionId: sectionId),
  );
  if (moved != true || !context.mounted) return;
  final notifier = ref.read(songwriterProvider.notifier);
  final revision = notifier.historyRevision;
  showUndoSnack(
    context,
    'Bars moved to a new section',
    historyRevision: notifier.historyRevisionListenable,
    expectedRevision: revision,
    onUndo: () => notifier.undo(ifRevision: revision),
  );
}

class _MoveBarsDialog extends ConsumerStatefulWidget {
  const _MoveBarsDialog({required this.sectionId});

  final String sectionId;

  @override
  ConsumerState<_MoveBarsDialog> createState() => _MoveBarsDialogState();
}

class _MoveBarsDialogState extends ConsumerState<_MoveBarsDialog> {
  final _fromController = TextEditingController();
  final _toController = TextEditingController();
  final _labelController = TextEditingController();
  bool _initialized = false;

  @override
  void dispose() {
    _fromController.dispose();
    _toController.dispose();
    _labelController.dispose();
    super.dispose();
  }

  int? get _sectionLength {
    final section = ref
        .read(songwriterProvider)
        .sections
        .where((candidate) => candidate.id == widget.sectionId)
        .firstOrNull;
    return section?.lengthBars;
  }

  String? _problem() {
    final length = _sectionLength;
    if (length == null) return 'That section is no longer available.';
    final from = int.tryParse(_fromController.text.trim());
    final to = int.tryParse(_toController.text.trim());
    if (from == null || to == null) return 'Enter bar numbers.';
    if (from < 1 || to > length || from > to) {
      return 'Choose bars between 1 and $length.';
    }
    return barIntervalMoveProblem(
      ref.read(songwriterProvider),
      sectionId: widget.sectionId,
      fromBar: from - 1,
      toBarExclusive: to,
      projectDefault: ref
          .read(songwriterProvider.notifier)
          .projectDefaultHarmonyInstrumentForSelectedProject,
    );
  }

  void _move() {
    final from = int.tryParse(_fromController.text.trim());
    final to = int.tryParse(_toController.text.trim());
    if (from == null || to == null || _problem() != null) return;
    final label = _labelController.text;
    final moved = ref
        .read(songwriterProvider.notifier)
        .moveBarsToNewSection(
          sectionId: widget.sectionId,
          fromBar: from - 1,
          toBarExclusive: to,
          label: label.isEmpty ? null : label,
        );
    if (!mounted) return;
    HapticFeedback.mediumImpact();
    Navigator.of(context).pop(moved);
  }

  @override
  Widget build(BuildContext context) {
    final length = _sectionLength;
    if (length != null && !_initialized) {
      _initialized = true;
      _fromController.text = '1';
      // Default to everything but the last bar: a valid, movable interval
      // the user can adjust, instead of the refused whole section.
      _toController.text = '${length > 1 ? length - 1 : 1}';
    }
    final problem = _problem();
    final palette = StudioPalette.of(context);
    return MuzicianDialog(
      title: 'Move bars to new section',
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'The bars move, with every lane, into a new section right '
            'after this one. Blocks crossing a boundary are split there; '
            'an audio clip or a repeating pattern lane stops a move that '
            'would cut it.',
            style: TextStyle(color: palette.textSecondary),
          ),
          const SizedBox(height: 16),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: TextField(
                  key: const Key('moveBarsFromField'),
                  controller: _fromController,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: InputDecoration(
                    labelText: 'From bar',
                    hintText: length == null ? '' : '1–$length',
                  ),
                  onChanged: (_) => setState(() {}),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextField(
                  key: const Key('moveBarsToField'),
                  controller: _toController,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: InputDecoration(
                    labelText: 'To bar',
                    hintText: length == null ? '' : '1–$length',
                  ),
                  onChanged: (_) => setState(() {}),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          TextField(
            key: const Key('moveBarsLabelField'),
            controller: _labelController,
            decoration: const InputDecoration(
              labelText: 'New section name',
              hintText: 'Optional',
            ),
          ),
          if (problem != null) ...[
            const SizedBox(height: 12),
            Text(
              problem,
              key: const Key('moveBarsProblem'),
              style: TextStyle(color: palette.red),
            ),
          ],
        ],
      ),
      actions: [
        MuzicianDialogButton(
          'Cancel',
          buttonKey: const Key('moveBarsCancel'),
          onPressed: () => Navigator.of(context).pop(false),
        ),
        MuzicianDialogButton(
          'Move bars',
          buttonKey: const Key('moveBarsConfirm'),
          emphasis: MuzicianDialogEmphasis.primary,
          onPressed: problem == null ? _move : null,
        ),
      ],
    );
  }
}
