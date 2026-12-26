/// Pure playback flattening for the Songwriter transport.
///
/// Turns a [SongwriterProjectSnapshot] into a sorted, tick-indexed event list
/// the transport can walk: harmony chords and save-block voicings fire as
/// per-bar stabs, or per segment when a block carries sub-bar
/// [SongBlock.chordSegments]; drum lane blocks fire their pattern hits at
/// native tick resolution.
library;

import 'dart:math' as math;

import '../../models/save_system.dart';
import '../../models/guitar_sound.dart' show GuitarTone;
import '../../models/harmony_lane_instrument.dart';
import '../../models/arrangement_content.dart';
import '../../models/songwriter.dart';
import '../../utils/guitar_synth.dart' show GuitarStrokeString, GuitarSynth;
import '../../utils/note_utils.dart';
import '../../utils/playback_voice_spec.dart';
import 'fretboard_rules.dart';
import 'piano_roll_playback_rules.dart' as timing;
import 'save_system_rules.dart' show getProjectIdForFolder;
import 'songwriter_bar_split_rules.dart' show continuesPreviousChord;
import 'songwriter_rhythm_rules.dart' show barsWithoutChordHit;
import 'songwriter_rules.dart';

/// Looping bed shape for the audio-clip audition's "with section" mode: the
/// section [loopTicks], its harmony/save voicings ([notesByTick]) and drum-lane
/// hits ([drumByTick]), all indexed from tick 0. Single source of truth shared
/// by [sectionAuditionBed] and the audition transport.
typedef SongwriterAuditionBed = ({
  int loopTicks,
  Map<int, List<int>> notesByTick,
  Map<int, List<DrumLaneId>> drumByTick,
});

/// Same-tick notes bucketed by instrument, sound and lane (volume, pan)
/// settings.
/// A guitar group with no tone of its own follows the shared preference.
typedef SongwriterNoteGroup = ({
  double volume,
  double pan,
  bool isGuitar,
  GuitarTone? guitarTone,
  List<int> midiNotes,
});

/// Same-tick drum hits bucketed by their lane's (volume, pan) mix settings.
typedef SongwriterDrumGroup = ({
  double volume,
  double pan,
  List<DrumLaneId> drumLanes,
});

/// Sequenced notes that need a duration-aware voice instead of a one-shot stab.
/// A guitar group with no explicit tone follows the shared guitar preference.
typedef SongwriterSequencedNoteGroup = ({
  double volume,
  double pan,
  bool isGuitar,
  GuitarTone? guitarTone,
  List<NotePatternNote> notes,
});

/// One stroke of a rhythm, sounding as a single voice. On guitar its [notes]
/// are in stroke order, each carrying its own onset offset and clipped
/// duration, and a null tone follows the shared preference. On piano they are
/// one chord: every note starts and ends with the first ([strokeDuration]).
typedef SongwriterStrokeGroup = ({
  double volume,
  double pan,
  bool isGuitar,
  GuitarTone? guitarTone,
  List<NotePatternNote> notes,
});

/// One audible moment on the flattened songwriter timeline.
class SongwriterPlaybackEvent {
  const SongwriterPlaybackEvent({
    required this.tick,
    this.noteGroups = const [],
    this.drumGroups = const [],
    this.sequencedNoteGroups = const [],
    this.strokeGroups = const [],
  });

  final int tick;
  final List<SongwriterNoteGroup> noteGroups;
  final List<SongwriterDrumGroup> drumGroups;
  final List<SongwriterSequencedNoteGroup> sequencedNoteGroups;
  final List<SongwriterStrokeGroup> strokeGroups;

  /// Flat views across all mix groups, for callers that ignore mixing.
  List<int> get midiNotes => [
    for (final g in noteGroups) ...g.midiNotes,
    for (final g in sequencedNoteGroups)
      for (final note in g.notes) note.midiNote,
    for (final g in strokeGroups)
      for (final note in g.notes) note.midiNote,
  ];
  List<DrumLaneId> get drumLanes => [
    for (final g in drumGroups) ...g.drumLanes,
  ];
}

/// The strings [group] renders: stroke order, onsets as flattened, and each
/// string's audible duration after any boundary or next-stroke trim.
List<GuitarStrokeString> strokeStrings(
  SongwriterStrokeGroup group,
  Duration tickDuration,
) => [
  for (final note in group.notes)
    (
      midi: note.midiNote,
      onsetMs: note.onsetOffsetMs,
      durationMs: GuitarSynth.durationMilliseconds(
        timing.effectiveSequencedNoteDuration(tickDuration, note),
      ),
    ),
];

/// How long a stroke on piano is held.
Duration strokeDuration(SongwriterStrokeGroup group, Duration tickDuration) =>
    timing.effectiveSequencedNoteDuration(tickDuration, group.notes.first);

/// Midi pitches for a chord annotation: [midiNotes] when present, otherwise
/// the pitch classes stacked upward from octave 4, falling back to root +
/// quality intervals. Returns empty when nothing identifies a chord.
List<int> chordAnnotationMidiNotes({
  required List<String> chordNotes,
  required int? chordRootPc,
  required String? chordQuality,
  List<int> midiNotes = const [],
}) {
  if (midiNotes.isNotEmpty) return midiNotes;
  if (chordNotes.isNotEmpty) {
    final pcs = <int>[];
    for (final name in chordNotes) {
      final pc = noteToPC[toSharp(name)];
      if (pc != null) pcs.add(pc);
    }
    if (pcs.isNotEmpty) return _ascendingStack(pcs);
  }
  final rootPc = chordRootPc;
  if (rootPc == null) return const [];
  final intervals = chordIntervals[chordQuality ?? ''] ?? const [0, 4, 7];
  return [for (final i in intervals) 60 + rootPc + i];
}

