/// Add to Writer: one sheet that says what goes in, where, and what it
/// replaces. Used by Fretboard, Piano, the Piano Roll and the Writer's own
/// section blocks.
library;

import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../models/harmony_lane_instrument.dart';
import '../../models/save_system.dart';
import '../../models/songwriter.dart';
import '../../schema/rules/save_system_rules.dart' show isValidSaveName;
import '../../schema/rules/songwriter_rules.dart'
    show effectiveHarmonyInstrument, guitarStrumAnchorLane, tileLaneBlocks;
import '../../schema/rules/writer_handoff_rules.dart';
import '../../store/save_system_store.dart';
import '../../store/settings_store.dart';
import '../../store/songwriter_store.dart';
import '../../store/writer_handoff_target_store.dart';
import '../../theme/studio_theme.dart';
import '../../ui/project_picker_sheet.dart';
import '../../ui/save_library_dialogs.dart' show LibraryChip;
import '../../utils/note_utils.dart' show NoteSpelling;
import '../_mockup_shell.dart' show IconBtn;
import 'songwriter_block_sheet.dart' show blockContent;
import 'songwriter_chord_preview.dart' show displayChordSymbol;
import 'songwriter_split_bar.dart' show SplitBarChords;
import 'songwriter_track.dart';
import 'writer_project_gate.dart';

/// Bars of the section the sheet can add, unless the idea needs more.
const newWriterSectionBars = 8;

/// The length of a section made for an idea of [spanBars] bars.
int newSectionBarsFor(int spanBars) => math.max(newWriterSectionBars, spanBars);

/// Where the sheet puts an idea.
class WriterPlacement {
  const WriterPlacement({
    required this.projectId,
    required this.sectionId,
    required this.laneId,
    required this.startBar,
    this.anchorLaneId,
    this.replaced,
  });

  final String projectId;

  /// Null for a new section of [WriterSource.newSectionBars] bars.
  final String? sectionId;

  /// Null when the track does not exist yet.
  final String? laneId;

  /// The chord track a rhythm lane plays, when it is known.
  final String? anchorLaneId;

  /// The bar to fill, or where the copy being replaced starts.
  final int startBar;

  /// The block this one takes the place of, as it is stored.
  final SongBlock? replaced;
}

/// One thing the sheet can add.
class WriterSource {
  const WriterSource({
    required this.label,
    required this.laneKind,
    required this.add,
    this.harmonyInstrument,
    this.melodySound,
    this.spanBars = 1,
    this.initialName,
    this.acceptsLane,
    this.canStartTrack = false,
    this.problem,
    this.trackNote,
    this.canReplace = false,
    this.canReplaceSplitBars = false,
  });

  final String label;
  final SongLaneKind laneKind;

  /// For a Harmony source, the instrument its track must play on.
  final HarmonyLaneInstrument? harmonyInstrument;

  /// For a Notes source, the sound of a track made for it.
  final MelodyLaneSound? melodySound;

  /// The bars it fills, one after the other.
  final int spanBars;

  /// The name offered for the new save. Null when the source keeps the name it
  /// already has.
  final String? initialName;

  /// Narrows the lanes of [laneKind] and [harmonyInstrument].
  final bool Function(SongLane lane)? acceptsLane;

  /// Whether it may start a track of its own beside those of [laneKind]. It
  /// always may where there is none.
  final bool canStartTrack;

  /// Why it cannot go to this song at all, or null. Asked while the sheet
  /// builds, so that it can watch with [ref] whatever else it depends on.
  final String? Function(WidgetRef ref, SongwriterProjectSnapshot song)?
  problem;

  /// What is worth knowing about a free place on this track, or null. A track
  /// still to be made is null.
  final String? Function(SongLane? lane)? trackNote;

  /// Whether it can take the place of a block. Where it cannot, taken bars say
  /// so.
  final bool canReplace;

  /// Whether replacing also works on a bar split between several chords.
  final bool canReplaceSplitBars;

