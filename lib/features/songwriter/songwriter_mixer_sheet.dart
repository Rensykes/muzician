/// The mixer: a volume / pan / mute strip for every track, in the order of the
/// section, and one for the rhythm of a chord track under it. Voicing lanes
/// sound as part of their chord track (see [mixGoverningLane]), so they get a
/// strip only when they lost it.
///
/// It sets a section or the whole song. There, a track is one strip for all the
/// sections that have it; where they differ the strip says so, and nothing is
/// written until the user moves something.
///
/// Controls write to the project, one undo step each; the transport picks the
/// values up on the next play (events and the audio clip schedule are computed
/// at start). Sliders keep the drag value locally and commit to the store on
/// release, so a drag doesn't rebuild the whole songwriter screen per frame.
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/harmony_lane_instrument.dart';
import '../../models/songwriter.dart';
import '../../schema/rules/songwriter_name_rules.dart' show songTrackName;
import '../../schema/rules/songwriter_rules.dart';
import '../../schema/rules/songwriter_track_rules.dart'
    show songTracks, trackAnchor;
import '../../store/songwriter_store.dart';
import '../../theme/studio_theme.dart';
import '../../ui/core/muzician_dialog.dart';
import '../_mockup_shell.dart';
import 'songwriter_track.dart';
import 'songwriter_track_scope.dart';

/// Pan values closer to center than this snap to exactly 0.0.
const _panSnapThreshold = 0.08;

/// Opens the mixer on [sectionId], from where it can be widened to the whole
/// song. Without a section it is the song's.
Future<void> showSongwriterMixerSheet(
  BuildContext context, {
  String? sectionId,
}) {
  return showWidgetSheet(
    context: context,
    title: 'Mixer',
    child: SongwriterMixerSheet(sectionId: sectionId),
  );
}

/// Rename dialog for a track. It holds the name the user or a file gave it;
/// without one the field is empty over the automatic name, which comes back
/// when a name is taken away. A track of several sections asks where the name
/// counts, starting from [wholeSong]. Shared by the mixer strips and the track
/// sheet.
void showLaneRenameDialog(
  BuildContext context,
  WidgetRef ref,
  SongTrack track, {
  bool wholeSong = false,
}) {
  var everywhere = wholeSong;
  final controller = TextEditingController(
    text: [if (wholeSong) ...track.places else track]
        .map((place) => givenLaneName(place.lane))
        .nonNulls
        .firstOrNull,
  );
  final automatic = SongTrack(
    project: track.project,
    section: track.section,
    lane: track.lane.copyWith(clearLabel: true),
    defaultInstrument: track.defaultInstrument,
  ).name;
  showStudioDialog<void>(
    context: context,
    builder: (context) => MuzicianDialog(
      title: 'Track name',
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (track.places.length > 1)
              StatefulBuilder(
                builder: (context, setState) => TrackScopeChoice(
                  padding: const EdgeInsets.only(bottom: 8),
                  wholeSong: everywhere,
                  onChanged: (value) => setState(() => everywhere = value),
                ),
              ),
            TextField(
              key: const Key('laneRenameField'),
              controller: controller,
              autofocus: true,
              style: TextStyle(color: StudioPalette.of(context).textPrimary),
              decoration: InputDecoration(hintText: automatic),
            ),
          ],
        ),
      ),
      actions: [
        MuzicianDialogButton('Cancel', onPressed: () => Navigator.pop(context)),
        MuzicianDialogButton(
          'Save',
          emphasis: MuzicianDialogEmphasis.primary,
          onPressed: () {
            ref
                .read(songwriterProvider.notifier)
                .renameLane(
                  sectionId: track.section.id,
                  laneId: track.lane.id,
                  label: controller.text,
                  wholeSong: everywhere,
                );
            Navigator.pop(context);
          },
        ),
      ],
    ),
  );
}

class SongwriterMixerSheet extends ConsumerStatefulWidget {
  const SongwriterMixerSheet({super.key, this.sectionId});

  /// The section it was opened from; null when it was opened for the song.
  final String? sectionId;

  @override
  ConsumerState<SongwriterMixerSheet> createState() =>
      _SongwriterMixerSheetState();
}

class _SongwriterMixerSheetState extends ConsumerState<SongwriterMixerSheet> {
  late bool _wholeSong = widget.sectionId == null;

  @override
  Widget build(BuildContext context) {
    final project = ref.watch(songwriterProvider);
    final defaultInstrument = watchDefaultHarmonyInstrument(ref);
    final sections = project.sections;
    final index = sections.indexWhere((s) => s.id == widget.sectionId);
    // The section can go away under the sheet, with an Undo for example.
    if (widget.sectionId != null && index < 0) return const SizedBox.shrink();

    final strips = _wholeSong
        ? _songStrips(project, defaultInstrument)
        : _sectionStrips(project, sections[index], defaultInstrument);
    final palette = StudioPalette.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (index >= 0 && sections.length > 1)
            TrackScopeChoice(
              wholeSong: _wholeSong,
              onChanged: (value) => setState(() => _wholeSong = value),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
            child: Text(
              !_wholeSong
                  ? sectionDisplayName(sections[index], index)
                  : sections.length == 1
                  ? sectionDisplayName(sections.single, 0)
                  : 'All ${sections.length} sections',
              key: const Key('mixerScope'),
              style: TextStyle(color: palette.textSecondary, fontSize: 13),
            ),
          ),
          if (strips.isEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 20, 16, 24),
              child: Text(
                _wholeSong
                    ? 'No tracks in the song yet.'
                    : 'No tracks in this section yet.',
                style: TextStyle(color: palette.textMuted),
              ),
            ),
          for (final strip in strips)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: strip,
            ),
        ],
      ),
    );
  }
}

