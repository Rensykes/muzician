/// Shared step of the Writer file imports: tracks of notes on the Writer tick
/// grid → a [SongwriterProjectSnapshot].
///
/// Pure and UI-free. A format reader (Standard MIDI today, Guitar Pro later)
/// quantizes its notes onto the Writer grid ([SongwriterConfig.ticksPerBeat]
/// ticks per beat) and hands them over as [ImportedNoteTrack]s; this builder
/// then:
///
/// * cuts the song into sections of at most [melodyMaxBars] bars, starting a
///   new section at every named marker (rounded to the nearest bar) and
///   splitting longer stretches into consecutive parts. A note held across a
///   section boundary is split in two, so every note lands on the right bar
///   and tick of its own section;
/// * turns each pitched track into a Melody lane whose [NotePattern] holds the
///   section's notes, and all drum tracks into one Drum lane whose
///   [DrumPattern] maps General MIDI drum notes onto the 8 Writer drum lanes;
/// * enforces the model's limits and counts what it had to drop: pitches
///   outside the Roll range, notes past [writerImportMaxBars], GM drum notes
///   with no Writer lane, repeated notes on the same pitch and tick.
library;

import 'dart:math' as math;

import '../../models/arrangement_content.dart';
import '../../models/songwriter.dart';
import 'save_system_rules.dart' show generateId;
import 'songwriter_rules.dart'
    show makePatternBlock, melodyBarCount, melodyMaxBars;

/// Lowest and highest pitch a Writer melody (a Piano Roll pattern) holds.
const writerImportLowestPitch = 21;
const writerImportHighestPitch = 108;

/// Longest song an import brings in: 8 sections of [melodyMaxBars] bars.
const writerImportMaxBars = melodyMaxBars * 8;

/// Most sections an import creates. Markers past it are ignored, so a file
/// with a marker on every bar cannot bury the project in one-bar sections.
const writerImportMaxSections = 32;

/// [items] sorted by [compare], ties kept in their original order. Dart's
/// `List.sort` is not stable, and an import must give the same project for the
/// same file.
List<T> stableSorted<T>(Iterable<T> items, int Function(T a, T b) compare) {
  final indexed = [
    for (final item in items.indexed) (index: item.$1, value: item.$2),
  ];
  indexed.sort((a, b) {
    final result = compare(a.value, b.value);
    return result != 0 ? result : a.index.compareTo(b.index);
  });
  return [for (final entry in indexed) entry.value];
}

/// One note on the Writer tick grid. [startTick] and [durationTicks] are in
/// ticks from the first bar of the song; for a drum track [midi] is the
/// General MIDI drum note number.
class ImportedNote {
  const ImportedNote({
    required this.midi,
    required this.startTick,
    required this.durationTicks,
  });

  final int midi;
  final int startTick;
  final int durationTicks;

  int get endTick => startTick + durationTicks;
}

/// One lane's worth of notes: a pitched track or the drum channel.
class ImportedNoteTrack {
  const ImportedNoteTrack({
    required this.label,
    required this.notes,
    this.isDrum = false,
    this.sound = MelodyLaneSound.piano,
    this.volume = 1.0,
    this.pan = 0.0,
  });

  final String label;
  final bool isDrum;
  final List<ImportedNote> notes;
  final MelodyLaneSound sound;
  final double volume;
  final double pan;
}

/// A named point of the song (a MIDI marker), in grid ticks.
class ImportedMarker {
  const ImportedMarker({required this.tick, required this.name});

  final int tick;
  final String name;
}

/// What the builder had to change or drop.
class WriterNoteTracksReport {
  const WriterNoteTracksReport({
    this.notesImported = 0,
    this.drumHitsImported = 0,
    this.drumNotesDropped = 0,
    this.outOfRangeNotesDropped = 0,
    this.repeatedNotesMerged = 0,
    this.notesShortened = 0,
    this.markersIgnored = 0,
    this.notesSplitAtSections = 0,
    this.notesPastLimitDropped = 0,
    this.barsImported = 1,
    this.barsTruncated = 0,
    this.sectionCount = 1,
  });

  /// Pitched notes in the project, after splits and merges.
  final int notesImported;
  final int drumHitsImported;

  /// Drum notes with no Writer drum lane (ride, rim, cowbell…).
  final int drumNotesDropped;

  /// Pitched notes outside the Roll range 21–108.
  final int outOfRangeNotesDropped;

  /// Notes dropped because the same pitch started on the same step, and drum
  /// hits dropped because the same lane already hit on that step (35 and 36
  /// are both the kick).
  final int repeatedNotesMerged;