  /// Adds itself, under [name] when the sheet asked for one. Null when done,
  /// else why nothing was added: the sheet stays open and shows it.
  final String? Function(WriterPlacement placement, String? name) add;

  int get newSectionBars => newSectionBarsFor(spanBars);
}

/// What the sheet added, for the notice that follows.
typedef WriterAddition = ({
  WriterSource source,
  String? name,
  String? replaced,
  String sectionName,
  int bar,
});

/// `bar 3` or `bars 1–4`: the bars [source] fills from [startBar].
String sourceBars(WriterSource source, int startBar) =>
    blockBars(SongBlock(id: '', startBar: startBar, spanBars: source.spanBars));

/// Asks where [sources] go and adds the one chosen. The first one is chosen
/// when the sheet opens, on the first free bar after the last idea added. Null
/// when the sheet is dismissed.
Future<WriterAddition?> showAddToWriterSheet({
  required BuildContext context,
  required List<WriterSource> sources,
}) => showStudioModalBottomSheet<WriterAddition>(
  context: context,
  isScrollControlled: true,
  constraints: BoxConstraints(
    maxWidth: 560,
    maxHeight: MediaQuery.sizeOf(context).height * 0.9,
  ),
  builder: (_) => _AddToWriterSheet(sources: sources),
);

/// The selected project, unless it is the Dump, which holds no song.
String? selectedWriterProjectId(SaveSystemState state) => state.folders
    .where(
      (folder) =>
          folder.id == state.selectedProjectId &&
          folder.kind == SaveFolderKind.project,
    )
    .firstOrNull
    ?.id;

/// A place in the song. No section stands for a new one, no lane for one the
/// insertion makes, no bar for a track that is full.
typedef _Destination = ({String? sectionId, String? laneId, int? bar});

class _AddToWriterSheet extends ConsumerStatefulWidget {
  const _AddToWriterSheet({required this.sources});

  final List<WriterSource> sources;

  @override
  ConsumerState<_AddToWriterSheet> createState() => _AddToWriterSheetState();
}

class _AddToWriterSheetState extends ConsumerState<_AddToWriterSheet> {
  late WriterSource _source = widget.sources.first;
  late final _name = TextEditingController(text: _source.initialName);

  /// The project this sheet places into. Once set, another one becoming
  /// active stops the transfer.
  late String? _projectId = selectedWriterProjectId(
    ref.read(saveSystemProvider),
  );
  _Destination? _chosen;
  String? _refusal;

  /// What the sheet showed last, kept while it closes after an addition: the
  /// song has changed by then, and it would move on to the next free place.
  late Widget _shown;
  bool _added = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  HarmonyLaneInstrument get _defaultInstrument => ref
      .read(songwriterProvider.notifier)
      .projectDefaultHarmonyInstrumentForSelectedProject;

  List<SongLane> _lanes(SongSection section) => [
    for (final lane in section.lanes)
      if (lane.kind == _source.laneKind &&
          (_source.harmonyInstrument == null ||
              effectiveHarmonyInstrument(lane, _defaultInstrument) ==
                  _source.harmonyInstrument) &&
          (_source.acceptsLane?.call(lane) ?? true))
        lane,
  ];

  /// Where the next idea goes in [section], on the track used last there.
  _Destination _placeIn(SongSection section, WriterHandoffTarget? last) {
    final lanes = _lanes(section);
    final used = lanes.where((lane) => lane.id == last?.laneId).firstOrNull;
    final lane = used ?? lanes.firstOrNull;
    return (
      sectionId: section.id,
      laneId: lane?.id,
      bar: firstFreeBar(
        section,
        lane,
        from: used == null ? 0 : last!.startBar,
        spanBars: _source.spanBars,
      ),
    );
  }

  /// The start of a track of its own in [section].
  _Destination _newTrackIn(SongSection section) => (
    sectionId: section.id,
    laneId: null,
    bar: firstFreeBar(section, null, spanBars: _source.spanBars),
  );

