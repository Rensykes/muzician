/// Per-section mixer: a volume / pan / mute strip for every track of a
/// section, in the order of the sheet, and one for the rhythm of a chord track
/// under it. Voicing lanes sound as part of their chord track (see
/// [mixGoverningLane]), so they get a strip only when they lost it.
///
/// Pure store UI — controls write through [SongwriterNotifier.setLaneVolume],
/// [SongwriterNotifier.setLanePan] and [SongwriterNotifier.setLaneMuted]; the
/// transport picks the values up on the next play (events and the audio clip
/// schedule are computed at start). Sliders keep the drag value locally and
/// commit to the store on release, so a drag doesn't rebuild the whole
/// songwriter screen per frame.
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/songwriter.dart';
import '../../schema/rules/songwriter_rules.dart';
import '../../store/songwriter_store.dart';
import '../../theme/studio_theme.dart';
import '../../ui/core/muzician_dialog.dart';
import '../_mockup_shell.dart';
import 'songwriter_track.dart';

/// Pan values closer to center than this snap to exactly 0.0.
const _panSnapThreshold = 0.08;

Future<void> showSongwriterMixerSheet(
  BuildContext context, {
  required String sectionId,
  String title = 'Mixer',
}) {
  return showWidgetSheet(
    context: context,
    title: title,
    child: SongwriterMixerSheet(sectionId: sectionId),
  );
}

/// Rename dialog for a track. Empty input clears the label back to the kind
/// fallback ("Chords", "Drums", …). Shared by the mixer strips and the track
/// sheet.
void showLaneRenameDialog(
  BuildContext context,
  WidgetRef ref, {
  required String sectionId,
  required SongLane lane,
}) {
  final controller = TextEditingController(text: lane.label ?? '');
  showStudioDialog<void>(
    context: context,
    builder: (context) => MuzicianDialog(
      title: 'Track name',
      content: TextField(
        key: const Key('laneRenameField'),
        controller: controller,
        autofocus: true,
        style: TextStyle(color: StudioPalette.of(context).textPrimary),
        decoration: const InputDecoration(hintText: 'Lead vocal, Guitars…'),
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
                  sectionId: sectionId,
                  laneId: lane.id,
                  label: controller.text,
                );
            Navigator.pop(context);
          },
        ),
      ],
    ),
  );
}

class SongwriterMixerSheet extends ConsumerWidget {
  const SongwriterMixerSheet({super.key, required this.sectionId});
  final String sectionId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final section = ref.watch(
      songwriterProvider.select(
        (p) => p.sections.firstWhere(
          (s) => s.id == sectionId,
          orElse: () => const SongSection(id: '', lengthBars: 0, order: 0),
        ),
      ),
    );
    if (section.id.isEmpty) return const SizedBox.shrink();

    final defaultInstrument = watchDefaultHarmonyInstrument(ref);
    final tracks = sectionTracks(section, defaultInstrument);
    _MixerStrip strip(SongLane lane, {bool rhythm = false}) => _MixerStrip(
      key: ValueKey(lane.id),
      track: SongTrack(
        section: section,
        lane: lane,
        defaultInstrument: defaultInstrument,
      ),
      rhythm: rhythm,
    );
    final strips = [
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

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (strips.isEmpty)
              Padding(
                padding: EdgeInsets.symmetric(vertical: 24),
                child: Text(
                  'No tracks in this section yet.',
                  style: TextStyle(color: StudioPalette.of(context).textMuted),
                ),
              )
            else
              ...strips,
          ],
        ),
      ),
    );
  }
}

class _MixerStrip extends ConsumerStatefulWidget {
  const _MixerStrip({super.key, required this.track, required this.rhythm});
  final SongTrack track;

  /// The rhythm of the chord track above it.
  final bool rhythm;

  @override
  ConsumerState<_MixerStrip> createState() => _MixerStripState();
}

class _MixerStripState extends ConsumerState<_MixerStrip> {
  // Live drag values — shown while the finger is down, committed to the
  // store (one write) on release.
  double? _dragVolume;
  double? _dragPan;

