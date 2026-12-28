/// Play-along: while Writer plays, the chord sounding now and the next one,
/// drawn on the Harmony lane's instrument, with practice options. A panel
/// under the Writer header and a full-screen view on demand share one body.
library;

import 'dart:async' show Completer, unawaited;
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/arrangement_content.dart';
import '../../models/guitar_sound.dart' show GuitarTone;
import '../../models/harmony_lane_instrument.dart';
import '../../models/songwriter.dart';
import '../../schema/rules/songwriter_play_along_notes_rules.dart';
import '../../schema/rules/songwriter_play_along_rules.dart';
import '../../schema/rules/songwriter_rhythm_rules.dart' show ringingStroke;
import '../../schema/rules/songwriter_track_rules.dart' show laneTrackId;
import '../../schema/rules/songwriter_rules.dart'
    show
        ExpandedSection,
        effectiveHarmonyInstrument,
        expandSections,
        flattenedBarCount,
        sectionAtGlobalBar;
import '../../store/fretboard_store.dart';
import '../../store/save_system_store.dart';
import '../../store/settings_store.dart';
import '../../store/songwriter_playback_store.dart';
import '../../store/songwriter_practice_store.dart';
import '../../store/songwriter_store.dart';
import '../../theme/studio_theme.dart';
import '../../schema/rules/songwriter_bar_split_rules.dart' show beatCountLabel;
import '../../schema/rules/fretboard_rules.dart' show tunings;
import '../../schema/rules/piano_rules.dart' show pianoRanges;
import '../../store/piano_store.dart';
import '../../ui/core/coach_overlay.dart';
import '../../utils/note_utils.dart' as note_utils;
import '../piano/piano_keyboard.dart';
import 'drum_machine_editor.dart' show drumLaneLabels;
import 'songwriter_coach_steps.dart';
import 'songwriter_chord_preview.dart';
import 'songwriter_flow_preview.dart' show paintFlowBarLines;
import 'songwriter_split_bar.dart';
import 'songwriter_strokes.dart';
import 'songwriter_track.dart' show trackIcon;

/// Practice tempos offered, in percent of the project tempo.
const _tempoChoices = [50, 60, 70, 75, 80, 90, 100];

/// The lane kind actually followed (see `playAlongFollowed`).
final playAlongEffectiveKindProvider = Provider<SongLaneKind?>(
  (ref) =>
      ref.watch(playAlongFollowedProvider.select((followed) => followed?.kind)),
);

/// The view actually shown for the followed lane: the stored session view
/// when it applies to the lane's kind, otherwise that kind's default.
final playAlongEffectiveViewProvider = Provider<PlayAlongView>((ref) {
  final kind =
      ref.watch(playAlongEffectiveKindProvider) ?? SongLaneKind.harmony;
  final stored = ref.watch(
    songwriterPracticeProvider.select((p) => p.followedView),
  );
  return playAlongViewsForKind(kind).contains(stored)
      ? stored
      : defaultPlayAlongView(kind);
});

/// The followed chord track's chords in playback order, rebuilt when the
/// arrangement changes. Empty for Melody and Drum lanes, whose scenes draw notes
/// and hits instead.
final playAlongTimelineProvider = Provider<List<PlayAlongChord>>((ref) {
  final sections = ref.watch(songwriterProvider.select((p) => p.sections));
  final measureTicks = ref.watch(
    songwriterProvider.select((p) => p.config.measureTicks),
  );
  final followed = ref.watch(playAlongFollowedProvider);
  if (followed?.kind != SongLaneKind.harmony) return const [];
  return playAlongTimeline(
    sections,
    measureTicks: measureTicks,
    harmonyLaneIndex: followed!.index,
    trackId: followed.trackId,
  );
});

/// The tick play-along follows: the playhead while playing, else the parked
/// start, so the panel shows what Play will start on.
final playAlongTickProvider = Provider<int>((ref) {
  final tick = ref.watch(
    songwriterPlaybackProvider.select((p) => p.currentTick),
  );
  return tick ?? ref.watch(songwriterStartTickProvider);
});

/// Current chord, next chord and whole beats until the change. Changes once
/// per chord or beat, not per tick, so the diagrams rebuild only then.
final playAlongPositionProvider =
    Provider<
      ({PlayAlongChord? current, PlayAlongChord? next, int? beatsToNext})
    >((ref) {
      final timeline = ref.watch(playAlongTimelineProvider);
      final tick = ref.watch(playAlongTickProvider);
      final beatTicks = ref.watch(
        songwriterProvider.select((p) => p.config.ticksPerBeat),
      );
      final position = playAlongAt(timeline, tick);
      final ticks = position.ticksToNext;
      return (
        current: position.current,
        next: position.next,
        beatsToNext: ticks == null || beatTicks <= 0
            ? null
            : (ticks + beatTicks - 1) ~/ beatTicks,
      );
    });

/// Whether the strokes of the followed chord track are shown: it has a rhythm
/// somewhere in the song, and keeps their place in the bars without one.
final playAlongShowsStrokesProvider = Provider<bool>((ref) {
  final followed = ref.watch(playAlongFollowedProvider);
  if (followed?.kind != SongLaneKind.harmony) return false;
  return playAlongHasRhythm(
    ref.watch(songwriterProvider),
    projectDefault: ref
        .read(songwriterProvider.notifier)
        .projectDefaultHarmonyInstrumentForSelectedProject,
    laneIndex: followed!.index,
    trackId: followed.trackId,
  );
});

/// The bar the play-along tick is in and the strokes of the followed chord
/// track there. Changes once per bar.
final playAlongStrokesProvider =
    Provider<({int barStart, PlayAlongStrokes? bar})>((ref) {
      final project = ref.watch(songwriterProvider);
      final followed = ref.watch(playAlongFollowedProvider);
      final measureTicks = project.config.measureTicks;
      final barStart = ref.watch(
        playAlongTickProvider.select(
          (tick) => measureTicks <= 0 ? 0 : tick ~/ measureTicks * measureTicks,
        ),
      );
      return (
        barStart: barStart,
        bar: followed?.kind != SongLaneKind.harmony
            ? null
            : playAlongStrokesAt(
                project,
                barStart,
                projectDefault: ref
                    .read(songwriterProvider.notifier)
                    .projectDefaultHarmonyInstrumentForSelectedProject,
                laneIndex: followed!.index,
                trackId: followed.trackId,
              ),
      );
    });

/// The beat the play-along tick is on, as the tick that beat starts on.
/// Changes once per beat, so the beat strip repaints only then.
final playAlongBeatTickProvider = Provider<int>((ref) {
  final beatTicks = ref.watch(
    songwriterProvider.select((p) => p.config.ticksPerBeat),
  );
  return ref.watch(
    playAlongTickProvider.select(
      (tick) => beatTicks <= 0 ? tick : tick ~/ beatTicks * beatTicks,
    ),
  );
});

/// Every note the followed Melody lane sounds, in global expanded ticks;
/// rebuilt only when the project or the followed lane changes, never per
/// tick. Empty unless a Melody lane is followed.
final playAlongMelodyTimelineProvider = Provider<List<PlayAlongNote>>((ref) {
  final project = ref.watch(songwriterProvider);
  final followed = ref.watch(playAlongFollowedProvider);
  if (followed?.kind != SongLaneKind.melody) return const [];
  return playAlongMelodyNotes(
    project,
    laneIndex: followed!.index,
    trackId: followed.trackId,
  );
});

/// The Melody notes sounding at the play-along tick and a signature of
/// that set; the signature changes only when the set does, so scenes that
/// select on it rebuild on note changes, not on every tick.
final playAlongSoundingNotesProvider =
    Provider<({List<PlayAlongNote> notes, String signature})>((ref) {
      final timeline = ref.watch(playAlongMelodyTimelineProvider);
      final tick = ref.watch(playAlongTickProvider);
      final notes = [
        for (final note in timeline)
          if (note.startTick <= tick && tick < note.endTick) note,
      ];
      return (
        notes: notes,
        signature: [
          for (final note in notes)
            '${note.noteId}@${note.startTick}:${note.midiNote}',
        ].join(','),
      );
    });

/// The fitting of every melody pattern on the current fretboard. Depends
/// only on the project and the fretboard state — never on the tick — so
/// the (comparatively expensive) fit runs on arrangement or tuning
/// changes, not per tick; the sounding provider below only looks notes up.
final playAlongFittedPatternsProvider =
    Provider<Map<String, Map<String, FittedFretboardNote>>>((ref) {
      final project = ref.watch(songwriterProvider);
      final fretboard = ref.watch(fretboardProvider);
      return {
        for (final pattern in project.melodyPatterns)
          pattern.id: {
            for (final note in fitFretboardPositions(
              pattern: pattern,
              savedPositions:
                  project
                      .melodyPerformancesByPatternId[pattern.id]
                      ?.fretboardPositionsByNoteId ??
                  const {},
              state: fretboard,
            ))
              note.noteId: note,
          },
      };
    });

/// The fitting of the sounding Melody notes and the transposition wording
/// for that sounding set alone: folded notes are counted per shift (e.g.
/// `2 notes -1 octave, 1 note +1 octave`), never over the whole pattern.
final playAlongFittedNotesProvider =
    Provider<
      ({List<FittedFretboardNote> fitted, String signature, String? transposed})
    >((ref) {
      final sounding = ref.watch(playAlongSoundingNotesProvider);
      final fittedByPattern = ref.watch(playAlongFittedPatternsProvider);
      final fitted = <FittedFretboardNote>[];
      for (final note in sounding.notes) {
        final match = fittedByPattern[note.patternId]?[note.noteId];
        if (match != null) fitted.add(match);
      }
      final counts = <int, int>{};
      for (final note in fitted) {
        if (note.octaveShift != 0) {
          counts[note.octaveShift] = (counts[note.octaveShift] ?? 0) + 1;
        }
      }
      final shifts = counts.keys.toList()..sort();
      final transposed = shifts.isEmpty
          ? null
          : [
              for (final shift in shifts)
                () {
                  final count = counts[shift]!;
                  final octaves = (shift / 12).round();
                  final noun = count == 1 ? 'note' : 'notes';
                  final unit = octaves.abs() == 1 ? 'octave' : 'octaves';
                  final signed = octaves > 0 ? '+$octaves' : '$octaves';
                  return '$count $noun $signed $unit';
                }(),
            ].join(', ');
      return (
        fitted: fitted,
        // Positions included: moving only a saved fingering (same pitch)
        // must still redraw the scene.
        signature:
            '${sounding.signature}|'
            '${[for (final note in fitted) '${note.noteId}:${note.position.stringIndex}/${note.position.fret}'].join(',')}',
        transposed: transposed,
      );
    });

/// The entry of the followed track. Until one is chosen the song's chords are
/// followed section by section, and the entry is the chord track of the section
/// the tick is in.
final playAlongFollowedOptionProvider = Provider<PlayAlongFollowOption?>((ref) {
  final options = ref.watch(playAlongFollowOptionsProvider);
  final followed = ref.watch(playAlongFollowedProvider);
  if (followed == null) return null;
  var trackId = followed.trackId;
  if (trackId == null) {
    final sections = ref.watch(songwriterProvider.select((p) => p.sections));
    final sectionId = ref.watch(playAlongSectionPassProvider)?.sectionId;
    final section = sections.where((s) => s.id == sectionId).firstOrNull;
    final lane = section == null
        ? null
        : playAlongLane(section, followed.kind, followed.index);
    trackId = lane == null ? null : laneTrackId(section!, lane);
  }
  final ofKind = options.where((option) => option.kind == followed.kind);
  return ofKind.where((option) => option.trackId == trackId).firstOrNull ??
      ofKind.elementAtOrNull(followed.index) ??
      ofKind.firstOrNull;
});

/// The section pass the play-along tick is in, derived from the expanded
/// tick alone (independent of any chord or lane), for the title and the
/// Piano scene's local range.
final playAlongSectionPassProvider = Provider<ExpandedSection?>((ref) {
  final sections = ref.watch(songwriterProvider.select((p) => p.sections));
  final measureTicks = ref.watch(
    songwriterProvider.select((p) => p.config.measureTicks),
  );
  final tick = ref.watch(playAlongTickProvider);
  if (measureTicks <= 0) return null;
  return sectionAtGlobalBar(
    expandSections(sections),
    tick ~/ measureTicks,
  )?.section;
});

/// The Piano scene's local range: the followed lane's lowest and highest
/// notes in the current section pass, padded by two semitones and widened
/// to the nearest white keys, so the keyboard never starts or ends on a
/// black key. Stable for the whole pass because it derives from the pass,
/// not from the tick, and never written to the global Piano range.
final playAlongPianoRangeProvider = Provider<({int start, int end})?>((ref) {
  final pass = ref.watch(playAlongSectionPassProvider);
  final timeline = ref.watch(playAlongMelodyTimelineProvider);
  if (pass == null) return null;
  int? low;
  int? high;
  for (final note in timeline) {
    if (note.sectionId != pass.sectionId ||
        note.repeatIndex != pass.repeatIndex) {
      continue;
    }
    low = low == null ? note.midiNote : math.min(low, note.midiNote);
    high = high == null ? note.midiNote : math.max(high, note.midiNote);
  }
  if (low == null || high == null) return null;
  return melodyPianoRange(low, high);
});

/// Pad a Writer phrase without leaving partial black keys at the edges.
({int start, int end}) melodyPianoRange(int low, int high) {
  bool isBlack(int midi) => const {1, 3, 6, 8, 10}.contains(midi % 12);
  var start = (low - 2).clamp(0, 127);
  while (start > 0 && isBlack(start)) {
    start--;
  }
  var end = (high + 2).clamp(0, 127);
  while (end < 127 && isBlack(end)) {
    end++;
  }
  return (start: start, end: end);
}

