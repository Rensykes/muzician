/// Library rules – how saves are grouped, described, filtered and searched.
///
/// Pure Dart: the Library widgets only draw what these functions return.
library;

import '../../models/arrangement_content.dart';
import '../../models/harmonic_analysis.dart';
import '../../models/save_system.dart';
import '../../models/songwriter.dart';
import '../../utils/note_utils.dart';
import 'save_system_rules.dart';
import 'songwriter_playback_rules.dart' show snapshotMidiNotes;

// ─── Groups ───────────────────────────────────────────────────────────────────

/// Title of the group holding the saves kept directly in the opened project.
const String unfiledGroupTitle = 'Unfiled';

/// One folder of the Library with the saves shown under it.
class SaveLibraryGroup {
  const SaveLibraryGroup({
    required this.folderId,
    required this.title,
    required this.saves,
    this.isRoot = false,
    this.isWriterSection = false,
    this.otherSaves = 0,
  });

  final String folderId;

  /// Folder path below the opened project, e.g. `Ideas › Intro`.
  final String title;
  final List<SaveEntry> saves;

  /// The opened project (or Dump) itself.
  final bool isRoot;

  /// A Writer section: Writer owns its name, order and content.
  final bool isWriterSection;

  /// Saves filed here that this Library does not show, e.g. another
  /// instrument's.
  final int otherSaves;
}

/// Groups the saves [accepts] lets through by folder, in folder order.
///
/// A Writer section is one group: its lane categories are flattened into it and
/// it also lists the saves its blocks link to. A linked save kept directly in
/// the project is listed under its sections only, not again as unfiled.
/// Folders with nothing to show are left out unless [includeEmpty].
///
/// Without a [rootFolderId] every top-level folder is listed, [firstFolderId]
/// and what is in it before the others.
List<SaveLibraryGroup> buildSaveLibrary(
  SaveSystemState state, {
  required String? rootFolderId,
  String? firstFolderId,
  required bool Function(SaveEntry save) accepts,
  bool includeEmpty = false,
}) {
  final children = <String?, List<SaveFolder>>{};
  for (final folder in state.folders) {
    (children[folder.parentId] ??= []).add(folder);
  }
  for (final siblings in children.values) {
    siblings.sort((a, b) => a.order.compareTo(b.order));
  }

  // Insertion order of [titles] is the display order.
  final titles = <String, String>{};
  final sections = <String>{};
  final groupOf = <String, String>{};
  final laneOrder = <String, int>{};

  void visit(SaveFolder folder, List<String> path, String? sectionGroup) {
    if (groupOf.containsKey(folder.id)) return;
    groupOf[folder.id] = sectionGroup ?? folder.id;
    laneOrder[folder.id] = folder.writerLaneKind?.index ?? -1;
    if (sectionGroup == null) {
      titles[folder.id] = path.join(' › ');
      if (folder.writerSectionId != null) sections.add(folder.id);
    }
    final nextSection =
        sectionGroup ?? (folder.writerSectionId != null ? folder.id : null);
    for (final child in children[folder.id] ?? const <SaveFolder>[]) {
      visit(child, [...path, child.name], nextSection);
    }
  }

  if (rootFolderId == null) {
    final top = children[null] ?? const <SaveFolder>[];
    for (final folder in [
      ...top.where((folder) => folder.id == firstFolderId),
      ...top.where((folder) => folder.id != firstFolderId),
    ]) {
      visit(folder, [folder.name], null);
    }
  } else {
    titles[rootFolderId] = unfiledGroupTitle;
    groupOf[rootFolderId] = rootFolderId;
    for (final child in children[rootFolderId] ?? const <SaveFolder>[]) {
      visit(child, [child.name], null);
    }
  }

  final linkedGroups = <String, Map<String, int>>{};
  for (final link in state.writerLinks) {
    final group = groupOf[link.folderId];
    if (group == null) continue;
    final projectId = getProjectIdForFolder(state.folders, link.folderId);
    if (projectId == null ||
        !isWriterSaveLinkCategoryValid(
          state.folders,
          link,
          projectId: projectId,
        )) {
      continue;
    }
    (linkedGroups[link.saveId] ??= {}).putIfAbsent(
      group,
      () => link.laneKind.index,
    );
  }

  final members = <String, List<({SaveEntry save, int lane})>>{};
  final others = <String, int>{};
  for (final save in state.saves) {
    final home = groupOf[save.folderId];
    if (home == null) continue;
    if (!accepts(save)) {
      others[home] = (others[home] ?? 0) + 1;
      continue;
    }
    final linked = linkedGroups[save.id] ?? const <String, int>{};
    final places = <String, int>{
      if (home != rootFolderId || linked.isEmpty)
        home: laneOrder[save.folderId] ?? -1,
    };
    for (final MapEntry(key: group, value: lane) in linked.entries) {
      places.putIfAbsent(group, () => lane);
    }
    for (final MapEntry(key: group, value: lane) in places.entries) {
      (members[group] ??= []).add((save: save, lane: lane));
    }
  }

  return [
    for (final MapEntry(key: id, value: title) in titles.entries)
      if (includeEmpty || members.containsKey(id))
        SaveLibraryGroup(
          folderId: id,
          title: title,
          isRoot: id == rootFolderId,
          isWriterSection: sections.contains(id),
          otherSaves: others[id] ?? 0,
          saves: [
            for (final member
                in (members[id] ?? <({SaveEntry save, int lane})>[])
                  ..sort(_byLaneOrder))
              member.save,
          ],
        ),
  ];
}

