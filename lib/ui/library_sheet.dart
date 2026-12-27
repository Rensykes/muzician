/// The sheet every Library opens in, and the header drawn at its top.
library;

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../theme/studio_theme.dart';
import 'project_required_placeholder.dart';

/// Marks content shown inside [showLibrarySheet].
class LibrarySheetScope extends InheritedWidget {
  const LibrarySheetScope({
    super.key,
    required this.close,
    this.headerDrawn = false,
    required super.child,
  });

  final VoidCallback close;

  /// True below a header that already carries the title and the close button.
  final bool headerDrawn;

  static LibrarySheetScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<LibrarySheetScope>();

  @override
  bool updateShouldNotify(LibrarySheetScope oldWidget) =>
      headerDrawn != oldWidget.headerDrawn;
}

/// Opens [child] in a tall sheet. The child draws its own [LibraryHeader].
Future<void> showLibrarySheet({
  required BuildContext context,
  required Widget child,
}) => showStudioModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  constraints: const BoxConstraints(maxWidth: 1180),
  builder: (context) {
    // The keyboard takes its room from the sheet, never from the gap above it.
    final height =
        MediaQuery.sizeOf(context).height * .93 -
        MediaQuery.viewInsetsOf(context).bottom;
    return SizedBox(
      height: math.max(0, height),
      child: LibrarySheetScope(
        close: () => Navigator.of(context).maybePop(),
        child: Column(
          children: [
            const SizedBox(height: 10),
            Container(
              width: 36,
              height: 4,
              decoration: BoxDecoration(
                color: StudioPalette.of(context).textMuted,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            Expanded(child: child),
          ],
        ),
      ),
    );
  },
);

/// Title, detail and actions on one line; the close button follows when the
/// content lives in a Library sheet.
class LibraryHeader extends StatelessWidget {
  const LibraryHeader({
    super.key,
    this.title,
    this.detail,
    this.actions = const [],
    this.showClose = true,
  });

  final String? title;
  final String? detail;
  final List<Widget> actions;
  final bool showClose;

  @override
  Widget build(BuildContext context) {
    final palette = StudioPalette.of(context);
    final scope = LibrarySheetScope.maybeOf(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 6, 6),
      child: Row(
        children: [
          Expanded(
            child: Text.rich(
              TextSpan(
                children: [
                  if (title != null)
                    TextSpan(
                      text: title,
                      style: TextStyle(
                        color: palette.textPrimary,
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -.3,
                      ),
                    ),
                  if (title != null && detail != null)
                    const TextSpan(text: '  '),
                  if (detail != null)
                    TextSpan(
                      text: detail,
                      style: TextStyle(color: palette.textMuted, fontSize: 13),
                    ),
                ],
              ),
              // Large text leaves no room for the whole title on one line.
              maxLines: MediaQuery.textScalerOf(context).scale(10) > 12 ? 2 : 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          ...actions,
          if (showClose && scope != null && !scope.headerDrawn)
            IconButton(
              tooltip: 'Close',
              onPressed: scope.close,
              icon: Icon(
                Icons.close_rounded,
                size: 22,
                color: palette.textSecondary,
              ),
            ),
        ],
      ),
    );
  }
}

/// [ProjectRequiredPlaceholder] under the Library header.
class LibraryProjectRequired extends StatelessWidget {
  const LibraryProjectRequired({
    super.key,
    this.title = 'Library',
    required this.message,
    this.allowDump = true,
  });

  final String title;
  final String message;
  final bool allowDump;

  @override
  Widget build(BuildContext context) {
    final placeholder = ProjectRequiredPlaceholder(
      message: message,
      allowDump: allowDump,
    );
    if (LibrarySheetScope.maybeOf(context) == null) return placeholder;
    return Column(
      children: [
        LibraryHeader(title: title),
        Expanded(child: SingleChildScrollView(child: placeholder)),
      ],
    );
  }
}