/// The Piano roll window: from one bar before the current bar to three
/// bars after it (four bars in all), quantized to whole bars so the notes
/// layer repaints per bar while the playhead (a separate painter) follows
/// the tick. The look-ahead is what a player needs to prepare the next
/// notes.
final playAlongRollWindowProvider = Provider<({int start, int end})>((ref) {
  final measureTicks = ref.watch(
    songwriterProvider.select((p) => p.config.measureTicks),
  );
  final tick = ref.watch(playAlongTickProvider);
  final measure = measureTicks <= 0 ? 16 : measureTicks;
  final bar = tick < 0 ? 0 : tick ~/ measure;
  final start = math.max(0, bar - 1) * measure;
  return (start: start, end: start + 4 * measure);
});

/// The Drum pattern of the block holding the play-along tick in the
/// followed Drum lane and its modulo column; null outside every block.
final playAlongDrumSequencerStateProvider =
    Provider<({DrumPattern? pattern, int? column})>((ref) {
      final project = ref.watch(songwriterProvider);
      final followed = ref.watch(playAlongFollowedProvider);
      final tick = ref.watch(playAlongTickProvider);
      if (followed?.kind != SongLaneKind.drum) {
        return (pattern: null, column: null);
      }
      final at = playAlongDrumSequencerAt(
        project,
        tick,
        laneIndex: followed!.index,
        trackId: followed.trackId,
      );
      return (pattern: at?.pattern, column: at?.column);
    });

/// The play-along panel under the Writer header: a flat band with the chord
/// being played, the next one, the beats of the bar and the practice options.
class SongwriterPlayAlongPanel extends ConsumerWidget {
  const SongwriterPlayAlongPanel({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = StudioPalette.of(context);
    final screen = MediaQuery.sizeOf(context);
    // Wide screens put the practice options in the title row; the diagrams
    // take what is left of a share of the screen height, so a phone held
    // sideways keeps room for the Writer.
    final wide = screen.width >= 700;
    final text = MediaQuery.textScalerOf(context);
    final chooseLane = ref.watch(playAlongFollowOptionsProvider).length > 1;
    // The strokes of the bar go under the chords, inside the same share.
    final strokes = ref.watch(playAlongShowsStrokesProvider)
        ? _BarStrokes.room(large: false) + (wide && chooseLane ? 52 : 0)
        : 0.0;
    final fixed = strokes + (wide ? 40 + text.scale(80) : 80 + text.scale(96));
    final current = (screen.height * (wide ? 0.45 : 0.38) - fixed).clamp(
      56.0,
      wide ? 210.0 : 150.0,
    );
    final inset = wide ? 24.0 : 16.0;
    final effectiveKind = ref.watch(playAlongEffectiveKindProvider);
    final chooseView =
        playAlongViewsForKind(effectiveKind ?? SongLaneKind.harmony).length > 1;
    // The lane and view selectors sit in the title row only when the row
    // has room for them beside the practice controls; otherwise they get
    // their own row under the title, at every width.
    final selectorsInTitle = screen.width >= 1100 && !palette.isStudio;
    final selectorsRow = Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        if (chooseLane) const PlayAlongLaneSelector(),
        if (chooseView) const PlayAlongViewSelector(),
      ],
    );
    final panel = Container(
      key: const Key('playAlongPanel'),
      padding: EdgeInsets.fromLTRB(inset, 2, inset - 8, 12),
      decoration: BoxDecoration(
        color: palette.surface,
        border: Border(
          top: BorderSide(color: palette.glassBorder),
          bottom: BorderSide(color: palette.glassBorder),
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.queue_music, size: 18, color: palette.sky),
              const SizedBox(width: 8),
              if (wide) ...[
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 280),
                  child: const _PlayAlongTitle(),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 460),
                      child: KeyedSubtree(
                        key: playAlongPanelCoachKeys.controls,
                        child: const PracticeControls(),
                      ),
                    ),
                  ),
                ),
                if (selectorsInTitle && chooseLane) ...[
                  const SizedBox(width: 8),
                  const PlayAlongLaneSelector(),
                ],
                if (selectorsInTitle && chooseView) ...[
                  const SizedBox(width: 8),
                  const PlayAlongViewSelector(),
                ],
              ] else ...[
                Expanded(child: _PlayAlongTitle()),
              ],
              IconButton(
                key: const Key('playAlongFullScreen'),
                tooltip: 'Full screen',
                icon: const Icon(Icons.fullscreen),
                onPressed: () => showPlayAlongFullScreen(context, ref),
              ),
              KeyedSubtree(
                key: playAlongPanelCoachKeys.close,
                child: IconButton(
                  key: const Key('playAlongClose'),
                  tooltip: 'Close play along',
                  icon: const Icon(Icons.close),
                  onPressed: () => ref
                      .read(songwriterPracticeProvider.notifier)
                      .setOpen(false),
                ),
              ),
            ],
          ),
          if (!selectorsInTitle && (chooseLane || chooseView)) ...[
            const SizedBox(height: 8),
            selectorsRow,
          ],
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: _PlayAlongBody(
              sceneHeight: current,
              chordBody: _PlayAlongChords(
                currentHeight: current,
                nextHeight: current * 0.64,
              ),
            ),
          ),
          if (!wide) ...[
            const SizedBox(height: 10),
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: KeyedSubtree(
                key: playAlongPanelCoachKeys.controls,
                child: const PracticeControls(),
              ),
            ),
          ],
        ],
      ),
    );
    if (!palette.isStudio) return panel;
    // The panel stays mounted underneath the performance route. Its
    // keyboard and loop menu may together be taller than a rotated Writer.
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: screen.height * .44),
      child: SingleChildScrollView(primary: false, child: panel),
    );
  }
}

/// Shows the first-open play-along coach tour once, then never again: the
/// seen flag is persisted through settings before the tour starts, so a
/// rebuild (or a dialog opening in the same frame) cannot restart it.
bool _playAlongTutorialScheduled = false;

void _schedulePlayAlongTutorial(
  BuildContext context,
  WidgetRef ref,
  PlayAlongCoachKeys keys, {
  required bool fullScreen,
}) {
  if (ref.read(settingsProvider).playAlongTutorialSeen) return;
  if (_playAlongTutorialScheduled) return;
  _playAlongTutorialScheduled = true;
  WidgetsBinding.instance.addPostFrameCallback((_) {
    _playAlongTutorialScheduled = false;
    if (!context.mounted) return;
    if (ref.read(settingsProvider).playAlongTutorialSeen) return;
    unawaited(
      ref.read(settingsProvider.notifier).setPlayAlongTutorialSeen(true),
    );
    startCoachTour(context, playAlongCoachSteps(keys, fullScreen: fullScreen));
  });
}

/// Compact windows open full screen in their current orientation. Flow
/// also enters the performance surface directly for note and drum parts;
/// wide windows still return to the live panel on exit.
///
/// Completes when the full screen it opened closes, else at once. The full
/// screen needs [context] until then.
Future<void> togglePlayAlongOpen(BuildContext context, WidgetRef ref) async {
  final notifier = ref.read(songwriterPracticeProvider.notifier);
  final opening = !ref.read(songwriterPracticeProvider).open;
  notifier.setOpen(opening);
  if (!opening) return;
  final size = MediaQuery.sizeOf(context);
  final compact = size.width < 600 || size.height < 500;
  final flow = StudioPalette.of(context).isStudio;
  final kind = flow ? ref.read(playAlongEffectiveKindProvider) : null;
  if (compact || kind == SongLaneKind.melody || kind == SongLaneKind.drum) {
    final closed = Completer<void>();
    WidgetsBinding.instance
      ..addPostFrameCallback(
        (_) => closed.complete(
          context.mounted
              ? showPlayAlongFullScreen(context, ref, mobileForced: compact)
              : null,
        ),
      )
      // Nothing under the caller may have asked for the frame.
      ..ensureVisualUpdate();
    await closed.future;
  } else {
    _schedulePlayAlongTutorial(
      context,
      ref,
      playAlongPanelCoachKeys,
      fullScreen: false,
    );
  }
}

/// Opens play-along full screen. Guarded by route currency — once the
/// dialog is up, the caller's route is no longer current — so a
/// build-time double call cannot stack dialogs.
///
/// Desktop (manual full screen): closing returns to the panel and keeps
/// playback running, as before. Mobile-forced ([mobileForced]): the
/// dialog IS play-along, so every exit path (close button, back/pop,
/// error) parks Writer on the current bar and stops playback.
Future<void> showPlayAlongFullScreen(
  BuildContext context,
  WidgetRef ref, {
  bool mobileForced = false,
}) async {
  final route = ModalRoute.of(context);
  if (route != null && !route.isCurrent) return;
  try {
    await showStudioDialog<void>(
      context: context,
      builder: (context) => Dialog.fullscreen(
        key: const Key('playAlongFullScreenView'),
        child: _PlayAlongFullScreen(mobileForced: mobileForced),
      ),
    );
  } finally {
    if (mobileForced && context.mounted) {
      final playback = ref.read(songwriterPlaybackProvider);
      if (playback.currentBar case final bar?) {
        ref
            .read(songwriterStartTickProvider.notifier)
            .setTick(bar * playback.measureTicks);
      }
      ref.read(songwriterPlaybackProvider.notifier).stopPlayback();
      ref.read(songwriterPracticeProvider.notifier).setOpen(false);
    }
  }
}

class _PlayAlongFullScreen extends ConsumerWidget {
  const _PlayAlongFullScreen({this.mobileForced = false});

  /// True when a phone opened play-along straight here: the top button
  /// then closes play-along entirely (cleanup in showPlayAlongFullScreen)
  /// instead of returning to the panel.
  final bool mobileForced;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // First full-screen showing (phones open straight here) starts the
    // first-opening coach tour against this surface's targets.
    _schedulePlayAlongTutorial(
      context,
      ref,
      playAlongFullScreenCoachKeys,
      fullScreen: true,
    );
    final palette = StudioPalette.of(context);
    final kind = ref.watch(playAlongEffectiveKindProvider);
    if (palette.isStudio &&
        (kind == SongLaneKind.melody || kind == SongLaneKind.drum)) {
      return _FlowPractice(mobileForced: mobileForced);
    }
    final measureTicks = ref.watch(
      songwriterProvider.select((p) => p.config.measureTicks),
    );
    final totalBars = ref.watch(
      songwriterProvider.select((p) => flattenedBarCount(p.sections)),
    );
    final bar = ref.watch(
      playAlongTickProvider.select(
        (tick) => measureTicks <= 0 ? 1 : tick ~/ measureTicks + 1,
      ),
    );
    final wide = MediaQuery.sizeOf(context).width >= 600;
    final chooseLane = ref.watch(playAlongFollowOptionsProvider).length > 1;
    final chooseView =
        playAlongViewsForKind(kind ?? SongLaneKind.harmony).length > 1;
    return ColoredBox(
      color: palette.dialogBg,
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 12, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Expanded(child: _PlayAlongTitle(large: true)),
                  if (chooseLane && wide) ...[
                    const PlayAlongLaneSelector(),
                    const SizedBox(width: 8),
                  ],
                  if (chooseView && wide) ...[
                    const PlayAlongViewSelector(),
                    const SizedBox(width: 8),
                  ],
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: palette.surface,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      'Bar ${bar.clamp(1, totalBars < 1 ? 1 : totalBars)} of $totalBars',
                      key: const Key('playAlongBarPosition'),
                      style: TextStyle(
                        color: palette.textSecondary,
                        fontWeight: FontWeight.w600,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  KeyedSubtree(
                    key: playAlongFullScreenCoachKeys.close,
                    child: IconButton(
                      key: const Key('playAlongFullScreenClose'),
                      tooltip: mobileForced
                          ? 'Close play along'
                          : 'Exit full screen',
                      icon: Icon(
                        mobileForced ? Icons.close : Icons.fullscreen_exit,
                      ),
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ),
                ],
              ),
              if ((chooseLane || chooseView) && !wide)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      if (chooseLane) const PlayAlongLaneSelector(),
                      if (chooseView) const PlayAlongViewSelector(),
                    ],
                  ),
                ),
              const SizedBox(height: 12),
              const Expanded(
                child: Padding(
                  padding: EdgeInsets.only(right: 8),
                  child: _FullScreenChords(),
                ),
              ),
              const SizedBox(height: 16),
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: wide
                    ? Row(
                        children: [
                          const SizedBox(width: 180, child: _PlayButton()),
                          const SizedBox(width: 12),
                          const SizedBox(width: 124, child: _PauseButton()),
                          const SizedBox(width: 16),
                          Expanded(
                            child: KeyedSubtree(
                              key: playAlongFullScreenCoachKeys.controls,
                              child: const PracticeControls(),
                            ),
                          ),
                        ],
                      )
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          KeyedSubtree(
                            key: playAlongFullScreenCoachKeys.controls,
                            child: const PracticeControls(),
                          ),
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              const Expanded(child: _PlayButton()),
                              const SizedBox(width: 10),
                              const SizedBox(width: 124, child: _PauseButton()),
                            ],
                          ),
                        ],
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The playing surface scrolls only when it cannot fit at the chosen text
/// size. The exit and transport stay in reach, including during rests.
class _FlowPractice extends StatelessWidget {
  const _FlowPractice({required this.mobileForced});

  final bool mobileForced;