/// Midi pitches for a harmony block as an ascending stack from octave 4.
///
/// Uses [SongBlock.chordNotes] (pitch-class names, root first) when present;
/// falls back to [SongBlock.chordRootPc] + [SongBlock.chordQuality] intervals.
/// Returns empty for silent / chord-less blocks.
List<int> chordMidiNotes(SongBlock block) {
  if (block.isSilent) return const [];
  return chordAnnotationMidiNotes(
    chordNotes: block.chordNotes,
    chordRootPc: block.chordRootPc,
    chordQuality: block.chordQuality,
  );
}

/// A block's sub-bar chords in time order.
List<ChordSegment> _sortedSegments(SongBlock block) =>
    [...block.chordSegments]
      ..sort((a, b) => a.startTick.compareTo(b.startTick));

/// Midi pitches for one sub-bar chord segment of a block.
List<int> chordSegmentMidiNotes(ChordSegment segment) =>
    chordAnnotationMidiNotes(
      chordNotes: segment.chordNotes,
      chordRootPc: segment.chordRootPc,
      chordQuality: segment.chordQuality,
      midiNotes: segment.midiNotes,
    );

/// Midi pitches a sub-bar chord segment plays. Its library saves are
/// canonical: the eligible Harmony save in [projectId] for the lane's
/// [instrument] sounds first, then any other of the segment's saves
/// ([ChordSegment.librarySaveIds], then [ChordSegment.saveId]). A Fretboard
/// shape sounds its strings low to high, the order a down-strum plays them.
/// Without a resolving save, the segment's own [ChordSegment.midiNotes] or
/// chord notes sound.
List<int> segmentMidiNotes(
  ChordSegment segment,
  List<SaveEntry> saves, {
  required String? projectId,
  required List<SaveFolder> folders,
  HarmonyLaneInstrument instrument = HarmonyLaneInstrument.fretboard,
}) {
  if (projectId != null) {
    final ids = {...segment.librarySaveIds, ?segment.saveId};
    final resolved = <HarmonyChordSnapshot>[
      for (final id in ids)
        if (saves.where((save) => save.id == id).firstOrNull case final entry?
            when getProjectIdForFolder(folders, entry.folderId) == projectId)
          if (entry.snapshot case final HarmonyChordSnapshot snapshot
              when isWriterEligibleHarmonySnapshot(snapshot))
            snapshot,
    ];
    final chosen =
        resolved
            .where((snapshot) => snapshot.harmonyInstrument == instrument)
            .firstOrNull ??
        resolved.firstOrNull;
    final native = chosen?.instrumentState;
    if (native is FretboardSnapshot) {
      final strings = tunings[native.tuning]!.strings;
      final cells = [...native.selectedCells]
        ..sort((a, b) => b.stringIndex.compareTo(a.stringIndex));
      return [
        for (final cell in cells)
          strings[cell.stringIndex].midiNote + cell.fret,
      ];
    }
    if (native != null) return snapshotMidiNotes(native);
  }
  return chordSegmentMidiNotes(segment);
}

/// Stacks pitch classes upward starting at octave 4 (midi 60..71 for the
/// first note); each subsequent note lands at the next pitch above its
/// predecessor.
List<int> _ascendingStack(List<int> pcs) {
  final out = <int>[60 + pcs.first];
  for (var i = 1; i < pcs.length; i++) {
    var midi = 60 + pcs[i];
    while (midi <= out.last) {
      midi += 12;
    }
    out.add(midi);
  }
  return out;
}

/// Midi pitches for a save-block snapshot, sorted ascending.
///
/// Piano snapshots read [PianoCoordinate.midiNote]; fretboard snapshots map
/// string+fret through the tuning's open-string midi. Other snapshot types
/// (and broken blocks resolved to null) are silent.
List<int> snapshotMidiNotes(InstrumentSnapshot? snapshot) {
  if (snapshot is HarmonyChordSnapshot) {
    return snapshotMidiNotes(snapshot.instrumentState);
  }
  if (snapshot is PianoSnapshot) {
    return [for (final k in snapshot.selectedKeys) k.midiNote]..sort();
  }
  if (snapshot is FretboardSnapshot) {
    final tuning = tunings[snapshot.tuning];
    if (tuning == null) return const [];
    final out = <int>[];
    for (final cell in snapshot.selectedCells) {
      if (cell.stringIndex < 0 || cell.stringIndex >= tuning.strings.length) {
        continue;
      }
      out.add(tuning.strings[cell.stringIndex].midiNote + cell.fret);
    }
    return out..sort();
  }
  return const [];
}

/// Resolves MIDI pitches for a Writer Harmony placement. Recognized chords
/// and exact Harmony use the saved native MIDI voicing, including Piano
/// octaves and inversions. Invalid or Free Fretboard selections remain silent.
List<int> harmonyBlockMidiNotes(
  SongBlock block,
  List<SaveEntry> saves, {
  required String? projectId,
  required List<SaveFolder> folders,
}) {
  if (block.isSilent) return const [];
  final snapshot = resolveBlockSnapshot(
    block,
    saves,
    projectId: projectId,
    folders: folders,
  );
  if (snapshot is HarmonyChordSnapshot) {
    if (!isWriterEligibleHarmonySnapshot(snapshot)) return const [];
    return snapshotMidiNotes(snapshot.instrumentState);
  }
  if (block.chordRootPc != null && block.chordQuality != null) {
    return chordMidiNotes(block);
  }
  return const [];
}

