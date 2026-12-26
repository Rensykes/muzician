/// Editor of a rhythm of the project: its name, its length and its strokes on a
/// grid of sixteenths.
///
/// Opening it never writes: older projects hold lengths it does not offer, such
/// as the 3 bars a cut section used to leave, and those stay as they are until
/// another one is chosen.
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/songwriter.dart';
import '../../schema/rules/songwriter_name_rules.dart';
import '../../schema/rules/songwriter_rhythm_rules.dart';
import '../../store/songwriter_rhythm_preview_store.dart';
import '../../store/songwriter_store.dart';
import '../../theme/studio_theme.dart';
import '../_mockup_shell.dart';
import 'songwriter_strokes.dart';
import 'songwriter_track.dart';

/// The chord track a rhythm is edited for, and whether the choice that opened
/// the editor is about the whole song.
typedef RhythmEditorTrack = ({String sectionId, String laneId, bool wholeSong});

/// Opens the rhythm [patternId]. [track] is what plays it when listened to, and
/// what a copy of it goes to; without one a guitar plays the key's first chord.
Future<void> showGuitarStrumPatternSheet({
  required BuildContext context,
  required String patternId,
  RhythmEditorTrack? track,
}) async {
  final container = ProviderScope.containerOf(context, listen: false);
  await showWidgetSheet(
    context: context,
    title: 'Edit rhythm',
    child: _RhythmEditor(patternId: patternId, track: track),
  );
  if (container.exists(rhythmPreviewProvider)) {
    container.read(rhythmPreviewProvider.notifier).stop();
  }
}

class _RhythmEditor extends ConsumerStatefulWidget {
  const _RhythmEditor({required this.patternId, required this.track});
  final String patternId;
  final RhythmEditorTrack? track;

  @override
  ConsumerState<_RhythmEditor> createState() => _RhythmEditorState();
}

class _RhythmEditorState extends ConsumerState<_RhythmEditor> {
  static const _previewId = 'rhythmEditor';

  /// The rhythm on screen: a copy takes the place of the one it was made from.
  late String _patternId = widget.patternId;

  /// The length it had when it opened, offered with the usual ones.
  late final int? _openedLength = _pattern?.lengthTicks;
  late final _name = TextEditingController(text: _shownName);
  late final _nameFocus = FocusNode()..addListener(_onNameFocus);

  GuitarStrumPattern? get _pattern => ref
      .read(songwriterProvider)
      .guitarStrumPatterns
      .where((candidate) => candidate.id == _patternId)
      .firstOrNull;

  String get _shownName => rhythmPatternName(
    ref.read(songwriterProvider).guitarStrumPatterns,
    _patternId,
  );

  SongwriterNotifier get _writer => ref.read(songwriterProvider.notifier);

  @override
  void dispose() {
    _nameFocus.dispose();
    _name.dispose();
    super.dispose();
  }

  void _onNameFocus() {
    if (!_nameFocus.hasFocus) _rename();
  }

  /// Writes the name in the field when it is another one.
  void _rename() {
    final pattern = _pattern;
    if (pattern == null) return;
    final name = _name.text.trim();
    if (name.isEmpty) {
      _name.text = _shownName;
    } else if (name != _shownName) {
      _writer.updateGuitarStrumPattern(pattern.copyWith(name: name));
    }
  }

  void _setLength(GuitarStrumPattern pattern, int lengthTicks) =>
      _writer.updateGuitarStrumPattern(
        pattern.copyWith(
          lengthTicks: lengthTicks,
          events: [
            for (final event in pattern.events)
              if (event.tick < lengthTicks) event,
          ],
        ),
      );

  /// Down, up, off on a guitar; on, off on a piano, where a stroke keeps the
  /// direction it was given on a guitar until it is turned off.
  void _tapStep(
    GuitarStrumPattern pattern,
    int tick, {
    required bool onGuitar,
  }) {
    final current = pattern.events
        .where((event) => event.tick == tick)
        .firstOrNull
        ?.direction;
    final next = switch (current) {
      null => GuitarStrumDirection.down,
      GuitarStrumDirection.down when onGuitar => GuitarStrumDirection.up,
      _ => null,
    };
    _writer.updateGuitarStrumPattern(
      pattern.copyWith(
        events: [
          for (final event in pattern.events)
            if (event.tick != tick) event,
          if (next != null) GuitarStrumEvent(tick: tick, direction: next),
        ]..sort((a, b) => a.tick.compareTo(b.tick)),
      ),
    );
  }

  void _editCopy(RhythmEditorTrack track) {
    // Before the name is read for the copy.
    _nameFocus.unfocus();
    _rename();
    final copy = _writer.copyRhythmPattern(
      sectionId: track.sectionId,
      harmonyLaneId: track.laneId,
      patternId: _patternId,
      wholeSong: track.wholeSong,
    );
    if (copy == null) return;
    setState(() {
      _patternId = copy;
      _name.text = _shownName;
    });
  }