  @override
  Widget build(BuildContext context) {
    final palette = StudioPalette.of(context);
    return Material(
      color: palette.scaffoldBg,
      child: SafeArea(
        child: LayoutBuilder(
          builder: (context, bounds) {
            final wide =
                bounds.maxWidth >= 600 ||
                (bounds.maxWidth >= 540 && bounds.maxHeight < 500);
            final short = wide && bounds.maxHeight < 500;
            final desktop = wide && !short && bounds.maxWidth >= 900;
            final inset = desktop
                ? bounds.maxWidth * .045
                : wide
                ? 24.0
                : 16.0;
            const tracks = PlayAlongLaneSelector._flow();
            final shortLabel =
                MediaQuery.textScalerOf(context).scale(14) > 19 ||
                bounds.maxWidth < 360 ||
                (short && bounds.maxWidth < 720);
            final back = KeyedSubtree(
              key: playAlongFullScreenCoachKeys.close,
              child: Tooltip(
                message: mobileForced ? 'Close play along' : 'Exit full screen',
                child: TextButton.icon(
                  key: const Key('playAlongFullScreenClose'),
                  style: TextButton.styleFrom(padding: EdgeInsets.zero),
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.arrow_back, size: 18),
                  label: Text(shortLabel ? 'Writer' : 'Back to Writer'),
                ),
              ),
            );
            return Padding(
              padding: EdgeInsets.fromLTRB(
                inset,
                short
                    ? 4
                    : desktop
                    ? 24
                    : 8,
                inset,
                short
                    ? 12
                    : desktop
                    ? 32
                    : 16,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        flex: 46,
                        child: Container(
                          constraints: BoxConstraints(
                            minHeight: short
                                ? 46
                                : desktop
                                ? 76
                                : 64,
                          ),
                          decoration: BoxDecoration(
                            border: Border(
                              bottom: BorderSide(color: palette.glassBorder),
                            ),
                          ),
                          child: Row(
                            children: [
                              back,
                              const SizedBox(width: 12),
                              Expanded(
                                child: _PlayAlongTitle(
                                  flowSize: desktop
                                      ? 26
                                      : short
                                      ? 18
                                      : 19,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      if (short) ...[
                        const SizedBox(width: 24),
                        Expanded(flex: 54, child: tracks),
                      ],
                    ],
                  ),
                  if (!short)
                    Padding(
                      padding: EdgeInsets.only(
                        top: desktop ? 20 : 14,
                        bottom: desktop ? 20 : 10,
                      ),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: FractionallySizedBox(
                          widthFactor: desktop ? .5 : 1,
                          child: tracks,
                        ),
                      ),
                    ),
                  Expanded(
                    child: _FlowStage(
                      wide: wide,
                      short: short,
                      desktop: desktop,
                    ),
                  ),
                  SizedBox(height: short ? 8 : 12),
                  _FlowTransport(wide: wide),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

class _FlowStage extends StatelessWidget {
  const _FlowStage({
    required this.wide,
    required this.short,
    required this.desktop,
  });

  final bool wide;
  final bool short;
  final bool desktop;

  @override
  Widget build(BuildContext context) {
    final palette = StudioPalette.of(context);
    return LayoutBuilder(
      builder: (context, bounds) {
        final gap = desktop ? 40.0 : 16.0;
        final boardWidth = wide ? bounds.maxWidth * .57 : bounds.maxWidth;
        final boardHeight = wide
            ? (bounds.maxHeight - (short ? 12 : 64)).clamp(
                156.0,
                short ? 220.0 : 368.0,
              )
            : (bounds.maxHeight - 226).clamp(156.0, 205.0);
        final stripHeight = desktop
            ? 108.0
            : short && bounds.maxHeight < 208
            ? 36.0
            : 54.0;
        return SingleChildScrollView(
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: bounds.maxHeight),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisAlignment: wide
                  ? MainAxisAlignment.center
                  : MainAxisAlignment.start,
              children: [
                Flex(
                  direction: wide ? Axis.horizontal : Axis.vertical,
                  children: [
                    SizedBox(
                      width: wide
                          ? bounds.maxWidth - boardWidth - gap
                          : bounds.maxWidth,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _FlowCue(
                            desktop: desktop,
                            compact: short && bounds.maxHeight < 208,
                          ),
                          _FlowPhrase(height: stripHeight),
                          if (short) const _FlowPosition(compact: true),
                        ],
                      ),
                    ),
                    SizedBox(width: gap, height: gap),
                    Container(
                      width: boardWidth,
                      height: boardHeight,
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: palette.surface,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: _PlayAlongBody(
                        sceneHeight: boardHeight - 16,
                        chordBody: const SizedBox.shrink(),
                      ),
                    ),
                  ],
                ),
                if (!short) ...[
                  if (wide) const SizedBox(height: 12),
                  const _FlowPosition(),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}

/// The readout follows the lane's actual sound, not its selected display.
/// Mirroring a tab on the piano retains the file's original fingering.
class _FlowCue extends ConsumerWidget {
  const _FlowCue({required this.desktop, required this.compact});

  final bool desktop;
  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = StudioPalette.of(context);
    final drums =
        ref.watch(playAlongEffectiveKindProvider) == SongLaneKind.drum;
    final String sound;
    final String cue;
    final String detail;
    if (drums) {
      final state = ref.watch(playAlongDrumSequencerStateProvider);
      final column = state.column;
      final pattern = state.pattern;
      final measure = ref.watch(
        songwriterProvider.select((p) => p.config.measureTicks),
      );
      sound = 'Drums';
      if (pattern == null || column == null || measure <= 0) {
        cue = 'Rest';
        detail = '';
      } else {
        final names = [
          for (final lane in pattern.lanes)
            if (lane.activeTicks.contains(column)) drumLaneLabels[lane.laneId]!,
        ];
        final step = column % measure;
        final steps = math.min(measure, pattern.lengthTicks - column + step);
        cue = names.isEmpty ? 'Rest' : names.join(' + ');
        detail = 'Step ${step + 1} of $steps';
      }
    } else {
      ref.watch(playAlongSoundingNotesProvider.select((s) => s.signature));
      final notes = ref.read(playAlongSoundingNotesProvider).notes;
      final spelling = ref.watch(
        settingsProvider.select((s) => s.noteSpelling),
      );
      final project = ref.watch(songwriterProvider);
      final pass = ref.watch(playAlongSectionPassProvider);
      final followed = ref.watch(playAlongFollowedProvider);
      final section = project.sections
          .where((section) => section.id == pass?.sectionId)
          .firstOrNull;
      final lane = section == null || followed == null
          ? null
          : playAlongLane(
              section,
              SongLaneKind.melody,
              followed.index,
              trackId: followed.trackId,
            );
      final performances = project.melodyPerformancesByPatternId;
      final target = performances[notes.firstOrNull?.patternId]?.instrument;
      sound = switch (lane?.melodySound) {
        MelodyLaneSound.piano => 'Piano',
        MelodyLaneSound.cleanGuitar => 'Clean guitar',
        MelodyLaneSound.distortedGuitar => 'Distorted guitar',
        null when notes.isEmpty => 'Pattern sound',
        null when target == HarmonyLaneInstrument.fretboard =>
          ref.watch(settingsProvider.select((s) => s.guitarTone)) ==
                  GuitarTone.clean
              ? 'Clean guitar'
              : 'Distorted guitar',
        null => 'Piano',
      };
      cue = notes.isEmpty
          ? 'Rest'
          : [
              for (final note in notes)
                note_utils.formatMidiNoteLabel(
                  note.midiNote,
                  spelling: spelling,
                ),
            ].join(' · ');
      final fretboard =
          ref.watch(playAlongEffectiveViewProvider) == PlayAlongView.fretboard;
      if (fretboard) {
        ref.watch(playAlongFittedNotesProvider.select((s) => s.signature));
      }
      final positions = fretboard
          ? ref
                .read(playAlongFittedNotesProvider)
                .fitted
                .map((note) => note.position)
                .toList()
          : [
              for (final note in notes)
                ?performances[note.patternId]?.fretboardPositionsByNoteId[note
                    .noteId],
            ];
      if (positions.length == 1 && notes.length == 1) {
        final position = positions.single;
        detail = 'String ${position.stringIndex + 1} · fret ${position.fret}';
      } else if (positions.isNotEmpty) {
        detail = [
          for (final position in positions)
            'S${position.stringIndex + 1}:${position.fret}',
        ].join(' · ');
      } else {
        detail = notes.isEmpty ? '' : 'Pitch only';
      }
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  sound,
                  style: TextStyle(
                    color: palette.textPrimary,
                    fontSize: desktop ? 18 : 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (drums)
                Text('Steps', style: TextStyle(color: palette.textSecondary))
              else
                const Flexible(child: PlayAlongViewSelector._flow()),
            ],
          ),
        ),
        ConstrainedBox(
          constraints: BoxConstraints(
            minHeight: compact
                ? 44
                : desktop
                ? 112
                : 68,
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                flex: cue.length > 6 ? 3 : 2,
                child: Tooltip(
                  message: cue,
                  child: Text(
                    cue,
                    key: const Key('playAlongCue'),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: palette.sky,
                      fontSize:
                          (desktop ? 40.0 : 27.0) * (cue.length > 6 ? .74 : 1),
                      height: 1.1,
                      letterSpacing: -.8,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ),
              if (detail.isNotEmpty) ...[
                const SizedBox(width: 8),
                Flexible(
                  flex: 3,
                  child: Tooltip(
                    message: detail,
                    child: Text(
                      detail,
                      textAlign: TextAlign.end,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: palette.textSecondary,
                        fontSize: 13,
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// One bar of context, separate from the four-bar Piano roll view. Only
/// the cursor follows individual ticks. The drum window matches the grid.
class _FlowPhrase extends ConsumerWidget {
  const _FlowPhrase({required this.height});

  final double height;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = StudioPalette.of(context);
    final config = ref.watch(songwriterProvider.select((p) => p.config));
    final measure = math.max(1, config.measureTicks);
    final drums =
        ref.watch(playAlongEffectiveKindProvider) == SongLaneKind.drum;
    final events = <(int, int, int)>[];
    final int start;
    final int end;
    if (drums) {
      final (pattern, bar) = ref.watch(
        playAlongDrumSequencerStateProvider.select(
          (s) => (s.pattern, (s.column ?? 0) ~/ measure),
        ),
      );
      start = bar * measure;
      end = math.min(start + measure, pattern?.lengthTicks ?? measure);
      if (pattern != null) {
        for (final lane in pattern.lanes) {
          for (final tick in lane.activeTicks) {
            if (tick >= start && tick < end) {
              events.add((tick - start, tick - start + 1, lane.laneId.index));
            }
          }
        }
      }
    } else {
      start = ref.watch(
        playAlongTickProvider.select((t) => t ~/ measure * measure),
      );
      end = start + measure;
      for (final note in ref.watch(playAlongMelodyTimelineProvider)) {
        if (note.startTick >= end) break;
        if (note.endTick > start) {
          events.add((
            math.max(0, note.startTick - start),
            math.min(measure, note.endTick - start),
            note.midiNote,
          ));
        }
      }
    }
    return Container(
      key: const Key('playAlongPhrase'),
      height: height,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          RepaintBoundary(
            child: CustomPaint(
              painter: _FlowPhrasePainter(
                events,
                end - start,
                config.ticksPerBeat,
                palette,
              ),
            ),
          ),
          _PlayAlongRollPlayhead(
            windowStart: start,
            windowEnd: end,
            drums: drums,
          ),
        ],
      ),
    );
  }
}

class _FlowPhrasePainter extends CustomPainter {
  const _FlowPhrasePainter(this.events, this.span, this.beat, this.palette);

  /// Start and exclusive end within the window, then MIDI pitch or drum row.
  final List<(int, int, int)> events;
  final int span;
  final int beat;
  final StudioPalette palette;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty || span <= 0 || beat <= 0) return;
    final unit = size.width / span;
    paintFlowBarLines(
      canvas,
      Size(unit * beat * (span / beat).ceil(), size.height),
      (span / beat).ceil(),
      palette.glassBorder,
    );
    if (events.isEmpty) return;
    final pitches = events.map((e) => e.$3);
    final low = pitches.reduce(math.min);
    final high = pitches.reduce(math.max);
    final h = size.height;
    final paint = Paint()
      ..color = palette.sky
      ..strokeWidth = (h * .07).clamp(3.0, 7.0)
      ..strokeCap = StrokeCap.round;
    for (final (start, end, pitch) in events) {
      final y = high == low
          ? h / 2
          : h * (.18 + .64 * (high - pitch) / (high - low));
      final inset = math.min((end - start) * unit / 2, paint.strokeWidth);
      canvas.drawLine(
        Offset(start * unit + inset, y),
        Offset(end * unit - inset, y),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_FlowPhrasePainter oldDelegate) =>
      oldDelegate.palette != palette ||
      oldDelegate.span != span ||
      oldDelegate.beat != beat ||
      oldDelegate.events != events;
}

class _FlowPosition extends ConsumerWidget {
  const _FlowPosition({this.compact = false});

  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final config = ref.watch(songwriterProvider.select((p) => p.config));
    final bars = ref.watch(
      songwriterProvider.select((p) => flattenedBarCount(p.sections)),
    );
    final tick = ref.watch(playAlongBeatTickProvider);
    final percent = ref.watch(
      songwriterPracticeProvider.select((p) => p.activeTempoPercent),
    );
    final tempo = (config.tempo * percent / 100).round();
    final measure = math.max(config.measureTicks, 1);
    final bar = (1 + tick ~/ measure).clamp(1, math.max(1, bars));
    final beat = 1 + tick % measure ~/ math.max(config.ticksPerBeat, 1);
    return DefaultTextStyle.merge(
      style: TextStyle(
        color: StudioPalette.of(context).textSecondary,
        fontSize: compact ? 12 : 14,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
      child: Padding(
        padding: EdgeInsets.symmetric(vertical: compact ? 8 : 12),
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          spacing: 8,
          children: [
            Text(
              'Bar $bar / $bars · $tempo BPM',
              key: const Key('playAlongBarPosition'),
            ),
            Text('Beat $beat of ${config.beatsPerBar}'),
          ],
        ),
      ),
    );
  }
}

class _FlowTransport extends ConsumerWidget {
  const _FlowTransport({required this.wide});

  final bool wide;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final loop = ref.watch(
      songwriterPracticeProvider.select((p) => p.loopSection),
    );
    final controls = KeyedSubtree(
      key: playAlongFullScreenCoachKeys.controls,
      child: const PracticeControls._flow(),
    );
    const playback = Row(
      children: [
        Expanded(flex: 59, child: _PlayButton()),
        SizedBox(width: 10),
        Expanded(flex: 41, child: _PauseButton()),
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (loop) const PlayAlongLoopZoneSelector(),
        if (wide)
          Row(
            children: [
              Expanded(flex: 37, child: playback),
              const SizedBox(width: 16),
              Expanded(flex: 63, child: controls),
            ],
          )
        else ...[
          controls,
          const SizedBox(height: 12),
          playback,
        ],
      ],
    );
  }
}

/// Play/Stop of the transport; while paused it reads Resume and continues
/// the frozen run (startPlayback resumes a paused transport).
class _PlayButton extends ConsumerWidget {
  const _PlayButton();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(
      songwriterPlaybackProvider.select((p) => p.status),
    );
    final playing = status == SongwriterPlaybackStatus.playing;
    final paused = status == SongwriterPlaybackStatus.paused;
    final flow = StudioPalette.of(context).isStudio;
    return SizedBox(
      height: 52,
      child: FilledButton.icon(
        key: const Key('playAlongPlay'),
        style: FilledButton.styleFrom(
          padding: flow ? const EdgeInsets.symmetric(horizontal: 4) : null,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
          textStyle: TextStyle(
            fontFamily: StudioPalette.of(context).fontFamily,
            fontSize: 16,
            fontWeight: FontWeight.w700,
          ),
        ),
        onPressed: () {
          final transport = ref.read(songwriterPlaybackProvider.notifier);
          if (playing) {
            transport.stopPlayback();
          } else {
            transport.startPlayback(
              startTick: ref.read(songwriterStartTickProvider),
            );
          }
        },
        icon: flow && MediaQuery.textScalerOf(context).scale(16) > 20
            ? null
            : Icon(
                playing
                    ? Icons.stop_rounded
                    : flow
                    ? Icons.play_arrow_outlined
                    : Icons.play_arrow_rounded,
                size: flow ? 22 : 28,
              ),
        label: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(playing ? 'Stop' : (paused ? 'Resume' : 'Play')),
        ),
      ),
    );
  }
}

/// Pauses the transport at the current tick; enabled only while playing.
class _PauseButton extends ConsumerWidget {
  const _PauseButton();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = StudioPalette.of(context);
    final playing = ref.watch(
      songwriterPlaybackProvider.select(
        (p) => p.status == SongwriterPlaybackStatus.playing,
      ),
    );
    return SizedBox(
      height: 52,
      child: OutlinedButton.icon(
        key: const Key('practicePause'),
        style: OutlinedButton.styleFrom(
          backgroundColor: palette.isStudio ? palette.dialogBg : null,
          disabledBackgroundColor: palette.isStudio ? palette.dialogBg : null,
          disabledForegroundColor: palette.isStudio ? palette.textMuted : null,
          side: palette.isStudio ? BorderSide.none : null,
          padding: palette.isStudio
              ? const EdgeInsets.symmetric(horizontal: 4)
              : null,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
          textStyle: TextStyle(
            fontFamily: StudioPalette.of(context).fontFamily,
            fontSize: 16,
            fontWeight: FontWeight.w700,
          ),
        ),
        onPressed: playing
            ? () =>
                  ref.read(songwriterPlaybackProvider.notifier).pausePlayback()
            : null,
        icon: palette.isStudio
            ? null
            : const Icon(Icons.pause_rounded, size: 24),
        label: const FittedBox(fit: BoxFit.scaleDown, child: Text('Pause')),
      ),
    );
  }
}

/// The full-screen body: the followed lane's scene, sized to the room the
/// view leaves; chord lanes keep the sized Now/Next tiles (side by side
/// when wide, current above next when tall).
class _FullScreenChords extends ConsumerWidget {
  const _FullScreenChords();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final kind = ref.watch(playAlongEffectiveKindProvider);
    final scenesNotes =
        kind == SongLaneKind.melody || kind == SongLaneKind.drum;
    final fretboard =
        kind == SongLaneKind.melody &&
        ref.watch(playAlongEffectiveViewProvider) == PlayAlongView.fretboard;
    return LayoutBuilder(
      builder: (context, constraints) {
        if (scenesNotes) {
          return Center(
            child: _PlayAlongBody(
              sceneHeight: fretboard
                  ? math.min(constraints.maxHeight, constraints.maxWidth * .65)
                  : constraints.maxHeight,
              chordBody: const SizedBox.shrink(),
            ),
          );
        }
        // Label rows grow with the text size; padding and the strips do not.
        final text = MediaQuery.textScalerOf(context);
        final stacked = constraints.maxHeight > constraints.maxWidth;
        final maxHeight =
            constraints.maxHeight -
            (ref.watch(playAlongShowsStrokesProvider)
                ? _BarStrokes.room(large: true)
                : 0);
        if (stacked) {
          // Room for both tiles' padding and label rows, the beat strip and
          // the gap between the tiles.
          final room = (maxHeight - 72 - text.scale(118)).clamp(60.0, 1200.0);
          return _PlayAlongChords(
            currentHeight: room * 0.62,
            nextHeight: room * 0.38,
            stacked: true,
            large: true,
            beside: false,
          );
        }
        // The diagram goes beside the name only when the tile leaves the text
        // a readable column at the full height; otherwise it sits under it.
        final nowWidth = (constraints.maxWidth - 12) * 3 / 5 - 26;
        final besideHeight = (maxHeight - 22).clamp(40.0, 520.0);
        final beside = nowWidth >= besideHeight + 16 + 180;
        final height = beside
            ? besideHeight
            : (maxHeight - 40 - text.scale(70)).clamp(40.0, 520.0);
        return Align(
          alignment: Alignment.center,
          child: _PlayAlongChords(
            currentHeight: height,
            nextHeight: height * 0.62,
            large: true,
            beside: beside,
          ),
        );
      },
    );
  }
}

/// "Play along · Verse 2/2": the section pass holding the play-along tick,
/// derived from the expanded tick alone so it also reads in silent bars and
/// in projects without a Harmony lane.
class _PlayAlongTitle extends ConsumerWidget {
  const _PlayAlongTitle({this.large = false, this.flowSize});

  final bool large;
  final double? flowSize;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = StudioPalette.of(context);
    final sections = ref.watch(songwriterProvider.select((p) => p.sections));
    final pass = ref.watch(playAlongSectionPassProvider);
    String? where;
    if (pass != null) {
      final index = sections.indexWhere((s) => s.id == pass.sectionId);
      if (index >= 0) {
        final section = sections[index];
        final name = section.label?.trim().isNotEmpty == true
            ? section.label!.trim()
            : 'Section ${index + 1}';
        where = section.repeat > 1
            ? '$name ${pass.repeatIndex + 1}/${section.repeat}'
            : name;
      }
    }
    if (flowSize case final size?) {
      final name = ref.watch(songwriterProvider.select((p) => p.name));
      final title = [name, ?where].join(' · ');
      return Tooltip(
        message: title,
        child: Text(
          title,
          key: const Key('playAlongSection'),
          textAlign: TextAlign.end,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: palette.textPrimary,
            fontSize: size,
            letterSpacing: -.65,
            fontWeight: FontWeight.w800,
          ),
        ),
      );
    }
    if (large) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'Play along',
            style: TextStyle(
              color: palette.sky,
              fontSize: 12,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.6,
            ),
          ),
          Text(
            where ?? '—',
            key: const Key('playAlongSection'),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: palette.textPrimary,
              fontWeight: FontWeight.w700,
              fontSize: 20,
            ),
          ),
        ],
      );
    }
    return Text(
      ['Play along', ?where].join(' · '),
      key: const Key('playAlongTitle'),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        color: palette.textPrimary,
        fontWeight: FontWeight.w700,
        fontSize: 14,
      ),
    );
  }
}

/// The current chord large and the next one smaller, on the lane's
/// instrument, with the beats of the bar under the current chord and, under
/// both, the strokes of a track with a rhythm; a count-in shows its beats over
/// the current chord.
class _PlayAlongChords extends ConsumerWidget {
  const _PlayAlongChords({
    required this.currentHeight,
    required this.nextHeight,
    this.stacked = false,
    this.large = false,
    this.beside,
  });

  final double currentHeight;
  final double nextHeight;

  /// Next below current instead of beside it, for a tall full screen.
  final bool stacked;

  /// Full-screen type sizes.
  final bool large;

  /// Diagrams beside the chord names; null lets each tile decide by width.
  final bool? beside;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = StudioPalette.of(context);
    final position = ref.watch(playAlongPositionProvider);
    final current = _view(ref, position.current);
    final next = _view(ref, position.next);
    final beats = position.beatsToNext;
    final nextLabel = position.next == null
        ? 'End'
        : 'Next${beats == null ? '' : ' · in ${beatCountLabel(beats, beatTicks: 1)}'}';
    final changing = beats == 1;

    final currentCard = _ChordCard(
      overline: Text('Now', style: _overline(palette, palette.sky)),
      label: current?.label ?? '—',
      labelKey: const Key('playAlongCurrent'),
      numeral: current?.numeral,
      labelSize: large ? 34 : 22,
      diagramHeight: currentHeight,
      diagram: current?.view?.diagram,
      empty: current == null ? 'No chord here' : 'No shape',
      beside: beside,
      overlay: const _CountInOverlay(),
      footer: _BarBeats(current: position.current, height: large ? 8 : 5),
    );
    final nextCard = _ChordCard(
      overline: Text(
        nextLabel,
        key: const Key('playAlongNextLabel'),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: _overline(palette, changing ? palette.sky : palette.textMuted),
      ),
      label: next?.label ?? '',
      labelKey: const Key('playAlongNext'),
      numeral: next?.numeral,
      labelSize: large ? 22 : 15,
      diagramHeight: nextHeight,
      diagram: next?.view?.diagram,
      dimmed: true,
      highlight: changing,
      beside: beside,
    );

    final chords = Semantics(
      label: [
        'Now ${current?.label ?? 'no chord'}',
        if (next != null) '$nextLabel: ${next.label}',
      ].join(', '),
      child: ExcludeSemantics(
        child: stacked
            ? Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [currentCard, const SizedBox(height: 12), nextCard],
              )
            : Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(flex: 3, child: currentCard),
                  const SizedBox(width: 12),
                  Expanded(flex: 2, child: nextCard),
                ],
              ),
      ),
    );
    if (!ref.watch(playAlongShowsStrokesProvider)) return chords;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        chords,
        _BarStrokes(large: large),
      ],
    );
  }

  TextStyle _overline(StudioPalette palette, Color color) => TextStyle(
    color: color,
    fontSize: large ? 13 : 11,
    fontWeight: FontWeight.w700,
    letterSpacing: 0.6,
  );

  /// The label, numeral and bar shape of [chord] on its lane's instrument.
  ({String label, String? numeral, ChordPreviewView? view})? _view(
    WidgetRef ref,
    PlayAlongChord? chord,
  ) {
    if (chord == null) return null;
    final saveState = ref.watch(saveSystemProvider);
    final spelling = ref.watch(settingsProvider.select((s) => s.noteSpelling));
    final config = ref.watch(songwriterProvider.select((p) => p.config));
    final fretboard = ref.watch(fretboardProvider);
    final instrument = effectiveHarmonyInstrument(
      chord.lane,
      ref
          .read(songwriterProvider.notifier)
          .projectDefaultHarmonyInstrumentForSelectedProject,
    );
    final segment = chord.segment;
    final preview = segment == null
        ? previewChordForBlock(
            block: chord.block,
            saveState: saveState,
            instrument: instrument,
            spelling: spelling,
          )
        : previewChordForSegment(
            block: chord.block,
            segment: segment,
            saveState: saveState,
            instrument: instrument,
            spelling: spelling,
            config: config,
          );
    return (
      label: preview.label,
      numeral: preview.numeral,
      view: chordPreviewBarView(
        chord: preview,
        voicing: attachedVoicingShape(
          chord: preview,
          voicings: chord.voicings,
          saveState: saveState,
          instrument: instrument,
        ),
        instrument: instrument,
        spelling: spelling,
        tuning: fretboard.currentTuning,
        capo: fretboard.capo,
        numFrets: fretboard.numFrets,
      ),
    );
  }
}

