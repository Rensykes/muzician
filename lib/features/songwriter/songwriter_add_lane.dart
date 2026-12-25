/// Adding lanes to a Writer section: the menu choices and what each creates.
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/songwriter.dart';
import '../../models/harmony_lane_instrument.dart';
import '../../schema/rules/songwriter_rules.dart';
import '../../store/songwriter_store.dart';
import '../../theme/studio_theme.dart';
import 'songwriter_section_lyrics.dart';

List<PopupMenuItem<String>> laneChoices({required bool includeStrum}) => [
  for (final (value, icon, label) in [
    ('addDrumLane', Icons.graphic_eq, 'Add drum lane'),
    ('addAudioLane', Icons.mic, 'Add audio lane'),
    ('addMelodyLane', Icons.music_note, 'Add melody lane'),
    if (includeStrum)
      (
        'addGuitarStrumLane',
        Icons.music_note_outlined,
        'Add guitar strum lane',
      ),
  ])
    PopupMenuItem(
      key: Key('${value}SheetAction'),
      value: value,
      child: ListTile(leading: Icon(icon), title: Text(label), dense: true),
    ),
];

void addPatternLane(WidgetRef ref, SongSection section, String value) {
  final notifier = ref.read(songwriterProvider.notifier);
  final (kind, label) = switch (value) {
    'addDrumLane' => (SongLaneKind.drum, 'Beat'),
    'addAudioLane' => (SongLaneKind.audio, 'Sample'),
    'addMelodyLane' => (SongLaneKind.melody, 'Melody'),
    'addGuitarStrumLane' => (SongLaneKind.guitarStrum, 'Guitar Strum'),
    _ => throw ArgumentError.value(value, 'value'),
  };
  notifier.runHistoryGroup(() {
    final id = notifier.addLane(
      sectionId: section.id,
      kind: kind,
      label: label,
    );
    if (id.isEmpty || kind == SongLaneKind.audio) return;
    final ticks = ref.read(songwriterProvider).config.measureTicks;
    if (kind == SongLaneKind.drum) {
      notifier.addDrumBlock(
        sectionId: section.id,
        laneId: id,
        patternId: notifier.addDrumPattern(name: 'Pattern'),
        startBar: 0,
        spanBars: section.lengthBars,
      );
    } else if (kind == SongLaneKind.melody) {
      notifier.addMelodyBlock(
        sectionId: section.id,
        laneId: id,
        patternId: notifier.addMelodyPattern(
          name: 'Melody',
          lengthTicks: ticks,
        ),
        startBar: 0,
        spanBars: 1,
      );
    } else {
      notifier.addGuitarStrumBlock(
        sectionId: section.id,
        laneId: id,
        patternId: notifier.addGuitarStrumPattern(
          name: 'Strum',
          lengthTicks: ticks,
        ),
        startBar: 0,
        spanBars: section.lengthBars,
      );
    }
  });
}

Future<void> addHarmonyLane(
  BuildContext context,
  WidgetRef ref,
  String sectionId,
) async {
  final instrument = await promptHarmonyLaneInstrument(context);
  if (instrument == null || !context.mounted) return;
  final section = ref
      .read(songwriterProvider)
      .sections
      .where((s) => s.id == sectionId)
      .firstOrNull;
  if (section == null) return;
  final count = section.lanes
      .where((l) => l.kind == SongLaneKind.harmony)
      .length;
  ref
      .read(songwriterProvider.notifier)
      .addLane(
        sectionId: sectionId,
        kind: SongLaneKind.harmony,
        harmonyInstrument: instrument,
        label: harmonyLaneFallbackLabel(count),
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

/// The foot of one section instance: the row that adds a lane, then the
/// verse's lyrics. Always mounted; it decides what to show, so the section
/// instance does not have to know.
class SectionFooter extends ConsumerWidget {
  const SectionFooter({
    super.key,
    required this.section,
    required this.instanceIndex,
    required this.hasHarmonyRow,
  });

  final SongSection section;
  final int instanceIndex;

  /// Whether the instance draws a Harmony row, placeholder included.
  final bool hasHarmonyRow;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final flow = StudioPalette.of(context).isStudio;
    final emptyLyrics =
        instanceIndex >= section.lyrics.length ||
        section.lyrics[instanceIndex].isEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        // Free-text lyrics for this verse — decoupled from bars.
        if (flow && !hasHarmonyRow)
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(
                child: TextButton.icon(
                  style: TextButton.styleFrom(padding: EdgeInsets.zero),
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('Add Harmony'),
                  onPressed: () => addHarmonyLane(context, ref, section.id),
                ),
              ),
              Flexible(
                child: PopupMenuButton<String>(
                  tooltip: 'Add lane',
                  onSelected: (value) {
                    if (value == 'lyrics') {
                      SectionLyrics(
                        section: section,
                        instanceIndex: instanceIndex,
                      ).edit(context, ref, '');
                    } else {
                      addPatternLane(ref, section, value);
                    }
                  },
                  itemBuilder: (_) => [
                    ...laneChoices(includeStrum: false),
                    if (emptyLyrics)
                      PopupMenuItem(
                        key: Key('sectionLyrics_${section.id}_$instanceIndex'),
                        value: 'lyrics',
                        child: const ListTile(
                          leading: Icon(Icons.lyrics_outlined),
                          title: Text('Add lyrics'),
                        ),
                      ),
                  ],
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 44),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.add, size: 17),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            'Add lane',
                            style: TextStyle(
                              color: StudioPalette.of(context).textSecondary,
                              fontSize: 14,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        if (!(flow && !hasHarmonyRow && emptyLyrics)) ...[
          const SizedBox(height: 8),
          SectionLyrics(section: section, instanceIndex: instanceIndex),
        ],
      ],
    );
  }
}
