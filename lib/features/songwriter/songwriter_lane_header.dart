/// The header every Writer track has, and the frame that puts it with the
/// track's bars.
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/guitar_sound.dart' show GuitarTone;
import '../../models/songwriter.dart';
import '../../store/settings_store.dart';
import '../../store/songwriter_store.dart';
import '../../theme/studio_theme.dart';
import 'songwriter_lane_sheet.dart';
import 'songwriter_sound_sheet.dart';
import 'songwriter_track.dart';

/// Height of a header and width of each of its buttons.
const _target = 44.0;

/// Width of the header when it sits beside the bars.
double flowTrackInset(BuildContext context) =>
    (MediaQuery.sizeOf(context).width * .34).clamp(246.0, 300.0);

/// On a short, wide screen the bars of a section of up to four fit beside the
/// headers.
bool trackHeadersBeside(BuildContext context, SongSection section) {
  final size = MediaQuery.sizeOf(context);
  return size.height < 500 && size.width >= 600 && section.lengthBars <= 4;
}

/// One track of a section pass: its header, and [child] with its bars.
class TrackFrame extends StatelessWidget {
  const TrackFrame({
    super.key,
    required this.track,
    required this.instanceIndex,
    this.note,
    this.onEditMelodyPerformance,
    required this.child,
  });

  final SongTrack track;
  final int instanceIndex;

