/// Takes a Fretboard or Piano selection, or a saved shape, to the Writer, and
/// offers any other idea to it the same way.
library;

import 'dart:convert';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/harmonic_analysis.dart';
import '../../models/harmony_lane_instrument.dart';
import '../../models/save_system.dart';
import '../../models/songwriter.dart';
import '../../schema/rules/songwriter_rules.dart'
    show isWriterEligibleHarmonySnapshot, isWriterEligibleNativeSelection;
import '../../schema/rules/save_system_rules.dart' show resolveSaveInProject;
import '../../store/save_system_store.dart';
import '../../store/settings_store.dart';
import '../../store/songwriter_store.dart';
import '../../store/workspace_navigation_store.dart';
import '../../utils/note_utils.dart';
import '../songwriter/add_to_writer_sheet.dart';
import 'instrument_binding.dart';

const _sourceChanged =
    'The instrument selection changed. Start the transfer again.';
const _saveChanged = 'This save changed while you were choosing a Writer bar.';

/// Opens Add to Writer for what is selected on the instrument, or for
/// [reuseSave] when one is given.
Future<void> startWriterHandoff({
  required BuildContext context,
  required WidgetRef ref,
  required InstrumentBinding binding,
  required List<ChordDetectionResult> chordResults,
  VoidCallback? onAdded,
  SaveEntry? reuseSave,
}) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  void say(String message) =>
      messenger?.showSnackBar(SnackBar(content: Text(message)));

  final List<WriterSource> sources;
  if (reuseSave != null) {
    final projectId = selectedWriterProjectId(ref.read(saveSystemProvider));
    final save = projectId == null
        ? null
        : resolveSaveInProject(
            ref.read(saveSystemProvider),
            projectId,
            reuseSave.id,
          );
    if (save == null ||
        save.snapshot.instrument != binding.captureSnapshot(ref).instrument) {
      say('This save is no longer available in the selected project.');
      return;
    }
    if (!_isEligibleWriterSource(save.snapshot)) {
      say(_unavailableReason(save.snapshot));
      return;
    }
    sources = [_savedSource(ref, save)];
  } else {
    final snapshot = binding.captureSnapshot(ref);
    if (!isWriterEligibleNativeSelection(snapshot)) {
      say(_unavailableReason(snapshot));
      return;
    }
    sources = _liveSources(ref, binding, snapshot, chordResults);
  }

  await offerToWriter(
    context: context,
    ref: ref,
    sources: sources,
    onAdded: onAdded,
  );
}

/// Opens Add to Writer for [sources]. After an addition [onAdded] runs, then a
/// notice offers to open the Writer: the user stays where they are.
Future<void> offerToWriter({
  required BuildContext context,
  required WidgetRef ref,
  required List<WriterSource> sources,
  VoidCallback? onAdded,
}) async {
  if (sources.isEmpty) return;
  // The panel this started from may be gone when the notice shows.
  final messenger = ScaffoldMessenger.maybeOf(context);
  final navigation = ref.read(workspaceNavigationProvider.notifier);
  final width = MediaQuery.sizeOf(context).width;
  final added = await showAddToWriterSheet(context: context, sources: sources);
  if (added == null) return;
  onAdded?.call();
  final what = added.name != null && added.source == sources.last
      ? added.name!
      : added.source.label;
  final where = '${added.sectionName}, ${sourceBars(added.source, added.bar)}';
  messenger
    ?..clearSnackBars()
    ..showSnackBar(
      SnackBar(
        content: Text(
          added.replaced == null
              ? 'Added $what · $where'
              : '$what replaced ${added.replaced} · $where',
        ),
        // Leaves Add to Writer free on a phone on its side, where it is at
        // the end of the bottom row.
        behavior: SnackBarBehavior.floating,
        width: math.min(width - 24, 420),
        actionOverflowThreshold: 0.5,
        // A notice with an action would otherwise stay until dismissed.
        persist: false,
        action: SnackBarAction(
          label: 'Open Writer',
          onPressed: () => navigation.open(AppWorkspace.writer),
        ),
      ),
    );
}