/// Resolves a Writer Save-lane block while preventing Free Fretboard captures
/// from becoming musical Writer or Song content. Generic snapshot playback
/// remains available to other features through [snapshotMidiNotes].
List<int> writerSaveBlockMidiNotes(
  SongBlock block,
  List<SaveEntry> saves, {
  required String? projectId,
  required List<SaveFolder> folders,
}) {
  final snapshot = resolveBlockSnapshot(
    block,
    saves,
    projectId: projectId,
    folders: folders,
  );
  if (snapshot != null &&
      (snapshot is FretboardSnapshot || snapshot is PianoSnapshot)) {
    if (!isWriterEligibleNativeSelection(snapshot)) return const [];
  }
  if (snapshot is HarmonyChordSnapshot &&
      !isWriterEligibleHarmonySnapshot(snapshot)) {
    return const [];
  }
  return snapshotMidiNotes(snapshot);
}

/// Where the playhead sits inside the sheet layout.
class SongwriterActivePosition {
  const SongwriterActivePosition({
    required this.sectionId,
    required this.instanceIndex,
    required this.localBar,
  });

  final String sectionId;
  final int instanceIndex;
  final int localBar;
}

/// Maps a global playback bar to (sectionId, instanceIndex, localBar).
SongwriterActivePosition? activePositionForBar(
  List<SongSection> sections,
  int globalBar,
) {
  final hit = sectionAtGlobalBar(expandSections(sections), globalBar);
  if (hit == null) return null;
  return SongwriterActivePosition(
    sectionId: hit.section.sectionId,
    instanceIndex: hit.section.repeatIndex,
    localBar: hit.localBar,
  );
}

/// Pitches for a harmony or save [block]: the chord voicing for harmony lanes,
/// the resolved snapshot's notes for save lanes.
List<int> _blockPitches(
  SongLane lane,
  SongBlock block,
  List<SaveEntry> saves,
  String? projectId,
  List<SaveFolder> folders,
) => lane.kind == SongLaneKind.harmony
    ? harmonyBlockMidiNotes(
        block,
        saves,
        projectId: projectId,
        folders: folders,
      )
    : writerSaveBlockMidiNotes(
        block,
        saves,
        projectId: projectId,
        folders: folders,
      );

bool _blockUsesGuitar(
  SongLane lane,
  SongBlock block,
  List<SaveEntry> saves,
  String? projectId,
  List<SaveFolder> folders,
) {
  final snapshot = resolveBlockSnapshot(
    block,
    saves,
    projectId: projectId,
    folders: folders,
  );
  final native = snapshot is HarmonyChordSnapshot
      ? snapshot.instrumentState
      : snapshot;
  if (native is FretboardSnapshot) return true;
  if (native is PianoSnapshot) return false;
  return lane.kind == SongLaneKind.harmony &&
      lane.harmonyInstrument == HarmonyLaneInstrument.fretboard;
}

List<int> _harmonyAtTick(
  SongLane? harmonyLane,
  SongSection section,
  int sectionTick,
  int measureTicks,
  List<SaveEntry> saves,
  String? projectId,
  List<SaveFolder> folders,
  HarmonyLaneInstrument projectDefault,
) {
  if (harmonyLane == null || sectionTick < 0) return const [];
  final bar = sectionTick ~/ measureTicks;
  for (final block in tileLaneBlocks(
    harmonyLane,
    sectionLengthBars: section.lengthBars,
  )) {
    if (bar >= block.startBar &&
        bar < math.min(block.endBar, section.lengthBars)) {
      if (block.chordSegments.isNotEmpty) {
        final localTick = sectionTick - block.startBar * measureTicks;
        for (final segment in block.chordSegments) {
          if (localTick >= segment.startTick &&
              localTick < segment.startTick + segment.spanTicks) {
            return block.isSilent
                ? const []
                : segmentMidiNotes(
                    segment,
                    saves,
                    projectId: projectId,
                    folders: folders,
                    instrument: effectiveHarmonyInstrument(
                      harmonyLane,
                      projectDefault,
                    ),
                  );
          }
        }
        return const [];
      }
      final snapshot = resolveBlockSnapshot(
        block,
        saves,
        projectId: projectId,
        folders: folders,
      );
      if (snapshot is HarmonyChordSnapshot &&
          snapshot.instrumentState is FretboardSnapshot &&
          isWriterEligibleHarmonySnapshot(snapshot)) {
        final native = snapshot.instrumentState as FretboardSnapshot;
        final strings = tunings[native.tuning]!.strings;
        final cells = [...native.selectedCells]
          ..sort((a, b) => b.stringIndex.compareTo(a.stringIndex));
        return [
          for (final cell in cells)
            strings[cell.stringIndex].midiNote + cell.fret,
        ];
      }
      return harmonyBlockMidiNotes(
        block,
        saves,
        projectId: projectId,
        folders: folders,
      );
    }
  }
  return const [];
}

