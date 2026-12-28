/// The Writer's bar action sheet and the split picker it leads to.
library;

import 'package:material_ui/material_ui.dart';

import '../../theme/studio_theme.dart';
import '../../ui/action_sheet.dart';

/// One row in the unified bar action sheet. [onTap] runs after the sheet has
/// closed.
class BarAction {
  const BarAction({
    required this.label,
    required this.icon,
    required this.onTap,
    this.key,
    this.destructive = false,
    this.semanticsLabel,
    this.value,
  });
  final String label;
  final IconData icon;
  final VoidCallback onTap;
  final Key? key;
  final bool destructive;

  /// What a screen reader says instead of [label], when the label alone
  /// leaves out what the action applies to.
  final String? semanticsLabel;

  /// What the bar has now, shown beside the label in the list.
  final String? value;
}

/// One chord of a split bar in the bar action sheet: its name, where it
/// starts and how long it lasts, and the instruments it opens in ([links],
/// labelled with the instrument name).
class BarChordLinks {
  const BarChordLinks({
    required this.label,
    required this.detail,
    this.numeral,
    required this.links,
  });
  final String label;
  final String detail;
  final String? numeral;
  final List<BarAction> links;
}

/// Single, non-destructive entrypoint for a bar: a bottom sheet listing
/// [actions]. Tapping a row closes the sheet, then invokes its callback. A
/// split bar's [chords] sit under the frequent actions, one row per chord.
Future<void> showBarActionSheet({
  required BuildContext context,
  required String title,
  required List<BarAction> actions,
  List<BarChordLinks> chords = const [],
}) {
  // Hosts without a Studio theme keep every action in the list.
  final common = StudioPalette.of(context).isStudio
      ? actions
            .where(
              (a) => const [
                'barActionPlayFromHere',
                'barActionPreviewChord',
                'barActionChangeChord',
                'barActionSplitBar',
                'barActionLyrics',
                'barActionAddChord',
              ].any((key) => a.key == Key(key)),
            )
            .toList()
      : <BarAction>[];
  SheetAction row(BarAction action) => SheetAction(
    key: action.key,
    label: action.label,
    icon: action.icon,
    value: action.value,
    destructive: action.destructive,
    onTap: action.onTap,
  );
  return showActionSheet(
    context: context,
    title: title,
    primary: common.map(row).toList(),
    detail: chords.isEmpty
        ? null
        : (run) => _BarChordLinksGroup(
            chords: chords,
            onRun: (action) => run(action.onTap),
          ),
    groups: [
      SheetActionGroup([
        for (final action in actions)
          if (!common.contains(action)) row(action),
      ]),
    ],
  );
}

/// The beat groupings a bar can be split into, each drawn as a small bar of
/// parts as wide as they last, the one in use marked.
class SplitPatternPicker extends StatelessWidget {
  const SplitPatternPicker({
    super.key,
    required this.patterns,
    required this.current,
    required this.explanation,
    required this.onPick,
  });

  final List<List<int>> patterns;
  final List<int>? current;
  final String explanation;
  final ValueChanged<List<int>> onPick;

  bool _isCurrent(List<int> beats) =>
      current != null &&
      current!.length == beats.length &&
      Iterable<int>.generate(beats.length)
          .every((i) => current![i] == beats[i]);

