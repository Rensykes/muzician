/// Choosing the rhythm of a chord track: the rhythms of the project, some to
/// start from and a new one, for the section, the whole song or a few bars.
///
/// A choice is heard at the next Play with nothing else to set, and is one undo
/// step. The sheet stays open, so that choices can be compared: `▷` plays one
/// bar of a rhythm on the track's first chord without giving it to the track.
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/songwriter.dart';
import '../../schema/rules/songwriter_name_rules.dart';
import '../../schema/rules/songwriter_pattern_turn_rules.dart'
    show sameStrumPattern;
import '../../schema/rules/songwriter_rhythm_rules.dart';
import '../../schema/rules/songwriter_rules.dart' show makeGuitarStrumPattern;
import '../../store/songwriter_rhythm_preview_store.dart';
import '../../store/songwriter_store.dart';
import '../../theme/studio_theme.dart';
import '../_mockup_shell.dart';
import 'guitar_strum_pattern_sheet.dart';
import 'songwriter_strokes.dart';
import 'songwriter_track.dart';
import 'songwriter_track_scope.dart';

/// Some bars of a section, counted from 0; [to] is the one after the last.
typedef RhythmBarRange = ({int from, int to});

/// What a chord track plays without a rhythm.
const oncePerBar = 'Once per bar';

/// Opens the rhythm of the chord track [track]. With [bars], some bars of its
/// section, the choice is for those, and which ones can be changed there.
Future<void> showRhythmSheet(
  BuildContext context,
  SongTrack track, {
  RhythmBarRange? bars,
}) async {
  final container = ProviderScope.containerOf(context, listen: false);
  await showWidgetSheet(
    context: context,
    title: 'Rhythm · ${track.name}',
    child: _RhythmSheet(
      sectionId: track.section.id,
      laneId: track.lane.id,
      bars: bars,
    ),
  );
  stopRhythmPreview(container);
}

/// Stops a rhythm that is being listened to, once its sheet has closed.
void stopRhythmPreview(ProviderContainer container) {
  if (container.exists(rhythmPreviewProvider)) {
    container.read(rhythmPreviewProvider.notifier).stop();
  }
}

/// The name of the rhythm [track] plays in its section, or in some [bars] of
/// it, for a row that opens this sheet: `Folk`, `Folk, Rhythm 2`, or
/// [oncePerBar].
String rhythmValue(SongTrack track, {RhythmBarRange? bars}) {
  final played = rhythmsPlayed(
    track.project,
    track.section,
    track.lane.id,
    projectDefault: track.defaultInstrument,
    fromBar: bars?.from ?? 0,
    toBarExclusive: bars?.to,
  );
  return [
    for (final id in played)
      id == null
          ? oncePerBar
          : rhythmPatternName(track.project.guitarStrumPatterns, id),
  ].join(', ');
}

class _RhythmSheet extends ConsumerStatefulWidget {
  const _RhythmSheet({
    required this.sectionId,
    required this.laneId,
    required this.bars,
  });

  final String sectionId;
  final String laneId;
  final RhythmBarRange? bars;

  @override
  ConsumerState<_RhythmSheet> createState() => _RhythmSheetState();
}

class _RhythmSheetState extends ConsumerState<_RhythmSheet> {
  bool _wholeSong = false;
  late int _from = widget.bars?.from ?? 0;
  late int _to = widget.bars?.to ?? _from + 1;

  /// The starters the project did not have when the sheet opened, with the id
  /// of the copy the project got once one was chosen. They keep their row, so
  /// nothing moves under the finger.
  late final Map<String, String?> _starters = {
    for (final starter in _allStarters(ref.read(songwriterProvider)))
      if (!ref
          .read(songwriterProvider)
          .guitarStrumPatterns
          .any((pattern) => sameStrumPattern(pattern, starter)))
        starter.id: null,
  };

  List<GuitarStrumPattern> _allStarters(SongwriterProjectSnapshot project) =>
      starterRhythms(project.config);

  bool get _someBars => widget.bars != null;

  SongwriterNotifier get _writer => ref.read(songwriterProvider.notifier);

  void _give(GuitarStrumPattern pattern) {
    HapticFeedback.selectionClick();
    _writer.assignRhythm(
      sectionId: widget.sectionId,
      harmonyLaneId: widget.laneId,
      pattern: pattern,
      fromBar: _someBars ? _from : 0,
      toBarExclusive: _someBars ? _to : null,
      wholeSong: _wholeSong,
    );
    if (_starters.containsKey(pattern.id)) {
      _starters[pattern.id] = ref
          .read(songwriterProvider)
          .guitarStrumPatterns
          .where((candidate) => sameStrumPattern(candidate, pattern))
          .firstOrNull
          ?.id;
    }
  }

