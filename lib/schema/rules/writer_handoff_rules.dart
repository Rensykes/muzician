/// Pure rules for placing an idea from outside Writer on one of its tracks.
library;

import '../../models/harmony_lane_instrument.dart';
import '../../models/songwriter.dart';
import 'songwriter_rules.dart';

/// The first block drawn over the [spanBars] bars of [lane] from [bar], repeats
/// included, or null when they are free. Its `startBar` is where that copy
/// starts, its id the source's.
SongBlock? placementAtBar(
  SongSection section,
  SongLane? lane,
  int bar, {
  int spanBars = 1,
}) {
  if (lane == null) return null;
  SongBlock? first;
  for (final block in tileLaneBlocks(
    lane,
    sectionLengthBars: section.lengthBars,
  )) {
    if (block.startBar < bar + spanBars &&
        bar < block.endBar &&
        (first == null || block.startBar < first.startBar)) {
      first = block;
    }
  }
  return first;
}

/// Whether a new block of [spanBars] bars can start at [bar] of [lane]. A lane
/// still to be made is all free. On a melody lane that repeats, a block that
/// would move the copies cannot.
bool canPlaceAt(
  SongSection section,
  SongLane? lane,
  int bar, {
  int spanBars = 1,
}) =>
    bar >= 0 &&
    bar + spanBars <= section.lengthBars &&
    (lane == null ||
        (lane.kind == SongLaneKind.melody
            ? isValidMelodyPlacement(
                section: section,
                lane: lane,
                candidate: SongBlock(id: '', startBar: bar, spanBars: spanBars),
              )
            : placementAtBar(section, lane, bar, spanBars: spanBars) == null));

/// The first bar of [lane] from bar [from] on, then from the start of the
/// section, where [spanBars] bars in a row are free. Null when there is none.
int? firstFreeBar(
  SongSection section,
  SongLane? lane, {
  int from = 0,
  int spanBars = 1,
}) {
  final start = from.clamp(0, section.lengthBars - 1);
  for (var offset = 0; offset < section.lengthBars; offset++) {
    final bar = (start + offset) % section.lengthBars;
    if (canPlaceAt(section, lane, bar, spanBars: spanBars)) return bar;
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
