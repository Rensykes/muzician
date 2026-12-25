/// What the Writer's lane rows share: the Studio track frame and Play-along follow.
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/songwriter.dart';
import '../../schema/rules/songwriter_playback_rules.dart';
import '../../schema/rules/songwriter_play_along_rules.dart'
    show initialLaneView;
import '../../schema/rules/songwriter_rules.dart';
import '../../store/songwriter_playback_store.dart';
import '../../store/songwriter_store.dart';
import '../../theme/studio_theme.dart';
import '../../store/songwriter_practice_store.dart';

double flowTrackInset(BuildContext context) =>
    (MediaQuery.sizeOf(context).width * .34).clamp(246.0, 300.0);

class FlowTrack extends ConsumerWidget {
  const FlowTrack({
    super.key,
    required this.section,
    required this.lane,
    required this.instance,
    required this.name,
    required this.actions,
    required this.child,
  });

  final SongSection section;
  final SongLane lane;
  final int instance;
  final String name;
  final Widget actions;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = StudioPalette.of(context);
    final drum = lane.kind == SongLaneKind.drum;
    final followed = isFollowed(ref, section, lane);
    final accent = followed ? palette.sky : palette.textPrimary;
    final sound = drum
        ? 'Drum kit'
        : switch (lane.melodySound) {
            MelodyLaneSound.cleanGuitar => 'Clean guitar',
            MelodyLaneSound.distortedGuitar => 'Distorted guitar',
            MelodyLaneSound.piano => 'Piano',
            null => 'Pattern sound',
          };
    final title = lane.label ?? name;
    final size = MediaQuery.sizeOf(context);
    final inline =
        size.height < 500 && size.width >= 600 && section.lengthBars <= 4;
    final header = Row(
      children: [
        FollowPart(section, lane, instance),
        if (lane.muted)
          Tooltip(
            message: 'Muted · Use Mixer to unmute',
            child: Icon(
              Icons.volume_off_outlined,
              size: 17,
              color: palette.orange,
            ),
          ),
        Expanded(
          flex: 3,
          child: Tooltip(
            message: {title, name, sound}.join(' · '),
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: accent,
                fontWeight: FontWeight.w700,
                fontSize: 15,
              ),
            ),
          ),
        ),
        const SizedBox(width: 4),
        if (!inline || size.width >= 790)
          Flexible(
            flex: 2,
            fit: FlexFit.tight,
            child: Text(
              inline && sound == 'Clean guitar'
                  ? 'Clean'
                  : inline && sound == 'Distorted guitar'
                  ? 'Distorted'
                  : sound,
              textAlign: TextAlign.right,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 13, color: palette.textSecondary),
            ),
          ),
        actions,
      ],
    );
    if (inline) {
      return Row(
        children: [
          SizedBox(width: flowTrackInset(context), child: header),
          Expanded(child: child),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [header, child],
    );
  }
}

int _partIndex(SongSection section, SongLane lane) => section.lanes
    .takeWhile((candidate) => candidate.id != lane.id)
    .where((candidate) => candidate.kind == lane.kind)
    .length;

bool isFollowed(WidgetRef ref, SongSection section, SongLane lane) {
  final index = _partIndex(section, lane);
  return ref.watch(
    songwriterPracticeProvider.select(
      (p) => p.followedLaneKind == lane.kind && p.followedLaneIndex == index,
    ),
  );
}

class FollowPart extends ConsumerWidget {
  const FollowPart(this.section, this.lane, this.instanceIndex, {super.key});

  final SongSection section;
  final SongLane lane;
  final int instanceIndex;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final index = _partIndex(section, lane);
    final followed = isFollowed(ref, section, lane);
    final palette = StudioPalette.of(context);
    final partIcon = lane.kind == SongLaneKind.drum
        ? Icons.graphic_eq
        : lane.melodySound == MelodyLaneSound.piano
        ? Icons.piano_outlined
        : Icons.grid_on_outlined;
    Widget indicator(bool active) {
      final color = active ? palette.sky : palette.textPrimary;
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            active ? Icons.radio_button_checked : Icons.radio_button_unchecked,
            color: color,
            size: 16,
          ),
          const SizedBox(width: 6),
          Icon(partIcon, size: 17, color: color),
        ],
      );
    }

    return IconButton(
      key: Key('followLane_${lane.id}_$instanceIndex'),
      tooltip:
          'Follow ${lane.label ?? laneKindFallbackLabel(lane.kind)} in Play along',
      isSelected: followed,
      alignment: StudioPalette.of(context).isStudio
          ? Alignment.centerLeft
          : Alignment.center,
      padding: StudioPalette.of(context).isStudio ? EdgeInsets.zero : null,
      selectedIcon: palette.isStudio
          ? indicator(true)
          : Icon(
              Icons.radio_button_checked,
              color: StudioPalette.of(context).sky,
            ),
      icon: palette.isStudio
          ? indicator(false)
          : const Icon(Icons.radio_button_unchecked),
      iconSize: 18,
      onPressed: () {
        final project = ref.read(songwriterProvider);
        final practice = ref.read(songwriterPracticeProvider.notifier);
        if (!followed) {
          practice
            ..setFollowedLane(lane.kind, index)
            ..setFollowedView(initialLaneView(project, lane.kind, index));
        }
        if (ref.read(songwriterPlaybackProvider).status ==
            SongwriterPlaybackStatus.idle) {
          ref
              .read(songwriterStartTickProvider.notifier)
              .setTick(
                sectionBarGlobalTick(
                  project.sections,
                  project.config,
                  section.id,
                  0,
                  instanceIndex: instanceIndex,
                ),
              );
        }
      },
    );
  }
}
