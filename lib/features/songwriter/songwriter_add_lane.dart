/// Adding tracks to a Writer section: the sheet that offers them, what each
/// choice creates, and the row at the foot of a section that opens it.
library;

import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/songwriter.dart';
import '../../models/harmony_lane_instrument.dart';
import '../../schema/rules/songwriter_track_rules.dart';
import '../../store/settings_store.dart';
import '../../store/songwriter_store.dart';
import '../../theme/studio_theme.dart';
import '../../ui/action_sheet.dart';
import 'songwriter_lane_sheet.dart' show guitarToneNames, melodySoundNames;
import 'songwriter_section_lyrics.dart';
import 'songwriter_track.dart';

/// The name a section goes by where it has none of its own.
String sectionTitle(SongSection section) =>
    (section.label?.isNotEmpty ?? false) ? section.label! : 'Section';

/// Opens the choice of a track for [section]: first the song's tracks it does
/// not have yet, which go on here with their sound and rhythm, then the new
/// ones. Every choice is one tap: the instrument of a chord or note track is
/// picked here, not in a second step.
Future<void> showAddTrackSheet(
  BuildContext context,
  WidgetRef ref,
  SongSection section,
) {
  final sectionId = section.id;
  final inThisSong = _songTrackActions(ref, sectionId);
  return showActionSheet(
    context: context,
    title: 'Add track to ${sectionTitle(section)}',
    groups: [
      if (inThisSong.isNotEmpty)
        SheetActionGroup(inThisSong, title: 'In this song'),
      SheetActionGroup(
        [
          SheetAction(
            key: const Key('addDrumLaneSheetAction'),
            label: 'Drums',
            icon: Icons.graphic_eq,
            onTap: () => _addDrumTrack(ref, sectionId),
          ),
          SheetAction(
            key: const Key('addAudioLaneSheetAction'),
            label: 'Audio',
            icon: Icons.mic,
            value: 'record or import',
            onTap: () => ref
                .read(songwriterProvider.notifier)
                .addLane(
                  sectionId: sectionId,
                  kind: SongLaneKind.audio,
                  newTrack: true,
                ),
          ),
        ],
        title: inThisSong.isEmpty ? null : 'New',
        detail: (run) => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _InstrumentChoice(
              kind: 'Chords',
              icon: Icons.layers_outlined,
              keyPrefix: 'addHarmonyLaneSheetAction',
              onPick: (instrument) =>
                  run(() => _addChordTrack(ref, sectionId, instrument)),
            ),
            _InstrumentChoice(
              kind: 'Notes',
              icon: Icons.music_note_outlined,
              keyPrefix: 'addMelodyLaneSheetAction',
              onPick: (instrument) =>
                  run(() => _addNoteTrack(ref, sectionId, instrument)),
            ),
          ],
        ),
      ),
    ],
  );
}

/// One row for each track of the song that [sectionId] does not have, as it is
/// in the nearest section that has it. Two of one name also say which section
/// that is.
List<SheetAction> _songTrackActions(WidgetRef ref, String sectionId) {
  final project = ref.read(songwriterProvider);
  final notifier = ref.read(songwriterProvider.notifier);
  final index = project.sections.indexWhere((s) => s.id == sectionId);
  if (index < 0) return const [];
  final defaultInstrument =
      notifier.projectDefaultHarmonyInstrumentForSelectedProject;
  final guitarTone = ref.read(settingsProvider).guitarTone;
  final missing = [
    for (final track in songTracks(project.sections))
      if (const [
            SongLaneKind.harmony,
            SongLaneKind.melody,
            SongLaneKind.drum,
            SongLaneKind.audio,
          ].contains(track.kind) &&
          laneOfTrack(project.sections[index], track.id) == null)
        (id: track.id, from: track.nearestTo(index)),
  ];
  return [
    for (final (:id, :from) in missing)
      () {
        final track = SongTrack(
          section: from.section,
          lane: from.lane,
          defaultInstrument: defaultInstrument,
        );
        final rhythmId = trackRhythmPattern(from.section, from.lane)?.patternId;
        final sharesName =
            missing
                .where(
                  (other) =>
                      laneDisplayName(other.from.section, other.from.lane) ==
                      track.name,
                )
                .length >
            1;
        final note = [
          if (track.kind == SongLaneKind.harmony)
            track.isGuitarChords
                ? guitarToneNames[guitarTone]
                : melodySoundNames[MelodyLaneSound.piano]
          else if (track.kind == SongLaneKind.melody)
            melodySoundNames[from.lane.melodySound],
          project.guitarStrumPatterns
              .where((pattern) => pattern.id == rhythmId)
              .firstOrNull
              ?.name,
          if (sharesName) sectionDisplayName(from.section, from.sectionIndex),
        ].nonNulls.join(' · ');
        return SheetAction(
          key: Key('addSongTrack_$id'),
          label: track.name,
          icon: track.icon,
          note: note.isEmpty ? null : note,
          onTap: () => notifier.addSongTrack(sectionId: sectionId, trackId: id),
        );
      }(),
  ];
}

