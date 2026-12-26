/// The one sheet for the actions of an object: a bar, a section, a track, a
/// project. See DESIGN.md § Shared workspace structure for its grammar.
library;

import 'package:material_ui/material_ui.dart';

import '../features/_mockup_shell.dart';
import '../theme/studio_theme.dart';

/// One action of an action sheet. [onTap] runs after the sheet has closed.
class SheetAction {
  const SheetAction({
    this.key,
    required this.label,
    this.icon,
    required VoidCallback this.onTap,
    this.value,
    this.note,
    this.selected,
    this.disabledReason,
    this.destructive = false,
  }) : switchValue = null,
       onSwitch = null,
       staysOn = false;

  /// A setting that flips in place: the sheet stays open. Among the primary
  /// buttons it is drawn filled while on, in the rows as a switch.
  const SheetAction.toggle({
    this.key,
    required this.label,
    this.icon,
    required bool value,
    required ValueChanged<bool> onChanged,
    this.note,
    this.disabledReason,
    this.staysOn = false,
  }) : switchValue = value,
       onSwitch = onChanged,
       onTap = null,
       value = null,
       selected = null,
       destructive = false;

  final Key? key;
  final String label;
  final IconData? icon;
  final VoidCallback? onTap;

  /// The current value of the property the action changes, at the row's end,
  /// with a chevron while the row opens something. One too long for its place
  /// goes under the label, in full.
  final String? value;

  /// A few words under the label, when the label alone leaves out what the
  /// action applies to. [disabledReason] takes its place.
  final String? note;

  /// Set on the rows of a sheet that picks one value: the current one is
  /// checked.
  final bool? selected;

  final bool? switchValue;
  final ValueChanged<bool>? onSwitch;

  /// For a toggle that is one of several across the app: tapping it while on
  /// leaves it on.
  final bool staysOn;

  /// Why the action cannot run now. The action stays in place, dimmed, with
  /// this text under it.
  final String? disabledReason;

  /// Drawn in red, and always last in the sheet.
  final bool destructive;
}

/// Rows that belong together, under an optional [title]. [detail] fits content
/// of the group's own above its rows, as the sheet's `detail` does.
class SheetActionGroup {
  const SheetActionGroup(this.actions, {this.title, this.detail});
  final List<SheetAction> actions;
  final String? title;
  final Widget Function(void Function(VoidCallback) run)? detail;
}

/// Opens the actions of the object named [title]. [primary] are the frequent
/// ones, as buttons; [groups] follow as rows, a divider between groups.
/// Destructive rows close the sheet's list wherever the caller put them, as a
/// group of their own when there are several groups.
///
/// [detail] fits content of its own between the buttons and the rows. It gets
/// a function that closes the sheet and then runs a callback, as rows do.
Future<void> showActionSheet({
  required BuildContext context,
  required String title,
  String? subtitle,
  List<SheetAction> primary = const [],
  Widget Function(void Function(VoidCallback) run)? detail,
  List<SheetActionGroup> groups = const [],
}) {
  return showWidgetSheet(
    context: context,
    title: title,
    child: Builder(
      builder: (context) {
        void run(VoidCallback action) {
          Navigator.of(context).pop();
          action();
        }

        final ordered = _destructiveLast(groups);
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (subtitle != null) _SheetSubtitle(subtitle),
            if (primary.isNotEmpty) _PrimaryActions(actions: primary, run: run),
            ?detail?.call(run),
            for (final (index, group) in ordered.indexed) ...[
              if (index > 0) const _GroupDivider(),
              if (group.title != null) _GroupTitle(group.title!),
              ?group.detail?.call(run),
              for (final action in group.actions)
                action.switchValue == null
                    ? _ActionRow(action: action, run: run)
                    : _SwitchRow(action: action),
            ],
          ],
        );
      },
    ),
  );
}

List<SheetActionGroup> _destructiveLast(List<SheetActionGroup> groups) {
  final rows = [
    for (final group in groups)
      SheetActionGroup(
        [
          for (final action in group.actions)
            if (!action.destructive) action,
        ],
        title: group.title,
        detail: group.detail,
      ),
  ]..removeWhere((group) => group.actions.isEmpty && group.detail == null);
  final destructive = [
    for (final group in groups)
      for (final action in group.actions)
        if (action.destructive) action,
  ];
  if (destructive.isEmpty) return rows;
  if (groups.length > 1 || rows.isEmpty) {
    return [...rows, SheetActionGroup(destructive)];
  }
  return [
    SheetActionGroup(
      [...rows.single.actions, ...destructive],
      title: rows.single.title,
      detail: rows.single.detail,
    ),
  ];
}

class _SheetSubtitle extends StatelessWidget {
  const _SheetSubtitle(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
    child: Text(
      text,
      style: TextStyle(
        color: StudioPalette.of(context).textSecondary,
        fontSize: 13,
      ),
    ),
  );
}

class _PrimaryActions extends StatelessWidget {
  const _PrimaryActions({required this.actions, required this.run});
  final List<SheetAction> actions;
  final void Function(VoidCallback) run;

  @override
  Widget build(BuildContext context) {
    final reasons = [
      for (final action in actions)
        if (action.disabledReason != null)
          '${action.label}: ${action.disabledReason}',
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final action in actions)
                action.switchValue == null
                    ? OutlinedButton.icon(
                        key: action.key,
                        onPressed: action.disabledReason != null
                            ? null
                            : () => run(action.onTap!),
                        icon: action.icon == null
                            ? null
                            : Icon(action.icon, size: 18),
                        label: Text(action.label),
                      )
                    : _ToggleButton(action: action),
            ],
          ),
          for (final reason in reasons)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: _Reason(reason),
            ),
        ],
      ),
    );
  }
}