  void _remove() {
    HapticFeedback.selectionClick();
    _writer.removeRhythm(
      sectionId: widget.sectionId,
      harmonyLaneId: widget.laneId,
      fromBar: _someBars ? _from : 0,
      toBarExclusive: _someBars ? _to : null,
      wholeSong: _wholeSong,
    );
  }

  /// A rhythm with a stroke on every beat, given to the track and opened.
  void _create() {
    final project = ref.read(songwriterProvider);
    final name = newRhythmName(project.guitarStrumPatterns);
    _give(
      makeGuitarStrumPattern(
        name: name,
        lengthTicks: project.config.measureTicks,
        beatTicks: project.config.ticksPerBeat,
      ),
    );
    final created = ref
        .read(songwriterProvider)
        .guitarStrumPatterns
        .where((pattern) => pattern.name == name)
        .firstOrNull;
    if (created != null) _edit(created.id);
  }

  void _edit(String patternId) {
    if (ref.exists(rhythmPreviewProvider)) {
      ref.read(rhythmPreviewProvider.notifier).stop();
    }
    showGuitarStrumPatternSheet(
      context: context,
      patternId: patternId,
      track: (
        sectionId: widget.sectionId,
        laneId: widget.laneId,
        wholeSong: _wholeSong,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = StudioPalette.of(context);
    final project = ref.watch(songwriterProvider);
    final defaultInstrument = watchDefaultHarmonyInstrument(ref);
    final section = project.sections
        .where((section) => section.id == widget.sectionId)
        .firstOrNull;
    final lane = section?.lanes
        .where((lane) => lane.id == widget.laneId)
        .firstOrNull;
    if (section == null || lane == null) {
      return const Padding(
        padding: EdgeInsets.all(16),
        child: Text('That chord track is no longer available.'),
      );
    }
    final track = SongTrack(
      project: project,
      section: section,
      lane: lane,
      defaultInstrument: defaultInstrument,
    );
    if (_from >= section.lengthBars) _from = section.lengthBars - 1;
    _to = _to.clamp(_from + 1, section.lengthBars);

    final places = _wholeSong
        ? chordTrackPlaces(
            project,
            sectionId: section.id,
            harmonyLaneId: lane.id,
          )
        : [(section: section, lane: lane)];
    final played = {
      for (final place in places)
        ...rhythmsPlayed(
          project,
          place.section,
          place.lane.id,
          projectDefault: defaultInstrument,
          fromBar: _someBars ? _from : 0,
          toBarExclusive: _someBars ? _to : null,
        ),
    };
    final rhythms = [
      for (final place in places)
        for (final candidate in place.section.lanes)
          if (candidate.kind == SongLaneKind.guitarStrum &&
              candidate.anchorLaneId == place.lane.id)
            candidate,
    ];
    // A rhythm that never sounds, as older ones on Piano, counts as none.
    final hasRhythm = places.any(
      (place) => rhythmsPlayed(
        project,
        place.section,
        place.lane.id,
        projectDefault: defaultInstrument,
      ).any((id) => id != null),
    );
    final keepsHit =
        hasRhythm &&
        places.every(
          (place) =>
              place.section.lanes.every(
                (lane) =>
                    lane.kind != SongLaneKind.guitarStrum ||
                    lane.anchorLaneId != place.lane.id,
              ) ||
              rhythmKeepsHit(place.section, place.lane.id),
        );
    final problem = !_someBars
        ? null
        : rhythmChangeProblem(
            project,
            sectionId: section.id,
            harmonyLaneId: lane.id,
            fromBar: _from,
            toBarExclusive: _to,
          );
    final preview = ref.watch(rhythmPreviewProvider);

    void listen(String id, GuitarStrumPattern? pattern) {
      final player = ref.read(rhythmPreviewProvider.notifier);
      if (preview == id) return player.stop();
      player.play(
        id: id,
        sectionId: section.id,
        harmonyLaneId: lane.id,
        pattern: pattern,
        replacesHit: !keepsHit,
      );
    }

    _RhythmRow row(String id, GuitarStrumPattern? pattern, {String? ownId}) {
      final selected = pattern == null
          ? played.length == 1 && played.single == null
          : played.length == 1 && ownId != null && played.single == ownId;
      return _RhythmRow(
        id: id,
        name: pattern == null
            ? oncePerBar
            : ownId == null
            ? pattern.name
            : rhythmPatternName(project.guitarStrumPatterns, ownId),
        pattern: pattern,
        beatTicks: project.config.ticksPerBeat,
        measureTicks: project.config.measureTicks,
        onGuitar: track.isGuitarChords,
        selected: selected,
        playing: preview == id,
        onChoose: problem != null
            ? null
            : pattern == null
            // Also when it is the choice: an empty rhythm lane goes away.
            ? _remove
            : selected
            ? () {}
            : () => _give(pattern),
        onListen: () => listen(id, pattern),
        onEdit: ownId == null ? null : () => _edit(ownId),
      );
    }

    final adopted = _starters.values.nonNulls.toSet();
    final own = [
      for (final pattern in project.guitarStrumPatterns)
        if (!adopted.contains(pattern.id)) pattern,
    ];
    final starters = [
      for (final starter in _allStarters(project))
        if (_starters.containsKey(starter.id))
          (
            starter: starter,
            own: project.guitarStrumPatterns
                .where((pattern) => pattern.id == _starters[starter.id])
                .firstOrNull,
          ),
    ];

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_someBars)
            _BarRange(
              from: _from,
              to: _to,
              lengthBars: section.lengthBars,
              onChanged: (from, to) => setState(() {
                _from = from;
                _to = to;
              }),
            )
          else if (track.sectionCount > 1)
            TrackScopeChoice(
              wholeSong: _wholeSong,
              onChanged: (value) => setState(() => _wholeSong = value),
            ),
          if (problem != null)
            _Note(problem, key: const Key('rhythmProblem'))
          else if (hasRhythm && rhythms.every((rhythm) => rhythm.muted))
            const _Note('The rhythm is muted in the Mixer.')
          else if (played.length > 1)
            _Note(
              _wholeSong
                  ? 'It changes along the song. A choice here replaces it '
                        'everywhere.'
                  : 'It changes along ${_someBars ? 'these bars' : 'the section'}. '
                        'A choice here replaces all of it.',
            ),
          row('once', null),
          if (own.isNotEmpty) const _GroupTitle('In this project'),
          for (final pattern in own)
            row(pattern.id, pattern, ownId: pattern.id),
          if (starters.isNotEmpty) const _GroupTitle('Starters'),
          for (final (:starter, own: copy) in starters)
            row(starter.id, copy ?? starter, ownId: copy?.id),
          ListTile(
            key: const Key('rhythmNew'),
            enabled: problem == null,
            leading: const SizedBox(
              width: 24,
              child: Icon(Icons.add, size: 22),
            ),
            title: const Text('New rhythm…'),
            onTap: _create,
          ),
          Divider(
            height: 17,
            indent: 16,
            endIndent: 16,
            color: palette.glassBorder,
          ),
          SwitchListTile(
            key: const Key('rhythmAlsoHit'),
            title: const Text('Also play the chord once per bar'),
            subtitle: !hasRhythm
                ? _subtitle(palette, 'It already does: there is no rhythm')
                : _someBars
                ? _subtitle(palette, 'In the whole section')
                : null,
            value: keepsHit,
            onChanged: !hasRhythm
                ? null
                : (on) => _writer.setRhythmReplacesHit(
                    sectionId: section.id,
                    harmonyLaneId: lane.id,
                    replacesHit: !on,
                    wholeSong: _wholeSong,
                  ),
          ),
        ],
      ),
    );
  }

  Widget _subtitle(StudioPalette palette, String text) =>
      Text(text, style: TextStyle(color: palette.textMuted, fontSize: 12));
}