  @override
  Widget build(BuildContext context) {
    final palette = StudioPalette.of(context);
    final project = ref.watch(songwriterProvider);
    final defaultInstrument = watchDefaultHarmonyInstrument(ref);
    final playing = ref.watch(rhythmPreviewProvider) == _previewId;
    final pattern = project.guitarStrumPatterns
        .where((candidate) => candidate.id == _patternId)
        .firstOrNull;
    if (pattern == null) {
      return const Padding(
        padding: EdgeInsets.all(16),
        child: Text('Rhythm not found.'),
      );
    }
    final track = widget.track;
    final places = track == null
        ? const <({SongSection section, SongLane lane})>[]
        : [
            for (final place in chordTrackPlaces(
              project,
              sectionId: track.sectionId,
              harmonyLaneId: track.laneId,
            ))
              if (track.wholeSong || place.section.id == track.sectionId) place,
          ];
    final here = places
        .where((place) => place.section.id == track?.sectionId)
        .firstOrNull;
    final onGuitar =
        here == null ||
        SongTrack(
          project: project,
          section: here.section,
          lane: here.lane,
          defaultInstrument: defaultInstrument,
        ).isGuitarChords;
    final used = rhythmPlaces(project, _patternId);
    final usedHere = [
      for (final place in places)
        if (place.section.lanes.any(
          (lane) =>
              lane.kind == SongLaneKind.guitarStrum &&
              lane.anchorLaneId == place.lane.id &&
              lane.blocks.any((block) => block.patternId == _patternId),
        ))
          place,
    ].length;
    final measureTicks = project.config.measureTicks;
    final ticksPerBeat = project.config.ticksPerBeat;
    final lengths = {
      for (final bars in const [1, 2, 4]) bars * measureTicks,
      ?_openedLength,
      pattern.lengthTicks,
    }.toList()..sort();

    void listen() {
      final player = ref.read(rhythmPreviewProvider.notifier);
      if (playing) return player.stop();
      player.play(
        id: _previewId,
        sectionId: track?.sectionId ?? '',
        harmonyLaneId: track?.laneId,
        pattern: pattern,
        replacesHit:
            here == null || !rhythmKeepsHit(here.section, here.lane.id),
        bars: (pattern.lengthTicks / measureTicks).ceil().clamp(1, 16),
      );
    }

    return PopScope(
      onPopInvokedWithResult: (popped, _) {
        if (popped) _rename();
      },
      child: Padding(
        // The label of the name stands half above its field.
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              key: const Key('rhythmName'),
              controller: _name,
              focusNode: _nameFocus,
              textInputAction: TextInputAction.done,
              textCapitalization: TextCapitalization.sentences,
              onTapOutside: (_) => _nameFocus.unfocus(),
              style: TextStyle(color: palette.textPrimary, fontSize: 16),
              decoration: const InputDecoration(labelText: 'Name'),
            ),
            if (used > 1) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 12,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    'Used in $used places: a change is heard in all of them.',
                    key: const Key('rhythmPlaces'),
                    style: TextStyle(
                      color: palette.textSecondary,
                      fontSize: 13,
                    ),
                  ),
                  if (track != null && usedHere > 0 && usedHere < used)
                    TextButton.icon(
                      key: const Key('rhythmEditCopy'),
                      style: TextButton.styleFrom(
                        minimumSize: const Size(44, 44),
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                      ),
                      onPressed: () => _editCopy(track),
                      icon: const Icon(Icons.copy_all_outlined, size: 18),
                      label: const Text('Edit a copy'),
                    ),
                ],
              ),
            ],
            const SizedBox(height: 8),
            Wrap(
              spacing: 12,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                OutlinedButton.icon(
                  key: const Key('rhythmEditorListen'),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(44, 44),
                  ),
                  onPressed: listen,
                  icon: Icon(
                    playing ? Icons.stop_rounded : Icons.play_arrow_rounded,
                    size: 20,
                  ),
                  label: Text(playing ? 'Stop' : 'Listen'),
                ),
                DropdownButtonHideUnderline(
                  child: DropdownButton<int>(
                    key: const Key('guitarStrumPatternLength'),
                    value: pattern.lengthTicks,
                    dropdownColor: palette.surface,
                    style: TextStyle(
                      color: palette.textPrimary,
                      fontFamily: palette.fontFamily,
                      fontSize: 15,
                    ),
                    items: [
                      for (final length in lengths)
                        DropdownMenuItem(
                          value: length,
                          child: Text(_lengthName(length, project.config)),
                        ),
                    ],
                    onChanged: (length) {
                      if (length == null || length == pattern.lengthTicks) {
                        return;
                      }
                      _setLength(pattern, length);
                    },
                  ),
                ),
                TextButton(
                  key: const Key('rhythmClear'),
                  style: TextButton.styleFrom(minimumSize: const Size(44, 44)),
                  onPressed: pattern.events.isEmpty
                      ? null
                      : () => _writer.updateGuitarStrumPattern(
                          pattern.copyWith(events: const []),
                        ),
                  child: const Text('Clear'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              onGuitar
                  ? 'Tap a step for down, up and off.'
                  : 'Tap a step to play the chord there, or not.',
              style: TextStyle(color: palette.textSecondary, fontSize: 13),
            ),
            const SizedBox(height: 12),
            LayoutBuilder(
              builder: (context, constraints) => Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  for (
                    var beatStart = 0;
                    beatStart < pattern.lengthTicks;
                    beatStart += ticksPerBeat
                  )
                    SizedBox(
                      width: (ticksPerBeat * 48.0).clamp(
                        0.0,
                        constraints.maxWidth,
                      ),
                      child: Column(
                        key: Key(
                          'guitarStrumBeat_${beatStart ~/ ticksPerBeat}',
                        ),
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Bar ${beatStart ~/ measureTicks + 1} · Beat ${(beatStart % measureTicks) ~/ ticksPerBeat + 1}',
                            style: TextStyle(
                              color: palette.textMuted,
                              fontSize: 12,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Wrap(
                            runSpacing: 4,
                            children: [
                              for (
                                var tick = beatStart;
                                tick < beatStart + ticksPerBeat &&
                                    tick <
                                        (beatStart ~/ measureTicks + 1) *
                                            measureTicks &&
                                    tick < pattern.lengthTicks;
                                tick++
                              )
                                Padding(
                                  padding: const EdgeInsets.only(right: 4),
                                  child: _StrumStep(
                                    tick: tick,
                                    onGuitar: onGuitar,
                                    event: pattern.events
                                        .where((event) => event.tick == tick)
                                        .firstOrNull,
                                    onTap: () => _tapStep(
                                      pattern,
                                      tick,
                                      onGuitar: onGuitar,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// `3 bars`, or `21 steps` for a rhythm that does not end with a bar, as one
/// written in another meter.
String _lengthName(int ticks, SongwriterConfig config) {
  if (ticks % config.measureTicks != 0) return '$ticks steps';
  final bars = ticks ~/ config.measureTicks;
  return bars == 1 ? '1 bar' : '$bars bars';
}

class _StrumStep extends StatefulWidget {
  const _StrumStep({
    required this.tick,
    required this.onGuitar,
    required this.event,
    required this.onTap,
  });
  final int tick;
  final bool onGuitar;
  final GuitarStrumEvent? event;
  final VoidCallback onTap;

  @override
  State<_StrumStep> createState() => _StrumStepState();
}

class _StrumStepState extends State<_StrumStep> {
  bool _showFocusHighlight = false;

  @override
  Widget build(BuildContext context) {
    final direction = widget.event?.direction;
    final onGuitar = widget.onGuitar;
    final color = switch (direction) {
      GuitarStrumDirection.up when onGuitar => StudioPalette.of(
        context,
      ).emerald,
      null => StudioPalette.of(context).textMuted,
      _ => StudioPalette.of(context).sky,
    };
    final symbol = switch (direction) {
      null => '–',
      GuitarStrumDirection.down => '↓',
      GuitarStrumDirection.up => '↑',
    };
    return FocusableActionDetector(
      key: Key('guitarStrumStep_${widget.tick}'),
      onShowFocusHighlight: (show) =>
          setState(() => _showFocusHighlight = show),
      shortcuts: const {
        SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
        SingleActivator(LogicalKeyboardKey.space): ActivateIntent(),
      },
      actions: {
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) {
            widget.onTap();
            return null;
          },
        ),
      },
      child: Semantics(
        button: true,
        focused: _showFocusHighlight,
        label:
            'Step ${widget.tick + 1}, ${direction == null
                ? 'off'
                : onGuitar
                ? direction.name
                : 'on'}',
        child: GestureDetector(
          onTap: widget.onTap,
          child: Container(
            key: Key('guitarStrumStepFace_${widget.tick}'),
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: color.withValues(alpha: direction == null ? .05 : .18),
              border: Border.all(
                color: _showFocusHighlight
                    ? StudioPalette.of(context).textPrimary
                    : color.withValues(alpha: .75),
                width: _showFocusHighlight ? 2 : 1,
              ),
              borderRadius: BorderRadius.circular(7),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (direction != null && !onGuitar)
                  Icon(
                    strokeIcon(direction, onGuitar: false),
                    size: 12,
                    color: color,
                  )
                else
                  Text(
                    symbol,
                    style: TextStyle(
                      color: color,
                      fontWeight: FontWeight.w800,
                      fontSize: 16,
                      height: 1,
                    ),
                  ),
                Text(
                  '${widget.tick + 1}',
                  style: TextStyle(
                    color: StudioPalette.of(context).textMuted,
                    fontSize: 9,
                    height: 1,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
