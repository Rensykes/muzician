/// The sheet of a Writer track: what it plays, its blocks, where it sits, and
/// its deletion. One sheet for every kind; actions on a single block are in
/// that block's own sheet.
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/harmony_lane_instrument.dart';
import '../../models/songwriter.dart';
import '../../schema/rules/songwriter_name_rules.dart' show gmFamilyName;
import '../../schema/rules/songwriter_rules.dart';
import '../../store/save_system_store.dart';
import '../../store/settings_store.dart';
import '../../store/songwriter_store.dart';
import '../../ui/action_sheet.dart';
import 'songwriter_add_lane.dart' show promptHarmonyLaneInstrument;
import 'songwriter_audio_actions.dart';
import 'songwriter_block_sheet.dart';
import 'songwriter_mixer_sheet.dart';
import 'songwriter_rhythm_sheet.dart';
import 'songwriter_section_ops_dialogs.dart';
import 'songwriter_sound_sheet.dart';
import 'songwriter_track.dart';

Future<void> showTrackSheet(
  BuildContext context,
  WidgetRef ref, {
  required SongTrack track,
  required int instanceIndex,
  ValueChanged<String>? onEditMelodyPerformance,
}) {
  final section = track.section;
  final lane = track.lane;
  final id = '${lane.id}_$instanceIndex';
  final project = ref.read(songwriterProvider);
  final saves = ref.read(saveSystemProvider);
  final notifier = ref.read(songwriterProvider.notifier);
  final chords = track.kind == SongLaneKind.harmony;
  final strum = track.kind == SongLaneKind.guitarStrum;
  VoidCallback shown(VoidCallback action) =>
      () => context.mounted ? action() : null;

  final sectionIndex = project.sections.indexWhere((s) => s.id == section.id);
  final blockRows = [
    for (final holder in chords ? track.rhythms : [lane])
      for (final block in [
        ...holder.blocks,
      ]..sort((a, b) => a.startBar.compareTo(b.startBar)))
        SheetAction(
          key: Key('trackBlock_${block.id}'),
          label: blockContent(project, saves, holder, block).name,
          note: blockContent(project, saves, holder, block).problem,
          value: blockBars(block),
          onTap: shown(
            () => showBlockSheet(
              context,
              ref,
              section: section,
              lane: holder,
              block: block,
              instanceIndex: instanceIndex,
              onEditMelodyPerformance: onEditMelodyPerformance,
            ),
          ),
        ),
  ];
  final properties = switch (track.kind) {
    SongLaneKind.harmony => _chordProperties(context, ref, track, shown),
    SongLaneKind.melody => [
      _soundAction(context, ref, track, shown, key: Key('trackSound_$id')),
      SheetAction(
        key: Key('melodyLaneRepeat_$id'),
        label: 'Repeat',
        icon: Icons.repeat,
        value: '×${lane.repeat}',
        onTap: shown(
          () => _chooseValue(
            context,
            title: 'Repeat',
            subtitle: 'How many times ${track.name} plays its blocks',
            current: lane.repeat,
            choices: {
              for (var n = 1; n <= section.lengthBars.clamp(1, 64); n++)
                n: '×$n',
            },
            onSelected: (repeat) => notifier.setLaneRepeat(
              sectionId: section.id,
              laneId: lane.id,
              repeat: repeat,
            ),
          ),
        ),
      ),
    ],
    SongLaneKind.audio => [_recordOrImport(context, ref, track, shown)],
    SongLaneKind.guitarStrum => [_plays(context, ref, track, shown)],
    SongLaneKind.drum || SongLaneKind.save => const <SheetAction>[],
  };
  final rename = SheetAction(
    key: Key(chords ? 'renameHarmonyLane_${lane.id}' : 'trackRename_$id'),
    label: 'Rename…',
    icon: Icons.edit_outlined,
    onTap: shown(() => showLaneRenameDialog(context, ref, track)),
  );

  return showActionSheet(
    context: context,
    title: track.name,
    subtitle: [
      track.kindName,
      if (chords)
        track.isGuitarChords ? 'Guitar' : 'Piano'
      else if (strum)
        'No chord track to play'
      else
        ?_importedAs(ref, track),
      if (sectionIndex >= 0) sectionDisplayName(section, sectionIndex),
    ].join(' · '),
    primary: [
      if (track.canFollow)
        SheetAction.toggle(
          key: Key('trackFollow_$id'),
          label: 'Follow',
          icon: Icons.radio_button_checked,
          value: isFollowedNow(ref, section, lane),
          staysOn: true,
          onChanged: (_) {
            if (context.mounted) followLane(ref, section, lane, instanceIndex);
          },
        ),
      SheetAction.toggle(
        key: Key('trackSheetMute_$id'),
        label: 'Mute',
        icon: Icons.volume_off_outlined,
        value: track.isMuted,
        onChanged: (muted) {
          final current = _currentTrack(ref, track);
          if (current != null) setTrackMuted(ref, current, muted);
        },
      ),
      SheetAction(
        key: Key('trackMixer_$id'),
        label: 'Mixer',
        icon: Icons.equalizer,
        onTap: shown(
          () => showSongwriterMixerSheet(
            context,
            sectionId: section.id,
            title: 'Mixer · ${sectionDisplayName(section, sectionIndex)}',
          ),
        ),
      ),
    ],
    groups: [
      if (chords) ...[
        SheetActionGroup(properties, title: 'How it plays'),
        SheetActionGroup([rename]),
      ] else
        SheetActionGroup([...properties, rename]),
      if (blockRows.isNotEmpty)
        SheetActionGroup(blockRows, title: chords ? 'Rhythm blocks' : 'Blocks'),
      SheetActionGroup([
        for (final (delta, label, icon, last) in [
          (-1, 'Move up', Icons.arrow_upward_rounded, 'first'),
          (1, 'Move down', Icons.arrow_downward_rounded, 'last'),
        ])
          SheetAction(
            key: Key('track${delta < 0 ? 'Up' : 'Down'}_$id'),
            label: label,
            icon: icon,
            disabledReason: track.peers.length < 2
                ? 'The only ${_kindOf(track)} here'
                : track.index + delta < 0 ||
                      track.index + delta >= track.peers.length
                ? 'Already the $last ${_kindOf(track)}'
                : null,
            onTap: shown(() {
              final current = _currentTrack(ref, track);
              if (current != null) moveTrack(ref, current, delta);
            }),
          ),
        SheetAction(
          key: Key('trackMoveToSection_$id'),
          label: 'Move to section…',
          icon: Icons.drive_file_move_outline,
          note: _withParts(track),
          disabledReason: project.sections.length < 2
              ? 'There is only one section'
              : null,
          onTap: shown(
            () => showMoveLaneToSectionDialog(
              context,
              ref,
              sectionId: section.id,
              laneId: lane.id,
            ),
          ),
        ),
        if (chords)
          SheetAction(
            key: Key('duplicateHarmonyLane_${lane.id}'),
            label: 'Duplicate',
            icon: Icons.copy_all_outlined,
            note: _withParts(track),
            onTap: () => notifier.duplicateHarmonyLane(
              sectionId: section.id,
              laneId: lane.id,
            ),
          ),
      ], title: 'Arrange'),
      SheetActionGroup([
        SheetAction(
          key: Key(
            chords
                ? 'deleteHarmonyLane_${lane.id}'
                : 'deleteWriterLane_${lane.id}_$instanceIndex',
          ),
          label: 'Delete track',
          icon: Icons.delete_outline,
          destructive: true,
          disabledReason: !track.isPrimaryChords
              ? null
              : track.peers.length > 1
              ? 'Move another chord track above it first'
              : 'A section keeps its first chord track',
          onTap: shown(() {
            final current = _currentTrack(ref, track);
            if (current != null) deleteTrack(context, ref, current);
          }),
        ),
      ]),
    ],
  );
}

