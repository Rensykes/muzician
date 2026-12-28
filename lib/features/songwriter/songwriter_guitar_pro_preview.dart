import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../models/fretboard.dart' show TuningName;
import '../../models/guitar_sound.dart' show GuitarTone;
import '../../models/harmony_lane_instrument.dart';
import '../../models/songwriter.dart';
import '../../schema/rules/fretboard_rules.dart' show tunings;
import '../../schema/rules/guitar_pro_import_rules.dart';
import '../../schema/rules/songwriter_play_along_rules.dart';
import '../../schema/rules/songwriter_playback_rules.dart'
    show sectionBarGlobalTick;
import '../../store/fretboard_store.dart' show fretboardProvider;
import '../../store/settings_store.dart' show settingsProvider;
import '../../theme/studio_theme.dart';
import '../fretboard/tuning_selector.dart' show formatTuningName;
import '../../utils/note_utils.dart' show chromaticNotes, formatRootChoiceLabel;

/// Session choices to apply only after the new project is safely created.
/// A null tuning leaves the global Fretboard alone.
typedef GuitarProPreviewChoice = ({
  PlayAlongFollowOption lane,
  PlayAlongView view,
  int startTick,
  TuningName? tuning,
  bool practice,
});

typedef _Part = ({PlayAlongFollowOption lane, PlayAlongView view, int count});

String _viewLabel(PlayAlongView view) => switch (view) {
  PlayAlongView.fretboard => 'Fretboard',
  PlayAlongView.sequencer => 'Sequencer',
  PlayAlongView.piano => 'Piano',
  PlayAlongView.pianoRoll => 'Piano roll',
};

List<_Part> _parts(GuitarProImport imported) {
  final project = imported.project;
  final lanes = playAlongFollowOptions(
    project,
    defaultInstrument: HarmonyLaneInstrument.fretboard,
    preference: GuitarTone.clean,
  );
  final counts = {
    for (final pattern in project.melodyPatterns)
      pattern.id: pattern.notes.length,
  };
  // The GP builder keeps every Melody lane in order in every section (even
  // empty ones), followed by a single merged Drum lane. Labels can repeat.
  return lanes.map((lane) {
    final view = initialLaneView(project, lane.kind, lane.trackId);
    var count = 0;
    if (lane.kind == SongLaneKind.drum) {
      count = imported.report.notes.drumHitsImported;
    } else {
      for (final section in project.sections) {
        for (final block in section.lanes[lane.index].blocks) {
          count += counts[block.patternId] ?? 0;
        }
      }
    }
    return (lane: lane, view: view, count: count);
  }).toList();
}

/// Reviews the mapped score without opening a project or editing the draft.
class GuitarProImportPreview extends ConsumerStatefulWidget {
  const GuitarProImportPreview({
    super.key,
    required this.fileName,
    required this.imported,
  });

  final String fileName;
  final GuitarProImport imported;

  @override
  ConsumerState<GuitarProImportPreview> createState() =>
      _GuitarProImportPreviewState();
}

