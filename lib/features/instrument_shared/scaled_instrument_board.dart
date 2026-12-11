import 'package:flutter/widgets.dart';

/// Canvas scale for the Fretboard/Piano dock tier: 1.0 at a 640px body,
/// growing linearly to 1.25 at 1040px and above.
double dockCanvasScale(double bodyHeight) =>
    1 + 0.25 * ((bodyHeight - 640) / 400).clamp(0.0, 1.0);

/// Layout tiers of the Studio Fretboard / Piano workspace.
enum InstrumentLayoutTier {
  /// Portrait phones and any narrow window: stacked, inspector below.
  compact,

  /// Phones held in landscape: the board takes the full width and the
  /// inspector is a collapsible side panel.
  boardFirstLandscape,

  /// Mid-sized windows (e.g. 760×600): content column + fixed inspector.
  wideRow,

  /// Tablets / desktop windows: scaled canvas with the inspector docked below.
  dock,
}

/// Single source of truth for the workspace tier, picked from the body size.
InstrumentLayoutTier instrumentLayoutTier(Size body) {
  final shortLandscape = body.width > body.height && body.height < 500;
  final wide = body.width >= 700 || (shortLandscape && body.width >= 600);
  if (shortLandscape && wide) return InstrumentLayoutTier.boardFirstLandscape;
  if (wide && body.height >= 640) return InstrumentLayoutTier.dock;
  if (wide) return InstrumentLayoutTier.wideRow;
  return InstrumentLayoutTier.compact;
}

/// Lays [child] out at `maxWidth / scale` × [baseHeight] and paints it scaled
/// to fill the available width. `FittedBox` transforms hit testing, so
/// painters and gesture code stay in unscaled coordinates.
class ScaledInstrumentBoard extends StatelessWidget {
  const ScaledInstrumentBoard({
    super.key,
    required this.scale,
    required this.baseHeight,
    required this.child,
  });

  final double scale;
  final double baseHeight;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) => FittedBox(
        fit: BoxFit.fill,
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: constraints.maxWidth / scale,
          height: baseHeight,
          child: child,
        ),
      ),
    );
  }
}