  /// What needs the user's attention, under the name.
  final String? note;
  final ValueChanged<String>? onEditMelodyPerformance;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final header = TrackHeader(
      track: track,
      instanceIndex: instanceIndex,
      note: note,
      onEditMelodyPerformance: onEditMelodyPerformance,
    );
    if (trackHeadersBeside(context, track.section)) {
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

/// Follow, what the track plays on, its name, its sound, mute and its actions.
/// The same for every kind and any number of blocks.
class TrackHeader extends ConsumerWidget {
  const TrackHeader({
    super.key,
    required this.track,
    required this.instanceIndex,
    this.note,
    this.onEditMelodyPerformance,
  });

  final SongTrack track;
  final int instanceIndex;
  final String? note;
  final ValueChanged<String>? onEditMelodyPerformance;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = StudioPalette.of(context);
    final section = track.section;
    final lane = track.lane;
    // The row a section shows before its first chord has no lane to act on.
    final exists = lane.id.isNotEmpty;
    final id = '${lane.id}_$instanceIndex';
    final name = track.name;
    final followed = track.canFollow && isFollowed(ref, section, lane);
    final note = this.note ?? track.partialSoundNote;
    void openSheet() => showTrackSheet(
      context,
      ref,
      track: track,
      instanceIndex: instanceIndex,
      onEditMelodyPerformance: onEditMelodyPerformance,
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        // Below this the name would have no room; the sound is in the sheet.
        final showSound =
            constraints.maxWidth >= MediaQuery.textScalerOf(context).scale(330);
        return ConstrainedBox(
          constraints: const BoxConstraints(minHeight: _target),
          child: Row(
            children: [
              if (track.canFollow)
                FollowPart(track: track, instanceIndex: instanceIndex)
              else
                SizedBox(
                  width: _target,
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Padding(
                      padding: const EdgeInsets.only(left: 22),
                      child: Icon(
                        track.icon,
                        size: 17,
                        color: palette.textPrimary,
                      ),
                    ),
                  ),
                ),
              Expanded(
                flex: 3,
                child: Semantics(
                  button: exists,
                  child: InkWell(
                    key: Key('trackName_$id'),
                    onTap: exists ? openSheet : null,
                    borderRadius: BorderRadius.circular(6),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: _target),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: followed
                                  ? palette.sky
                                  : palette.textPrimary,
                              fontWeight: FontWeight.w700,
                              fontSize: 15,
                            ),
                          ),
                          if (note != null)
                            Text(
                              note,
                              key: Key('trackNote_$id'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: palette.orange,
                                fontSize: 11,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              if (showSound)
                Expanded(
                  flex: 2,
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: _TrackSound(
                      track: track,
                      instanceIndex: instanceIndex,
                    ),
                  ),
                ),
              if (exists) ...[
                _HeaderButton(
                  key: Key('trackMute_$id'),
                  icon: track.isMuted
                      ? Icons.volume_off_outlined
                      : Icons.volume_up_outlined,
                  color: track.isMuted ? palette.orange : palette.textSecondary,
                  tooltip: '${track.isMuted ? 'Unmute' : 'Mute'} $name',
                  onPressed: () => setTrackMuted(ref, track, !track.isMuted),
                ),
                _HeaderButton(
                  key: Key('trackActions_$id'),
                  icon: Icons.more_horiz,
                  color: palette.textSecondary,
                  tooltip: 'Actions for $name',
                  onPressed: openSheet,
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}

class _HeaderButton extends StatelessWidget {
  const _HeaderButton({
    super.key,
    required this.icon,
    required this.color,
    required this.tooltip,
    required this.onPressed,
  });

  final IconData icon;
  final Color color;
  final String tooltip;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: tooltip,
    icon: Icon(icon, color: color),
    iconSize: 20,
    padding: EdgeInsets.zero,
    constraints: const BoxConstraints.tightFor(width: _target, height: _target),
    style: IconButton.styleFrom(
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    ),
    onPressed: onPressed,
  );
}

/// Makes Play along follow the track, and shows whether it does.
class FollowPart extends ConsumerWidget {
  const FollowPart({
    super.key,
    required this.track,
    required this.instanceIndex,
  });

  final SongTrack track;
  final int instanceIndex;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = StudioPalette.of(context);
    final followed = isFollowed(ref, track.section, track.lane);
    final color = followed ? palette.sky : palette.textPrimary;
    return IconButton(
      key: Key('followLane_${track.lane.id}_$instanceIndex'),
      tooltip: 'Follow ${track.name} in Play along',
      isSelected: followed,
      alignment: Alignment.centerLeft,
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints.tightFor(
        width: _target,
        height: _target,
      ),
      style: IconButton.styleFrom(
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      icon: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            followed
                ? Icons.radio_button_checked
                : Icons.radio_button_unchecked,
            color: color,
            size: 16,
          ),
          const SizedBox(width: 6),
          Icon(track.icon, size: 17, color: color),
        ],
      ),
      onPressed: () =>
          followLane(ref, track.section, track.lane, instanceIndex),
    );
  }
}

/// The track's sound: a menu where it can be chosen, else plain text.
class _TrackSound extends ConsumerWidget {
  const _TrackSound({required this.track, required this.instanceIndex});

  final SongTrack track;
  final int instanceIndex;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lane = track.lane;
    final preference = ref.watch(settingsProvider.select((s) => s.guitarTone));
    final label = track.soundName(preference);
    // A track of several sections asks where the choice counts, in its sheet.
    final openSheet = track.sectionCount > 1
        ? () => showTrackSoundSheet(context, ref, track)
        : null;
    if (track.kind == SongLaneKind.melody) {
      return _SoundMenu<MelodyLaneSound>(
        key: Key('melodySound_${lane.id}_$instanceIndex'),
        tooltip: 'Sound of ${track.name}',
        label: label,
        current: lane.melodySound,
        choices: melodySoundNames,
        openSheet: openSheet,
        onSelected: (sound) => ref
            .read(songwriterProvider.notifier)
            .setMelodyLaneSound(
              sectionId: track.section.id,
              laneId: lane.id,
              sound: sound,
            ),
      );
    }
    // The row shown before the first chord has no track to give a sound to.
    if (track.isGuitarChords && lane.id.isNotEmpty) {
      return _SoundMenu<GuitarTone>(
        key: Key('harmonyGuitarSound_${lane.id}'),
        tooltip: 'Sound of ${track.name}',
        label: label,
        current: lane.guitarTone ?? preference,
        choices: guitarToneNames,
        openSheet: openSheet,
        onSelected: (tone) => ref
            .read(songwriterProvider.notifier)
            .setHarmonyLaneGuitarTone(
              sectionId: track.section.id,
              laneId: lane.id,
              tone: tone,
            ),
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: StudioPalette.of(context).textSecondary,
          fontSize: 13,
        ),
      ),
    );
  }
}

class _SoundMenu<T> extends StatelessWidget {
  const _SoundMenu({
    super.key,
    required this.tooltip,
    required this.label,
    required this.current,
    required this.choices,
    required this.openSheet,
    required this.onSelected,
  });

  final String tooltip;
  final String label;
  final T? current;
  final Map<T, String> choices;

  /// Opens the choice in a sheet of its own; without it, a menu.
  final VoidCallback? openSheet;
  final ValueChanged<T> onSelected;

  @override
  Widget build(BuildContext context) {
    final palette = StudioPalette.of(context);
    final value = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: _target, minWidth: _target),
      child: Padding(
        padding: const EdgeInsets.only(left: 6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: palette.textSecondary, fontSize: 13),
              ),
            ),
            Icon(
              Icons.arrow_drop_down_rounded,
              color: palette.textMuted,
              size: 20,
            ),
          ],
        ),
      ),
    );
    if (openSheet != null) {
      return Tooltip(
        message: tooltip,
        child: Semantics(
          button: true,
          child: InkWell(
            onTap: openSheet,
            borderRadius: BorderRadius.circular(6),
            child: value,
          ),
        ),
      );
    }
    return PopupMenuButton<T>(
      tooltip: tooltip,
      initialValue: current,
      onSelected: onSelected,
      itemBuilder: (_) => [
        for (final MapEntry(key: value, value: name) in choices.entries)
          CheckedPopupMenuItem(
            value: value,
            checked: value == current,
            child: Text(name),
          ),
      ],
      child: value,
    );
  }
}