  /// The first free bar from the last idea on, through the sections that
  /// follow and then the ones before. A source that can start a track gets one
  /// when nothing is free, or a section when none is long enough.
  _Destination _suggest(List<SongSection> sections) {
    if (sections.isEmpty) return (sectionId: null, laneId: null, bar: 0);
    final target = ref.read(writerHandoffTargetProvider);
    final last = target?.projectId == _projectId ? target : null;
    final start = math.max(
      0,
      sections.indexWhere((section) => section.id == last?.sectionId),
    );
    for (var offset = 0; offset < sections.length; offset++) {
      final section = sections[(start + offset) % sections.length];
      if (_unavailable(section, _lanes(section).firstOrNull) != null) continue;
      final place = _placeIn(section, last);
      if (place.bar != null) return place;
    }
    if (_source.canStartTrack) {
      for (var offset = 0; offset < sections.length; offset++) {
        final place = _newTrackIn(sections[(start + offset) % sections.length]);
        if (place.bar != null) return place;
      }
      return (sectionId: null, laneId: null, bar: 0);
    }
    return _placeIn(sections[start], last);
  }

  bool _stillThere(_Destination place, List<SongSection> sections) {
    if (place.sectionId == null) return true;
    final section = sections
        .where((section) => section.id == place.sectionId)
        .firstOrNull;
    return section != null &&
        (place.bar ?? 0) < section.lengthBars &&
        (place.laneId == null
            ? _source.canStartTrack || _lanes(section).isEmpty
            : _lanes(section).any((lane) => lane.id == place.laneId));
  }

  /// Why this track cannot take the source at all, or null.
  String? _unavailable(SongSection? section, SongLane? lane) {
    if (_source.laneKind != SongLaneKind.guitarStrum ||
        lane != null ||
        canStartGuitarStrumLane(section, projectDefault: _defaultInstrument)) {
      return null;
    }
    return 'This section has no guitar chords for the rhythm to play. '
        'Add a guitar Chords track in Writer first.';
  }

  Future<void> _chooseProject() async {
    if (ref.read(songwriterProvider).sections.isEmpty) {
      await ProjectPickerSheet.show(context, allowDump: false);
    } else {
      // The song on screen has no project: opening one would replace it.
      await ensureWriterProject(
        context,
        ref,
        reason: 'Ideas are added to the song of a project.',
      );
    }
    if (!mounted) return;
    setState(() {
      _projectId = selectedWriterProjectId(ref.read(saveSystemProvider));
      _chosen = null;
      _refusal = null;
    });
  }

  void _choose(_Destination place) => setState(() {
    _chosen = place;
    _refusal = null;
  });

  void _chooseSource(WriterSource source) => setState(() {
    // A name the user typed stays.
    if (_name.text == (_source.initialName ?? '')) {
      _name.text = source.initialName ?? '';
    }
    _source = source;
    _refusal = null;
  });

  void _add(_View view) {
    final placement = view.placement;
    if (placement == null) return;
    if (selectedWriterProjectId(ref.read(saveSystemProvider)) != _projectId) {
      return;
    }
    final name = _source.initialName == null ? null : _name.text.trim();
    final refusal = _source.add(placement, name);
    if (refusal != null) {
      HapticFeedback.heavyImpact();
      setState(() => _refusal = refusal);
      return;
    }
    _added = true;
    HapticFeedback.mediumImpact();
    final sections = ref.read(songwriterProvider).sections;
    final index = placement.sectionId == null
        ? sections.length - 1
        : sections.indexWhere((section) => section.id == placement.sectionId);
    final section = sections[index];
    final lane = placement.laneId == null
        ? _lanes(section)
              .where(
                (lane) => lane.blocks.any(
                  (block) => block.startBar == placement.startBar,
                ),
              )
              // A new track goes after the others.
              .lastOrNull
        : null;
    final laneId = placement.laneId ?? lane?.id;
    if (laneId != null) {
      ref
          .read(writerHandoffTargetProvider.notifier)
          .remember(
            WriterHandoffTarget(
              projectId: placement.projectId,
              sectionId: section.id,
              laneId: laneId,
              startBar: placement.startBar,
            ),
          );
    }
    Navigator.of(context).pop((
      source: _source,
      name: name,
      replaced: view.occupant,
      sectionName: sectionDisplayName(section, index),
      bar: placement.startBar,
    ));
  }