/// One chord of play along on a raised tile: an overline, the chord name and
/// numeral, and its diagram. A tile much wider than its diagram puts the
/// diagram beside the text instead of under it.
class _ChordCard extends StatelessWidget {
  const _ChordCard({
    required this.overline,
    required this.label,
    required this.labelKey,
    required this.labelSize,
    required this.diagramHeight,
    this.numeral,
    this.diagram,
    this.empty,
    this.overlay,
    this.footer,
    this.dimmed = false,
    this.highlight = false,
    this.beside,
  });

  final Widget overline;
  final String label;
  final Key labelKey;
  final String? numeral;
  final double labelSize;
  final double diagramHeight;
  final Widget? diagram;

  /// What the diagram area says when there is nothing to draw; null leaves
  /// it blank.
  final String? empty;
  final Widget? overlay;
  final Widget? footer;
  final bool dimmed;

  /// Outlines the tile, for the chord about to come in.
  final bool highlight;

  /// Diagram beside the text; null decides by the tile's width.
  final bool? beside;

  @override
  Widget build(BuildContext context) {
    final palette = StudioPalette.of(context);
    Widget heading(double labelSize) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        overline,
        const SizedBox(height: 2),
        // One line: the name shrinks to fit and a long numeral is cut, so
        // the tile keeps its height at any text size.
        LayoutBuilder(
          builder: (context, constraints) => Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    label,
                    key: labelKey,
                    maxLines: 1,
                    style: TextStyle(
                      color: palette.textPrimary,
                      fontSize: labelSize,
                      fontWeight: FontWeight.w800,
                      height: 1.15,
                    ),
                  ),
                ),
              ),
              // A narrow tile keeps the name readable and drops the numeral.
              if ((numeral ?? '').isNotEmpty &&
                  constraints.maxWidth >= 140) ...[
                const SizedBox(width: 8),
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: constraints.maxWidth * 0.45,
                  ),
                  child: Padding(
                    padding: EdgeInsets.only(bottom: labelSize * 0.12),
                    child: Text(
                      numeral!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: palette.violet,
                        fontSize: (labelSize * 0.5).clamp(11.0, 18.0),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
    final drawing = SizedBox(
      height: diagramHeight,
      child: Stack(
        children: [
          Positioned.fill(
            child: diagram == null
                ? Center(
                    child: empty == null
                        ? null
                        : Text(
                            empty!,
                            style: TextStyle(color: palette.textMuted),
                          ),
                  )
                : Opacity(
                    opacity: dimmed ? 0.7 : 1,
                    // Positioned.fill gives the FittedBox tight constraints,
                    // so it scales the diagram up as well as down.
                    child: FittedBox(child: diagram),
                  ),
          ),
          ?overlay == null ? null : Positioned.fill(child: overlay!),
        ],
      ),
    );
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
      decoration: BoxDecoration(
        color: palette.dialogBg,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: highlight ? palette.sky : palette.glassBorder,
          width: highlight ? 1.5 : 1,
        ),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final sideways = beside ?? constraints.maxWidth > diagramHeight * 2.6;
          if (sideways) {
            return Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                SizedBox(width: diagramHeight, child: drawing),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      heading(labelSize * 1.25),
                      if (footer != null) ...[
                        const SizedBox(height: 12),
                        footer!,
                      ],
                    ],
                  ),
                ),
              ],
            );
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              heading(labelSize),
              const SizedBox(height: 6),
              drawing,
              if (footer != null) ...[const SizedBox(height: 8), footer!],
            ],
          );
        },
      ),
    );
  }
}

