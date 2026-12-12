/// Play-along: while Writer plays, the chord sounding now and the next one,
/// drawn on the Harmony lane's instrument, with practice options. A panel
/// under the Writer header and a full-screen view on demand share one body.
library;

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/arrangement_content.dart';
import '../../models/harmony_lane_instrument.dart';
import '../../models/songwriter.dart';
import '../../schema/rules/songwriter_play_along_notes_rules.dart';
import '../../schema/rules/songwriter_play_along_rules.dart';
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
import '../fretboard/fretboard.dart';
import '../piano/piano_keyboard.dart';
import 'songwriter_chord_preview.dart';
import 'songwriter_split_bar.dart';

/// Practice tempos offered, in percent of the project tempo.
const _tempoChoices = [50, 60, 70, 75, 80, 90, 100];

/// The lanes play along can follow, by kind and position; a choice appears
/// only when there is more than one.
final playAlongFollowOptionsProvider = Provider<List<PlayAlongFollowOption>>((
  ref,
) {
  final sections = ref.watch(songwriterProvider.select((p) => p.sections));
  return playAlongFollowOptions(
    sections,
    defaultInstrument: ref
        .read(songwriterProvider.notifier)
        .projectDefaultHarmonyInstrumentForSelectedProject,
  );
});

/// The lane kind actually followed: the stored session kind when the
/// project has such a lane, otherwise the first available kind (Melody,
/// Drum, Harmony, Guitar Strum). The stored choice is never rewritten.
final playAlongEffectiveKindProvider = Provider<SongLaneKind?>((ref) {
  final sections = ref.watch(songwriterProvider.select((p) => p.sections));
  final stored = ref.watch(
    songwriterPracticeProvider.select((p) => p.followedLaneKind),
  );
  return effectivePlayAlongKind(
    sections,
    stored,
    defaultInstrument: ref
        .read(songwriterProvider.notifier)
        .projectDefaultHarmonyInstrumentForSelectedProject,
  );
});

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

/// The song's chords in playback order, rebuilt when the arrangement
/// changes: the followed Harmony lane's chords, or its anchor's chords
/// when a Guitar Strum lane is followed. Empty for Melody and Drum lanes,
/// whose scenes draw notes and hits instead.
final playAlongTimelineProvider = Provider<List<PlayAlongChord>>((ref) {
  final sections = ref.watch(songwriterProvider.select((p) => p.sections));
  final measureTicks = ref.watch(
    songwriterProvider.select((p) => p.config.measureTicks),
  );
  final laneIndex = ref.watch(
    songwriterPracticeProvider.select((p) => p.followedLaneIndex),
  );
  final kind = ref.watch(playAlongEffectiveKindProvider);
  return switch (kind) {
    SongLaneKind.harmony => playAlongTimeline(
      sections,
      measureTicks: measureTicks,
      harmonyLaneIndex: laneIndex,
    ),
    SongLaneKind.guitarStrum => playAlongStrumTimeline(
      sections,
      measureTicks: measureTicks,
      defaultInstrument: ref
          .read(songwriterProvider.notifier)
          .projectDefaultHarmonyInstrumentForSelectedProject,
      strumLaneIndex: laneIndex,
    ),
    _ => const [],
  };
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
  final kind = ref.watch(playAlongEffectiveKindProvider);
  final laneIndex = ref.watch(
    songwriterPracticeProvider.select((p) => p.followedLaneIndex),
  );
  if (kind != SongLaneKind.melody) return const [];
  return playAlongMelodyNotes(project, laneIndex: laneIndex);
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
          for (final note in notes) '${note.noteId}@${note.startTick}',
        ].join(','),
      );
    });