  /// Everything the sheet says about the chosen place.
  _View _view(SongwriterProjectSnapshot project, NoteSpelling spelling) {
    final sections = project.sections;
    final chosen = _chosen;
    final place = chosen != null && _stillThere(chosen, sections)
        ? chosen
        : _suggest(sections);
    final index = sections.indexWhere(
      (section) => section.id == place.sectionId,
    );
    final section = index < 0 ? null : sections[index];
    final lanes = section == null ? const <SongLane>[] : _lanes(section);
    final lane = lanes.where((lane) => lane.id == place.laneId).firstOrNull;
    final bar = place.bar;
    final span = _source.spanBars;
    final copy = section == null || bar == null
        ? null
        : placementAtBar(section, lane, bar, spanBars: span);
    final stored = lane?.blocks
        .where((block) => block.id == copy?.id)
        .firstOrNull;
    final occupant = copy == null ? null : _occupant(project, lane!, copy);

    String? note;
    var blocked = false;
    final unavailable =
        _source.problem?.call(ref, project) ?? _unavailable(section, lane);
    if (unavailable != null) {
      note = unavailable;
      blocked = true;
    } else if (span > 1 && section != null && section.lengthBars < span) {
      note =
          '${sectionDisplayName(section, index)} has '
          '${_bars(section.lengthBars)} and this needs $span. Choose a longer '
          'section or a new one.';
      blocked = true;
    } else if (bar == null && span > 1) {
      note =
          'This track has no $span free bars in a row. Choose another '
          '${_source.canStartTrack ? 'track or section' : 'section'}.';
      blocked = true;
    } else if (bar == null) {
      note = _source.canReplace
          ? 'Every bar of this track is taken. Choose one to replace, or '
                'another section.'
          : 'Every bar of this track is taken. Choose another '
                '${_source.canStartTrack ? 'track or section' : 'section'}.';
      blocked = true;
    } else if (bar + span > (section?.lengthBars ?? _source.newSectionBars)) {
      note =
          'This needs $span bars and would run past the end of the section. '
          'Choose an earlier bar.';
      blocked = true;
    } else if (copy != null && !_source.canReplace) {
      note = span == 1
          ? 'Bar ${bar + 1} holds $occupant. Choose a free bar.'
          : '${blockBars(copy).replaceFirst('b', 'B')} '
                '${copy.spanBars == 1 ? 'holds' : 'hold'} $occupant. '
                'Choose $span free bars in a row.';
      blocked = true;
    } else if (copy != null &&
        copy.chordSegments.length > 1 &&
        !_source.canReplaceSplitBars) {
      note =
          'Bar ${bar + 1} is split between $occupant. Use Merge bar in Writer '
          'before replacing it.';
      blocked = true;
    } else if (copy != null) {
      final where = copy.spanBars == 1 ? '' : ' on ${blockBars(copy)}';
      final copies = tileLaneBlocks(
        lane!,
        sectionLengthBars: section!.lengthBars,
      ).where((block) => block.id == copy.id);
      note = copies.length == 1
          ? 'Replaces $occupant$where.'
          : 'Replaces $occupant$where. It repeats, so every copy changes.';
    } else if (section != null &&
        !canPlaceAt(section, lane, bar, spanBars: span)) {
      note =
          'This track repeats, and adding here would move its copies. '
          'Choose another bar'
          '${_source.canStartTrack ? ' or a new track' : ''}.';
      blocked = true;
    } else if (lane != null &&
        lane.kind == SongLaneKind.guitarStrum &&
        _anchor(section!, lane) == null) {
      note =
          'This rhythm plays no chords yet. Choose them in Writer with Plays….';
    } else {
      note = _source.trackNote?.call(lane);
    }

    return _View(
      section: section,
      sectionName: section == null
          ? _newSection
          : sectionDisplayName(section, index),
      lanes: lanes,
      lane: lane,
      bar: bar,
      occupant: occupant,
      note: note,
      action: bar == null
          ? 'Choose a bar'
          : copy == null
          ? 'Add to ${sourceBars(_source, bar)}'
          : !_source.canReplace
          ? 'Choose a bar'
          : 'Replace ${blockBars(copy)}',
      replaces: copy != null && !blocked,
      placement: blocked || _projectId == null
          ? null
          : WriterPlacement(
              projectId: _projectId!,
              sectionId: section?.id,
              laneId: lane?.id,
              anchorLaneId: lane == null ? null : _anchor(section!, lane)?.id,
              startBar: copy?.startBar ?? bar!,
              replaced: stored,
            ),
    );
  }