/// The strokes of the bar being played, the one that sounds bigger and in
/// another colour. Nothing around it is drawn again as they go by.
class _BarStrokes extends ConsumerWidget {
  const _BarStrokes({required this.large});

  final bool large;

  static const _gap = 8.0;
  static double _height({required bool large}) => large ? 44 : 34;

  /// The height it takes under the chords.
  static double room({required bool large}) => _gap + _height(large: large);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = StudioPalette.of(context);
    final (:barStart, :bar) = ref.watch(playAlongStrokesProvider);
    final (beatTicks, measureTicks) = ref.watch(
      songwriterProvider.select(
        (p) => (p.config.ticksPerBeat, p.config.measureTicks),
      ),
    );
    final playing = ref.watch(
      songwriterPlaybackProvider.select(
        (p) => p.status == SongwriterPlaybackStatus.playing,
      ),
    );
    final current = ref.watch(
      playAlongTickProvider.select(
        (tick) => !playing || bar == null
            ? null
            : ringingStroke(
                bar.strokes,
                tick - barStart,
                gate: bar.rings ? measureTicks : math.max(1, beatTicks ~/ 2),
              ),
      ),
    );
    return Semantics(
      label: bar == null
          ? 'This bar: the chord once'
          : 'This bar: ${strokesInWords(bar.strokes, onGuitar: bar.onGuitar)}',
      excludeSemantics: true,
      child: Container(
        key: const Key('playAlongStrokes'),
        height: _height(large: large),
        margin: const EdgeInsets.only(top: _gap),
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: palette.dialogBg,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: palette.glassBorder),
        ),
        child: bar == null
            ? Align(
                alignment: Alignment.centerLeft,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    'Once per bar',
                    style: TextStyle(color: palette.textMuted, fontSize: 13),
                  ),
                ),
              )
            : StrokeStrip(
                strokes: bar.strokes,
                lengthTicks: measureTicks,
                beatTicks: beatTicks,
                onGuitar: bar.onGuitar,
                current: current,
                height: _height(large: large),
                size: large ? 22 : 18,
              ),
      ),
    );
  }
}

/// The beats of the bar being played: one mark per beat, cut where a chord
/// of a split bar changes, lit up to the beat that sounds.
class _BarBeats extends ConsumerWidget {
  const _BarBeats({required this.current, required this.height});

  final PlayAlongChord? current;
  final double height;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (beatTicks, measureTicks) = ref.watch(
      songwriterProvider.select(
        (p) => (p.config.ticksPerBeat, p.config.measureTicks),
      ),
    );
    final beatTick = ref.watch(playAlongBeatTickProvider);
    final playing = ref.watch(
      songwriterPlaybackProvider.select(
        (p) => p.status == SongwriterPlaybackStatus.playing,
      ),
    );
    if (measureTicks <= 0) return const SizedBox.shrink();
    final barStart = beatTick ~/ measureTicks * measureTicks;
    final chord = current;
    final segment = chord?.segment;
    final starts = <int>[];
    if (chord != null && segment != null) {
      final blockStart = chord.startTick - segment.startTick;
      for (final other in chord.block.chordSegments) {
        final start = blockStart + other.startTick - barStart;
        if (start > 0 && start < measureTicks) starts.add(start);
      }
    }
    return BeatStrip(
      key: const Key('playAlongBeats'),
      totalTicks: measureTicks,
      beatTicks: beatTicks,
      slotStarts: starts,
      progressTick: playing ? beatTick - barStart : null,
      height: height,
      slotGap: 5,
    );
  }
}

/// The panel body for the followed lane: a Melody scene (Piano, Fretboard
/// or Piano roll by the effective view), the Drum sequencer, or [chordBody]
/// for the fixed Now/Next tiles of a chord track. Choosing a scene
/// never changes what sounds.
class _PlayAlongBody extends ConsumerWidget {
  const _PlayAlongBody({required this.sceneHeight, required this.chordBody});

  final double sceneHeight;
  final Widget chordBody;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final kind = ref.watch(playAlongEffectiveKindProvider);
    final view = ref.watch(playAlongEffectiveViewProvider);
    final Widget? scene;
    if (kind == SongLaneKind.melody) {
      scene = switch (view) {
        PlayAlongView.fretboard => _FretboardScene(height: sceneHeight),
        PlayAlongView.pianoRoll => _PianoRollScene(height: sceneHeight),
        _ => _PianoScene(height: sceneHeight),
      };
    } else if (kind == SongLaneKind.drum) {
      scene = _DrumScene(height: sceneHeight);
    } else {
      scene = null;
    }
    if (scene == null) return chordBody;
    // The count-in clicks sound for every followed lane, so its overlay
    // covers the note/drum scenes too, not only the chord tiles (which
    // carry their own overlay inside the current card).
    return Stack(
      children: [
        scene,
        const Positioned.fill(child: _CountInOverlay()),
      ],
    );
  }
}