/// The recognized chords, best first, then the exact notes.
List<WriterSource> _liveSources(
  WidgetRef ref,
  InstrumentBinding binding,
  InstrumentSnapshot snapshot,
  List<ChordDetectionResult> chordResults,
) {
  final spelling = ref.read(settingsProvider).noteSpelling;
  final instrument = HarmonyLaneInstrument.fromJson(snapshot.instrument)!;
  final pitchNames = [
    for (final note in ref.read(binding.exactNotes)) note.pitchClass,
  ];
  final notifier = ref.read(songwriterProvider.notifier);

  bool changed() {
    final current = binding.captureSnapshot(ref);
    return !_isEligibleWriterSource(current) ||
        !sameLiveSelection(snapshot, current);
  }

  String? insert(
    WriterPlacement placement, {
    required String name,
    ChordDetectionResult? chord,
  }) => changed()
      ? _sourceChanged
      : _insertHarmony(
          ref,
          placement,
          () => notifier.insertInstrumentSelectionAtBar(
            sectionId: placement.sectionId,
            startBar: placement.startBar,
            snapshot: chord == null ? snapshot : null,
            asExactHarmony: chord == null,
            chordSymbol: chord == null ? name : formatChordSymbol(chord),
            chordQuality: chord?.quality,
            chordRootPc: chord == null
                ? null
                : chromaticNotes.indexOf(chord.root),
            chordNotes: chord == null ? snapshot.selectedNotes : pitchNames,
            saveName: name,
            harmonyInstrument: instrument,
            laneId: placement.laneId,
            replaceBlockId: placement.replaced?.id,
            expectedProjectId: placement.projectId,
            createSectionIfMissing: placement.sectionId == null,
            stagedSectionLengthBars: newWriterSectionBars,
          ),
        );

  return [
    for (final chord in chordResults)
      WriterSource(
        label: formatChordSymbol(chord, spelling: spelling),
        initialName: formatChordSymbol(chord, spelling: spelling),
        laneKind: SongLaneKind.harmony,
        harmonyInstrument: instrument,
        canReplace: true,
        add: (placement, name) => insert(placement, name: name!, chord: chord),
      ),
    WriterSource(
      label: 'Exact notes',
      initialName: instrument == HarmonyLaneInstrument.piano
          ? 'Piano harmony'
          : 'Fretboard harmony',
      laneKind: SongLaneKind.harmony,
      harmonyInstrument: instrument,
      canReplace: true,
      add: (placement, name) => insert(placement, name: name!),
    ),
  ];
}

/// A shape of the Library, linked as it is: its placements share later edits.
WriterSource _savedSource(WidgetRef ref, SaveEntry save) {
  final notifier = ref.read(songwriterProvider.notifier);
  final snapshot = save.snapshot;

  bool changed(WriterPlacement placement) {
    final current = resolveSaveInProject(
      ref.read(saveSystemProvider),
      placement.projectId,
      save.id,
    );
    return current == null ||
        current.name != save.name ||
        !_isEligibleWriterSource(current.snapshot) ||
        jsonEncode(current.snapshot.toJson()) != jsonEncode(snapshot.toJson());
  }

  if (snapshot is HarmonyChordSnapshot) {
    return WriterSource(
      label: _savedChordLabel(
        snapshot,
        ref.read(settingsProvider).noteSpelling,
        save.name,
      ),
      laneKind: SongLaneKind.harmony,
      harmonyInstrument: snapshot.harmonyInstrument,
      // The store links a saved chord only to a lane set to its instrument.
      acceptsLane: (lane) =>
          lane.harmonyInstrument == snapshot.harmonyInstrument,
      canReplace: true,
      canReplaceSplitBars: true,
      add: (placement, _) => changed(placement)
          ? _saveChanged
          : _reason(
              notifier,
              notifier.insertWriterBlockFromSave(
                saveId: save.id,
                sectionId: placement.sectionId,
                laneKind: SongLaneKind.harmony,
                startBar: placement.startBar,
                laneId: placement.laneId,
                replaceBlockId: placement.replaced?.id,
                expectedProjectId: placement.projectId,
                createSectionIfMissing: placement.sectionId == null,
                stagedSectionLengthBars: newWriterSectionBars,
              ),
            ),
    );
  }
  final instrument = HarmonyLaneInstrument.fromJson(snapshot.instrument);
  return WriterSource(
    label: save.name,
    laneKind: SongLaneKind.harmony,
    harmonyInstrument: instrument,
    canReplace: true,
    add: (placement, _) => changed(placement)
        ? _saveChanged
        : _insertHarmony(
            ref,
            placement,
            () => notifier.insertInstrumentSelectionAtBar(
              sectionId: placement.sectionId,
              startBar: placement.startBar,
              snapshot: snapshot,
              asExactHarmony: true,
              chordSymbol: save.name,
              chordNotes: snapshot.selectedNotes,
              reuseSaveId: save.id,
              harmonyInstrument: instrument,
              laneId: placement.laneId,
              replaceBlockId: placement.replaced?.id,
              expectedProjectId: placement.projectId,
              createSectionIfMissing: placement.sectionId == null,
              stagedSectionLengthBars: newWriterSectionBars,
            ),
          ),
  );
}

