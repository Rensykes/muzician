/// Play-along: while Writer plays, the chord sounding now and the next one,
/// drawn on the Harmony lane's instrument, with practice options. A panel
/// under the Writer header and a full-screen view on demand share one body.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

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
import 'songwriter_chord_preview.dart';

/// Practice tempos offered, in percent of the project tempo.
const _tempoChoices = [50, 60, 70, 75, 80, 90, 100];

/// The song's chords in playback order, rebuilt when the arrangement changes.
final playAlongTimelineProvider = Provider<List<PlayAlongChord>>((ref) {
  final sections = ref.watch(songwriterProvider.select((p) => p.sections));
  final measureTicks = ref.watch(
    songwriterProvider.select((p) => p.config.measureTicks),
  );
  return playAlongTimeline(sections, measureTicks: measureTicks);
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

/// The play-along panel under the Writer header.
class SongwriterPlayAlongPanel extends ConsumerWidget {
  const SongwriterPlayAlongPanel({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = StudioPalette.of(context);
    final screen = MediaQuery.sizeOf(context);
    // Wide screens put the practice controls in the title row; the diagrams
    // take what is left of a share of the screen height, so a phone held
    // sideways keeps room for the Writer.
    final wide = screen.width >= 700;
    final fixed = wide ? 94.0 : 146.0;
    final current = (screen.height * (wide ? 0.45 : 0.38) - fixed).clamp(
      56.0,
      132.0,
    );
    final chords = _PlayAlongChords(
      currentHeight: current,
      nextHeight: current * 0.64,
    );
    return Container(
      key: const Key('playAlongPanel'),
      margin: const EdgeInsets.fromLTRB(12, 4, 12, 4),
      padding: const EdgeInsets.fromLTRB(12, 4, 4, 8),
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: palette.glassBorder),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              if (wide) ...[
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 260),
                  child: _PlayAlongTitle(),
                ),
                const SizedBox(width: 8),
                const Expanded(child: PracticeControls()),
              ] else
                Expanded(child: _PlayAlongTitle()),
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
          chords,
          if (!wide) ...[const SizedBox(height: 4), const PracticeControls()],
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
    final playing = ref.watch(
      songwriterPlaybackProvider.select(
        (p) => p.status == SongwriterPlaybackStatus.playing,
      ),
    );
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
    return ColoredBox(
      color: palette.dialogBg,
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(child: _PlayAlongTitle(large: true)),
                  Text(
                    'Bar ${bar.clamp(1, totalBars < 1 ? 1 : totalBars)} of $totalBars',
                    key: const Key('playAlongBarPosition'),
                    style: TextStyle(color: palette.textSecondary),
                  ),
                  IconButton(
                    key: const Key('playAlongFullScreenClose'),
                    tooltip: 'Exit full screen',
                    icon: const Icon(Icons.fullscreen_exit),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              const Expanded(child: _FullScreenChords()),
              const SizedBox(height: 8),
              Row(
                children: [
                  IconButton.filled(
                    key: const Key('playAlongPlay'),
                    tooltip: playing ? 'Stop Writer' : 'Play Writer',
                    iconSize: 32,
                    icon: Icon(
                      playing ? Icons.stop_rounded : Icons.play_arrow_rounded,
                    ),
                    onPressed: () {
                      final transport = ref.read(
                        songwriterPlaybackProvider.notifier,
                      );
                      if (playing) {
                        transport.stopPlayback();
                      } else {
                        transport.startPlayback(
                          startTick: ref.read(songwriterStartTickProvider),
                        );
                      }
                    },
                  ),
                  const SizedBox(width: 12),
                  const Expanded(child: PracticeControls()),
                ],
              ),
            ],
          ),
        ),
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
      final stacked = constraints.maxHeight > constraints.maxWidth;
      if (stacked) {
        // Leave room for the three label lines and the gap.
        final room = (constraints.maxHeight - 88).clamp(80.0, 1200.0);
        return _PlayAlongChords(
          currentHeight: room * 0.6,
          nextHeight: room * 0.4,
          stacked: true,
        );
      }
      final height = (constraints.maxHeight - 48).clamp(40.0, 520.0);
      return _PlayAlongChords(currentHeight: height, nextHeight: height * 0.6);
    },
  );
}

/// "Play along · Verse 2/2": the section of the chord being played (or the
/// next one, in a silent bar), with its pass when the section repeats.
class _PlayAlongTitle extends ConsumerWidget {
  const _PlayAlongTitle({this.large = false});