/// The end, in section ticks, of the unbroken stretch of chords that [tick]
/// falls in, as [pitchesAt] sounds them; [tick] itself outside any chord.
int _chordsEnd(
  SongLane harmonyLane,
  SongSection section,
  int tick,
  int measureTicks,
  List<int> Function(int tick) pitchesAt,
) {
  final spans = <(int, int)>[
    for (final block in tileLaneBlocks(
      harmonyLane,
      sectionLengthBars: section.lengthBars,
    ))
      if (block.startBar * measureTicks case final start)
        if (block.chordSegments.isEmpty)
          (start, block.endBar * measureTicks)
        else
          for (final segment in block.chordSegments)
            (
              start + segment.startTick,
              start + segment.startTick + segment.spanTicks,
            ),
  ]..sort((a, b) => a.$1.compareTo(b.$1));
  var end = tick;
  for (final (from, to) in spans) {
    if (from > end) break;
    if (to > end && pitchesAt(math.max(from, tick)).isNotEmpty) end = to;
  }
  return end;
}

/// The section ticks of a rhythm's strokes, each with that of the next one, as
/// [blocks] play them.
Map<int, int> _strokeAfterEach(
  List<SongBlock> blocks,
  SongSection section,
  Map<String, GuitarStrumPattern> patterns,
  int measureTicks,
) {
  final ticks = <int>{
    for (final block in blocks)
      if (patterns[block.patternId] case final pattern?
          when pattern.lengthTicks > 0)
        for (final stroke in pattern.events)
          if (stroke.tick >= 0 && stroke.tick < pattern.lengthTicks)
            for (
              var tick = block.startBar * measureTicks + stroke.tick;
              tick < math.min(block.endBar, section.lengthBars) * measureTicks;
              tick += pattern.lengthTicks
            )
              tick,
  }.toList()..sort();
  return {for (var i = 1; i < ticks.length; i++) ticks[i - 1]: ticks[i]};
}

/// Tiles [pattern]'s hits across `[startTick, endTick)` into [drumsAt]
/// (tick → lane-id set), repeating the pattern every [DrumPattern.lengthTicks].
void _tileDrumHits(
  DrumPattern pattern,
  int startTick,
  int endTick,
  Map<int, Set<DrumLaneId>> drumsAt,
) {
  for (
    var origin = 0;
    startTick + origin < endTick;
    origin += pattern.lengthTicks
  ) {
    for (final seq in pattern.lanes) {
      for (final t in seq.activeTicks) {
        final tick = startTick + origin + t;
        if (tick >= endTick) continue;
        (drumsAt[tick] ??= <DrumLaneId>{}).add(seq.laneId);
      }
    }
  }
}