/// The strips of [section], in the order of the sheet.
List<_MixerStrip> _sectionStrips(
  SongwriterProjectSnapshot project,
  SongSection section,
  HarmonyLaneInstrument defaultInstrument,
) {
  _MixerStrip strip(SongLane lane, {bool rhythm = false}) {
    final track = SongTrack(
      project: project,
      section: section,
      lane: lane,
      defaultInstrument: defaultInstrument,
    );
    return _MixerStrip(
      key: ValueKey(lane.id),
      places: [track],
      name: rhythm ? _rhythmName([track]) : track.name,
      rhythm: rhythm,
      wholeSong: false,
    );
  }

  final tracks = sectionTracks(project, section, defaultInstrument);
  return [
    for (final track in tracks)
      if (track.kind == SongLaneKind.harmony) ...[
        strip(track.lane),
        for (final lane in track.rhythms) strip(lane, rhythm: true),
      ],
    for (final lane in section.lanes)
      if (lane.kind == SongLaneKind.save &&
          mixGoverningLane(section, lane).id == lane.id)
        strip(lane),
    for (final track in tracks)
      if (track.kind != SongLaneKind.harmony) strip(track.lane),
  ];
}

/// One strip for each track of the song, in the same order as in a section.
List<_MixerStrip> _songStrips(
  SongwriterProjectSnapshot project,
  HarmonyLaneInstrument defaultInstrument,
) {
  SongTrack at(SongSection section, SongLane lane) => SongTrack(
    project: project,
    section: section,
    lane: lane,
    defaultInstrument: defaultInstrument,
  );

  final tracks = songTracks(project.sections);
  return [
    for (final kind in const [
      SongLaneKind.harmony,
      SongLaneKind.save,
      SongLaneKind.guitarStrum,
      SongLaneKind.melody,
      SongLaneKind.drum,
      SongLaneKind.audio,
    ])
      for (final track in tracks)
        if (track.kind == kind) ...[
          _MixerStrip(
            key: ValueKey('song_${track.id}'),
            places: [
              for (final place in track.places) at(place.section, place.lane),
            ],
            name: songTrackName(
              project,
              track,
              projectDefault: defaultInstrument,
            ),
            wholeSong: true,
          ),
          if ([
                for (final (sectionIndex: _, :section, :lane) in track.places)
                  for (final part in section.lanes)
                    if (part.kind == SongLaneKind.guitarStrum &&
                        trackAnchor(section, part)?.id == lane.id)
                      at(section, part),
              ]
              case final rhythms when rhythms.isNotEmpty)
            _MixerStrip(
              key: ValueKey('song_rhythm_${track.id}'),
              places: rhythms,
              name: _rhythmName(rhythms),
              rhythm: true,
              wholeSong: true,
            ),
        ],
  ];
}

String _rhythmName(List<SongTrack> places) => [
  'Rhythm',
  ?places.map((place) => givenLaneName(place.lane)).nonNulls.firstOrNull,
].join(' · ');

class _MixerStrip extends ConsumerStatefulWidget {
  const _MixerStrip({
    super.key,
    required this.places,
    required this.name,
    this.rhythm = false,
    required this.wholeSong,
  });

  /// What the strip sets: one track where it is in a section, or the same one
  /// in every section that has it.
  final List<SongTrack> places;
  final String name;

  /// The rhythm of the chord track above it.
  final bool rhythm;
  final bool wholeSong;

  /// Its sound in a word when its places do not all play the same.
  String? get note {
    final muted = places.where((place) => place.isMuted).length;
    if (muted == places.length) return null;
    if (muted > 0) return 'Muted in $muted of ${places.length} sections';
    final parts = {for (final place in places) place.partialSoundNote};
    return parts.length == 1 ? parts.single : 'Mixed';
  }

  @override
  ConsumerState<_MixerStrip> createState() => _MixerStripState();
}

class _MixerStripState extends ConsumerState<_MixerStrip> {
  // Live drag values — shown while the finger is down, committed to the
  // store (one write) on release.
  double? _dragVolume;
  double? _dragPan;

  static double _snapPan(double v) => v.abs() < _panSnapThreshold ? 0.0 : v;

  /// The value the places share; where they differ, their average and [mixed].
  ({double value, bool mixed}) _shared(double Function(SongLane lane) of) {
    final values = [for (final place in widget.places) of(place.lane)];
    return values.every((value) => value == values.first)
        ? (value: values.first, mixed: false)
        : (value: values.reduce((a, b) => a + b) / values.length, mixed: true);
  }

