/// Shared scaffold for an instrument screen (app bar + board + detection + dock).
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../theme/muzician_theme.dart';
import '../../theme/studio_theme.dart';
import '../../models/fretboard.dart';
import '../../models/save_system.dart';
import '../../schema/rules/piano_rules.dart' show pianoRanges;
import '../../schema/rules/songwriter_rules.dart'
    show isWriterEligibleNativeSelection;
import '../../store/piano_store.dart' show pianoBinding, pianoProvider;
import '../../store/settings_store.dart';
import '../../utils/note_utils.dart';
import '../../models/harmonic_analysis.dart';
import 'writer_handoff.dart';
import '../_mockup_shell.dart';
import 'instrument_binding.dart';
import 'scaled_instrument_board.dart';
import 'shared_detection_panel.dart';

const _appBarHeight = 44.0;
const _modeSegmentHeight = 60.0;
const _dockedToolbarHeight = 80.0;
const _compactDetectionViewportHeight = 160.0;
const _insightIconSize = 56.0;
const _insightIconSpacing = 14.0;
const _insightTitleSpacing = 4.0;
const _insightSubtitleHorizontalPadding = 48.0;
const _insightTitleStyle = TextStyle(
  color: MuzicianTheme.textSecondary,
  fontSize: 14,
  fontWeight: FontWeight.w700,
);
const _insightSubtitleStyle = TextStyle(
  color: MuzicianTheme.textMuted,
  fontSize: 12,
  height: 1.4,
);

class InstrumentScreen extends ConsumerWidget {
  final InstrumentBinding binding;
  final Widget? projectContext;
  final WidgetBuilder? voicingsBuilder;
  final WidgetBuilder? setupBuilder;
  final VoidCallback? onSaveRequested;
  final String? instrumentContext;
  final String title;
  final String? appBarChipLabel;
  final List<Widget> appBarActions;

  /// Optional mode segment shown directly under the app bar (Fretboard only).
  final Widget? modeSegment;

  /// Compact Studio controls; legacy screens continue to use [modeSegment].
  final Widget? studioControls;

  /// Optional local audition controls, kept beside the playable canvas.
  final Widget? auditionControls;

  /// The instrument board, pinned to [boardHeight].
  final Widget board;
  final double boardHeight;

  /// Extra height a board needs in Studio Flow, where the Piano adds its
  /// octave overview below the keys.
  final double flowBoardExtraHeight;

  final String emptyTitle;
  final String emptySubtitle;

  /// Opens the chord picker sheet (used by detection + dock Chord tab).
  final VoidCallback onChordPanelRequested;

  /// Opens the scale picker sheet (used by dock Scale tab).
  final VoidCallback onScalePanelRequested;

  final bool scaleHasValue;
  final bool chordHasValue;

  /// True when the active chord conflicts with the locked-in project key.
  /// Drives the warning overlay on the Scale dock tab.
  final bool scaleOffKey;

  /// Label shown on the Scale dock tab. Defaults to `'Scale'`. Callers pass
  /// the active key's name (e.g. `'C major'`) when a project key is set so
  /// the user sees the locked-in scale at a glance.
  final String scaleLabel;

  final ValueKey<String> detectionKey;
  final VoidCallback? onHandoffCompleted;