  String get _newSection => 'New ${_source.newSectionBars}-bar section';

  static String _bars(int count) => count == 1 ? '1 bar' : '$count bars';

  SongLane? _anchor(SongSection section, SongLane lane) =>
      guitarStrumAnchorLane(section, lane, projectDefault: _defaultInstrument);

  String _occupant(
    SongwriterProjectSnapshot project,
    SongLane lane,
    SongBlock block,
  ) {
    if (lane.kind != SongLaneKind.harmony) {
      return blockContent(
        project,
        ref.read(saveSystemProvider),
        lane,
        block,
      ).name;
    }
    final spelling = ref.read(settingsProvider).noteSpelling;
    if (block.chordSegments.isNotEmpty) {
      return block.chordSegments
          .map((segment) => SplitBarChords.segmentLabel(segment, spelling))
          .toSet()
          .join(' · ');
    }
    if (block.isSilent) return 'a silent bar';
    return displayChordSymbol(
          block.chordSymbol,
          block.chordRootPc,
          block.chordQuality,
          spelling,
        ) ??
        'a chord';
  }

  @override
  Widget build(BuildContext context) =>
      _added ? _shown : _shown = _sheet(context);

  Widget _sheet(BuildContext context) {
    final palette = StudioPalette.of(context);
    final project = ref.watch(songwriterProvider);
    final spelling = ref.watch(settingsProvider.select((s) => s.noteSpelling));
    watchDefaultHarmonyInstrument(ref);
    final current = ref.watch(
      saveSystemProvider.select(selectedWriterProjectId),
    );
    final projectChanged = _projectId != null && current != _projectId;
    final view = _view(project, spelling);
    final named = _source.initialName != null;
    final nameValid = !named || isValidSaveName(_name.text);

    final header = Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 12, 4),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              header: true,
              child: Text(
                'Add to Writer',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: palette.textPrimary,
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
          Semantics(
            label: 'Close',
            button: true,
            child: IconBtn(
              icon: Icons.close_rounded,
              onTap: () => Navigator.of(context).maybePop(),
            ),
          ),
        ],
      ),
    );

    final body = Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Line(
            label: 'What',
            child: widget.sources.length == 1
                ? _Value(_source.label)
                : Wrap(
                    spacing: 8,
                    children: [
                      for (final (index, source) in widget.sources.indexed)
                        LibraryChip(
                          key: Key('writerHandoffWhat_$index'),
                          label: source.label,
                          selected: source == _source,
                          color: palette.sky,
                          onTap: () => _chooseSource(source),
                        ),
                    ],
                  ),
          ),
          if (_projectId == null)
            _Line(
              label: 'Where',
              child: Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton(
                  key: const Key('writerHandoffChooseProject'),
                  onPressed: _chooseProject,
                  child: const Text('Choose project…'),
                ),
              ),
            )
          else ...[
            _Line(
              label: 'Where',
              child: Wrap(
                spacing: 16,
                children: [_sectionMenu(project.sections, view), _track(view)],
              ),
            ),
            const SizedBox(height: 4),
            _BarGrid(
              sectionId: view.section?.id,
              sectionName: view.sectionName,
              lengthBars: view.section?.lengthBars ?? _source.newSectionBars,
              selected: view.bar,
              span: _source.spanBars,
              occupant: (bar) {
                final section = view.section;
                final lane = view.lane;
                if (section == null || lane == null) return null;
                final block = placementAtBar(section, lane, bar);
                return block == null ? null : _occupant(project, lane, block);
              },
              onSelected: (bar) => _choose((
                sectionId: view.section?.id,
                laneId: view.lane?.id,
                bar: bar,
              )),
            ),
          ],
          if (named) ...[
            const SizedBox(height: 8),
            _Line(
              label: 'Name',
              child: TextField(
                key: const Key('writerImportNameField'),
                controller: _name,
                maxLength: 80,
                textInputAction: TextInputAction.done,
                style: TextStyle(color: palette.textPrimary, fontSize: 15),
                decoration: InputDecoration(
                  hintText: 'Name',
                  counterText: '',
                  isDense: true,
                  errorText: nameValid ? null : 'Give it a name.',
                ),
                onChanged: (_) => setState(() => _refusal = null),
              ),
            ),
          ],
        ],
      ),
    );

    final (message, warns) = projectChanged
        ? (
            'The active project changed while you were choosing a bar. '
                'Nothing was added.',
            true,
          )
        : _refusal != null
        ? (_refusal, true)
        : _projectId == null
        ? ('Ideas are added to the song of a project.', false)
        : (view.note, view.placement == null || view.replaces);
    final footer = _Footer(
      message: message,
      warns: warns,
      action: view.action,
      replaces: view.replaces,
      onPressed: view.placement == null || projectChanged || !nameValid
          ? null
          : () => _add(view),
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        // With the keyboard up on a short screen a fixed header and footer
        // would leave no room for the field being typed in.
        final whole =
            constraints.maxHeight <
            MediaQuery.textScalerOf(context).scale(120) + 160;
        return SafeArea(
          top: false,
          child: whole
              ? SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [header, body, footer],
                  ),
                )
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    header,
                    Flexible(child: SingleChildScrollView(child: body)),
                    footer,
                  ],
                ),
        );
      },
    );
  }

  Widget _sectionMenu(List<SongSection> sections, _View view) =>
      _ValueMenu<String>(
        key: const Key('writerHandoffSection'),
        what: 'Section',
        value: view.sectionName,
        current: view.section?.id ?? '',
        choices: [
          for (final (index, section) in sections.indexed)
            (section.id, sectionDisplayName(section, index)),
          ('', _newSection),
        ],
        onSelected: (id) => _choose(
          id.isEmpty
              ? (sectionId: null, laneId: null, bar: 0)
              : _chosenSection(
                  sections.firstWhere((section) => section.id == id),
                ),
        ),
      );

  _Destination _chosenSection(SongSection section) {
    final place = _placeIn(section, ref.read(writerHandoffTargetProvider));
    return place.bar == null && _source.canStartTrack
        ? _newTrackIn(section)
        : place;
  }

  Widget _track(_View view) {
    final section = view.section;
    final track = SongTrack(
      section:
          section ??
          const SongSection(id: '', lengthBars: 1, order: 0, lanes: []),
      lane:
          view.lane ??
          SongLane(
            id: '',
            kind: _source.laneKind,
            order: 0,
            harmonyInstrument: _source.harmonyInstrument,
            melodySound: _source.melodySound,
          ),
      defaultInstrument: _defaultInstrument,
    );
    final newTrack = 'New ${track.kindName} track';
    final offersNew = section != null && _source.canStartTrack;
    if (section == null || (view.lane == null && view.lanes.isEmpty)) {
      return _Value(newTrack, icon: track.icon);
    }
    String name(SongLane lane) {
      final own = laneDisplayName(section, lane);
      final anchor = _anchor(section, lane);
      return anchor == null
          ? own
          : '$own · ${laneDisplayName(section, anchor)}';
    }

    final current = view.lane;
    if (view.lanes.length == 1 && !offersNew) {
      return _Value(name(view.lanes.single), icon: track.icon);
    }
    return _ValueMenu<String>(
      key: const Key('writerHandoffTrack'),
      what: 'Track',
      value: current == null ? newTrack : name(current),
      icon: track.icon,
      current: current?.id ?? '',
      choices: [
        for (final lane in view.lanes) (lane.id, name(lane)),
        if (offersNew) ('', newTrack),
      ],
      onSelected: (id) {
        if (id.isEmpty) return _choose(_newTrackIn(section));
        final lane = view.lanes.firstWhere((lane) => lane.id == id);
        _choose((
          sectionId: section.id,
          laneId: id,
          bar: firstFreeBar(section, lane, spanBars: _source.spanBars),
        ));
      },
    );
  }
}