  @override
  Widget build(BuildContext context) {
    final palette = StudioPalette.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            explanation,
            style: TextStyle(color: palette.textSecondary, fontSize: 13),
          ),
          const SizedBox(height: 12),
          LayoutBuilder(
            builder: (context, constraints) {
              final columns = constraints.maxWidth >= 480 ? 3 : 2;
              final width =
                  (constraints.maxWidth - 8 * (columns - 1)) / columns;
              return Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final beats in patterns)
                    SizedBox(
                      width: width,
                      child: _SplitPatternTile(
                        beats: beats,
                        selected: _isCurrent(beats),
                        onTap: () => onPick(beats),
                      ),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _SplitPatternTile extends StatelessWidget {
  const _SplitPatternTile({
    required this.beats,
    required this.selected,
    required this.onTap,
  });

  final List<int> beats;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = StudioPalette.of(context);
    final label = beats.join(' + ');
    return Semantics(
      button: true,
      selected: selected,
      label:
          'Split into ${beats.map((b) => b == 1 ? '1 beat' : '$b beats').join(', ')}'
          '${selected ? ', current split' : ''}',
      excludeSemantics: true,
      child: Material(
        color: selected ? palette.sky.withValues(alpha: 0.12) : palette.surface,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          key: Key('splitPattern_${beats.join('-')}'),
          onTap: onTap,
          borderRadius: BorderRadius.circular(8),
          child: Container(
            constraints: const BoxConstraints(minHeight: 64),
            padding: const EdgeInsets.fromLTRB(10, 10, 10, 8),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: selected ? palette.sky : palette.glassBorder,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  height: 18,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (var i = 0; i < beats.length; i++) ...[
                        if (i > 0) const SizedBox(width: 4),
                        Expanded(
                          flex: beats[i],
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: selected
                                  ? palette.sky.withValues(alpha: 0.55)
                                  : palette.glassBorder,
                              borderRadius: BorderRadius.circular(4),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        label,
                        style: TextStyle(
                          color: selected ? palette.sky : palette.textPrimary,
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                    if (selected)
                      Text(
                        'Current',
                        style: TextStyle(
                          color: palette.sky,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The chords of a split bar in the bar action sheet, each with a button per
/// instrument it opens in.
class _BarChordLinksGroup extends StatelessWidget {
  const _BarChordLinksGroup({required this.chords, required this.onRun});

  final List<BarChordLinks> chords;
  final ValueChanged<BarAction> onRun;

  @override
  Widget build(BuildContext context) {
    final palette = StudioPalette.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Chords in this bar',
            style: TextStyle(
              color: palette.textMuted,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 4),
          for (var i = 0; i < chords.length; i++)
            Container(
              padding: const EdgeInsets.symmetric(vertical: 6),
              decoration: BoxDecoration(
                border: i == 0
                    ? null
                    : Border(top: BorderSide(color: palette.glassBorder)),
              ),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final info = _info(palette, chords[i]);
                  final buttons = [
                    for (final link in chords[i].links)
                      Semantics(
                        label:
                            link.semanticsLabel ??
                            'Open ${chords[i].label} in ${link.label}',
                        excludeSemantics: true,
                        button: true,
                        child: OutlinedButton.icon(
                          key: link.key,
                          onPressed: () => onRun(link),
                          icon: Icon(link.icon, size: 16),
                          label: Text(link.label),
                        ),
                      ),
                  ];
                  // About 110px a button: three of them go under the name on
                  // a phone instead of pushing it off the sheet.
                  final beside =
                      constraints.maxWidth - buttons.length * 116 >= 120;
                  if (beside) {
                    return Row(
                      children: [
                        Expanded(child: info),
                        for (final button in buttons)
                          Padding(
                            padding: const EdgeInsets.only(left: 6),
                            child: button,
                          ),
                      ],
                    );
                  }
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      info,
                      const SizedBox(height: 6),
                      Wrap(spacing: 6, runSpacing: 6, children: buttons),
                    ],
                  );
                },
              ),
            ),
        ],
      ),
    );
  }

  Widget _info(StudioPalette palette, BarChordLinks chord) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        chord.label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: palette.textPrimary,
          fontSize: 15,
          fontWeight: FontWeight.w700,
        ),
      ),
      Text.rich(
        TextSpan(
          children: [
            TextSpan(text: chord.detail),
            if ((chord.numeral ?? '').isNotEmpty)
              TextSpan(
                text: '  ${chord.numeral}',
                style: TextStyle(
                  color: palette.violet,
                  fontWeight: FontWeight.w600,
                ),
              ),
          ],
        ),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: palette.textSecondary,
          fontSize: 12,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    ],
  );
}