/// `Bass in the file, plays on Clean guitar`, for a track imported from a file
/// that this app plays on another instrument.
String? _importedAs(WidgetRef ref, SongTrack track) {
  final program = track.lane.sourceProgram;
  if (program == null) return null;
  final family = gmFamilyName(program);
  final here = track.instrument == HarmonyLaneInstrument.fretboard
      ? 'Guitar'
      : 'Piano';
  if (family == here) return null;
  final sound = trackSoundValue(track, ref.read(settingsProvider).guitarTone);
  return '$family in the file, plays on $sound';
}

/// What goes along when the whole chord track is copied or moved.
String? _withParts(SongTrack track) =>
    switch ((track.rhythms.isNotEmpty, track.voicings.isNotEmpty)) {
      (true, true) => 'With its rhythm and voicings',
      (true, false) => 'With its rhythm',
      (false, true) => 'With its voicings',
      (false, false) => null,
    };

String _kindOf(SongTrack track) => switch (track.kind) {
  SongLaneKind.harmony => 'chord track',
  SongLaneKind.melody => 'notes track',
  SongLaneKind.drum => 'drum track',
  SongLaneKind.audio => 'audio track',
  SongLaneKind.guitarStrum => 'rhythm without a chord track',
  SongLaneKind.save => 'voicing',
};