/// One rhythm to choose: its name over its strokes, `▷` and `✎`.
class _RhythmRow extends StatelessWidget {
  const _RhythmRow({
    required this.id,
    required this.name,
    required this.pattern,
    required this.beatTicks,
    required this.measureTicks,
    required this.onGuitar,
    required this.selected,
    required this.playing,
    required this.onChoose,
    required this.onListen,
    required this.onEdit,
  });

  final String id;
  final String name;
  final GuitarStrumPattern? pattern;
  final int beatTicks;
  final int measureTicks;
  final bool onGuitar;
  final bool selected;
  final bool playing;

  /// Null while a reason above the rows says why nothing can be chosen.
  final VoidCallback? onChoose;
  final VoidCallback onListen;

  /// Null for a rhythm the project does not have.
  final VoidCallback? onEdit;

  @override
  Widget build(BuildContext context) {
    final palette = StudioPalette.of(context);
    final pattern = this.pattern;
    final bars = pattern == null || measureTicks < 1
        ? 1
        : (pattern.lengthTicks / measureTicks).ceil();
    final strokes = [
      if (pattern != null)
        for (final event in pattern.events)
          if (event.tick >= 0 && event.tick < pattern.lengthTicks) event,
    ];
    final color = selected ? palette.sky : palette.textPrimary;
    return Row(
      children: [
        Expanded(
          child: Semantics(
            checked: selected,
            inMutuallyExclusiveGroup: true,
            enabled: onChoose != null,
            label: [
              name,
              if (bars > 1) '$bars bars',
              if (pattern != null) strokesInWords(strokes, onGuitar: onGuitar),
            ].join(', '),
            excludeSemantics: true,
            onTap: onChoose,
            child: InkWell(
              key: Key('rhythmChoice_$id'),
              onTap: onChoose,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 6, 4, 6),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 44),
                  child: Opacity(
                    opacity: onChoose == null ? .5 : 1,
                    child: Row(
                      children: [
                        Icon(
                          selected
                              ? Icons.radio_button_checked
                              : Icons.radio_button_unchecked,
                          size: 20,
                          color: selected ? palette.sky : palette.textMuted,
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisAlignment: MainAxisAlignment.center,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text.rich(
                                TextSpan(
                                  text: name,
                                  children: [
                                    if (bars > 1)
                                      TextSpan(
                                        text: ' · $bars bars',
                                        style: TextStyle(
                                          color: palette.textMuted,
                                          fontSize: 13,
                                        ),
                                      ),
                                  ],
                                ),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(color: color, fontSize: 16),
                              ),
                              if (strokes.isNotEmpty)
                                StrokeStrip(
                                  strokes: strokes,
                                  lengthTicks: pattern!.lengthTicks,
                                  beatTicks: beatTicks,
                                  onGuitar: onGuitar,
                                  height: 20,
                                  size: 13,
                                  color: palette.textSecondary,
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        IconButton(
          key: Key('rhythmListen_$id'),
          tooltip: playing ? 'Stop $name' : 'Listen to $name',
          constraints: const BoxConstraints.tightFor(width: 44, height: 44),
          padding: EdgeInsets.zero,
          icon: Icon(
            playing ? Icons.stop_rounded : Icons.play_arrow_rounded,
            color: playing ? palette.sky : palette.textSecondary,
          ),
          onPressed: onListen,
        ),
        // Its place stays empty where there is nothing to edit, so the play
        // buttons line up.
        SizedBox(
          width: 48,
          height: 44,
          child: onEdit == null
              ? null
              : IconButton(
                  key: Key('rhythmEdit_$id'),
                  tooltip: 'Edit $name',
                  constraints: const BoxConstraints.tightFor(
                    width: 44,
                    height: 44,
                  ),
                  padding: EdgeInsets.zero,
                  icon: Icon(
                    Icons.edit_outlined,
                    size: 20,
                    color: palette.textSecondary,
                  ),
                  onPressed: onEdit,
                ),
        ),
      ],
    );
  }
}

/// *Bars 3 to 4*, counted in the section from 1.
class _BarRange extends StatelessWidget {
  const _BarRange({
    required this.from,
    required this.to,
    required this.lengthBars,
    required this.onChanged,
  });

  /// First bar and the one after the last, counted from 0.
  final int from;
  final int to;
  final int lengthBars;
  final void Function(int from, int to) onChanged;

  @override
  Widget build(BuildContext context) {
    final palette = StudioPalette.of(context);
    Widget picker({
      required String id,
      required String label,
      required int value,
      required int first,
      required ValueChanged<int> onPicked,
    }) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label, style: TextStyle(color: palette.textSecondary)),
        const SizedBox(width: 8),
        DropdownButtonHideUnderline(
          child: DropdownButton<int>(
            key: Key(id),
            value: value,
            dropdownColor: palette.surface,
            style: TextStyle(
              color: palette.textPrimary,
              fontFamily: palette.fontFamily,
              fontSize: 16,
            ),
            items: [
              for (var bar = first; bar <= lengthBars; bar++)
                DropdownMenuItem(value: bar, child: Text('$bar')),
            ],
            onChanged: (picked) {
              if (picked != null) onPicked(picked);
            },
          ),
        ),
      ],
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
      child: Wrap(
        spacing: 20,
        children: [
          picker(
            id: 'rhythmFromBar',
            label: 'From bar',
            value: from + 1,
            first: 1,
            onPicked: (bar) => onChanged(bar - 1, to < bar ? bar : to),
          ),
          picker(
            id: 'rhythmToBar',
            label: 'to bar',
            value: to,
            first: from + 1,
            onPicked: (bar) => onChanged(from, bar),
          ),
        ],
      ),
    );
  }
}

class _GroupTitle extends StatelessWidget {
  const _GroupTitle(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 12, 16, 2),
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

class _Note extends StatelessWidget {
  const _Note(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
    child: Text(
      text,
      style: TextStyle(color: StudioPalette.of(context).orange, fontSize: 12),
    ),
  );
}