/// The section as it is now, or null when it has been deleted meanwhile.
SongSection? _section(WidgetRef ref, String sectionId) => ref
    .read(songwriterProvider)
    .sections
    .where((section) => section.id == sectionId)
    .firstOrNull;

void _addChordTrack(
  WidgetRef ref,
  String sectionId,
  HarmonyLaneInstrument instrument,
) {
  if (_section(ref, sectionId) == null) return;
  ref
      .read(songwriterProvider.notifier)
      .addLane(
        sectionId: sectionId,
        kind: SongLaneKind.harmony,
        harmonyInstrument: instrument,
        newTrack: true,
      );
}

/// Adds a note track with an empty one-bar pattern to open and write in.
void _addNoteTrack(
  WidgetRef ref,
  String sectionId,
  HarmonyLaneInstrument instrument,
) {
  if (_section(ref, sectionId) == null) return;
  final notifier = ref.read(songwriterProvider.notifier);
  notifier.runHistoryGroup(() {
    final laneId = notifier.addLane(
      sectionId: sectionId,
      kind: SongLaneKind.melody,
      newTrack: true,
    );
    if (laneId.isEmpty) return;
    if (instrument == HarmonyLaneInstrument.fretboard) {
      notifier.setMelodyLaneSound(
        sectionId: sectionId,
        laneId: laneId,
        sound: MelodyLaneSound.cleanGuitar,
      );
    }
    notifier.addMelodyBlock(
      sectionId: sectionId,
      laneId: laneId,
      patternId: notifier.addMelodyPattern(
        name: 'Melody',
        lengthTicks: ref.read(songwriterProvider).config.measureTicks,
      ),
      startBar: 0,
      spanBars: 1,
    );
  });
}

/// Adds a drum track with one empty pattern across the section.
void _addDrumTrack(WidgetRef ref, String sectionId) {
  final section = _section(ref, sectionId);
  if (section == null) return;
  final notifier = ref.read(songwriterProvider.notifier);
  notifier.runHistoryGroup(() {
    final laneId = notifier.addLane(
      sectionId: sectionId,
      kind: SongLaneKind.drum,
      newTrack: true,
    );
    if (laneId.isEmpty) return;
    notifier.addDrumBlock(
      sectionId: sectionId,
      laneId: laneId,
      patternId: notifier.addDrumPattern(name: 'Pattern'),
      startBar: 0,
      spanBars: section.lengthBars,
    );
  });
}