  /// Notes cut short: held over a later start of the same pitch (a note can
  /// only sound once per pitch), or running past [writerImportMaxBars].
  final int notesShortened;

  /// Markers left out because the project would pass
  /// [writerImportMaxSections] sections.
  final int markersIgnored;

  /// Notes held across a section boundary, cut in two.
  final int notesSplitAtSections;

  /// Notes (and drum hits) that start after [writerImportMaxBars].
  final int notesPastLimitDropped;
  final int barsImported;

  /// Bars of the song cut off by [writerImportMaxBars].
  final int barsTruncated;
  final int sectionCount;
}

/// The built project and what it cost.
class WriterNoteTracksImport {
  const WriterNoteTracksImport({required this.project, required this.report});

  final SongwriterProjectSnapshot project;
  final WriterNoteTracksReport report;
}

/// The Writer drum lane for a General MIDI drum [note], or null when there is
/// none.
DrumLaneId? writerDrumLaneForGmNote(int note) => switch (note) {
  35 || 36 => DrumLaneId.kick,
  37 || 38 || 40 => DrumLaneId.snare,
  39 => DrumLaneId.clap,
  42 || 44 => DrumLaneId.closedHiHat,
  46 => DrumLaneId.openHiHat,
  41 || 43 || 45 => DrumLaneId.lowTom,
  47 || 48 || 50 => DrumLaneId.highTom,
  49 || 57 => DrumLaneId.crash,
  _ => null,
};