  const InstrumentScreen({
    super.key,
    required this.binding,
    required this.title,
    required this.appBarChipLabel,
    required this.appBarActions,
    required this.board,
    required this.boardHeight,
    this.flowBoardExtraHeight = 0,
    required this.emptyTitle,
    required this.emptySubtitle,
    required this.onChordPanelRequested,
    required this.onScalePanelRequested,
    required this.scaleHasValue,
    required this.chordHasValue,
    required this.detectionKey,
    this.onHandoffCompleted,
    this.projectContext,
    this.voicingsBuilder,
    this.setupBuilder,
    this.onSaveRequested,
    this.instrumentContext,
    this.scaleLabel = 'Scale',
    this.scaleOffKey = false,
    this.modeSegment,
    this.studioControls,
    this.auditionControls,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (StudioPalette.of(context).isStudio) {
      return _StudioInstrumentWorkspace(screen: this);
    }
    final selectedNotes = ref.watch(binding.selectedNotes);
    final appBar = CompactAppBar(
      title: title,
      chipLabel: appBarChipLabel,
      actions: appBarActions,
    );
    final detection = AnimatedSwitcher(
      duration: const Duration(milliseconds: 320),
      reverseDuration: const Duration(milliseconds: 220),
      transitionBuilder: (child, animation) => FadeTransition(
        opacity: CurvedAnimation(parent: animation, curve: Curves.easeOut),
        child: SlideTransition(
          position:
              Tween<Offset>(
                begin: const Offset(0, -0.08),
                end: Offset.zero,
              ).animate(
                CurvedAnimation(parent: animation, curve: Curves.easeOutCubic),
              ),
          child: child,
        ),
      ),
      child: selectedNotes.isNotEmpty
          ? SharedDetectionPanel(
              key: detectionKey,
              binding: binding,
              onChordPanelRequested: onChordPanelRequested,
              onHandoffCompleted: onHandoffCompleted,
            )
          : InstrumentInsightHint(
              key: ValueKey('${detectionKey.value}-empty'),
              title: emptyTitle,
              subtitle: emptySubtitle,
            ),
    );
    final dock = DockedToolbar(
      children: [
        DockTab(
          icon: Icons.stacked_line_chart,
          label: scaleLabel,
          color: MuzicianTheme.emerald,
          hasValue: scaleHasValue,
          warning: scaleOffKey,
          onTap: onScalePanelRequested,
        ),
        DockTab(
          icon: Icons.library_music_outlined,
          label: 'Chord',
          color: MuzicianTheme.violet,
          hasValue: chordHasValue,
          onTap: onChordPanelRequested,
        ),
      ],
    );

    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: MuzicianTheme.gradientColors,
        ),
      ),
      child: SafeArea(
        bottom: false,
        child: LayoutBuilder(
          builder: (context, constraints) {
            // Text can wrap to several lines at large system scales. Reserve
            // its measured height so short screens route the hint through the
            // page scroll instead of overflowing the detection column.
            final hintHeight = InstrumentInsightHint._requiredHeight(
              context,
              maxWidth: constraints.maxWidth,
              title: emptyTitle,
              subtitle: emptySubtitle,
            );
            final minimumDetectionHeight =
                hintHeight > _compactDetectionViewportHeight
                ? hintHeight
                : _compactDetectionViewportHeight;
            final compactThreshold =
                _appBarHeight +
                (modeSegment == null ? 0 : _modeSegmentHeight) +
                boardHeight +
                minimumDetectionHeight +
                _dockedToolbarHeight;
            if (constraints.maxHeight >= compactThreshold) {
              return Column(
                children: [
                  appBar,
                  ?modeSegment,
                  SizedBox(height: boardHeight, child: board),
                  Expanded(child: detection),
                  dock,
                ],
              );
            }

            // Keep the instrument at its designed size in short windows. The
            // page scrolls above the fixed dock so every string/key and the
            // detection panel remain reachable without clipping gestures.
            return Column(
              children: [
                Expanded(
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        appBar,
                        ?modeSegment,
                        SizedBox(height: boardHeight, child: board),
                        SizedBox(
                          height: minimumDetectionHeight,
                          child: detection,
                        ),
                      ],
                    ),
                  ),
                ),
                dock,
              ],
            );
          },
        ),
      ),
    );
  }
}

// ── Insight Hint (empty state) ──────────────────────────────────────────────

/// Fills the space between an instrument and the docked toolbar before any
/// notes are tapped, so the area reads as intentional rather than empty.
class InstrumentInsightHint extends StatelessWidget {
  final String title;
  final String subtitle;
  const InstrumentInsightHint({
    super.key,
    required this.title,
    required this.subtitle,
  });

  static double _requiredHeight(
    BuildContext context, {
    required double maxWidth,
    required String title,
    required String subtitle,
  }) {
    final defaultStyle = DefaultTextStyle.of(context).style;
    final textDirection = Directionality.of(context);
    final textScaler = MediaQuery.textScalerOf(context);
    final locale = Localizations.maybeLocaleOf(context);

    double measureText(String text, TextStyle style, double width) {
      final painter = TextPainter(
        text: TextSpan(text: text, style: defaultStyle.merge(style)),
        textDirection: textDirection,
        textScaler: textScaler,
        locale: locale,
      )..layout(maxWidth: width);
      final height = painter.height;
      painter.dispose();
      return height;
    }

    final titleHeight = measureText(title, _insightTitleStyle, maxWidth);
    final subtitleWidth = (maxWidth - _insightSubtitleHorizontalPadding * 2)
        .clamp(0.0, double.infinity)
        .toDouble();
    final subtitleHeight = measureText(
      subtitle,
      _insightSubtitleStyle,
      subtitleWidth,
    );

    return _insightIconSize +
        _insightIconSpacing +
        titleHeight +
        _insightTitleSpacing +
        subtitleHeight;
  }

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: _insightIconSize,
            height: _insightIconSize,
            decoration: BoxDecoration(
              color: MuzicianTheme.sky.withValues(alpha: 0.08),
              shape: BoxShape.circle,
              border: Border.all(
                color: MuzicianTheme.sky.withValues(alpha: 0.2),
                width: 0.5,
              ),
            ),
            child: const Icon(
              Icons.touch_app_rounded,
              color: MuzicianTheme.sky,
              size: 26,
            ),
          ),
          const SizedBox(height: _insightIconSpacing),
          Text(title, style: _insightTitleStyle),
          const SizedBox(height: _insightTitleSpacing),
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: _insightSubtitleHorizontalPadding,
            ),
            child: Text(
              subtitle,
              textAlign: TextAlign.center,
              style: _insightSubtitleStyle,
            ),
          ),
        ],
      ),
    );
  }
}