/// The fitting of the sounding Melody notes on the current fretboard and
/// the transposition wording for that sounding set alone: folded by
/// octaves are counted per shift (e.g. `2 note −1 ottava, 1 nota +1 ottava`
/// in the panel's language), never over the whole pattern.
final playAlongFittedNotesProvider =
    Provider<
      ({List<FittedFretboardNote> fitted, String signature, String? transposed})
    >((ref) {
      final sounding = ref.watch(playAlongSoundingNotesProvider);
      final project = ref.watch(songwriterProvider);
      final fretboard = ref.watch(fretboardProvider);
      final byPattern = <String, List<PlayAlongNote>>{};
      for (final note in sounding.notes) {
        (byPattern[note.patternId] ??= []).add(note);
      }
      final fitted = <FittedFretboardNote>[];
      for (final entry in byPattern.entries) {
        final pattern = project.melodyPatterns
            .where((candidate) => candidate.id == entry.key)
            .firstOrNull;
        if (pattern == null) continue;
        final all = fitFretboardPositions(
          pattern: pattern,
          savedPositions:
              project
                  .melodyPerformancesByPatternId[entry.key]
                  ?.fretboardPositionsByNoteId ??
              const {},
          state: fretboard,
        );
        final byId = {for (final note in all) note.noteId: note};
        for (final note in entry.value) {
          final match = byId[note.noteId];
          if (match != null) fitted.add(match);
        }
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
                  final noun = count == 1 ? 'nota' : 'note';
                  final unit = octaves.abs() == 1 ? 'ottava' : 'ottave';
                  final signed = octaves > 0 ? '+$octaves' : '$octaves';
                  return '$count $noun $signed $unit';
                }(),
            ].join(', ');
      return (
        fitted: fitted,
        signature:
            '${sounding.signature}|${fretboard.currentTuning}'
            '|${fretboard.capo}|${fretboard.numFrets}',
        transposed: transposed,
      );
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
/// notes in the current section pass, padded by two semitones. Stable for
/// the whole pass because it derives from the pass, not from the tick, and
/// never written to the global Piano range.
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
  return (start: (low - 2).clamp(0, 127), end: (high + 2).clamp(0, 127));
});

/// The Piano roll window: four bars around the current bar, quantized to
/// whole bars so the notes layer repaints per bar while the playhead (a
/// separate painter) follows the tick.
final playAlongRollWindowProvider = Provider<({int start, int end})>((ref) {
  final measureTicks = ref.watch(
    songwriterProvider.select((p) => p.config.measureTicks),
  );
  final tick = ref.watch(playAlongTickProvider);
  final measure = measureTicks <= 0 ? 16 : measureTicks;
  final bar = tick < 0 ? 0 : tick ~/ measure;
  final start = math.max(0, bar - 2) * measure;
  return (start: start, end: start + 4 * measure);
});

/// The Drum pattern of the block holding the play-along tick in the
/// followed Drum lane and its modulo column; null outside every block.
final playAlongDrumSequencerStateProvider =
    Provider<({DrumPattern? pattern, int? column})>((ref) {
      final project = ref.watch(songwriterProvider);
      final kind = ref.watch(playAlongEffectiveKindProvider);
      final laneIndex = ref.watch(
        songwriterPracticeProvider.select((p) => p.followedLaneIndex),
      );
      final tick = ref.watch(playAlongTickProvider);
      if (kind != SongLaneKind.drum) return (pattern: null, column: null);
      final at = playAlongDrumSequencerAt(project, tick, laneIndex: laneIndex);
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
    final fixed = wide ? 40 + text.scale(80) : 80 + text.scale(96);
    final current = (screen.height * (wide ? 0.45 : 0.38) - fixed).clamp(
      56.0,
      132.0,
    );
    final inset = wide ? 24.0 : 16.0;
    final chooseLane = ref.watch(playAlongFollowOptionsProvider).length > 1;
    final effectiveKind = ref.watch(playAlongEffectiveKindProvider);
    final chooseView =
        playAlongViewsForKind(effectiveKind ?? SongLaneKind.harmony).length > 1;
    // The lane and view selectors sit in the title row only when the row
    // has room for them beside the practice controls; otherwise they get
    // their own row under the title, at every width.
    final selectorsInTitle = screen.width >= 1100;
    final selectorsRow = Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        if (chooseLane) const PlayAlongLaneSelector(),
        if (chooseView) const PlayAlongViewSelector(),
      ],
    );
    return Container(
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
                      child: const PracticeControls(),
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
                onPressed: () => showPlayAlongFullScreen(context),
              ),
              IconButton(
                key: const Key('playAlongClose'),
                tooltip: 'Close play along',
                icon: const Icon(Icons.close),
                onPressed: () => ref
                    .read(songwriterPracticeProvider.notifier)
                    .setOpen(false),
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
            const Padding(
              padding: EdgeInsets.only(right: 8),
              child: PracticeControls(),
            ),
          ],
        ],
      ),
    );
  }
}

/// Opens play-along full screen; closing it keeps playback running.
Future<void> showPlayAlongFullScreen(BuildContext context) =>
    showStudioDialog<void>(
      context: context,
      builder: (context) => const Dialog.fullscreen(
        key: Key('playAlongFullScreenView'),
        child: _PlayAlongFullScreen(),
      ),
    );