int _byLaneOrder(
  ({SaveEntry save, int lane}) a,
  ({SaveEntry save, int lane}) b,
) {
  final byLane = a.lane.compareTo(b.lane);
  if (byLane != 0) return byLane;
  final byOrder = a.save.order.compareTo(b.save.order);
  return byOrder != 0 ? byOrder : a.save.createdAt.compareTo(b.save.createdAt);
}

// ─── Description ──────────────────────────────────────────────────────────────

/// What a save contains, as musical facts independent of note spelling.
class SaveFacts {
  const SaveFacts({
    this.symbol,
    this.rootPc,
    this.quality,
    this.notes = const [],
  });

  /// Chord label: recognised when [rootPc] and [quality] are set, otherwise the
  /// literal name given to an exact Harmony.
  final String? symbol;
  final int? rootPc;
  final String? quality;

  /// Distinct pitch classes, in chord order when the chord is recognised and
  /// from the lowest note up otherwise.
  final List<String> notes;
}

final _factsBySnapshot = Expando<SaveFacts>();

SaveFacts saveFacts(InstrumentSnapshot snapshot) =>
    _factsBySnapshot[snapshot] ??= _describe(snapshot);

SaveFacts _describe(InstrumentSnapshot snapshot) {
  final block = switch (snapshot) {
    HarmonyChordSnapshot(:final writerBlock) => writerBlock,
    WriterBlockSnapshot() => snapshot,
    _ => null,
  };
  final notes = _distinctNotes(snapshot);
  if (block != null) {
    final symbol = block.chordSymbol?.trim();
    if (symbol == null || symbol.isEmpty) return SaveFacts(notes: notes);
    // An exact Harmony keeps the user's label: its chord is never inferred, it
    // only lends its notes a familiar order.
    if (block.chordRootPc == null || block.chordQuality == null) {
      final chord = _detect(snapshot, notes);
      return SaveFacts(
        symbol: symbol,
        notes: chord == null
            ? notes
            : _chordOrder(notes, getChordNotes(chord.root, chord.quality)),
      );
    }
    return _chordFacts(symbol, block.chordRootPc, block.chordQuality, notes);
  }
  final pending = snapshot.pendingChord;
  if (pending != null) {
    final tones = getChordNotes(toSharp(pending.root), pending.quality);
    // A chord picked before the notes changed no longer describes them.
    if (notes.every(tones.contains)) {
      return _chordFacts(
        pending.symbol,
        noteToPC[toSharp(pending.root)],
        pending.quality,
        notes,
      );
    }
  }
  if (snapshot is FretboardSnapshot || snapshot is PianoSnapshot) {
    final chord = _detect(snapshot, notes);
    if (chord != null) {
      return _chordFacts(
        formatChordSymbol(chord),
        noteToPC[chord.root],
        chord.quality,
        notes,
      );
    }
  }
  return SaveFacts(notes: notes);
}

/// The chord [notes] spell, named after its lowest note when it can be.
ChordDetectionResult? _detect(InstrumentSnapshot snapshot, List<String> notes) {
  if (notes.length < 3) return null;
  final played = snapshotMidiNotes(snapshot);
  if (played.isNotEmpty) {
    return detectChordResultsFromExactNotes([
      for (final midi in played)
        ExactSelectionNote(
          midiNote: midi,
          pitchClass: chromaticNotes[midi % 12],
        ),
    ]).firstOrNull;
  }
  final chord = detectFirstChord(notes);
  return chord == null
      ? null
      : ChordDetectionResult(root: chord.root, quality: chord.quality);
}