/// Builds the Writer project for [tracks] under [config].
///
/// All tick values are on [config]'s grid. [markers] name sections; with none,
/// a single section (or "Part 1…n" when the song exceeds [melodyMaxBars])
/// carries the whole song.
WriterNoteTracksImport buildWriterProjectFromNoteTracks({
  required String name,
  required SongwriterConfig config,
  required List<ImportedNoteTrack> tracks,
  List<ImportedMarker> markers = const [],
  String singleSectionLabel = 'Imported',
}) {
  final measureTicks = config.measureTicks;
  final limitTicks = writerImportMaxBars * measureTicks;

  var droppedOutOfRange = 0;
  var droppedPastLimit = 0;
  var droppedDrum = 0;
  var merged = 0;
  var shortened = 0;
  var uncappedLastTick = 0;

  // ── Clean each track: range, limit, repeated onsets ─────────────────────
  final cleaned = <ImportedNoteTrack>[];
  for (final track in tracks) {
    final kept = <ImportedNote>[];
    for (final note in track.notes) {
      if (track.isDrum) {
        if (writerDrumLaneForGmNote(note.midi) == null) {
          droppedDrum++;
          continue;
        }
      } else if (note.midi < writerImportLowestPitch ||
          note.midi > writerImportHighestPitch) {
        droppedOutOfRange++;
        continue;
      }
      uncappedLastTick = math.max(uncappedLastTick, note.endTick);
      if (note.startTick >= limitTicks) {
        droppedPastLimit++;
        continue;
      }
      if (note.endTick > limitTicks && !track.isDrum) shortened++;
      kept.add(
        note.endTick > limitTicks
            ? ImportedNote(
                midi: note.midi,
                startTick: note.startTick,
                durationTicks: limitTicks - note.startTick,
              )
            : note,
      );
    }
    final ordered = stableSorted(kept, (a, b) {
      final byStart = a.startTick.compareTo(b.startTick);
      return byStart != 0 ? byStart : a.midi.compareTo(b.midi);
    });
    final notes = track.isDrum
        ? ordered
        : _noOverlapOnSamePitch(
            ordered,
            onMerge: () => merged++,
            onShorten: () => shortened++,
          );
    if (notes.isNotEmpty) {
      cleaned.add(
        ImportedNoteTrack(
          label: track.label,
          notes: notes,
          isDrum: track.isDrum,
          sound: track.sound,
          volume: track.volume,
          pan: track.pan,
        ),
      );
    }
  }

  // ── Song length ─────────────────────────────────────────────────────────
  var lastTick = 0;
  for (final track in cleaned) {
    for (final note in track.notes) {
      lastTick = math.max(lastTick, note.endTick);
    }
  }
  final totalBars = math.max(
    1,
    math.min(
      writerImportMaxBars,
      (lastTick + measureTicks - 1) ~/ measureTicks,
    ),
  );

  // ── Section plan: marker segments, each cut into ≤ 32-bar parts ─────────
  final markerAtBar = <int, String>{};
  for (final marker in stableSorted(
    markers,
    (a, b) => a.tick.compareTo(b.tick),
  )) {
    final text = marker.name.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (text.isEmpty) continue;
    final bar = (marker.tick + measureTicks ~/ 2) ~/ measureTicks;
    if (bar < 0 || bar >= totalBars) continue;
    markerAtBar.putIfAbsent(
      bar,
      () => text.length > 40 ? text.substring(0, 40).trim() : text,
    );
  }
  // Markers split the song in time order while the section count stays within
  // [writerImportMaxSections]; the rest are ignored (the first marker of bar 0
  // only names the first section and splits nothing).
  final segmentStarts = <int>[0];
  var markersIgnored = 0;
  for (final bar in (markerAtBar.keys.toList()..sort())) {
    if (bar == 0) continue;
    final next = [...segmentStarts, bar];
    if (_sectionCount(next, totalBars) > writerImportMaxSections) {
      markersIgnored++;
    } else {
      segmentStarts.add(bar);
    }
  }
  final plan = <_SectionPlan>[];
  for (var i = 0; i < segmentStarts.length; i++) {
    final start = segmentStarts[i];
    final end = i + 1 < segmentStarts.length ? segmentStarts[i + 1] : totalBars;
    final markerName = markerAtBar[start];
    for (var part = 0, bar = start; bar < end; part++) {
      final bars = math.min(melodyMaxBars, end - bar);
      plan.add(_SectionPlan(bar, bars, markerName, part));
      bar += bars;
    }
  }

  // ── Build the sections ──────────────────────────────────────────────────
  final drumTracks = [
    for (final track in cleaned)
      if (track.isDrum) track,
  ];
  final melodyTracks = [
    for (final track in cleaned)
      if (!track.isDrum) track,
  ];

  var notesImported = 0;
  var drumHits = 0;
  var splits = 0;
  final sections = <SongSection>[];
  final drumPatterns = <DrumPattern>[];
  final melodyPatterns = <NotePattern>[];

  for (var s = 0; s < plan.length; s++) {
    final part = plan[s];
    final startTick = part.startBar * measureTicks;
    final endTick = startTick + part.bars * measureTicks;
    final label = _sectionLabel(part, plan.length, s, singleSectionLabel);
    final lanes = <SongLane>[];

    for (final track in melodyTracks) {
      final notes = <NotePatternNote>[];
      for (final note in track.notes) {
        if (note.startTick >= endTick || note.endTick <= startTick) continue;
        if (note.endTick > endTick) splits++;
        final start = math.max(note.startTick, startTick) - startTick;
        final end = math.min(note.endTick, endTick) - startTick;
        notes.add(
          NotePatternNote(
            id: generateId(),
            midiNote: note.midi,
            startTick: start,
            durationTicks: end - start,
          ),
        );
      }
      final blocks = <SongBlock>[];
      if (notes.isNotEmpty) {
        notesImported += notes.length;
        final pattern = _melodyPattern(track.label, notes, measureTicks);
        melodyPatterns.add(pattern);
        blocks.add(
          makePatternBlock(
            patternId: pattern.id,
            startBar: 0,
            spanBars: melodyBarCount(pattern, measureTicks),
          ),
        );
      }
      lanes.add(
        SongLane(
          id: generateId(),
          kind: SongLaneKind.melody,
          order: lanes.length,
          label: track.label,
          blocks: blocks,
          volume: track.volume,
          pan: track.pan,
          melodySound: track.sound,
        ),
      );
    }

    if (drumTracks.isNotEmpty) {
      final ticksByLane = <DrumLaneId, Set<int>>{};
      for (final track in drumTracks) {
        for (final note in track.notes) {
          if (note.startTick < startTick || note.startTick >= endTick) continue;
          final added = ticksByLane
              .putIfAbsent(writerDrumLaneForGmNote(note.midi)!, () => <int>{})
              .add(note.startTick - startTick);
          if (!added) merged++;
        }
      }
      final blocks = <SongBlock>[];
      if (ticksByLane.isNotEmpty) {
        drumHits += ticksByLane.values.fold(0, (sum, t) => sum + t.length);
        final pattern = DrumPattern(
          id: generateId(),
          name: 'Drums',
          lengthTicks: part.bars * measureTicks,
          lanes: [
            for (final id in DrumLaneId.values)
              DrumLaneSequence(
                laneId: id,
                activeTicks: (ticksByLane[id] ?? const <int>{}).toList()
                  ..sort(),
              ),
          ],
        );
        drumPatterns.add(pattern);
        blocks.add(
          makePatternBlock(
            patternId: pattern.id,
            startBar: 0,
            spanBars: part.bars,
          ),
        );
      }
      lanes.add(
        SongLane(
          id: generateId(),
          kind: SongLaneKind.drum,
          order: lanes.length,
          label: 'Drums',
          blocks: blocks,
        ),
      );
    }

    sections.add(
      SongSection(
        id: generateId(),
        label: label,
        lengthBars: part.bars,
        order: s,
        lanes: lanes,
      ),
    );
  }

  final sourceBars = (uncappedLastTick + measureTicks - 1) ~/ measureTicks;
  return WriterNoteTracksImport(
    project: SongwriterProjectSnapshot(
      name: name,
      config: config,
      sections: sections,
      drumPatterns: drumPatterns,
      melodyPatterns: melodyPatterns,
    ),
    report: WriterNoteTracksReport(
      notesImported: notesImported,
      drumHitsImported: drumHits,
      drumNotesDropped: droppedDrum,
      outOfRangeNotesDropped: droppedOutOfRange,
      repeatedNotesMerged: merged,
      notesShortened: shortened,
      markersIgnored: markersIgnored,
      notesSplitAtSections: splits,
      notesPastLimitDropped: droppedPastLimit,
      barsImported: totalBars,
      barsTruncated: math.max(0, sourceBars - totalBars),
      sectionCount: sections.length,
    ),
  );
}