  static double _snapPan(double v) => v.abs() < _panSnapThreshold ? 0.0 : v;

  @override
  Widget build(BuildContext context) {
    final lane = widget.track.lane;
    final sectionId = widget.track.section.id;
    final name = widget.rhythm
        ? ['Rhythm', ?rhythmCustomName(lane)].join(' · ')
        : widget.track.name;
    final notifier = ref.read(songwriterProvider.notifier);
    final volume = _dragVolume ?? lane.volume;
    final pan = _dragPan ?? lane.pan;
    final strip = Container(
      padding: EdgeInsets.fromLTRB(widget.rhythm ? 24 : 0, 8, 0, 8),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(color: StudioPalette.of(context).glassBorder),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                widget.track.icon,
                size: 15,
                color: StudioPalette.of(context).textSecondary,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: GestureDetector(
                  key: Key('mixerRename_${lane.id}'),
                  behavior: HitTestBehavior.opaque,
                  onTap: () => showLaneRenameDialog(
                    context,
                    ref,
                    sectionId: sectionId,
                    lane: lane,
                  ),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 44),
                    child: Row(
                      children: [
                        Flexible(
                          child: Text(
                            name,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: StudioPalette.of(context).textPrimary,
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        const SizedBox(width: 5),
                        Icon(
                          Icons.edit_outlined,
                          size: 12,
                          color: StudioPalette.of(context).textMuted,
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
                tooltip: '${lane.muted ? 'Unmute' : 'Mute'} $name',
                icon: Icon(
                  lane.muted
                      ? Icons.volume_off_outlined
                      : Icons.volume_up_outlined,
                  color: lane.muted
                      ? StudioPalette.of(context).orange
                      : StudioPalette.of(context).textMuted,
                ),
                onPressed: () => notifier.setLaneMuted(
                  sectionId: sectionId,
                  laneId: lane.id,
                  muted: !lane.muted,
                ),
              ),
            ],
          ),
          _LabeledSlider(
            label: 'Vol',
            child: Slider(
              key: Key('mixerVolume_${lane.id}'),
              value: volume,
              onChanged: (v) => setState(() => _dragVolume = v),
              onChangeEnd: (v) {
                notifier.setLaneVolume(
                  sectionId: sectionId,
                  laneId: lane.id,
                  volume: v,
                );
                setState(() => _dragVolume = null);
              },
            ),
          ),
          _LabeledSlider(
            label: 'Pan',
            trailing: pan == 0.0
                ? 'C'
                : '${pan < 0 ? 'L' : 'R'}${(pan.abs() * 100).round()}',
            child: Slider(
              key: Key('mixerPan_${lane.id}'),
              min: -1.0,
              max: 1.0,
              value: pan,
              onChanged: (v) => setState(() => _dragPan = _snapPan(v)),
              onChangeEnd: (v) {
                notifier.setLanePan(
                  sectionId: sectionId,
                  laneId: lane.id,
                  pan: _snapPan(v),
                );
                setState(() => _dragPan = null);
              },
            ),
          ),
        ],
      ),
    );
    return lane.muted ? Opacity(opacity: 0.45, child: strip) : strip;
  }
}

class _LabeledSlider extends StatelessWidget {
  const _LabeledSlider({
    required this.label,
    required this.child,
    this.trailing,
  });
  final String label;
  final Widget child;
  final String? trailing;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        SizedBox(
          width: 30,
          child: Text(
            label,
            style: TextStyle(
              color: StudioPalette.of(context).textMuted,
              fontSize: 11,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        Expanded(
          child: SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: 2,
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
              overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
            ),
            child: child,
          ),
        ),
        SizedBox(
          width: 32,
          child: Text(
            trailing ?? '',
            textAlign: TextAlign.right,
            style: TextStyle(
              color: StudioPalette.of(context).textMuted,
              fontSize: 10,
            ),
          ),
        ),
      ],
    );
  }
}