/// Runs [insert] and, when it replaces a bar read from a file, drops the
/// chord part that bar still holds: it would keep playing the old chord.
String? _insertHarmony(
  WidgetRef ref,
  WriterPlacement placement,
  bool Function() insert,
) {
  final notifier = ref.read(songwriterProvider.notifier);
  return notifier.runHistoryGroup(() {
    if (!insert()) return _reason(notifier, false);
    final replaced = placement.replaced;
    if (replaced == null || replaced.chordSegments.isEmpty) return null;
    final block = ref
        .read(songwriterProvider)
        .sections
        .where((section) => section.id == placement.sectionId)
        .expand((section) => section.lanes)
        .where((lane) => lane.id == placement.laneId)
        .expand((lane) => lane.blocks)
        .where((block) => block.id == replaced.id)
        .firstOrNull;
    if (block != null) {
      notifier.updateHarmonyBlock(
        sectionId: placement.sectionId!,
        laneId: placement.laneId!,
        blockId: block.id,
        content: block,
      );
    }
    return null;
  });
}

String? _reason(SongwriterNotifier notifier, bool inserted) => inserted
    ? null
    : notifier.lastHarmonyMutationError ??
          'That Writer bar is no longer available. Choose another one.';

String _savedChordLabel(
  HarmonyChordSnapshot snapshot,
  NoteSpelling spelling,
  String fallback,
) {
  final block = snapshot.writerBlock;
  final symbol = block.chordSymbol;
  if (symbol == null) return fallback;
  if (block.chordRootPc == null || block.chordQuality == null) return symbol;
  return formatRecognizedChordLabel(
    symbol: symbol,
    rootPc: block.chordRootPc!,
    quality: block.chordQuality!,
    spelling: spelling,
  );
}

/// Whether two captures of the live instrument hold the same selection. The
/// scale drawn behind it is not part of it.
bool sameLiveSelection(InstrumentSnapshot first, InstrumentSnapshot second) {
  String key(InstrumentSnapshot snapshot) => jsonEncode(
    Map<String, dynamic>.from(snapshot.toJson())..remove('pendingScale'),
  );
  return key(first) == key(second);
}

bool _isEligibleWriterSource(InstrumentSnapshot snapshot) =>
    snapshot is HarmonyChordSnapshot
    ? isWriterEligibleHarmonySnapshot(snapshot)
    : isWriterEligibleNativeSelection(snapshot);

String _unavailableReason(InstrumentSnapshot snapshot) => switch (snapshot) {
  HarmonyChordSnapshot(:final harmonyInstrument) =>
    harmonyInstrument == HarmonyLaneInstrument.piano
        ? 'Piano Harmony saves need valid selected keys and matching Harmony notes to enter Writer.'
        : 'Fretboard Harmony saves need a valid Chord-mode shape with one note per string and matching Harmony notes to enter Writer.',
  FretboardSnapshot() => 'Fretboard selections need Chord mode with one note per string to enter Writer.',
  PianoSnapshot() => 'Piano selections need at least one unique key within the selected range to enter Writer.',
  _ => 'This instrument selection is not valid for Writer.',
};
