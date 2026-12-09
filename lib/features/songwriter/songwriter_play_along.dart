/// Play-along: while Writer plays, the chord sounding now and the next one,
/// drawn on the Harmony lane's instrument, with practice options. A panel
/// under the Writer header and a full-screen view on demand share one body.
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/harmony_lane_instrument.dart';
import '../../schema/rules/songwriter_play_along_rules.dart';
import '../../schema/rules/songwriter_rules.dart'
    show effectiveHarmonyInstrument, flattenedBarCount;
import '../../store/fretboard_store.dart';
import '../../store/save_system_store.dart';
import '../../store/settings_store.dart';
import '../../store/songwriter_playback_store.dart';
import '../../store/songwriter_practice_store.dart';
import '../../store/songwriter_store.dart';
import '../../theme/studio_theme.dart';
import '../../schema/rules/songwriter_bar_split_rules.dart' show beatCountLabel;
import 'songwriter_chord_preview.dart';
import 'songwriter_split_bar.dart';

/// Practice tempos offered, in percent of the project tempo.
const _tempoChoices = [50, 60, 70, 75, 80, 90, 100];

/// The song's chords in playback order, rebuilt when the arrangement changes.
final playAlongTimelineProvider = Provider<List<PlayAlongChord>>((ref) {
  final sections = ref.watch(songwriterProvider.select((p) => p.sections));
  final measureTicks = ref.watch(
    songwriterProvider.select((p) => p.config.measureTicks),
  );
  final laneIndex = ref.watch(
    songwriterPracticeProvider.select((p) => p.harmonyLaneIndex),
  );
  return playAlongTimeline(
    sections,
    measureTicks: measureTicks,
    harmonyLaneIndex: laneIndex,
  );
});

/// The Harmony lanes play along can follow; a choice appears only when there
/// is more than one.
final playAlongLaneOptionsProvider = Provider<List<PlayAlongLaneOption>>((ref) {
  final sections = ref.watch(songwriterProvider.select((p) => p.sections));
  return playAlongLaneOptions(
    sections,
    defaultInstrument: ref
        .read(songwriterProvider.notifier)
        .projectDefaultHarmonyInstrumentForSelectedProject,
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
    final chooseLane = ref.watch(playAlongLaneOptionsProvider).length > 1;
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
                if (chooseLane) ...[
                  const SizedBox(width: 8),
                  const PlayAlongLaneSelector(),
                ],
              ] else ...[
                // A phone gives the lane choice the room of the prefix.
                Expanded(child: _PlayAlongTitle(prefix: !chooseLane)),
                if (chooseLane) const PlayAlongLaneSelector(),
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
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: _PlayAlongChords(
              currentHeight: current,
              nextHeight: current * 0.64,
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
    final chooseLane = ref.watch(playAlongLaneOptionsProvider).length > 1;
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
              if (chooseLane && !wide)
                const Padding(
                  padding: EdgeInsets.only(top: 8),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: PlayAlongLaneSelector(),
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

/// The chords sized to the room the full-screen view leaves: side by side
/// when it is wide, current above next when it is tall.
class _FullScreenChords extends StatelessWidget {
  const _FullScreenChords();

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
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

/// "Play along · Verse 2/2": the section of the chord being played (or the
/// next one, in a silent bar), with its pass when the section repeats.
class _PlayAlongTitle extends ConsumerWidget {
  const _PlayAlongTitle({this.large = false, this.prefix = true});

  final bool large;

  /// Starts the compact title with `Play along ·`.
  final bool prefix;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = StudioPalette.of(context);
    final current = ref.watch(
      playAlongPositionProvider.select((p) => p.current ?? p.next),
    );
    final sections = ref.watch(songwriterProvider.select((p) => p.sections));
    String? where;
    if (current != null) {
      final index = sections.indexWhere((s) => s.id == current.sectionId);
      if (index >= 0) {
        final section = sections[index];
        final name = section.label?.trim().isNotEmpty == true
            ? section.label!.trim()
            : 'Section ${index + 1}';
        where = section.repeat > 1
            ? '$name ${current.repeatIndex + 1}/${section.repeat}'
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
      [if (prefix || where == null) 'Play along', ?where].join(' · '),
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

/// Picks the Harmony lane play along follows, by its position in each
/// section; sections without it follow their primary lane.
class PlayAlongLaneSelector extends ConsumerWidget {
  const PlayAlongLaneSelector({super.key});

  static String _label(PlayAlongLaneOption option) => [
    option.label,
    if (option.instrument case final instrument?)
      instrument == HarmonyLaneInstrument.piano ? 'Piano' : 'Fretboard',
  ].join(' · ');

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = StudioPalette.of(context);
    final options = ref.watch(playAlongLaneOptionsProvider);
    final chosen = ref.watch(
      songwriterPracticeProvider.select((p) => p.harmonyLaneIndex),
    );
    final current =
        options.where((option) => option.index == chosen).firstOrNull ??
        options.firstOrNull;
    if (current == null) return const SizedBox.shrink();
    return PopupMenuButton<int>(
      key: const Key('playAlongLane'),
      tooltip: 'Lane to play along with',
      initialValue: current.index,
      onSelected: ref
          .read(songwriterPracticeProvider.notifier)
          .setHarmonyLaneIndex,
      itemBuilder: (context) => [
        for (final option in options)
          PopupMenuItem(
            key: Key('playAlongLane_${option.index}'),
            value: option.index,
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
              Icon(
                current.instrument == HarmonyLaneInstrument.piano
                    ? Icons.piano
                    : Icons.music_note,
                size: 16,
                color: palette.sky,
              ),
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
