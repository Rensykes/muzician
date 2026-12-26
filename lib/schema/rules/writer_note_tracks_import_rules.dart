/// Shared step of the Writer file imports: tracks of notes on the Writer tick
/// grid → a [SongwriterProjectSnapshot].
///
/// Pure and UI-free. A format reader (Standard MIDI, Guitar Pro 6/7/8)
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
/// * files a note's fretboard position, when the reader knows it, in its
///   lane's [WriterMelodyPerformance] (a note without one is simply absent
///   from the map);
/// * turns a repeated passage that is exactly one section into that section's
///   [SongSection.repeat];
/// * enforces the model's limits and counts what it had to drop: pitches
///   outside the Roll range, notes past [writerImportMaxBars], GM drum notes
///   with no Writer lane, repeated notes on the same pitch and tick.
library;

import 'dart:math' as math;

import '../../models/arrangement_content.dart';
import '../../models/harmony_lane_instrument.dart';
import '../../models/songwriter.dart';
import 'save_system_rules.dart' show generateId;
import 'songwriter_rules.dart'
    show makePatternBlock, melodyBarCount, melodyMaxBars;

/// Lowest and highest pitch a Writer melody (a Piano Roll pattern) holds.
const writerImportLowestPitch = 21;
const writerImportHighestPitch = 108;

/// Longest song an import brings in: 8 sections of [melodyMaxBars] bars.
const writerImportMaxBars = melodyMaxBars * 8;

/// Largest repeat count an import gives a section: the Writer's section view
/// shows at most 32 repeats, and playback unrolls them. A file asking for more
/// (a corrupt or hostile count) is limited to this and the report says so.
const writerImportMaxRepeat = 32;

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
/// General MIDI drum note number. [position] is where the note sits on a
/// fretted instrument when the source file says so (Guitar Pro); the builder
/// files it in the lane's [WriterMelodyPerformance].
class ImportedNote {
  const ImportedNote({
    required this.midi,
    required this.startTick,
    required this.durationTicks,
    this.position,
  });

  final int midi;
  final int startTick;
  final int durationTicks;
  final FretboardNotePosition? position;

  int get endTick => startTick + durationTicks;

  ImportedNote withDuration(int ticks, {int? start}) => ImportedNote(
    midi: midi,
    startTick: start ?? startTick,
    durationTicks: ticks,
    position: position,
  );
}

/// One lane's worth of notes: a pitched track or the drum channel.
class ImportedNoteTrack {
  const ImportedNoteTrack({
    required this.label,
    required this.notes,
    this.isDrum = false,
    this.program,
    this.volume = 1.0,
    this.pan = 0.0,
  });

  final String label;
  final bool isDrum;
  final List<ImportedNote> notes;

  /// General MIDI program of the track in the file, when the file says. It
  /// picks the lane's sound and stays on the lane as [SongLane.sourceProgram].
  final int? program;
  final double volume;
  final double pan;
}

/// A repeated passage: bars [startBar] up to (not including) [endBar], played
/// [count] times in all. It becomes [SongSection.repeat] when the passage is
/// exactly one section.
class ImportedRepeat {
  const ImportedRepeat({
    required this.startBar,
    required this.endBar,
    required this.count,
  });

  final int startBar;
  final int endBar;
  final int count;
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
    this.fretboardNotesImported = 0,
    this.repeatsKept = 0,
    this.repeatsNotKept = 0,
    this.repeatsClamped = 0,
    this.repeatPlays = const [],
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

  /// Pitched notes of the project that carry a string and fret, after splits.
  final int fretboardNotesImported;

  /// Repeats that became a section's repeat count, and those that could not
  /// (longer than a section, split by a marker, or past the section limit).
  final int repeatsKept;
  final int repeatsNotKept;

  /// Kept repeats whose count was above [writerImportMaxRepeat] and was limited
  /// to it.
  final int repeatsClamped;

  /// The final repeat count of each section that has one (after the limit),
  /// as `(section label, plays)` in section order.
  final List<(String label, int plays)> repeatPlays;
  final int barsImported;

  /// Bars of the song cut off by [writerImportMaxBars].
  final int barsTruncated;
  final int sectionCount;