/// Flattens [project] into a sorted, tick-indexed event list.
///
/// Sections expand by repeat (via [expandSections]); lane block patterns tile
/// by lane repeat (via [tileLaneBlocks]). Harmony and save blocks fire their
/// pitches at the block's start bar and every later bar boundary inside the
/// block (clipped to the section), or once per [SongBlock.chordSegments] entry
/// on that segment's own tick when the block carries sub-bar chords. The bars
/// where a rhythm takes the place of the hit ([barsWithoutChordHit]) have only
/// its strokes. Drum blocks fire their referenced [DrumPattern] hits at native tick resolution,
/// tiled across the block span. Melody blocks play their pattern once from the
/// block start and stay silent after the pattern or placement end; lane repeats
/// still tile placements. Events sharing a tick are merged. Save references
/// resolve only inside the supplied [projectId] folder tree; without project
/// scope, fallbacks still work.
List<SongwriterPlaybackEvent> flattenPlaybackEvents(
  SongwriterProjectSnapshot project,
  List<SaveEntry> saves, {
  String? projectId,
  List<SaveFolder> folders = const [],
  HarmonyLaneInstrument projectDefaultHarmonyInstrument =
      HarmonyLaneInstrument.fretboard,
}) {
  final cfg = project.config;
  final measureTicks = cfg.measureTicks;

  final byId = {for (final s in project.sections) s.id: s};
  final patterns = {for (final p in project.drumPatterns) p.id: p};
  final melodyPatterns = {for (final p in project.melodyPatterns) p.id: p};
  final strumPatterns = {for (final p in project.guitarStrumPatterns) p.id: p};
  // Keep guitar and piano voices, and guitars that do not sound alike,
  // separate even when their lane mix matches.
  final notesAt = <int, Map<(double, double, bool, GuitarTone?), List<int>>>{};
  final drumsAt = <int, Map<(double, double), Set<DrumLaneId>>>{};
  final sequencedAt =
      <
        int,
        Map<
          (double, double, int, int, int, bool, GuitarTone?),
          List<NotePatternNote>
        >
      >{};
  // A strum stroke stays one group: it renders and plays as a single voice.
  final strokesAt = <int, List<SongwriterStrokeGroup>>{};

  void addSequencedNote({
    required int tick,
    required int midiNote,
    required int durationTicks,
    required int onsetOffsetMs,
    required int durationOffsetMs,
    required double volume,
    required double pan,
    required bool isGuitar,
    GuitarTone? guitarTone,
    required String id,
  }) {
    if (durationTicks <= 0) return;
    final key = (
      volume,
      pan,
      durationTicks,
      onsetOffsetMs,
      durationOffsetMs,
      isGuitar,
      guitarTone,
    );
    ((sequencedAt[tick] ??= {})[key] ??= []).add(
      NotePatternNote(
        id: id,
        midiNote: midiNote,
        startTick: tick,
        durationTicks: durationTicks,
        onsetOffsetMs: onsetOffsetMs,
        durationOffsetMs: durationOffsetMs,
      ),
    );
  }

  int clippedDurationOffsetMs({
    required int durationTicks,
    required int onsetOffsetMs,
    required int availableTicks,
  }) =>
      (availableTicks * timing.millisecondsPerTick(cfg.tempo) -
              onsetOffsetMs -
              durationTicks * timing.millisecondsPerTick(cfg.tempo))
          .floor()
          .clamp(
            -durationTicks * timing.millisecondsPerTick(cfg.tempo).floor() + 1,
            0,
          )
          .toInt();

  for (final exp in expandSections(project.sections)) {
    final section = byId[exp.sectionId];
    if (section == null) continue;
    // Per Guitar Strum lane, the bars its strokes play instead of the hit.
    final strokeBars = {
      for (final lane in section.lanes)
        if (lane.kind == SongLaneKind.guitarStrum)
          lane.id: barsWithoutChordHit(section, lane, strumPatterns),
    };
    for (final lane in section.lanes) {
      final mix = mixGoverningLane(section, lane);
      if (mix.muted) continue;
      final mixKey = (mix.volume, mix.pan);
      final barsWithoutHit = {
        if (lane.kind == SongLaneKind.harmony)
          for (final rhythm in section.lanes)
            if (rhythm.anchorLaneId == lane.id) ...?strokeBars[rhythm.id],
      };
      final blocks = tileLaneBlocks(
        lane,
        sectionLengthBars: section.lengthBars,
      );
      late final strokeAfter = _strokeAfterEach(
        blocks,
        section,
        strumPatterns,
        measureTicks,
      );
      for (final block in blocks) {
        final clippedEnd = math.min(block.endBar, section.lengthBars);
        switch (lane.kind) {
          case SongLaneKind.harmony:
          case SongLaneKind.save:
            final isGuitar = _blockUsesGuitar(
              lane,
              block,
              saves,
              projectId,
              folders,
            );
            final noteKey = (
              mix.volume,
              mix.pan,
              isGuitar,
              isGuitar ? mix.guitarTone : null,
            );
            if (block.chordSegments.isNotEmpty) {
              // Sub-bar chords: one stab per segment, on its own beat; a
              // part of a split bar that only holds the chord on is not
              // struck again.
              final blockStartTick =
                  (exp.globalStartBar + block.startBar) * measureTicks;
              final blockEndTick =
                  (exp.globalStartBar + clippedEnd) * measureTicks;
              ChordSegment? previous;
              for (final segment in _sortedSegments(block)) {
                final held = continuesPreviousChord(
                  previous,
                  segment,
                  measureTicks: measureTicks,
                );
                previous = segment;
                if (block.isSilent || held) continue;
                final pitches = segmentMidiNotes(
                  segment,
                  saves,
                  projectId: projectId,
                  folders: folders,
                  instrument: effectiveHarmonyInstrument(
                    lane,
                    projectDefaultHarmonyInstrument,
                  ),
                );
                if (pitches.isEmpty) continue;
                final tick = blockStartTick + segment.startTick;
                if (tick < blockStartTick || tick >= blockEndTick) continue;
                if (barsWithoutHit.contains(
                  tick ~/ measureTicks - exp.globalStartBar,
                )) {
                  continue;
                }
                ((notesAt[tick] ??= {})[noteKey] ??= []).addAll(pitches);
              }
              break;
            }
            final pitches = _blockPitches(
              lane,
              block,
              saves,
              projectId,
              folders,
            );
            if (pitches.isEmpty) break;
            for (var bar = block.startBar; bar < clippedEnd; bar++) {
              if (barsWithoutHit.contains(bar)) continue;
              final tick = (exp.globalStartBar + bar) * measureTicks;
              ((notesAt[tick] ??= {})[noteKey] ??= []).addAll(pitches);
            }
          case SongLaneKind.drum:
            final pattern = patterns[block.patternId];
            if (pattern == null || pattern.lengthTicks <= 0) break;
            final startTick =
                (exp.globalStartBar + block.startBar) * measureTicks;
            final endTick = (exp.globalStartBar + clippedEnd) * measureTicks;
            final laneDrums = <int, Set<DrumLaneId>>{};
            _tileDrumHits(pattern, startTick, endTick, laneDrums);
            for (final e in laneDrums.entries) {
              ((drumsAt[e.key] ??= {})[mixKey] ??= <DrumLaneId>{}).addAll(
                e.value,
              );
            }
          case SongLaneKind.melody:
            final pattern = melodyPatterns[block.patternId];
            if (pattern == null || pattern.lengthTicks <= 0) break;
            final startTick =
                (exp.globalStartBar + block.startBar) * measureTicks;
            final endTick = (exp.globalStartBar + clippedEnd) * measureTicks;
            // A Writer placement is a one-pass window over the melody. It never
            // loops the pattern inside the block; automatic lane repeats are
            // arrangement-level placements that each start the melody again.
            // The audible window follows the effective last-note bar, capped at
            // [melodyMaxBars]. Legacy data can store a longer length or notes
            // past bar 32; those bars keep their notes but stay inside the
            // hatched silent tail and never sound.
            final effectiveLengthTicks =
                melodyBarCount(pattern, measureTicks) * measureTicks;
            final melodyEndTick = startTick + effectiveLengthTicks;
            final playEndTick = math.min(endTick, melodyEndTick);
            for (final note in pattern.notes) {
              if (note.startTick < 0 ||
                  note.startTick >= effectiveLengthTicks) {
                continue;
              }
              final tick = startTick + note.startTick;
              if (tick >= playEndTick) continue;
              final duration = math.min(
                math.max(1, note.durationTicks),
                playEndTick - tick,
              );
              final onsetOffsetMs = math.max(0, note.onsetOffsetMs);
              addSequencedNote(
                tick: tick,
                midiNote: note.midiNote,
                durationTicks: duration,
                onsetOffsetMs: onsetOffsetMs,
                durationOffsetMs: clippedDurationOffsetMs(
                  durationTicks: duration,
                  onsetOffsetMs: onsetOffsetMs,
                  availableTicks: playEndTick - tick,
                ),
                volume: mix.volume,
                pan: mix.pan,
                isGuitar: switch (lane.melodySound) {
                  MelodyLaneSound.piano => false,
                  MelodyLaneSound.cleanGuitar ||
                  MelodyLaneSound.distortedGuitar => true,
                  null =>
                    project
                            .melodyPerformancesByPatternId[pattern.id]
                            ?.instrument ==
                        HarmonyLaneInstrument.fretboard,
                },
                guitarTone: switch (lane.melodySound) {
                  MelodyLaneSound.cleanGuitar => GuitarTone.clean,
                  MelodyLaneSound.distortedGuitar => GuitarTone.distorted,
                  _ => null,
                },
                id: note.id,
              );
            }
          case SongLaneKind.guitarStrum:
            final pattern = strumPatterns[block.patternId];
            if (pattern == null || pattern.lengthTicks <= 0) break;
            final startTick =
                (exp.globalStartBar + block.startBar) * measureTicks;
            final endTick = (exp.globalStartBar + clippedEnd) * measureTicks;
            final harmonyLane = guitarStrumAnchorLane(
              section,
              lane,
              projectDefault: projectDefaultHarmonyInstrument,
            );
            if (harmonyLane == null) break;
            final onGuitar =
                effectiveHarmonyInstrument(
                  harmonyLane,
                  projectDefaultHarmonyInstrument,
                ) ==
                HarmonyLaneInstrument.fretboard;
            List<int> pitchesAt(int sectionTick) => _harmonyAtTick(
              harmonyLane,
              section,
              sectionTick,
              measureTicks,
              saves,
              projectId,
              folders,
              projectDefaultHarmonyInstrument,
            );
            // Strokes that replace the hit ring until the next one, for a bar
            // at most: never over a hit that comes back, nor past the chords.
            int ringTicks(int sectionTick) {
              var hitBar = sectionTick ~/ measureTicks;
              while (strokeBars[lane.id]!.contains(hitBar)) {
                hitBar++;
              }
              return [
                    sectionTick + measureTicks,
                    ?strokeAfter[sectionTick],
                    hitBar * measureTicks,
                    _chordsEnd(
                      harmonyLane,
                      section,
                      sectionTick,
                      measureTicks,
                      pitchesAt,
                    ),
                  ].reduce(math.min) -
                  sectionTick;
            }

            final gateTicks = math.max(1, cfg.ticksPerBeat ~/ 2);
            for (
              var loopOffset = 0;
              startTick + loopOffset < endTick;
              loopOffset += pattern.lengthTicks
            ) {
              final loopStart = startTick + loopOffset;
              final loopEnd = math.min(
                endTick,
                loopStart + pattern.lengthTicks,
              );
              final strokes = [...pattern.events]
                ..sort((a, b) => a.tick.compareTo(b.tick));
              for (
                var strokeIndex = 0;
                strokeIndex < strokes.length;
                strokeIndex++
              ) {
                final strumEvent = strokes[strokeIndex];
                if (strumEvent.tick < 0 ||
                    strumEvent.tick >= pattern.lengthTicks) {
                  continue;
                }
                final tick = loopStart + strumEvent.tick;
                if (tick >= loopEnd) continue;
                final sectionTick =
                    block.startBar * measureTicks +
                    loopOffset +
                    strumEvent.tick;
                final pitches = pitchesAt(sectionTick);
                if (pitches.isEmpty) continue;
                // A piano plays the whole chord at once, whatever the
                // direction.
                final orderedPitches =
                    !onGuitar ||
                        strumEvent.direction == GuitarStrumDirection.down
                    ? pitches
                    : pitches.reversed.toList();
                final ring = lane.rhythmReplacesHit == true
                    ? ringTicks(sectionTick)
                    : null;
                final duration =
                    ring ??
                    math.min(
                      gateTicks,
                      math.min(loopEnd - tick, endTick - tick),
                    );
                final nextStrokeTick = strokes
                    .skip(strokeIndex + 1)
                    .where((stroke) => stroke.tick > strumEvent.tick)
                    .map((stroke) => loopStart + stroke.tick)
                    .firstOrNull;
                final availableTicks =
                    ring ??
                    math.min(
                      math.min(loopEnd - tick, endTick - tick),
                      nextStrokeTick == null
                          ? gateTicks
                          : nextStrokeTick - tick,
                    );
                if (duration <= 0) continue;
                final stroke = <NotePatternNote>[];
                for (var i = 0; i < orderedPitches.length; i++) {
                  final onsetOffsetMs = onGuitar ? i * 12 : 0;
                  stroke.add(
                    NotePatternNote(
                      id: 'strum_${block.id}_${tick}_$i',
                      midiNote: orderedPitches[i],
                      startTick: tick,
                      durationTicks: duration,
                      onsetOffsetMs: onsetOffsetMs,
                      durationOffsetMs: clippedDurationOffsetMs(
                        durationTicks: duration,
                        onsetOffsetMs: onsetOffsetMs,
                        availableTicks: availableTicks,
                      ),
                    ),
                  );
                }
                (strokesAt[tick] ??= []).add((
                  volume: mix.volume,
                  pan: mix.pan,
                  isGuitar: onGuitar,
                  guitarTone: onGuitar ? harmonyLane.guitarTone : null,
                  notes: stroke,
                ));
              }
            }
          case SongLaneKind.audio:
            // Audio clips are scheduled directly by the transport, not emitted
            // as tick-indexed note/drum events here.
            break;
        }
      }
    }
  }

  final ticks = {
    ...notesAt.keys,
    ...drumsAt.keys,
    ...sequencedAt.keys,
    ...strokesAt.keys,
  }.toList()..sort();
  return [
    for (final tick in ticks)
      SongwriterPlaybackEvent(
        tick: tick,
        noteGroups: [
          for (final e in (notesAt[tick] ?? const {}).entries)
            (
              volume: e.key.$1,
              pan: e.key.$2,
              isGuitar: e.key.$3,
              guitarTone: e.key.$4,
              midiNotes: e.value,
            ),
        ],
        drumGroups: [
          for (final e in (drumsAt[tick] ?? const {}).entries)
            (volume: e.key.$1, pan: e.key.$2, drumLanes: e.value.toList()),
        ],
        sequencedNoteGroups: [
          for (final e in (sequencedAt[tick] ?? const {}).entries)
            (
              volume: e.key.$1,
              pan: e.key.$2,
              isGuitar: e.key.$6,
              guitarTone: e.key.$7,
              notes: e.value,
            ),
        ],
        strokeGroups: strokesAt[tick] ?? const [],
      ),
  ];
}