SaveFacts _chordFacts(
  String symbol,
  int? rootPc,
  String? quality,
  List<String> notes,
) {
  if (rootPc == null ||
      quality == null ||
      !chordIntervals.containsKey(quality)) {
    return SaveFacts(symbol: symbol, notes: notes);
  }
  final tones = getChordNotes(chromaticNotes[rootPc % 12], quality);
  return SaveFacts(
    symbol: symbol,
    rootPc: rootPc % 12,
    quality: quality,
    notes: notes.isEmpty ? tones : _chordOrder(notes, tones),
  );
}

List<String> _chordOrder(List<String> notes, List<String> tones) => [
  ...tones.where(notes.contains),
  ...notes.where((note) => !tones.contains(note)),
];

List<String> _distinctNotes(InstrumentSnapshot snapshot) {
  final played = snapshotMidiNotes(snapshot);
  final names = played.isEmpty
      ? snapshot.selectedNotes.map(toSharp)
      : played.map((midi) => chromaticNotes[midi % 12]);
  return names.toSet().toList();
}

/// Chord label in the chosen spelling, or null when the save is not a chord.
String? saveChordLabel(SaveFacts facts, NoteSpelling spelling) {
  final symbol = facts.symbol;
  if (symbol == null) return null;
  final rootPc = facts.rootPc;
  final quality = facts.quality;
  return rootPc == null || quality == null
      ? symbol
      : formatRecognizedChordLabel(
          symbol: symbol,
          rootPc: rootPc,
          quality: quality,
          spelling: spelling,
        );
}

/// The line under a save's name: chord (when the name does not already say it)
/// and notes for shapes, size and content for everything else.
String saveSubtitle(SaveEntry save, NoteSpelling spelling) {
  final snapshot = save.snapshot;
  switch (snapshot) {
    case PianoRollSnapshot():
      return '${_count(snapshot.notes.length, 'note')} · '
          '${_count(snapshot.totalMeasures, 'bar')}';
    case DrumLoopSnapshot(:final pattern):
      return _drumSummary(pattern);
    case SongwriterProjectSnapshot(:final sections, :final config):
      final bars = sections.fold(0, (sum, s) => sum + s.lengthBars * s.repeat);
      return '${_count(sections.length, 'section')} · '
          '${_count(bars, 'bar')} · ${config.tempo} BPM';
    case WriterBlockSnapshot() when snapshot.laneKind != SongLaneKind.harmony:
      return switch (snapshot.laneKind) {
        SongLaneKind.drum =>
          snapshot.drumPattern == null
              ? 'Drums'
              : 'Drums · ${_drumSummary(snapshot.drumPattern!)}',
        SongLaneKind.melody =>
          'Melody · ${_count(snapshot.melodyPattern?.notes.length ?? 0, 'note')}',
        SongLaneKind.guitarStrum =>
          'Strum · ${_count(snapshot.guitarStrumPattern?.events.length ?? 0, 'stroke')}',
        SongLaneKind.audio => 'Audio',
        SongLaneKind.save || SongLaneKind.harmony => 'Voicing',
      };
    case WriterBlockSnapshot(isSilent: true):
      return 'Lyrics';
    default:
      break;
  }
  final facts = saveFacts(snapshot);
  final chord = saveChordLabel(facts, spelling);
  final notes = facts.notes
      .map((note) => formatRootChoiceLabel(note, spelling: spelling))
      .join('·');
  final scale = snapshot.pendingScale;
  final parts = [
    if (chord != null && chord != save.name.trim()) chord,
    if (notes.isNotEmpty) notes,
    if (chord == null && notes.isEmpty && scale != null)
      '${formatRootChoiceLabel(scale.root, spelling: spelling)} ${scale.scaleName}',
  ];
  return parts.isEmpty ? 'No notes' : parts.join(' · ');
}

String _drumSummary(DrumPattern pattern) {
  final sounds = pattern.lanes.where((l) => l.activeTicks.isNotEmpty).length;
  return '${sounds == 0 ? 'Empty' : _count(sounds, 'sound')} · '
      '${_count(pattern.lengthTicks, 'step')}';
}

String _count(int n, String noun) => '$n $noun${n == 1 ? '' : 's'}';

// ─── Filter and search ────────────────────────────────────────────────────────

enum SaveLibraryFilter {
  all('All'),
  chords('Chords'),
  free('Free ideas'),
  inWriter('In Writer');

  const SaveLibraryFilter(this.label);
  final String label;