class _PlayAlongFullScreen extends ConsumerWidget {
  const _PlayAlongFullScreen();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = StudioPalette.of(context);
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
        playAlongViewsForKind(
          ref.watch(playAlongEffectiveKindProvider) ?? SongLaneKind.harmony,
        ).length >
        1;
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
                  IconButton(
                    key: const Key('playAlongFullScreenClose'),
                    tooltip: 'Exit full screen',
                    icon: const Icon(Icons.fullscreen_exit),
                    onPressed: () => Navigator.of(context).pop(),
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
                    ? const Row(
                        children: [
                          SizedBox(width: 180, child: _PlayButton()),
                          SizedBox(width: 16),
                          Expanded(child: PracticeControls()),
                        ],
                      )
                    : const Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          PracticeControls(),
                          SizedBox(height: 10),
                          _PlayButton(),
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

/// Starts the Writer from the parked start, or stops it.
class _PlayButton extends ConsumerWidget {
  const _PlayButton();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final playing = ref.watch(
      songwriterPlaybackProvider.select(
        (p) => p.status == SongwriterPlaybackStatus.playing,
      ),
    );
    return SizedBox(
      height: 52,
      child: FilledButton.icon(
        key: const Key('playAlongPlay'),
        style: FilledButton.styleFrom(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
          textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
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
        icon: Icon(
          playing ? Icons.stop_rounded : Icons.play_arrow_rounded,
          size: 28,
        ),
        label: Text(playing ? 'Stop' : 'Play'),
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
    return LayoutBuilder(
      builder: (context, constraints) {
        if (scenesNotes) {
          return _PlayAlongBody(
            sceneHeight: constraints.maxHeight,
            chordBody: const SizedBox.shrink(),
          );
        }
        // Label rows grow with the text size; padding and the strip do not.
        final text = MediaQuery.textScalerOf(context);
        final stacked = constraints.maxHeight > constraints.maxWidth;
        if (stacked) {
          // Room for both tiles' padding and label rows, the beat strip and
          // the gap between the tiles.
          final room = (constraints.maxHeight - 72 - text.scale(118)).clamp(
            60.0,
            1200.0,
          );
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
        final besideHeight = (constraints.maxHeight - 22).clamp(40.0, 520.0);
        final beside = nowWidth >= besideHeight + 16 + 180;
        final height = beside
            ? besideHeight
            : (constraints.maxHeight - 40 - text.scale(70)).clamp(40.0, 520.0);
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
  const _PlayAlongTitle({this.large = false});

  final bool large;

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
/// instrument, with the beats of the bar under the current chord; a count-in
/// shows its beats over the current chord.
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
    final countIn = ref.watch(
      songwriterPlaybackProvider.select((p) => p.countInBeatsLeft),
    );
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
      overlay: countIn == null
          ? null
          : Container(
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
            ),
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

    return Semantics(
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
/// for the fixed Harmony/Guitar Strum Now/Next tiles. Choosing a scene
/// never changes what sounds.
class _PlayAlongBody extends ConsumerWidget {
  const _PlayAlongBody({required this.sceneHeight, required this.chordBody});

  final double sceneHeight;
  final Widget chordBody;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final kind = ref.watch(playAlongEffectiveKindProvider);
    final view = ref.watch(playAlongEffectiveViewProvider);
    if (kind == SongLaneKind.melody) {
      return switch (view) {
        PlayAlongView.fretboard => _FretboardScene(height: sceneHeight),
        PlayAlongView.pianoRoll => _PianoRollScene(height: sceneHeight),
        _ => _PianoScene(height: sceneHeight),
      };
    }
    if (kind == SongLaneKind.drum) {
      return _DrumScene(height: sceneHeight);
    }
    return chordBody;
  }
}

/// The Piano scene: the followed Melody lane's sounding notes on a
/// controlled keyboard over the local range of the current section pass.
/// Rebuilds when the sounding set (or its range) changes, not per tick.
class _PianoScene extends ConsumerWidget {
  const _PianoScene({required this.height});

  final double height;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(playAlongSoundingNotesProvider.select((s) => s.signature));
    final sounding = ref.read(playAlongSoundingNotesProvider);
    final range = ref.watch(playAlongPianoRangeProvider);
    return SizedBox(
      key: const Key('playAlongPianoScene'),
      height: height,
      child: LayoutBuilder(
        builder: (context, constraints) => FittedBox(
          fit: BoxFit.contain,
          alignment: Alignment.centerLeft,
          child: SizedBox(
            width: constraints.maxWidth,
            height: pianoKeyboardHeight,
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
    );
  }
}

/// The Fretboard scene: the sounding notes at their fitted positions, with
/// the octave transpositions of that sounding set named under the board.
class _FretboardScene extends ConsumerWidget {
  const _FretboardScene({required this.height});

  final double height;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(playAlongFittedNotesProvider.select((s) => s.signature));
    final state = ref.read(playAlongFittedNotesProvider);
    final palette = StudioPalette.of(context);
    return SizedBox(
      key: const Key('playAlongFretboardScene'),
      height: height,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (state.transposed != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text(
                state.transposed!,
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
            child: LayoutBuilder(
              builder: (context, constraints) => FittedBox(
                fit: BoxFit.contain,
                alignment: Alignment.centerLeft,
                child: SizedBox(
                  width: constraints.maxWidth,
                  height: fretboardBoardHeight,
                  child: GuitarFretboard(
                    hideToolbar: true,
                    palette: FretboardPalette.midnight,
                    controlledMode: true,
                    controlledNotes: [
                      for (final note in state.fitted)
                        FretboardOverlayNote(
                          midiNote: note.displayedMidiNote,
                          stringIndex: note.position.stringIndex,
                          fret: note.position.fret,
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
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
    final timeline = ref.read(playAlongMelodyTimelineProvider);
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
    required this.palette,
  });

  final List<PlayAlongNote> notes;
  final int windowStart;
  final int windowEnd;
  final int low;
  final int high;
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
  }

  @override
  bool shouldRepaint(covariant _PlayAlongRollPainter oldDelegate) =>
      oldDelegate.windowStart != windowStart ||
      oldDelegate.windowEnd != windowEnd ||
      oldDelegate.low != low ||
      oldDelegate.high != high ||
      oldDelegate.palette != palette ||
      !_sameRollNotes(oldDelegate.notes, notes);
}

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
  });

  final int windowStart;
  final int windowEnd;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tick = ref.watch(playAlongTickProvider);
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
    final x = fraction * size.width;
    final paint = Paint()
      ..color = palette.sky
      ..strokeWidth = 2;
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
/// longer than the pattern. Outside every followed-lane block it shows an
/// empty state; no cell tap changes anything.
class _DrumScene extends ConsumerWidget {
  const _DrumScene({required this.height});

  final double height;

  static const _laneLabels = <DrumLaneId, String>{
    DrumLaneId.kick: 'Kick',
    DrumLaneId.snare: 'Snare',
    DrumLaneId.closedHiHat: 'Closed HH',
    DrumLaneId.openHiHat: 'Open HH',
    DrumLaneId.clap: 'Clap',
    DrumLaneId.lowTom: 'Low Tom',
    DrumLaneId.highTom: 'High Tom',
    DrumLaneId.crash: 'Crash',
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = StudioPalette.of(context);
    ref.watch(playAlongDrumSequencerStateProvider.select((s) => s.pattern?.id));
    final pattern = ref.read(playAlongDrumSequencerStateProvider).pattern;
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
    const labelWidth = 76.0;
    const gap = 3.0;
    const headerHeight = 16.0;
    final rows = pattern.lanes.isEmpty ? 1 : pattern.lanes.length;
    // The scene grows to keep every lane readable; the panel's height is a
    // preference, not airmail for the grid to overflow.
    final sceneHeight = math.max(height, headerHeight + rows * (12 + gap));
    final cell = (((sceneHeight - headerHeight) / rows) - gap).clamp(8.0, 24.0);
    final cellWidth = math.max(cell, 14.0);
    final steps = pattern.lengthTicks;
    final totalWidth = labelWidth + steps * (cellWidth + gap);
    return SizedBox(
      key: const Key('playAlongDrumSequencer'),
      height: sceneHeight,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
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
                        for (var t = 0; t < steps; t++) ...[
                          if (t > 0) const SizedBox(width: gap),
                          SizedBox(
                            width: cellWidth,
                            child: beatTicks > 0 && t % beatTicks == 0
                                ? Center(
                                    child: Text(
                                      '${t ~/ beatTicks + 1}',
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
                              _laneLabels[lane.laneId] ?? lane.laneId.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: palette.textSecondary,
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          for (var t = 0; t < steps; t++) ...[
                            if (t > 0) const SizedBox(width: gap),
                            () {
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
                                        ? palette.teal.withValues(alpha: 0.9)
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
              ),
            ],
          ),
        ),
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
  });

  final double labelWidth;
  final double cellWidth;
  final double gap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = StudioPalette.of(context);
    final column = ref.watch(
      playAlongDrumSequencerStateProvider.select((s) => s.column),
    );
    if (column == null) return const SizedBox.shrink();
    return Positioned(
      left: labelWidth + column * (cellWidth + gap) - gap / 2,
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

/// Count-in, practice tempo, section loop and chord mute as four equal
/// toggles, each 44px tall.
class PracticeControls extends ConsumerWidget {
  const PracticeControls({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final practice = ref.watch(songwriterPracticeProvider);
    final notifier = ref.read(songwriterPracticeProvider.notifier);
    final controls = <Widget>[
      _PracticeToggle(
        toggleKey: const Key('practiceCountIn'),
        icon: Icons.timer_outlined,
        label: 'Count-in',
        tooltip: 'One bar of clicks before the music',
        selected: practice.countIn,
        onTap: () => notifier.setCountIn(!practice.countIn),
      ),
      PopupMenuButton<int>(
        key: const Key('practiceTempo'),
        tooltip: 'Practice tempo, from the next Play',
        initialValue: practice.tempoPercent,
        onSelected: notifier.setTempoPercent,
        itemBuilder: (context) => [
          for (final percent in _tempoChoices)
            PopupMenuItem(
              key: Key('practiceTempo_$percent'),
              value: percent,
              child: Text('$percent%'),
            ),
        ],
        child: _PracticeToggle(
          icon: Icons.speed,
          label: '${practice.tempoPercent}%',
          semanticsLabel: 'Practice tempo ${practice.tempoPercent}%',
          selected: practice.tempoPercent != kPracticeTempoMaxPercent,
          trailing: Icons.arrow_drop_down,
        ),
      ),
      _PracticeToggle(
        toggleKey: const Key('practiceLoop'),
        icon: Icons.repeat,
        label: 'Loop',
        tooltip: 'Repeat the section being played',
        semanticsLabel: 'Loop section',
        selected: practice.loopSection,
        onTap: () => notifier.setLoopSection(!practice.loopSection),
      ),
      _PracticeToggle(
        toggleKey: const Key('practiceMuteChords'),
        icon: Icons.music_off_outlined,
        label: 'Mute',
        tooltip: 'Silence Harmony, Voicing and Guitar Strum lanes',
        semanticsLabel: 'Mute chords',
        selected: practice.muteChords,
        onTap: () => notifier.setMuteChords(!practice.muteChords),
      ),
    ];
    return Row(
      key: const Key('practiceControlsRow'),
      children: [
        for (var i = 0; i < controls.length; i++) ...[
          if (i > 0) const SizedBox(width: 6),
          Expanded(child: controls[i]),
        ],
      ],
    );
  }
}

/// A rectangular 44px toggle: an icon and a short label, filled with the
/// accent while on. Without [onTap] it only draws, for a menu button around it.
class _PracticeToggle extends StatelessWidget {
  const _PracticeToggle({
    this.toggleKey,
    required this.icon,
    required this.label,
    required this.selected,
    this.tooltip,
    this.semanticsLabel,
    this.onTap,
    this.trailing,
  });

  final Key? toggleKey;
  final IconData icon;
  final String label;
  final bool selected;
  final String? tooltip;
  final String? semanticsLabel;
  final VoidCallback? onTap;
  final IconData? trailing;

  @override
  Widget build(BuildContext context) {
    final palette = StudioPalette.of(context);
    final color = selected ? palette.sky : palette.textSecondary;
    final body = Container(
      height: 44,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: selected ? palette.sky.withValues(alpha: 0.14) : null,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: selected ? palette.sky : palette.glassBorder),
      ),
      alignment: Alignment.center,
      child: FittedBox(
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
            if (trailing != null)
              Icon(trailing, size: 18, color: palette.textMuted),
          ],
        ),
      ),
    );
    final semantics = Semantics(
      button: true,
      toggled: onTap == null ? null : selected,
      label: semanticsLabel ?? label,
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

/// Picks the lane play along follows, by kind and position in each
/// section; sections without that position follow their first lane of the
/// kind.
class PlayAlongLaneSelector extends ConsumerWidget {
  const PlayAlongLaneSelector({super.key});

  static String _label(PlayAlongFollowOption option) => [
    option.label,
    if (option.instrument case final instrument?)
      instrument == HarmonyLaneInstrument.piano ? 'Piano' : 'Fretboard',
  ].join(' · ');

  static IconData _icon(PlayAlongFollowOption option) => switch (option.kind) {
    SongLaneKind.melody => Icons.piano,
    SongLaneKind.drum => Icons.queue_music,
    SongLaneKind.guitarStrum => Icons.graphic_eq,
    _ =>
      option.instrument == HarmonyLaneInstrument.piano
          ? Icons.piano
          : Icons.music_note,
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = StudioPalette.of(context);
    final options = ref.watch(playAlongFollowOptionsProvider);
    final effectiveKind = ref.watch(playAlongEffectiveKindProvider);
    final chosenIndex = ref.watch(
      songwriterPracticeProvider.select((p) => p.followedLaneIndex),
    );
    final current =
        options
            .where(
              (option) =>
                  option.kind == effectiveKind && option.index == chosenIndex,
            )
            .firstOrNull ??
        options.where((option) => option.kind == effectiveKind).firstOrNull ??
        options.firstOrNull;
    if (current == null) return const SizedBox.shrink();
    return PopupMenuButton<(SongLaneKind, int)>(
      key: const Key('playAlongLane'),
      tooltip: 'Lane to play along with',
      initialValue: (current.kind, current.index),
      onSelected: (selection) => ref
          .read(songwriterPracticeProvider.notifier)
          .setFollowedLane(selection.$1, selection.$2),
      itemBuilder: (context) => [
        for (final option in options)
          PopupMenuItem(
            key: Key('playAlongLane_${option.kind.name}_${option.index}'),
            value: (option.kind, option.index),
            child: Text(_label(option)),
          ),
      ],
      child: Semantics(
        button: true,
        label: 'Lane to play along with: ${_label(current)}',
        excludeSemantics: true,
        child: Container(
          constraints: const BoxConstraints(minHeight: 44, maxWidth: 200),
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: palette.glassBorder),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(_icon(current), size: 16, color: palette.sky),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  _label(current),
                  key: const Key('playAlongLaneLabel'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: palette.textPrimary,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Icon(Icons.arrow_drop_down, size: 18, color: palette.textMuted),
            ],
          ),
        ),
      ),
    );
  }
}

/// Picks the view of the followed lane: Piano, Fretboard or Piano roll
/// for a Melody lane. Absent for the fixed views (Harmony, Guitar Strum
/// and the Drum sequencer, which has a single view). Session-only.
class PlayAlongViewSelector extends ConsumerWidget {
  const PlayAlongViewSelector({super.key});

  static String _label(PlayAlongView view) => switch (view) {
    PlayAlongView.piano => 'Piano',
    PlayAlongView.fretboard => 'Fretboard',
    PlayAlongView.pianoRoll => 'Piano roll',
    PlayAlongView.sequencer => 'Sequencer',
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = StudioPalette.of(context);
    final kind =
        ref.watch(playAlongEffectiveKindProvider) ?? SongLaneKind.harmony;
    final views = playAlongViewsForKind(kind);
    if (views.length < 2) return const SizedBox.shrink();
    final current = ref.watch(playAlongEffectiveViewProvider);
    return PopupMenuButton<PlayAlongView>(
      key: const Key('playAlongView'),
      tooltip: 'Vista',
      initialValue: current,
      onSelected: ref.read(songwriterPracticeProvider.notifier).setFollowedView,
      itemBuilder: (context) => [
        for (final view in views)
          PopupMenuItem(
            key: Key('playAlongView_${view.name}'),
            value: view,
            child: Text(_label(view)),
          ),
      ],
      child: Semantics(
        button: true,
        label: 'Vista: ${_label(current)}',
        excludeSemantics: true,
        child: Container(
          constraints: const BoxConstraints(minHeight: 44, maxWidth: 210),
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: palette.glassBorder),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.visibility, size: 16, color: palette.sky),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  'Vista · ${_label(current)}',
                  key: const Key('playAlongViewLabel'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: palette.textPrimary,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Icon(Icons.arrow_drop_down, size: 18, color: palette.textMuted),
            ],
          ),
        ),
      ),
    );
  }
}