/// Sections a song of [totalBars] has when its marker segments start at the
/// bars [starts] (sorted) and each is cut into parts of [melodyMaxBars].
int _sectionCount(List<int> starts, int totalBars) {
  final sorted = starts.toList()..sort();
  var count = 0;
  for (var i = 0; i < sorted.length; i++) {
    final end = i + 1 < sorted.length ? sorted[i + 1] : totalBars;
    count += ((end - sorted[i]) + melodyMaxBars - 1) ~/ melodyMaxBars;
  }
  return count;
}

class _SectionPlan {
  const _SectionPlan(this.startBar, this.bars, this.markerName, this.part);

  final int startBar;
  final int bars;
  final String? markerName;

  /// 0 for the first part of a marker segment, 1… for its continuations.
  final int part;
}

String _sectionLabel(
  _SectionPlan plan,
  int sectionCount,
  int index,
  String singleLabel,
) {
  final base =
      plan.markerName ??
      (sectionCount == 1 ? singleLabel : 'Part ${index + 1}');
  return plan.part == 0 || plan.markerName == null
      ? base
      : '$base (${plan.part + 1})';
}

/// [ordered] (by start) with an earlier note cut where the next note of the
/// same pitch starts ([onShorten]); a second note starting on the very tick of
/// the first is dropped ([onMerge]).
List<ImportedNote> _noOverlapOnSamePitch(
  List<ImportedNote> ordered, {
  required void Function() onMerge,
  required void Function() onShorten,
}) {
  final result = <ImportedNote>[];
  final lastIndexByPitch = <int, int>{};
  for (final note in ordered) {
    final lastIndex = lastIndexByPitch[note.midi];
    if (lastIndex != null) {
      final last = result[lastIndex];
      if (note.startTick == last.startTick) {
        onMerge();
        continue;
      }
      if (note.startTick < last.endTick) {
        onShorten();
        result[lastIndex] = ImportedNote(
          midi: last.midi,
          startTick: last.startTick,
          durationTicks: note.startTick - last.startTick,
        );
      }
    }
    lastIndexByPitch[note.midi] = result.length;
    result.add(note);
  }
  return result;
}

NotePattern _melodyPattern(
  String name,
  List<NotePatternNote> notes,
  int measureTicks,
) {
  var lowest = notes.first.midiNote;
  var highest = lowest;
  for (final note in notes) {
    lowest = math.min(lowest, note.midiNote);
    highest = math.max(highest, note.midiNote);
  }
  // The default editor window (C3–C6) widened by whole octaves to show every
  // imported note.
  final rangeStart = math.max(
    writerImportLowestPitch,
    math.min(48, lowest - lowest % 12),
  );
  final rangeEnd = math.min(
    writerImportHighestPitch,
    math.max(84, highest - highest % 12 + 11),
  );
  final pattern = NotePattern(
    id: generateId(),
    name: name,
    lengthTicks: measureTicks,
    notes: notes,
    pitchRangeStart: rangeStart,
    pitchRangeEnd: rangeEnd,
    snapTicks: 1,
    highlightedNotes: const [],
  );
  return pattern.copyWith(
    lengthTicks: melodyBarCount(pattern, measureTicks) * measureTicks,
  );
}