class _View {
  const _View({
    required this.section,
    required this.sectionName,
    required this.lanes,
    required this.lane,
    required this.bar,
    required this.occupant,
    required this.note,
    required this.action,
    required this.replaces,
    required this.placement,
  });

  /// Null for a new section.
  final SongSection? section;
  final String sectionName;
  final List<SongLane> lanes;
  final SongLane? lane;
  final int? bar;

  /// What the chosen bar holds now.
  final String? occupant;
  final String? note;
  final String action;
  final bool replaces;

  /// Null while nothing can be added.
  final WriterPlacement? placement;
}

/// A row of the sheet: what it is about, then its content. The name goes above
/// when large text leaves no room beside it.
class _Line extends StatelessWidget {
  const _Line({required this.label, required this.child});
  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final scaler = MediaQuery.textScalerOf(context);
      final text = Text(
        label,
        style: TextStyle(
          color: StudioPalette.of(context).textSecondary,
          fontSize: 13,
        ),
      );
      if (constraints.maxWidth < scaler.scale(270)) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [text, child],
        );
      }
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: scaler.scale(52),
            height: math.max(44, scaler.scale(20)),
            child: Align(alignment: Alignment.centerLeft, child: text),
          ),
          Expanded(child: child),
        ],
      );
    },
  );
}