/// Studio owns presentation state only; instrument providers stay canonical.
class _StudioInstrumentWorkspace extends ConsumerStatefulWidget {
  const _StudioInstrumentWorkspace({required this.screen});
  final InstrumentScreen screen;

  @override
  ConsumerState<_StudioInstrumentWorkspace> createState() =>
      _StudioInstrumentWorkspaceState();
}

class _StudioInstrumentWorkspaceState
    extends ConsumerState<_StudioInstrumentWorkspace> {
  int _tab = 1;
  bool _expanded = true;

  /// Board-first landscape only: whether the side inspector is shown.
  bool _sideOpen = false;
  final _canvasStateKey = GlobalKey();
  final _inspectorStateKey = GlobalKey();
  final _selectionStateKey = GlobalKey();
  final _panelKeys = List.generate(
    3,
    (index) => GlobalKey(debugLabel: 'instrumentPanel$index'),
  );

  void _showVoicings() => setState(() {
    _tab = 1;
    _expanded = true;
  });

  void _showSetup() => setState(() {
    _tab = 2;
    _expanded = true;
  });

  @override
  Widget build(BuildContext context) {
    final s = widget.screen;
    final p = StudioPalette.of(context);
    final notes = ref.watch(s.binding.selectedNotes);
    final baseCanvasHeight =
        (s.modeSegment == null ? 226.0 : 212.0) + s.flowBoardExtraHeight;
    Widget buildCanvas(double scale) => KeyedSubtree(
      key: _canvasStateKey,
      child: SizedBox(
        key: const Key('studioInstrumentCanvas'),
        height: baseCanvasHeight * scale,
        child: ScaledInstrumentBoard(
          scale: scale,
          baseHeight: baseCanvasHeight,
          child: s.board,
        ),
      ),
    );
    final selection = KeyedSubtree(
      key: _selectionStateKey,
      child: _StudioSelectionSummary(screen: s),
    );
    Widget buildContent(Widget canvas) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [canvas, ?s.auditionControls, selection],
    );

    Widget buildPanel(int index, Widget child) => KeyedSubtree(
      key: _panelKeys[index],
      child: SingleChildScrollView(
        key: ValueKey(
          'instrumentInspector${const ['Notes', 'Voicings', 'Setup'][index]}Scroll',
        ),
        primary: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            KeyedSubtree(
              key: ValueKey('instrumentPanelContent$index'),
              child: child,
            ),
          ],
        ),
      ),
    );

    Widget panelBody(int index) => switch (index) {
      0 =>
        notes.isEmpty
            ? Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  'Select notes on the instrument to inspect chords and compatible scales.',
                  style: TextStyle(color: p.textSecondary, height: 1.4),
                ),
              )
            : SharedDetectionPanel(
                key: s.detectionKey,
                binding: s.binding,
                onChordPanelRequested: _showVoicings,
                embedded: true,
              ),
      1 =>
        s.voicingsBuilder == null
            ? TextButton(
                onPressed: s.onChordPanelRequested,
                child: const Text('Open chord voicings'),
              )
            : Builder(builder: s.voicingsBuilder!),
      _ =>
        s.setupBuilder == null
            ? const SizedBox.shrink()
            : Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: Builder(builder: s.setupBuilder!),
              ),
    };

    final scaleColor = s.scaleOffKey
        ? p.orange
        : s.scaleHasValue
        ? p.emerald
        : p.textSecondary;
    final scaleActive = s.scaleHasValue || s.scaleOffKey;
    Widget scaleButton() {
      final icon = Icon(
        s.scaleOffKey ? Icons.warning_amber_rounded : Icons.stacked_line_chart,
        size: 18,
        color: s.scaleOffKey ? p.orange : scaleColor,
      );
      final label = Text(
        'Scale',
        semanticsLabel: s.scaleHasValue ? 'Scale: ${s.scaleLabel}' : null,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      );
      if (!scaleActive) {
        return TextButton.icon(
          key: const Key('instrumentScale'),
          onPressed: s.onScalePanelRequested,
          style: TextButton.styleFrom(foregroundColor: p.textSecondary),
          icon: icon,
          label: label,
        );
      }
      // An applied scale becomes a filled, outlined pill in the colour of the
      // chosen scale chips, so the state is not colour alone.
      return TextButton(
        key: const Key('instrumentScale'),
        onPressed: s.onScalePanelRequested,
        style: TextButton.styleFrom(
          foregroundColor: scaleColor,
          padding: EdgeInsets.zero,
        ),
        child: DecoratedBox(
          key: const Key('instrumentScaleActive'),
          decoration: BoxDecoration(
            color: scaleColor.withValues(alpha: .16),
            border: Border.all(color: scaleColor),
            borderRadius: BorderRadius.circular(22),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                icon,
                const SizedBox(width: 8),
                Flexible(child: label),
              ],
            ),
          ),
        ),
      );
    }

    Widget libraryButton() => TextButton.icon(
      key: const Key('instrumentLibrary'),
      onPressed: s.onSaveRequested,
      style: TextButton.styleFrom(foregroundColor: p.textSecondary),
      icon: const Icon(Icons.bookmarks_outlined, size: 18),
      label: const Text(
        'Library',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
    );

    Widget buildInspector({
      required bool shortLandscape,
      required bool tightHeight,
      bool collapsible = true,
    }) {
      // Without the in-panel collapse control (board-first landscape, where
      // the header toggle closes the whole panel) the content is always shown.
      final expanded = _expanded || !collapsible;
      return Container(
        key: const Key('instrumentInspector'),
        margin: const EdgeInsets.symmetric(horizontal: 16),
        child: Column(
          mainAxisSize: MainAxisSize.max,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                for (final (index, label) in const [
                  (0, 'Notes'),
                  (1, 'Voicings'),
                  (2, 'Setup'),
                ])
                  Expanded(
                    child: Container(
                      decoration: BoxDecoration(
                        border: Border(
                          bottom: BorderSide(
                            color: expanded && _tab == index
                                ? p.sky
                                : p.glassBorder,
                            width: expanded && _tab == index ? 3 : 1,
                          ),
                        ),
                      ),
                      child: TextButton(
                        key: Key('instrumentInspector$label'),
                        style: TextButton.styleFrom(
                          foregroundColor: _tab == index
                              ? p.sky
                              : p.textSecondary,
                          shape: const RoundedRectangleBorder(),
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          minimumSize: const Size(44, 44),
                        ),
                        onPressed: () => setState(() {
                          _tab = index;
                          _expanded = true;
                        }),
                        child: Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                  ),
                if (collapsible)
                  IconButton(
                    key: const Key('instrumentInspectorToggle'),
                    tooltip: _expanded
                        ? 'Collapse inspector'
                        : 'Expand inspector',
                    onPressed: () => setState(() => _expanded = !_expanded),
                    icon: Icon(
                      _expanded ? Icons.expand_less : Icons.expand_more,
                      size: 18,
                    ),
                  ),
              ],
            ),
            Expanded(
              child: Offstage(
                offstage: !expanded,
                child: IndexedStack(
                  index: _tab,
                  children: [
                    for (var i = 0; i < 3; i++) buildPanel(i, panelBody(i)),
                  ],
                ),
              ),
            ),
            Padding(
              padding: EdgeInsets.zero,
              child: Row(
                children: [
                  Expanded(child: scaleButton()),
                  Expanded(child: libraryButton()),
                  IconButton(
                    key: const Key('instrumentSetupShortcut'),
                    tooltip: s.instrumentContext ?? 'Instrument setup',
                    onPressed: _showSetup,
                    icon: const Icon(Icons.tune_rounded, size: 18),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    Widget buildDock() {
      final tools = Row(
        children: [
          Flexible(child: scaleButton()),
          const SizedBox(width: 8),
          Flexible(child: libraryButton()),
        ],
      );
      final toggle = IconButton(
        key: const Key('instrumentInspectorToggle'),
        tooltip: _expanded ? 'Collapse inspector' : 'Expand inspector',
        onPressed: () => setState(() => _expanded = !_expanded),
        icon: Icon(_expanded ? Icons.expand_more : Icons.expand_less, size: 18),
      );
      final inlineTools = _expanded;
      Widget column(int index, String title) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(index == 1 ? 0 : 16, 12, 0, 8),
                  child: Text(
                    title,
                    style: TextStyle(
                      color: index == 1 ? p.sky : p.textPrimary,
                      fontSize: 19,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
              if (inlineTools && index == 2) toggle,
            ],
          ),
          if (inlineTools && index == 0) tools,
          Expanded(child: buildPanel(index, panelBody(index))),
        ],
      );
      final divider = const SizedBox(width: 20);
      final columns = Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(flex: 3, child: column(0, 'Notes')),
          divider,
          Expanded(flex: 5, child: column(1, 'Voicings')),
          divider,
          Expanded(flex: 3, child: column(2, 'Setup')),
        ],
      );
      return Container(
        key: const Key('instrumentDock'),
        margin: const EdgeInsets.symmetric(horizontal: 16),
        child: Column(
          mainAxisSize: _expanded ? MainAxisSize.max : MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!inlineTools) ...[
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                child: Row(
                  children: [
                    Expanded(child: tools),
                    toggle,
                  ],
                ),
              ),
              Divider(height: 1, color: p.glassBorder),
            ],
            // Collapsed panels stay mounted but take no space.
            if (_expanded)
              Expanded(child: columns)
            else
              SizedBox(height: 0, child: Offstage(child: columns)),
          ],
        ),
      );
    }

    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: p.gradientColors,
        ),
      ),
      child: SafeArea(
        bottom: false,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final tier = instrumentLayoutTier(constraints.biggest);
            final boardFirst = tier == InstrumentLayoutTier.boardFirstLandscape;
            final shortLandscape =
                constraints.maxWidth > constraints.maxHeight &&
                constraints.maxHeight < 500;
            final wide = tier != InstrumentLayoutTier.compact;
            final textScale = MediaQuery.textScalerOf(context).scale(14);
            final threeColumns =
                tier == InstrumentLayoutTier.dock &&
                constraints.maxWidth >= 1100;
            final topBar = _FlowHeader(
              screen: s,
              onSetup: threeColumns ? null : _showSetup,
            );
            final inspector = KeyedSubtree(
              key: _inspectorStateKey,
              child: LayoutBuilder(
                builder: (context, panelConstraints) {
                  final collapsedHeight =
                      140.0 + (textScale - 14).clamp(0, 28) * 4;
                  return Align(
                    alignment: Alignment.topCenter,
                    child: SizedBox(
                      height: _expanded || boardFirst
                          ? panelConstraints.maxHeight
                          : collapsedHeight.clamp(
                              0,
                              panelConstraints.maxHeight,
                            ),
                      child: buildInspector(
                        shortLandscape: shortLandscape && !boardFirst,
                        tightHeight:
                            boardFirst ||
                            (!wide && constraints.maxHeight < 600),
                        collapsible: !boardFirst,
                      ),
                    ),
                  );
                },
              ),
            );
            if (tier == InstrumentLayoutTier.dock) {
              final scale = dockCanvasScale(constraints.maxHeight);
              return Column(
                key: const Key('studioInstrumentDockLayout'),
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  topBar,
                  buildCanvas(scale),
                  ?s.auditionControls,
                  selection,
                  Expanded(
                    child: !threeColumns
                        ? inspector
                        : _expanded
                        ? buildDock()
                        : Align(
                            alignment: Alignment.topCenter,
                            child: buildDock(),
                          ),
                  ),
                ],
              );
            }
            if (boardFirst) {
              // Board-first landscape: the instrument gets the full width and
              // the inspector is a collapsible side panel. The inspector stays
              // mounted (Offstage) while closed so its tab, scroll positions
              // and picker state survive, as do the canvas/selection keys.
              final panelWidth = constraints.maxWidth >= 1000 ? 360.0 : 316.0;
              final toggle = Tooltip(
                message: _sideOpen ? 'Hide inspector' : 'Show inspector',
                child: TextButton.icon(
                  key: const Key('instrumentLandscapeInspectorToggle'),
                  style: TextButton.styleFrom(
                    foregroundColor: _sideOpen ? p.sky : p.textSecondary,
                    minimumSize: const Size(44, 44),
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                  ),
                  onPressed: () => setState(() {
                    _sideOpen = !_sideOpen;
                    if (_sideOpen) _expanded = true;
                  }),
                  icon: const Icon(Icons.view_sidebar_outlined, size: 22),
                  label: const Text(
                    'Inspector',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              );
              return Column(
                key: const Key('studioInstrumentLandscapeLayout'),
                children: [
                  _FlowHeader(
                    screen: s,
                    inspector: toggle,
                    onSetup: () {
                      _sideOpen = true;
                      _showSetup();
                    },
                  ),
                  Expanded(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: SingleChildScrollView(
                            key: const Key('studioInstrumentContentScroll'),
                            primary: false,
                            child: buildContent(buildCanvas(1)),
                          ),
                        ),
                        if (_sideOpen)
                          SizedBox(width: panelWidth, child: inspector)
                        else
                          Offstage(
                            child: SizedBox(
                              width: panelWidth,
                              child: inspector,
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              );
            }
            if (wide) {
              return Column(
                children: [
                  topBar,
                  Expanded(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: SingleChildScrollView(
                            key: const Key('studioInstrumentContentScroll'),
                            primary: false,
                            child: shortLandscape
                                ? Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      buildCanvas(1),
                                      ?s.auditionControls,
                                      selection,
                                    ],
                                  )
                                : buildContent(buildCanvas(1)),
                          ),
                        ),
                        SizedBox(
                          width: constraints.maxWidth >= 1000 ? 360 : 316,
                          child: inspector,
                        ),
                      ],
                    ),
                  ),
                ],
              );
            }
            // A short, narrow window can have less than one touch target
            // left below the header and full-size board (e.g. 568 × 320
            // with bottom navigation). Only then scroll the board as well.
            final scrollBoard =
                constraints.maxHeight < baseCanvasHeight + 100 + 44;
            final scrollLower =
                constraints.maxHeight < 640 ||
                textScale > 17 ||
                constraints.maxWidth < 340;
            final top = [topBar, buildCanvas(1)];
            return Column(
              key: const Key('studioInstrumentCompactLayout'),
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (!scrollBoard) ...top,
                if (scrollLower)
                  Expanded(
                    child: SingleChildScrollView(
                      key: const Key('studioInstrumentLowerScroll'),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (scrollBoard) ...top,
                          ?s.auditionControls,
                          selection,
                          // Preserve a useful bounded inspector below the
                          // pinned instrument, even with large system text.
                          SizedBox(height: 280, child: inspector),
                        ],
                      ),
                    ),
                  )
                else ...[
                  ?s.auditionControls,
                  selection,
                  Expanded(child: inspector),
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}

