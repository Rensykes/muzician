import 'package:material_ui/material_ui.dart';

import '../theme/studio_theme.dart';

/// Logical width of the landscape navigation rail, excluding safe-area inset.
const double kStudioRailWidth = 80;

/// Landscape viewports keeping at least 600 for the workspace beside the rail
/// use the rail; others use the bar.
bool useNavigationRail(Size size) =>
    size.width - kStudioRailWidth >= 600 && size.width > size.height;

@immutable
class AppNavDestination {
  const AppNavDestination({
    required this.tabIndex,
    required this.icon,
    required this.label,
    this.onTap,
    this.semanticHint,
    this.pinnedToBottom = false,
  });

  final int tabIndex;
  final IconData icon;
  final String label;

  /// Null renders the destination disabled with a lock badge.
  final VoidCallback? onTap;
  final String? semanticHint;

  /// Rail only: render below the workspace destinations.
  final bool pinnedToBottom;
}

class StudioBottomNavBar extends StatelessWidget {
  const StudioBottomNavBar({
    super.key = const Key('studioBottomNavBar'),
    required this.destinations,
    required this.selectedIndex,
  });

  final List<AppNavDestination> destinations;
  final int selectedIndex;

  @override
  Widget build(BuildContext context) {
    final palette = StudioPalette.of(context);
    return Container(
      decoration: BoxDecoration(
        color: palette.surface.withValues(alpha: palette.isStudio ? 1 : .96),
        border: Border(
          top: BorderSide(
            color: palette.isStudio
                ? palette.glassBorder
                : const Color(0x4094A3B8),
            width: 0.5,
          ),
        ),
      ),
      child: SafeArea(
        child: SizedBox(
          height: palette.isStudio ? 64 : 56,
          child: Row(
            children: [
              for (final destination in destinations)
                Expanded(
                  child: _NavItem(
                    destination: destination,
                    active: destination.tabIndex == selectedIndex,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class StudioNavigationRail extends StatelessWidget {
  const StudioNavigationRail({
    super.key = const Key('studioNavigationRail'),
    required this.destinations,
    required this.selectedIndex,
  });

  final List<AppNavDestination> destinations;
  final int selectedIndex;

  static const double _itemHeight = 56;

  @override
  Widget build(BuildContext context) {
    final palette = StudioPalette.of(context);
    final tall = palette.isStudio && MediaQuery.sizeOf(context).height >= 600;
    Widget item(AppNavDestination destination) => SizedBox(
      height: tall ? 76 : _itemHeight,
      width: double.infinity,
      child: _NavItem(
        destination: destination,
        active: destination.tabIndex == selectedIndex,
        rail: true,
      ),
    );

    return Container(
      decoration: BoxDecoration(color: StudioPalette.of(context).surface),
      // Painted over the content so the divider does not widen the rail.
      foregroundDecoration: BoxDecoration(
        border: Border(
          right: BorderSide(
            color: palette.isStudio
                ? palette.glassBorder
                : const Color(0x4094A3B8),
            width: 0.5,
          ),
        ),
      ),
      child: SafeArea(
        right: false,
        child: SizedBox(
          width: kStudioRailWidth,
          child: LayoutBuilder(
            builder: (context, constraints) => SingleChildScrollView(
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: constraints.maxHeight),
                child: IntrinsicHeight(
                  child: Column(
                    children: [
                      SizedBox(height: tall ? 20 : 8),
                      for (final d in destinations)
                        if (!d.pinnedToBottom) item(d),
                      const Spacer(),
                      for (final d in destinations)
                        if (d.pinnedToBottom) item(d),
                      const SizedBox(height: 8),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  const _NavItem({
    required this.destination,
    required this.active,
    this.rail = false,
  });

  final AppNavDestination destination;
  final bool active;
  final bool rail;

  @override
  Widget build(BuildContext context) {
    final palette = StudioPalette.of(context);
    final onTap = destination.onTap;
    final hint = destination.semanticHint;
    final icon = palette.isStudio
        ? switch (destination.tabIndex) {
            0 => Icons.grid_on_rounded,
            1 => Icons.piano_outlined,
            2 => Icons.view_timeline_outlined,
            3 => Icons.article_outlined,
            4 => Icons.settings_outlined,
            _ => destination.icon,
          }
        : destination.icon;
    final tab = Semantics(
      key: ValueKey('nav_${destination.label}'),
      button: true,
      enabled: onTap != null,
      selected: active,
      label: destination.label,
      hint: hint,
      onTap: onTap,
      child: ExcludeSemantics(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (onTap == null)
                Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Icon(destination.icon, size: 24, color: palette.textMuted),
                    Positioned(
                      right: -2,
                      bottom: -1,
                      child: Icon(
                        Icons.lock_outline,
                        size: 12,
                        color: palette.textMuted,
                      ),
                    ),
                  ],
                )
              else
                Icon(
                  icon,
                  size: palette.isStudio ? 22 : 24,
                  color: active ? palette.sky : palette.textMuted,
                ),
              SizedBox(height: palette.isStudio ? 5 : 2),
              Text(
                destination.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: active ? palette.sky : palette.textMuted,
                  fontSize: palette.isStudio ? 12 : 11,
                  fontWeight: palette.isStudio
                      ? (active ? FontWeight.w800 : FontWeight.w600)
                      : active
                      ? FontWeight.w600
                      : FontWeight.w400,
                ),
              ),
            ],
          ),
        ),
      ),
    );
    final child = hint == null
        ? tab
        : Tooltip(message: hint, excludeFromSemantics: true, child: tab);
    if (!palette.isStudio || !active) return child;
    return Stack(
      fit: StackFit.expand,
      children: [
        child,
        IgnorePointer(
          child: Align(
            alignment: rail ? Alignment.centerLeft : Alignment.topCenter,
            child: Container(
              width: rail ? 3 : 30,
              height: rail ? 32 : 3,
              decoration: BoxDecoration(
                color: palette.sky,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