  /// Plain-language lines for what the shared step dropped, split or cut.
  List<String> get lossLines {
    final lines = <String>[];
    if (notesSplitAtSections > 0) {
      lines.add(
        '$notesSplitAtSections held '
        '${notesSplitAtSections == 1 ? 'note was' : 'notes were'} '
        'split where a section ends, so it sounds again at the next section.',
      );
    }
    if (drumNotesDropped > 0) {
      lines.add(
        '$drumNotesDropped drum '
        '${drumNotesDropped == 1 ? 'note has' : 'notes have'} no '
        'Writer drum lane (ride, rim, cowbell…) and '
        '${drumNotesDropped == 1 ? 'was' : 'were'} dropped.',
      );
    }
    if (outOfRangeNotesDropped > 0) {
      lines.add(
        '$outOfRangeNotesDropped '
        '${outOfRangeNotesDropped == 1 ? 'note was' : 'notes were'} '
        'outside the Roll range (A0–C8) and dropped.',
      );
    }
    if (repeatedNotesMerged > 0) {
      lines.add(
        '$repeatedNotesMerged '
        '${repeatedNotesMerged == 1 ? 'note or drum hit' : 'notes or drum hits'} '
        'fell on the same step as another of the same pitch or drum lane '
        '(kick is both 35 and 36) and '
        '${repeatedNotesMerged == 1 ? 'was' : 'were'} merged into it.',
      );
    }
    if (notesShortened > 0) {
      lines.add(
        '$notesShortened '
        '${notesShortened == 1 ? 'note was' : 'notes were'} cut short: '
        'a pitch can only sound once at a time, so a note ends where the same '
        'pitch starts again'
        '${barsTruncated > 0 ? ', or at the end of the imported song' : ''}.',
      );
    }
    if (markersIgnored > 0) {
      lines.add(
        '$markersIgnored '
        '${markersIgnored == 1 ? 'marker was' : 'markers were'} '
        'ignored: a project has at most $writerImportMaxSections sections.',
      );
    }
    if (barsTruncated > 0) {
      lines.add(
        'The song was cut to $writerImportMaxBars bars; '
        '$barsTruncated bars at the end '
        '($notesPastLimitDropped notes) were not imported.',
      );
    }
    return lines;
  }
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
  List<ImportedRepeat> repeats = const [],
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
            ? note.withDuration(limitTicks - note.startTick)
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
          program: track.program,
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
  // A repeated passage that fits one section is bounded by a section at each
  // end, so its repeat count can be that section's repeat.
  final candidateRepeats = <ImportedRepeat>[
    for (final repeat in repeats)
      if (repeat.count >= 2 &&
          repeat.startBar >= 0 &&
          repeat.startBar < totalBars &&
          math.min(repeat.endBar, totalBars) > repeat.startBar &&
          math.min(repeat.endBar, totalBars) - repeat.startBar <= melodyMaxBars)
        ImportedRepeat(
          startBar: repeat.startBar,
          endBar: math.min(repeat.endBar, totalBars),
          count: repeat.count,
        ),
  ];
  final boundaryBars = <int>{
    ...markerAtBar.keys,
    for (final repeat in candidateRepeats) ...[
      repeat.startBar,
      if (repeat.endBar < totalBars) repeat.endBar,
    ],
  };
  // Markers and repeat boundaries split the song in time order while the
  // section count stays within [writerImportMaxSections]; the rest are ignored
  // (the first marker of bar 0 only names the first section and splits
  // nothing).
  final segmentStarts = <int>[0];
  var markersIgnored = 0;
  for (final bar in (boundaryBars.toList()..sort())) {
    if (bar == 0) continue;
    final next = [...segmentStarts, bar];
    if (_sectionCount(next, totalBars) > writerImportMaxSections) {
      if (markerAtBar.containsKey(bar)) markersIgnored++;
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
  // A repeat is kept when it is exactly one section of the plan.
  final repeatOfSection = <int, int>{};
  var repeatsClamped = 0;
  for (final repeat in candidateRepeats) {
    final index = plan.indexWhere(
      (part) =>
          part.startBar == repeat.startBar &&
          part.startBar + part.bars == repeat.endBar,
    );
    if (index >= 0 && !repeatOfSection.containsKey(index)) {
      if (repeat.count > writerImportMaxRepeat) repeatsClamped++;
      repeatOfSection[index] = math.min(repeat.count, writerImportMaxRepeat);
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
  final melodyPerformances = <String, WriterMelodyPerformance>{};
  var fretboardNotes = 0;
  // A track of the file is one track of the song, named after its first lane.
  final melodyTrackIds = [for (final _ in melodyTracks) generateId()];
  final drumTrackId = generateId();

  for (var s = 0; s < plan.length; s++) {
    final part = plan[s];
    final startTick = part.startBar * measureTicks;
    final endTick = startTick + part.bars * measureTicks;
    final label = _sectionLabel(part, plan.length, s, singleSectionLabel);
    final lanes = <SongLane>[];

    for (final (index, track) in melodyTracks.indexed) {
      final notes = <NotePatternNote>[];
      final positions = <String, FretboardNotePosition>{};
      for (final note in track.notes) {
        if (note.startTick >= endTick || note.endTick <= startTick) continue;
        if (note.endTick > endTick) splits++;
        final start = math.max(note.startTick, startTick) - startTick;
        final end = math.min(note.endTick, endTick) - startTick;
        final id = generateId();
        notes.add(
          NotePatternNote(
            id: id,
            midiNote: note.midi,
            startTick: start,
            durationTicks: end - start,
          ),
        );
        final position = note.position;
        if (position != null) positions[id] = position;
      }
      final blocks = <SongBlock>[];
      if (notes.isNotEmpty) {
        notesImported += notes.length;
        final pattern = _melodyPattern(track.label, notes, measureTicks);
        melodyPatterns.add(pattern);
        if (positions.isNotEmpty) {
          fretboardNotes += positions.length;
          melodyPerformances[pattern.id] = WriterMelodyPerformance(
            instrument: HarmonyLaneInstrument.fretboard,
            fretboardPositionsByNoteId: positions,
          );
        }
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
          id: s == 0 ? melodyTrackIds[index] : generateId(),
          kind: SongLaneKind.melody,
          order: lanes.length,
          label: track.label,
          blocks: blocks,
          volume: track.volume,
          pan: track.pan,
          melodySound: writerSoundForGmProgram(track.program),
          sourceProgram: track.program,
          trackId: melodyTrackIds[index],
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
          id: s == 0 ? drumTrackId : generateId(),
          kind: SongLaneKind.drum,
          order: lanes.length,
          label: 'Drums',
          blocks: blocks,
          trackId: drumTrackId,
        ),
      );
    }

    sections.add(
      SongSection(
        id: generateId(),
        label: label,
        lengthBars: part.bars,
        order: s,
        repeat: repeatOfSection[s] ?? 1,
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
      melodyPerformancesByPatternId: melodyPerformances,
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
      fretboardNotesImported: fretboardNotes,
      repeatsKept: repeatOfSection.length,
      repeatsNotKept: repeats.length - repeatOfSection.length,
      repeatsClamped: repeatsClamped,
      repeatPlays: [
        for (final section in sections)
          if (section.repeat > 1)
            (section.label ?? 'Part ${section.order + 1}', section.repeat),
      ],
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
        result[lastIndex] = last.withDuration(note.startTick - last.startTick);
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

// ── Meter, tempo, key, sound ─────────────────────────────────────────────────

class WriterMeter {
  const WriterMeter(
    this.beats,
    this.unit,
    this.changesDropped,
    this.fallback,
    this.rewrite,
  );

  final int beats;
  final int unit;
  final int changesDropped;
  final String? fallback;
  final String? rewrite;
}

/// The project meter from the file's first time signature in time (not in
/// track order); later events that change it are counted as dropped. x/2 is
/// written in quarters and even x/16 in eighths, so the grid stays 4 steps per
/// quarter, and the rewrite is reported.
WriterMeter resolveWriterMeter(
  List<(int tick, int numerator, int denominator)> unsorted,
) {
  if (unsorted.isEmpty) return const WriterMeter(4, 4, 0, null, null);
  final events = stableSorted(unsorted, (a, b) => a.$1.compareTo(b.$1));
  final first = events.first;
  var changes = 0;
  for (final event in events.skip(1)) {
    if (event.$2 != first.$2 || event.$3 != first.$3) changes++;
  }
  var beats = first.$2;
  var unit = first.$3;
  String? rewrite;
  if (unit == 2) {
    beats *= 2;
    unit = 4;
    rewrite =
        'The file\'s ${first.$2}/2 is counted in quarter notes: the project '
        'is in $beats/4, with the same bar length.';
  } else if (unit == 16 && beats.isEven) {
    beats ~/= 2;
    unit = 8;
    rewrite =
        'The file\'s ${first.$2}/16 is counted in eighth notes: the project '
        'is in $beats/8, with the same bar length.';
  }
  final supported =
      (unit == 4 || unit == 8 || unit == 16) && beats >= 1 && beats <= 32;
  if (!supported) {
    return WriterMeter(
      4,
      4,
      changes,
      'The time signature ${first.$2}/${first.$3} is not supported by the '
      'Writer; the project is in 4/4.',
      null,
    );
  }
  return WriterMeter(beats, unit, changes, null, rewrite);
}

class WriterTempo {
  const WriterTempo(this.bpm, this.changes, this.clamped);

  final int bpm;
  final int changes;
  final bool clamped;
}

/// The song's average tempo: total quarter notes over total time, weighting
/// every tempo by how long it lasts, up to [lastTick].
WriterTempo averageWriterTempo(
  List<(int tick, int microsPerQuarter)> events,
  int lastTick,
) {
  if (events.isEmpty) return const WriterTempo(120, 0, false);
  final ordered = stableSorted(events, (a, b) => a.$1.compareTo(b.$1));
  var changes = 0;
  for (var i = 1; i < ordered.length; i++) {
    if (ordered[i].$2 != ordered[i - 1].$2) changes++;
  }
  var weighted = 0.0;
  var current = 500000; // the MIDI default, 120 BPM, until the first event
  var at = 0;
  for (final event in ordered) {
    final tick = math.min(event.$1, lastTick);
    if (tick > at) {
      weighted += current * (tick - at);
      at = tick;
    }
    current = event.$2;
  }
  if (lastTick > at) weighted += current * (lastTick - at);
  final microsPerQuarter = lastTick == 0 ? current : weighted / lastTick;
  final bpm = (60000000 / microsPerQuarter).round();
  return WriterTempo(bpm.clamp(20, 300), changes, bpm < 20 || bpm > 300);
}

/// A key as the Writer stores it: root pitch class 0–11 and scale name.
class WriterKey {
  const WriterKey(this.root, this.scale);

  final int root;
  final String scale;

  @override
  bool operator ==(Object other) =>
      other is WriterKey && other.root == root && other.scale == scale;

  @override
  int get hashCode => Object.hash(root, scale);
}

/// A key signature (sharps −7…7, negative for flats) and mode (0 major /
/// 1 minor) → root pitch class and scale name; null for a value outside that
/// range.
WriterKey? writerKeyFromSignature(int sharps, int scale) {
  if (sharps < -7 || sharps > 7 || (scale != 0 && scale != 1)) return null;
  final major = ((sharps * 7) % 12 + 12) % 12;
  return scale == 0
      ? WriterKey(major, 'major')
      : WriterKey((major + 9) % 12, 'minor');
}

/// General MIDI program → Writer melody sound: guitars on their own, basses on
/// the plucked string of the clean guitar, everything else on the piano.
MelodyLaneSound writerSoundForGmProgram(int? program) => switch (program) {
  29 || 30 => MelodyLaneSound.distortedGuitar,
  != null && >= 24 && <= 39 => MelodyLaneSound.cleanGuitar,
  _ => MelodyLaneSound.piano,
};

/// A lane or section label: whitespace collapsed, at most 40 characters.
String clipWriterLabel(String value) {
  final collapsed = value.replaceAll(RegExp(r'\s+'), ' ').trim();
  return collapsed.length <= 40 ? collapsed : collapsed.substring(0, 40).trim();
}