/// The count-in countdown over whatever the panel shows; nothing while no
/// count-in is running.
class _CountInOverlay extends ConsumerWidget {
  const _CountInOverlay();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = StudioPalette.of(context);
    final countIn = ref.watch(
      songwriterPlaybackProvider.select((p) => p.countInBeatsLeft),
    );
    if (countIn == null) return const SizedBox.shrink();
    return Container(
      key: const Key('playAlongCountIn'),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: palette.dialogBg.withValues(alpha: 0.86),
        borderRadius: BorderRadius.circular(10),
      ),
      child: FittedBox(
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Count-in',
                style: TextStyle(
                  color: palette.textSecondary,
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
              Text(
                '$countIn',
                style: TextStyle(
                  color: palette.sky,
                  fontSize: 96,
                  height: 1.05,
                  fontWeight: FontWeight.w800,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The Piano scene: the followed Melody lane's sounding notes on a
/// controlled keyboard over the local range of the current section pass.
/// Lay out the entire local keyboard before fitting it to the viewport.
/// Otherwise its own scroll view clips the last keys before scaling.
class _PianoScene extends ConsumerWidget {
  const _PianoScene({required this.height});

  final double height;

  /// `PianoKeyboard`'s white-key width, restated to size the board.
  static const _whiteKeyWidth = 42.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(playAlongSoundingNotesProvider.select((s) => s.signature));
    final sounding = ref.read(playAlongSoundingNotesProvider);
    final range = ref.watch(playAlongPianoRangeProvider);
    final globalRange = ref.watch(pianoProvider.select((p) => p.currentRange));
    final startMidi = range?.start ?? pianoRanges[globalRange]!.startMidi;
    final endMidi = range?.end ?? pianoRanges[globalRange]!.endMidi;
    var whiteCount = 0;
    for (var midi = startMidi; midi <= endMidi; midi++) {
      if (!const {1, 3, 6, 8, 10}.contains(midi % 12)) whiteCount++;
    }
    final naturalWidth = math.max(1, whiteCount) * _whiteKeyWidth;
    // The controlled Studio keyboard hides its toolbar: 190px keys and
    // 6px padding on either side. Scale that drawing, not the empty frame.
    final flow = StudioPalette.of(context).isStudio;
    final viewportHeight = flow ? height : pianoKeyboardHeight;
    return SizedBox(
      key: const Key('playAlongPianoScene'),
      height: flow ? height : math.max(height, pianoKeyboardHeight),
      child: Center(
        child: SizedBox(
          height: viewportHeight,
          width: double.infinity,
          child: FittedBox(
            fit: BoxFit.fill,
            child: SizedBox(
              width: naturalWidth,
              height: flow ? 202 : pianoKeyboardHeight,
              child: PianoKeyboard(
                hideToolbar: true,
                controlledMidiNotes: {
                  for (final note in sounding.notes) note.midiNote,
                },
                controlledRangeStartMidi: range?.start,
                controlledRangeEndMidi: range?.end,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The Fretboard scene: the sounding notes at their fitted positions on
/// a window of frets around them, with the octave transpositions of that
/// sounding set named under the board. A whole-board drawing would shrink
/// to a stamp on a phone; the window (sounding frets ±3, plus the open
/// column when an open note sounds) fills the scene instead. The window
/// only moves when a sounding note would fall outside it, so it does not
/// dance from note to note.
class _FretboardScene extends ConsumerWidget {
  const _FretboardScene({required this.height});

  final double height;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(playAlongFittedNotesProvider.select((s) => s.signature));
    final state = ref.read(playAlongFittedNotesProvider);
    return MelodyFretboardView(
      key: const Key('playAlongFretboardScene'),
      height: height,
      fitted: state.fitted,
      transposed: state.transposed,
    );
  }
}

/// Read-only fingerings shared by Play along and the isolated phrase editor.
class MelodyFretboardView extends ConsumerStatefulWidget {
  const MelodyFretboardView({
    super.key,
    required this.height,
    required this.fitted,
    this.transposed,
  });

  final double height;
  final List<FittedFretboardNote> fitted;
  final String? transposed;

  @override
  ConsumerState<MelodyFretboardView> createState() => _FretboardSceneState();
}

class _FretboardSceneState extends ConsumerState<MelodyFretboardView> {
  ({int start, int end})? _window;

  @override
  Widget build(BuildContext context) {
    final fretboard = ref.watch(fretboardProvider);
    final spelling = ref.watch(settingsProvider.select((s) => s.noteSpelling));
    final palette = StudioPalette.of(context);
    final capo = fretboard.capo;
    final numFrets = fretboard.numFrets;
    final fretted = [
      for (final note in widget.fitted)
        if (note.position.fret > capo) note.position.fret,
    ];
    final window = playAlongFretboardWindow(
      capo: capo,
      numFrets: numFrets,
      frettedFrets: fretted,
      previous: _window,
    );
    _window = window;
    final tuning = tunings[fretboard.currentTuning];
    return SizedBox(
      height: widget.height,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (widget.transposed != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text(
                widget.transposed!,
                key: const Key('playAlongTransposed'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: palette.textSecondary,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          Expanded(
            child: CustomPaint(
              painter: _PlayAlongFretboardPainter(
                fitted: widget.fitted,
                labels: [
                  for (final note in widget.fitted)
                    note_utils.formatMidiNoteLabel(
                      note.displayedMidiNote,
                      spelling: spelling,
                    ),
                ],
                windowStart: window.start,
                windowEnd: window.end,
                capo: capo,
                stringNotes: [
                  if (tuning != null)
                    for (final string in tuning.strings)
                      note_utils.formatRootChoiceLabel(
                        note_utils.chromaticNotes[((string.midiNote % 12) +
                                12) %
                            12],
                        spelling: spelling,
                      ),
                ],
                palette: palette,
              ),
              child: const SizedBox.expand(),
            ),
          ),
        ],
      ),
    );
  }
}

/// The fretboard window: string labels, the open-string column when an
/// open note sounds, fret columns with numbers, and the sounding notes as
/// labelled markers. Repaints when the fitted set, window or palette
/// changes. The window never shrinks back after a wide chord has widened
/// it (that hysteresis lives in `playAlongFretboardWindow`); it only
/// re-forms when a sounding note would fall outside it.
class _PlayAlongFretboardPainter extends CustomPainter {
  _PlayAlongFretboardPainter({
    required this.fitted,
    required this.labels,
    required this.windowStart,
    required this.windowEnd,
    required this.capo,
    required this.stringNotes,
    required this.palette,
  });

  final List<FittedFretboardNote> fitted;
  final List<String> labels;
  final int windowStart;
  final int windowEnd;
  final int capo;
  final List<String> stringNotes;
  final StudioPalette palette;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final showOpen = fitted.any((note) => note.position.fret == capo);
    final flow = palette.isStudio;
    final large = flow && size.height >= 280;
    final labelWidth = large ? 40.0 : 30.0;
    final openWidth = showOpen
        ? (large
              ? 52.0
              : flow
              ? 32.0
              : 24.0)
        : 0.0;
    final fretNumberHeight = large
        ? 32.0
        : flow
        ? 20.0
        : 16.0;
    final boardLeft = labelWidth + openWidth;
    final boardWidth = size.width - boardLeft;
    final boardHeight = size.height - fretNumberHeight;
    final stringCount = stringNotes.isEmpty ? 6 : stringNotes.length;
    final columns = math.max(1, windowEnd - windowStart + 1);
    final colWidth = boardWidth / columns;
    final rowHeight = boardHeight / stringCount;

    final bgPaint = Paint()
      ..color = flow
          ? palette.surface
          : palette.dialogBg.withValues(alpha: 0.6);
    canvas.drawRRect(
      RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(8)),
      bgPaint,
    );
    if (!flow) {
      final borderPaint = Paint()
        ..color = palette.glassBorder
        ..style = PaintingStyle.stroke;
      canvas.drawRRect(
        RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(8)),
        borderPaint,
      );
    }

    final stringPaint = Paint()
      ..color = palette.textMuted.withValues(alpha: 0.55)
      ..strokeWidth = 1;
    final fretPaint = Paint()
      ..color = palette.textMuted.withValues(alpha: 0.35)
      ..strokeWidth = flow ? 2 : 1;
    for (var s = 0; s < stringCount; s++) {
      final y = (s + 0.5) * rowHeight;
      canvas.drawLine(Offset(boardLeft, y), Offset(size.width, y), stringPaint);
      if (s < stringNotes.length) {
        _drawText(
          canvas,
          stringNotes[s],
          Offset(labelWidth / 2, y),
          palette.textSecondary,
          large
              ? 18
              : flow
              ? 12
              : 10,
        );
      }
    }
    for (var c = 0; c <= columns; c++) {
      final x = boardLeft + c * colWidth;
      final isNut = c == 0 && windowStart == capo + 1;
      canvas.drawLine(
        Offset(x, 0),
        Offset(x, boardHeight),
        isNut
            ? (Paint()
                ..color = palette.textPrimary.withValues(alpha: 0.8)
                ..strokeWidth = 3)
            : fretPaint,
      );
    }
    if (capo > 0 && windowStart == capo + 1) {
      // Above the nut itself, at the board's left edge.
      _drawText(
        canvas,
        'CAPO $capo',
        Offset(boardLeft + 26, 8),
        palette.textSecondary,
        9,
      );
    }
    for (var c = 0; c < columns; c++) {
      _drawText(
        canvas,
        '${windowStart + c}',
        Offset(
          boardLeft + (c + 0.5) * colWidth,
          size.height - fretNumberHeight / 2,
        ),
        palette.textMuted,
        large
            ? 17
            : flow
            ? 12
            : 10,
      );
    }

    final markerPaint = Paint()..color = palette.sky;
    for (var i = 0; i < fitted.length; i++) {
      final note = fitted[i];
      final row = note.position.stringIndex;
      if (row < 0 || row >= stringCount) continue;
      final y = (row + 0.5) * rowHeight;
      final radius = math.min(colWidth, rowHeight) * (flow ? .47 : .34);
      final font = flow
          ? (radius * (labels[i].length > 2 ? .72 : .9)).clamp(9.0, 20.0)
          : 9.0;
      if (note.position.fret == capo) {
        if (!showOpen) continue;
        final x = labelWidth + openWidth / 2;
        canvas.drawCircle(
          Offset(x, y),
          flow ? math.min(radius, openWidth / 2 - 1) : radius,
          Paint()
            ..color = palette.sky
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2,
        );
        _drawText(canvas, labels[i], Offset(x, y), palette.sky, font);
        continue;
      }
      if (note.position.fret < windowStart || note.position.fret > windowEnd) {
        continue;
      }
      final column = playAlongFretboardColumn(
        fret: note.position.fret,
        windowStart: windowStart,
      );
      final x = boardLeft + (column + 0.5) * colWidth;
      canvas.drawCircle(Offset(x, y), radius, markerPaint);
      _drawText(
        canvas,
        labels[i],
        Offset(x, y),
        flow ? palette.onAccent : palette.dialogBg,
        font,
      );
    }
  }

  void _drawText(
    Canvas canvas,
    String text,
    Offset center,
    Color color,
    double fontSize,
  ) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          fontFamily: palette.fontFamily,
          color: color,
          fontSize: fontSize,
          fontWeight: FontWeight.w700,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    painter.paint(
      canvas,
      center - Offset(painter.width / 2, painter.height / 2),
    );
  }

  @override
  bool shouldRepaint(covariant _PlayAlongFretboardPainter oldDelegate) =>
      oldDelegate.windowStart != windowStart ||
      oldDelegate.windowEnd != windowEnd ||
      oldDelegate.capo != capo ||
      oldDelegate.palette != palette ||
      oldDelegate.stringNotes.join() != stringNotes.join() ||
      oldDelegate.labels.join() != labels.join() ||
      oldDelegate.fitted.length != fitted.length ||
      _fittedChanged(oldDelegate.fitted, fitted);
}

bool _fittedChanged(List<FittedFretboardNote> a, List<FittedFretboardNote> b) {
  for (var i = 0; i < a.length; i++) {
    if (a[i].noteId != b[i].noteId ||
        a[i].displayedMidiNote != b[i].displayedMidiNote ||
        a[i].position.stringIndex != b[i].position.stringIndex ||
        a[i].position.fret != b[i].position.fret) {
      return true;
    }
  }
  return false;
}

/// The Piano roll scene: the followed lane's notes in a window around the
/// playhead. The notes layer is keyed to the bar-quantized window, so it
/// repaints only when the window or the notes change; the playhead is a
/// separate painter watching the tick, isolated in its own boundary.
class _PianoRollScene extends ConsumerWidget {
  const _PianoRollScene({required this.height});

  final double height;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(playAlongRollWindowProvider.select((w) => w.start));
    final window = ref.read(playAlongRollWindowProvider);
    // The sounding set (signature only, as in the Piano scene) repaints the
    // notes layer when a note starts/stops sounding; the playhead below
    // still follows the tick in its own boundary.
    ref.watch(playAlongSoundingNotesProvider.select((s) => s.signature));
    final activeNoteIds = {
      for (final note in ref.read(playAlongSoundingNotesProvider).notes)
        note.noteId,
    };
    // Watched, not read: switching the followed lane at a standstill must
    // redraw the roll on the new lane's notes right away.
    final timeline = ref.watch(playAlongMelodyTimelineProvider);
    final notes = [
      for (final note in timeline)
        if (note.endTick > window.start && note.startTick < window.end) note,
    ];
    int low = 72;
    int high = 60;
    for (final note in notes) {
      low = math.min(low, note.midiNote);
      high = math.max(high, note.midiNote);
    }
    if (notes.isEmpty) {
      low = 60;
      high = 72;
    }
    return SizedBox(
      key: const Key('playAlongPianoRoll'),
      height: height,
      child: Stack(
        children: [
          Positioned.fill(
            child: RepaintBoundary(
              child: CustomPaint(
                painter: _PlayAlongRollPainter(
                  notes: notes,
                  windowStart: window.start,
                  windowEnd: window.end,
                  low: low - 1,
                  high: high + 1,
                  activeNoteIds: activeNoteIds,
                  palette: StudioPalette.of(context),
                ),
                child: const SizedBox.expand(),
              ),
            ),
          ),
          Positioned.fill(
            child: _PlayAlongRollPlayhead(
              windowStart: window.start,
              windowEnd: window.end,
            ),
          ),
        ],
      ),
    );
  }
}

/// The rolling window's notes, bar lines and pitch rows.
class _PlayAlongRollPainter extends CustomPainter {
  _PlayAlongRollPainter({
    required this.notes,
    required this.windowStart,
    required this.windowEnd,
    required this.low,
    required this.high,
    required this.activeNoteIds,
    required this.palette,
  });

  final List<PlayAlongNote> notes;
  final int windowStart;
  final int windowEnd;
  final int low;
  final int high;

  /// Ids of the notes sounding at the current tick
  /// (`startTick <= tick < endTick`), drawn over the rest in the accent the
  /// Piano/Fretboard scenes light sounding notes with.
  final Set<String> activeNoteIds;
  final StudioPalette palette;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty || windowEnd <= windowStart) return;
    final span = windowEnd - windowStart;
    double xOf(int tick) => (tick - windowStart) / span * size.width;
    final barPaint = Paint()
      ..color = palette.glassBorder.withValues(alpha: 0.55)
      ..strokeWidth = 1;
    // Bar lines every quarter of the window (the provider's window is
    // four bars by construction).
    for (var i = 1; i < 4; i++) {
      final x = size.width * i / 4;
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), barPaint);
    }
    final range = math.max(1, high - low + 1);
    final rowHeight = size.height / range;
    final noteHeight = math.min(5.0, math.max(2.0, rowHeight * 0.75));
    final paint = Paint()..color = palette.teal.withValues(alpha: 0.85);
    for (final note in notes) {
      final x = xOf(math.max(note.startTick, windowStart));
      final right = xOf(math.min(note.endTick, windowEnd));
      if (right <= x) continue;
      final y = (high - note.midiNote + 0.5) * rowHeight - noteHeight / 2;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTRB(x, y, right, y + noteHeight),
          const Radius.circular(1),
        ),
        paint,
      );
    }
    // Sounding notes over the top: the same sky accent the Piano/Fretboard
    // scenes use for notes sounding now, drawn taller so the active set
    // reads at a glance against the teal notes around it.
    final activePaint = Paint()..color = palette.sky;
    final activeHeight = math.min(rowHeight * 0.9, noteHeight * 2);
    for (final note in notes) {
      if (!activeNoteIds.contains(note.noteId)) continue;
      final x = xOf(math.max(note.startTick, windowStart));
      final right = xOf(math.min(note.endTick, windowEnd));
      if (right <= x) continue;
      final y = (high - note.midiNote + 0.5) * rowHeight - activeHeight / 2;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTRB(x, y, right, y + activeHeight),
          const Radius.circular(1),
        ),
        activePaint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _PlayAlongRollPainter oldDelegate) =>
      oldDelegate.windowStart != windowStart ||
      oldDelegate.windowEnd != windowEnd ||
      oldDelegate.low != low ||
      oldDelegate.high != high ||
      oldDelegate.palette != palette ||
      !_sameRollNotes(oldDelegate.notes, notes) ||
      !_sameIds(oldDelegate.activeNoteIds, activeNoteIds);
}

bool _sameIds(Set<String> a, Set<String> b) =>
    a.length == b.length && a.containsAll(b);

bool _sameRollNotes(List<PlayAlongNote> a, List<PlayAlongNote> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i].noteId != b[i].noteId ||
        a[i].startTick != b[i].startTick ||
        a[i].endTick != b[i].endTick ||
        a[i].midiNote != b[i].midiNote) {
      return false;
    }
  }
  return true;
}

/// The Piano roll playhead alone: a thin line following the tick, rebuilt
/// per tick without touching the notes layer.
class _PlayAlongRollPlayhead extends ConsumerWidget {
  const _PlayAlongRollPlayhead({
    required this.windowStart,
    required this.windowEnd,
    this.drums = false,
  });

  final int windowStart;
  final int windowEnd;
  final bool drums;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tick = drums
        ? ref.watch(playAlongDrumSequencerStateProvider.select((s) => s.column))
        : ref.watch(playAlongTickProvider);
    if (tick == null) return const SizedBox.shrink();
    return RepaintBoundary(
      child: CustomPaint(
        painter: _PlayAlongRollPlayheadPainter(
          tick: tick,
          windowStart: windowStart,
          windowEnd: windowEnd,
          palette: StudioPalette.of(context),
        ),
        child: const SizedBox.expand(),
      ),
    );
  }
}

class _PlayAlongRollPlayheadPainter extends CustomPainter {
  _PlayAlongRollPlayheadPainter({
    required this.tick,
    required this.windowStart,
    required this.windowEnd,
    required this.palette,
  });

  final int tick;
  final int windowStart;
  final int windowEnd;
  final StudioPalette palette;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty || windowEnd <= windowStart) return;
    final fraction = ((tick - windowStart) / (windowEnd - windowStart)).clamp(
      0.0,
      1.0,
    );
    final x = palette.isStudio
        ? 1.5 + fraction * (size.width - 3)
        : fraction * size.width;
    final paint = Paint()
      ..color = palette.isStudio ? palette.orange : palette.sky
      ..strokeWidth = palette.isStudio ? 3 : 2;
    canvas.drawLine(Offset(x, 0), Offset(x, size.height), paint);
  }

  @override
  bool shouldRepaint(covariant _PlayAlongRollPlayheadPainter oldDelegate) =>
      oldDelegate.tick != tick ||
      oldDelegate.windowStart != windowStart ||
      oldDelegate.windowEnd != windowEnd ||
      oldDelegate.palette != palette;
}

/// The Drum scene: the pattern of the block holding the tick as a compact
/// read-only step grid, tiled by its modulo column when the block is
/// longer than the pattern. Only the pattern bar holding the current
/// column is built (a whole-section imported pattern would otherwise be
/// thousands of cells wide and the column would leave the screen), so the
/// grid stays short and the column always visible, like the Piano roll
/// window. Outside every followed-lane block it shows an empty state; no
/// cell tap changes anything.
class _DrumScene extends ConsumerWidget {
  const _DrumScene({required this.height});

  final double height;