/// Hold time of one harmony/save-block stab: a measure, capped at 700 ms.
Duration songwriterChordGate(Duration tickDuration, int measureTicks) =>
    Duration(
      microseconds: (tickDuration.inMicroseconds * measureTicks).clamp(
        1,
        700000,
      ),
    );

/// Everything a transport run will synthesise, for ahead-of-time preparation.
typedef SongwriterVoicePlan = ({
  Set<PlaybackVoiceSpec> voices,
  int peakSequencedVoices,
});

/// Derives the unique synthesised voices of the run over `[startTick, endTick)`
/// plus the peak number of simultaneously held sequenced voices (stabs and
/// duration-aware notes). Mirrors the transport's dispatch: stabs use the
/// chord gate, guitar groups without an explicit tone follow
/// [defaultGuitarTone], and a [metronome] contributes both click flavors.
SongwriterVoicePlan playbackVoicePlan(
  List<SongwriterPlaybackEvent> events, {
  required Duration tickDuration,
  required int measureTicks,
  required int startTick,
  required int endTick,
  required bool metronome,
  required GuitarTone defaultGuitarTone,
}) {
  final voices = <PlaybackVoiceSpec>{};
  if (metronome) {
    voices
      ..add(const PlaybackVoiceSpec.click(accent: true))
      ..add(const PlaybackVoiceSpec.click(accent: false));
  }
  final gate = songwriterChordGate(tickDuration, measureTicks);
  // (microseconds, +1 start / -1 end)
  final edges = <(int, int)>[];
  void hold(int startUs, Duration duration) {
    edges
      ..add((startUs, 1))
      ..add((startUs + duration.inMicroseconds, -1));
  }

  for (final event in events) {
    if (event.tick < startTick || event.tick >= endTick) continue;
    final tickUs = event.tick * tickDuration.inMicroseconds;
    for (final group in event.noteGroups) {
      voices.add(
        PlaybackVoiceSpec.sequencedChord(
          group.midiNotes,
          duration: gate,
          guitarTone: group.isGuitar
              ? group.guitarTone ?? defaultGuitarTone
              : null,
        ),
      );
      hold(tickUs, gate);
    }
    for (final group in event.sequencedNoteGroups) {
      final tone = group.isGuitar
          ? group.guitarTone ?? defaultGuitarTone
          : null;
      for (final note in group.notes) {
        final duration = timing.effectiveSequencedNoteDuration(
          tickDuration,
          note,
        );
        voices.add(
          PlaybackVoiceSpec.sequencedNote(
            note.midiNote,
            duration: duration,
            guitarTone: tone,
          ),
        );
        hold(tickUs + note.onsetOffsetMs * 1000, duration);
      }
    }
    for (final group in event.strokeGroups) {
      final stroke = group.isGuitar
          ? PlaybackVoiceSpec.guitarStroke(
              strokeStrings(group, tickDuration),
              guitarTone: group.guitarTone ?? defaultGuitarTone,
            )
          : PlaybackVoiceSpec.sequencedChord([
              for (final note in group.notes) note.midiNote,
            ], duration: strokeDuration(group, tickDuration));
      voices.add(stroke);
      hold(tickUs, Duration(milliseconds: stroke.durationMs));
    }
    for (final group in event.drumGroups) {
      for (final lane in group.drumLanes) {
        voices.add(PlaybackVoiceSpec.drum(lane));
      }
    }
  }
  edges.sort((a, b) => a.$1 != b.$1 ? a.$1.compareTo(b.$1) : a.$2 - b.$2);
  var held = 0;
  var peak = 0;
  for (final edge in edges) {
    held += edge.$2;
    if (held > peak) peak = held;
  }
  return (voices: voices, peakSequencedVoices: peak);
}