/// [track] as the project has it now: a sheet can change it before it closes.
SongTrack? _currentTrack(WidgetRef ref, SongTrack track) {
  if (!ref.context.mounted) return null;
  final section = ref
      .read(songwriterProvider)
      .sections
      .where((s) => s.id == track.section.id)
      .firstOrNull;
  final lane = section?.lanes.where((l) => l.id == track.lane.id).firstOrNull;
  return lane == null
      ? null
      : SongTrack(
          project: ref.read(songwriterProvider),
          section: section!,
          lane: lane,
          defaultInstrument: track.defaultInstrument,
        );
}

List<SheetAction> _chordProperties(
  BuildContext context,
  WidgetRef ref,
  SongTrack track,
  VoidCallback Function(VoidCallback) shown,
) {
  final section = track.section;
  final lane = track.lane;
  final notifier = ref.read(songwriterProvider.notifier);
  final canChangeInstrument = notifier.canChangeHarmonyLaneInstrument(
    sectionId: section.id,
    laneId: lane.id,
  );
  return [
    SheetAction(
      key: Key('trackRhythm_${lane.id}'),
      label: 'Rhythm',
      icon: Icons.swap_vert_rounded,
      value: rhythmValue(track),
      onTap: shown(() {
        final current = _currentTrack(ref, track);
        if (current != null) showRhythmSheet(context, current);
      }),
    ),
    _soundAction(context, ref, track, shown, key: Key('trackSound_${lane.id}')),
    SheetAction(
      key: Key('changeHarmonyLaneInstrument_${lane.id}'),
      label: canChangeInstrument ? 'Instrument…' : 'Instrument',
      icon: Icons.swap_horiz,
      value: track.isGuitarChords ? 'Guitar' : 'Piano',
      disabledReason: canChangeInstrument
          ? null
          : lane.blocks.isNotEmpty
          ? 'Fixed: the track has chords'
          : 'Fixed: the track has voicings',
      onTap: shown(() => _changeInstrument(context, ref, track)),
    ),
  ];
}

/// The sound of a chord or Notes track. A piano has one only.
SheetAction _soundAction(
  BuildContext context,
  WidgetRef ref,
  SongTrack track,
  VoidCallback Function(VoidCallback) shown, {
  required Key key,
}) => SheetAction(
  key: key,
  label: 'Sound',
  icon: track.icon,
  value: trackSoundValue(track, ref.read(settingsProvider).guitarTone),
  disabledReason: track.kind == SongLaneKind.harmony && !track.isGuitarChords
      ? 'The only one for piano chords'
      : null,
  onTap: shown(() {
    final current = _currentTrack(ref, track);
    if (current != null) showTrackSoundSheet(context, ref, current);
  }),
);