  /// Compact lane names for the narrow label column; the editor's full
  /// names (`drumLaneLabels`) do not fit beside a full bar of steps.
  static const _shortLaneLabels = <DrumLaneId, String>{
    DrumLaneId.kick: 'Kick',
    DrumLaneId.snare: 'Snr',
    DrumLaneId.closedHiHat: 'ClHH',
    DrumLaneId.openHiHat: 'OpHH',
    DrumLaneId.clap: 'Clap',
    DrumLaneId.lowTom: 'LTom',
    DrumLaneId.highTom: 'HTom',
    DrumLaneId.crash: 'Crash',
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = StudioPalette.of(context);
    final measureTicks = ref.watch(
      songwriterProvider.select((p) => p.config.measureTicks),
    );
    final measure = measureTicks <= 0 ? 16 : measureTicks;
    // Rebuild on the pattern object itself (an edited pattern redraws) and
    // on the bar holding the column (the visible window), not per tick.
    ref.watch(
      playAlongDrumSequencerStateProvider.select(
        (s) => (s.pattern, s.column == null ? null : s.column! ~/ measure),
      ),
    );
    final state = ref.read(playAlongDrumSequencerStateProvider);
    final pattern = state.pattern;
    if (pattern == null || pattern.lengthTicks <= 0) {
      return SizedBox(
        key: const Key('playAlongDrumEmpty'),
        height: height,
        child: Center(
          child: Text(
            'No beats here',
            style: TextStyle(color: palette.textMuted, fontSize: 13),
          ),
        ),
      );
    }
    final beatTicks = ref.watch(
      songwriterProvider.select((p) => p.config.ticksPerBeat),
    );
    const labelWidth = 44.0;
    const gap = 2.0;
    const headerHeight = 16.0;
    final rows = pattern.lanes.isEmpty ? 1 : pattern.lanes.length;
    // The scene grows to keep every lane readable; the panel's height is a
    // preference, not airmail for the grid to overflow.
    final sceneHeight = math.max(height, headerHeight + rows * (12 + gap));
    final cell = (((sceneHeight - headerHeight) / rows) - gap).clamp(
      8.0,
      palette.isStudio ? 40.0 : 24.0,
    );
    final column = state.column;
    final windowStart = column == null ? 0 : (column ~/ measure) * measure;
    final windowEnd = math.min(windowStart + measure, pattern.lengthTicks);
    final visibleSteps = math.max(0, windowEnd - windowStart);
    return SizedBox(
      key: const Key('playAlongDrumSequencer'),
      height: palette.isStudio
          ? headerHeight + rows * (cell + gap)
          : sceneHeight,
      child: LayoutBuilder(
        builder: (context, constraints) {
          // One bar, sized to the available width (capped steps, centered
          // when there is room to spare): every step of the bar is on
          // screen, with no hidden horizontal scroll.
          final pitch = visibleSteps <= 0
              ? 0.0
              : math.min(
                  44.0,
                  (constraints.maxWidth - labelWidth) / visibleSteps,
                );
          final cellWidth = math.max(0.0, pitch - gap);
          final totalWidth = labelWidth + visibleSteps * pitch;
          return Align(
            alignment: Alignment.center,
            child: SizedBox(
              width: totalWidth,
              height: sceneHeight,
              child: Stack(
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        height: headerHeight,
                        child: Row(
                          children: [
                            const SizedBox(width: labelWidth),
                            for (var i = 0; i < visibleSteps; i++) ...[
                              if (i > 0) const SizedBox(width: gap),
                              SizedBox(
                                width: cellWidth,
                                child:
                                    beatTicks > 0 &&
                                        (windowStart + i) % beatTicks == 0
                                    ? FittedBox(
                                        fit: BoxFit.scaleDown,
                                        child: Text(
                                          '${(palette.isStudio ? i : windowStart + i) ~/ beatTicks + 1}',
                                          style: TextStyle(
                                            color: palette.textMuted,
                                            fontSize: 10,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      )
                                    : null,
                              ),
                            ],
                          ],
                        ),
                      ),
                      for (final lane in pattern.lanes)
                        SizedBox(
                          height: cell + gap,
                          child: Row(
                            children: [
                              SizedBox(
                                width: labelWidth,
                                child: Text(
                                  _shortLaneLabels[lane.laneId] ??
                                      lane.laneId.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: palette.textSecondary,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              for (var i = 0; i < visibleSteps; i++) ...[
                                if (i > 0) const SizedBox(width: gap),
                                () {
                                  final t = windowStart + i;
                                  final active = lane.activeTicks.contains(t);
                                  final downbeat =
                                      beatTicks > 0 && t % beatTicks == 0;
                                  return Semantics(
                                    label:
                                        '${lane.laneId.name} step ${t + 1}'
                                        '${active ? ', on' : ''}',
                                    toggled: active,
                                    child: Container(
                                      width: cellWidth,
                                      height: cell,
                                      decoration: BoxDecoration(
                                        color: active
                                            ? palette.teal.withValues(
                                                alpha: 0.9,
                                              )
                                            : Colors.white.withValues(
                                                alpha: downbeat ? 0.08 : 0.04,
                                              ),
                                        borderRadius: BorderRadius.circular(3),
                                        border: Border.all(
                                          color: active
                                              ? palette.teal
                                              : palette.glassBorder,
                                        ),
                                      ),
                                    ),
                                  );
                                }(),
                              ],
                            ],
                          ),
                        ),
                    ],
                  ),
                  _DrumColumnOverlay(
                    labelWidth: labelWidth,
                    cellWidth: cellWidth,
                    gap: gap,
                    windowStart: windowStart,
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

/// The sequencer's current column, isolated like the Piano roll playhead:
/// only this overlay rebuilds as the column advances.
class _DrumColumnOverlay extends ConsumerWidget {
  const _DrumColumnOverlay({
    required this.labelWidth,
    required this.cellWidth,
    required this.gap,
    required this.windowStart,
  });

  final double labelWidth;
  final double cellWidth;
  final double gap;

  /// First pattern tick of the visible bar window.
  final int windowStart;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = StudioPalette.of(context);
    final column = ref.watch(
      playAlongDrumSequencerStateProvider.select((s) => s.column),
    );
    if (column == null) return const SizedBox.shrink();
    return Positioned(
      left: labelWidth + (column - windowStart) * (cellWidth + gap) - gap / 2,
      top: 0,
      bottom: 0,
      width: cellWidth + gap,
      child: IgnorePointer(
        child: RepaintBoundary(
          child: Container(
            key: const Key('playAlongDrumColumn'),
            decoration: BoxDecoration(
              color: palette.sky.withValues(alpha: 0.16),
              border: Border(
                left: BorderSide(color: palette.sky, width: 1.5),
                right: BorderSide(color: palette.sky, width: 1.5),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Shared trigger for every play-along menu (tempo, Lane, View, loop
/// zone): text only — a small sky icon, the current value in the
/// foreground and a small muted chevron — with no surface, border or
/// radius around it. The 44px minimum height is hit area only (padding),
/// so the row reads like the surrounding text controls. Press feedback is
/// deliberately the PopupMenuButton's own InkWell ripple, bounded to this
/// text row (square-clipped, sound/haptics off via `enableFeedback`) —
/// the most discreet feedback that is reliable without capturing a
/// NoSplash theme into the menu route (which would also silence the menu
/// items' own feedback); this widget only draws.
class _PlayAlongTrigger extends StatelessWidget {
  const _PlayAlongTrigger({
    required this.icon,
    required this.value,
    required this.semanticsLabel,
    this.detail,
    this.valueKey,
  });

  final IconData icon;
  final String value;

  /// A second, smaller line.
  final String? detail;
  final String semanticsLabel;
  final Key? valueKey;

  @override
  Widget build(BuildContext context) {
    final palette = StudioPalette.of(context);
    return Semantics(
      button: true,
      label: semanticsLabel,
      excludeSemantics: true,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 16, color: palette.sky),
              const SizedBox(width: 4),
              Flexible(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      value,
                      key: valueKey,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: palette.textPrimary,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (detail != null)
                      Text(
                        detail!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: palette.textMuted,
                          fontSize: 11,
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 2),
              Icon(Icons.arrow_drop_down, size: 16, color: palette.textMuted),
            ],
          ),
        ),
      ),
    );
  }
}

/// A menu item label with the current choice checked and accented; the
/// 24px gutter keeps unmarked labels aligned with marked ones.
Widget _checkedMenuLabel(
  StudioPalette palette,
  String label, {
  required bool current,
}) => Row(
  mainAxisSize: MainAxisSize.min,
  children: [
    SizedBox(
      width: 24,
      child: current ? Icon(Icons.check, size: 16, color: palette.sky) : null,
    ),
    Flexible(
      child: Text(
        label,
        overflow: TextOverflow.ellipsis,
        style: current
            ? TextStyle(color: palette.sky, fontWeight: FontWeight.w600)
            : null,
      ),
    ),
  ],
);

/// The preset [percent] steps to in [direction] (-1/+1), or null at the
/// clamp ends. Works off-preset too: the nearest preset in that direction.
int? _steppedTempo(int percent, int direction) {
  int? best;
  for (final choice in _tempoChoices) {
    if (direction < 0 && choice < percent) best = choice;
    if (direction > 0 && choice > percent) return choice;
  }
  return best;
}

/// Practice tempo as a −/value/+ stepper in the toggles' own bordered
/// language (44px, radius 8, glass/sky border by selected state). Steps
/// through [_tempoChoices] via the same live `setTempoPercent`; at the
/// clamp ends the outward button is disabled. Key `practiceTempo` sits on
/// the box; the buttons carry `practiceTempoMinus`/`practiceTempoPlus`.
class _PracticeTempoStepper extends StatelessWidget {
  const _PracticeTempoStepper({
    required this.percent,
    required this.onChanged,
    this.flow = false,
  });

  final int percent;
  final ValueChanged<int> onChanged;
  final bool flow;

  @override
  Widget build(BuildContext context) {
    final palette = StudioPalette.of(context);
    final selected = percent < kPracticeTempoMaxPercent;
    final minusTarget = _steppedTempo(percent, -1);
    final plusTarget = _steppedTempo(percent, 1);

    Widget segment({
      required Key key,
      required IconData icon,
      required int? target,
      required String semanticsLabel,
      required BorderRadius borderRadius,
    }) {
      final enabled = target != null;
      return Expanded(
        child: Semantics(
          button: true,
          enabled: enabled,
          label: semanticsLabel,
          onTap: enabled ? () => onChanged(target) : null,
          excludeSemantics: true,
          child: InkWell(
            key: key,
            borderRadius: borderRadius,
            onTap: enabled ? () => onChanged(target) : null,
            child: SizedBox(
              height: 44,
              child: Center(
                child: Icon(
                  icon,
                  size: 18,
                  color: enabled
                      ? (selected ? palette.sky : palette.textPrimary)
                      : palette.textMuted,
                ),
              ),
            ),
          ),
        ),
      );
    }

    final divider = Container(width: 1, height: 28, color: palette.glassBorder);
    return Tooltip(
      message: 'Practice tempo — applies live while playing',
      child: Container(
        key: const Key('practiceTempo'),
        height: flow ? 46 : 44,
        decoration: BoxDecoration(
          color: selected ? palette.sky.withValues(alpha: 0.14) : null,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: selected ? palette.sky : palette.glassBorder,
          ),
        ),
        child: Row(
          children: [
            segment(
              key: const Key('practiceTempoMinus'),
              icon: Icons.remove,
              target: minusTarget,
              semanticsLabel: 'Decrease practice tempo',
              borderRadius: const BorderRadius.only(
                topLeft: Radius.circular(8),
                bottomLeft: Radius.circular(8),
              ),
            ),
            if (!flow) divider,
            Expanded(
              child: Center(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    '$percent%',
                    style: TextStyle(
                      color: selected ? palette.sky : palette.textPrimary,
                      fontSize: 13,
                      fontWeight: flow ? FontWeight.w700 : FontWeight.w600,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ),
            ),
            if (!flow) divider,
            segment(
              key: const Key('practiceTempoPlus'),
              icon: Icons.add,
              target: plusTarget,
              semanticsLabel: 'Increase practice tempo',
              borderRadius: const BorderRadius.only(
                topRight: Radius.circular(8),
                bottomRight: Radius.circular(8),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Count-in, practice tempo stepper, section loop and chord mute, each
/// 44px tall; the stepper takes a double share of the row width.
class PracticeControls extends ConsumerWidget {
  const PracticeControls({super.key}) : _flow = false;
  const PracticeControls._flow() : _flow = true;

  final bool _flow;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final practice = ref.watch(songwriterPracticeProvider);
    final notifier = ref.read(songwriterPracticeProvider.notifier);
    final controls = <Widget>[
      _PracticeToggle(
        flow: _flow,
        toggleKey: const Key('practiceCountIn'),
        icon: Icons.timer_outlined,
        label: 'Count-in',
        tooltip:
            'One bar of clicks before the music starts — from the next Play',
        selected: practice.countIn,
        onTap: () => notifier.setCountIn(!practice.countIn),
      ),
      _PracticeTempoStepper(
        flow: _flow,
        percent: practice.tempoPercent,
        onChanged: notifier.setTempoPercent,
      ),
      _PracticeToggle(
        flow: _flow,
        toggleKey: const Key('practiceLoop'),
        icon: Icons.repeat,
        label: 'Loop',
        tooltip:
            'Repeat the loop zone — applies live from the next zone boundary',
        semanticsLabel: 'Loop section',
        selected: practice.loopSection,
        onTap: () => notifier.setLoopSection(!practice.loopSection),
      ),
      if (ref.watch(
        songwriterProvider.select(
          (project) => project.sections.any(
            (section) => section.lanes.any(
              (lane) =>
                  lane.kind == SongLaneKind.harmony ||
                  lane.kind == SongLaneKind.save ||
                  lane.kind == SongLaneKind.guitarStrum,
            ),
          ),
        ),
      ))
        _PracticeToggle(
          flow: _flow,
          toggleKey: const Key('practiceMuteChords'),
          icon: Icons.music_off_outlined,
          label: 'Mute',
          tooltip:
              'Silence the chord tracks, with their rhythms — applies live; '
              'notes, drums and audio keep playing',
          semanticsLabel: 'Mute chords',
          selected: practice.muteChords,
          onTap: () => notifier.setMuteChords(!practice.muteChords),
        ),
    ];
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LayoutBuilder(
          builder: (context, bounds) {
            final compact = _flow && bounds.maxWidth < controls.length * 110;
            return Row(
              key: const Key('practiceControlsRow'),
              children: [
                for (var i = 0; i < controls.length; i++) ...[
                  if (i > 0) const SizedBox(width: 6),
                  if (i == 1 && compact)
                    SizedBox(width: 134, child: controls[i])
                  else
                    Expanded(
                      flex: i == 1 ? (_flow ? 16 : 20) : 10,
                      child: controls[i],
                    ),
                ],
              ],
            );
          },
        ),
        if (!_flow && practice.loopSection) ...[
          const SizedBox(height: 8),
          const PlayAlongLoopZoneSelector(),
        ],
      ],
    );
  }
}

/// Picks the section the loop repeats (or the whole song), shown under the
/// practice toggles while loop is on. The menu lists every section of the
/// expanded timeline with its bar range — the visual zone selection — and
/// the trigger names the effective zone for the playhead's occurrence.
/// Session-only; valid for every followed lane and source timeline.
class PlayAlongLoopZoneSelector extends ConsumerWidget {
  const PlayAlongLoopZoneSelector({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final practice = ref.watch(songwriterPracticeProvider);
    final sections = ref.watch(songwriterProvider.select((p) => p.sections));
    final measureTicks = ref.watch(
      songwriterProvider.select((p) => p.config.measureTicks),
    );
    final bar = ref.watch(
      playAlongTickProvider.select(
        (tick) => measureTicks <= 0 ? 0 : tick ~/ measureTicks,
      ),
    );
    final options = practiceLoopZoneOptions(sections);
    final totalBars = flattenedBarCount(sections);
    final wholeSong = totalBars > 0
        ? 'Whole song (bars 1–$totalBars)'
        : 'Whole song';
    final chosen = options
        .where((o) => o.sectionId == practice.loopSectionId)
        .firstOrNull;
    final String value;
    if (chosen == null) {
      value = 'Loop: $wholeSong';
    } else {
      final zone = resolvePracticeLoopZone(
        sections,
        sectionId: chosen.sectionId,
        atTick: bar * measureTicks,
        measureTicks: measureTicks,
      );
      final startBar = measureTicks > 0
          ? zone.startTick ~/ measureTicks
          : chosen.startBar;
      final endBar = measureTicks > 0
          ? zone.endTick ~/ measureTicks
          : chosen.endBar;
      value = 'Loop: ${chosen.label} (bars ${startBar + 1}–$endBar)';
    }
    return PopupMenuButton<String?>(
      key: const Key('practiceLoopSection'),
      enableFeedback: false,
      borderRadius: BorderRadius.zero,
      tooltip: '$value — applies from the next zone boundary',
      initialValue: practice.loopSectionId,
      onSelected: (sectionId) {
        final notifier = ref.read(songwriterPracticeProvider.notifier);
        notifier
          ..setLoopSectionId(sectionId)
          ..setLoopSection(true);
      },
      itemBuilder: (context) {
        final palette = StudioPalette.of(context);
        return [
          PopupMenuItem<String?>(
            key: const Key('practiceLoopSection_all'),
            value: null,
            child: _checkedMenuLabel(
              palette,
              wholeSong,
              current: practice.loopSectionId == null,
            ),
          ),
          for (final option in options)
            PopupMenuItem<String?>(
              key: Key('practiceLoopSection_${option.sectionId}'),
              value: option.sectionId,
              child: _checkedMenuLabel(
                palette,
                '${option.label} (${option.rangeLabel})',
                current: option.sectionId == practice.loopSectionId,
              ),
            ),
        ];
      },
      child: _PlayAlongTrigger(
        icon: Icons.repeat,
        value: value,
        semanticsLabel: 'Loop zone: $value',
      ),
    );
  }
}

/// A rectangular 44px toggle: an icon and a short label, filled with the
/// accent while on. Without [onTap] it only draws, for a menu button around it.
class _PracticeToggle extends StatelessWidget {
  const _PracticeToggle({
    this.flow = false,
    this.toggleKey,
    required this.icon,
    required this.label,
    required this.selected,
    this.tooltip,
    this.semanticsLabel,
    this.onTap,
  });

  final Key? toggleKey;
  final bool flow;
  final IconData icon;
  final String label;
  final bool selected;
  final String? tooltip;
  final String? semanticsLabel;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final palette = StudioPalette.of(context);
    final color = selected ? palette.sky : palette.textSecondary;
    final body = Container(
      height: flow ? 46 : 44,
      padding: EdgeInsets.symmetric(horizontal: flow ? 3 : 8),
      decoration: BoxDecoration(
        color: selected
            ? (flow ? palette.sky : palette.sky.withValues(alpha: 0.14))
            : null,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: selected ? palette.sky : palette.glassBorder),
      ),
      alignment: Alignment.center,
      child: flow
          ? LayoutBuilder(
              builder: (context, bounds) {
                final ink = selected ? palette.onAccent : palette.textPrimary;
                final text = MediaQuery.textScalerOf(context).scale(13);
                if (bounds.maxWidth < text * label.length * .55) {
                  return Icon(icon, size: 20, color: ink);
                }
                return FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    label,
                    style: TextStyle(
                      color: ink,
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                );
              },
            )
          : FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: 18, color: color),
                  const SizedBox(width: 6),
                  Text(
                    label,
                    style: TextStyle(
                      color: selected ? palette.sky : palette.textPrimary,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ),
    );
    final semantics = Semantics(
      button: true,
      toggled: onTap == null ? null : selected,
      label: semanticsLabel ?? label,
      onTap: onTap,
      excludeSemantics: true,
      child: onTap == null
          ? body
          : InkWell(
              key: toggleKey,
              onTap: onTap,
              borderRadius: BorderRadius.circular(8),
              child: body,
            ),
    );
    return tooltip == null
        ? semantics
        : Tooltip(message: tooltip!, child: semantics);
  }
}

/// Picks the track play along follows. Sections without it stay empty.
class PlayAlongLaneSelector extends ConsumerWidget {
  const PlayAlongLaneSelector({super.key}) : _flow = false;
  const PlayAlongLaneSelector._flow() : _flow = true;

  final bool _flow;

  static String _said(PlayAlongFollowOption option) =>
      '${option.label}, ${option.detail}';

  static IconData _icon(PlayAlongFollowOption option) =>
      trackIcon(option.kind, option.instrument);

  /// A track in a menu: its icon, its name and what it is.
  static Widget _menuRow(
    StudioPalette palette,
    PlayAlongFollowOption option, {
    required bool current,
  }) => Row(
    children: [
      Icon(
        _icon(option),
        size: 20,
        color: current ? palette.sky : palette.textSecondary,
      ),
      const SizedBox(width: 12),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              option.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: current
                  ? TextStyle(color: palette.sky, fontWeight: FontWeight.w600)
                  : null,
            ),
            Text(
              option.detail,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: palette.textMuted, fontSize: 12),
            ),
          ],
        ),
      ),
      const SizedBox(width: 8),
      SizedBox(
        width: 18,
        child: current ? Icon(Icons.check, size: 18, color: palette.sky) : null,
      ),
    ],
  );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final options = ref.watch(playAlongFollowOptionsProvider);
    final current = ref.watch(playAlongFollowedOptionProvider);
    if (current == null) return const SizedBox.shrink();
    final follow = ref.read(songwriterPracticeProvider.notifier).followTrack;

    // On a large arrangement reserve a slot for the active track so
    // choosing a part from More never leaves its name out of sight.
    if (_flow) {
      final palette = StudioPalette.of(context);
      final visible = options.length <= 4 ? options : options.take(3).toList();
      if (!visible.contains(current)) visible.last = current;
      return Row(
        key: const Key('playAlongLane'),
        spacing: 6,
        children: [
          for (final option in visible)
            Expanded(
              flex: option.label.length.clamp(7, 11),
              child: Semantics(
                selected: option == current,
                child: Tooltip(
                  message: _said(option),
                  child: FilledButton(
                    key: Key(
                      'playAlongLane_${option.kind.name}_${option.index}',
                    ),
                    style: FilledButton.styleFrom(
                      backgroundColor: option == current
                          ? palette.sky
                          : palette.surface,
                      foregroundColor: option == current
                          ? palette.onAccent
                          : palette.textPrimary,
                      textStyle: TextStyle(
                        fontFamily: palette.fontFamily,
                        fontSize: MediaQuery.sizeOf(context).width >= 900
                            ? 16
                            : 13,
                        fontWeight: FontWeight.w700,
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 5,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(7),
                      ),
                    ),
                    onPressed: () => follow(option),
                    child: _FlowTrack(
                      option: option,
                      icon: _icon(option),
                      labelKey: option == current
                          ? const Key('playAlongLaneLabel')
                          : null,
                    ),
                  ),
                ),
              ),
            ),
          if (visible.length < options.length)
            PopupMenuButton<PlayAlongFollowOption>(
              tooltip: 'More tracks',
              icon: const Icon(Icons.more_horiz),
              onSelected: follow,
              itemBuilder: (_) => [
                for (final option in options)
                  if (!visible.contains(option))
                    PopupMenuItem(
                      key: Key(
                        'playAlongLane_${option.kind.name}_${option.index}',
                      ),
                      value: option,
                      child: _menuRow(palette, option, current: false),
                    ),
              ],
            ),
        ],
      );
    }
    return PopupMenuButton<PlayAlongFollowOption>(
      key: const Key('playAlongLane'),
      enableFeedback: false,
      borderRadius: BorderRadius.zero,
      tooltip: 'Track to play along with',
      initialValue: current,
      onSelected: follow,
      itemBuilder: (context) {
        final menuPalette = StudioPalette.of(context);
        return [
          for (final option in options)
            PopupMenuItem(
              key: Key('playAlongLane_${option.kind.name}_${option.index}'),
              value: option,
              child: _menuRow(menuPalette, option, current: option == current),
            ),
        ];
      },
      child: _PlayAlongTrigger(
        icon: _icon(current),
        value: current.label,
        detail: current.detail,
        valueKey: const Key('playAlongLaneLabel'),
        semanticsLabel: 'Track to play along with: ${_said(current)}',
      ),
    );
  }
}

/// A track on its button: the icon beside the name where there is room for
/// both, and what it is under them.
class _FlowTrack extends StatelessWidget {
  const _FlowTrack({required this.option, required this.icon, this.labelKey});

  final PlayAlongFollowOption option;
  final IconData icon;
  final Key? labelKey;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (constraints.maxWidth >= 90) ...[
              Icon(icon, size: 16),
              const SizedBox(width: 5),
            ],
            Flexible(
              child: Text(
                option.label,
                key: labelKey,
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
        Text(
          option.detail,
          textAlign: TextAlign.center,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w500),
        ),
      ],
    ),
  );
}

/// Picks the view of the followed lane: Piano, Fretboard or Piano roll
/// for a Melody lane. Absent for the fixed views (chords and the Drum
/// sequencer, which has a single view). Session-only.
class PlayAlongViewSelector extends ConsumerWidget {
  const PlayAlongViewSelector({super.key}) : _flow = false;
  const PlayAlongViewSelector._flow() : _flow = true;

  final bool _flow;

  static String _label(PlayAlongView view) => switch (view) {
    PlayAlongView.piano => 'Piano',
    PlayAlongView.fretboard => 'Fretboard',
    PlayAlongView.pianoRoll => 'Piano roll',
    PlayAlongView.sequencer => 'Sequencer',
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final kind =
        ref.watch(playAlongEffectiveKindProvider) ?? SongLaneKind.harmony;
    final views = playAlongViewsForKind(kind);
    if (views.length < 2) return const SizedBox.shrink();
    final current = ref.watch(playAlongEffectiveViewProvider);
    return PopupMenuButton<PlayAlongView>(
      key: const Key('playAlongView'),
      enableFeedback: false,
      borderRadius: BorderRadius.zero,
      tooltip: 'View',
      initialValue: current,
      onSelected: ref.read(songwriterPracticeProvider.notifier).setFollowedView,
      itemBuilder: (context) {
        final menuPalette = StudioPalette.of(context);
        return [
          for (final view in views)
            PopupMenuItem(
              key: Key('playAlongView_${view.name}'),
              value: view,
              child: _checkedMenuLabel(
                menuPalette,
                _label(view),
                current: view == current,
              ),
            ),
        ];
      },
      child: _flow
          ? ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 44),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: Text(
                      'View: ${_label(current)}',
                      key: const Key('playAlongViewLabel'),
                      textAlign: TextAlign.end,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: StudioPalette.of(context).sky,
                        decoration: TextDecoration.underline,
                        decorationColor: StudioPalette.of(context).sky,
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  Icon(
                    Icons.swap_horiz,
                    size: 18,
                    color: StudioPalette.of(context).sky,
                  ),
                ],
              ),
            )
          : _PlayAlongTrigger(
              icon: Icons.visibility,
              value: 'View · ${_label(current)}',
              valueKey: const Key('playAlongViewLabel'),
              semanticsLabel: 'View: ${_label(current)}',
            ),
    );
  }
}