/// A value of the sheet, as tall as the controls beside it.
class _Value extends StatelessWidget {
  const _Value(this.text, {this.icon, this.opens = false});
  final String text;
  final IconData? icon;

  /// Drawn with an arrow: tapping it offers other values.
  final bool opens;

  @override
  Widget build(BuildContext context) {
    final palette = StudioPalette.of(context);
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 44),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 18, color: palette.textSecondary),
            const SizedBox(width: 6),
          ],
          Flexible(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: palette.textPrimary,
                fontSize: 15,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          if (opens)
            Icon(
              Icons.arrow_drop_down_rounded,
              size: 22,
              color: palette.textMuted,
            ),
        ],
      ),
    );
  }
}

class _ValueMenu<T> extends StatelessWidget {
  const _ValueMenu({
    super.key,
    required this.what,
    required this.value,
    this.icon,
    required this.current,
    required this.choices,
    required this.onSelected,
  });

  /// What is being chosen, for the tooltip and screen readers.
  final String what;
  final String value;
  final IconData? icon;
  final T current;
  final List<(T, String)> choices;
  final ValueChanged<T> onSelected;

  @override
  Widget build(BuildContext context) => PopupMenuButton<T>(
    tooltip: what,
    initialValue: current,
    onSelected: onSelected,
    itemBuilder: (_) => [
      for (final (value, label) in choices)
        CheckedPopupMenuItem(
          value: value,
          checked: value == current,
          child: Text(label),
        ),
    ],
    child: _Value(value, icon: icon, opens: true),
  );
}