  bool matches(SaveEntry save, Set<String> linkedSaveIds) => switch (this) {
    SaveLibraryFilter.all => true,
    // A phrase can add up to a chord without being one.
    SaveLibraryFilter.chords =>
      save.snapshot is! PianoRollSnapshot &&
          saveFacts(save.snapshot).symbol != null,
    SaveLibraryFilter.free => !linkedSaveIds.contains(save.id),
    SaveLibraryFilter.inWriter => linkedSaveIds.contains(save.id),
  };
}

/// Filters worth offering for [saves]: one that keeps all of them or none of
/// them would change nothing, so it is left out. [current] always stays.
List<SaveLibraryFilter> usefulSaveFilters(
  Iterable<SaveEntry> saves,
  Set<String> linkedSaveIds, {
  SaveLibraryFilter current = SaveLibraryFilter.all,
}) {
  final all = saves.toList();
  final useful = [
    for (final filter in SaveLibraryFilter.values.skip(1))
      if (filter == current ||
          (all.any((save) => filter.matches(save, linkedSaveIds)) &&
              !all.every((save) => filter.matches(save, linkedSaveIds))))
        filter,
  ];
  return useful.isEmpty ? const [] : [SaveLibraryFilter.all, ...useful];
}

/// A search hit. Lower [rank] first; [byNotes] when only the notes match.
typedef SaveMatch = ({int rank, bool byNotes});

final _noteQuery = RegExp(r'^([a-g])([#b♯♭]?)$', caseSensitive: false);
final _chordQuery = RegExp(r'^([a-g][#b♯♭]?)(.*)$', caseSensitive: false);
final _separators = RegExp(r'[\s,·\-]+');

String? _parseNote(String text) {
  final match = _noteQuery.firstMatch(text);
  if (match == null) return null;
  final accidental = switch (match.group(2)) {
    '#' || '♯' => '#',
    'b' || 'B' || '♭' => 'b',
    _ => '',
  };
  final note = toSharp('${match.group(1)!.toUpperCase()}$accidental');
  // Spellings outside the twelve note names, such as Cb or E#.
  return noteToPC.containsKey(note) ? note : null;
}

/// Notes named by [query], or null when it is not only note names.
List<String>? notesInQuery(String query) {
  final words = query.trim().split(_separators).where((w) => w.isNotEmpty);
  final notes = [for (final word in words) _parseNote(word)];
  return notes.isEmpty || notes.contains(null) ? null : notes.cast<String>();
}

/// Matches [save] by name, chord or contained notes; null when it does not.
SaveMatch? matchSave(SaveEntry save, String query) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return (rank: 0, byNotes: false);
  final name = save.name.trim().toLowerCase();
  if (name == q) return (rank: 0, byNotes: false);

  final notes = notesInQuery(q);
  final facts = saveFacts(save.snapshot);
  final chord = _matchChord(facts, q);
  if (chord == _ChordMatch.exact) return (rank: 1, byNotes: false);
  // "C" must find "Open C", not every name with a c in it.
  final inName = notes == null
      ? name.contains(q)
      : name.split(RegExp(r'\s+')).contains(q);
  if (inName) return (rank: 2, byNotes: false);
  if (chord == _ChordMatch.sameRoot) return (rank: 3, byNotes: false);
  if (q.length > 1 &&
      notes == null &&
      NoteSpelling.values.any(
        (spelling) =>
            saveChordLabel(facts, spelling)?.toLowerCase().contains(q) ?? false,
      )) {
    return (rank: 4, byNotes: false);
  }
  if (notes != null && notes.every(facts.notes.contains)) {
    return (rank: 5, byNotes: true);
  }
  return null;
}

enum _ChordMatch { none, sameRoot, exact }

_ChordMatch _matchChord(SaveFacts facts, String q) {
  final rootPc = facts.rootPc;
  final quality = facts.quality?.toLowerCase();
  final parsed = _chordQuery.firstMatch(q);
  if (rootPc == null || quality == null || parsed == null) {
    return _ChordMatch.none;
  }
  final root = _parseNote(parsed.group(1)!);
  if (root == null || noteToPC[root] != rootPc) return _ChordMatch.none;
  final rest = switch (parsed.group(2)!) {
    'maj' || 'major' when quality.isEmpty => '',
    'min' || 'minor' => 'm',
    final other => other,
  };
  if (rest == quality) return _ChordMatch.exact;
  // "Cm" is minor, not the start of "Cmaj7".
  if (rest == 'm' && quality.startsWith('maj')) return _ChordMatch.none;
  return quality.startsWith(rest) ? _ChordMatch.sameRoot : _ChordMatch.none;
}