  final bool large;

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
    return Text(
      ['Play along', ?where].join(' · '),
      key: const Key('playAlongTitle'),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        color: palette.textPrimary,
        fontWeight: FontWeight.w700,
        fontSize: large ? 18 : 14,
      ),
    );
  }
}

/// The current chord large and the next one smaller, on the lane's
/// instrument; a count-in shows its beats over the current chord.
class _PlayAlongChords extends ConsumerWidget {
  const _PlayAlongChords({
    required this.currentHeight,
    required this.nextHeight,
    this.stacked = false,
  });

  final double currentHeight;
  final double nextHeight;

  /// Next below current instead of beside it, for a tall full screen.
  final bool stacked;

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
        : 'Next${beats == null ? '' : ' · in $beats ${beats == 1 ? 'beat' : 'beats'}'}';

    // Diagrams fill their box: Positioned.fill gives the FittedBox tight
    // constraints, so it scales the diagram up as well as down.
    final currentColumn = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          current?.label ?? '—',
          key: const Key('playAlongCurrent'),
          style: TextStyle(
            color: palette.textPrimary,
            fontSize: 20,
            fontWeight: FontWeight.w700,
          ),
        ),
        SizedBox(
          height: currentHeight,
          child: Stack(
            children: [
              Positioned.fill(
                child: current?.view == null
                    ? Center(
                        child: Text(
                          current == null ? 'No chord here' : 'No shape',
                          style: TextStyle(color: palette.textSecondary),
                        ),
                      )
                    : FittedBox(child: current!.view!.diagram),
              ),
              if (countIn != null)
                Positioned.fill(
                  child: Container(
                    key: const Key('playAlongCountIn'),
                    alignment: Alignment.center,
                    color: palette.dialogBg.withValues(alpha: 0.7),
                    child: FittedBox(
                      child: Text(
                        '$countIn',
                        style: TextStyle(
                          color: palette.sky,
                          fontSize: 96,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
    final nextColumn = Opacity(
      opacity: 0.75,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            nextLabel,
            key: const Key('playAlongNextLabel'),
            style: TextStyle(color: palette.textSecondary, fontSize: 12),
          ),
          Text(
            next?.label ?? '',
            key: const Key('playAlongNext'),
            style: TextStyle(
              color: palette.textPrimary,
              fontWeight: FontWeight.w600,
            ),
          ),
          SizedBox(
            height: nextHeight,
            width: double.infinity,
            child: next?.view == null
                ? null
                : FittedBox(child: next!.view!.diagram),
          ),
        ],
      ),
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
                children: [
                  currentColumn,
                  const SizedBox(height: 8),
                  nextColumn,
                ],
              )
            : Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(flex: 3, child: currentColumn),
                  const SizedBox(width: 8),
                  Expanded(flex: 2, child: nextColumn),
                ],
              ),
      ),
    );
  }

  /// The label and bar shape of [chord] on its lane's instrument.
  ({String label, ChordPreviewView? view})? _view(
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

/// Count-in, practice tempo, section loop and chord mute, in one row that
/// scrolls sideways when it does not fit.
class PracticeControls extends ConsumerWidget {
  const PracticeControls({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final practice = ref.watch(songwriterPracticeProvider);
    final notifier = ref.read(songwriterPracticeProvider.notifier);
    final controls = <Widget>[
      FilterChip(
        key: const Key('practiceCountIn'),
        label: const Text('Count-in'),
        tooltip: 'One bar of clicks before the music',
        selected: practice.countIn,
        onSelected: notifier.setCountIn,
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
        child: Chip(
          avatar: const Icon(Icons.speed, size: 18),
          label: Text('Tempo ${practice.tempoPercent}%'),
        ),
      ),
      FilterChip(
        key: const Key('practiceLoop'),
        label: const Text('Loop section'),
        tooltip: 'Repeat the section being played',
        selected: practice.loopSection,
        onSelected: notifier.setLoopSection,
      ),
      FilterChip(
        key: const Key('practiceMuteChords'),
        label: const Text('Mute chords'),
        tooltip: 'Silence Harmony, Voicing and Guitar Strum lanes',
        selected: practice.muteChords,
        onSelected: notifier.setMuteChords,
      ),
    ];
    return SingleChildScrollView(
      key: const Key('practiceControlsRow'),
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (final control in controls)
            Padding(padding: const EdgeInsets.only(right: 6), child: control),
        ],
      ),
    );
  }
}