/// Per-tick harmony + save voicing stabs for one section, indexed from tick 0.
/// Drum and audio lanes are skipped. Shared by [sectionHarmonyLoop] and
/// [sectionAuditionBed].
Map<int, List<int>> _sectionChordBed(
  SongSection section,
  SongwriterConfig config,
  List<SaveEntry> saves,
  String? projectId,
  List<SaveFolder> folders,
) {
  final measureTicks = config.measureTicks;
  final notesAt = <int, List<int>>{};
  for (final lane in section.lanes) {
    if (lane.kind == SongLaneKind.drum || lane.kind == SongLaneKind.audio) {
      continue;
    }
    if (mixGoverningLane(section, lane).muted) continue;
    final blocks = tileLaneBlocks(lane, sectionLengthBars: section.lengthBars);
    for (final block in blocks) {
      final clippedEnd = math.min(block.endBar, section.lengthBars);
      if (block.chordSegments.isNotEmpty) {
        final blockStartTick = block.startBar * measureTicks;
        final blockEndTick = clippedEnd * measureTicks;
        ChordSegment? previous;
        for (final segment in _sortedSegments(block)) {
          final held = continuesPreviousChord(
            previous,
            segment,
            measureTicks: measureTicks,
          );
          previous = segment;
          if (block.isSilent || held) continue;
          final pitches = segmentMidiNotes(
            segment,
            saves,
            projectId: projectId,
            folders: folders,
            instrument:
                lane.harmonyInstrument ?? HarmonyLaneInstrument.fretboard,
          );
          if (pitches.isEmpty) continue;
          final tick = blockStartTick + segment.startTick;
          if (tick < blockStartTick || tick >= blockEndTick) continue;
          (notesAt[tick] ??= <int>[]).addAll(pitches);
        }
        continue;
      }
      final pitches = _blockPitches(lane, block, saves, projectId, folders);
      if (pitches.isEmpty) continue;
      for (var bar = block.startBar; bar < clippedEnd; bar++) {
        (notesAt[bar * measureTicks] ??= <int>[]).addAll(pitches);
      }
    }
  }
  return notesAt;
}