/// The project stays separate from the instrument controls except in the
/// board-first layout, where the single row leaves room for the selection.
class _FlowHeader extends ConsumerWidget {
  const _FlowHeader({
    required this.screen,
    required this.onSetup,
    this.inspector,
  });

  final InstrumentScreen screen;
  final VoidCallback? onSetup;
  final Widget? inspector;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = StudioPalette.of(context);
    final compact = inspector != null;
    final showRange =
        screen.binding == pianoBinding &&
        onSetup != null &&
        screen.setupBuilder != null;
    final range = showRange
        ? pianoRanges[ref.watch(
            pianoProvider.select((state) => state.currentRange),
          )]
        : null;
    final project = screen.projectContext;
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = !compact && constraints.maxWidth >= 1100;
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!compact)
              Container(
                margin: const EdgeInsets.symmetric(horizontal: 16),
                decoration: BoxDecoration(
                  border: Border(bottom: BorderSide(color: p.glassBorder)),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: project,
                      ),
                    ),
                    if (screen.appBarChipLabel != null)
                      Flexible(
                        child: StatusChip(label: screen.appBarChipLabel!),
                      ),
                    if (screen.scaleHasValue)
                      Expanded(
                        child: Align(
                          alignment: Alignment.centerRight,
                          child: Text(
                            screen.scaleLabel,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: screen.scaleOffKey
                                  ? p.orange
                                  : p.textSecondary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                    ...screen.appBarActions,
                  ],
                ),
              ),
            Container(
              constraints: BoxConstraints(
                minHeight: compact
                    ? 50
                    : wide
                    ? 68
                    : 54,
              ),
              padding: const EdgeInsets.only(left: 16),
              child: Row(
                children: [
                  ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: constraints.maxWidth * (compact ? 0.3 : 0.46),
                    ),
                    child: Text(
                      screen.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: p.textPrimary,
                        fontSize: compact
                            ? 23
                            : wide
                            ? 34
                            : 27,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -1,
                      ),
                    ),
                  ),
                  if (compact && project != null) ...[
                    const SizedBox(width: 12),
                    Flexible(child: project),
                  ],
                  // Let enlarged controls scroll rather than reducing hit areas.
                  Expanded(
                    flex: 3,
                    child: SingleChildScrollView(
                      primary: false,
                      scrollDirection: Axis.horizontal,
                      reverse: true,
                      child: Row(
                        children: [
                          if (range != null)
                            TextButton.icon(
                              key: const Key('instrumentRange'),
                              onPressed: onSetup,
                              style: TextButton.styleFrom(
                                foregroundColor: p.textSecondary,
                                padding: EdgeInsets.zero,
                              ),
                              label: Text(
                                '${range.endMidi - range.startMidi + 1} keys',
                              ),
                              iconAlignment: IconAlignment.end,
                              icon: const Icon(
                                Icons.expand_more_rounded,
                                size: 18,
                              ),
                            ),
                          ?screen.studioControls,
                        ],
                      ),
                    ),
                  ),
                  if (compact) ...[
                    ...screen.appBarActions,
                    inspector!,
                    const SizedBox(width: 8),
                  ],
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