  @override
  Widget build(BuildContext context) {
    final palette = StudioPalette.of(context);
    final track = widget.places.first;
    final lane = track.lane;
    final name = widget.name;
    final note = widget.note;
    final muted = widget.places.every((place) => place.isMuted);
    final notifier = ref.read(songwriterProvider.notifier);
    final volume = _shared((lane) => lane.volume);
    final pan = _shared((lane) => lane.pan);
    final shownPan = _dragPan ?? pan.value;
    final strip = Container(
      padding: EdgeInsets.fromLTRB(widget.rhythm ? 24 : 0, 8, 0, 8),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: palette.glassBorder)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(track.icon, size: 15, color: palette.textSecondary),
              const SizedBox(width: 8),
              Expanded(
                child: GestureDetector(
                  key: Key('mixerRename_${lane.id}'),
                  behavior: HitTestBehavior.opaque,
                  onTap: () => showLaneRenameDialog(
                    context,
                    ref,
                    track,
                    wholeSong: widget.wholeSong,
                  ),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 44),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                name,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: palette.textPrimary,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            const SizedBox(width: 5),
                            Icon(
                              Icons.edit_outlined,
                              size: 12,
                              color: palette.textMuted,
                            ),
                          ],
                        ),
                        if (note != null)
                          Text(
                            note,
                            key: Key('mixerNote_${lane.id}'),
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
              IconButton(
                key: Key('mixerMute_${lane.id}'),
                constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                iconSize: 18,
                tooltip: '${muted ? 'Unmute' : 'Mute'} $name',
                icon: Icon(
                  muted ? Icons.volume_off_outlined : Icons.volume_up_outlined,
                  color: muted ? palette.orange : palette.textMuted,
                ),
                onPressed: () => setTrackMuted(
                  ref,
                  track,
                  !muted,
                  wholeSong: widget.wholeSong,
                ),
              ),
            ],
          ),
          _LabeledSlider(
            label: 'Vol',
            mixed: volume.mixed && _dragVolume == null,
            child: Slider(
              key: Key('mixerVolume_${lane.id}'),
              value: _dragVolume ?? volume.value,
              semanticFormatterCallback: volume.mixed && _dragVolume == null
                  ? (_) => 'Mixed'
                  : null,
              onChanged: (v) => setState(() => _dragVolume = v),
              onChangeEnd: (v) {
                // A touch that moved nothing sets nothing.
                if (_dragVolume == null) return;
                notifier.setLaneVolume(
                  sectionId: track.section.id,
                  laneId: lane.id,
                  volume: v,
                  wholeSong: widget.wholeSong,
                );
                setState(() => _dragVolume = null);
              },
            ),
          ),
          _LabeledSlider(
            label: 'Pan',
            mixed: pan.mixed && _dragPan == null,
            trailing: shownPan == 0.0
                ? 'C'
                : '${shownPan < 0 ? 'L' : 'R'}${(shownPan.abs() * 100).round()}',
            child: Slider(
              key: Key('mixerPan_${lane.id}'),
              min: -1.0,
              max: 1.0,
              value: shownPan,
              semanticFormatterCallback: pan.mixed && _dragPan == null
                  ? (_) => 'Mixed'
                  : null,
              onChanged: (v) => setState(() => _dragPan = _snapPan(v)),
              onChangeEnd: (v) {
                if (_dragPan == null) return;
                notifier.setLanePan(
                  sectionId: track.section.id,
                  laneId: lane.id,
                  pan: _snapPan(v),
                  wholeSong: widget.wholeSong,
                );
                setState(() => _dragPan = null);
              },
            ),
          ),
        ],
      ),
    );
    return muted ? Opacity(opacity: 0.45, child: strip) : strip;
  }
}

class _LabeledSlider extends StatelessWidget {
  const _LabeledSlider({
    required this.label,
    required this.mixed,
    required this.child,
    this.trailing,
  });
  final String label;

  /// The sections differ: the thumb is their average, drawn quieter.
  final bool mixed;
  final Widget child;
  final String? trailing;

  @override
  Widget build(BuildContext context) {
    final palette = StudioPalette.of(context);
    final scaler = MediaQuery.textScalerOf(context);
    return Row(
      children: [
        SizedBox(
          width: scaler.scale(30),
          child: Text(
            label,
            style: TextStyle(
              color: palette.textMuted,
              fontSize: 11,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        Expanded(
          child: SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: 2,
              activeTrackColor: mixed ? palette.textMuted : null,
              thumbColor: mixed ? palette.textMuted : null,
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
              overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
            ),
            child: child,
          ),
        ),
        SizedBox(
          width: scaler.scale(36),
          child: Text(
            mixed ? 'Mixed' : trailing ?? '',
            textAlign: TextAlign.right,
            style: TextStyle(color: palette.textMuted, fontSize: 11),
          ),
        ),
      ],
    );
  }
}