Future<void> _changeInstrument(
  BuildContext context,
  WidgetRef ref,
  SongTrack track,
) async {
  final HarmonyLaneInstrument? instrument = await promptHarmonyLaneInstrument(
    context,
  );
  if (instrument == null || !context.mounted) return;
  final changed = ref
      .read(songwriterProvider.notifier)
      .setHarmonyLaneInstrument(
        sectionId: track.section.id,
        laneId: track.lane.id,
        instrument: instrument,
      );
  if (!changed) {
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      const SnackBar(
        content: Text('This track or one of its voicings changed.'),
      ),
    );
  }
}

SheetAction _recordOrImport(
  BuildContext context,
  WidgetRef ref,
  SongTrack track,
  VoidCallback Function(VoidCallback) shown,
) {
  final taken = {
    for (final block in track.lane.blocks)
      for (var bar = block.startBar; bar < block.endBar; bar++) bar,
  };
  final free = [
    for (var bar = 0; bar < track.section.lengthBars; bar++)
      if (!taken.contains(bar)) bar,
  ].firstOrNull;
  return SheetAction(
    key: Key('trackRecord_${track.lane.id}'),
    label: 'Record or import…',
    icon: Icons.mic,
    value: free == null ? null : 'bar ${free + 1}',
    disabledReason: free == null ? 'No free bar in this section' : null,
    onTap: shown(
      () => showSongwriterAudioPicker(
        ref,
        context: context,
        sectionId: track.section.id,
        laneId: track.lane.id,
        startBar: free!,
        sectionLengthBars: track.section.lengthBars,
      ),
    ),
  );
}

/// [sources] by ID, with their place among the chord tracks where two share a
/// name.
Map<String, String> _namedApart(
  WidgetRef ref,
  SongSection section,
  List<SongLane> sources,
) {
  final chords = [
    for (final lane in section.lanes)
      if (lane.kind == SongLaneKind.harmony) lane.id,
  ];
  final names = [
    for (final source in sources) laneNameNow(ref, section, source),
  ];
  return {
    for (final (index, source) in sources.indexed)
      source.id: names.where((name) => name == names[index]).length == 1
          ? names[index]
          : '${names[index]} (${chords.indexOf(source.id) + 1})',
  };
}

/// The chord track a rhythm without one can play.
SheetAction _plays(
  BuildContext context,
  WidgetRef ref,
  SongTrack track,
  VoidCallback Function(VoidCallback) shown,
) {
  final sources = availableGuitarStrumHarmonyLanes(
    track.section,
    excludingLaneId: track.lane.id,
  );
  return SheetAction(
    key: Key('strumAnchor_${track.lane.id}'),
    label: 'Plays…',
    icon: Icons.grid_on_rounded,
    value: 'None',
    disabledReason: sources.isEmpty
        ? 'No chord track without a rhythm here'
        : null,
    onTap: shown(
      () => _chooseValue(
        context,
        title: 'Plays',
        subtitle: '${track.name} takes its chords from',
        current: null,
        choices: _namedApart(ref, track.section, sources),
        onSelected: (sourceId) => ref
            .read(songwriterProvider.notifier)
            .setLaneAnchorLane(
              sectionId: track.section.id,
              laneId: track.lane.id,
              harmonyLaneId: sourceId,
            ),
      ),
    ),
  );
}

/// Picks one of [choices]; the [current] one is checked.
Future<void> _chooseValue<T>(
  BuildContext context, {
  required String title,
  required String subtitle,
  required T? current,
  required Map<T, String> choices,
  required ValueChanged<T> onSelected,
}) => showActionSheet(
  context: context,
  title: title,
  subtitle: subtitle,
  groups: [
    SheetActionGroup([
      for (final MapEntry(key: value, value: name) in choices.entries)
        SheetAction(
          key: Key('choice_$name'),
          label: name,
          selected: value == current,
          onTap: () => onSelected(value),
        ),
    ]),
  ],
);
