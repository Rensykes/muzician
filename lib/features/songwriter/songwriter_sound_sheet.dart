/// The sound of a chord or Notes track.
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/guitar_sound.dart' show GuitarTone;
import '../../models/songwriter.dart';
import '../../store/settings_store.dart';
import '../../store/songwriter_store.dart';
import '../../ui/action_sheet.dart';
import 'songwriter_track.dart';
import 'songwriter_track_scope.dart';

const melodySoundNames = {
  MelodyLaneSound.piano: 'Piano',
  MelodyLaneSound.cleanGuitar: 'Clean guitar',
  MelodyLaneSound.distortedGuitar: 'Distorted guitar',
};

const guitarToneNames = {
  GuitarTone.clean: 'Clean guitar',
  GuitarTone.distorted: 'Distorted guitar',
};

/// The sound of [track] in full, saying when it is the app's and not its own.
String trackSoundValue(SongTrack track, GuitarTone preference) {
  if (track.followsAppSound) {
    return '${guitarToneNames[preference]} · app default';
  }
  return track.kind == SongLaneKind.melody
      ? melodySoundNames[track.lane.melodySound] ?? 'Piano'
      : guitarToneNames[track.lane.guitarTone] ?? 'Piano';
}

/// Picks the sound of [track], a Notes track or a chord track on Guitar, where
/// it is or in the whole song. One tap chooses and closes; one undo step.
Future<void> showTrackSoundSheet(
  BuildContext context,
  WidgetRef ref,
  SongTrack track,
) {
  final notifier = ref.read(songwriterProvider.notifier);
  final preference = ref.read(settingsProvider).guitarTone;
  final sectionId = track.section.id;
  final lane = track.lane;
  var wholeSong = false;

  final choices = track.kind == SongLaneKind.melody
      ? [
          for (final MapEntry(key: sound, value: name)
              in melodySoundNames.entries)
            SheetAction(
              key: Key('choice_$name'),
              label: name,
              selected: lane.melodySound == sound,
              onTap: () => notifier.setMelodyLaneSound(
                sectionId: sectionId,
                laneId: lane.id,
                sound: sound,
                wholeSong: wholeSong,
              ),
            ),
        ]
      : [
          for (final (tone, name) in [
            for (final MapEntry(key: tone, value: name)
                in guitarToneNames.entries)
              (tone, name),
            (null, 'App default'),
          ])
            SheetAction(
              key: Key('choice_$name'),
              label: name,
              note: tone == null
                  ? '${guitarToneNames[preference]}, as chosen in Settings'
                  : null,
              selected: lane.guitarTone == tone,
              onTap: () => notifier.setHarmonyLaneGuitarTone(
                sectionId: sectionId,
                laneId: lane.id,
                tone: tone,
                wholeSong: wholeSong,
              ),
            ),
        ];
  return showActionSheet(
    context: context,
    title: 'Sound · ${track.name}',
    detail: track.sectionCount < 2
        ? null
        : (_) => StatefulBuilder(
            builder: (context, setState) => TrackScopeChoice(
              wholeSong: wholeSong,
              onChanged: (value) => setState(() => wholeSong = value),
            ),
          ),
    groups: [SheetActionGroup(choices)],
  );
}