/// A compact, labelled choice without a full-width segmented control.
class InstrumentModeMenu<T> extends StatelessWidget {
  const InstrumentModeMenu({
    super.key,
    required this.label,
    required this.current,
    required this.options,
    required this.onSelect,
  });

  final String label;
  final T current;
  final List<(T value, String label, String description)> options;
  final ValueChanged<T> onSelect;

  @override
  Widget build(BuildContext context) {
    final palette = StudioPalette.of(context);
    final selected = options.firstWhere((option) => option.$1 == current);
    return MenuAnchor(
      crossAxisUnconstrained: false,
      style: MenuStyle(
        maximumSize: WidgetStatePropertyAll(
          Size(MediaQuery.sizeOf(context).width - 24, double.infinity),
        ),
      ),
      menuChildren: [
        for (final option in options)
          Semantics(
            selected: option.$1 == current,
            child: MenuItemButton(
              key: ValueKey('$label-${option.$2}'),
              onPressed: () => onSelect(option.$1),
              trailingIcon: option.$1 == current
                  ? Icon(Icons.check_rounded, size: 18, color: palette.sky)
                  : null,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: SizedBox(
                  width: (MediaQuery.sizeOf(context).width - 112).clamp(0, 240),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(option.$2),
                      Text(
                        option.$3,
                        style: TextStyle(
                          fontSize: 12,
                          color: palette.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
      builder: (context, controller, child) => Tooltip(
        message: '$label: ${selected.$2}',
        child: TextButton(
          style: TextButton.styleFrom(
            foregroundColor: palette.textSecondary,
            minimumSize: const Size(44, 44),
            padding: EdgeInsets.symmetric(
              horizontal: palette.isStudio ? 4 : 10,
            ),
          ),
          onPressed: () =>
              controller.isOpen ? controller.close() : controller.open(),
          child: Semantics(
            label: '$label: ${selected.$2}',
            excludeSemantics: true,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (palette.isStudio)
                  Flexible(child: Text(selected.$2))
                else
                  Text(selected.$2),
                const SizedBox(width: 4),
                const Icon(Icons.expand_more_rounded, size: 18),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _StudioSelectionSummary extends ConsumerWidget {
  const _StudioSelectionSummary({required this.screen});
  final InstrumentScreen screen;

  Future<void> _addToWriter(BuildContext context, WidgetRef ref) async {
    final onComplete = screen.onHandoffCompleted;
    if (onComplete == null) return;
    await startWriterHandoff(
      context: context,
      ref: ref,
      binding: screen.binding,
      chordResults: detectChordResultsFromExactNotes(
        ref.read(screen.binding.exactNotes),
      ),
      onTransferComplete: onComplete,
    );
  }

  Future<void> _showSelection(BuildContext context) =>
      showStudioModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.85,
        ),
        builder: (_) => _StudioSelectionActions(screen: screen),
      );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = StudioPalette.of(context);
    final notes = ref.watch(screen.binding.selectedNotes);
    final exact = ref.watch(screen.binding.exactNotes);
    final spelling = ref.watch(settingsProvider.select((s) => s.noteSpelling));
    final chords = notes.length >= 2
        ? detectChordResultsFromExactNotes(exact)
        : <ChordDetectionResult>[];
    final count = '${exact.length} ${exact.length == 1 ? 'note' : 'notes'}';
    if (notes.isNotEmpty) {
      final eligibility = screen.binding.eligibilityState;
      if (eligibility != null) ref.watch(eligibility);
      final snapshot = screen.binding.captureSnapshot(ref);
      final eligible =
          exact.isNotEmpty && isWriterEligibleNativeSelection(snapshot);
      final ordered = [...exact]
        ..sort((a, b) => a.midiNote.compareTo(b.midiNote));
      final pitches = snapshot is FretboardSnapshot
          ? ordered
                .map(
                  (n) =>
                      formatRootChoiceLabel(n.pitchClass, spelling: spelling),
                )
                .toSet()
          : ordered.map(
              (n) => formatMidiNoteLabel(n.midiNote, spelling: spelling),
            );
      return _FlowSelection(
        symbol: chords.isEmpty
            ? null
            : formatChordSymbol(chords.first, spelling: spelling),
        pitches: pitches.join(' · '),
        count: count,
        onDetails: () => _showSelection(context),
        onSave: screen.onSaveRequested,
        onWriter: eligible && screen.onHandoffCompleted != null
            ? () => _addToWriter(context, ref)
            : null,
        unavailable: !eligible && snapshot is FretboardSnapshot
            ? _handoffReason(snapshot)
            : null,
      );
    }
    final title = notes.isEmpty
        ? screen.emptyTitle
        : chords.isEmpty
        ? count
        : '${formatChordSymbol(chords.first, spelling: spelling)} · $count';
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: TextButton(
        key: const Key('instrumentSelectionActions'),
        style: TextButton.styleFrom(
          foregroundColor: p.textSecondary,
          disabledForegroundColor: p.textMuted,
          minimumSize: const Size(44, 44),
          padding: const EdgeInsets.symmetric(horizontal: 8),
        ),
        onPressed: notes.isEmpty ? null : () => _showSelection(context),
        child: Row(
          children: [
            Expanded(
              child: Text(
                title,
                key: const Key('instrumentSelectionTitle'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: notes.isEmpty ? p.textMuted : p.textPrimary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            if (notes.isNotEmpty) ...[
              const SizedBox(width: 8),
              const Text('Actions'),
              const SizedBox(width: 4),
              const Icon(Icons.more_horiz_rounded, size: 20),
            ],
          ],
        ),
      ),
    );
  }
}

String _handoffReason(FretboardSnapshot snapshot) =>
    snapshot.inputMode == FretboardInputMode.free
    ? 'Switch to Chord mode and keep one note per string to add this selection to Writer.'
    : 'Chord mode requires one valid note per string. Remove extra or invalid positions to add this selection to Writer.';

/// Only the pitch readout opens details. Save and transfer are direct actions.
class _FlowSelection extends StatelessWidget {
  const _FlowSelection({
    required this.symbol,
    required this.pitches,
    required this.count,
    required this.onDetails,
    required this.onSave,
    required this.onWriter,
    required this.unavailable,
  });

  final String? symbol;
  final String pitches;
  final String count;
  final VoidCallback onDetails;
  final VoidCallback? onSave;
  final VoidCallback? onWriter;
  final String? unavailable;

  @override
  Widget build(BuildContext context) {
    final p = StudioPalette.of(context);
    final short = MediaQuery.sizeOf(context).height < 500;
    final rule = BorderSide(color: p.glassBorder);
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16),
      decoration: BoxDecoration(
        border: short ? null : Border(top: rule, bottom: rule),
      ),
      constraints: BoxConstraints(minHeight: short ? 62 : 82),
      alignment: Alignment.center,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          final stacked =
              width < 300 ||
              width < MediaQuery.textScalerOf(context).scale(280);
          final details = Tooltip(
            message: 'Selection details',
            child: TextButton(
              key: const Key('instrumentSelectionActions'),
              style: TextButton.styleFrom(
                foregroundColor: p.textPrimary,
                padding: EdgeInsets.zero,
                alignment: Alignment.centerLeft,
              ),
              onPressed: onDetails,
              child: Row(
                children: [
                  if (symbol != null) ...[
                    ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: width * (stacked ? 0.42 : 0.22),
                      ),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          symbol!,
                          key: const Key('instrumentSelectionTitle'),
                          style: const TextStyle(
                            fontSize: 44,
                            height: 1.03,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -1.5,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                  ],
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          pitches,
                          key: symbol == null
                              ? const Key('instrumentSelectionTitle')
                              : null,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                count,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: p.textSecondary,
                                  fontSize: 13,
                                ),
                              ),
                            ),
                            Icon(
                              Icons.expand_more_rounded,
                              size: 16,
                              color: p.textSecondary,
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (stacked) details,
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  if (!stacked) Expanded(child: details),
                  IconButton(
                    key: const Key('instrumentSaveIdea'),
                    tooltip: 'Save idea',
                    onPressed: onSave,
                    icon: const Icon(Icons.bookmark_border_rounded, size: 22),
                  ),
                  ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: stacked ? width - 48 : width * 0.46,
                    ),
                    child: FilledButton.icon(
                      key: const Key('addInstrumentSelectionToWriter'),
                      onPressed: onWriter,
                      iconAlignment: IconAlignment.end,
                      icon: const Icon(Icons.arrow_forward_rounded, size: 18),
                      label: const Text(
                        'Add to Writer',
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ),
                ],
              ),
              if (unavailable != null)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Text(
                    unavailable!,
                    key: const Key('writerHandoffUnavailableReason'),
                    style: TextStyle(color: p.textSecondary, fontSize: 13),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _StudioSelectionActions extends ConsumerWidget {
  const _StudioSelectionActions({required this.screen});
  final InstrumentScreen screen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = StudioPalette.of(context);
    final notes = ref.watch(screen.binding.selectedNotes);
    final exact = ref.watch(screen.binding.exactNotes);
    final spelling = ref.watch(settingsProvider.select((s) => s.noteSpelling));
    final chords = notes.length >= 2
        ? detectChordResultsFromExactNotes(exact)
        : <ChordDetectionResult>[];
    final title = chords.isEmpty
        ? 'Exact selection'
        : formatChordSymbol(chords.first, spelling: spelling);
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        key: const Key('instrumentSelectionSheet'),
        padding: const EdgeInsets.fromLTRB(24, 12, 24, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Selection details',
                    style: TextStyle(
                      color: p.textSecondary,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Close selection details',
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
            Text(
              title,
              style: TextStyle(
                color: p.textPrimary,
                fontSize: 24,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              exact
                  .map(
                    (note) =>
                        formatMidiNoteLabel(note.midiNote, spelling: spelling),
                  )
                  .join(' · '),
              style: TextStyle(color: p.textSecondary, height: 1.5),
            ),
          ],
        ),
      ),
    );
  }
}
