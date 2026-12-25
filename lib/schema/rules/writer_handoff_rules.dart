/// Pure rules for placing an idea from outside Writer on one of its tracks.
library;

import '../../models/harmony_lane_instrument.dart';
import '../../models/songwriter.dart';
import 'songwriter_rules.dart';

/// The block drawn over [bar] of [lane], repeats included, or null when the bar
/// is free. Its `startBar` is where that copy starts, its id the source's.
SongBlock? placementAtBar(SongSection section, SongLane? lane, int bar) =>
    lane == null
    ? null
    : tileLaneBlocks(lane, sectionLengthBars: section.lengthBars)
          .where((block) => block.startBar <= bar && bar < block.endBar)
          .firstOrNull;

/// The first free bar of [lane] from bar [from] on, then from the start of the
/// section. Null when the lane is full. A lane still to be made is all free.
int? firstFreeBar(SongSection section, SongLane? lane, {int from = 0}) {
  final start = from.clamp(0, section.lengthBars - 1);
  for (var offset = 0; offset < section.lengthBars; offset++) {
    final bar = (start + offset) % section.lengthBars;
    if (placementAtBar(section, lane, bar) == null) return bar;
  }
  return null;
}

/// Whether a new Guitar Strum lane would have chords to play in [section]:
/// null stands for a new section, which starts with one chord track on
/// [projectDefault].
bool canStartGuitarStrumLane(
  SongSection? section, {
  required HarmonyLaneInstrument projectDefault,
}) => section == null
    ? projectDefault == HarmonyLaneInstrument.fretboard
    : availableGuitarStrumHarmonyLanes(
        section,
        projectDefault: projectDefault,
      ).isNotEmpty;