/// The bars of a section in rows of eight, or of four where eight targets do
/// not fit. A taken bar shows what it holds.
class _BarGrid extends StatelessWidget {
  const _BarGrid({
    required this.sectionId,
    required this.sectionName,
    required this.lengthBars,
    required this.selected,
    required this.span,
    required this.occupant,
    required this.onSelected,
  });

  final String? sectionId;
  final String sectionName;
  final int lengthBars;

  /// The first of the [span] bars chosen.
  final int? selected;
  final int span;
  final String? Function(int bar) occupant;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final columns = constraints.maxWidth >= 8 * 44 ? 8 : 4;
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var row = 0; row * columns < lengthBars; row++)
            Row(
              children: [
                for (var column = 0; column < columns; column++)
                  Expanded(
                    child: row * columns + column < lengthBars
                        ? _cell(context, row * columns + column)
                        : const SizedBox.shrink(),
                  ),
              ],
            ),
        ],
      );
    },
  );

  Widget _cell(BuildContext context, int bar) {
    final palette = StudioPalette.of(context);
    final scaler = MediaQuery.textScalerOf(context);
    final held = occupant(bar);
    final first = selected;
    final chosen = first != null && bar >= first && bar < first + span;
    return Semantics(
      button: true,
      selected: chosen,
      label:
          '$sectionName, bar ${bar + 1}, '
          '${held == null ? 'Available' : 'Occupied by $held'}',
      excludeSemantics: true,
      onTap: () => onSelected(bar),
      child: SizedBox(
        height: math.max(48, scaler.scale(38) + 4),
        child: Padding(
          padding: const EdgeInsets.all(2),
          child: Material(
            color: chosen
                ? palette.sky.withValues(alpha: 0.18)
                : held == null
                ? Colors.transparent
                : palette.surface,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8),
              side: BorderSide(
                color: chosen ? palette.sky : palette.glassBorder,
                width: chosen ? 2 : 1,
              ),
            ),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              key: Key('writerHandoffBar_${sectionId ?? 'new'}_$bar'),
              onTap: () => onSelected(bar),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    '${bar + 1}',
                    maxLines: 1,
                    style: TextStyle(
                      color: held == null || chosen
                          ? palette.textPrimary
                          : palette.textSecondary,
                      fontSize: 14,
                      height: 1.15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (held != null)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 2),
                      child: Text(
                        held,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: palette.textSecondary,
                          fontSize: 12,
                          height: 1.15,
                        ),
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

/// What the button does to the song, and the button.
class _Footer extends StatelessWidget {
  const _Footer({
    required this.message,
    required this.warns,
    required this.action,
    required this.replaces,
    required this.onPressed,
  });

  final String? message;
  final bool warns;
  final String action;
  final bool replaces;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final palette = StudioPalette.of(context);
    final text = message == null
        ? null
        : Semantics(
            liveRegion: true,
            child: Text(
              message!,
              key: const Key('writerHandoffNote'),
              style: TextStyle(
                color: warns ? palette.textPrimary : palette.textSecondary,
                fontSize: 13,
                height: 1.3,
              ),
            ),
          );
    final button = FilledButton(
      key: const Key('confirmWriterImportName'),
      style: replaces
          ? FilledButton.styleFrom(
              backgroundColor: palette.red,
              foregroundColor: palette.dialogBg,
            )
          : null,
      onPressed: onPressed,
      child: Text(action),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxWidth <
              MediaQuery.textScalerOf(context).scale(300)) {
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (text != null) ...[text, const SizedBox(height: 8)],
                button,
              ],
            );
          }
          return Row(
            children: [
              Expanded(child: text ?? const SizedBox.shrink()),
              const SizedBox(width: 12),
              button,
            ],
          );
        },
      ),
    );
  }
}