/// One looping backing bed for a single section's harmony, for the drum
/// editor's "audition with backing" mode.
///
/// Returns the section's loop length in ticks and a `tick → midi pitches` map
/// of per-bar chord stabs, indexed from tick 0. Harmony lanes use
/// [chordMidiNotes]; save lanes use [snapshotMidiNotes]. Drum lanes are
/// excluded — the backing is the chord bed only. Blocks tile via
/// [tileLaneBlocks] and are clipped to the section.
({int loopTicks, Map<int, List<int>> notesByTick}) sectionHarmonyLoop(
  SongSection section,
  SongwriterConfig config,
  List<SaveEntry> saves, {
  String? projectId,
  List<SaveFolder> folders = const [],
}) {
  final measureTicks = config.measureTicks;
  return (
    loopTicks: section.lengthBars * measureTicks,
    notesByTick: _sectionChordBed(section, config, saves, projectId, folders),
  );
}

/// Looping bed for the audio-clip audition's "with section" mode: the section's
/// harmony + save voicings ([notesByTick]) and drum-lane hits ([drumByTick]),
/// both indexed from tick 0, plus the section [loopTicks]. Audio lanes are
/// excluded — the audition's recording is the foreground.
SongwriterAuditionBed sectionAuditionBed(
  SongSection section,
  SongwriterConfig config,
  List<SaveEntry> saves, {
  List<DrumPattern> drumPatterns = const [],
  String? projectId,
  List<SaveFolder> folders = const [],
}) {
  final measureTicks = config.measureTicks;
  final patterns = {for (final p in drumPatterns) p.id: p};
  final drumsAt = <int, Set<DrumLaneId>>{};

  for (final lane in section.lanes) {
    if (lane.kind != SongLaneKind.drum || lane.muted) continue;
    for (final block in tileLaneBlocks(
      lane,
      sectionLengthBars: section.lengthBars,
    )) {
      final pattern = patterns[block.patternId];
      if (pattern == null || pattern.lengthTicks <= 0) continue;
      final clippedEnd = math.min(block.endBar, section.lengthBars);
      final startTick = block.startBar * measureTicks;
      final endTick = clippedEnd * measureTicks;
      _tileDrumHits(pattern, startTick, endTick, drumsAt);
    }
  }

  return (
    loopTicks: section.lengthBars * measureTicks,
    notesByTick: _sectionChordBed(section, config, saves, projectId, folders),
    drumByTick: {for (final e in drumsAt.entries) e.key: e.value.toList()},
  );
}

/// Global transport tick for [localBar] within the [instanceIndex]-th occurrence
/// of [sectionId] on the flattened timeline. [localBar] is clamped to the
/// section's bar range; an out-of-range [instanceIndex] or unknown section falls
/// back to the first occurrence / tick 0. Used by the "Play from here" action.
int sectionBarGlobalTick(
  List<SongSection> sections,
  SongwriterConfig config,
  String sectionId,
  int localBar, {
  int instanceIndex = 0,
}) {
  final measureTicks = config.measureTicks;
  final occurrences = expandSections(sections)
      .where((e) => e.sectionId == sectionId)
      .toList();
  if (occurrences.isEmpty) return 0;
  final occ = (instanceIndex >= 0 && instanceIndex < occurrences.length)
      ? occurrences[instanceIndex]
      : occurrences.first;
  final maxLocal = occ.lengthBars - 1;
  final clamped = localBar < 0
      ? 0
      : (localBar > maxLocal ? maxLocal : localBar);
  return (occ.globalStartBar + clamped) * measureTicks;
}