class _GuitarProImportPreviewState
    extends ConsumerState<GuitarProImportPreview> {
  final _scroll = ScrollController();
  late final _tracks = _parts(widget.imported);
  late _Part _follow = _tracks.firstWhere(
    (track) => track.view == PlayAlongView.fretboard,
    orElse: () => _tracks.first,
  );
  int _start = 0;
  bool _keepTuning = false;
  bool _showReport = false;
  final _reportScroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    _reportScroll.dispose();
    super.dispose();
  }

  TuningName? _tuningChange(TuningName current) {
    final tuning = widget.imported.fretboardTuning;
    return _keepTuning || current == tuning ? null : tuning;
  }

  void _create({required bool practice}) {
    final project = widget.imported.project;
    final previous = ref.read(fretboardProvider).currentTuning;
    Navigator.pop<GuitarProPreviewChoice>(context, (
      lane: _follow.lane,
      view: _follow.view,
      startTick: sectionBarGlobalTick(
        project.sections,
        project.config,
        project.sections[_start].id,
        0,
      ),
      tuning: _tuningChange(previous),
      practice: practice,
    ));
  }

  String _metadata() {
    final spelling = ref.watch(settingsProvider.select((s) => s.noteSpelling));
    final config = widget.imported.project.config;
    final root = config.keyRoot;
    final key = root == null
        ? 'No key'
        : '${formatRootChoiceLabel(chromaticNotes[root], spelling: spelling)} '
                  '${config.keyScaleName ?? ''}'
              .trim();
    return '${config.tempo} BPM · ${config.beatsPerBar}/${config.beatUnit} · $key';
  }

  Widget _overview(StudioPalette palette, TextStyle heading) {
    final project = widget.imported.project;
    final report = widget.imported.report;
    final notes = report.notes;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          '${widget.fileName}  /  Preview',
          style: TextStyle(color: palette.sky),
        ),
        Text(project.name, style: heading.copyWith(fontSize: 24)),
        Text(_metadata()),
        const SizedBox(height: 12),
        Text(
          '${report.notesKept} / ${report.notesTotal} '
          '${report.notesTotal == 1 ? 'note' : 'notes'} ready',
          style: heading.copyWith(color: palette.sky),
        ),
        Text(
          '${notes.barsImported} ${notes.barsImported == 1 ? 'bar' : 'bars'} · '
          '${notes.sectionCount} ${notes.sectionCount == 1 ? 'section' : 'sections'}',
        ),
        if (notes.fretboardNotesImported > 0)
          Text(
            '${notes.fretboardNotesImported} '
            '${notes.fretboardNotesImported == 1 ? 'note keeps its' : 'notes keep their'} '
            'string and fret.',
          ),
        Divider(height: 24, color: palette.glassBorder),
        Text('Follow a part', style: heading),
        Text(
          report.tracks == 1
              ? '1 track included'
              : 'All ${report.tracks} tracks included',
        ),
        if (project.sections.length > 1)
          DropdownButton<int>(
            isExpanded: true,
            itemHeight: null,
            value: _start,
            items: [
              for (final (i, section) in project.sections.indexed)
                DropdownMenuItem(
                  value: i,
                  child: Text(
                    'Start at ${section.label ?? 'Section ${i + 1}'}',
                  ),
                ),
            ],
            onChanged: (index) {
              if (index != null) {
                setState(() => _start = index);
              }
            },
          )
        else
          Text('Start at ${project.sections.first.label ?? 'Section 1'}'),
        RadioGroup<_Part>(
          groupValue: _follow,
          onChanged: (part) {
            if (part != null) {
              setState(() => _follow = part);
            }
          },
          child: Column(
            children: [
              for (final track in _tracks)
                RadioListTile<_Part>(
                  value: track,
                  contentPadding: EdgeInsets.zero,
                  activeColor: palette.sky,
                  selected: track == _follow,
                  title: Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    spacing: 8,
                    children: [
                      Text(track.lane.label),
                      Text(
                        '${track.count} · ${_viewLabel(track.view)}',
                        style: TextStyle(
                          color: palette.textSecondary,
                          fontSize: 14,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  String _tuningTitle(TuningName name) => formatTuningName(
    tunings[name]!,
    ref.watch(settingsProvider.select((s) => s.noteSpelling)),
  );

  Widget _details(StudioPalette palette, TextStyle heading) {
    final previous = ref.watch(
      fretboardProvider.select((s) => s.currentTuning),
    );
    final tuning = widget.imported.fretboardTuning;
    final current = _tuningTitle(previous);
    final report = widget.imported.report;
    final carried = report.carried;
    final flow = palette.isStudio;
    final positions = report.notes.fretboardNotesImported;
    final tabs = switch (positions) {
      0 => '',
      1 => '1 note keeps its string and fret. ',
      _ => '$positions notes keep their string and fret. ',
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (flow && tuning == previous)
          Text(
            'Guitar tuning   ·   $current',
            style: heading.copyWith(fontSize: 14, letterSpacing: .35),
          )
        else if (tuning == null || tuning == previous)
          Text('Fretboard tuning stays at $current.')
        else ...[
          Text('Guitar tuning · ${_tuningTitle(tuning)}', style: heading),
          Text(
            _keepTuning
                ? 'The original positions stay in the project. Switch to the '
                      'matching tuning to see them.'
                : 'Creating this project changes the Fretboard tuning from '
                      '$current to ${_tuningTitle(tuning)} across all projects.',
          ),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            title: Text('Keep $current'),
            value: _keepTuning,
            onChanged: (value) => setState(() => _keepTuning = value ?? false),
          ),
        ],
        if (flow) ...[
          Container(
            margin: const EdgeInsets.symmetric(vertical: 12),
            padding: const EdgeInsets.only(left: 12),
            decoration: BoxDecoration(
              border: Border(left: BorderSide(color: palette.orange, width: 3)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 4,
              children: [
                Text(
                  'Notes, not chord symbols',
                  style: heading.copyWith(color: palette.orange, fontSize: 15),
                ),
                Text('${tabs}Add your own chords in Writer.'),
              ],
            ),
          ),
          const Text(
            'Effects, dynamics, diagrams, lyrics and mix settings won’t transfer. Voices are merged.',
          ),
          Semantics(
            expanded: _showReport,
            child: TextButton(
              key: const Key('guitarProImportDetails'),
              style: TextButton.styleFrom(
                padding: EdgeInsets.zero,
                alignment: Alignment.centerLeft,
              ),
              onPressed: () => setState(() => _showReport = !_showReport),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: Text(
                      'Import details · ${report.losses.length} warnings',
                    ),
                  ),
                  Icon(_showReport ? Icons.expand_less : Icons.expand_more),
                ],
              ),
            ),
          ),
        ],
        if (!flow || _showReport)
          for (final (title, lines, color) in [
            if (carried.isNotEmpty)
              ('How it came across:', carried, palette.textPrimary),
            ('Not carried over:', report.losses, palette.orange),
          ]) ...[
            const SizedBox(height: 16),
            Text(title, style: heading.copyWith(color: color)),
            for (final line in lines)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text('• $line'),
              ),
          ],
      ],
    );
  }

  Widget _actions({required bool stacked, double? flowHeight}) {
    final actionStyle = flowHeight == null
        ? null
        : TextStyle(
            fontFamily: StudioPalette.of(context).fontFamily,
            fontSize: flowHeight >= 52 ? 17 : 15,
            fontWeight: FontWeight.w700,
          );
    final minimum = flowHeight == null ? null : Size(44, flowHeight);
    final writer = FilledButton(
      style: FilledButton.styleFrom(
        visualDensity: VisualDensity.standard,
        minimumSize: minimum,
        textStyle: actionStyle,
      ),
      onPressed: () => _create(practice: false),
      child: const Text('Create & open Writer', textAlign: TextAlign.center),
    );
    final practice = OutlinedButton(
      style: OutlinedButton.styleFrom(
        visualDensity: VisualDensity.standard,
        minimumSize: minimum,
        textStyle: actionStyle,
      ),
      onPressed: () => _create(practice: true),
      child: const Text('Create & practice', textAlign: TextAlign.center),
    );
    return stacked
        ? Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 8,
            children: [writer, practice],
          )
        : Row(
            spacing: 8,
            children: [
              Expanded(child: writer),
              Expanded(child: practice),
            ],
          );
  }

  Widget _flowOverview(
    StudioPalette palette,
    TextStyle heading, {
    required String metadata,
    required bool desktop,
    required bool short,
  }) {
    final project = widget.imported.project;
    final report = widget.imported.report;
    final notes = report.notes;
    final sections = project.sections;
    final file = '${widget.fileName}    /    Preview'.toUpperCase();
    String sectionName(int i) => sections[i].label ?? 'Section ${i + 1}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Tooltip(
          message: widget.fileName,
          child: Text(
            file,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: palette.sky,
              fontSize: 12,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.25,
            ),
          ),
        ),
        SizedBox(height: short ? 2 : 6),
        Tooltip(
          message: project.name,
          child: Text(
            project.name,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: heading.copyWith(
              fontSize: desktop
                  ? 42
                  : short
                  ? 24
                  : 32,
              height: 1.1,
              letterSpacing: -1,
            ),
          ),
        ),
        SizedBox(height: short ? 4 : 8),
        Text(metadata),
        SizedBox(height: short ? 6 : 12),
        Wrap(
          spacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              '${report.notesKept} / ${report.notesTotal}',
              style: heading.copyWith(
                color: palette.sky,
                fontSize: desktop
                    ? 36
                    : short
                    ? 20
                    : 24,
                letterSpacing: -.8,
                height: 1.15,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            Text(
              report.notesTotal == 1 ? 'note ready' : 'notes ready',
              style: TextStyle(color: palette.textPrimary),
            ),
          ],
        ),
        SizedBox(height: short ? 4 : 8),
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          spacing: 8,
          children: [
            Text('${report.tracks} ${report.tracks == 1 ? 'track' : 'tracks'}'),
            Text(
              '${notes.barsImported} ${notes.barsImported == 1 ? 'bar' : 'bars'}',
            ),
            Text(
              '${notes.sectionCount} ${notes.sectionCount == 1 ? 'section' : 'sections'}',
            ),
          ],
        ),
        SizedBox(height: short ? 6 : 12),
        Divider(height: 1, color: palette.glassBorder),
        ConstrainedBox(
          constraints: BoxConstraints(minHeight: desktop ? 64 : 44),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'Follow a part',
                  style: heading.copyWith(fontSize: 15),
                ),
              ),
              if (sections.length > 1)
                Flexible(
                  child: PopupMenuButton<int>(
                    tooltip: 'Start at ${sectionName(_start)}',
                    initialValue: _start,
                    onSelected: (i) => setState(() => _start = i),
                    itemBuilder: (_) => [
                      for (var i = 0; i < sections.length; i++)
                        CheckedPopupMenuItem(
                          value: i,
                          checked: i == _start,
                          child: Text(sectionName(i)),
                        ),
                    ],
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 44),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          Flexible(
                            child: Text(
                              'Start at ${sectionName(_start)}',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: palette.sky,
                                fontSize: 13,
                              ),
                            ),
                          ),
                          Icon(Icons.expand_more, color: palette.sky, size: 18),
                        ],
                      ),
                    ),
                  ),
                )
              else
                Flexible(
                  child: Text(
                    'Start at ${sectionName(0)}',
                    textAlign: TextAlign.end,
                  ),
                ),
            ],
          ),
        ),
        RadioGroup<_Part>(
          groupValue: _follow,
          onChanged: (part) {
            if (part != null) setState(() => _follow = part);
          },
          child: Column(
            children: [
              for (final track in _tracks)
                _FlowPartRow(
                  track: track,
                  selected: track == _follow,
                  desktop: desktop,
                  onTap: () => setState(() => _follow = track),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _flowPreview(StudioPalette palette, TextStyle heading) {
    final tracks = widget.imported.report.tracks;
    final included = tracks == 1
        ? '1 track included'
        : 'All $tracks tracks included';
    final retune = _tuningChange(
      ref.watch(fretboardProvider.select((s) => s.currentTuning)),
    );
    final details = _details(palette, heading);
    final metadata = _metadata();
    return Dialog.fullscreen(
      key: const Key('writerGuitarProPreview'),
      backgroundColor: palette.scaffoldBg,
      child: SafeArea(
        child: LayoutBuilder(
          builder: (context, bounds) {
            final wide = bounds.maxWidth >= 640;
            final short = bounds.maxHeight < 500;
            final desktop = wide && !short && bounds.maxWidth >= 960;
            final inset = wide ? 24.0 : 16.0;
            final overview = _flowOverview(
              palette,
              heading,
              metadata: metadata,
              desktop: desktop,
              short: short,
            );
            final actions = Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 10,
              children: [
                if (retune == null)
                  Text('New project · $included')
                else
                  Text(
                    '$included · Changes tuning to ${_tuningTitle(retune)}',
                    style: TextStyle(
                      color: palette.orange,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                _actions(
                  stacked: true,
                  flowHeight: desktop
                      ? 52
                      : short
                      ? 44
                      : 48,
                ),
              ],
            );
            Widget scroll(ScrollController controller, Widget child) =>
                Scrollbar(
                  controller: controller,
                  child: SingleChildScrollView(
                    key: PageStorageKey((wide, controller)),
                    controller: controller,
                    padding: const EdgeInsets.only(bottom: 8),
                    child: child,
                  ),
                );

            // On very short windows or with large type the action labels
            // can occupy the whole pane. Let them scroll with the report.
            final text = MediaQuery.textScalerOf(context);
            final scrollActions = bounds.maxHeight < 320 * text.scale(14) / 14;
            final controller = wide ? _reportScroll : _scroll;
            final review = Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 12,
              children: [
                if (!wide) overview,
                details,
                if (scrollActions) actions,
              ],
            );
            final pane = Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Flexible(
                  fit: wide ? FlexFit.loose : FlexFit.tight,
                  child: scroll(controller, review),
                ),
                if (!scrollActions) actions,
              ],
            );
            final content = wide
                ? Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: desktop ? 72 : 28,
                    children: [
                      Expanded(child: scroll(_scroll, overview)),
                      Expanded(child: pane),
                    ],
                  )
                : pane;
            return DefaultTextStyle.merge(
              style: TextStyle(
                color: palette.textSecondary,
                fontSize: desktop
                    ? 16
                    : short
                    ? 13
                    : 14,
                height: 1.35,
              ),
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  inset,
                  short ? 0 : 8,
                  inset,
                  short ? 8 : 16,
                ),
                child: Column(
                  children: [
                    ConstrainedBox(
                      constraints: BoxConstraints(
                        minHeight: desktop
                            ? 76
                            : short
                            ? 48
                            : 64,
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Semantics(
                              header: true,
                              namesRoute: true,
                              child: Text(
                                'New project',
                                style: heading.copyWith(
                                  fontSize: desktop ? 30 : 23,
                                  letterSpacing: -.7,
                                ),
                              ),
                            ),
                          ),
                          TextButton(
                            style: TextButton.styleFrom(
                              foregroundColor: palette.textSecondary,
                              padding: EdgeInsets.zero,
                            ),
                            onPressed: () => Navigator.pop(context),
                            child: const Text('Cancel'),
                          ),
                        ],
                      ),
                    ),
                    Divider(height: 1, color: palette.glassBorder),
                    SizedBox(
                      height: desktop
                          ? 56
                          : short
                          ? 10
                          : 16,
                    ),
                    Expanded(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 1080),
                        child: content,
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = StudioPalette.of(context);
    final heading = TextStyle(
      color: palette.textPrimary,
      fontSize: 18,
      fontWeight: FontWeight.w700,
    );
    if (palette.isStudio) {
      return _flowPreview(palette, heading);
    }
    final overview = _overview(palette, heading);
    final details = _details(palette, heading);

    return Dialog(
      key: const Key('writerGuitarProPreview'),
      insetPadding: const EdgeInsets.all(12),
      backgroundColor: palette.dialogBg,
      constraints: const BoxConstraints(maxWidth: 960, maxHeight: 800),
      child: LayoutBuilder(
        builder: (context, bounds) {
          final wide = bounds.maxWidth >= 680;
          final inset = wide ? 24.0 : 16.0;
          final stack = bounds.maxWidth < 440 && bounds.maxHeight >= 440;
          return DefaultTextStyle.merge(
            style: TextStyle(
              color: palette.textSecondary,
              fontSize: 14,
              height: 1.4,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: EdgeInsets.fromLTRB(inset, 4, 4, 4),
                  child: Row(
                    children: [
                      Expanded(
                        child: Semantics(
                          namesRoute: true,
                          header: true,
                          child: Text('New project', style: heading),
                        ),
                      ),
                      TextButton(
                        onPressed: () => Navigator.pop(context),
                        child: const Text('Cancel'),
                      ),
                    ],
                  ),
                ),
                Divider(height: 1, color: palette.glassBorder),
                Flexible(
                  child: Scrollbar(
                    controller: _scroll,
                    thumbVisibility: true,
                    child: SingleChildScrollView(
                      controller: _scroll,
                      padding: EdgeInsets.symmetric(
                        horizontal: inset,
                        vertical: 16,
                      ),
                      child: wide
                          ? Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(child: overview),
                                const SizedBox(width: 32),
                                Expanded(child: details),
                              ],
                            )
                          : Column(
                              children: [
                                overview,
                                const SizedBox(height: 16),
                                details,
                              ],
                            ),
                    ),
                  ),
                ),
                Divider(height: 1, color: palette.glassBorder),
                Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: inset,
                    vertical: 12,
                  ),
                  child: _actions(stacked: stack),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _FlowPartRow extends StatelessWidget {
  const _FlowPartRow({
    required this.track,
    required this.selected,
    required this.desktop,
    required this.onTap,
  });

  final _Part track;
  final bool selected;
  final bool desktop;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = StudioPalette.of(context);
    final ink = selected ? palette.sky : palette.textPrimary;
    final (icon, type) = switch (track.view) {
      PlayAlongView.fretboard => (Icons.grid_on, 'fretboard'),
      PlayAlongView.piano => (Icons.piano_outlined, 'keys'),
      PlayAlongView.sequencer => (Icons.graphic_eq, 'hits'),
      PlayAlongView.pianoRoll => (Icons.view_week_outlined, 'roll'),
    };
    return MergeSemantics(
      child: InkWell(
        onTap: onTap,
        child: Container(
          constraints: BoxConstraints(minHeight: desktop ? 60 : 45),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: palette.glassBorder)),
          ),
          child: Row(
            children: [
              Radio<_Part>(
                value: track,
                visualDensity: VisualDensity.compact,
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              Icon(icon, size: 18, color: ink),
              const SizedBox(width: 8),
              Expanded(
                flex: 3,
                child: Text(
                  track.lane.label,
                  style: TextStyle(color: ink, fontWeight: FontWeight.w700),
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                flex: 2,
                child: Align(
                  alignment: Alignment.centerRight,
                  child: Text(
                    '${track.count} · $type',
                    textAlign: TextAlign.end,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