/// A primary button that shows a state and flips it in place.
class _ToggleButton extends StatefulWidget {
  const _ToggleButton({required this.action});
  final SheetAction action;

  @override
  State<_ToggleButton> createState() => _ToggleButtonState();
}

class _ToggleButtonState extends State<_ToggleButton> {
  late bool _on = widget.action.switchValue!;

  @override
  Widget build(BuildContext context) {
    final action = widget.action;
    final palette = StudioPalette.of(context);
    return MergeSemantics(
      child: Semantics(
        toggled: _on,
        child: OutlinedButton.icon(
          key: action.key,
          style: _on
              ? OutlinedButton.styleFrom(
                  foregroundColor: palette.sky,
                  backgroundColor: palette.sky.withValues(alpha: 0.12),
                  side: BorderSide(color: palette.sky),
                )
              : null,
          onPressed: action.disabledReason != null
              ? null
              : () {
                  final on = action.staysOn || !_on;
                  setState(() => _on = on);
                  action.onSwitch!(on);
                },
          icon: action.icon == null ? null : Icon(action.icon, size: 18),
          label: Text(action.label),
        ),
      ),
    );
  }
}

class _GroupDivider extends StatelessWidget {
  const _GroupDivider();

  @override
  Widget build(BuildContext context) => Divider(
    height: 17,
    thickness: 1,
    indent: 16,
    endIndent: 16,
    color: StudioPalette.of(context).glassBorder,
  );
}

class _GroupTitle extends StatelessWidget {
  const _GroupTitle(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
    child: Semantics(
      header: true,
      child: Text(
        text,
        style: TextStyle(
          color: StudioPalette.of(context).textMuted,
          fontSize: 12,
          fontWeight: FontWeight.w600,
        ),
      ),
    ),
  );
}

class _Reason extends StatelessWidget {
  const _Reason(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: TextStyle(color: StudioPalette.of(context).textMuted, fontSize: 12),
  );
}

/// Why a row is off, else its note, below the [value] that has no room at the
/// row's end.
Widget? _rowSubtitle(SheetAction action, {Widget? value}) {
  final reason = switch (action.disabledReason ?? action.note) {
    final text? => _Reason(text),
    null => null,
  };
  if (value == null) return reason;
  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [value, ?reason],
  );
}

Color _rowColor(StudioPalette palette, SheetAction action) =>
    action.disabledReason != null
    ? palette.textMuted
    : action.destructive
    ? palette.red
    : palette.textPrimary;

class _ActionRow extends StatelessWidget {
  const _ActionRow({required this.action, required this.run});
  final SheetAction action;
  final void Function(VoidCallback) run;

  static const _chevronSize = 20.0;

  /// Whether [text] fits [width] on two lines, without breaking a word.
  bool _fits(BuildContext context, String text, TextStyle style, double width) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 2,
    )..layout(maxWidth: width);
    final fits =
        !painter.didExceedMaxLines && painter.minIntrinsicWidth <= width;
    painter.dispose();
    return fits;
  }

  @override
  Widget build(BuildContext context) {
    final palette = StudioPalette.of(context);
    final color = _rowColor(palette, action);
    final opens = action.value != null && action.disabledReason == null;
    // The value gives way to the name, not the other way round.
    final valueWidth =
        MediaQuery.sizeOf(context).width * 0.4 - (opens ? _chevronSize : 0);
    final valueStyle = Theme.of(context).textTheme.labelSmall!.copyWith(
      color: palette.textSecondary,
      fontSize: 14,
      // Two lines of large text within a row's height.
      height: 1.1,
      fontFamily: palette.fontFamily,
    );
    final value = action.selected == true ? null : action.value;
    final atEnd =
        value != null && _fits(context, value, valueStyle, valueWidth);
    return ListTile(
      key: action.key,
      enabled: action.disabledReason == null,
      leading: action.icon == null ? null : Icon(action.icon, color: color),
      selected: action.selected ?? false,
      title: Text(action.label, style: TextStyle(color: color)),
      subtitle: _rowSubtitle(
        action,
        value: value == null || atEnd
            ? null
            : Text(value, style: valueStyle.copyWith(height: 1.3)),
      ),
      trailing: action.selected == true
          ? Icon(Icons.check_rounded, color: palette.sky)
          : value == null || (!atEnd && !opens)
          ? null
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (atEnd)
                  ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: valueWidth),
                    child: Text(
                      value,
                      maxLines: 2,
                      textAlign: TextAlign.end,
                      overflow: TextOverflow.ellipsis,
                      style: valueStyle,
                    ),
                  ),
                if (opens)
                  Icon(
                    Icons.chevron_right_rounded,
                    size: _chevronSize,
                    color: palette.textMuted,
                  ),
              ],
            ),
      onTap: () => run(action.onTap!),
    );
  }
}

class _SwitchRow extends StatefulWidget {
  const _SwitchRow({required this.action});
  final SheetAction action;

  @override
  State<_SwitchRow> createState() => _SwitchRowState();
}

class _SwitchRowState extends State<_SwitchRow> {
  late bool _on = widget.action.switchValue!;

  @override
  Widget build(BuildContext context) {
    final action = widget.action;
    final color = _rowColor(StudioPalette.of(context), action);
    return SwitchListTile(
      key: action.key,
      secondary: action.icon == null ? null : Icon(action.icon, color: color),
      title: Text(action.label, style: TextStyle(color: color)),
      subtitle: _rowSubtitle(action),
      value: _on,
      onChanged: action.disabledReason != null
          ? null
          : (on) {
              setState(() => _on = on);
              action.onSwitch!(on);
            },
    );
  }
}
