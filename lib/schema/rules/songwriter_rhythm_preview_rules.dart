/// What a rhythm sounds like on a chord track, without touching the song.
library;

import '../../models/harmony_lane_instrument.dart';
import '../../models/save_system.dart';
import '../../models/songwriter.dart';
import 'songwriter_playback_rules.dart';
import 'songwriter_rhythm_rules.dart' show chordTrackPlaces;
import 'songwriter_rules.dart';

/// The events of [bars] bars in which a chord track plays [pattern] on one held
/// chord: its first one in [sectionId], else in the nearest section that has
/// one, else the first chord of the key. Null as [pattern] plays the chord once
/// per bar.
///
/// It sounds as playback would, with the track's instrument, sound, level and
/// pan, also when the track is muted. Without [harmonyLaneId] a guitar plays.
List<SongwriterPlaybackEvent> rhythmPreviewEvents(
  SongwriterProjectSnapshot project,
  List<SaveEntry> saves, {
  required String? projectId,
  required List<SaveFolder> folders,
  required String sectionId,
  required String? harmonyLaneId,
  required GuitarStrumPattern? pattern,
  required bool replacesHit,
  required HarmonyLaneInstrument projectDefault,
  int bars = 1,
}) {
  final places = chordTrackPlaces(
    project,
    sectionId: sectionId,
    harmonyLaneId: harmonyLaneId ?? '',
  );
  final at = places.indexWhere((place) => place.section.id == sectionId);
  final here = at < 0 ? null : places[at];
  final nearest = [
    for (final (index, place) in places.indexed)
      (distance: (index - at).abs(), place: place),
  ]..sort((a, b) => a.distance.compareTo(b.distance));
  final track =
      here?.lane ??
      const SongLane(
        id: 'preview-chords',
        kind: SongLaneKind.harmony,
        order: 0,
        harmonyInstrument: HarmonyLaneInstrument.fretboard,
      );
  final rhythm = here?.section.lanes
      .where(
        (lane) =>
            lane.kind == SongLaneKind.guitarStrum &&
            lane.anchorLaneId == track.id,
      )
      .firstOrNull;
  final measureTicks = project.config.measureTicks;

  List<SongwriterPlaybackEvent> playing(SongBlock chord) {
    final section = SongSection(
      id: 'preview',
      lengthBars: bars,
      order: 0,
      lanes: [
        track.copyWith(muted: false, repeat: 1, blocks: [chord]),
        if (pattern != null)
          SongLane(
            id: 'preview-rhythm',
            kind: SongLaneKind.guitarStrum,
            order: 1,
            anchorLaneId: track.id,
            volume: rhythm?.volume ?? track.volume,
            pan: rhythm?.pan ?? track.pan,
            rhythmReplacesHit: replacesHit,
            blocks: [
              SongBlock(
                id: 'preview-pattern',
                startBar: 0,
                spanBars: bars,
                patternId: pattern.id,
              ),
            ],
          ),
      ],
    );
    return flattenPlaybackEvents(
      project.copyWith(sections: [section], guitarStrumPatterns: [?pattern]),
      saves,
      projectId: projectId,
      folders: folders,
      projectDefaultHarmonyInstrument: projectDefault,
    );
  }

  for (final (distance: _, :place) in nearest) {
    final blocks = [...place.lane.blocks]
      ..sort((a, b) => a.startBar.compareTo(b.startBar));
    for (final block in blocks) {
      if (block.isSilent) continue;
      final segments = [...block.chordSegments]
        ..sort((a, b) => a.startTick.compareTo(b.startTick));
      final events = playing(
        block.copyWith(
          startBar: 0,
          spanBars: bars,
          chordSegments: [
            if (segments.isNotEmpty)
              segments.first.copyWith(
                startTick: 0,
                spanTicks: bars * measureTicks,
              ),
          ],
        ),
      );
      if (events.isNotEmpty) return events;
    }
  }
  final key = project.config;
  final tonic =
      diatonicTriads(
        key.keyRoot ?? 0,
        key.keyScaleName ?? 'major',
      ).firstOrNull ??
      diatonicTriads(key.keyRoot ?? 0, 'major').first;
  return playing(
    makeHarmonyBlock(
      startBar: 0,
      spanBars: bars,
      chordSymbol: tonic.symbol,
      chordQuality: tonic.quality,
      chordRootPc: tonic.rootPc,
      chordNotes: tonic.notes,
    ),
  );
}