/// A kind of track and the two instruments it can be made for.
class _InstrumentChoice extends StatelessWidget {
  const _InstrumentChoice({
    required this.kind,
    required this.icon,
    required this.keyPrefix,
    required this.onPick,
  });
  final String kind;
  final IconData icon;
  final String keyPrefix;
  final ValueChanged<HarmonyLaneInstrument> onPick;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
    child: Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 8,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: StudioPalette.of(context).textPrimary),
            const SizedBox(width: 16),
            // One width for every kind, so that the rows wrap together. The
            // two buttons say the kind with the instrument.
            ConstrainedBox(
              constraints: BoxConstraints(
                minWidth: MediaQuery.textScalerOf(context).scale(54),
              ),
              child: ExcludeSemantics(
                child: Text(kind, style: const TextStyle(fontSize: 16)),
              ),
            ),
          ],
        ),
        Wrap(
          spacing: 8,
          children: [
            for (final (instrument, icon, label) in const [
              (
                HarmonyLaneInstrument.fretboard,
                Icons.grid_on_rounded,
                'Guitar',
              ),
              (HarmonyLaneInstrument.piano, Icons.piano_outlined, 'Piano'),
            ])
              OutlinedButton.icon(
                key: Key('${keyPrefix}_${instrument.name}'),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(44, 44),
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                ),
                onPressed: () => onPick(instrument),
                icon: Icon(icon, size: 18),
                label: Text(label, semanticsLabel: '$kind, $label'),
              ),
          ],
        ),
      ],
    ),
  );
}

Future<HarmonyLaneInstrument?> promptHarmonyLaneInstrument(
  BuildContext context,
) => showStudioModalBottomSheet<HarmonyLaneInstrument>(
  context: context,
  isScrollControlled: true,
  builder: (context) => SafeArea(
    child: SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 28),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Choose a Harmony instrument',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          Text(
            'All chords in this lane will use the selected instrument.',
            style: TextStyle(
              color: StudioPalette.of(context).textMuted,
              fontSize: 12,
            ),
          ),
          const SizedBox(height: 8),
          for (final instrument in HarmonyLaneInstrument.values)
            ListTile(
              key: Key('harmonyInstrumentOption_${instrument.name}'),
              leading: Icon(
                instrument == HarmonyLaneInstrument.piano
                    ? Icons.piano
                    : Icons.music_note,
                color: StudioPalette.of(context).sky,
              ),
              title: Text(
                instrument == HarmonyLaneInstrument.piano
                    ? 'Piano'
                    : 'Fretboard',
              ),
              onTap: () => Navigator.of(context).pop(instrument),
            ),
          TextButton(
            key: const Key('harmonyInstrumentCancel'),
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
        ],
      ),
    ),
  ),
);

/// The foot of one section instance: the row that adds a track, then the
/// verse's lyrics. A repeated section draws its tracks once per verse but owns
/// them once, so only the last verse offers a new one.
class SectionFooter extends ConsumerWidget {
  const SectionFooter({
    super.key,
    required this.section,
    required this.instanceIndex,
  });

  final SongSection section;
  final int instanceIndex;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lyrics = SectionLyrics(
      section: section,
      instanceIndex: instanceIndex,
    );
    final hasLyrics =
        instanceIndex < section.lyrics.length &&
        section.lyrics[instanceIndex].isNotEmpty;
    final isLastVerse = instanceIndex >= section.repeat.clamp(1, 32) - 1;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (hasLyrics) ...[const SizedBox(height: 8), lyrics],
        if (isLastVerse || !hasLyrics)
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            children: [
              if (isLastVerse)
                _FooterButton(
                  key: Key('addTrack_${section.id}'),
                  label: 'Add track',
                  onPressed: () =>
                      unawaited(showAddTrackSheet(context, ref, section)),
                )
              else
                const SizedBox.shrink(),
              if (!hasLyrics)
                _FooterButton(
                  key: Key('sectionLyrics_${section.id}_$instanceIndex'),
                  label: 'Lyrics',
                  onPressed: () => lyrics.edit(context, ref, ''),
                ),
            ],
          ),
      ],
    );
  }
}

class _FooterButton extends StatelessWidget {
  const _FooterButton({
    super.key,
    required this.label,
    required this.onPressed,
  });
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final palette = StudioPalette.of(context);
    return TextButton.icon(
      style: TextButton.styleFrom(
        foregroundColor: palette.textSecondary,
        minimumSize: const Size(44, 44),
        padding: const EdgeInsets.symmetric(horizontal: 4),
        textStyle: TextStyle(
          fontFamily: palette.fontFamily,
          fontSize: 14,
          fontWeight: FontWeight.w600,
        ),
      ),
      onPressed: onPressed,
      icon: const Icon(Icons.add, size: 18),
      label: Text(label),
    );
  }
}
