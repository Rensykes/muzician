/// Songwriter project Riverpod store with per-project session auto-save.
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart'
    show ErrorDescription, FlutterError, FlutterErrorDetails, ValueListenable;
import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/fretboard.dart';
import '../models/guitar_sound.dart' show GuitarTone;
import '../models/harmony_lane_instrument.dart';
import '../models/piano.dart';
import '../models/project_config.dart';
import '../models/save_system.dart';
import '../models/arrangement_content.dart';
import '../models/songwriter.dart';
import '../schema/rules/save_system_rules.dart';
import '../schema/rules/fretboard_rules.dart' show tunings;
import '../schema/rules/piano_rules.dart' as piano_rules;
import '../schema/rules/songwriter_bar_split_rules.dart';
import '../schema/rules/songwriter_playback_rules.dart'
    show harmonyBlockMidiNotes, snapshotMidiNotes;
import '../schema/rules/songwriter_rhythm_rules.dart' as rhythm_rules;
import '../schema/rules/songwriter_rules.dart';
import '../schema/rules/songwriter_melody_instrument_rules.dart';
import '../schema/rules/songwriter_name_rules.dart';
import '../schema/rules/songwriter_section_ops_rules.dart';
import '../schema/rules/songwriter_section_split_rules.dart';
import '../schema/rules/songwriter_segment_rules.dart';
import '../schema/rules/songwriter_slice_rules.dart';
import '../schema/rules/songwriter_third_above_rules.dart';
import '../schema/rules/songwriter_track_rules.dart';
import '../schema/rules/songwriter_voicing_rules.dart';
import '../utils/note_utils.dart';
import 'save_system_store.dart';
import 'fretboard_store.dart' show fretboardProvider;
import 'piano_store.dart' show pianoProvider;
import 'settings_store.dart';
import 'songwriter_sessions_store.dart';
import 'writer_save_binding_store.dart';
import 'writer_save_sync_store.dart';
import 'project_snapshot_history.dart';

SongwriterProjectSnapshot _emptyProject() => const SongwriterProjectSnapshot(
  config: SongwriterConfig(
    tempo: 120,
    beatsPerBar: 4,
    beatUnit: 4,
    keyRoot: 0,
    keyScaleName: 'major',
  ),
  sections: [],
);

/// Bumped when Undo or Redo brings back content edited at another tempo: its
/// stretched clips may have been rendered for that tempo and need a new render.
final songwriterStretchRetimeProvider = StateProvider<int>((ref) => 0);

class WriterReconciliationConflict {
  const WriterReconciliationConflict({
    required this.projectId,
    required this.blockId,
    required this.canonicalSaveId,
    required this.recoveredSaveId,
  });

  final String projectId;
  final String blockId;
  final String canonicalSaveId;
  final String recoveredSaveId;
}

final writerReconciliationConflictsProvider =
    StateProvider<List<WriterReconciliationConflict>>((ref) => const []);

String _writerReconciliationConflictKey(
  WriterReconciliationConflict conflict,
) => '${conflict.projectId}/${conflict.blockId}/${conflict.canonicalSaveId}';

class HarmonyChordMutationResult {
  const HarmonyChordMutationResult({
    required this.success,
    this.blockId,
    this.harmonyInstrument,
    this.errorMessage,
  });

  final bool success;
  final String? blockId;
  final HarmonyLaneInstrument? harmonyInstrument;
  final String? errorMessage;
}

class HarmonyInstrumentEditResult {
  const HarmonyInstrumentEditResult({
    required this.success,
    this.snapshot,
    this.errorMessage,
  });

  final bool success;
  final HarmonyChordSnapshot? snapshot;
  final String? errorMessage;
}

enum WriterProjectCreationDisposition { keep, discard, cancel }

enum WriterProjectCreationStatus {
  created,
  cancelled,
  dispositionRequired,
  invalidName,
  noSelectedProject,
  busy,
  storageFailure,
  recoveryRequired,
}

class WriterProjectCreationResult {
  const WriterProjectCreationResult({
    required this.status,
    this.projectId,
    this.error,
  });

  final WriterProjectCreationStatus status;
  final String? projectId;
  final Object? error;

  bool get succeeded => status == WriterProjectCreationStatus.created;
}

/// Saves filed in a new folder of a project created by
/// [SongwriterNotifier.createSaveProject]. Each save keeps the [id] its
/// Writer content already refers to.
class WriterProjectLibrarySeed {
  const WriterProjectLibrarySeed({
    required this.folderName,
    required this.saves,
  });

  final String folderName;
  final List<({String id, String name, InstrumentSnapshot snapshot})> saves;
}

class _RemovedWriterFolderSubtree {
  const _RemovedWriterFolderSubtree({
    required this.folders,
    required this.saveLocations,
  });

  final List<SaveFolder> folders;
  final Map<String, (String, int)> saveLocations;
}

class SongwriterNotifier extends Notifier<SongwriterProjectSnapshot> {
  bool _hydrating = false;
  bool _suppressHistory = false;
  bool _suppressNextProjectSelectionSideEffects = false;
  SongwriterProjectSnapshot? _trackedState;
  final Map<String, _RemovedWriterFolderSubtree> _removedWriterFolderSubtrees =
      {};
  final ProjectSnapshotHistory<SongwriterProjectSnapshot> _history =
      ProjectSnapshotHistory();

  String? lastHarmonyMutationError;
  WriterProjectCreationResult? lastProjectCreationResult;

  bool get canUndo => _history.canUndo;
  bool get canRedo => _history.canRedo;
  int get undoCount => _history.undoCount;
  int get redoCount => _history.redoCount;
  int get historyRevision => _history.revision;
  ValueListenable<int> get historyRevisionListenable =>
      _history.revisionListenable;

  @override
  SongwriterProjectSnapshot build() {
    ref.onDispose(_history.dispose);
    // React to project selection changes.
    ref.listen<String?>(saveSystemProvider.select((s) => s.selectedProjectId), (
      prev,
      next,
    ) {
      final stagedSwitch =
          prev != next && _suppressNextProjectSelectionSideEffects;
      if (stagedSwitch) _suppressNextProjectSelectionSideEffects = false;
      // Persist outgoing immediately.
      if (prev != null && prev != next && !stagedSwitch) {
        final projectStillExists = ref
            .read(saveSystemProvider)
            .folders
            .any((folder) => folder.id == prev);
        if (projectStillExists) {
          ref.read(songwriterSessionsProvider.notifier).put(prev, state);
        }
      }
      if (prev != next) _history.clear();
      if (next == null) {
        _hydrating = true;
        state = _emptyProject();
        _hydrating = false;
        return;
      }
      _hydrating = true;
      final session = ref.read(songwriterSessionsProvider.notifier).get(next);
      if (session != null) {
        state = _withTracks(session);
      } else {
        state = _defaultFor(next);
      }
      _hydrating = false;
      if (!stagedSwitch) {
        unawaited(
          reconcileCurrentProject().catchError(_reportWriterSyncFailure),
        );
      }
    });

    // Cold start: the listener above only fires on project *changes*. When a
    // project is already selected (restored during hydrate) before this provider
    // is first read, seed directly from its saved working draft — otherwise the
    // Writer would open blank until the user switched projects.
    final id = ref.read(saveSystemProvider).selectedProjectId;
    if (id == null) {
      final empty = _emptyProject();
      _trackedState = empty;
      return empty;
    }
    final session = ref.read(songwriterSessionsProvider.notifier).get(id);
    final initial = session == null ? _defaultFor(id) : _withTracks(session);
    _trackedState = initial;
    return initial;
  }

  @override
  set state(SongwriterProjectSnapshot value) {
    if (ref.read(writerProjectWriteFenceProvider) && !_hydrating) return;
    final previous = _trackedState;
    if (!_hydrating && !_suppressHistory && previous != null) {
      _history.recordChange(previous, value);
    }
    _trackedState = value;
    super.state = value;
    _schedulePersist(value);
  }

  /// [project] of the selected project with every lane on a track of the song.
  SongwriterProjectSnapshot _withTracks(SongwriterProjectSnapshot project) =>
      assignTrackIds(
        project,
        projectDefault: projectDefaultHarmonyInstrumentForSelectedProject,
      );

  SongwriterProjectSnapshot _defaultFor(String projectId) {
    final folder = ref
        .read(saveSystemProvider)
        .folders
        .firstWhere((f) => f.id == projectId);
    final cfg = folder.projectConfig ?? const ProjectConfig();
    return SongwriterProjectSnapshot(
      name: folder.name,
      config: SongwriterConfig(
        tempo: cfg.tempo,
        beatsPerBar: cfg.beatsPerBar,
        beatUnit: cfg.beatUnit,
        keyRoot: cfg.keyRootPc,
        keyScaleName: cfg.keyScaleName,
      ),
    );
  }

  /// Complete project default used as the dirty baseline while no valid named
  /// Writer Save is bound.
  SongwriterProjectSnapshot defaultProjectSnapshot(String projectId) =>
      _defaultFor(projectId);

  /// Compares the selected live Writer draft with its complete named-save
  /// materialization or project default. Shared by staged project creation and
  /// the UI-facing dirty provider without a provider self-dependency.
  bool isProjectDirty(String projectId) {
    final binding = ref.read(writerSaveBindingProvider)[projectId];
    final saveState = ref.read(saveSystemProvider);
    final saveId = binding?.activeSaveId;
    final entry = saveId == null
        ? null
        : resolveSaveInProject(saveState, projectId, saveId);
    if (entry?.snapshot is! SongwriterProjectSnapshot) {
      return jsonEncode(state.toJson()) !=
          jsonEncode(defaultProjectSnapshot(projectId).toJson());
    }
    final materialized = materializeCurrentContent();
    final baseline = binding?.materializedBaselineJson;
    return jsonEncode(materialized.toJson()) !=
        (baseline ?? jsonEncode(entry!.snapshot.toJson()));
  }

  HarmonyLaneInstrument get projectDefaultHarmonyInstrumentForSelectedProject {
    final saveState = ref.read(saveSystemProvider);
    final projectId = saveState.selectedProjectId;
    final project = projectId == null
        ? null
        : saveState.folders
              .where((folder) => folder.id == projectId)
              .firstOrNull;
    return project?.projectConfig?.defaultHarmonyInstrument ??
        ref.read(settingsProvider).defaultNewProjectHarmonyInstrument ??
        HarmonyLaneInstrument.fretboard;
  }

  /// Returns the persisted instrument for a destination Harmony Lane. A null
  /// [laneId] resolves to the primary existing lane, or the project default
  /// when the section has no Harmony Lane yet.
  HarmonyLaneInstrument? harmonyInstrumentForLane({
    required String sectionId,
    String? laneId,
  }) {
    final section = state.sections
        .where((candidate) => candidate.id == sectionId)
        .firstOrNull;
    if (section == null) return null;
    final lane = laneId == null
        ? section.lanes
              .where((candidate) => candidate.kind == SongLaneKind.harmony)
              .firstOrNull
        : section.lanes
              .where(
                (candidate) =>
                    candidate.id == laneId &&
                    candidate.kind == SongLaneKind.harmony,
              )
              .firstOrNull;
    return lane?.harmonyInstrument ??
        projectDefaultHarmonyInstrumentForSelectedProject;
  }

  /// Authors a chord and its native realization before publishing any Writer
  /// state. When [laneId] is null, the existing primary Harmony Lane is used;
  /// if the section has none, a default-instrument lane is staged and only
  /// committed after the chord can be realized.
  HarmonyChordMutationResult addHarmonyChord({
    required String sectionId,
    String? laneId,
    required SongBlock block,
    String? saveName,
  }) {
    lastHarmonyMutationError = null;
    final sectionIndex = state.sections.indexWhere(
      (section) => section.id == sectionId,
    );
    if (sectionIndex < 0 || block.isSilent) {
      return _harmonyMutationFailure('Choose a valid bar for the chord.');
    }
    final section = state.sections[sectionIndex];
    final existingLane = laneId == null
        ? section.lanes
              .where((lane) => lane.kind == SongLaneKind.harmony)
              .firstOrNull
        : section.lanes
              .where(
                (lane) =>
                    lane.id == laneId && lane.kind == SongLaneKind.harmony,
              )
              .firstOrNull;
    if (laneId != null && existingLane == null) {
      return _harmonyMutationFailure(
        'That chord track is no longer available.',
      );
    }
    if (block.startBar < 0 ||
        block.spanBars < 1 ||
        block.startBar >= section.lengthBars ||
        _blocksById(state).containsKey(block.id)) {
      return _harmonyMutationFailure('Choose a valid bar for the chord.');
    }
    final instrument =
        existingLane?.harmonyInstrument ??
        projectDefaultHarmonyInstrumentForSelectedProject;
    final lane =
        existingLane ??
        _bornWithSound(
          section,
          makeLane(
            kind: SongLaneKind.harmony,
            order: section.lanes.length,
            harmonyInstrument: instrument,
          ),
        );
    if (blocksOverlap(lane.blocks, block)) {
      return _harmonyMutationFailure('That bar already contains a chord.');
    }
    // Add chord always authors a new canonical Save. A caller may pass a
    // block copied from another placement, but that binding must not turn this
    // creation into an edit of the source Save.
    final newBlock = block.copyWith(clearSaveId: true);
    final writerBlock = _writerSnapshotFromBlock(state, lane, newBlock);
    if (writerBlock == null || !_hasChordContent(writerBlock)) {
      return _harmonyMutationFailure('Choose a chord before adding it.');
    }
    final composite = _buildHarmonyChordSnapshot(
      writerBlock,
      existing: newBlock.embedded,
      instrument: instrument,
    );
    if (composite == null) {
      return _harmonyMutationFailure(
        lastHarmonyMutationError ??
            'Could not create a playable realization for this chord.',
        instrument: instrument,
      );
    }

    final placed = newBlock.copyWith(embedded: composite);
    final updatedLane = lane.copyWith(
      harmonyInstrument: instrument,
      blocks: [...lane.blocks, placed],
    );
    final lanes = [...section.lanes];
    final laneIndex = lanes.indexWhere((candidate) => candidate.id == lane.id);
    if (laneIndex < 0) {
      lanes.add(updatedLane);
    } else {
      lanes[laneIndex] = updatedLane;
    }
    final sections = [...state.sections];
    sections[sectionIndex] = section.copyWith(lanes: lanes);
    _set(
      state.copyWith(sections: sections),
      saveNames: {
        if (saveName != null && saveName.trim().isNotEmpty) placed.id: saveName,
      },
    );
    return HarmonyChordMutationResult(
      success: true,
      blockId: placed.id,
      harmonyInstrument: instrument,
    );
  }

  HarmonyChordMutationResult _harmonyMutationFailure(
    String message, {
    HarmonyLaneInstrument? instrument,
  }) {
    lastHarmonyMutationError = message;
    return HarmonyChordMutationResult(
      success: false,
      harmonyInstrument: instrument,
      errorMessage: message,
    );
  }

  /// Adds a secondary Harmony Lane with its instrument chosen explicitly.
  /// Sections normally start with a project-default primary Harmony Lane, so
  /// this method refuses to create an explicit-instrument primary lane for a
  /// malformed or legacy section that has none.
  String? addHarmonyLane({
    required String sectionId,
    required HarmonyLaneInstrument harmonyInstrument,
    String? label,
  }) {
    final section = state.sections
        .where((candidate) => candidate.id == sectionId)
        .firstOrNull;
    if (section == null ||
        !section.lanes.any((lane) => lane.kind == SongLaneKind.harmony)) {
      return null;
    }
    return addLane(
      sectionId: sectionId,
      kind: SongLaneKind.harmony,
      label: label,
      harmonyInstrument: harmonyInstrument,
    );
  }

  /// Validates an edited native half and returns a standalone-ready composite
  /// that retains the canonical Writer chord. This method has no side effects;
  /// callers can save its result as a project-root Save without changing any
  /// Writer placement or link.
  HarmonyInstrumentEditResult buildStandaloneHarmonySaveSnapshot({
    required String saveId,
    required InstrumentSnapshot snapshot,
  }) {
    final projectId = ref.read(saveSystemProvider).selectedProjectId;
    if (projectId == null) {
      return const HarmonyInstrumentEditResult(
        success: false,
        errorMessage: 'Select a project before saving this chord.',
      );
    }
    final existing = resolveSaveInProject(
      ref.read(saveSystemProvider),
      projectId,
      saveId,
    )?.snapshot;
    if (existing is! HarmonyChordSnapshot) {
      return const HarmonyInstrumentEditResult(
        success: false,
        errorMessage: 'This save does not hold a chord for Writer.',
      );
    }
    if (snapshot is HarmonyChordSnapshot &&
        snapshot.harmonyInstrument != existing.harmonyInstrument) {
      return const HarmonyInstrumentEditResult(
        success: false,
        errorMessage: 'The edited instrument does not match this save.',
      );
    }
    final native = snapshot is HarmonyChordSnapshot
        ? snapshot.instrumentState
        : snapshot;
    final normalized = _validatedHarmonyInstrumentEdit(existing, native);
    if (normalized == null) {
      return HarmonyInstrumentEditResult(
        success: false,
        errorMessage: lastHarmonyMutationError,
      );
    }
    return HarmonyInstrumentEditResult(success: true, snapshot: normalized);
  }

  /// Saves an edited linked Harmony chord as a new manual project-root Save.
  /// The source Save and all Writer placements remain unchanged.
  String? saveStandaloneHarmonyEdit({
    required String sourceSaveId,
    required String name,
    required InstrumentSnapshot snapshot,
  }) {
    lastHarmonyMutationError = null;
    final projectId = ref.read(saveSystemProvider).selectedProjectId;
    if (projectId == null) {
      lastHarmonyMutationError = 'Select a project before saving this chord.';
      return null;
    }
    final validation = buildStandaloneHarmonySaveSnapshot(
      saveId: sourceSaveId,
      snapshot: snapshot,
    );
    if (!validation.success || validation.snapshot == null) {
      lastHarmonyMutationError = validation.errorMessage;
      return null;
    }
    final saveState = ref.read(saveSystemProvider);
    final project = saveState.folders
        .where((folder) => folder.id == projectId)
        .firstOrNull;
    if (project?.kind != SaveFolderKind.project) {
      lastHarmonyMutationError = 'Select a project before saving this chord.';
      return null;
    }
    final saveId = ref
        .read(saveSystemProvider.notifier)
        .saveSnapshot(name, projectId, validation.snapshot!);
    if (saveId == null) {
      lastHarmonyMutationError = ref
          .read(saveSystemProvider.notifier)
          .lastMutationError;
    }
    return saveId;
  }

  /// Copies a canonical Harmony chord Save to the project root without
  /// changing its source Save or any Writer placement/link.
  String? createStandaloneHarmonySave({
    required String sourceSaveId,
    required String name,
  }) {
    lastHarmonyMutationError = null;
    final projectId = ref.read(saveSystemProvider).selectedProjectId;
    if (projectId == null) {
      lastHarmonyMutationError = 'Select a project before saving this chord.';
      return null;
    }
    final saveState = ref.read(saveSystemProvider);
    final project = saveState.folders
        .where((folder) => folder.id == projectId)
        .firstOrNull;
    final source = resolveSaveInProject(saveState, projectId, sourceSaveId);
    if (project?.kind != SaveFolderKind.project ||
        source?.snapshot is! HarmonyChordSnapshot) {
      lastHarmonyMutationError = 'This save does not hold a chord for Writer.';
      return null;
    }
    final saveId = ref
        .read(saveSystemProvider.notifier)
        .saveSnapshot(name, projectId, source!.snapshot);
    if (saveId == null) {
      lastHarmonyMutationError = ref
          .read(saveSystemProvider.notifier)
          .lastMutationError;
    }
    return saveId;
  }

  /// Replaces one Harmony placement with a compatible composite Save. The
  /// selected Save remains canonical, and all timing, lane, lyrics, repeats,
  /// and other placement-local data stay on the existing block.
  bool replaceHarmonyBlockWithSave({
    required String sectionId,
    required String laneId,
    required String blockId,
    required String saveId,
  }) {
    lastHarmonyMutationError = null;
    final projectId = ref.read(saveSystemProvider).selectedProjectId;
    if (projectId == null) return false;
    final section = state.sections
        .where((candidate) => candidate.id == sectionId)
        .firstOrNull;
    final lane = section?.lanes
        .where((candidate) => candidate.id == laneId)
        .firstOrNull;
    final block = lane?.blocks
        .where((candidate) => candidate.id == blockId)
        .firstOrNull;
    if (section == null ||
        lane?.kind != SongLaneKind.harmony ||
        block == null) {
      return false;
    }
    final save = resolveSaveInProject(
      ref.read(saveSystemProvider),
      projectId,
      saveId,
    );
    final snapshot = save?.snapshot;
    if (snapshot is! HarmonyChordSnapshot ||
        snapshot.harmonyInstrument !=
            (lane!.harmonyInstrument ??
                projectDefaultHarmonyInstrumentForSelectedProject)) {
      lastHarmonyMutationError =
          'Choose a chord saved for this track’s instrument.';
      return false;
    }
    final normalized = _validatedHarmonyInstrumentEdit(
      snapshot,
      snapshot.instrumentState,
    );
    if (normalized == null) return false;
    final writerBlock = normalized.writerBlock;
    _replaceLane(sectionId, laneId, (currentLane) {
      if (currentLane.kind != SongLaneKind.harmony) return currentLane;
      return currentLane.copyWith(
        blocks: [
          for (final currentBlock in currentLane.blocks)
            if (currentBlock.id == blockId)
              currentBlock.copyWith(
                saveId: saveId,
                embedded: normalized,
                chordSymbol: writerBlock.chordSymbol,
                chordQuality: writerBlock.chordQuality,
                chordRootPc: writerBlock.chordRootPc,
                chordNotes: writerBlock.chordNotes,
                romanNumeral: writerBlock.romanNumeral,
                clearChordIdentity:
                    writerBlock.chordRootPc == null &&
                    writerBlock.chordQuality == null,
                clearRomanNumeral: writerBlock.romanNumeral == null,
                isSilent: writerBlock.isSilent,
              )
            else
              currentBlock,
        ],
      );
    });
    return true;
  }

  HarmonyChordSnapshot? _validatedHarmonyInstrumentEdit(
    HarmonyChordSnapshot canonical,
    InstrumentSnapshot native,
  ) {
    lastHarmonyMutationError = null;
    final matchesInstrument = switch (canonical.harmonyInstrument) {
      HarmonyLaneInstrument.fretboard => native is FretboardSnapshot,
      HarmonyLaneInstrument.piano => native is PianoSnapshot,
    };
    if (!matchesInstrument) {
      lastHarmonyMutationError =
          'This chord needs a '
          '${canonical.harmonyInstrument == HarmonyLaneInstrument.piano ? 'piano' : 'guitar'} '
          'track.';
      return null;
    }
    if (!hasHarmonyContent(canonical.writerBlock)) {
      lastHarmonyMutationError = 'This save has invalid chord data.';
      return null;
    }
    if (!isWriterEligibleNativeSelection(native)) {
      lastHarmonyMutationError =
          native is FretboardSnapshot &&
              native.inputMode != FretboardInputMode.chord
          ? 'Switch the Fretboard to Chord mode and select at most one note per string.'
          : 'Choose a valid, non-empty native instrument selection.';
      return null;
    }
    final expected = _harmonyPitchClasses(canonical.writerBlock);
    final actual = _selectedPitchClasses(native);
    final exactHarmony =
        canonical.writerBlock.chordRootPc == null &&
        canonical.writerBlock.chordQuality == null;
    if (expected == null ||
        actual == null ||
        (!exactHarmony && !_samePitchClassSet(actual, expected))) {
      lastHarmonyMutationError =
          'The instrument notes must match ${canonical.writerBlock.chordSymbol ?? 'the saved chord'}.';
      return null;
    }
    final writerBlock = exactHarmony
        ? WriterBlockSnapshot(
            laneKind: SongLaneKind.harmony,
            chordSymbol: canonical.writerBlock.chordSymbol,
            chordNotes: writerNativePitchClassNames(native)!,
            defaultLyrics: canonical.writerBlock.defaultLyrics,
          )
        : canonical.writerBlock;
    return HarmonyChordSnapshot(
      harmonyInstrument: canonical.harmonyInstrument,
      writerBlock: writerBlock,
      instrumentState: _withPendingChord(native, writerBlock),
    );
  }

  void _schedulePersist(SongwriterProjectSnapshot project) {
    if (_hydrating || ref.read(writerProjectWriteFenceProvider)) return;
    final id = ref.read(saveSystemProvider).selectedProjectId;
    if (id != null) {
      ref.read(songwriterSessionsProvider.notifier).put(id, project);
    }
  }

  void _set(
    SongwriterProjectSnapshot next, {
    Map<String, String> saveNames = const {},
    Map<String, SaveEntry> adoptSaves = const {},
  }) {
    _commitWriterStateInBackground(
      next,
      saveNames: saveNames,
      adoptSaves: adoptSaves,
    );
  }

  void _commitWriterStateInBackground(
    SongwriterProjectSnapshot next, {
    Map<String, String> saveNames = const {},
    Map<String, SaveEntry> adoptSaves = const {},
    String? bindSaveId,
    bool resetBinding = false,
  }) {
    if (ref.read(writerProjectWriteFenceProvider)) return;
    unawaited(
      _commitWriterState(
        next,
        saveNames: saveNames,
        adoptSaves: adoptSaves,
        bindSaveId: bindSaveId,
        resetBinding: resetBinding,
      ).catchError(_reportWriterSyncFailure),
    );
  }

  void _reportWriterSyncFailure(Object error, StackTrace stackTrace) {
    FlutterError.reportError(
      FlutterErrorDetails(
        exception: error,
        stack: stackTrace,
        library: 'songwriter store',
        context: ErrorDescription('while syncing Writer changes'),
      ),
    );
  }

  void _applyState(SongwriterProjectSnapshot next, {bool persistDraft = true}) {
    if (ref.read(writerProjectWriteFenceProvider) && !_hydrating) return;
    final previous = _trackedState;
    if (!_hydrating && !_suppressHistory && previous != null) {
      _history.recordChange(previous, next);
    }
    _trackedState = next;
    super.state = next;
    if (persistDraft) _schedulePersist(next);
  }

  Future<void> _commitWriterState(
    SongwriterProjectSnapshot edited, {
    Map<String, String> saveNames = const {},
    Map<String, SaveEntry> adoptSaves = const {},
    String? bindSaveId,
    String? rebaselineSaveId,
    bool resetBinding = false,
    bool detectReconciliationConflicts = false,
    bool clearReconciliationMarkers = false,
  }) {
    if (ref.read(writerProjectWriteFenceProvider)) return Future<void>.value();
    lastHarmonyMutationError = null;
    final next = _withTracks(edited);
    final projectId = ref.read(saveSystemProvider).selectedProjectId;
    final saveNotifier = ref.read(saveSystemProvider.notifier);
    final previous = _trackedState ?? state;
    if (projectId == null) {
      _applyState(next);
      return Future<void>.value();
    }

    final prepared = _prepareWriterStructure(
      projectId,
      previous,
      next,
      saveNames: saveNames,
      adoptSaves: adoptSaves,
      detectReconciliationConflicts: detectReconciliationConflicts,
      clearReconciliationMarkers: clearReconciliationMarkers,
    );
    if (prepared == null) {
      if (lastHarmonyMutationError != null) return Future<void>.value();
      // A missing or unselected project leaves Writer usable in memory. Once a
      // valid project is selected, the next reconciliation will create links.
      _applyState(next);
      return Future<void>.value();
    }
    final writerProject = _jsonEqual(prepared.project.toJson(), next.toJson())
        ? next
        : prepared.project;

    final sessions = ref.read(songwriterSessionsProvider.notifier);
    final bindings = ref.read(writerSaveBindingProvider.notifier);
    final nextDrafts = {...sessions.state, projectId: writerProject};
    final nextBindings = {...bindings.state};
    if (resetBinding) {
      nextBindings.remove(projectId);
      if (bindSaveId != null) {
        nextBindings[projectId] = WriterSaveBinding(
          activeSaveId: bindSaveId,
          materializedBaselineJson: jsonEncode(writerProject.toJson()),
        );
      }
    } else if (rebaselineSaveId != null) {
      final binding = nextBindings[projectId];
      if (binding != null) {
        nextBindings[projectId] = binding.copyWith(
          activeSaveId: rebaselineSaveId,
          materializedBaselineJson: jsonEncode(writerProject.toJson()),
        );
      }
    }
    final sync = ref.read(writerSaveSyncProvider.notifier);
    return sync.commitWriterTransaction(
      projectId: projectId,
      saveSystemState: prepared.saveSystem,
      writerDrafts: nextDrafts,
      writerBindings: {
        for (final entry in nextBindings.entries)
          entry.key: entry.value.toJson(),
      },
      commitMemory: () {
        saveNotifier.commitWriterStructure(
          projectId,
          prepared.saveSystem,
          restoredWriterSaveLocations: prepared.restoredWriterSaveLocations,
          persist: false,
        );
        sessions.commitState(nextDrafts);
        bindings.commitState(nextBindings);
        _applyState(writerProject, persistDraft: false);
        if (detectReconciliationConflicts && prepared.conflicts.isNotEmpty) {
          final conflictState = ref.read(writerReconciliationConflictsProvider);
          final existingConflictKeys = conflictState
              .map(_writerReconciliationConflictKey)
              .toSet();
          ref.read(writerReconciliationConflictsProvider.notifier).state = [
            ...conflictState,
            for (final conflict in prepared.conflicts)
              if (existingConflictKeys.add(
                _writerReconciliationConflictKey(conflict),
              ))
                conflict,
          ];
        }
      },
    );
  }

  ({
    SongwriterProjectSnapshot project,
    SaveSystemState saveSystem,
    List<WriterReconciliationConflict> conflicts,
    Map<String, (String, int)> restoredWriterSaveLocations,
  })?
  _prepareWriterStructure(
    String projectId,
    SongwriterProjectSnapshot previous,
    SongwriterProjectSnapshot proposed, {
    Map<String, String> saveNames = const {},
    Map<String, SaveEntry> adoptSaves = const {},
    bool detectReconciliationConflicts = false,
    bool clearReconciliationMarkers = false,
  }) {
    final saveState = ref.read(saveSystemProvider);
    final projectFolder = saveState.folders
        .where((folder) => folder.id == projectId)
        .firstOrNull;
    if (projectFolder == null ||
        projectFolder.kind != SaveFolderKind.project ||
        saveState.selectedProjectId != projectId) {
      return null;
    }

    final sectionIds = proposed.sections.map((section) => section.id).toSet();
    final removedFolderIds = <String>{};
    for (final removed in previous.sections.where(
      (section) => !sectionIds.contains(section.id),
    )) {
      final folder = getWriterSectionFolder(saveState, projectId, removed.id);
      if (folder != null) {
        final subtreeIds = getSubtreeFolderIds(saveState.folders, folder.id);
        removedFolderIds.addAll(subtreeIds);
        _removedWriterFolderSubtrees['$projectId/${removed.id}'] =
            _RemovedWriterFolderSubtree(
              folders: saveState.folders
                  .where((candidate) => subtreeIds.contains(candidate.id))
                  .toList(),
              saveLocations: {
                for (final save in saveState.saves)
                  if (save.origin == SaveOrigin.writer &&
                      subtreeIds.contains(save.folderId))
                    save.id: (save.folderId, save.order),
              },
            );
      }
    }
    var folders = saveState.folders.where((folder) {
      if (!isFolderInProject(saveState.folders, folder.id, projectId)) {
        return true;
      }
      return !removedFolderIds.contains(folder.id) &&
          (folder.writerSectionId == null ||
              sectionIds.contains(folder.writerSectionId));
    }).toList();
    var candidate = saveState.copyWith(folders: folders);
    for (final section in proposed.sections) {
      final displayName = section.label?.trim().isNotEmpty == true
          ? section.label!.trim()
          : 'Section ${section.order + 1}';
      final existingFolder = getWriterSectionFolder(
        candidate,
        projectId,
        section.id,
      );
      final removedStructure =
          _removedWriterFolderSubtrees['$projectId/${section.id}'];
      final cachedRoot = removedStructure?.folders
          .where(
            (folder) =>
                folder.parentId == projectId &&
                folder.writerSectionId == section.id &&
                folder.writerLaneKind == null,
          )
          .firstOrNull;
      final folder =
          existingFolder?.copyWith(name: displayName, order: section.order) ??
          cachedRoot?.copyWith(name: displayName, order: section.order) ??
          createWriterSectionFolder(
            candidate,
            projectId: projectId,
            sectionId: section.id,
            name: displayName,
            order: section.order,
          );
      if (existingFolder == null &&
          removedStructure != null &&
          cachedRoot != null) {
        final removedIds = removedStructure.folders
            .map((removedFolder) => removedFolder.id)
            .toSet();
        folders = [
          ...folders.where((existing) => !removedIds.contains(existing.id)),
          for (final removedFolder in removedStructure.folders)
            if (removedFolder.id == folder.id) folder else removedFolder,
        ];
      } else {
        folders = [
          ...folders.where((existing) => existing.id != folder.id),
          folder,
        ];
      }
      candidate = candidate.copyWith(folders: folders);
    }

    // Writer links live in a stable child folder for each lane kind. Stage all
    // category folders before building links so the transaction validates the
    // complete tree and never points at a section root.
    for (final section in proposed.sections) {
      final sectionFolder = getWriterSectionFolder(
        candidate,
        projectId,
        section.id,
      );
      if (sectionFolder == null) continue;
      final laneKinds = section.lanes.map((lane) => lane.kind).toSet();
      for (final laneKind in laneKinds) {
        if (getWriterLaneCategoryFolder(
              candidate,
              projectId: projectId,
              sectionId: section.id,
              laneKind: laneKind,
            ) !=
            null) {
          continue;
        }
        final category = getOrCreateWriterLaneFolder(
          candidate,
          projectId: projectId,
          sectionId: section.id,
          laneKind: laneKind,
          sectionFolder: sectionFolder,
        );
        folders = [...candidate.folders, category];
        candidate = candidate.copyWith(folders: folders);
      }
    }

    final existingSaves = {for (final save in saveState.saves) save.id: save};
    final nextSaves = {...existingSaves, ...adoptSaves};
    if (clearReconciliationMarkers) {
      for (final save in nextSaves.values.toList()) {
        if (save.recoveredFromSaveId != null &&
            isFolderInProject(saveState.folders, save.folderId, projectId)) {
          nextSaves[save.id] = save.copyWith(clearRecoveredFromSaveId: true);
        }
      }
    }
    final links = <WriterSaveLink>[];
    final canonicalByBlockId = <String, InstrumentSnapshot>{};
    final blockSaveIds = <String, String>{};
    final localOnlyHarmonyBlockIds = <String>{};
    final conflicts = <WriterReconciliationConflict>[];
    final recoveredConflictSaves = <String, SaveEntry>{};
    final previousBlocks = _blocksById(previous);

    for (final section in proposed.sections) {
      final sectionFolder = getWriterSectionFolder(
        candidate,
        projectId,
        section.id,
      );
      if (sectionFolder == null) continue;
      for (final lane in section.lanes) {
        final categoryFolder = getWriterLaneCategoryFolder(
          candidate,
          projectId: projectId,
          sectionId: section.id,
          laneKind: lane.kind,
        );
        if (categoryFolder == null) continue;
        for (final block in lane.blocks) {
          final blockId = block.id;
          final oldLocation = previousBlocks[blockId];
          final oldBlock = oldLocation?.$3;
          final oldLane = oldLocation?.$2;
          final oldContent = oldBlock == null || oldLane == null
              ? null
              : _contentSnapshot(previous, oldLane, oldBlock);
          if (lane.kind == SongLaneKind.save) {
            final linked = block.saveId == null
                ? null
                : nextSaves[block.saveId]?.snapshot;
            final candidate = linked ?? block.embedded;
            if (candidate is FretboardSnapshot ||
                candidate is PianoSnapshot ||
                candidate is HarmonyChordSnapshot) {
              if (candidate != null &&
                  !_isWriterEligibleSaveSnapshot(candidate)) {
                lastHarmonyMutationError =
                    'This native Save is not eligible for Writer.';
                return null;
              }
            }
          }
          var liveContent = _contentSnapshot(proposed, lane, block);
          if (lane.kind == SongLaneKind.harmony &&
              liveContent is WriterBlockSnapshot &&
              !_hasChordContent(liveContent)) {
            // Empty/silent Harmony placeholders carry Writer placement and
            // lyrics only. They have no instrument-bound chord Save to link.
            localOnlyHarmonyBlockIds.add(blockId);
            continue;
          }
          if (lane.kind == SongLaneKind.harmony &&
              !block.isSilent &&
              block.chordRootPc != null &&
              block.chordQuality != null &&
              block.chordNotes.isNotEmpty &&
              liveContent is! HarmonyChordSnapshot) {
            lastHarmonyMutationError ??=
                'Could not create a playable realization for this chord.';
            return null;
          }

          final legacyDetached =
              oldBlock != null &&
              isLegacyDetachedWriterBlock(block, saveState.writerLinks) &&
              !adoptSaves.containsKey(block.saveId);
          final linkedSaveId = block.saveId;
          final originalSave = linkedSaveId == null
              ? null
              : resolveSaveInProject(saveState, projectId, linkedSaveId);
          var existing = originalSave == null
              ? adoptSaves[linkedSaveId]
              : (nextSaves[originalSave.id] ?? originalSave);
          if (lane.kind == SongLaneKind.melody &&
              existing != null &&
              !isCanonicalMelodyForBlock(existing.snapshot, block) &&
              !(block.patternId == null &&
                  oldBlock != null &&
                  oldBlock.saveId == block.saveId &&
                  isCanonicalMelodyForBlock(existing.snapshot, oldBlock))) {
            // Keep the original link and fallback intact for recovery. Never
            // replace an unrelated canonical Save with this placement's data.
            links.add(
              WriterSaveLink(
                blockId: blockId,
                sectionId: section.id,
                folderId: categoryFolder.id,
                saveId: existing.id,
                laneKind: lane.kind,
              ),
            );
            continue;
          }
          final isSaveRebind =
              oldBlock != null && oldBlock.saveId != block.saveId;
          if (lane.kind == SongLaneKind.harmony &&
              (existing?.snapshot is! HarmonyChordSnapshot ||
                  (existing!.snapshot as HarmonyChordSnapshot)
                          .harmonyInstrument !=
                      (lane.harmonyInstrument ??
                          projectDefaultHarmonyInstrumentForSelectedProject))) {
            // A symbolic legacy save has no instrument identity. Never mutate
            // or silently reuse it as an instrument-bound Harmony save.
            existing = null;
          }
          final reconciliationFallback = detectReconciliationConflicts
              ? _normalizeReconciliationFallback(
                  lane,
                  block,
                  liveContent,
                  existing?.snapshot,
                )
              : null;
          final hasReconciliationConflict =
              detectReconciliationConflicts &&
              oldBlock != null &&
              existing != null &&
              reconciliationFallback != null &&
              !isSaveRebind &&
              !legacyDetached &&
              !_jsonEqual(
                existing.snapshot.toJson(),
                reconciliationFallback.toJson(),
              );
          final liveWriterBlock = _writerBlockOf(liveContent);
          final existingWriterBlock = _writerBlockOf(existing?.snapshot);
          if (liveWriterBlock != null && existingWriterBlock != null) {
            liveContent = _replaceWriterBlock(
              liveContent!,
              _copyWriterBlockSnapshot(
                liveWriterBlock,
                defaultLyrics: existingWriterBlock.defaultLyrics,
              ),
            );
          }
          final contentUnchanged =
              oldBlock != null &&
              _jsonEqual(oldContent?.toJson(), liveContent?.toJson());
          final isContentChanged = oldBlock != null && !contentUnchanged;
          InstrumentSnapshot? snapshot;
          SaveEntry? save = existing;
          final conflictKey = hasReconciliationConflict
              ? '$linkedSaveId/${jsonEncode(reconciliationFallback.toJson())}'
              : null;

          if (legacyDetached) {
            save = null;
            snapshot = block.embedded;
          } else if (hasReconciliationConflict) {
            final recovered = conflictKey == null
                ? null
                : recoveredConflictSaves[conflictKey];
            save = recovered;
            snapshot = recovered?.snapshot ?? reconciliationFallback;
          } else if (existing != null) {
            if (isContentChanged && !isSaveRebind) {
              snapshot = liveContent ?? block.embedded;
              if (snapshot != null) {
                save = existing.copyWith(
                  snapshot: snapshot,
                  updatedAt: DateTime.now().millisecondsSinceEpoch,
                );
              } else {
                snapshot = existing.snapshot;
              }
            } else {
              snapshot = existing.snapshot;
            }
          } else {
            // A legacy or cross-project reference is never adopted. Recover it
            // as a new Writer save only when its retained fallback is usable.
            snapshot = liveContent ?? block.embedded;
            if (block.saveId != null && snapshot == null) continue;
          }

          if (save == null && snapshot == null) continue;
          if (save == null) {
            snapshot ??= liveContent ?? block.embedded;
            if (snapshot == null) continue;
            final name =
                saveNames[blockId] ??
                (hasReconciliationConflict ? existing.name : null) ??
                _defaultWriterSaveName(lane, block, snapshot);
            final siblings = getSavesInFolder(
              nextSaves.values.toList(),
              categoryFolder.id,
            );
            save = createWriterSaveEntry(
              name,
              categoryFolder.id,
              snapshot,
              siblings.length,
            );
            if (hasReconciliationConflict) {
              save = save.copyWith(recoveredFromSaveId: existing.id);
            }
            if (conflictKey != null) {
              recoveredConflictSaves[conflictKey] = save;
            }
          } else {
            final explicitName = saveNames[blockId]?.trim();
            if (explicitName != null &&
                explicitName.isNotEmpty &&
                isValidSaveName(explicitName)) {
              save = save.copyWith(
                name: explicitName,
                updatedAt: DateTime.now().millisecondsSinceEpoch,
              );
            }
          }
          nextSaves[save.id] = save;
          blockSaveIds[blockId] = save.id;
          canonicalByBlockId[blockId] = save.snapshot;
          final preservedSaveId = hasReconciliationConflict
              ? existing.id
              : existing?.recoveredFromSaveId;
          if (preservedSaveId != null) {
            conflicts.add(
              WriterReconciliationConflict(
                projectId: projectId,
                blockId: blockId,
                canonicalSaveId: preservedSaveId,
                recoveredSaveId: save.id,
              ),
            );
          }
          links.add(
            WriterSaveLink(
              blockId: blockId,
              sectionId: section.id,
              folderId: categoryFolder.id,
              saveId: save.id,
              laneKind: lane.kind,
            ),
          );
        }
      }
    }

    final reportedRecoverySaveIds = conflicts
        .map((conflict) => conflict.recoveredSaveId)
        .toSet();
    for (final save in nextSaves.values) {
      final originalSaveId = save.recoveredFromSaveId;
      if (originalSaveId == null ||
          reportedRecoverySaveIds.contains(save.id) ||
          !isFolderInProject(candidate.folders, save.folderId, projectId)) {
        continue;
      }
      conflicts.add(
        WriterReconciliationConflict(
          projectId: projectId,
          blockId: save.id,
          canonicalSaveId: originalSaveId,
          recoveredSaveId: save.id,
        ),
      );
    }

    // Multiple placements can intentionally share one canonical save. Resolve
    // every fallback after all placements have had a chance to update that
    // save, so an earlier unchanged placement cannot retain stale content.
    for (final entry in blockSaveIds.entries) {
      final finalSave = nextSaves[entry.value];
      if (finalSave != null) canonicalByBlockId[entry.key] = finalSave.snapshot;
    }

    // Undoing a section removal restores its category tree and the previous
    // physical folder for linked saves. Keep the live Save content and name;
    // only restore its folder ownership and order.
    final linkedSaveIds = links.map((link) => link.saveId).toSet();
    final restoredWriterSaveLocations = <String, (String, int)>{};
    for (final section in proposed.sections) {
      final removedStructure =
          _removedWriterFolderSubtrees['$projectId/${section.id}'];
      if (removedStructure == null) continue;
      for (final entry in removedStructure.saveLocations.entries) {
        final save = nextSaves[entry.key];
        final (folderId, order) = entry.value;
        if (save == null ||
            save.origin != SaveOrigin.writer ||
            !linkedSaveIds.contains(save.id) ||
            !candidate.folders.any((folder) => folder.id == folderId)) {
          continue;
        }
        restoredWriterSaveLocations[save.id] = (folderId, order);
      }
    }

    final reconciledInput = localOnlyHarmonyBlockIds.isEmpty
        ? proposed
        : proposed.copyWith(
            sections: [
              for (final section in proposed.sections)
                section.copyWith(
                  lanes: [
                    for (final lane in section.lanes)
                      lane.copyWith(
                        blocks: [
                          for (final block in lane.blocks)
                            if (localOnlyHarmonyBlockIds.contains(block.id))
                              block.copyWith(
                                clearSaveId: true,
                                clearEmbedded: true,
                              )
                            else
                              block,
                        ],
                      ),
                  ],
                ),
            ],
          );
    final reconciled = _applyCanonicalSnapshots(
      reconciledInput,
      blockSaveIds,
      canonicalByBlockId,
    );
    candidate = candidate.copyWith(
      saves: nextSaves.values.toList(),
      writerLinks: [
        ...saveState.writerLinks.where(
          (link) =>
              !isFolderInProject(saveState.folders, link.folderId, projectId),
        ),
        ...links,
      ],
    );
    final preparedSaveState = ref
        .read(saveSystemProvider.notifier)
        .buildWriterStructure(
          projectId,
          candidate,
          restoredWriterSaveLocations: restoredWriterSaveLocations,
        );
    if (preparedSaveState == null) return null;
    return (
      project: reconciled,
      saveSystem: preparedSaveState,
      conflicts: conflicts,
      restoredWriterSaveLocations: restoredWriterSaveLocations,
    );
  }

  InstrumentSnapshot? _normalizeReconciliationFallback(
    SongLane lane,
    SongBlock block,
    InstrumentSnapshot? fallback,
    InstrumentSnapshot? canonical,
  ) {
    final fallbackWriter = _writerBlockOf(fallback);
    final canonicalWriter = _writerBlockOf(canonical);
    if (fallbackWriter == null ||
        canonicalWriter == null ||
        (_writerBlockOf(block.embedded)?.laneKind == lane.kind)) {
      return fallback;
    }

    // Without an embedded cache, block.lyrics are placement-local. Preserve
    // the canonical default seed in the comparison while comparing all
    // musical content retained by the Writer fields and pattern references.
    return _replaceWriterBlock(
      fallback!,
      _copyWriterBlockSnapshot(
        fallbackWriter,
        defaultLyrics: canonicalWriter.defaultLyrics,
      ),
    );
  }

  Map<String, (SongSection, SongLane, SongBlock)> _blocksById(
    SongwriterProjectSnapshot project,
  ) => {
    for (final section in project.sections)
      for (final lane in section.lanes)
        for (final block in lane.blocks) block.id: (section, lane, block),
  };

  InstrumentSnapshot? _contentSnapshot(
    SongwriterProjectSnapshot project,
    SongLane lane,
    SongBlock block,
  ) {
    if (lane.kind == SongLaneKind.save) return block.embedded;
    if (lane.kind != SongLaneKind.harmony) {
      return writerBlockSnapshotFor(project, lane, block);
    }
    final writerBlock = _writerSnapshotFromBlock(project, lane, block);
    if (writerBlock == null || !_hasChordContent(writerBlock)) {
      return writerBlock;
    }
    final instrument =
        lane.harmonyInstrument ??
        projectDefaultHarmonyInstrumentForSelectedProject;
    InstrumentSnapshot? saved = block.embedded;
    if (saved is! HarmonyChordSnapshot && block.saveId != null) {
      final projectId = ref.read(saveSystemProvider).selectedProjectId;
      if (projectId != null) {
        saved = resolveSaveInProject(
          ref.read(saveSystemProvider),
          projectId,
          block.saveId!,
        )?.snapshot;
      }
    }
    return _buildHarmonyChordSnapshot(
      writerBlock,
      existing: saved,
      instrument: instrument,
    );
  }

  WriterBlockSnapshot? _writerSnapshotFromBlock(
    SongwriterProjectSnapshot project,
    SongLane lane,
    SongBlock block,
  ) {
    final fallback = _writerBlockOf(block.embedded);
    if (lane.kind != SongLaneKind.harmony) {
      return writerBlockSnapshotFor(project, lane, block);
    }
    if (fallback != null &&
        fallback.laneKind == SongLaneKind.harmony &&
        block.chordSymbol == null &&
        block.chordQuality == null &&
        block.chordRootPc == null &&
        block.chordNotes.isEmpty &&
        !block.isSilent &&
        (fallback.isSilent || fallback.chordSymbol != null)) {
      return fallback;
    }
    return WriterBlockSnapshot(
      laneKind: SongLaneKind.harmony,
      isSilent: block.isSilent,
      chordSymbol: block.chordSymbol,
      chordQuality: block.chordQuality,
      chordRootPc: block.chordRootPc,
      chordNotes: block.chordNotes,
      romanNumeral: block.romanNumeral,
      defaultLyrics: fallback?.laneKind == SongLaneKind.harmony
          ? fallback!.defaultLyrics
          : block.lyrics,
    );
  }

  WriterBlockSnapshot? _writerBlockOf(InstrumentSnapshot? snapshot) =>
      switch (snapshot) {
        HarmonyChordSnapshot(:final writerBlock) => writerBlock,
        final WriterBlockSnapshot writerBlock => writerBlock,
        _ => null,
      };

  InstrumentSnapshot _replaceWriterBlock(
    InstrumentSnapshot snapshot,
    WriterBlockSnapshot writerBlock,
  ) => switch (snapshot) {
    HarmonyChordSnapshot(:final harmonyInstrument, :final instrumentState) =>
      HarmonyChordSnapshot(
        harmonyInstrument: harmonyInstrument,
        writerBlock: writerBlock,
        instrumentState: instrumentState,
      ),
    _ => writerBlock,
  };

  bool _hasChordContent(WriterBlockSnapshot snapshot) =>
      hasHarmonyContent(snapshot);

  Set<int>? _harmonyPitchClasses(WriterBlockSnapshot writerBlock) {
    if (!hasHarmonyContent(writerBlock)) return null;
    final pitchClasses = <int>{};
    for (final note in writerBlock.chordNotes) {
      final pitchClass = noteToPC[toSharp(note)];
      if (pitchClass == null) return null;
      pitchClasses.add(pitchClass);
    }
    final rootPc = writerBlock.chordRootPc;
    final quality = writerBlock.chordQuality;
    if (pitchClasses.isEmpty) return null;
    if (rootPc == null && quality == null) return pitchClasses;
    if (rootPc == null || quality == null) return null;
    final intervals = chordIntervals[quality];
    if (intervals == null) return null;
    final expected = {
      for (final interval in intervals) (rootPc + interval) % 12,
    };
    return _samePitchClassSet(pitchClasses, expected) ? pitchClasses : null;
  }

  bool _samePitchClassSet(Set<int> left, Set<int> right) =>
      left.length == right.length && left.containsAll(right);

  Set<int>? _selectedPitchClasses(InstrumentSnapshot snapshot) {
    final notes = writerNativePitchClassNames(snapshot);
    if (notes == null || notes.isEmpty) return null;
    return {for (final note in notes) noteToPC[note]!};
  }

  PendingChord? _pendingChordFor(WriterBlockSnapshot writerBlock) {
    final rootPc = writerBlock.chordRootPc;
    final quality = writerBlock.chordQuality;
    if (rootPc == null || quality == null) return null;
    final root = chromaticNotes[((rootPc % 12) + 12) % 12];
    return PendingChord(
      root: root,
      quality: quality,
      symbol: writerBlock.chordSymbol ?? '$root$quality',
    );
  }

  HarmonyChordSnapshot? _buildHarmonyChordSnapshot(
    WriterBlockSnapshot writerBlock, {
    required HarmonyLaneInstrument instrument,
    InstrumentSnapshot? existing,
  }) {
    final chordPcs = _harmonyPitchClasses(writerBlock);
    if (chordPcs == null) {
      lastHarmonyMutationError =
          'This chord has incomplete or unsupported pitch data.';
      return null;
    }
    final composite =
        existing is HarmonyChordSnapshot &&
            existing.harmonyInstrument == instrument
        ? existing
        : null;
    if (composite != null && !_isPlayableHarmonyComposite(composite)) {
      lastHarmonyMutationError =
          'The notes in this save do not fit its instrument.';
      return null;
    }
    final oldNative = composite?.instrumentState;
    if (oldNative != null) {
      final oldPcs = _selectedPitchClasses(oldNative);
      if (oldPcs != null && _samePitchClassSet(oldPcs, chordPcs)) {
        return HarmonyChordSnapshot(
          harmonyInstrument: instrument,
          writerBlock: writerBlock,
          instrumentState: _withPendingChord(oldNative, writerBlock),
        );
      }
    }

    if (writerBlock.chordRootPc == null && writerBlock.chordQuality == null) {
      lastHarmonyMutationError =
          'Exact notes need a valid selection with the same notes.';
      return null;
    }

    final native = _realizeHarmonyChord(
      writerBlock,
      instrument: instrument,
      existing: oldNative,
    );
    if (native == null) return null;
    return HarmonyChordSnapshot(
      harmonyInstrument: instrument,
      writerBlock: writerBlock,
      instrumentState: _withPendingChord(native, writerBlock),
    );
  }

  InstrumentSnapshot? _realizeHarmonyChord(
    WriterBlockSnapshot writerBlock, {
    required HarmonyLaneInstrument instrument,
    InstrumentSnapshot? existing,
  }) {
    final rootPc = writerBlock.chordRootPc!;
    final quality = writerBlock.chordQuality!;
    final pendingChord = _pendingChordFor(writerBlock);
    switch (instrument) {
      case HarmonyLaneInstrument.piano:
        final current = ref.read(pianoProvider);
        final rangeName = existing is PianoSnapshot
            ? existing.currentRange
            : current.currentRange;
        final range = piano_rules.pianoRanges[rangeName]!;
        final keys = piano_rules.getKeysForRange(rangeName);
        final keyByMidi = {for (final key in keys) key.midiNote: key};
        final intervals = chordIntervals[quality];
        if (intervals == null) {
          lastHarmonyMutationError =
              'This chord quality cannot be realized on Piano.';
          return null;
        }
        final uniqueIntervals = <int>[];
        final seenPcs = <int>{};
        for (final interval in intervals) {
          if (seenPcs.add((rootPc + interval) % 12)) {
            uniqueIntervals.add(interval);
          }
        }
        final rootCandidates =
            [
              for (var midi = range.startMidi; midi <= range.endMidi; midi++)
                if (midi % 12 == rootPc) midi,
            ]..sort((left, right) {
              final leftPreferred = left >= 60 ? 0 : 1;
              final rightPreferred = right >= 60 ? 0 : 1;
              final preference = leftPreferred.compareTo(rightPreferred);
              if (preference != 0) return preference;
              return (left - 60).abs().compareTo((right - 60).abs());
            });
        final rootMidi = rootCandidates.firstWhere(
          (candidate) => uniqueIntervals.every(
            (interval) => keyByMidi.containsKey(candidate + interval),
          ),
          orElse: () => -1,
        );
        if (rootMidi < 0) {
          lastHarmonyMutationError =
              'The selected Piano range does not contain this chord.';
          return null;
        }
        final selected = <PianoCoordinate>[];
        for (final interval in uniqueIntervals) {
          final midi = (rootMidi + interval);
          final key = keyByMidi[midi];
          if (key == null) {
            lastHarmonyMutationError =
                'The selected Piano range does not contain this chord.';
            return null;
          }
          selected.add(
            PianoCoordinate(
              keyIndex: key.keyIndex,
              midiNote: key.midiNote,
              noteName: key.noteName,
            ),
          );
        }
        return PianoSnapshot(
          currentRange: rangeName,
          selectedKeys: selected,
          selectedNotes: [for (final pc in seenPcs) chromaticNotes[pc]],
          viewMode: existing is PianoSnapshot
              ? existing.viewMode
              : current.viewMode,
          pendingChord: pendingChord,
        );
      case HarmonyLaneInstrument.fretboard:
        final current = ref.read(fretboardProvider);
        final tuning = existing is FretboardSnapshot
            ? existing.tuning
            : current.currentTuning;
        final capo = existing is FretboardSnapshot
            ? existing.capo
            : current.capo;
        final numFrets = existing is FretboardSnapshot
            ? existing.numFrets
            : current.numFrets;
        final suggestions = suggestPlayableVoicings(
          chordRootPc: rootPc,
          quality: quality,
          tuning: tuning,
          capo: capo,
          numFrets: numFrets,
          maxResults: 1,
        );
        if (suggestions.isEmpty) {
          final tuningName = tunings[tuning]?.displayName ?? tuning.name;
          lastHarmonyMutationError =
              'No playable $tuningName Fretboard shape fits '
              '${writerBlock.chordSymbol ?? 'this chord'} with capo $capo '
              'and frets $capo–$numFrets. Adjust the tuning, capo, or fret range.';
          return null;
        }
        return voicingToSnapshot(suggestions.first);
    }
  }

  InstrumentSnapshot _withPendingChord(
    InstrumentSnapshot snapshot,
    WriterBlockSnapshot writerBlock,
  ) {
    final pending = _pendingChordFor(writerBlock);
    return switch (snapshot) {
      FretboardSnapshot() => FretboardSnapshot(
        tuning: snapshot.tuning,
        numFrets: snapshot.numFrets,
        capo: snapshot.capo,
        selectedCells: snapshot.selectedCells,
        selectedNotes: snapshot.selectedNotes,
        viewMode: snapshot.viewMode,
        inputMode: snapshot.inputMode,
        pendingChord: pending,
        pendingScale: snapshot.pendingScale,
      ),
      PianoSnapshot() => PianoSnapshot(
        currentRange: snapshot.currentRange,
        selectedKeys: snapshot.selectedKeys,
        selectedNotes: snapshot.selectedNotes,
        viewMode: snapshot.viewMode,
        pendingChord: pending,
        pendingScale: snapshot.pendingScale,
      ),
      _ => snapshot,
    };
  }

  HarmonyChordSnapshot? _exactHarmonyFromNative(
    InstrumentSnapshot? snapshot,
    String name,
  ) {
    final label = name.trim();
    if (snapshot == null || !isValidSaveName(label)) {
      lastHarmonyMutationError = 'Enter a name for these notes.';
      return null;
    }
    if (!isWriterEligibleNativeSelection(snapshot)) {
      lastHarmonyMutationError =
          snapshot is FretboardSnapshot &&
              snapshot.inputMode != FretboardInputMode.chord
          ? 'Switch the Fretboard to Chord mode and select at most one note per string.'
          : 'Choose a valid, non-empty Piano or Fretboard selection.';
      return null;
    }
    final instrument = _harmonyInstrumentForNativeSnapshot(snapshot);
    final notes = writerNativePitchClassNames(snapshot);
    if (instrument == null || notes == null || notes.isEmpty) {
      lastHarmonyMutationError =
          'Choose a valid, non-empty Piano or Fretboard selection.';
      return null;
    }
    final writerBlock = WriterBlockSnapshot(
      laneKind: SongLaneKind.harmony,
      chordSymbol: label,
      chordNotes: notes,
    );
    return HarmonyChordSnapshot(
      harmonyInstrument: instrument,
      writerBlock: writerBlock,
      instrumentState: _withPendingChord(snapshot, writerBlock),
    );
  }

  bool _jsonEqual(Object? left, Object? right) =>
      jsonEncode(left) == jsonEncode(right);

  String _defaultWriterSaveName(
    SongLane lane,
    SongBlock block,
    InstrumentSnapshot snapshot,
  ) {
    final writerBlock = _writerBlockOf(snapshot);
    if (writerBlock != null) {
      if (writerBlock.chordSymbol?.trim().isNotEmpty == true) {
        return writerBlock.chordSymbol!.trim();
      }
      final patternName =
          writerBlock.drumPattern?.name ??
          writerBlock.melodyPattern?.name ??
          writerBlock.guitarStrumPattern?.name;
      if (patternName != null && patternName.trim().isNotEmpty) {
        return patternName.trim();
      }
      final sourceLabel = writerBlock.audioAsset?.sourceLabel;
      if (sourceLabel != null && sourceLabel.trim().isNotEmpty) {
        return sourceLabel.trim();
      }
      if (writerBlock.isSilent) return 'Lyrics';
      return laneKindFallbackLabel(lane.kind);
    }
    return block.chordSymbol?.trim().isNotEmpty == true
        ? block.chordSymbol!.trim()
        : 'Voicing';
  }

  SongwriterProjectSnapshot _applyCanonicalSnapshots(
    SongwriterProjectSnapshot project,
    Map<String, String> saveIds,
    Map<String, InstrumentSnapshot> snapshots,
  ) {
    var drumPatterns = [...project.drumPatterns];
    var melodyPatterns = [...project.melodyPatterns];
    var melodyPerformances = {...project.melodyPerformancesByPatternId};
    var guitarPatterns = [...project.guitarStrumPatterns];
    var audioClips = [...project.audioClips];
    var audioAssets = [...project.audioAssets];

    void upsert<T>(
      List<T> values,
      String id,
      T value,
      String Function(T) idOf,
    ) {
      final index = values.indexWhere((item) => idOf(item) == id);
      if (index < 0) {
        values.add(value);
      } else {
        values[index] = value;
      }
    }

    SongBlock apply(SongLane lane, SongBlock block) {
      final saveId = saveIds[block.id];
      final snapshot = snapshots[block.id];
      if (snapshot == null) return block;
      var updated = block.copyWith(
        saveId: saveId,
        embedded: snapshot,
        clearSaveId: saveId == null,
      );
      final writerBlock = _writerBlockOf(snapshot);
      if (writerBlock == null) return updated;
      if (writerBlock.laneKind == SongLaneKind.harmony) {
        final hasChord =
            writerBlock.chordSymbol != null ||
            writerBlock.chordQuality != null ||
            writerBlock.chordRootPc != null ||
            writerBlock.chordNotes.isNotEmpty;
        updated = hasChord
            ? updated.copyWith(
                chordSymbol: writerBlock.chordSymbol,
                chordQuality: writerBlock.chordQuality,
                chordRootPc: writerBlock.chordRootPc,
                chordNotes: writerBlock.chordNotes,
                romanNumeral: writerBlock.romanNumeral,
                clearChordIdentity:
                    writerBlock.chordRootPc == null &&
                    writerBlock.chordQuality == null,
                clearRomanNumeral: writerBlock.romanNumeral == null,
                isSilent: writerBlock.isSilent,
              )
            : updated.copyWith(
                clearChordData: true,
                isSilent: writerBlock.isSilent,
              );
      } else if (writerBlock.drumPattern case final pattern?) {
        upsert(drumPatterns, pattern.id, pattern, (item) => item.id);
        updated = updated.copyWith(
          patternId: pattern.id,
          clearAudioClipId: true,
        );
      } else if (writerBlock.melodyPattern case final pattern?) {
        upsert(melodyPatterns, pattern.id, pattern, (item) => item.id);
        if (writerBlock.melodyPerformance case final performance?) {
          melodyPerformances[pattern.id] = performance;
        } else {
          melodyPerformances.remove(pattern.id);
        }
        updated = updated.copyWith(
          patternId: pattern.id,
          clearAudioClipId: true,
        );
      } else if (writerBlock.guitarStrumPattern case final pattern?) {
        upsert(guitarPatterns, pattern.id, pattern, (item) => item.id);
        updated = updated.copyWith(
          patternId: pattern.id,
          clearAudioClipId: true,
        );
      } else if (writerBlock.audioClip case final clip?) {
        upsert(audioClips, clip.id, clip, (item) => item.id);
        if (writerBlock.audioAsset case final asset?) {
          upsert(audioAssets, asset.id, asset, (item) => item.id);
        }
        if (writerBlock.stretchedAudioAsset case final asset?) {
          upsert(audioAssets, asset.id, asset, (item) => item.id);
        }
        updated = updated.copyWith(audioClipId: clip.id, clearPatternId: true);
      }
      return updated;
    }

    return project.copyWith(
      sections: [
        for (final section in project.sections)
          section.copyWith(
            lanes: [
              for (final lane in section.lanes)
                lane.copyWith(
                  blocks: [for (final block in lane.blocks) apply(lane, block)],
                ),
            ],
          ),
      ],
      drumPatterns: drumPatterns,
      melodyPatterns: melodyPatterns,
      melodyPerformancesByPatternId: melodyPerformances,
      guitarStrumPatterns: guitarPatterns,
      audioClips: audioClips,
      audioAssets: audioAssets,
    );
  }

  /// Groups several project mutations into one undo step. Pair this with
  /// [endHistoryGroup] at the end of a drag, slider gesture, or compound edit.
  void beginHistoryGroup() => _history.beginGroup();

  void endHistoryGroup() => _history.endGroup(state);

  T runHistoryGroup<T>(T Function() edit) {
    beginHistoryGroup();
    try {
      return edit();
    } finally {
      endHistoryGroup();
    }
  }

  bool undo({int? ifRevision}) {
    if (ifRevision != null && !_history.isCurrentRevision(ifRevision)) {
      return false;
    }
    final previous = _history.takeUndo(state);
    if (previous == null) return false;
    _restoreFromHistory(previous);
    return true;
  }

  bool redo() {
    final next = _history.takeRedo(state);
    if (next == null) return false;
    _restoreFromHistory(next);
    return true;
  }

  /// Brings back the content of [snapshot] under the current project name,
  /// key, tempo and meter, which are not part of the history. Every retained
  /// snapshot has the current meter, since changing it clears the history.
  void _restoreFromHistory(SongwriterProjectSnapshot snapshot) {
    final current = state;
    final sameKey =
        snapshot.config.keyRoot == current.config.keyRoot &&
        snapshot.config.keyScaleName == current.config.keyScaleName;
    final retimed = snapshot.config.tempo != current.config.tempo;
    final restored = snapshot.copyWith(
      name: current.name,
      config: current.config,
    );
    _history.restore(
      () => _commitWriterStateInBackground(
        sameKey ? restored : _recomputeNumerals(restored, current.config),
      ),
    );
    if (retimed) {
      ref.read(songwriterStretchRetimeProvider.notifier).state++;
    }
  }

  Future<void> newProject() async {
    _history.clear();
    final id = ref.read(saveSystemProvider).selectedProjectId;
    await _commitWriterStateWithoutHistory(
      _emptyProject(),
      resetBinding: id != null,
    );
    if (id != null) {
      ref.read(songwriterSessionsProvider.notifier).remove(id);
    }
  }

  /// Creates and opens an independent Save System project as one staged
  /// Writer transaction. The prompt itself belongs to the UI; [disposition]
  /// captures the user's Keep / Discard / Cancel choice. Keep is also the
  /// default behavior when the current session is clean.
  ///
  /// [projectConfig] replaces the default tempo / metre / key of the new
  /// project folder, [initialSession] replaces its empty Writer session, and
  /// [initialLibrary] files saves in a new folder of the project — together
  /// they let an imported project open with its own content.
  ///
  /// New project starts from a selected project; with
  /// [requireSelectedProject] false (an import), the project is also created
  /// when none is selected or the Dump is, keeping the outgoing session.
  Future<WriterProjectCreationResult> createSaveProject({
    required String name,
    required HarmonyLaneInstrument defaultHarmonyInstrument,
    WriterProjectCreationDisposition? disposition,
    ProjectConfig? projectConfig,
    SongwriterProjectSnapshot? initialSession,
    WriterProjectLibrarySeed? initialLibrary,
    bool requireSelectedProject = true,
  }) async {
    WriterProjectCreationResult finish(WriterProjectCreationResult result) {
      lastProjectCreationResult = result;
      return result;
    }

    if (disposition == WriterProjectCreationDisposition.cancel) {
      return finish(
        const WriterProjectCreationResult(
          status: WriterProjectCreationStatus.cancelled,
        ),
      );
    }
    if (!isValidFolderName(name)) {
      return finish(
        const WriterProjectCreationResult(
          status: WriterProjectCreationStatus.invalidName,
        ),
      );
    }

    final fence = ref.read(writerProjectWriteFenceProvider.notifier);
    final sync = ref.read(writerSaveSyncProvider.notifier);
    if (fence.state) {
      return finish(
        WriterProjectCreationResult(
          status: sync.state
              ? WriterProjectCreationStatus.recoveryRequired
              : WriterProjectCreationStatus.busy,
        ),
      );
    }
    final initialSaveState = ref.read(saveSystemProvider);
    final oldProjectId = initialSaveState.selectedProjectId;
    final outgoingProject = oldProjectId == null
        ? null
        : initialSaveState.folders
              .where((folder) => folder.id == oldProjectId)
              .firstOrNull;
    final outgoingProjectId = outgoingProject?.kind == SaveFolderKind.project
        ? oldProjectId
        : null;
    if (outgoingProjectId == null && requireSelectedProject) {
      return finish(
        const WriterProjectCreationResult(
          status: WriterProjectCreationStatus.noSelectedProject,
        ),
      );
    }

    // Without an outgoing project (none, or the Dump) there is no named
    // Writer Save to restore, so the outgoing session is simply kept.
    final effectiveDisposition = outgoingProjectId == null
        ? WriterProjectCreationDisposition.keep
        : disposition ??
              (isProjectDirty(outgoingProjectId)
                  ? null
                  : WriterProjectCreationDisposition.keep);
    if (effectiveDisposition == null) {
      return finish(
        const WriterProjectCreationResult(
          status: WriterProjectCreationStatus.dispositionRequired,
        ),
      );
    }

    final sessions = ref.read(songwriterSessionsProvider.notifier);
    final bindings = ref.read(writerSaveBindingProvider.notifier);
    final saveNotifier = ref.read(saveSystemProvider.notifier);
    fence.state = true;
    sessions.pauseProjectWrites();
    bindings.pauseProjectWrites();
    var published = false;
    try {
      if (sync.state) {
        // An earlier accepted journal still owns recovery. Keep the project
        // lock until startup recovery or an explicit replay has reconciled it.
        return finish(
          const WriterProjectCreationResult(
            status: WriterProjectCreationStatus.recoveryRequired,
          ),
        );
      }
      await sync.drain();

      final saveState = ref.read(saveSystemProvider);
      if (saveState.selectedProjectId != oldProjectId) {
        throw StateError('The selected project changed before preparation.');
      }
      final rootCount = saveState.folders
          .where((folder) => folder.parentId == null)
          .length;
      final folder = createProjectFolder(
        name,
        projectConfig ??
            ProjectConfig(defaultHarmonyInstrument: defaultHarmonyInstrument),
        rootCount,
      );
      var nextSaveState = saveState.copyWith(
        folders: [...saveState.folders, folder],
        selectedProjectId: () => folder.id,
      );
      final nextDrafts = {...sessions.state};
      final nextBindings = {...bindings.state};

      if (effectiveDisposition == WriterProjectCreationDisposition.keep) {
        if (oldProjectId != null) nextDrafts[oldProjectId] = state;
      } else {
        final oldProjectId = outgoingProjectId!;
        final binding = nextBindings[oldProjectId];
        final boundSaveId = binding?.activeSaveId;
        final boundEntry = boundSaveId == null
            ? null
            : resolveSaveInProject(saveState, oldProjectId, boundSaveId);
        if (boundEntry?.snapshot case final SongwriterProjectSnapshot named?) {
          final loadable = named.copyWith(
            name: outgoingProject!.name,
            config: state.config,
          );
          final forked = _forkChangedNamedVersion(oldProjectId, loadable);
          final prepared = _prepareWriterStructure(
            oldProjectId,
            state,
            _withTracks(forked.project),
            adoptSaves: forked.saves,
          );
          if (prepared == null) {
            throw StateError(
              lastHarmonyMutationError ??
                  'Could not prepare the bound Writer Save for restore.',
            );
          }
          final restored = prepared.project;
          nextSaveState = prepared.saveSystem.copyWith(
            folders: [...prepared.saveSystem.folders, folder],
            selectedProjectId: () => folder.id,
          );
          nextDrafts[oldProjectId] = restored;
          nextBindings[oldProjectId] = WriterSaveBinding(
            activeSaveId: boundSaveId,
            materializedBaselineJson: jsonEncode(restored.toJson()),
          );
        } else {
          nextDrafts.remove(oldProjectId);
          nextBindings.remove(oldProjectId);
        }
      }

      final folderConfig = folder.projectConfig!;
      final newProject =
          initialSession ??
          SongwriterProjectSnapshot(
            name: folder.name,
            config: SongwriterConfig(
              tempo: folderConfig.tempo,
              beatsPerBar: folderConfig.beatsPerBar,
              beatUnit: folderConfig.beatUnit,
              keyRoot: folderConfig.keyRootPc,
              keyScaleName: folderConfig.keyScaleName,
            ),
          );
      nextDrafts[folder.id] = newProject.copyWith(name: folder.name);
      nextBindings.remove(folder.id);

      if (initialLibrary != null && initialLibrary.saves.isNotEmpty) {
        final libraryFolder = createFolder(
          initialLibrary.folderName,
          folder.id,
          0,
        );
        final now = DateTime.now().millisecondsSinceEpoch;
        nextSaveState = nextSaveState.copyWith(
          folders: [...nextSaveState.folders, libraryFolder],
          saves: [
            ...nextSaveState.saves,
            for (var i = 0; i < initialLibrary.saves.length; i++)
              SaveEntry(
                id: initialLibrary.saves[i].id,
                name: initialLibrary.saves[i].name,
                folderId: libraryFolder.id,
                snapshot: initialLibrary.saves[i].snapshot,
                createdAt: now,
                updatedAt: now,
                order: i,
              ),
          ],
        );
      }

      await sync.commitWriterTransactionAfterPersist(
        projectId: folder.id,
        saveSystemState: nextSaveState,
        writerDrafts: nextDrafts,
        writerBindings: {
          for (final entry in nextBindings.entries)
            entry.key: entry.value.toJson(),
        },
        commitMemory: () {
          sessions.commitState(nextDrafts);
          bindings.commitState(nextBindings);
          _suppressNextProjectSelectionSideEffects = true;
          _history.clear();
          saveNotifier.publishPreparedWriterProjectSwitch(nextSaveState);
          published = true;
        },
      );
      fence.state = false;
      sessions.resumeProjectWrites(persistCurrent: false);
      bindings.resumeProjectWrites(persistCurrent: false);
      if (initialSession != null) {
        // A staged switch skips the usual post-selection reconciliation, so an
        // imported session materializes its section folders and lane folders
        // here, in the project it just opened.
        await reconcileCurrentProject();
      }
      return finish(
        WriterProjectCreationResult(
          status: WriterProjectCreationStatus.created,
          projectId: folder.id,
        ),
      );
    } catch (error) {
      if (sync.state) {
        // The journal was accepted but could not be replayed. Preserve the
        // recovery fence and paused debounce stores until it is resolved.
        return finish(
          WriterProjectCreationResult(
            status: WriterProjectCreationStatus.recoveryRequired,
            error: error,
          ),
        );
      }
      if (!published) {
        fence.state = false;
        sessions.resumeProjectWrites();
        bindings.resumeProjectWrites();
      }
      return finish(
        WriterProjectCreationResult(
          status: WriterProjectCreationStatus.storageFailure,
          error: error,
        ),
      );
    }
  }

  // ── project properties ──
  //
  // Name, key, tempo and meter belong to the project folder. The Writer keeps
  // a copy, and none of them is an undo step (see [_restoreFromHistory]).

  /// The selected folder when it is a real project, not the Dump.
  SaveFolder? _selectedProject() {
    final folder = ref.read(selectedProjectProvider);
    return folder?.kind == SaveFolderKind.project ? folder : null;
  }

  /// Applies [next], which differs from the current state only in project
  /// properties and what follows from them, without an undo step.
  void _setProjectProperties(SongwriterProjectSnapshot next) => unawaited(
    _commitWriterStateWithoutHistory(next).catchError(_reportWriterSyncFailure),
  );

  /// Applies [edit] to the selected project's config, if one is selected. Call
  /// it once the Writer holds the new value, so the project sync that follows
  /// finds nothing to change. Saved ideas are not retimed.
  void _editProjectConfig(ProjectConfig Function(ProjectConfig) edit) {
    final project = _selectedProject();
    if (project == null) return;
    final current =
        project.projectConfig ??
        ProjectConfig(
          defaultHarmonyInstrument:
              projectDefaultHarmonyInstrumentForSelectedProject,
        );
    ref
        .read(saveSystemProvider.notifier)
        .updateProjectConfig(project.id, edit(current));
  }

  /// Sets the Writer's own key. A real project's key changes through
  /// `requestProjectKeyChange`, which asks first, and reaches the Writer with
  /// the project sync.
  void setKey(int? root, String? scaleName) {
    final cfg = (root == null)
        ? state.config.copyWith(clearKey: true)
        : state.config.copyWith(keyRoot: root, keyScaleName: scaleName);
    _setProjectProperties(_recomputeNumerals(state.copyWith(config: cfg), cfg));
  }

  /// Sets the tempo in the Writer and in the selected project.
  void setTempo(int tempo) {
    if (tempo == state.config.tempo) return;
    _setProjectProperties(
      state.copyWith(config: state.config.copyWith(tempo: tempo)),
    );
    if (state.config.tempo != tempo) return; // refused by the write fence
    _editProjectConfig((config) => config.copyWith(tempo: tempo));
  }

  /// Sets the time signature in the Writer and in the selected project.
  /// Sub-bar chords are refitted to the new bar, so the history, which holds
  /// the old meter, is cleared.
  void setMeter({required int beatsPerBar, required int beatUnit}) {
    final current = state.config;
    if (beatsPerBar == current.beatsPerBar && beatUnit == current.beatUnit) {
      return;
    }
    final next = current.copyWith(beatsPerBar: beatsPerBar, beatUnit: beatUnit);
    _setProjectProperties(
      _withSegmentsForMeter(state.copyWith(config: next), current),
    );
    if (state.config.beatsPerBar != beatsPerBar ||
        state.config.beatUnit != beatUnit) {
      return; // refused by the write fence
    }
    _history.clear();
    _editProjectConfig(
      (config) => config.copyWith(beatsPerBar: beatsPerBar, beatUnit: beatUnit),
    );
  }

  /// [project] with every block's sub-bar chords fitted to its config after
  /// a time-signature change from [from] (see [remapSegmentsForMeter]). A
  /// Writer split left with one part that repeats the bar's chord goes back
  /// to being a plain bar.
  SongwriterProjectSnapshot _withSegmentsForMeter(
    SongwriterProjectSnapshot project,
    SongwriterConfig from,
  ) {
    final to = project.config;
    if (from.measureTicks == to.measureTicks &&
        from.ticksPerBeat == to.ticksPerBeat) {
      return project;
    }
    SongBlock fit(SongBlock block) {
      if (block.chordSegments.isEmpty) return block;
      final segments = remapSegmentsForMeter(
        block.chordSegments,
        oldBeatTicks: from.ticksPerBeat,
        oldMeasureTicks: from.measureTicks,
        newBeatTicks: to.ticksPerBeat,
        newMeasureTicks: to.measureTicks,
      );
      final lone = segments.length == 1 ? segments.single : null;
      if (segments.isEmpty ||
          (lone != null &&
              lone.authored &&
              lone.chordSymbol == block.chordSymbol &&
              lone.chordRootPc == block.chordRootPc &&
              lone.chordQuality == block.chordQuality)) {
        return block.copyWith(clearChordSegments: true);
      }
      return block.copyWith(chordSegments: segments);
    }

    return project.copyWith(
      sections: [
        for (final section in project.sections)
          section.copyWith(
            lanes: [
              for (final lane in section.lanes)
                lane.kind == SongLaneKind.harmony
                    ? lane.copyWith(
                        blocks: [for (final block in lane.blocks) fit(block)],
                      )
                    : lane,
            ],
          ),
      ],
    );
  }

  /// Synchronizes the project-owned properties without recording a user edit.
  /// Undo survives a new name, tempo or key; a new meter clears it, because it
  /// refits the parts of split bars. A null [name] keeps the Writer's own.
  void syncProjectConfig({
    String? name,
    required int tempo,
    required int beatsPerBar,
    required int beatUnit,
    required int? keyRoot,
    required String? keyScaleName,
  }) {
    final current = state.config;
    final nextConfig = SongwriterConfig(
      tempo: tempo,
      beatsPerBar: beatsPerBar,
      beatUnit: beatUnit,
      keyRoot: keyRoot,
      keyScaleName: keyRoot == null ? null : keyScaleName,
    );
    final sameMeter =
        current.beatsPerBar == nextConfig.beatsPerBar &&
        current.beatUnit == nextConfig.beatUnit;
    if (sameMeter &&
        current.tempo == nextConfig.tempo &&
        current.keyRoot == nextConfig.keyRoot &&
        current.keyScaleName == nextConfig.keyScaleName) {
      if (name != null && name != state.name) {
        _setProjectProperties(state.copyWith(name: name));
      }
      return;
    }

    if (!sameMeter) _history.clear();
    _setProjectProperties(
      _recomputeNumerals(
        _withSegmentsForMeter(
          state.copyWith(name: name, config: nextConfig),
          current,
        ),
        nextConfig,
      ),
    );
  }

  // ── sections ──
  void addSection({String? label, required int lengthBars, String? id}) {
    final section = makeSection(
      label: label,
      lengthBars: lengthBars,
      order: state.sections.length,
      chords: _firstChordLane(),
      id: id,
    );
    _set(state.copyWith(sections: [...state.sections, section]));
  }

  /// The chord track a section added at the end starts with: the first one of
  /// the section before it, when it plays the project's default instrument.
  SongLane _firstChordLane({String? id}) {
    final instrument = projectDefaultHarmonyInstrumentForSelectedProject;
    final laneId = id ?? generateId();
    final last = state.sections.lastOrNull;
    final chords = last == null ? null : primaryHarmonyLane(last);
    if (chords != null && _instrumentForHarmonyLane(chords) == instrument) {
      return trackContinuation(
        last!,
        chords,
        id: laneId,
        order: 0,
      ).copyWith(harmonyInstrument: instrument);
    }
    return _bornWithSound(
      SongSection(id: '', lengthBars: 1, order: state.sections.length),
      makeLane(
        kind: SongLaneKind.harmony,
        order: 0,
        harmonyInstrument: instrument,
      ).copyWith(id: laneId),
    );
  }

  /// [lane], a chord track about to join [section], with the sound it starts
  /// with (see `bornWithGuitarTone`).
  SongLane _bornWithSound(SongSection section, SongLane lane) =>
      bornWithGuitarTone(
        state,
        section,
        lane,
        projectDefault: projectDefaultHarmonyInstrumentForSelectedProject,
        preference: ref.read(settingsProvider).guitarTone,
      );

  /// True when [next] is element-wise `identical` to [prev] (same order, same
  /// instances). Used to skip a `_set` when a map callback returned unchanged
  /// instances — avoids a wasted Riverpod rebuild + persist write.
  static bool _sameElements<T>(List<T> prev, List<T> next) {
    if (prev.length != next.length) return false;
    for (var i = 0; i < prev.length; i++) {
      if (!identical(prev[i], next[i])) return false;
    }
    return true;
  }

  void _replaceSection(
    String sectionId,
    SongSection Function(SongSection) f, {
    Map<String, String> saveNames = const {},
  }) {
    final sections = state.sections
        .map((s) => s.id == sectionId ? f(s) : s)
        .toList();
    if (_sameElements(state.sections, sections)) return; // nothing changed
    _set(state.copyWith(sections: sections), saveNames: saveNames);
  }

  void renameSection(String sectionId, String? label) => _replaceSection(
    sectionId,
    (s) =>
        label == null ? s.copyWith(clearLabel: true) : s.copyWith(label: label),
  );

  void setSectionLength(String sectionId, int lengthBars) => _replaceSection(
    sectionId,
    (s) => s.copyWith(lengthBars: lengthBars < 1 ? 1 : lengthBars),
  );

  void setSectionRepeat(String sectionId, int repeat) {
    final clamped = repeat < 1 ? 1 : repeat;
    _replaceSection(sectionId, (s) {
      final lanes = s.lanes.map((l) {
        if (l.kind != SongLaneKind.harmony) return l;
        final blocks = l.blocks.map((b) {
          if (b.lyrics.length >= clamped) return b;
          final padded = [
            ...b.lyrics,
            for (var i = b.lyrics.length; i < clamped; i++) '',
          ];
          return b.copyWith(lyrics: padded);
        }).toList();
        return l.copyWith(blocks: blocks);
      }).toList();
      return s.copyWith(repeat: clamped, lanes: lanes);
    });
  }

  /// Sets the free-text lyrics for one verse (repeat instance) of a section.
  /// Grows the list to reach [verseIndex] and trims trailing empties, mirroring
  /// [setBlockLyric].
  void setSectionLyric({
    required String sectionId,
    required int verseIndex,
    required String? text,
  }) {
    if (verseIndex < 0) return;
    _replaceSection(sectionId, (s) {
      final list = [...s.lyrics];
      while (list.length <= verseIndex) {
        list.add('');
      }
      list[verseIndex] = text ?? '';
      while (list.isNotEmpty && list.last.isEmpty) {
        list.removeLast();
      }
      return s.copyWith(lyrics: list);
    });
  }

  void removeSection(String sectionId) => _set(
    state.copyWith(
      sections: state.sections.where((s) => s.id != sectionId).toList(),
    ),
  );

  /// Why the last [moveBarsToNewSection] refused, in user-facing words.
  String? lastBarMoveError;

  /// Moves bars `[fromBar, toBarExclusive)` of a section into a new section
  /// right after it (see `moveBarIntervalToNewSection` for the exact
  /// semantics). One undo step, like every other Writer edit.
  bool moveBarsToNewSection({
    required String sectionId,
    required int fromBar,
    required int toBarExclusive,
    String? label,
  }) {
    lastBarMoveError = barIntervalMoveProblem(
      state,
      sectionId: sectionId,
      fromBar: fromBar,
      toBarExclusive: toBarExclusive,
      projectDefault: projectDefaultHarmonyInstrumentForSelectedProject,
    );
    if (lastBarMoveError != null) return false;
    final next = moveBarIntervalToNewSection(
      state,
      sectionId: sectionId,
      fromBar: fromBar,
      toBarExclusive: toBarExclusive,
      label: label,
    );
    if (next == null) {
      lastBarMoveError = 'Those bars cannot move to a new section.';
      return false;
    }
    _set(next);
    return true;
  }

  void reorderSections(int oldIndex, int newIndex) {
    final list = [...state.sections];
    if (oldIndex < 0 || oldIndex >= list.length) return;
    var target = newIndex;
    if (target > oldIndex) target -= 1;
    final moved = list.removeAt(oldIndex);
    list.insert(target.clamp(0, list.length), moved);
    _set(
      state.copyWith(
        sections: [
          for (var i = 0; i < list.length; i++) list[i].copyWith(order: i),
        ],
      ),
    );
  }

  /// Why the last [moveLaneToSection] refused, in user-facing words.
  String? lastLaneMoveError;

  /// Moves a whole track, a chord track with its rhythm and its voicings, from
  /// one section to the end of another existing section (see
  /// `moveLaneToExistingSection` for the exact semantics). One undo step, like
  /// every other Writer edit.
  bool moveLaneToSection({
    required String sourceSectionId,
    required String laneId,
    required String targetSectionId,
  }) {
    lastLaneMoveError = laneMoveProblem(
      state,
      sourceSectionId: sourceSectionId,
      laneId: laneId,
      targetSectionId: targetSectionId,
      projectDefault: projectDefaultHarmonyInstrumentForSelectedProject,
    );
    if (lastLaneMoveError != null) return false;
    final next = moveLaneToExistingSection(
      state,
      sourceSectionId: sourceSectionId,
      laneId: laneId,
      targetSectionId: targetSectionId,
    );
    if (next == null) {
      lastLaneMoveError = 'That track cannot move to that section.';
      return false;
    }
    _set(next);
    return true;
  }

  /// Why the last [mergeSectionWithNext] refused, in user-facing words.
  String? lastSectionMergeError;

  /// Merges a section with the one right after it (see
  /// `mergeSectionIntoNext` for the exact semantics). One undo step.
  bool mergeSectionWithNext(String sectionId) {
    lastSectionMergeError = sectionMergeProblem(
      state,
      sectionId,
      projectDefault: projectDefaultHarmonyInstrumentForSelectedProject,
    );
    if (lastSectionMergeError != null) return false;
    final next = mergeSectionIntoNext(state, sectionId);
    if (next == null) {
      lastSectionMergeError = 'Those sections cannot merge.';
      return false;
    }
    _set(next);
    return true;
  }

  /// Moves [laneId] one step earlier (`delta` -1) or later (`delta` 1)
  /// among the lanes of its own kind in [sectionId], renumbering `order`.
  /// The Writer renders lanes in fixed kind groups, so within-kind order is
  /// the order the user sees (and the first Harmony lane stays primary
  /// unless the user reorders Harmony lanes themselves).
  void moveLaneWithinKind(String sectionId, String laneId, int delta) {
    if (delta == 0) return;
    _replaceSection(sectionId, (section) {
      final lane = section.lanes.where((l) => l.id == laneId).firstOrNull;
      if (lane == null) return section;
      final sameKind = section.lanes.where((l) => l.kind == lane.kind).toList();
      final from = sameKind.indexWhere((l) => l.id == laneId);
      final to = from + delta;
      if (from < 0 || to < 0 || to >= sameKind.length) return section;
      final reordered = [...sameKind];
      reordered[from] = sameKind[to];
      reordered[to] = sameKind[from];
      // Splice the reordered same-kind lanes back into the full list,
      // keeping every other kind where it is.
      var kindIndex = 0;
      final lanes = [
        for (final l in section.lanes)
          l.kind == lane.kind ? reordered[kindIndex++] : l,
      ];
      return section.copyWith(
        lanes: [
          for (var i = 0; i < lanes.length; i++) lanes[i].copyWith(order: i),
        ],
      );
    });
  }

  void reorderLanes(String sectionId, int oldIndex, int newIndex) {
    _replaceSection(sectionId, (s) {
      final list = [...s.lanes];
      if (oldIndex < 0 || oldIndex >= list.length) return s;
      var target = newIndex;
      if (target > oldIndex) target -= 1;
      final moved = list.removeAt(oldIndex);
      list.insert(target.clamp(0, list.length), moved);
      return s.copyWith(
        lanes: [
          for (var i = 0; i < list.length; i++) list[i].copyWith(order: i),
        ],
      );
    });
  }

  // ── lanes ──

  /// Adds an empty lane at the end of [sectionId] and returns its id, or an
  /// empty string for a rhythm no chord track is free for.
  ///
  /// The lane continues the song's track of the same kind, instrument and name
  /// when the section does not have it yet. With [newTrack] it starts a track
  /// of its own.
  String addLane({
    required String sectionId,
    required SongLaneKind kind,
    String? label,
    HarmonyLaneInstrument? harmonyInstrument,
    bool newTrack = false,
  }) {
    if (kind != SongLaneKind.harmony && harmonyInstrument != null) {
      throw ArgumentError.value(
        harmonyInstrument,
        'harmonyInstrument',
        'Only Harmony lanes can select a Harmony instrument.',
      );
    }
    final strumSource = kind == SongLaneKind.guitarStrum
        ? _firstStrumSource(_freeGuitarStrumSources(sectionId))
        : null;
    if (kind == SongLaneKind.guitarStrum && strumSource == null) return '';
    final lane = makeLane(
      kind: kind,
      label: label,
      order: 0,
      harmonyInstrument: kind == SongLaneKind.harmony
          ? harmonyInstrument ??
                projectDefaultHarmonyInstrumentForSelectedProject
          : null,
    );
    _replaceSection(sectionId, (s) {
      final positioned = _bornWithSound(
        s,
        lane.copyWith(
          order: s.lanes.length,
          melodySound: kind == SongLaneKind.melody
              ? MelodyLaneSound.piano
              : null,
          trackId: newTrack ? lane.id : null,
        ),
      );
      return s.copyWith(
        lanes: [
          ...s.lanes,
          if (strumSource == null)
            positioned
          else
            _playingChordsOf(positioned, strumSource),
        ],
      );
    });
    return lane.id;
  }

  /// Gives [sectionId] the song's track [trackId], which it does not have, with
  /// the name, instrument, sound, level and pan of the nearest section that has
  /// it. A chord track brings its rhythm, over the whole section. One undo
  /// step; returns the id of the new lane, or null when nothing was added.
  String? addSongTrack({required String sectionId, required String trackId}) {
    final index = state.sections.indexWhere((s) => s.id == sectionId);
    if (index < 0 || laneOfTrack(state.sections[index], trackId) != null) {
      return null;
    }
    final track = songTracks(state.sections)
        .where((track) => track.id == trackId)
        .firstOrNull;
    if (track == null) return null;
    final from = track.nearestTo(index);
    final laneId = generateId();
    _replaceSection(sectionId, (section) {
      final rhythm = trackRhythmPattern(from.section, from.lane);
      return section.copyWith(
        lanes: [
          ...section.lanes,
          trackContinuation(
            from.section,
            from.lane,
            id: laneId,
            order: section.lanes.length,
          ),
          if (rhythm != null)
            SongLane(
              id: generateId(),
              kind: SongLaneKind.guitarStrum,
              order: section.lanes.length + 1,
              label: rhythm.lane.label,
              volume: rhythm.lane.volume,
              pan: rhythm.lane.pan,
              rhythmReplacesHit: rhythm.lane.rhythmReplacesHit,
              anchorLaneId: laneId,
              blocks: [
                makePatternBlock(
                  patternId: rhythm.patternId,
                  startBar: 0,
                  spanBars: section.lengthBars,
                ),
              ],
            ),
        ],
      );
    });
    return laneId;
  }

  bool canAddGuitarStrumLane(String sectionId) =>
      _freeGuitarStrumSources(sectionId).isNotEmpty;

  /// Harmony lanes of [sectionId] no Guitar Strum lane plays yet.
  List<SongLane> _freeGuitarStrumSources(String sectionId) {
    final section = state.sections
        .where((candidate) => candidate.id == sectionId)
        .firstOrNull;
    if (section == null) return const [];
    return availableGuitarStrumHarmonyLanes(section);
  }

  bool _isPianoHarmony(SongLane lane) =>
      effectiveHarmonyInstrument(
        lane,
        projectDefaultHarmonyInstrumentForSelectedProject,
      ) ==
      HarmonyLaneInstrument.piano;

  /// Which of the [free] Harmony lanes a Guitar Strum lane made without a
  /// choice plays: the first on Guitar, or the first of all.
  SongLane? _firstStrumSource(List<SongLane> free) =>
      free.where((lane) => !_isPianoHarmony(lane)).firstOrNull ??
      free.firstOrNull;

  /// [strum] assigned to [harmony]. A rhythm on Piano is silent until it says
  /// how it plays, so one assigned there takes the place of the chord hit.
  SongLane _playingChordsOf(SongLane strum, SongLane harmony) => strum.copyWith(
    anchorLaneId: harmony.id,
    rhythmReplacesHit:
        strum.rhythmReplacesHit ?? (_isPianoHarmony(harmony) ? true : null),
  );

  /// Duplicates a chord track, as a new track of the song: its chord
  /// placements, its sound, its rhythm and its voicings. The copied blocks get
  /// fresh placement IDs while retaining their canonical Save IDs, and the
  /// rhythm keeps playing the same patterns.
  Future<String?> duplicateHarmonyLane({
    required String sectionId,
    required String laneId,
  }) async {
    final initialSection = state.sections
        .where((section) => section.id == sectionId)
        .firstOrNull;
    final initialLane = initialSection?.lanes
        .where((lane) => lane.id == laneId && lane.kind == SongLaneKind.harmony)
        .firstOrNull;
    if (initialLane == null) return null;
    final projectId = ref.read(saveSystemProvider).selectedProjectId;
    if (projectId != null) {
      await _commitWriterStateWithoutHistory(state);
    }
    if (projectId != ref.read(saveSystemProvider).selectedProjectId) {
      return null;
    }
    final sectionIndex = state.sections.indexWhere(
      (section) => section.id == sectionId,
    );
    if (sectionIndex < 0) return null;
    final section = state.sections[sectionIndex];
    final source = section.lanes
        .where((lane) => lane.id == laneId && lane.kind == SongLaneKind.harmony)
        .firstOrNull;
    if (source == null) return null;

    final copiedBlocks = [
      for (final block in source.blocks) _copyHarmonyBlockForDuplicate(block),
    ];
    final copyId = generateId();
    final copy = SongLane(
      id: copyId,
      trackId: copyId,
      kind: SongLaneKind.harmony,
      order: section.lanes.length,
      repeat: source.repeat,
      blocks: copiedBlocks,
      volume: source.volume,
      pan: source.pan,
      muted: source.muted,
      harmonyInstrument: effectiveHarmonyInstrument(
        source,
        projectDefaultHarmonyInstrumentForSelectedProject,
      ),
      guitarTone: source.guitarTone,
    );
    final parts = [
      for (final lane in section.lanes)
        if (trackAnchor(section, lane)?.id == source.id) lane,
    ];
    final sections = [...state.sections];
    sections[sectionIndex] = section.copyWith(
      lanes: [
        ...section.lanes,
        copy,
        for (final (index, part) in parts.indexed)
          part.copyWith(
            id: generateId(),
            order: copy.order + 1 + index,
            anchorLaneId: copy.id,
            blocks: [
              for (final block in part.blocks) block.copyWith(id: generateId()),
            ],
          ),
      ],
    );
    await _commitWriterState(state.copyWith(sections: sections));
    return copy.id;
  }

  SongBlock _copyHarmonyBlockForDuplicate(SongBlock source) => source.copyWith(
    id: generateId(),
    chordSegments: [
      for (final segment in source.chordSegments)
        segment.copyWith(id: generateId()),
    ],
  );

  void _replaceLane(
    String sectionId,
    String laneId,
    SongLane Function(SongLane) f, {
    Map<String, String> saveNames = const {},
  }) {
    _replaceSection(sectionId, (s) {
      final lanes = s.lanes.map((l) => l.id == laneId ? f(l) : l).toList();
      if (_sameElements(s.lanes, lanes)) return s; // lane unchanged
      return s.copyWith(lanes: lanes);
    }, saveNames: saveNames);
  }

  void setLaneRepeat({
    required String sectionId,
    required String laneId,
    required int repeat,
  }) => _replaceLane(
    sectionId,
    laneId,
    (l) => l.copyWith(repeat: repeat < 1 ? 1 : repeat),
  );

  /// Gives a track its name in [sectionId], or in every section that has it
  /// with [wholeSong]. An empty one takes the name away, and the automatic name
  /// applies again. Lanes that already go by [label] stay as they are, with
  /// whatever name an older version wrote. One undo step.
  void renameLane({
    required String sectionId,
    required String laneId,
    required String? label,
    bool wholeSong = false,
  }) {
    final name = label?.trim() ?? '';
    _changeTrack(
      sectionId,
      laneId,
      (lane) => (givenLaneName(lane) ?? '') == name
          ? lane
          : name.isEmpty
          ? lane.copyWith(clearLabel: true)
          : lane.copyWith(label: name),
      wholeSong: wholeSong,
    );
  }

  /// Sets the level of a track, or of the rhythm of a chord track, in
  /// [sectionId] or in every section that has it with [wholeSong], as
  /// [setLanePan] and [setLaneMuted] do for theirs. One undo step.
  void setLaneVolume({
    required String sectionId,
    required String laneId,
    required double volume,
    bool wholeSong = false,
  }) {
    final level = volume.clamp(0.0, 1.0);
    _changeTrack(
      sectionId,
      laneId,
      (l) => l.volume == level ? l : l.copyWith(volume: level),
      wholeSong: wholeSong,
    );
  }

  void setLanePan({
    required String sectionId,
    required String laneId,
    required double pan,
    bool wholeSong = false,
  }) {
    final place = pan.clamp(-1.0, 1.0);
    _changeTrack(
      sectionId,
      laneId,
      (l) => l.pan == place ? l : l.copyWith(pan: place),
      wholeSong: wholeSong,
    );
  }

  void setLaneMuted({
    required String sectionId,
    required String laneId,
    required bool muted,
    bool wholeSong = false,
  }) => _changeTrack(
    sectionId,
    laneId,
    (l) => l.muted == muted ? l : l.copyWith(muted: muted),
    wholeSong: wholeSong,
  );

  /// Gives a Notes track its sound in [sectionId], or in every section that has
  /// it with [wholeSong]. One undo step.
  void setMelodyLaneSound({
    required String sectionId,
    required String laneId,
    required MelodyLaneSound sound,
    bool wholeSong = false,
  }) => _changeTrack(
    sectionId,
    laneId,
    (lane) => lane.kind != SongLaneKind.melody || lane.melodySound == sound
        ? lane
        : lane.copyWith(melodySound: sound),
    wholeSong: wholeSong,
  );

  /// Gives a Harmony lane on Guitar its own sound, which its rhythm and its
  /// voicings share. Null makes it follow the app's guitar sound again. With
  /// [wholeSong] it changes in every section that has the track on Guitar. One
  /// undo step.
  void setHarmonyLaneGuitarTone({
    required String sectionId,
    required String laneId,
    required GuitarTone? tone,
    bool wholeSong = false,
  }) => _changeTrack(
    sectionId,
    laneId,
    (lane) =>
        lane.kind != SongLaneKind.harmony ||
            lane.guitarTone == tone ||
            (wholeSong && lane.id != laneId && _isPianoHarmony(lane))
        ? lane
        : lane.copyWith(guitarTone: tone, clearGuitarTone: tone == null),
    wholeSong: wholeSong,
  );

  /// [change] made to a track where it is in [sectionId], or in every section
  /// that has it with [wholeSong].
  void _changeTrack(
    String sectionId,
    String laneId,
    SongLane Function(SongLane) change, {
    required bool wholeSong,
  }) {
    if (!wholeSong) return _replaceLane(sectionId, laneId, change);
    final next = changeTrackLanes(
      state,
      sectionId: sectionId,
      laneId: laneId,
      change: change,
    );
    if (!identical(next, state)) _set(next);
  }

  // ── rhythm ──

  /// Why the last rhythm change refused, in user-facing words.
  String? lastRhythmError;

  /// Gives a chord track the rhythm [pattern] in some bars of a section, in all
  /// of it, or in every section that has the track with [wholeSong] (see
  /// `assignRhythm` in songwriter_rhythm_rules.dart). One undo step.
  bool assignRhythm({
    required String sectionId,
    required String harmonyLaneId,
    required GuitarStrumPattern pattern,
    int fromBar = 0,
    int? toBarExclusive,
    bool wholeSong = false,
    bool? replacesHit,
  }) {
    lastRhythmError = rhythm_rules.rhythmChangeProblem(
      state,
      sectionId: sectionId,
      harmonyLaneId: harmonyLaneId,
      fromBar: fromBar,
      toBarExclusive: toBarExclusive,
    );
    return _setRhythm(
      rhythm_rules.assignRhythm(
        state,
        sectionId: sectionId,
        harmonyLaneId: harmonyLaneId,
        pattern: pattern,
        projectDefault: projectDefaultHarmonyInstrumentForSelectedProject,
        fromBar: fromBar,
        toBarExclusive: toBarExclusive,
        wholeSong: wholeSong,
        replacesHit: replacesHit,
      ),
    );
  }

  /// Takes the rhythm off a chord track in some bars of a section, in all of
  /// it, or in the [wholeSong]: its chords play once per bar there. The pattern
  /// stays in the project. One undo step.
  bool removeRhythm({
    required String sectionId,
    required String harmonyLaneId,
    int fromBar = 0,
    int? toBarExclusive,
    bool wholeSong = false,
  }) {
    lastRhythmError = rhythm_rules.rhythmChangeProblem(
      state,
      sectionId: sectionId,
      harmonyLaneId: harmonyLaneId,
      fromBar: fromBar,
      toBarExclusive: toBarExclusive,
    );
    return _setRhythm(
      rhythm_rules.removeRhythm(
        state,
        sectionId: sectionId,
        harmonyLaneId: harmonyLaneId,
        fromBar: fromBar,
        toBarExclusive: toBarExclusive,
        wholeSong: wholeSong,
      ),
    );
  }

  /// Whether the strokes of a chord track's rhythm take the place of its
  /// once-a-bar hit, in a section or in the [wholeSong]. One undo step.
  bool setRhythmReplacesHit({
    required String sectionId,
    required String harmonyLaneId,
    required bool replacesHit,
    bool wholeSong = false,
  }) => _setRhythm(
    rhythm_rules.setRhythmReplacesHit(
      state,
      sectionId: sectionId,
      harmonyLaneId: harmonyLaneId,
      replacesHit: replacesHit,
      wholeSong: wholeSong,
    ),
  );

  /// Gives a chord track a copy of the pattern it plays, to edit without
  /// changing the other places that use the original. Returns the copy's id,
  /// or null when the track does not play [patternId] in that section, or
  /// anywhere with [wholeSong]. One undo step.
  String? copyRhythmPattern({
    required String sectionId,
    required String harmonyLaneId,
    required String patternId,
    bool wholeSong = false,
  }) {
    final copied = rhythm_rules.copyRhythmPattern(
      state,
      sectionId: sectionId,
      harmonyLaneId: harmonyLaneId,
      patternId: patternId,
      wholeSong: wholeSong,
    );
    return _setRhythm(copied?.project) ? copied!.patternId : null;
  }

  bool _setRhythm(SongwriterProjectSnapshot? next) {
    if (next == null) return false;
    if (!identical(next, state)) _set(next);
    return true;
  }

  /// Selects the Harmony lane used by Save voicings or Guitar Strum.
  /// A null Save anchor follows the primary Harmony lane; a null Strum anchor
  /// is explicitly Unassigned.
  void setLaneAnchorLane({
    required String sectionId,
    required String laneId,
    required String? harmonyLaneId,
  }) {
    final section = state.sections
        .where((candidate) => candidate.id == sectionId)
        .firstOrNull;
    final lane = section?.lanes
        .where((candidate) => candidate.id == laneId)
        .firstOrNull;
    if (section == null || lane == null) return;
    if (lane.kind == SongLaneKind.guitarStrum && harmonyLaneId != null) {
      final harmony = availableGuitarStrumHarmonyLanes(
        section,
        excludingLaneId: lane.id,
      ).where((candidate) => candidate.id == harmonyLaneId).firstOrNull;
      if (harmony == null) return;
      _replaceLane(
        sectionId,
        laneId,
        (current) => _playingChordsOf(current, harmony),
      );
      return;
    }
    if (lane.kind == SongLaneKind.save &&
        !_saveLaneBlocksMatchAnchor(
          section,
          lane,
          harmonyLaneId: harmonyLaneId,
        )) {
      return;
    }
    _replaceLane(
      sectionId,
      laneId,
      (current) => harmonyLaneId == null
          ? current.copyWith(clearAnchorLaneId: true)
          : current.copyWith(anchorLaneId: harmonyLaneId),
    );
  }

  /// Whether every placed native Save in a lane can follow the selected
  /// Harmony Lane. Null selects the section's primary lane.
  bool canSetSaveLaneAnchorLane({
    required String sectionId,
    required String laneId,
    required String? harmonyLaneId,
  }) {
    final section = state.sections
        .where((candidate) => candidate.id == sectionId)
        .firstOrNull;
    final lane = section?.lanes
        .where(
          (candidate) =>
              candidate.id == laneId && candidate.kind == SongLaneKind.save,
        )
        .firstOrNull;
    if (section == null || lane == null) return false;
    if (harmonyLaneId != null &&
        !section.lanes.any(
          (candidate) =>
              candidate.id == harmonyLaneId &&
              candidate.kind == SongLaneKind.harmony,
        )) {
      return false;
    }
    return _saveLaneBlocksMatchAnchor(
      section,
      lane,
      harmonyLaneId: harmonyLaneId,
    );
  }

  bool canChangeHarmonyLaneInstrument({
    required String sectionId,
    required String laneId,
  }) {
    final section = state.sections
        .where((candidate) => candidate.id == sectionId)
        .firstOrNull;
    final lane = section?.lanes
        .where(
          (candidate) =>
              candidate.id == laneId && candidate.kind == SongLaneKind.harmony,
        )
        .firstOrNull;
    if (section == null || lane == null || lane.blocks.isNotEmpty) return false;
    return !section.lanes.any(
      (candidate) =>
          candidate.kind == SongLaneKind.save &&
          saveAnchorLane(section, candidate)?.id == laneId,
    );
  }

  /// Changes an empty Harmony lane's native instrument while preserving its ID.
  /// Save lanes anchored to it keep that instrument contract, so they block the
  /// change even when they do not currently contain blocks.
  bool setHarmonyLaneInstrument({
    required String sectionId,
    required String laneId,
    required HarmonyLaneInstrument instrument,
  }) {
    if (!canChangeHarmonyLaneInstrument(sectionId: sectionId, laneId: laneId)) {
      return false;
    }
    final section = state.sections
        .where((candidate) => candidate.id == sectionId)
        .first;
    final lane = section.lanes.firstWhere(
      (candidate) => candidate.id == laneId,
    );
    if (lane.harmonyInstrument == instrument) return true;
    // The track gets its instrument now, and with it a sound to start with.
    final changed = _bornWithSound(
      section,
      lane.copyWith(harmonyInstrument: instrument),
    );
    _replaceSection(sectionId, (currentSection) {
      return currentSection.copyWith(
        lanes: [
          for (final current in currentSection.lanes)
            if (current.id == laneId)
              changed
            else if (current.kind == SongLaneKind.guitarStrum &&
                current.anchorLaneId == laneId)
              _playingChordsOf(current, changed)
            else
              current,
        ],
      );
    });
    return true;
  }

  void removeLane({required String sectionId, required String laneId}) {
    _replaceSection(sectionId, (section) {
      final removed = section.lanes
          .where((lane) => lane.id == laneId)
          .firstOrNull;
      if (removed == null) return section;
      return section.copyWith(
        lanes: [
          for (final lane in section.lanes)
            if (lane.id != laneId &&
                !(removed.kind == SongLaneKind.harmony &&
                    lane.kind == SongLaneKind.save &&
                    saveAnchorLane(section, lane)?.id == laneId))
              lane,
        ],
      );
    });
  }

  // ── blocks ──
  void addSaveBlock({
    required String sectionId,
    required String laneId,
    String? saveId,
    required int startBar,
    required int spanBars,
    InstrumentSnapshot? snapshot,
    String? saveName,
  }) {
    final projectId = ref.read(saveSystemProvider).selectedProjectId;
    final section = state.sections
        .where((candidate) => candidate.id == sectionId)
        .firstOrNull;
    final lane = section?.lanes
        .where(
          (candidate) =>
              candidate.id == laneId && candidate.kind == SongLaneKind.save,
        )
        .firstOrNull;
    if (section == null || lane == null) return;
    final resolvedSnapshot =
        snapshot ??
        (projectId == null
            ? null
            : resolveSaveInProject(
                ref.read(saveSystemProvider),
                projectId,
                saveId ?? '',
              )?.snapshot);
    if (resolvedSnapshot is HarmonyChordSnapshot ||
        (resolvedSnapshot != null &&
            !_isWriterEligibleSaveSnapshot(resolvedSnapshot)) ||
        (resolvedSnapshot != null &&
            !_saveSnapshotMatchesAnchor(
              section,
              resolvedSnapshot,
              harmonyLaneId: lane.anchorLaneId,
            ))) {
      return;
    }
    if (snapshot == null &&
        projectId != null &&
        resolveSaveInProject(
              ref.read(saveSystemProvider),
              projectId,
              saveId ?? '',
            ) ==
            null) {
      return;
    }
    final candidate = snapshot == null
        ? makeSaveBlock(
            saveId: saveId ?? '',
            startBar: startBar,
            spanBars: spanBars,
          )
        : makeEmbeddedSaveBlock(
            snapshot: snapshot,
            startBar: startBar,
            spanBars: spanBars,
          );
    _replaceLane(
      sectionId,
      laneId,
      (l) {
        if (blocksOverlap(l.blocks, candidate)) return l; // ignore overlaps
        return l.copyWith(blocks: [...l.blocks, candidate]);
      },
      saveNames: {
        if (saveName != null && saveName.trim().isNotEmpty)
          candidate.id: saveName,
      },
    );
  }

  void addHarmonyBlock({
    required String sectionId,
    required String laneId,
    required SongBlock block, // build via makeHarmonyBlock at the call site
    String? saveName,
  }) {
    addHarmonyChord(
      sectionId: sectionId,
      laneId: laneId,
      block: block,
      saveName: saveName,
    );
  }

  /// Updates a harmony block's musical content in place. Keeping the source
  /// block ID and save link lets Writer reconciliation update the canonical
  /// save and every placement that shares it.
  bool updateHarmonyBlock({
    required String sectionId,
    required String laneId,
    required String blockId,
    required SongBlock content,
    int? lyricVerseIndex,
  }) {
    lastHarmonyMutationError = null;
    final section = state.sections
        .where((candidate) => candidate.id == sectionId)
        .firstOrNull;
    final lane = section?.lanes
        .where(
          (candidate) =>
              candidate.id == laneId && candidate.kind == SongLaneKind.harmony,
        )
        .firstOrNull;
    final block = lane?.blocks
        .where((candidate) => candidate.id == blockId)
        .firstOrNull;
    if (lane == null || block == null) return false;

    final lyrics = [...block.lyrics];
    if (lyricVerseIndex != null) {
      while (lyrics.length <= lyricVerseIndex) {
        lyrics.add('');
      }
      lyrics[lyricVerseIndex] = content.lyrics.firstOrNull ?? '';
      while (lyrics.isNotEmpty && lyrics.last.isEmpty) {
        lyrics.removeLast();
      }
    }
    var candidate = block.copyWith(
      chordSymbol: content.chordSymbol,
      chordQuality: content.chordQuality,
      chordRootPc: content.chordRootPc,
      chordNotes: content.chordNotes,
      romanNumeral: content.romanNumeral,
      clearChordIdentity:
          content.chordRootPc == null && content.chordQuality == null,
      clearRomanNumeral: content.romanNumeral == null,
      clearChordData: content.isSilent,
      // A lone segment (an imported single chord) is the chord being changed;
      // left in place it would keep playing the old chord.
      clearChordSegments: block.chordSegments.length == 1,
      lyrics: lyrics,
      isSilent: content.isSilent,
    );
    if (!candidate.isSilent) {
      final writerBlock = _writerSnapshotFromBlock(state, lane, candidate);
      if (writerBlock == null || !_hasChordContent(writerBlock)) {
        lastHarmonyMutationError =
            'This chord has incomplete or unsupported pitch data.';
        return false;
      }
      final composite = _buildHarmonyChordSnapshot(
        writerBlock,
        existing: block.embedded,
        instrument:
            lane.harmonyInstrument ??
            projectDefaultHarmonyInstrumentForSelectedProject,
      );
      if (composite == null) return false;
      candidate = candidate.copyWith(embedded: composite);
    }

    _replaceLane(sectionId, laneId, (currentLane) {
      return currentLane.copyWith(
        blocks: currentLane.blocks
            .map(
              (currentBlock) =>
                  currentBlock.id == blockId ? candidate : currentBlock,
            )
            .toList(),
      );
    });
    return true;
  }

  /// Finds a Harmony block by section, lane and id; null when any is gone.
  ({SongSection section, SongLane lane, SongBlock block})? _harmonyBlock(
    String sectionId,
    String laneId,
    String blockId,
  ) {
    final section = state.sections
        .where((candidate) => candidate.id == sectionId)
        .firstOrNull;
    final lane = section?.lanes
        .where(
          (candidate) =>
              candidate.id == laneId && candidate.kind == SongLaneKind.harmony,
        )
        .firstOrNull;
    final block = lane?.blocks
        .where((candidate) => candidate.id == blockId)
        .firstOrNull;
    if (section == null || lane == null || block == null) return null;
    return (section: section, lane: lane, block: block);
  }

  /// True when [splitHarmonyBar] can split [block]: a Harmony chord of any
  /// length, written in the Writer or imported, already split or not. Silent
  /// blocks and a one-beat time signature cannot be split.
  bool canSplitHarmonyBlock(SongBlock block) =>
      !block.isSilent &&
      state.config.beatsPerBar >= 2 &&
      (block.chordSegments.isNotEmpty || hasHarmonyBlockContent(block));

  /// Splits every bar of a Harmony block into parts lasting [beats] beats
  /// each, in order; their beats add up to a bar. A chord's parts start as
  /// copies of it with its voicing, and a part that repeats the chord before
  /// it is held rather than struck again, so nothing changes to the ear. An
  /// already split block is regrouped: each new part keeps the chord that
  /// sounded where it starts (the one before it over a silent stretch).
  /// Imported chords stay as their file writes them. The block keeps its
  /// placement, lyrics and canonical Save. One undo step.
  bool splitHarmonyBar({
    required String sectionId,
    required String laneId,
    required String blockId,
    required List<int> beats,
  }) {
    lastHarmonyMutationError = null;
    final found = _harmonyBlock(sectionId, laneId, blockId);
    final config = state.config;
    if (found == null || !canSplitHarmonyBlock(found.block)) {
      lastHarmonyMutationError = 'Add a chord to this bar before splitting it.';
      return false;
    }
    if (beats.length < 2 ||
        beats.any((beat) => beat < 1) ||
        beats.fold<int>(0, (sum, beat) => sum + beat) != config.beatsPerBar) {
      lastHarmonyMutationError = 'The parts must fill the bar.';
      return false;
    }
    final block = found.block;
    final beatTicks = config.ticksPerBeat;
    final measureTicks = config.measureTicks;
    final current = barChordSlots(block, block.spanBars * measureTicks);
    final saveState = ref.read(saveSystemProvider);
    final whole = ChordSegment(
      id: '',
      startTick: 0,
      spanTicks: config.measureTicks,
      chordSymbol: block.chordSymbol,
      chordQuality: block.chordQuality,
      chordRootPc: block.chordRootPc,
      chordNotes: block.chordNotes,
      romanNumeral: block.romanNumeral,
      midiNotes: harmonyBlockMidiNotes(
        block,
        saveState.saves,
        projectId: saveState.selectedProjectId,
        folders: saveState.folders,
      ),
      authored: true,
    );
    // The chord sounding at [tick]: a lone segment (an imported single
    // chord) holds the whole block; over a silent stretch, the chord before.
    ChordSegment sourceAt(int tick) {
      if (block.chordSegments.length == 1) return block.chordSegments.single;
      if (current.isEmpty) return whole;
      final at = barChordSlotAt(current, tick) ?? current.length - 1;
      for (var i = at; i >= 0; i--) {
        if (current[i].segment case final segment?) return segment;
      }
      return current.firstWhere((slot) => slot.segment != null).segment ??
          whole;
    }

    final segments = <ChordSegment>[];
    for (var bar = 0; bar < block.spanBars; bar++) {
      var start = bar * measureTicks;
      for (final beat in beats) {
        final source = sourceAt(start);
        segments.add(
          ChordSegment(
            id: generateId(),
            startTick: start,
            spanTicks: beat * beatTicks,
            chordSymbol: source.chordSymbol,
            chordQuality: source.chordQuality,
            chordRootPc: source.chordRootPc,
            chordNotes: source.chordNotes,
            romanNumeral: source.romanNumeral,
            saveId: source.saveId,
            midiNotes: source.midiNotes,
            librarySaveIds: source.librarySaveIds,
            authored: source.authored,
          ),
        );
        start += beat * beatTicks;
      }
    }
    _replaceLane(
      sectionId,
      laneId,
      (lane) => lane.copyWith(
        blocks: [
          for (final candidate in lane.blocks)
            candidate.id == blockId
                ? candidate.copyWith(chordSegments: segments)
                : candidate,
        ],
      ),
    );
    return true;
  }

  /// Sets the chord of one part of a split bar from [content] (the chord
  /// sheet's result). The part gets a voicing on the lane's instrument, built
  /// as a whole-bar chord's would be, and becomes a Writer chord: an imported
  /// part loses its file name, numeral and library shapes. Its timing stays.
  bool updateHarmonySegment({
    required String sectionId,
    required String laneId,
    required String blockId,
    required String segmentId,
    required SongBlock content,
  }) {
    lastHarmonyMutationError = null;
    final found = _harmonyBlock(sectionId, laneId, blockId);
    final segment = found?.block.chordSegments
        .where((candidate) => candidate.id == segmentId)
        .firstOrNull;
    if (found == null || segment == null) {
      lastHarmonyMutationError = 'That chord is no longer in this bar.';
      return false;
    }
    if (content.isSilent) {
      lastHarmonyMutationError =
          'Each part of a split bar needs a chord. Merge the bar instead.';
      return false;
    }
    final probe = SongBlock(
      id: segment.id,
      startBar: found.block.startBar,
      spanBars: 1,
      chordSymbol: content.chordSymbol,
      chordQuality: content.chordQuality,
      chordRootPc: content.chordRootPc,
      chordNotes: content.chordNotes,
      romanNumeral: content.romanNumeral,
    );
    final writerBlock = _writerSnapshotFromBlock(state, found.lane, probe);
    if (writerBlock == null || !_hasChordContent(writerBlock)) {
      lastHarmonyMutationError =
          'This chord has incomplete or unsupported pitch data.';
      return false;
    }
    final composite = _buildHarmonyChordSnapshot(
      writerBlock,
      instrument:
          found.lane.harmonyInstrument ??
          projectDefaultHarmonyInstrumentForSelectedProject,
    );
    if (composite == null) return false;
    final updated = segment.copyWith(
      chordSymbol: content.chordSymbol,
      chordQuality: content.chordQuality,
      chordRootPc: content.chordRootPc,
      chordNotes: content.chordNotes,
      romanNumeral: content.romanNumeral,
      midiNotes: snapshotMidiNotes(composite.instrumentState),
      librarySaveIds: const [],
      authored: true,
      clearSaveId: true,
      clearChordIdentity:
          content.chordRootPc == null && content.chordQuality == null,
      clearRomanNumeral: content.romanNumeral == null,
    );
    _replaceLane(
      sectionId,
      laneId,
      (lane) => lane.copyWith(
        blocks: [
          for (final candidate in lane.blocks)
            candidate.id == blockId
                ? candidate.copyWith(
                    chordSegments: [
                      for (final other in candidate.chordSegments)
                        other.id == segmentId ? updated : other,
                    ],
                  )
                : candidate,
        ],
      ),
    );
    return true;
  }

  /// Turns a split bar back into one chord: the first part's. When that
  /// chord differs from the bar's own, the bar's chord changes as **Change
  /// chord** would change it. One undo step.
  bool mergeHarmonyBar({
    required String sectionId,
    required String laneId,
    required String blockId,
  }) {
    lastHarmonyMutationError = null;
    final found = _harmonyBlock(sectionId, laneId, blockId);
    final segments = found?.block.chordSegments ?? const <ChordSegment>[];
    if (found == null || segments.isEmpty) {
      lastHarmonyMutationError = 'This bar is not split.';
      return false;
    }
    final block = found.block;
    final first = ([
      ...segments,
    ]..sort((a, b) => a.startTick.compareTo(b.startTick))).first;
    return runHistoryGroup(() {
      final sameChord =
          first.chordSymbol == block.chordSymbol &&
          first.chordRootPc == block.chordRootPc &&
          first.chordQuality == block.chordQuality;
      if (!sameChord) {
        final changed = updateHarmonyBlock(
          sectionId: sectionId,
          laneId: laneId,
          blockId: blockId,
          content: SongBlock(
            id: block.id,
            startBar: block.startBar,
            spanBars: block.spanBars,
            chordSymbol: first.chordSymbol,
            chordQuality: first.chordQuality,
            chordRootPc: first.chordRootPc,
            // A part known only by root and quality still has its notes.
            chordNotes:
                first.chordNotes.isEmpty &&
                    first.chordRootPc != null &&
                    first.chordQuality != null
                ? getChordNotes(
                    chromaticNotes[first.chordRootPc! % 12],
                    first.chordQuality!,
                  )
                : first.chordNotes,
            romanNumeral: first.romanNumeral,
          ),
        );
        if (!changed) return false;
      }
      _replaceLane(
        sectionId,
        laneId,
        (lane) => lane.copyWith(
          blocks: [
            for (final candidate in lane.blocks)
              candidate.id == blockId
                  ? candidate.copyWith(clearChordSegments: true)
                  : candidate,
          ],
        ),
      );
      return true;
    });
  }

  /// Inserts a native selection or a Harmony placement at [startBar].
  ///
  /// With [asExactHarmony], the captured native selection is stored as exact
  /// Harmony content with [chordSymbol] as its label and no inferred chord
  /// identity. Reusing a root Save promotes its existing entry in place.
  /// Otherwise, [snapshot] creates a save-lane placement and chord fields
  /// create a recognized harmony-lane placement, played with the native shape
  /// [voicing] when given and with one Writer picks otherwise. When
  /// [replaceBlockId] is
  /// set, the stored source block is replaced in place so repeated placements
  /// keep their source ID, start, span, and lane repeat pattern.
  bool insertInstrumentSelectionAtBar({
    required String? sectionId,
    required int startBar,
    InstrumentSnapshot? snapshot,
    InstrumentSnapshot? voicing,
    bool asExactHarmony = false,
    String? chordSymbol,
    String? chordQuality,
    int? chordRootPc,
    List<String> chordNotes = const [],
    String? replaceBlockId,
    String? saveName,
    String? reuseSaveId,
    String? laneId,
    String? anchorLaneId,
    HarmonyLaneInstrument? harmonyInstrument,
    bool createSectionIfMissing = false,
    String? stagedSectionId,
    String? stagedSectionLabel,
    int stagedSectionLengthBars = 8,
    String? expectedProjectId,
  }) {
    lastHarmonyMutationError = null;
    final projectId = ref.read(saveSystemProvider).selectedProjectId;
    if (expectedProjectId != null && expectedProjectId != projectId) {
      return false;
    }
    SaveEntry? promotedSave;
    if (asExactHarmony) {
      if (reuseSaveId != null) {
        if (projectId == null) return false;
        final entry = resolveSaveInProject(
          ref.read(saveSystemProvider),
          projectId,
          reuseSaveId,
        );
        if (entry == null) return false;
        if (entry.snapshot case final HarmonyChordSnapshot composite) {
          if (!isWriterEligibleHarmonySnapshot(composite)) return false;
          snapshot = composite;
        } else {
          final promoted = _exactHarmonyFromNative(
            entry.snapshot,
            chordSymbol ?? '',
          );
          if (promoted == null) return false;
          promotedSave = entry.copyWith(
            snapshot: promoted,
            updatedAt: DateTime.now().millisecondsSinceEpoch,
          );
          snapshot = promoted;
        }
      } else if (snapshot is HarmonyChordSnapshot) {
        if (!isWriterEligibleHarmonySnapshot(snapshot)) return false;
      } else {
        final exact = _exactHarmonyFromNative(snapshot, chordSymbol ?? '');
        if (exact == null) return false;
        snapshot = exact;
      }
    } else if (reuseSaveId != null) {
      if (projectId == null ||
          (saveName != null && !isValidSaveName(saveName.trim()))) {
        return false;
      }
      final canonical = resolveSaveInProject(
        ref.read(saveSystemProvider),
        projectId,
        reuseSaveId,
      )?.snapshot;
      if (canonical == null ||
          canonical is WriterBlockSnapshot ||
          canonical is HarmonyChordSnapshot) {
        return false;
      }
      // The selected save is authoritative. A snapshot captured before the
      // naming dialog may have gone stale while the dialog was open.
      snapshot = canonical;
    }
    if (!asExactHarmony && snapshot is HarmonyChordSnapshot) return false;
    if (!asExactHarmony &&
        snapshot != null &&
        (snapshot is FretboardSnapshot || snapshot is PianoSnapshot) &&
        !isWriterEligibleNativeSelection(snapshot)) {
      return false;
    }
    final isHarmony = asExactHarmony || snapshot == null;
    if (startBar < 0 ||
        (harmonyInstrument != null && !isHarmony) ||
        (isHarmony &&
            saveName != null &&
            saveName.trim().isNotEmpty &&
            !isValidSaveName(saveName.trim()))) {
      return false;
    }
    if (isHarmony &&
        !asExactHarmony &&
        (chordSymbol == null || chordQuality == null || chordRootPc == null)) {
      return false;
    }
    final exactComposite = asExactHarmony
        ? snapshot as HarmonyChordSnapshot
        : null;
    final requestedSectionId = sectionId ?? stagedSectionId;
    final sectionIndex = requestedSectionId == null
        ? -1
        : state.sections.indexWhere(
            (section) => section.id == requestedSectionId,
          );
    final sectionExists = sectionIndex >= 0;
    if ((!sectionExists && !createSectionIfMissing) ||
        (sectionExists && stagedSectionId != null)) {
      return false;
    }
    final actualSectionId = requestedSectionId ?? generateId();
    if (!sectionExists &&
        (sectionId != null ||
            state.sections.any((section) => section.id == actualSectionId))) {
      return false;
    }
    final projectDefault = projectDefaultHarmonyInstrumentForSelectedProject;
    final selectedInstrument = isHarmony
        ? harmonyInstrument ??
              exactComposite?.harmonyInstrument ??
              projectDefault
        : _harmonyInstrumentForNativeSnapshot(snapshot);
    if (exactComposite != null &&
        harmonyInstrument != null &&
        exactComposite.harmonyInstrument != harmonyInstrument) {
      return false;
    }
    if (!sectionExists &&
        (stagedSectionLengthBars < 1 || startBar >= stagedSectionLengthBars)) {
      return false;
    }
    var section = sectionExists
        ? state.sections[sectionIndex]
        : _stagedSection(
            id: actualSectionId,
            label: stagedSectionLabel,
            lengthBars: stagedSectionLengthBars,
            primaryLaneId: isHarmony && selectedInstrument == projectDefault
                ? laneId
                : null,
            additionalHarmonyInstrument: selectedInstrument == projectDefault
                ? null
                : selectedInstrument,
            additionalHarmonyLaneId:
                isHarmony && selectedInstrument != projectDefault
                ? laneId
                : null,
          );
    if (startBar >= section.lengthBars) return false;

    if (isHarmony) {
      final requestedLane = laneId == null
          ? null
          : section.lanes
                .where(
                  (lane) =>
                      lane.id == laneId && lane.kind == SongLaneKind.harmony,
                )
                .firstOrNull;
      if (laneId != null && requestedLane == null) return false;
      SongLane? destination = requestedLane;
      if (destination != null &&
          _instrumentForHarmonyLane(destination) != selectedInstrument) {
        return false;
      }
      if (destination == null && replaceBlockId != null) {
        destination = section.lanes
            .where(
              (lane) =>
                  lane.kind == SongLaneKind.harmony &&
                  lane.blocks.any((block) => block.id == replaceBlockId) &&
                  _instrumentForHarmonyLane(lane) == selectedInstrument,
            )
            .firstOrNull;
      }
      destination ??= section.lanes
          .where(
            (lane) =>
                lane.kind == SongLaneKind.harmony &&
                _instrumentForHarmonyLane(lane) == selectedInstrument,
          )
          .toList()
          .firstOrNull;
      destination ??= _bornWithSound(
        section,
        SongLane(
          id: laneId ?? generateId(),
          kind: SongLaneKind.harmony,
          order: section.lanes.length,
          harmonyInstrument: selectedInstrument,
        ),
      );
      final laneHasSource = destination.blocks.any(
        (block) => block.id == replaceBlockId,
      );
      if (replaceBlockId != null && !laneHasSource) return false;
      final source = replaceBlockId == null
          ? null
          : destination.blocks
                .where((block) => block.id == replaceBlockId)
                .firstOrNull;
      if (source != null &&
          !tileLaneBlocks(
            destination,
            sectionLengthBars: section.lengthBars,
          ).any(
            (placement) =>
                placement.id == source.id && placement.startBar == startBar,
          )) {
        return false;
      }
      final exactContent = exactComposite?.writerBlock;
      var candidate = source == null
          ? exactContent == null
                ? makeHarmonyBlock(
                    startBar: startBar,
                    spanBars: 1,
                    chordSymbol: chordSymbol!,
                    chordQuality: chordQuality!,
                    chordRootPc: chordRootPc!,
                    chordNotes: chordNotes,
                  )
                : SongBlock(
                    id: generateId(),
                    saveId: reuseSaveId,
                    embedded: exactComposite,
                    startBar: startBar,
                    spanBars: 1,
                    chordSymbol: exactContent.chordSymbol,
                    chordQuality: exactContent.chordQuality,
                    chordRootPc: exactContent.chordRootPc,
                    chordNotes: exactContent.chordNotes,
                    romanNumeral: exactContent.romanNumeral,
                    lyrics: exactContent.defaultLyrics,
                    isSilent: exactContent.isSilent,
                  )
          : source.copyWith(
              clearSaveId: reuseSaveId == null,
              saveId: reuseSaveId,
              embedded: exactComposite,
              chordSymbol: exactContent?.chordSymbol ?? chordSymbol,
              chordQuality: exactContent?.chordQuality ?? chordQuality,
              chordRootPc: exactContent?.chordRootPc ?? chordRootPc,
              chordNotes: exactContent?.chordNotes ?? chordNotes,
              romanNumeral: exactContent?.romanNumeral,
              clearChordIdentity:
                  exactContent != null &&
                  exactContent.chordRootPc == null &&
                  exactContent.chordQuality == null,
              clearRomanNumeral: exactContent?.romanNumeral == null,
              // The parts of a split or imported bar would keep playing the
              // chord this one takes the place of.
              clearChordSegments: true,
              isSilent: false,
            );
      if (source != null &&
          blocksOverlap(
            destination.blocks.where((block) => block.id != source.id).toList(),
            candidate,
          )) {
        return false;
      }
      final writerBlock = _writerSnapshotFromBlock(
        state,
        destination,
        candidate,
      );
      if (writerBlock == null || !_hasChordContent(writerBlock)) return false;
      final composite = _buildHarmonyChordSnapshot(
        writerBlock,
        existing: voicing != null && exactComposite == null
            ? HarmonyChordSnapshot(
                harmonyInstrument: selectedInstrument!,
                writerBlock: writerBlock,
                instrumentState: voicing,
              )
            : candidate.embedded ?? source?.embedded,
        instrument: selectedInstrument!,
      );
      if (composite == null) return false;
      candidate = candidate.copyWith(embedded: composite);
      final updatedLane = destination.copyWith(
        harmonyInstrument: selectedInstrument,
        blocks: source == null
            ? [...destination.blocks, candidate]
            : [
                for (final block in destination.blocks)
                  if (block.id == source.id) candidate else block,
              ],
      );
      final existingLaneIndex = section.lanes.indexWhere(
        (lane) => lane.id == updatedLane.id,
      );
      final updatedLanes = existingLaneIndex < 0
          ? [...section.lanes, updatedLane]
          : [
              for (var index = 0; index < section.lanes.length; index++)
                if (index == existingLaneIndex)
                  updatedLane
                else
                  section.lanes[index],
            ];
      final nextSection = section.copyWith(lanes: updatedLanes);
      final sections = [...state.sections];
      if (sectionExists) {
        sections[sectionIndex] = nextSection;
      } else {
        sections.add(nextSection);
      }
      _set(
        state.copyWith(sections: sections),
        saveNames: {
          if (reuseSaveId == null &&
              saveName != null &&
              saveName.trim().isNotEmpty)
            candidate.id: saveName,
        },
        adoptSaves: promotedSave == null
            ? const {}
            : {promotedSave.id: promotedSave},
      );
      return true;
    }

    final selectedNativeInstrument = selectedInstrument;
    SongLane? harmonyLane;
    if (anchorLaneId != null) {
      harmonyLane = section.lanes
          .where(
            (lane) =>
                lane.id == anchorLaneId && lane.kind == SongLaneKind.harmony,
          )
          .firstOrNull;
      if (harmonyLane == null ||
          (selectedNativeInstrument != null &&
              _instrumentForHarmonyLane(harmonyLane) !=
                  selectedNativeInstrument)) {
        return false;
      }
    } else if (selectedNativeInstrument != null) {
      harmonyLane = section.lanes
          .where(
            (lane) =>
                lane.kind == SongLaneKind.harmony &&
                _instrumentForHarmonyLane(lane) == selectedNativeInstrument,
          )
          .firstOrNull;
      if (harmonyLane == null) {
        harmonyLane = _bornWithSound(
          section,
          SongLane(
            id: generateId(),
            kind: SongLaneKind.harmony,
            order: section.lanes.length,
            harmonyInstrument: selectedNativeInstrument,
          ),
        );
        section = section.copyWith(lanes: [...section.lanes, harmonyLane]);
      }
    } else {
      harmonyLane = section.lanes
          .where((lane) => lane.kind == SongLaneKind.harmony)
          .firstOrNull;
    }
    final explicitAnchorLaneId = _explicitSaveAnchorLaneId(
      section,
      harmonyLane?.id,
    );
    SongLane? destination;
    if (laneId != null) {
      destination = section.lanes
          .where((lane) => lane.id == laneId && lane.kind == SongLaneKind.save)
          .firstOrNull;
      if (destination == null && sectionExists) {
        return false;
      }
      if (destination != null &&
          saveAnchorLane(section, destination)?.id != harmonyLane?.id) {
        return false;
      }
    } else if (replaceBlockId != null) {
      destination = section.lanes
          .where(
            (lane) =>
                lane.kind == SongLaneKind.save &&
                lane.blocks.any((block) => block.id == replaceBlockId) &&
                saveAnchorLane(section, lane)?.id == harmonyLane?.id,
          )
          .firstOrNull;
    } else {
      destination = _saveLaneForAnchor(section, explicitAnchorLaneId);
    }
    final targetLane =
        destination ??
        SongLane(
          id: laneId ?? generateId(),
          kind: SongLaneKind.save,
          order: section.lanes.length,
          anchorLaneId: explicitAnchorLaneId,
        );
    final source = replaceBlockId == null
        ? null
        : targetLane.blocks
              .where((block) => block.id == replaceBlockId)
              .firstOrNull;
    if (replaceBlockId != null && source == null) {
      return false;
    }
    if (source != null &&
        !tileLaneBlocks(targetLane, sectionLengthBars: section.lengthBars).any(
          (placement) =>
              placement.id == source.id && placement.startBar == startBar,
        )) {
      return false;
    }
    final candidate = source == null
        ? reuseSaveId == null
              ? makeEmbeddedSaveBlock(
                  snapshot: snapshot,
                  startBar: startBar,
                  spanBars: 1,
                )
              : SongBlock(
                  id: generateId(),
                  startBar: startBar,
                  spanBars: 1,
                  saveId: reuseSaveId,
                  embedded: snapshot,
                )
        : source.copyWith(
            saveId: reuseSaveId,
            embedded: snapshot,
            clearChordData: true,
            clearRomanNumeral: true,
            isSilent: false,
          );
    final retainedBlocks = targetLane.blocks
        .where((block) => block.id != source?.id)
        .toList();
    if (blocksOverlap(retainedBlocks, candidate)) {
      return false;
    }
    final updatedLane = targetLane.copyWith(
      blocks: source == null
          ? [...targetLane.blocks, candidate]
          : [
              for (final block in targetLane.blocks)
                if (block.id == source.id) candidate else block,
            ],
    );
    final updatedLanes = [
      for (final lane in section.lanes)
        if (lane.id != updatedLane.id) lane,
      updatedLane,
    ];
    final nextSection = section.copyWith(lanes: updatedLanes);
    final sections = [...state.sections];
    if (sectionExists) {
      sections[sectionIndex] = nextSection;
    } else {
      sections.add(nextSection);
    }
    _set(
      state.copyWith(sections: sections),
      saveNames: {
        if (saveName != null && saveName.trim().isNotEmpty)
          candidate.id: saveName,
      },
    );
    return true;
  }

  HarmonyLaneInstrument? _harmonyInstrumentForNativeSnapshot(
    InstrumentSnapshot snapshot,
  ) => switch (snapshot) {
    FretboardSnapshot() => HarmonyLaneInstrument.fretboard,
    PianoSnapshot() => HarmonyLaneInstrument.piano,
    _ => null,
  };

  HarmonyLaneInstrument? _instrumentForSaveSnapshot(
    InstrumentSnapshot snapshot,
  ) => switch (snapshot) {
    HarmonyChordSnapshot(:final harmonyInstrument) => harmonyInstrument,
    FretboardSnapshot() => HarmonyLaneInstrument.fretboard,
    PianoSnapshot() => HarmonyLaneInstrument.piano,
    _ => null,
  };

  bool _saveSnapshotMatchesAnchor(
    SongSection section,
    InstrumentSnapshot snapshot, {
    required String? harmonyLaneId,
  }) {
    if (!_isWriterEligibleSaveSnapshot(snapshot)) return false;
    final sourceInstrument = _instrumentForSaveSnapshot(snapshot);
    if (sourceInstrument == null) return true;
    final anchor = harmonyLaneId == null
        ? primaryHarmonyLane(section)
        : section.lanes
              .where(
                (candidate) =>
                    candidate.id == harmonyLaneId &&
                    candidate.kind == SongLaneKind.harmony,
              )
              .firstOrNull;
    if (harmonyLaneId != null && anchor == null) return false;
    final targetInstrument =
        anchor?.harmonyInstrument ??
        (harmonyLaneId == null
            ? projectDefaultHarmonyInstrumentForSelectedProject
            : null);
    return sourceInstrument == targetInstrument;
  }

  bool _isWriterEligibleSaveSnapshot(InstrumentSnapshot snapshot) {
    if (snapshot is HarmonyChordSnapshot) {
      return isWriterEligibleHarmonySnapshot(snapshot);
    }
    if (snapshot is FretboardSnapshot || snapshot is PianoSnapshot) {
      return isWriterEligibleNativeSelection(snapshot);
    }
    return true;
  }

  bool _saveLaneBlocksMatchAnchor(
    SongSection section,
    SongLane lane, {
    required String? harmonyLaneId,
  }) {
    final projectId = ref.read(saveSystemProvider).selectedProjectId;
    for (final block in lane.blocks) {
      final snapshot =
          block.embedded ??
          (projectId == null || block.saveId == null
              ? null
              : resolveSaveInProject(
                  ref.read(saveSystemProvider),
                  projectId,
                  block.saveId!,
                )?.snapshot);
      if (snapshot != null &&
          !_saveSnapshotMatchesAnchor(
            section,
            snapshot,
            harmonyLaneId: harmonyLaneId,
          )) {
        return false;
      }
    }
    return true;
  }

  HarmonyLaneInstrument _instrumentForHarmonyLane(SongLane lane) =>
      lane.harmonyInstrument ??
      projectDefaultHarmonyInstrumentForSelectedProject;

  SongSection _stagedSection({
    required String id,
    String? label,
    required int lengthBars,
    String? primaryLaneId,
    HarmonyLaneInstrument? additionalHarmonyInstrument,
    String? additionalHarmonyLaneId,
  }) {
    final primaryInstrument = projectDefaultHarmonyInstrumentForSelectedProject;
    final section = SongSection(
      id: id,
      label: label,
      lengthBars: lengthBars,
      order: state.sections.length,
      lanes: [_firstChordLane(id: primaryLaneId)],
    );
    if (additionalHarmonyInstrument == null ||
        additionalHarmonyInstrument == primaryInstrument) {
      return section;
    }
    return section.copyWith(
      lanes: [
        ...section.lanes,
        _bornWithSound(
          section,
          SongLane(
            id: additionalHarmonyLaneId ?? generateId(),
            kind: SongLaneKind.harmony,
            order: section.lanes.length,
            harmonyInstrument: additionalHarmonyInstrument,
          ),
        ),
      ],
    );
  }

  /// Returns the selected project's canonical save for a linked Writer block.
  SaveEntry? canonicalSaveForBlock(String blockId) {
    final projectId = ref.read(saveSystemProvider).selectedProjectId;
    if (projectId == null) return null;
    final saveState = ref.read(saveSystemProvider);
    final block = _blocksById(state)[blockId]?.$3;
    final saveId = block?.saveId;
    if (saveId != null) {
      final direct = resolveSaveInProject(saveState, projectId, saveId);
      if (direct != null) return direct;
    }
    for (final link in saveState.writerLinks) {
      if (link.blockId != blockId ||
          !isFolderInProject(saveState.folders, link.folderId, projectId)) {
        continue;
      }
      final linked = resolveSaveInProject(saveState, projectId, link.saveId);
      if (linked != null) return linked;
    }
    return null;
  }

  void setBlockLyric({
    required String sectionId,
    required String laneId,
    required String blockId,
    required int verseIndex,
    required String? text,
  }) {
    if (verseIndex < 0) return;
    _replaceLane(
      sectionId,
      laneId,
      (l) => l.copyWith(
        blocks: l.blocks.map((b) {
          if (b.id != blockId) return b;
          final list = [...b.lyrics];
          while (list.length <= verseIndex) {
            list.add('');
          }
          list[verseIndex] = text ?? '';
          while (list.isNotEmpty && list.last.isEmpty) {
            list.removeLast();
          }
          return b.copyWith(lyrics: list);
        }).toList(),
      ),
    );
  }

  void addSilentBlock({
    required String sectionId,
    required String laneId,
    required int startBar,
    required int spanBars,
    int verseCount = 1,
  }) {
    _replaceLane(
      sectionId,
      laneId,
      (l) => l.copyWith(
        blocks: [
          ...l.blocks,
          makeSilentBlock(
            startBar: startBar,
            spanBars: spanBars,
            verseCount: verseCount,
          ),
        ],
      ),
    );
  }

  void removeBlock({
    required String sectionId,
    required String laneId,
    required String blockId,
  }) {
    final section = state.sections.where((s) => s.id == sectionId).firstOrNull;
    final lane = section?.lanes.where((l) => l.id == laneId).firstOrNull;
    if (section == null ||
        lane == null ||
        !lane.blocks.any((b) => b.id == blockId)) {
      return;
    }
    if (lane.kind == SongLaneKind.melody) {
      final remaining = lane.copyWith(
        blocks: lane.blocks.where((b) => b.id != blockId).toList(),
      );
      final after = {
        for (final occurrence in melodyOccurrences(
          lane: remaining,
          sectionLengthBars: section.lengthBars,
        ))
          (occurrence.source.id, occurrence.repeatIndex): occurrence.startBar,
      };
      for (final occurrence in melodyOccurrences(
        lane: lane,
        sectionLengthBars: section.lengthBars,
      )) {
        if (occurrence.source.id != blockId &&
            occurrence.repeatIndex > 0 &&
            after[(occurrence.source.id, occurrence.repeatIndex)] !=
                occurrence.startBar) {
          return;
        }
      }
    }
    _replaceLane(
      sectionId,
      laneId,
      (l) =>
          l.copyWith(blocks: l.blocks.where((b) => b.id != blockId).toList()),
    );
  }

  // ── inserters (for undo of deletes) ──
  void insertSection(SongSection section, int index) {
    if (state.sections.any((candidate) => candidate.id == section.id) ||
        !hasUniqueGuitarStrumHarmonyAnchors(
          section,
          projectDefault: projectDefaultHarmonyInstrumentForSelectedProject,
        )) {
      return;
    }
    final list = [...state.sections];
    final i = index.clamp(0, list.length);
    list.insert(i, section);
    _set(
      state.copyWith(
        sections: [
          for (var k = 0; k < list.length; k++) list[k].copyWith(order: k),
        ],
      ),
    );
  }

  void insertLane({
    required String sectionId,
    required SongLane lane,
    required int index,
  }) {
    _replaceSection(sectionId, (s) {
      if (s.lanes.any((candidate) => candidate.id == lane.id)) return s;
      if (lane.kind == SongLaneKind.guitarStrum &&
          !hasUniqueGuitarStrumHarmonyAnchors(
            s.copyWith(lanes: [...s.lanes, lane]),
            projectDefault: projectDefaultHarmonyInstrumentForSelectedProject,
          )) {
        return s;
      }
      final list = [...s.lanes];
      final i = index.clamp(0, list.length);
      list.insert(i, lane);
      return s.copyWith(
        lanes: [
          for (var k = 0; k < list.length; k++) list[k].copyWith(order: k),
        ],
      );
    });
  }

  void insertBlock({
    required String sectionId,
    required String laneId,
    required SongBlock block,
  }) {
    final section = state.sections
        .where((item) => item.id == sectionId)
        .firstOrNull;
    if (section == null) return;
    _replaceLane(
      sectionId,
      laneId,
      (l) =>
          l.kind == SongLaneKind.melody &&
              (l.blocks.any((existing) => existing.id == block.id) ||
                  !isValidMelodyPlacement(
                    section: section,
                    lane: l,
                    candidate: block,
                    melodyBars: _melodyPlacementLimit(block.patternId),
                  ))
          ? l
          : l.copyWith(blocks: [...l.blocks, block]),
    );
  }

  String addDrumPattern({String name = 'Pattern'}) {
    final pattern = makeDrumPattern(name: name);
    _set(state.copyWith(drumPatterns: [...state.drumPatterns, pattern]));
    return pattern.id;
  }

  SongBlock _clearPatternContent(SongBlock block, SongLaneKind laneKind) {
    final fallback = block.embedded;
    return block.copyWith(
      clearPatternId: true,
      embedded: WriterBlockSnapshot(
        laneKind: laneKind,
        defaultLyrics:
            fallback is WriterBlockSnapshot && fallback.laneKind == laneKind
            ? fallback.defaultLyrics
            : block.lyrics,
      ),
    );
  }

  void updateDrumPattern(DrumPattern updated) {
    _set(
      state.copyWith(
        drumPatterns: state.drumPatterns
            .map((p) => p.id == updated.id ? updated : p)
            .toList(),
      ),
    );
  }

  void removeDrumPattern(String patternId) {
    final patterns = state.drumPatterns
        .where((p) => p.id != patternId)
        .toList();
    final sections = state.sections.map((s) {
      final lanes = s.lanes.map((l) {
        if (l.kind != SongLaneKind.drum) return l;
        final blocks = l.blocks
            .map(
              (b) => b.patternId == patternId
                  ? _clearPatternContent(b, SongLaneKind.drum)
                  : b,
            )
            .toList();
        return l.copyWith(blocks: blocks);
      }).toList();
      return s.copyWith(lanes: lanes);
    }).toList();
    _set(state.copyWith(drumPatterns: patterns, sections: sections));
  }

  void addDrumBlock({
    required String sectionId,
    required String laneId,
    required String patternId,
    required int startBar,
    required int spanBars,
  }) {
    _set(
      state.copyWith(
        sections: state.sections.map((s) {
          if (s.id != sectionId) return s;
          return s.copyWith(
            lanes: s.lanes.map((l) {
              if (l.id != laneId || l.kind != SongLaneKind.drum) return l;
              return l.copyWith(
                blocks: [
                  ...l.blocks,
                  makeDrumBlock(
                    patternId: patternId,
                    startBar: startBar,
                    spanBars: spanBars,
                  ),
                ],
              );
            }).toList(),
          );
        }).toList(),
      ),
    );
  }

  String addMelodyPattern({String name = 'Melody', int? lengthTicks}) {
    final pattern = makeMelodyPattern(
      name: name,
      lengthTicks: lengthTicks ?? state.config.measureTicks,
    );
    _set(state.copyWith(melodyPatterns: [...state.melodyPatterns, pattern]));
    return pattern.id;
  }

  void updateMelodyPattern(NotePattern updated) {
    saveMelodyPattern(updated);
  }

  /// Saves [variation] as a separate muted take of the selected Melody block.
  ///
  /// [variation]'s ID must still identify the source pattern. The entire
  /// last-note span must fit at the source bar. Returns false with a reason in
  /// [lastHarmonyMutationError] if the take cannot be saved.
  Future<bool> saveMelodyVariation({
    required String sectionId,
    required String laneId,
    required String blockId,
    required NotePattern variation,
  }) async {
    lastHarmonyMutationError = null;
    bool refuse(String reason) {
      lastHarmonyMutationError = reason;
      return false;
    }

    if (ref.read(writerProjectWriteFenceProvider)) {
      return refuse('Finish or recover the pending Writer save first.');
    }
    final projectId = ref.read(saveSystemProvider).selectedProjectId;
    final location = _blocksById(state)[blockId];
    if (projectId == null || location == null) {
      return refuse('The source melody is no longer available.');
    }
    final (section, lane, source) = location;
    final original = state.melodyPatterns
        .where((pattern) => pattern.id == variation.id)
        .firstOrNull;
    final saves = ref.read(saveSystemProvider.notifier);
    final link = saves.resolveWriterBlockLink(projectId, blockId);
    if (section.id != sectionId ||
        lane.id != laneId ||
        lane.kind != SongLaneKind.melody ||
        source.spanBars <= 0 ||
        source.patternId != variation.id ||
        original == null ||
        original.notes.isEmpty ||
        link == null ||
        link.sectionId != sectionId ||
        link.laneKind != SongLaneKind.melody ||
        link.saveId != source.saveId) {
      return refuse('Reopen the original melody before saving a variation.');
    }
    final canonical = saves.resolveSaveForProject(projectId, link.saveId);
    if (!isCanonicalMelodyForBlock(canonical?.snapshot, source) ||
        !_jsonEqual(
          canonical?.snapshot.toJson(),
          writerBlockSnapshotFor(state, lane, source)?.toJson(),
        )) {
      return refuse('The saved melody has changed. Reopen it and try again.');
    }
    if (!isValidSaveName(variation.name)) {
      return refuse('Enter a variation name of up to 80 characters.');
    }
    if (variation.notes.isEmpty) {
      return refuse('Add notes before saving a variation.');
    }
    // Check the actual note ends before melodyBarCount can clamp them.
    final measureTicks = state.config.measureTicks;
    final maxTicks = melodyMaxBars * measureTicks;
    if (variation.lengthTicks <= 0 || variation.lengthTicks > maxTicks) {
      return refuse('The variation must fit within $melodyMaxBars bars.');
    }
    final noteIds = <String>{};
    for (final note in variation.notes) {
      if (note.id.isEmpty ||
          !noteIds.add(note.id) ||
          note.midiNote < 0 ||
          note.midiNote > 127 ||
          note.startTick < 0 ||
          note.durationTicks <= 0) {
        return refuse('The variation contains an invalid note.');
      }
      if (note.durationTicks > maxTicks - note.startTick) {
        return refuse('The variation must fit within $melodyMaxBars bars.');
      }
    }
    final pattern = quantizeMelodyPatternLength(variation, measureTicks)
        .copyWith(
          id: generateId(),
          name: variation.name.trim(),
          notes: List.unmodifiable(variation.notes),
          highlightedNotes: List.unmodifiable(variation.highlightedNotes),
        );
    final copyId = generateId();
    final copy = lane.copyWith(
      id: copyId,
      trackId: copyId,
      order: section.lanes.length,
      label: pattern.name,
      repeat: 1,
      muted: true,
      blocks: const [],
    );
    final block = makePatternBlock(
      patternId: pattern.id,
      startBar: source.startBar,
      spanBars: pattern.lengthTicks ~/ measureTicks,
    );
    if (!isValidMelodyPlacement(
      section: section,
      lane: copy,
      candidate: block,
      melodyBars: melodyPlacementBarLimit(pattern, measureTicks),
    )) {
      return refuse('The full variation does not fit in this section.');
    }

    final performances = {...state.melodyPerformancesByPatternId};
    final performance = performances[original.id];
    if (performance != null) {
      // A retuned string could match a changed pitch. Require the position
      // to play both the old and new note under the current configuration.
      final fretboard = ref.read(fretboardProvider);
      final valid = reconcileFretboardPositions(
        pattern: original,
        positions: performance.fretboardPositionsByNoteId,
        state: fretboard,
      );
      performances[pattern.id] = performance.copyWith(
        fretboardPositionsByNoteId: reconcileFretboardPositions(
          pattern: pattern,
          positions: valid,
          state: fretboard,
        ),
      );
    }
    final updated = section.copyWith(
      lanes: [
        ...section.lanes,
        copy.copyWith(blocks: [block]),
      ],
    );
    final next = state.copyWith(
      sections: [
        for (final item in state.sections)
          if (item.id == sectionId) updated else item,
      ],
      melodyPatterns: [...state.melodyPatterns, pattern],
      melodyPerformancesByPatternId: performances,
    );
    return _commitMelodyVariation(projectId, next);
  }

  /// Stages the new lane and its canonical Save together. Unlike ordinary
  /// live edits, a rejected save must not leave a duplicate on retry.
  Future<bool> _commitMelodyVariation(
    String projectId,
    SongwriterProjectSnapshot next,
  ) async {
    final saves = ref.read(saveSystemProvider.notifier);
    final prepared = _prepareWriterStructure(
      projectId,
      state,
      _withTracks(next),
    );
    if (prepared == null) {
      lastHarmonyMutationError ??=
          saves.lastMutationError ?? 'Could not prepare the variation.';
      return false;
    }
    final sync = ref.read(writerSaveSyncProvider.notifier);
    final sessions = ref.read(songwriterSessionsProvider.notifier);
    final bindings = ref.read(writerSaveBindingProvider.notifier);
    final drafts = {...sessions.state, projectId: prepared.project};
    final fence = ref.read(writerProjectWriteFenceProvider.notifier);
    fence.state = true;
    sessions.pauseProjectWrites();
    bindings.pauseProjectWrites();
    try {
      await sync.commitWriterTransactionAfterPersist(
        projectId: projectId,
        saveSystemState: prepared.saveSystem,
        writerDrafts: drafts,
        writerBindings: {
          for (final entry in bindings.state.entries)
            entry.key: entry.value.toJson(),
        },
        commitMemory: () {
          sessions.commitState(drafts);
          saves.publishPreparedWriterProjectSwitch(prepared.saveSystem);
          sessions.resumeProjectWrites(persistCurrent: false);
          bindings.resumeProjectWrites(persistCurrent: false);
          fence.state = false;
          _applyState(prepared.project, persistDraft: false);
        },
      );
      lastHarmonyMutationError = null;
      return true;
    } on StateError {
      if (sync.state) {
        // An accepted journal owns recovery. Do not let a retry overwrite it.
        lastHarmonyMutationError =
            'Restart the app to recover the pending Writer save.';
      } else {
        lastHarmonyMutationError = 'Could not save the variation. Try again.';
      }
      return false;
    } on PlatformException {
      lastHarmonyMutationError =
          'Could not write the variation to device storage.';
      return false;
    } finally {
      if (fence.state && !sync.state) {
        fence.state = false;
        sessions.resumeProjectWrites();
        bindings.resumeProjectWrites();
      }
    }
  }

  /// Saves a Piano Roll melody edit, normalizing its stored length to whole
  /// bars and, for a pattern's first authored save, expanding its eligible
  /// one-bar placements to the melody's full bar duration when that complete
  /// placement fits the section and lane.
  ///
  /// A first authored save is an empty pattern that gains its first notes. The
  /// expansion rule belongs here rather than in one editor route so authoring
  /// from a tile, Edit performance, or the initial creation editor behaves the
  /// same. Later saves never resize existing placements.
  void saveMelodyPattern(
    NotePattern updated, {
    ({String sectionId, String laneId, String blockId})? initialPlacement,
  }) {
    final measureTicks = state.config.measureTicks;
    final normalized = quantizeMelodyPatternLength(updated, measureTicks);
    final previous = state.melodyPatterns
        .where((pattern) => pattern.id == normalized.id)
        .firstOrNull;
    final firstAuthoredSave =
        (previous?.notes.isEmpty ?? true) && normalized.notes.isNotEmpty;
    final existing = state.melodyPerformancesByPatternId[normalized.id];
    final performances = {...state.melodyPerformancesByPatternId};
    if (existing != null) {
      performances[normalized.id] = existing.copyWith(
        fretboardPositionsByNoteId: reconcileFretboardPositions(
          pattern: normalized,
          positions: existing.fretboardPositionsByNoteId,
          state: ref.read(fretboardProvider),
        ),
      );
    }
    var sections = state.sections;
    if (firstAuthoredSave) {
      List<SongSection> expand({
        required String sectionId,
        required String laneId,
        required String blockId,
      }) {
        final section = sections
            .where((candidate) => candidate.id == sectionId)
            .firstOrNull;
        final lane = section?.lanes
            .where(
              (candidate) =>
                  candidate.id == laneId &&
                  candidate.kind == SongLaneKind.melody,
            )
            .firstOrNull;
        final block = lane?.blocks
            .where(
              (candidate) =>
                  candidate.id == blockId &&
                  candidate.patternId == normalized.id,
            )
            .firstOrNull;
        if (section == null || lane == null || block == null) return sections;
        final desiredSpan = melodyBarCount(normalized, measureTicks);
        if (block.spanBars != 1 || desiredSpan <= block.spanBars) {
          return sections;
        }
        final expanded = block.copyWith(spanBars: desiredSpan);
        if (!isValidBlockPlacement(
          section: section,
          lane: lane,
          candidate: expanded,
          melodyBars: desiredSpan,
        )) {
          return sections;
        }
        return [
          for (final currentSection in sections)
            if (currentSection.id != section.id)
              currentSection
            else
              currentSection.copyWith(
                lanes: [
                  for (final currentLane in currentSection.lanes)
                    if (currentLane.id != lane.id)
                      currentLane
                    else
                      currentLane.copyWith(
                        blocks: [
                          for (final currentBlock in currentLane.blocks)
                            if (currentBlock.id == block.id)
                              expanded
                            else
                              currentBlock,
                        ],
                      ),
                ],
              ),
        ];
      }

      if (initialPlacement != null) {
        sections = expand(
          sectionId: initialPlacement.sectionId,
          laneId: initialPlacement.laneId,
          blockId: initialPlacement.blockId,
        );
      } else {
        final targets = [
          for (final section in sections)
            for (final lane in section.lanes)
              if (lane.kind == SongLaneKind.melody)
                for (final block in lane.blocks)
                  if (block.patternId == normalized.id && block.spanBars == 1)
                    (sectionId: section.id, laneId: lane.id, blockId: block.id),
        ];
        for (final target in targets) {
          sections = expand(
            sectionId: target.sectionId,
            laneId: target.laneId,
            blockId: target.blockId,
          );
        }
      }
    }
    _set(
      state.copyWith(
        sections: sections,
        melodyPatterns: state.melodyPatterns
            .map(
              (pattern) => pattern.id == normalized.id ? normalized : pattern,
            )
            .toList(),
        melodyPerformancesByPatternId: performances,
      ),
    );
  }

  /// Sets the saved Piano/Fretboard target for [patternId]. Every note must be
  /// playable on the target under the currently selected instrument config.
  bool setMelodyPerformanceInstrument({
    required String patternId,
    required HarmonyLaneInstrument instrument,
  }) {
    final pattern = state.melodyPatterns
        .where((candidate) => candidate.id == patternId)
        .firstOrNull;
    if (pattern == null ||
        !canOpenOnInstrument(
          pattern: pattern,
          instrument: instrument,
          pianoRange: ref.read(pianoProvider).currentRange,
          fretboard: ref.read(fretboardProvider),
        )) {
      return false;
    }
    final previous = state.melodyPerformancesByPatternId[patternId];
    final fretboard = ref.read(fretboardProvider);
    final positions = instrument == HarmonyLaneInstrument.fretboard
        ? reconcileFretboardPositions(
            pattern: pattern,
            positions: previous?.fretboardPositionsByNoteId ?? const {},
            state: fretboard,
          )
        : const <String, FretboardNotePosition>{};
    _set(
      state.copyWith(
        melodyPerformancesByPatternId: {
          ...state.melodyPerformancesByPatternId,
          patternId: WriterMelodyPerformance(
            instrument: instrument,
            fretboardPositionsByNoteId: positions,
          ),
        },
      ),
    );
    return true;
  }

  /// Assigns one valid physical fret position to a pattern note.
  bool setMelodyNoteFretboardPosition({
    required String patternId,
    required String noteId,
    required FretboardNotePosition position,
  }) {
    final pattern = state.melodyPatterns
        .where((candidate) => candidate.id == patternId)
        .firstOrNull;
    final performance = state.melodyPerformancesByPatternId[patternId];
    final note = pattern?.notes
        .where((candidate) => candidate.id == noteId)
        .firstOrNull;
    final fretboard = ref.read(fretboardProvider);
    if (performance?.instrument != HarmonyLaneInstrument.fretboard ||
        note == null ||
        !isValidFretboardNotePosition(
          midiNote: note.midiNote,
          position: position,
          state: fretboard,
        )) {
      return false;
    }
    _set(
      state.copyWith(
        melodyPerformancesByPatternId: {
          ...state.melodyPerformancesByPatternId,
          patternId: performance!.copyWith(
            fretboardPositionsByNoteId: {
              ...performance.fretboardPositionsByNoteId,
              noteId: position,
            },
          ),
        },
      ),
    );
    return true;
  }

  void removeMelodyPattern(String patternId) {
    final sections = state.sections.map((section) {
      final lanes = section.lanes.map((lane) {
        if (lane.kind != SongLaneKind.melody) return lane;
        return lane.copyWith(
          blocks: lane.blocks
              .map(
                (block) => block.patternId == patternId
                    ? _clearPatternContent(block, SongLaneKind.melody)
                    : block,
              )
              .toList(),
        );
      }).toList();
      return section.copyWith(lanes: lanes);
    }).toList();
    _set(
      state.copyWith(
        melodyPatterns: state.melodyPatterns
            .where((pattern) => pattern.id != patternId)
            .toList(),
        melodyPerformancesByPatternId: {
          for (final entry in state.melodyPerformancesByPatternId.entries)
            if (entry.key != patternId) entry.key: entry.value,
        },
        sections: sections,
      ),
    );
  }

  void addMelodyBlock({
    required String sectionId,
    required String laneId,
    required String patternId,
    required int startBar,
    required int spanBars,
  }) => _addPatternBlock(
    kind: SongLaneKind.melody,
    sectionId: sectionId,
    laneId: laneId,
    patternId: patternId,
    startBar: startBar,
    spanBars: spanBars,
  );

  /// Creates a linked placement, shortening it to the largest valid span.
  bool repeatMelodyBlock({
    required String sectionId,
    required String laneId,
    required String blockId,
    required int startBar,
  }) {
    final section = state.sections
        .where((item) => item.id == sectionId)
        .firstOrNull;
    final lane = section?.lanes
        .where((item) => item.id == laneId && item.kind == SongLaneKind.melody)
        .firstOrNull;
    final source = lane?.blocks.where((item) => item.id == blockId).firstOrNull;
    bool hasCanonicalSave() {
      final saveState = ref.read(saveSystemProvider);
      final projectId = saveState.selectedProjectId;
      final saveId = source?.saveId;
      if (projectId == null || saveId == null || source == null) return false;
      final entry = resolveSaveInProject(saveState, projectId, saveId);
      return isCanonicalMelodyForBlock(entry?.snapshot, source);
    }

    if (section == null ||
        lane == null ||
        source == null ||
        source.spanBars <= 0 ||
        source.patternId == null ||
        !hasCanonicalSave() ||
        !state.melodyPatterns.any(
          (pattern) => pattern.id == source.patternId,
        )) {
      return false;
    }
    final id = generateId();
    final melodyBars = _melodyPlacementLimit(source.patternId);
    for (var span = source.spanBars; span > 0; span--) {
      final candidate = SongBlock(
        id: id,
        startBar: startBar,
        spanBars: span,
        saveId: source.saveId,
        embedded: source.embedded,
        chordSymbol: source.chordSymbol,
        chordQuality: source.chordQuality,
        chordRootPc: source.chordRootPc,
        chordNotes: source.chordNotes,
        romanNumeral: source.romanNumeral,
        patternId: source.patternId,
        audioClipId: source.audioClipId,
        lyrics: source.lyrics,
        isSilent: source.isSilent,
      );
      if (!isValidMelodyPlacement(
        section: section,
        lane: lane,
        candidate: candidate,
        melodyBars: melodyBars,
      )) {
        continue;
      }
      _replaceLane(sectionId, laneId, (currentLane) {
        final currentSection = state.sections
            .where((item) => item.id == sectionId)
            .firstOrNull;
        if (currentSection == null ||
            currentLane.kind != SongLaneKind.melody ||
            !currentLane.blocks.any((item) => identical(item, source)) ||
            !hasCanonicalSave() ||
            !state.melodyPatterns.any(
              (pattern) => pattern.id == source.patternId,
            ) ||
            !isValidMelodyPlacement(
              section: currentSection,
              lane: currentLane,
              candidate: candidate,
              melodyBars: melodyBars,
            )) {
          return currentLane;
        }
        return currentLane.copyWith(blocks: [...currentLane.blocks, candidate]);
      });
      final committedSection = state.sections
          .where((item) => item.id == sectionId)
          .firstOrNull;
      final committedLane = committedSection?.lanes
          .where((item) => item.id == laneId)
          .firstOrNull;
      return committedLane?.blocks.any(
            (item) =>
                item.id == candidate.id &&
                item.saveId == candidate.saveId &&
                item.patternId == candidate.patternId,
          ) ??
          false;
    }
    return false;
  }

  /// Adds a rhythm no track plays yet, with a stroke on every beat, and returns
  /// its id. Without a [name] it takes the next free `Rhythm 2`.
  String addGuitarStrumPattern({String? name, int? lengthTicks}) {
    final pattern = makeGuitarStrumPattern(
      name: name ?? newRhythmName(state.guitarStrumPatterns),
      lengthTicks: lengthTicks ?? state.config.measureTicks,
      beatTicks: state.config.ticksPerBeat,
    );
    _set(
      state.copyWith(
        guitarStrumPatterns: [...state.guitarStrumPatterns, pattern],
      ),
    );
    return pattern.id;
  }

  void updateGuitarStrumPattern(GuitarStrumPattern updated) {
    _set(
      state.copyWith(
        guitarStrumPatterns: state.guitarStrumPatterns
            .map((pattern) => pattern.id == updated.id ? updated : pattern)
            .toList(),
      ),
    );
  }

  void removeGuitarStrumPattern(String patternId) {
    final sections = state.sections.map((section) {
      final lanes = section.lanes.map((lane) {
        if (lane.kind != SongLaneKind.guitarStrum) return lane;
        return lane.copyWith(
          blocks: lane.blocks
              .map(
                (block) => block.patternId == patternId
                    ? _clearPatternContent(block, SongLaneKind.guitarStrum)
                    : block,
              )
              .toList(),
        );
      }).toList();
      return section.copyWith(lanes: lanes);
    }).toList();
    _set(
      state.copyWith(
        guitarStrumPatterns: state.guitarStrumPatterns
            .where((pattern) => pattern.id != patternId)
            .toList(),
        sections: sections,
      ),
    );
  }

  void addGuitarStrumBlock({
    required String sectionId,
    required String laneId,
    required String patternId,
    required int startBar,
    required int spanBars,
  }) => _addPatternBlock(
    kind: SongLaneKind.guitarStrum,
    sectionId: sectionId,
    laneId: laneId,
    patternId: patternId,
    startBar: startBar,
    spanBars: spanBars,
  );

  void _addPatternBlock({
    required SongLaneKind kind,
    required String sectionId,
    required String laneId,
    required String patternId,
    required int startBar,
    required int spanBars,
  }) {
    final section = state.sections
        .where((candidate) => candidate.id == sectionId)
        .firstOrNull;
    if (section == null) return;
    _replaceLane(sectionId, laneId, (lane) {
      if (lane.kind != kind) return lane;
      final block = makePatternBlock(
        patternId: patternId,
        startBar: startBar,
        spanBars: spanBars,
      );
      if (!isValidBlockPlacement(
        section: section,
        lane: lane,
        candidate: block,
        melodyBars: _melodyPlacementLimit(patternId),
      )) {
        return lane;
      }
      return lane.copyWith(blocks: [...lane.blocks, block]);
    });
  }

  // ── audio assets ──
  /// Adds (or replaces by id) an [AudioAsset] in the project. Recording/import
  /// calls this before [addAudioClip] so the clip's asset resolves.
  void addAudioAsset(AudioAsset asset) {
    final assets = [
      for (final a in state.audioAssets)
        if (a.id != asset.id) a,
      asset,
    ];
    _set(state.copyWith(audioAssets: assets));
  }

  // ── audio clips ──
  String addAudioClip({
    required String assetId,
    required int durationMs,
    AudioFitMode fitMode = AudioFitMode.loop,
  }) {
    final clip = makeAudioClip(
      assetId: assetId,
      durationMs: durationMs,
      fitMode: fitMode,
    );
    _set(state.copyWith(audioClips: [...state.audioClips, clip]));
    return clip.id;
  }

  void updateAudioClip(AudioClip updated) {
    _set(
      state.copyWith(
        audioClips: state.audioClips
            .map((c) => c.id == updated.id ? updated : c)
            .toList(),
      ),
    );
  }

  void setClipFitMode({required String clipId, required AudioFitMode fitMode}) {
    final clip = state.audioClips.where((c) => c.id == clipId).firstOrNull;
    if (clip == null) return;
    updateAudioClip(clip.copyWith(fitMode: fitMode));
  }

  void setClipTrim({
    required String clipId,
    required int trimStartMs,
    required int trimEndMs,
  }) {
    final clip = state.audioClips.where((c) => c.id == clipId).firstOrNull;
    if (clip == null) return;
    updateAudioClip(
      clip.copyWith(
        trimStartMs: trimStartMs < 0 ? 0 : trimStartMs,
        trimEndMs: trimEndMs < trimStartMs ? trimStartMs : trimEndMs,
      ),
    );
  }

  /// Attaches [stretchedAsset] to [clipId] as its derived stretch and removes
  /// [removeAssetId] only when no live clip or retained snapshot references it.
  /// Returns false without changing state when the clip no longer exists
  /// (removed while the render was in flight) — the caller then owns cleaning
  /// up the now-orphaned [stretchedAsset] file.
  bool setClipStretchedAsset({
    required String clipId,
    required AudioAsset stretchedAsset,
    String? removeAssetId,
  }) {
    final clip = state.audioClips.where((c) => c.id == clipId).firstOrNull;
    if (clip == null) return false;
    final stillUsedByLiveClip =
        removeAssetId != null &&
        state.audioClips.any(
          (candidate) =>
              candidate.id != clipId &&
              candidate.stretchedAssetId == removeAssetId,
        );
    final retainedAssetIds = _assetIdsInRetainedSnapshots();
    final assets = [
      for (final a in state.audioAssets)
        if (a.id != removeAssetId ||
            stillUsedByLiveClip ||
            retainedAssetIds.contains(a.id))
          a,
      if (!state.audioAssets.any((asset) => asset.id == stretchedAsset.id))
        stretchedAsset,
    ];
    final clips = state.audioClips
        .map(
          (c) => c.id == clipId
              ? c.copyWith(stretchedAssetId: stretchedAsset.id)
              : c,
        )
        .toList();
    // Stretch output is derived from the user's trim/placement/tempo edit.
    // Publishing the completed render must not create a second undo step or
    // clear a redo branch after the user edit has already been recorded.
    _history.restore(() {
      _set(state.copyWith(audioAssets: assets, audioClips: clips));
    });
    return true;
  }

  // ── chord segments ──
  String addChordSegment({
    required String clipId,
    required int startTick,
    required int spanTicks,
    String? chordSymbol,
    String? chordQuality,
    int? chordRootPc,
    List<String> chordNotes = const [],
    String? romanNumeral,
    String? saveId,
  }) {
    final clip = state.audioClips.where((c) => c.id == clipId).firstOrNull;
    if (clip == null) return '';
    final seg = ChordSegment(
      id: generateId(),
      startTick: startTick,
      spanTicks: spanTicks,
      chordSymbol: chordSymbol,
      chordQuality: chordQuality,
      chordRootPc: chordRootPc,
      chordNotes: chordNotes,
      romanNumeral: romanNumeral,
      saveId: saveId,
    );
    updateAudioClip(clip.copyWith(segments: [...clip.segments, seg]));
    return seg.id;
  }

  void removeChordSegment({required String clipId, required String segmentId}) {
    final clip = state.audioClips.where((c) => c.id == clipId).firstOrNull;
    if (clip == null) return;
    updateAudioClip(
      clip.copyWith(
        segments: clip.segments.where((s) => s.id != segmentId).toList(),
      ),
    );
  }

  void clampClipSegments({
    required String clipId,
    required int spanTotalTicks,
  }) {
    final clip = state.audioClips.where((c) => c.id == clipId).firstOrNull;
    if (clip == null) return;
    updateAudioClip(
      clip.copyWith(segments: clampedSegments(clip.segments, spanTotalTicks)),
    );
  }

  void addAudioBlock({
    required String sectionId,
    required String laneId,
    required String audioClipId,
    required int startBar,
    required int spanBars,
  }) {
    _replaceLane(sectionId, laneId, (l) {
      if (l.kind != SongLaneKind.audio) return l;
      final candidate = makeAudioBlock(
        audioClipId: audioClipId,
        startBar: startBar,
        spanBars: spanBars,
      );
      if (blocksOverlap(l.blocks, candidate)) return l;
      return l.copyWith(blocks: [...l.blocks, candidate]);
    });
  }

  /// Removes an audio block. Clips and asset metadata stay alive while another
  /// live block, clip, or retained Save System snapshot references them.
  void removeAudioBlock({
    required String sectionId,
    required String laneId,
    required String blockId,
  }) {
    runHistoryGroup(
      () => _removeAudioBlock(
        sectionId: sectionId,
        laneId: laneId,
        blockId: blockId,
      ),
    );
  }

  void _removeAudioBlock({
    required String sectionId,
    required String laneId,
    required String blockId,
  }) {
    final section = state.sections
        .where((candidate) => candidate.id == sectionId)
        .firstOrNull;
    final lane = section?.lanes
        .where((candidate) => candidate.id == laneId)
        .firstOrNull;
    final removedBlock = lane?.blocks
        .where((block) => block.id == blockId)
        .firstOrNull;
    final clipId = removedBlock?.audioClipId;
    final removedClip = clipId == null
        ? null
        : state.audioClips.where((c) => c.id == clipId).firstOrNull;
    final sections = state.sections.map((candidateSection) {
      if (candidateSection.id != sectionId) return candidateSection;
      return candidateSection.copyWith(
        lanes: candidateSection.lanes.map((candidateLane) {
          if (candidateLane.id != laneId) return candidateLane;
          return candidateLane.copyWith(
            blocks: candidateLane.blocks
                .where((block) => block.id != blockId)
                .toList(),
          );
        }).toList(),
      );
    }).toList();
    final liveClipIds = {
      for (final section in sections)
        for (final lane in section.lanes)
          for (final block in lane.blocks)
            if (block.audioClipId != null) block.audioClipId!,
    };
    final clips = state.audioClips
        .where((clip) => clip.id != clipId || liveClipIds.contains(clip.id))
        .toList();
    final liveAssetIds = <String>{
      for (final clip in clips) clip.assetId,
      for (final clip in clips)
        if (clip.stretchedAssetId != null) clip.stretchedAssetId!,
    };
    final removedAssetIds = <String>{
      if (removedClip != null) removedClip.assetId,
      if (removedClip?.stretchedAssetId != null) removedClip!.stretchedAssetId!,
    }..removeAll(liveAssetIds);
    final retainedAssetIds = _assetIdsInRetainedSnapshots()
      ..addAll(_assetIdsInProjectSnapshot(state));
    final assets = state.audioAssets
        .where(
          (asset) =>
              !removedAssetIds.contains(asset.id) ||
              retainedAssetIds.contains(asset.id),
        )
        .toList();
    _set(
      state.copyWith(
        sections: sections,
        audioClips: clips,
        audioAssets: assets,
      ),
    );
  }

  Set<String> _assetIdsInRetainedSnapshots() {
    final ids = <String>{};
    void include(InstrumentSnapshot snapshot) {
      if (snapshot is WriterBlockSnapshot) {
        if (snapshot.audioAsset != null) ids.add(snapshot.audioAsset!.id);
        if (snapshot.stretchedAudioAsset != null) {
          ids.add(snapshot.stretchedAudioAsset!.id);
        }
      } else if (snapshot is SongwriterProjectSnapshot) {
        ids.addAll(snapshot.audioAssets.map((asset) => asset.id));
        for (final clip in snapshot.audioClips) {
          ids.add(clip.assetId);
          if (clip.stretchedAssetId != null) ids.add(clip.stretchedAssetId!);
        }
      }
    }

    for (final save in ref.read(saveSystemProvider).saves) {
      include(save.snapshot);
    }
    for (final snapshot in _history.retainedSnapshots) {
      include(snapshot);
    }
    return ids;
  }

  Set<String> _assetIdsInProjectSnapshot(SongwriterProjectSnapshot snapshot) =>
      {
        ...snapshot.audioAssets.map((asset) => asset.id),
        for (final clip in snapshot.audioClips) ...[
          clip.assetId,
          if (clip.stretchedAssetId != null) clip.stretchedAssetId!,
        ],
      };

  /// Replace the source audio block+clip with one clip+block per slice on
  /// consecutive bars. Each new clip shares the source assetId with the slice's
  /// trim region; fit defaults to stretch (timing correction). Skips a bar
  /// already occupied by another block. Returns the new clip ids in placement
  /// order so callers can kick the stretch render for each placed clip.
  List<String> scatterSlices({
    required String sectionId,
    required String laneId,
    required String sourceBlockId,
    required List<PlacedSlice> slices,
    AudioFitMode fitMode = AudioFitMode.stretch,
  }) => runHistoryGroup(
    () => _scatterSlices(
      sectionId: sectionId,
      laneId: laneId,
      sourceBlockId: sourceBlockId,
      slices: slices,
      fitMode: fitMode,
    ),
  );

  List<String> _scatterSlices({
    required String sectionId,
    required String laneId,
    required String sourceBlockId,
    required List<PlacedSlice> slices,
    required AudioFitMode fitMode,
  }) {
    final lane = state.sections
        .where((s) => s.id == sectionId)
        .expand((s) => s.lanes)
        .where((l) => l.id == laneId)
        .firstOrNull;
    final source = lane?.blocks.where((b) => b.id == sourceBlockId).firstOrNull;
    final clipId = source?.audioClipId;
    final assetId = clipId == null
        ? null
        : state.audioClips.where((c) => c.id == clipId).firstOrNull?.assetId;
    if (lane == null || source == null || assetId == null) return const [];

    // Bars occupied by OTHER blocks (the source's own bars are free to reuse).
    final occupied = <int>{
      for (final b in lane.blocks)
        if (b.id != sourceBlockId)
          for (var i = b.startBar; i < b.endBar; i++) i,
    };

    // Slices that fit (stop at the first bar blocked by another block).
    final accepted = <PlacedSlice>[];
    for (final s in slices) {
      if (occupied.contains(s.bar)) break; // stop at the first blocked bar
      accepted.add(s);
    }
    if (accepted.isEmpty) return const [];

    // Phase 1 — add every slice clip FIRST. They reference the shared assetId,
    // so the source removal below cannot reclaim (delete) the asset file.
    final newClipIds = <String>[];
    for (final s in accepted) {
      final newClipId = addAudioClip(
        assetId: assetId,
        durationMs: s.trimEndMs - s.trimStartMs,
      );
      setClipTrim(
        clipId: newClipId,
        trimStartMs: s.trimStartMs,
        trimEndMs: s.trimEndMs,
      );
      setClipFitMode(clipId: newClipId, fitMode: fitMode);
      newClipIds.add(newClipId);
    }

    // Phase 2 — remove the source block now that its asset is safe. This frees
    // the source's bars so a slice can reuse them without an overlap rejection.
    removeAudioBlock(
      sectionId: sectionId,
      laneId: laneId,
      blockId: sourceBlockId,
    );

    // Phase 3 — place one 1-bar block per accepted slice.
    for (var i = 0; i < accepted.length; i++) {
      addAudioBlock(
        sectionId: sectionId,
        laneId: laneId,
        audioClipId: newClipIds[i],
        startBar: accepted[i].bar,
        spanBars: 1,
      );
    }
    return newClipIds;
  }

  /// Whole-bar limit of the melody referenced by [patternId], or null when the
  /// block is not a resolvable melody (non-melody lanes keep their old rules).
  int? _melodyPlacementLimit(String? patternId) {
    if (patternId == null) return null;
    final pattern = state.melodyPatterns
        .where((candidate) => candidate.id == patternId)
        .firstOrNull;
    if (pattern == null) return null;
    return melodyPlacementBarLimit(pattern, state.config.measureTicks);
  }

  /// Move/resize a block. Rejects (no-op) if it falls outside the section or
  /// overlaps another block in the same lane.
  void setBlockPlacement({
    required String sectionId,
    required String laneId,
    required String blockId,
    required int startBar,
    required int spanBars,
  }) {
    final section = state.sections
        .where((candidate) => candidate.id == sectionId)
        .firstOrNull;
    final lane = section?.lanes
        .where((candidate) => candidate.id == laneId)
        .firstOrNull;
    if (section == null || lane == null) return;
    final current = lane.blocks
        .where((block) => block.id == blockId)
        .firstOrNull;
    if (current == null) return;
    final moved = current.copyWith(startBar: startBar, spanBars: spanBars);
    if (!isValidBlockPlacement(
      section: section,
      lane: lane,
      candidate: moved,
      melodyBars: _melodyPlacementLimit(current.patternId),
    )) {
      return;
    }
    _replaceLane(
      sectionId,
      laneId,
      (currentLane) => currentLane.copyWith(
        blocks: currentLane.blocks
            .map((block) => block.id == blockId ? moved : block)
            .toList(),
      ),
    );
  }

  /// Make Unique: detach a block from its live save by embedding a snapshot.
  bool makeBlockUnique({
    required String sectionId,
    required String laneId,
    required String blockId,
    InstrumentSnapshot? snapshot,
    String? saveName,
  }) {
    final section = state.sections
        .where((candidate) => candidate.id == sectionId)
        .firstOrNull;
    final lane = section?.lanes
        .where((candidate) => candidate.id == laneId)
        .firstOrNull;
    final block = lane?.blocks
        .where((candidate) => candidate.id == blockId)
        .firstOrNull;
    if (section == null || lane == null || block == null) return false;

    if (lane.kind == SongLaneKind.melody &&
        block.saveId != null &&
        !isCanonicalMelodyForBlock(
          canonicalSaveForBlock(blockId)?.snapshot,
          block,
        )) {
      return false;
    }

    snapshot ??= canonicalSaveForBlock(blockId)?.snapshot;
    snapshot ??= _contentSnapshot(state, lane, block) ?? block.embedded;
    if (snapshot == null) return false;

    var project = state;
    var uniqueSnapshot = snapshot;
    var patternId = block.patternId;
    var audioClipId = block.audioClipId;
    if (snapshot is WriterBlockSnapshot) {
      if (snapshot.drumPattern case final pattern?) {
        final cloned = pattern.copyWith(id: generateId());
        project = project.copyWith(
          drumPatterns: [...project.drumPatterns, cloned],
        );
        patternId = cloned.id;
        uniqueSnapshot = _copyWriterBlockSnapshot(
          snapshot,
          drumPattern: cloned,
        );
      } else if (snapshot.melodyPattern case final pattern?) {
        final cloned = pattern.copyWith(id: generateId());
        final melodyPerformances = {...project.melodyPerformancesByPatternId};
        if (snapshot.melodyPerformance case final performance?) {
          melodyPerformances[cloned.id] = performance;
        }
        project = project.copyWith(
          melodyPatterns: [...project.melodyPatterns, cloned],
          melodyPerformancesByPatternId: melodyPerformances,
        );
        patternId = cloned.id;
        uniqueSnapshot = _copyWriterBlockSnapshot(
          snapshot,
          melodyPattern: cloned,
        );
      } else if (snapshot.guitarStrumPattern case final pattern?) {
        final cloned = pattern.copyWith(id: generateId());
        project = project.copyWith(
          guitarStrumPatterns: [...project.guitarStrumPatterns, cloned],
        );
        patternId = cloned.id;
        uniqueSnapshot = _copyWriterBlockSnapshot(
          snapshot,
          guitarStrumPattern: cloned,
        );
      } else if (snapshot.audioClip case final clip?) {
        final cloned = AudioClip(
          id: generateId(),
          assetId: clip.assetId,
          trimStartMs: clip.trimStartMs,
          trimEndMs: clip.trimEndMs,
          fitMode: clip.fitMode,
          stretchedAssetId: clip.stretchedAssetId,
          segments: clip.segments,
        );
        project = project.copyWith(audioClips: [...project.audioClips, cloned]);
        audioClipId = cloned.id;
        uniqueSnapshot = _copyWriterBlockSnapshot(snapshot, audioClip: cloned);
      }
    }

    final sections = project.sections.map((candidateSection) {
      if (candidateSection.id != sectionId) return candidateSection;
      return candidateSection.copyWith(
        lanes: candidateSection.lanes.map((candidateLane) {
          if (candidateLane.id != laneId) return candidateLane;
          return candidateLane.copyWith(
            blocks: candidateLane.blocks.map((candidateBlock) {
              if (candidateBlock.id != blockId) return candidateBlock;
              return candidateBlock.copyWith(
                clearSaveId: true,
                embedded: uniqueSnapshot,
                patternId: patternId,
                clearPatternId: patternId == null,
                audioClipId: audioClipId,
                clearAudioClipId: audioClipId == null,
              );
            }).toList(),
          );
        }).toList(),
      );
    }).toList();
    _set(
      project.copyWith(sections: sections),
      saveNames: {
        if (saveName != null && saveName.trim().isNotEmpty) blockId: saveName,
      },
    );
    return true;
  }

  void relinkBlock({
    required String sectionId,
    required String laneId,
    required String blockId,
    required String saveId,
  }) {
    final projectId = ref.read(saveSystemProvider).selectedProjectId;
    if (projectId != null &&
        resolveSaveInProject(ref.read(saveSystemProvider), projectId, saveId) ==
            null) {
      return;
    }
    _replaceLane(
      sectionId,
      laneId,
      (l) => l.copyWith(
        blocks: l.blocks
            .map(
              (b) => b.id == blockId
                  ? b.copyWith(saveId: saveId, clearEmbedded: true)
                  : b,
            )
            .toList(),
      ),
    );
  }

  WriterBlockSnapshot _copyWriterBlockSnapshot(
    WriterBlockSnapshot snapshot, {
    DrumPattern? drumPattern,
    NotePattern? melodyPattern,
    WriterMelodyPerformance? melodyPerformance,
    GuitarStrumPattern? guitarStrumPattern,
    AudioClip? audioClip,
    List<String>? defaultLyrics,
  }) => WriterBlockSnapshot(
    laneKind: snapshot.laneKind,
    isSilent: snapshot.isSilent,
    chordSymbol: snapshot.chordSymbol,
    chordQuality: snapshot.chordQuality,
    chordRootPc: snapshot.chordRootPc,
    chordNotes: snapshot.chordNotes,
    romanNumeral: snapshot.romanNumeral,
    defaultLyrics: defaultLyrics ?? snapshot.defaultLyrics,
    drumPattern: drumPattern ?? snapshot.drumPattern,
    melodyPattern: melodyPattern ?? snapshot.melodyPattern,
    melodyPerformance: melodyPerformance ?? snapshot.melodyPerformance,
    guitarStrumPattern: guitarStrumPattern ?? snapshot.guitarStrumPattern,
    audioClip: audioClip ?? snapshot.audioClip,
    audioAsset: snapshot.audioAsset,
    stretchedAudioAsset: snapshot.stretchedAudioAsset,
  );

  bool renameLinkedSave({required String saveId, required String name}) {
    final trimmed = name.trim();
    if (!isValidSaveName(trimmed)) return false;
    final projectId = ref.read(saveSystemProvider).selectedProjectId;
    if (projectId == null) return false;
    final saveState = ref.read(saveSystemProvider);
    final save = resolveSaveInProject(saveState, projectId, saveId);
    if (save == null) return false;
    final linkedBlockIds = getWriterLinksForSave(
      saveState,
      projectId,
      saveId,
    ).map((link) => link.blockId).toList();
    if (linkedBlockIds.isEmpty) return false;
    _commitWriterStateInBackground(
      state,
      saveNames: {for (final blockId in linkedBlockIds) blockId: trimmed},
    );
    return true;
  }

  /// Applies an instrument edit to the canonical linked save and refreshes the
  /// fallback cache on every placement in the selected project.
  bool updateLinkedSaveSnapshot({
    required String saveId,
    required InstrumentSnapshot snapshot,
  }) {
    final projectId = ref.read(saveSystemProvider).selectedProjectId;
    if (projectId == null) return false;
    final saveState = ref.read(saveSystemProvider);
    final canonical = resolveSaveInProject(saveState, projectId, saveId);
    if (canonical == null) return false;
    final links = getWriterLinksForSave(saveState, projectId, saveId);
    if (links.isEmpty) return false;
    final InstrumentSnapshot updatedSnapshot;
    if (canonical.snapshot is HarmonyChordSnapshot) {
      final result = buildStandaloneHarmonySaveSnapshot(
        saveId: saveId,
        snapshot: snapshot,
      );
      if (!result.success || result.snapshot == null) return false;
      final locations = _blocksById(state);
      for (final link in links) {
        final location = locations[link.blockId];
        final section = location?.$1;
        final lane = location?.$2;
        final linkedHarmonyInstrument = switch (link.laneKind) {
          SongLaneKind.harmony =>
            lane?.kind == SongLaneKind.harmony ? lane?.harmonyInstrument : null,
          SongLaneKind.save =>
            section != null && lane?.kind == SongLaneKind.save
                ? saveAnchorLane(section, lane!)?.harmonyInstrument
                : null,
          _ => null,
        };
        if (section == null ||
            lane == null ||
            linkedHarmonyInstrument != result.snapshot!.harmonyInstrument) {
          lastHarmonyMutationError = 'Every chord track and voicing that uses this save must play its instrument.';
          return false;
        }
      }
      updatedSnapshot = result.snapshot!;
    } else {
      if (!_isWriterEligibleSaveSnapshot(snapshot)) return false;
      if (snapshot is WriterBlockSnapshot || snapshot is HarmonyChordSnapshot) {
        return false;
      }
      if (snapshot.instrument != canonical.snapshot.instrument) return false;
      final nativeInstrument = _harmonyInstrumentForNativeSnapshot(
        canonical.snapshot,
      );
      if (nativeInstrument != null) {
        final locations = _blocksById(state);
        for (final link in links) {
          final location = locations[link.blockId];
          final section = location?.$1;
          final lane = location?.$2;
          final anchor = section != null && lane?.kind == SongLaneKind.save
              ? saveAnchorLane(section, lane!)
              : null;
          if (link.laneKind != SongLaneKind.save ||
              section == null ||
              lane == null ||
              anchor == null ||
              anchor.harmonyInstrument != nativeInstrument) {
            return false;
          }
        }
      }
      updatedSnapshot = snapshot;
    }
    final linkedBlockIds = links.map((link) => link.blockId).toSet();
    final sections = state.sections.map((section) {
      return section.copyWith(
        lanes: section.lanes.map((lane) {
          return lane.copyWith(
            blocks: lane.blocks.map((block) {
              if (!linkedBlockIds.contains(block.id)) return block;
              return block.copyWith(embedded: updatedSnapshot);
            }).toList(),
          );
        }).toList(),
      );
    }).toList();
    _set(state.copyWith(sections: sections));
    return true;
  }

  /// Compatibility alias for instrument panels that expose a linked-save
  /// update action.
  bool updateLinkedInstrumentSave({
    required String saveId,
    required InstrumentSnapshot snapshot,
  }) => updateLinkedSaveSnapshot(saveId: saveId, snapshot: snapshot);

  /// Inserts a new source block linked to an existing same-project Writer
  /// native save. If [laneId] is omitted, the first matching lane is used or a
  /// matching lane is created as part of the same Writer transaction. A Guitar
  /// Strum lane is not created without a Harmony lane to play;
  /// [lastHarmonyMutationError] then says what is missing.
  bool insertWriterBlockFromSave({
    required String saveId,
    required String? sectionId,
    required SongLaneKind laneKind,
    required int startBar,
    int spanBars = 1,
    String? laneId,
    String? anchorLaneId,
    HarmonyLaneInstrument? harmonyInstrument,
    bool createSectionIfMissing = false,
    String? stagedSectionId,
    String? stagedSectionLabel,
    int stagedSectionLengthBars = 8,
    String? expectedProjectId,
    String? replaceBlockId,
  }) {
    lastHarmonyMutationError = null;
    final projectId = ref.read(saveSystemProvider).selectedProjectId;
    if (projectId == null ||
        (expectedProjectId != null && expectedProjectId != projectId) ||
        startBar < 0 ||
        spanBars < 1) {
      return false;
    }
    final saveState = ref.read(saveSystemProvider);
    final save = resolveSaveInProject(saveState, projectId, saveId);
    final snapshot = save?.snapshot;
    final writerSnapshot = _writerBlockOf(snapshot);
    if (writerSnapshot == null ||
        writerSnapshot.laneKind != laneKind ||
        laneKind == SongLaneKind.save ||
        (laneKind == SongLaneKind.harmony &&
            (snapshot is! HarmonyChordSnapshot ||
                !_hasChordContent(writerSnapshot))) ||
        (laneKind != SongLaneKind.harmony &&
            (snapshot is! WriterBlockSnapshot || harmonyInstrument != null)) ||
        !_hasRestorableWriterSnapshot(writerSnapshot)) {
      return false;
    }
    final harmonySave = snapshot is HarmonyChordSnapshot ? snapshot : null;
    final targetHarmonyInstrument = harmonySave?.harmonyInstrument;
    if (harmonySave != null &&
        (harmonyInstrument != null &&
                harmonyInstrument != targetHarmonyInstrument ||
            !_isPlayableHarmonyComposite(harmonySave))) {
      return false;
    }

    final requestedSectionId = sectionId ?? stagedSectionId;
    final sectionIndex = requestedSectionId == null
        ? -1
        : state.sections.indexWhere(
            (section) => section.id == requestedSectionId,
          );
    final sectionExists = sectionIndex >= 0;
    if (!sectionExists && !createSectionIfMissing) return false;
    if (sectionExists && stagedSectionId != null) return false;
    final actualSectionId = requestedSectionId ?? generateId();
    if (!sectionExists &&
        (sectionId != null ||
            state.sections.any((section) => section.id == actualSectionId))) {
      return false;
    }
    final defaultInstrument = projectDefaultHarmonyInstrumentForSelectedProject;
    SongSection section;
    if (sectionExists) {
      section = state.sections[sectionIndex];
    } else {
      if (stagedSectionLengthBars < 1 || startBar >= stagedSectionLengthBars) {
        return false;
      }
      final primaryId =
          targetHarmonyInstrument == defaultInstrument && laneId != null
          ? laneId
          : generateId();
      section = SongSection(
        id: actualSectionId,
        label: stagedSectionLabel,
        lengthBars: stagedSectionLengthBars,
        order: state.sections.length,
        lanes: [_firstChordLane(id: primaryId)],
      );
      if (targetHarmonyInstrument != null &&
          targetHarmonyInstrument != defaultInstrument) {
        section = section.copyWith(
          lanes: [
            ...section.lanes,
            _bornWithSound(
              section,
              SongLane(
                id: laneId ?? generateId(),
                kind: SongLaneKind.harmony,
                order: section.lanes.length,
                harmonyInstrument: targetHarmonyInstrument,
              ),
            ),
          ],
        );
      }
    }
    if (startBar >= section.lengthBars ||
        startBar + spanBars > section.lengthBars) {
      return false;
    }
    SongLane? destination;
    if (laneId != null) {
      destination = section.lanes
          .where((lane) => lane.id == laneId && lane.kind == laneKind)
          .firstOrNull;
      if (destination == null ||
          (harmonySave != null &&
              destination.harmonyInstrument != harmonySave.harmonyInstrument)) {
        return false;
      }
    } else {
      final matching =
          section.lanes
              .where(
                (lane) =>
                    lane.kind == laneKind &&
                    (harmonySave == null ||
                        lane.harmonyInstrument ==
                            harmonySave.harmonyInstrument) &&
                    (replaceBlockId == null ||
                        lane.blocks.any((block) => block.id == replaceBlockId)),
              )
              .toList()
            ..sort((a, b) => a.order.compareTo(b.order));
      destination = matching.firstOrNull;
    }
    if (destination == null && laneId != null && sectionExists) return false;
    final targetLaneId = destination?.id ?? laneId ?? generateId();
    var strumSourceId = anchorLaneId;
    if (laneKind == SongLaneKind.guitarStrum &&
        (anchorLaneId != null || destination == null)) {
      final available = availableGuitarStrumHarmonyLanes(
        section,
        excludingLaneId: targetLaneId,
      );
      // A new lane takes a free source as in [addLane].
      strumSourceId ??= _firstStrumSource(available)?.id;
      if (strumSourceId == null) {
        lastHarmonyMutationError =
            'Add a chord track to this section first: a rhythm plays its '
            'chords.';
        return false;
      }
      if (!available.any((candidate) => candidate.id == strumSourceId)) {
        return false;
      }
    }
    final targetLane =
        destination ??
        _bornWithSound(
          section,
          SongLane(
            id: targetLaneId,
            kind: laneKind,
            order: section.lanes.length,
            harmonyInstrument: laneKind == SongLaneKind.harmony
                ? targetHarmonyInstrument ?? defaultInstrument
                : null,
            melodySound: laneKind == SongLaneKind.melody
                ? MelodyLaneSound.piano
                : null,
          ),
        );
    final source = replaceBlockId == null
        ? null
        : targetLane.blocks
              .where((block) => block.id == replaceBlockId)
              .firstOrNull;
    if (replaceBlockId != null && source == null) return false;
    if (source != null &&
        !tileLaneBlocks(targetLane, sectionLengthBars: section.lengthBars).any(
          (placement) =>
              placement.id == source.id && placement.startBar == startBar,
        )) {
      return false;
    }
    final block = source == null
        ? _blockFromWriterSnapshot(
            writerSnapshot,
            id: generateId(),
            saveId: saveId,
            startBar: startBar,
            spanBars: spanBars,
            embeddedSnapshot: snapshot,
          )
        : SongBlock(
            id: source.id,
            startBar: source.startBar,
            spanBars: source.spanBars,
            saveId: saveId,
            embedded: snapshot,
            chordSymbol: writerSnapshot.chordSymbol,
            chordQuality: writerSnapshot.chordQuality,
            chordRootPc: writerSnapshot.chordRootPc,
            chordNotes: writerSnapshot.chordNotes,
            romanNumeral: writerSnapshot.romanNumeral,
            patternId:
                writerSnapshot.drumPattern?.id ??
                writerSnapshot.melodyPattern?.id ??
                writerSnapshot.guitarStrumPattern?.id,
            audioClipId: writerSnapshot.audioClip?.id,
            lyrics: source.lyrics,
            isSilent: writerSnapshot.isSilent,
          );
    final retainedBlocks = targetLane.blocks
        .where((currentBlock) => currentBlock.id != source?.id)
        .toList();
    if (laneKind == SongLaneKind.melody
        ? !isValidMelodyPlacement(
            section: section,
            lane: targetLane,
            candidate: block,
            melodyBars: writerSnapshot.melodyPattern == null
                ? null
                : melodyPlacementBarLimit(
                    writerSnapshot.melodyPattern!,
                    state.config.measureTicks,
                  ),
          )
        : blocksOverlap(retainedBlocks, block)) {
      return false;
    }
    final strumSource = laneKind != SongLaneKind.guitarStrum
        ? null
        : section.lanes
              .where(
                (lane) =>
                    lane.kind == SongLaneKind.harmony &&
                    lane.id == (strumSourceId ?? targetLane.anchorLaneId),
              )
              .firstOrNull;
    final playingLane = strumSource == null
        ? targetLane
        : _playingChordsOf(targetLane, strumSource);
    final laneWithBlock = playingLane.copyWith(
      blocks: source == null
          ? [...targetLane.blocks, block]
          : [
              for (final currentBlock in targetLane.blocks)
                if (currentBlock.id == source.id) block else currentBlock,
            ],
    );
    final laneIndex = section.lanes.indexWhere(
      (lane) => lane.id == laneWithBlock.id,
    );
    final lanes = laneIndex < 0
        ? [...section.lanes, laneWithBlock]
        : [
            for (var index = 0; index < section.lanes.length; index++)
              if (index == laneIndex) laneWithBlock else section.lanes[index],
          ];
    final sections = [...state.sections];
    if (sectionExists) {
      sections[sectionIndex] = section.copyWith(lanes: lanes);
    } else {
      sections.add(section.copyWith(lanes: lanes));
    }
    final restored = _restoreWriterBlockSnapshot(state, writerSnapshot);
    _set(restored.copyWith(sections: sections));
    return true;
  }

  bool _isPlayableHarmonyComposite(HarmonyChordSnapshot snapshot) {
    return isWriterEligibleHarmonySnapshot(snapshot);
  }

  SongBlock _blockFromWriterSnapshot(
    WriterBlockSnapshot snapshot, {
    required String id,
    required String saveId,
    required int startBar,
    required int spanBars,
    InstrumentSnapshot? embeddedSnapshot,
  }) {
    switch (snapshot.laneKind) {
      case SongLaneKind.harmony:
        return SongBlock(
          id: id,
          startBar: startBar,
          spanBars: spanBars,
          saveId: saveId,
          embedded: embeddedSnapshot ?? snapshot,
          chordSymbol: snapshot.chordSymbol,
          chordQuality: snapshot.chordQuality,
          chordRootPc: snapshot.chordRootPc,
          chordNotes: snapshot.chordNotes,
          romanNumeral: snapshot.romanNumeral,
          lyrics: snapshot.defaultLyrics,
          isSilent: snapshot.isSilent,
        );
      case SongLaneKind.save:
        return SongBlock(id: id, startBar: startBar, spanBars: spanBars);
      case SongLaneKind.drum:
        return SongBlock(
          id: id,
          startBar: startBar,
          spanBars: spanBars,
          saveId: saveId,
          embedded: snapshot,
          patternId: snapshot.drumPattern?.id,
          lyrics: snapshot.defaultLyrics,
        );
      case SongLaneKind.melody:
        return SongBlock(
          id: id,
          startBar: startBar,
          spanBars: spanBars,
          saveId: saveId,
          embedded: snapshot,
          patternId: snapshot.melodyPattern?.id,
          lyrics: snapshot.defaultLyrics,
        );
      case SongLaneKind.guitarStrum:
        return SongBlock(
          id: id,
          startBar: startBar,
          spanBars: spanBars,
          saveId: saveId,
          embedded: snapshot,
          patternId: snapshot.guitarStrumPattern?.id,
          lyrics: snapshot.defaultLyrics,
        );
      case SongLaneKind.audio:
        return SongBlock(
          id: id,
          startBar: startBar,
          spanBars: spanBars,
          saveId: saveId,
          embedded: snapshot,
          audioClipId: snapshot.audioClip?.id,
          lyrics: snapshot.defaultLyrics,
        );
    }
  }

  bool _hasRestorableWriterSnapshot(WriterBlockSnapshot snapshot) =>
      switch (snapshot.laneKind) {
        SongLaneKind.harmony => true,
        SongLaneKind.save => false,
        SongLaneKind.drum => snapshot.drumPattern != null,
        SongLaneKind.melody => snapshot.melodyPattern != null,
        SongLaneKind.guitarStrum => snapshot.guitarStrumPattern != null,
        SongLaneKind.audio =>
          snapshot.audioClip != null && snapshot.audioAsset != null,
      };

  SongwriterProjectSnapshot _restoreWriterBlockSnapshot(
    SongwriterProjectSnapshot project,
    WriterBlockSnapshot snapshot,
  ) {
    List<T> upsert<T>(List<T> current, T value, String Function(T) idOf) => [
      for (final item in current)
        if (idOf(item) != idOf(value)) item,
      value,
    ];
    final performances = {...project.melodyPerformancesByPatternId};
    if (snapshot.melodyPattern case final pattern?) {
      if (snapshot.melodyPerformance case final performance?) {
        performances[pattern.id] = performance;
      } else {
        performances.remove(pattern.id);
      }
    }
    return project.copyWith(
      drumPatterns: snapshot.drumPattern == null
          ? project.drumPatterns
          : upsert(
              project.drumPatterns,
              snapshot.drumPattern!,
              (pattern) => pattern.id,
            ),
      melodyPatterns: snapshot.melodyPattern == null
          ? project.melodyPatterns
          : upsert(
              project.melodyPatterns,
              snapshot.melodyPattern!,
              (pattern) => pattern.id,
            ),
      melodyPerformancesByPatternId: performances,
      guitarStrumPatterns: snapshot.guitarStrumPattern == null
          ? project.guitarStrumPatterns
          : upsert(
              project.guitarStrumPatterns,
              snapshot.guitarStrumPattern!,
              (pattern) => pattern.id,
            ),
      audioClips: snapshot.audioClip == null
          ? project.audioClips
          : upsert(project.audioClips, snapshot.audioClip!, (clip) => clip.id),
      audioAssets: [
        for (final asset in project.audioAssets)
          if (asset.id != snapshot.audioAsset?.id &&
              asset.id != snapshot.stretchedAudioAsset?.id)
            asset,
        if (snapshot.audioAsset != null) snapshot.audioAsset!,
        if (snapshot.stretchedAudioAsset != null) snapshot.stretchedAudioAsset!,
      ],
    );
  }

  /// Returns true when a save-lane block at [startBar]/[spanBars] would land
  /// inside the section's first existing save lane without overlapping any of
  /// its blocks. When the section has no save lane yet, returns true (the
  /// auto-created lane will be empty).
  ///
  /// The section's save lane anchored to [anchorLaneId] (null = the primary
  /// harmony lane), or null if none exists yet. Anchors resolve through
  /// [saveAnchorLane], so a legacy anchor-less save lane matches the primary.
  SongLane? _saveLaneForAnchor(SongSection section, String? anchorLaneId) {
    final resolved = anchorLaneId ?? primaryHarmonyLane(section)?.id;
    final saveLanes =
        section.lanes.where((l) => l.kind == SongLaneKind.save).toList()
          ..sort((a, b) => a.order.compareTo(b.order));
    for (final lane in saveLanes) {
      if (saveAnchorLane(section, lane)?.id == resolved) return lane;
    }
    return null;
  }

  String? _explicitSaveAnchorLaneId(SongSection section, String? anchorLaneId) {
    if (anchorLaneId == null) return null;
    return primaryHarmonyLane(section)?.id == anchorLaneId
        ? null
        : anchorLaneId;
  }

  /// Mirrors [_findOrCreateSaveLane]'s lane-selection rule so callers can
  /// preflight overlaps before persisting a SaveEntry. Only the save lane
  /// anchored to [anchorLaneId] is checked — voicings for different harmony
  /// lanes may share bars.
  bool _canPlaceSaveBlockInSection(
    SongSection section,
    int startBar,
    int spanBars, {
    String? anchorLaneId,
  }) {
    final lane = _saveLaneForAnchor(
      section,
      _explicitSaveAnchorLaneId(section, anchorLaneId),
    );
    if (lane == null) return true;
    final endBar = startBar + spanBars;
    for (final b in lane.blocks) {
      if (startBar < b.endBar && b.startBar < endBar) return false;
    }
    return true;
  }

  /// Persists a voicing suggestion as a SaveEntry in its Writer section folder
  /// and inserts a save-lane block aligned to the triggering harmony block.
  ///
  /// Preflights the overlap check against the destination save lane and bails
  /// out before persisting a SaveEntry when the candidate block cannot land —
  /// avoiding an orphan save with no block in the arrangement.
  Future<void> acceptVoicingSuggestion({
    required String sectionId,
    required String harmonyBlockId,
    required VoicingSuggestion suggestion,
  }) async {
    final section = state.sections.firstWhere(
      (s) => s.id == sectionId,
      orElse: () => const SongSection(id: '', lengthBars: 0, order: 0),
    );
    if (section.id.isEmpty) return;
    SongBlock? harmonyBlock;
    String? harmonyLaneId;
    for (final lane in section.lanes) {
      for (final b in lane.blocks) {
        if (b.id == harmonyBlockId) {
          harmonyBlock = b;
          harmonyLaneId = lane.id;
          break;
        }
      }
      if (harmonyBlock != null) break;
    }
    final selectedBlock = harmonyBlock;
    if (selectedBlock == null) return;
    final sourceLane = section.lanes
        .where(
          (lane) =>
              lane.id == harmonyLaneId && lane.kind == SongLaneKind.harmony,
        )
        .firstOrNull;
    if (sourceLane == null ||
        _instrumentForHarmonyLane(sourceLane) !=
            HarmonyLaneInstrument.fretboard) {
      return;
    }
    final anchorLaneId = _explicitSaveAnchorLaneId(section, harmonyLaneId);

    // Preflight: if the candidate block would overlap the destination save
    // lane, abort BEFORE creating the SaveEntry. addSaveBlock silently
    // rejects overlaps, which would otherwise leave behind an orphan save.
    if (!_canPlaceSaveBlockInSection(
      section,
      selectedBlock.startBar,
      selectedBlock.spanBars,
      anchorLaneId: anchorLaneId,
    )) {
      return;
    }

    final selId = ref.read(saveSystemProvider).selectedProjectId;
    if (selId == null) return;
    final selFolder = ref
        .read(saveSystemProvider)
        .folders
        .where((f) => f.id == selId)
        .firstOrNull;
    if (selFolder == null || selFolder.kind != SaveFolderKind.project) return;

    final rootName = chromaticNotes[suggestion.rootPc];
    final saveName = '$rootName${suggestion.quality} — ${suggestion.label}';
    final snapshot = voicingToSnapshot(suggestion);

    runHistoryGroup(() {
      final laneId = _findOrCreateSaveLane(
        sectionId,
        anchorLaneId: anchorLaneId,
      );
      if (laneId == null) return;
      addSaveBlock(
        sectionId: sectionId,
        laneId: laneId,
        snapshot: snapshot,
        saveName: saveName,
        startBar: selectedBlock.startBar,
        spanBars: selectedBlock.spanBars,
      );
    });
  }

  /// Persists a 3rd-above harmony suggestion as a SaveEntry in its Writer
  /// section folder and inserts a save-lane block aligned to the triggering
  /// harmony block.
  ///
  /// Preflights the overlap check against the destination save lane and bails
  /// out before persisting a SaveEntry when the candidate block cannot land —
  /// avoiding an orphan save with no block in the arrangement.
  Future<void> acceptThirdAboveSuggestion({
    required String sectionId,
    required String harmonyBlockId,
    required ThirdAboveSuggestion suggestion,
  }) async {
    final section = state.sections.firstWhere(
      (s) => s.id == sectionId,
      orElse: () => const SongSection(id: '', lengthBars: 0, order: 0),
    );
    if (section.id.isEmpty) return;
    SongBlock? harmonyBlock;
    String? harmonyLaneId;
    for (final lane in section.lanes) {
      for (final b in lane.blocks) {
        if (b.id == harmonyBlockId) {
          harmonyBlock = b;
          harmonyLaneId = lane.id;
          break;
        }
      }
      if (harmonyBlock != null) break;
    }
    final selectedBlock = harmonyBlock;
    if (selectedBlock == null) return;
    final sourceLane = section.lanes
        .where(
          (lane) =>
              lane.id == harmonyLaneId && lane.kind == SongLaneKind.harmony,
        )
        .firstOrNull;
    if (sourceLane == null ||
        _instrumentForHarmonyLane(sourceLane) != HarmonyLaneInstrument.piano) {
      return;
    }
    final anchorLaneId = _explicitSaveAnchorLaneId(section, harmonyLaneId);

    if (!_canPlaceSaveBlockInSection(
      section,
      selectedBlock.startBar,
      selectedBlock.spanBars,
      anchorLaneId: anchorLaneId,
    )) {
      return;
    }

    final selId = ref.read(saveSystemProvider).selectedProjectId;
    if (selId == null) return;
    final selFolder = ref
        .read(saveSystemProvider)
        .folders
        .where((f) => f.id == selId)
        .firstOrNull;
    if (selFolder == null || selFolder.kind != SaveFolderKind.project) return;

    final rootName = chromaticNotes[suggestion.rootPc];
    final saveName = '$rootName${suggestion.quality} — ${suggestion.label}';
    final snapshot = thirdAboveToSnapshot(suggestion);

    runHistoryGroup(() {
      final laneId = _findOrCreateSaveLane(
        sectionId,
        anchorLaneId: anchorLaneId,
      );
      if (laneId == null) return;
      addSaveBlock(
        sectionId: sectionId,
        laneId: laneId,
        snapshot: snapshot,
        saveName: saveName,
        startBar: selectedBlock.startBar,
        spanBars: selectedBlock.spanBars,
      );
    });
  }

  /// Inserts a save-lane block in [sectionId] aligned to the harmony block's
  /// bars, referencing the existing [saveId]. Does NOT create a new SaveEntry.
  /// Silently no-ops when the section or harmony block is missing.
  void acceptLibraryMatch({
    required String sectionId,
    required String harmonyBlockId,
    required String saveId,
  }) {
    final section = state.sections.firstWhere(
      (s) => s.id == sectionId,
      orElse: () => const SongSection(id: '', lengthBars: 0, order: 0),
    );
    if (section.id.isEmpty) return;
    SongBlock? harmonyBlock;
    SongLane? harmonyLane;
    for (final lane in section.lanes) {
      for (final b in lane.blocks) {
        if (b.id == harmonyBlockId) {
          harmonyBlock = b;
          harmonyLane = lane;
          break;
        }
      }
      if (harmonyBlock != null) break;
    }
    final selectedBlock = harmonyBlock;
    if (selectedBlock == null ||
        harmonyLane?.kind != SongLaneKind.harmony ||
        !hasHarmonyBlockContent(selectedBlock)) {
      return;
    }
    if (selectedBlock.chordRootPc == null &&
        selectedBlock.chordQuality == null) {
      final projectId = ref.read(saveSystemProvider).selectedProjectId;
      final snapshot = projectId == null
          ? null
          : resolveBlockSnapshot(
              selectedBlock,
              ref.read(saveSystemProvider).saves,
              projectId: projectId,
              folders: ref.read(saveSystemProvider).folders,
            );
      if (snapshot is! HarmonyChordSnapshot ||
          !_isPlayableHarmonyComposite(snapshot)) {
        return;
      }
    }
    addLibraryBlockAt(
      sectionId: sectionId,
      saveId: saveId,
      startBar: selectedBlock.startBar,
      spanBars: selectedBlock.spanBars,
      anchorLaneId: harmonyLane!.id,
    );
  }

  /// Inserts a save-lane block at [startBar] referencing an existing [saveId],
  /// without going through a harmony chord. Used by the add-bar sheet's "From
  /// library" picker. No-ops when the section is missing or the placement
  /// overlaps the destination save lane.
  void addLibraryBlockAt({
    required String sectionId,
    required String saveId,
    required int startBar,
    int spanBars = 1,
    String? anchorLaneId,
  }) {
    final section = state.sections.where((s) => s.id == sectionId).firstOrNull;
    if (section == null) return;
    final explicitAnchorLaneId = _explicitSaveAnchorLaneId(
      section,
      anchorLaneId,
    );
    final projectId = ref.read(saveSystemProvider).selectedProjectId;
    final snapshot = projectId == null
        ? null
        : resolveSaveInProject(
            ref.read(saveSystemProvider),
            projectId,
            saveId,
          )?.snapshot;
    if ((projectId != null && snapshot == null) ||
        snapshot is HarmonyChordSnapshot ||
        (snapshot != null &&
            !_saveSnapshotMatchesAnchor(
              section,
              snapshot,
              harmonyLaneId: explicitAnchorLaneId,
            ))) {
      return;
    }
    if (!_canPlaceSaveBlockInSection(
      section,
      startBar,
      spanBars,
      anchorLaneId: explicitAnchorLaneId,
    )) {
      return;
    }
    runHistoryGroup(() {
      final laneId = _findOrCreateSaveLane(
        sectionId,
        anchorLaneId: explicitAnchorLaneId,
      );
      if (laneId == null) return;
      addSaveBlock(
        sectionId: sectionId,
        laneId: laneId,
        saveId: saveId,
        startBar: startBar,
        spanBars: spanBars,
      );
    });
  }

  /// Updates the project's display name and renames its linked top-level
  /// folder if one with the old name exists. Whitespace-only names are ignored,
  /// and so are names the selected project's folder would refuse, so the two
  /// never differ.
  void setProjectName(String name) {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return;
    final old = state.name;
    if (trimmed == old) return;
    if (_selectedProject() != null && !isValidFolderName(trimmed)) return;
    _setProjectProperties(state.copyWith(name: trimmed));
    if (state.name != trimmed) return;
    final sel = ref.read(saveSystemProvider).selectedProjectId;
    if (sel != null) {
      ref.read(saveSystemProvider.notifier).renameProject(sel, trimmed);
    } else {
      _renameProjectFolderIfExists(old, trimmed);
    }
  }

  void _renameProjectFolderIfExists(String oldName, String newName) {
    final trimmedOld = oldName.trim();
    if (trimmedOld.isEmpty || trimmedOld == newName) return;
    for (final f in ref.read(saveSystemProvider).folders) {
      if (f.parentId == null && f.name == trimmedOld) {
        ref.read(saveSystemProvider.notifier).renameFolder(f.id, newName);
        return;
      }
    }
  }

  /// Returns the saves visible to library-match: selected project's subtree.
  /// Returns empty when no project is selected.
  List<SaveEntry> searchableSavesForLibraryMatch() {
    final sv = ref.read(saveSystemProvider);
    final selId = sv.selectedProjectId;
    if (selId == null) return const [];
    final f = sv.folders.where((f) => f.id == selId).firstOrNull;
    if (f == null || f.kind != SaveFolderKind.project) return const [];
    return getSavesInSubtree(sv.folders, sv.saves, selId);
  }

  /// Save lane for voicings anchored to [anchorLaneId] (null = the primary
  /// harmony lane) — found, or created and stamped with the anchor.
  String? _findOrCreateSaveLane(String sectionId, {String? anchorLaneId}) {
    final section = state.sections.firstWhere(
      (s) => s.id == sectionId,
      orElse: () => const SongSection(id: '', lengthBars: 0, order: 0),
    );
    if (section.id.isEmpty) return null;
    final explicitAnchorLaneId = _explicitSaveAnchorLaneId(
      section,
      anchorLaneId,
    );
    final existing = _saveLaneForAnchor(section, explicitAnchorLaneId);
    if (existing != null) {
      final primaryLaneId = primaryHarmonyLane(section)?.id;
      if (explicitAnchorLaneId == null &&
          existing.anchorLaneId != null &&
          existing.anchorLaneId == primaryLaneId) {
        _replaceLane(
          sectionId,
          existing.id,
          (l) => l.copyWith(clearAnchorLaneId: true),
        );
      }
      return existing.id;
    }
    final laneId = addLane(sectionId: sectionId, kind: SongLaneKind.save);
    if (explicitAnchorLaneId != null) {
      _replaceLane(
        sectionId,
        laneId,
        (l) => l.copyWith(anchorLaneId: explicitAnchorLaneId),
      );
    }
    return laneId;
  }

  SongwriterProjectSnapshot _recomputeNumerals(
    SongwriterProjectSnapshot project,
    SongwriterConfig key,
  ) => project.copyWith(
    sections: project.sections
        .map(
          (s) => s.copyWith(
            lanes: s.lanes
                .map(
                  (l) => l.kind != SongLaneKind.harmony
                      ? l
                      : l.copyWith(
                          blocks: l.blocks.map((source) {
                            // Imported chords keep the numerals written in
                            // their file; the key never re-derives them.
                            // Chords of a bar split in the Writer follow it.
                            if (source.chordSegments.isNotEmpty &&
                                !source.chordSegments.any((s) => s.authored)) {
                              return source;
                            }
                            final b = source.chordSegments.isEmpty
                                ? source
                                : source.copyWith(
                                    chordSegments: [
                                      for (final segment
                                          in source.chordSegments)
                                        _recomputeSegmentNumeral(segment, key),
                                    ],
                                  );
                            if (b.chordRootPc == null &&
                                b.chordQuality == null &&
                                b.romanNumeral != null) {
                              return b.copyWith(clearRomanNumeral: true);
                            }
                            if (b.chordRootPc == null ||
                                b.chordQuality == null) {
                              return b;
                            }
                            final numeral = romanNumeralFor(
                              b.chordRootPc!,
                              b.chordQuality!,
                              key.keyRoot,
                              key.keyScaleName,
                            );
                            return b.copyWith(
                              romanNumeral: numeral,
                              clearRomanNumeral: numeral == null,
                            );
                          }).toList(),
                        ),
                )
                .toList(),
          ),
        )
        .toList(),
  );

  ChordSegment _recomputeSegmentNumeral(
    ChordSegment segment,
    SongwriterConfig key,
  ) {
    if (!segment.authored) return segment;
    if (segment.chordRootPc == null || segment.chordQuality == null) {
      return segment.romanNumeral == null
          ? segment
          : segment.copyWith(clearRomanNumeral: true);
    }
    final numeral = romanNumeralFor(
      segment.chordRootPc!,
      segment.chordQuality!,
      key.keyRoot,
      key.keyScaleName,
    );
    return segment.copyWith(
      romanNumeral: numeral,
      clearRomanNumeral: numeral == null,
    );
  }

  /// Replaces the whole project from a named save and starts a fresh history.
  /// The bound save ID, overwrite setting, and materialized clean baseline are
  /// committed in the same journaled transaction as the restored project.
  Future<void> loadProject(
    SongwriterProjectSnapshot project, {
    String? saveId,
  }) async {
    _history.clear();
    final projectId = ref.read(saveSystemProvider).selectedProjectId;
    final currentConfig = projectId == null ? project.config : state.config;
    final loadable = project.copyWith(
      name: _selectedProject()?.name,
      config: currentConfig,
    );
    final loadedEntry = projectId == null || saveId == null
        ? null
        : resolveSaveInProject(ref.read(saveSystemProvider), projectId, saveId);
    final selectedSaveId = loadedEntry?.snapshot is SongwriterProjectSnapshot
        ? saveId
        : null;
    final materialized = projectId == null
        ? (project: loadable, saves: <String, SaveEntry>{})
        : _forkChangedNamedVersion(projectId, loadable);
    await _commitWriterStateWithoutHistory(
      materialized.project,
      adoptSaves: materialized.saves,
      bindSaveId: selectedSaveId,
      resetBinding: projectId != null,
    );
  }

  /// Overwrites the active named Song version and advances its clean baseline
  /// in the same journaled transaction, preserving the project's overwrite
  /// preference.
  Future<bool> overwriteNamedSave(String saveId) async {
    final saveState = ref.read(saveSystemProvider);
    final projectId = saveState.selectedProjectId;
    if (projectId == null ||
        ref.read(writerSaveBindingProvider)[projectId]?.activeSaveId !=
            saveId) {
      return false;
    }
    final entry = resolveSaveInProject(saveState, projectId, saveId);
    if (entry?.snapshot is! SongwriterProjectSnapshot) return false;

    final materialized = materializeCurrentContent();
    await _commitWriterStateWithoutHistory(
      state,
      adoptSaves: {
        saveId: entry!.copyWith(
          snapshot: materialized,
          updatedAt: DateTime.now().millisecondsSinceEpoch,
        ),
      },
      rebaselineSaveId: saveId,
    );
    return true;
  }

  /// Binds the live Writer session to a newly saved named Song version.
  ///
  /// Reconcile canonical block content before capturing the baseline so the
  /// binding stays clean even when a linked save's fallback cache was stale.
  Future<void> bindNamedSave(String saveId) async {
    final projectId = ref.read(saveSystemProvider).selectedProjectId;
    if (projectId == null) return;
    final entry = resolveSaveInProject(
      ref.read(saveSystemProvider),
      projectId,
      saveId,
    );
    if (entry?.snapshot is! SongwriterProjectSnapshot) return;
    await _commitWriterState(state, bindSaveId: saveId, resetBinding: true);
  }

  ({SongwriterProjectSnapshot project, Map<String, SaveEntry> saves})
  _forkChangedNamedVersion(String projectId, SongwriterProjectSnapshot saved) {
    final saveState = ref.read(saveSystemProvider);
    final oldToNew = <String, SaveEntry>{};
    final newById = <String, SaveEntry>{};
    var rootOrder = getSavesInFolder(saveState.saves, projectId).length;
    final sections = saved.sections.map((section) {
      return section.copyWith(
        lanes: section.lanes.map((lane) {
          return lane.copyWith(
            blocks: lane.blocks.map((block) {
              final oldId = block.saveId;
              if (oldId == null) return block;
              final fallback = _contentSnapshot(saved, lane, block);
              final existing = resolveSaveInProject(
                saveState,
                projectId,
                oldId,
              );
              if (fallback == null) return block;
              if (existing != null &&
                  _jsonEqual(existing.snapshot.toJson(), fallback.toJson())) {
                return block.copyWith(embedded: existing.snapshot);
              }

              final fork =
                  oldToNew[oldId] ??
                  () {
                    final name =
                        existing?.name ??
                        _defaultWriterSaveName(lane, block, fallback);
                    final created = createWriterSaveEntry(
                      name,
                      projectId,
                      fallback,
                      rootOrder++,
                    );
                    oldToNew[oldId] = created;
                    newById[created.id] = created;
                    return created;
                  }();
              return block.copyWith(saveId: fork.id, embedded: fallback);
            }).toList(),
          );
        }).toList(),
      );
    }).toList();
    final remapped = saved.copyWith(sections: sections);
    return (project: remapped, saves: newById);
  }

  /// Returns a Writer snapshot with every live canonical save copied into its
  /// block fallback. Named Song versions should use this before they are saved.
  SongwriterProjectSnapshot materializeCurrentContent() {
    final projectId = ref.read(saveSystemProvider).selectedProjectId;
    if (projectId == null) return state;
    final saveState = ref.read(saveSystemProvider);
    final ids = <String, String>{};
    final snapshots = <String, InstrumentSnapshot>{};
    for (final section in state.sections) {
      for (final lane in section.lanes) {
        for (final block in lane.blocks) {
          final saveId = block.saveId;
          if (saveId == null) continue;
          final save = resolveSaveInProject(saveState, projectId, saveId);
          if (save == null) continue;
          ids[block.id] = saveId;
          snapshots[block.id] = save.snapshot;
        }
      }
    }
    return _applyCanonicalSnapshots(state, ids, snapshots);
  }

  /// Reconciles the active Writer project after startup or project selection.
  /// The operation is idempotent and commits its three persisted payloads as
  /// one Writer save transaction.
  Future<void> reconcileCurrentProject() async {
    if (ref.read(saveSystemProvider).selectedProjectId == null) return;
    await _commitWriterStateWithoutHistory(
      state,
      detectReconciliationConflicts: true,
    );
  }

  /// Migrates every persisted Writer snapshot and binding baseline in one
  /// shared journal transaction before the selected project becomes editable:
  /// legacy rhythms get their chord track, and every lane its track of the
  /// song.
  Future<void> migratePersistedStrumAnchors() async {
    final saveNotifier = ref.read(saveSystemProvider.notifier);
    final saveState = ref.read(saveSystemProvider);
    final sessions = ref.read(songwriterSessionsProvider.notifier);
    final bindings = ref.read(writerSaveBindingProvider.notifier);
    final settingsDefault =
        ref.read(settingsProvider).defaultNewProjectHarmonyInstrument ??
        HarmonyLaneInstrument.fretboard;
    final defaultsByProject = <String, HarmonyLaneInstrument>{
      for (final folder in saveState.folders)
        if (folder.kind == SaveFolderKind.project)
          folder.id:
              folder.projectConfig?.defaultHarmonyInstrument ?? settingsDefault,
    };
    HarmonyLaneInstrument defaultFor(String? projectId) => projectId == null
        ? settingsDefault
        : defaultsByProject[projectId] ?? settingsDefault;
    SongwriterProjectSnapshot migrate(
      SongwriterProjectSnapshot project,
      String? projectId,
    ) {
      final projectDefault = defaultFor(projectId);
      return assignTrackIds(
        migrateLegacyStrumAnchors(project, projectDefault: projectDefault),
        projectDefault: projectDefault,
      );
    }

    final nextDrafts = {
      for (final entry in sessions.state.entries)
        entry.key: migrate(entry.value, entry.key),
    };
    final nextSaves = [
      for (final save in saveState.saves)
        if (save.snapshot is SongwriterProjectSnapshot)
          save.copyWith(
            snapshot: migrate(
              save.snapshot as SongwriterProjectSnapshot,
              getProjectIdForFolder(saveState.folders, save.folderId),
            ),
          )
        else
          save,
    ];
    final nextBindings = <String, WriterSaveBinding>{};
    var didMigrateBinding = false;
    for (final entry in bindings.state.entries) {
      final binding = entry.value;
      final baselineJson = binding.materializedBaselineJson;
      if (baselineJson == null) {
        nextBindings[entry.key] = binding;
        continue;
      }
      try {
        final baseline = SongwriterProjectSnapshot.fromJson(
          jsonDecode(baselineJson) as Map<String, dynamic>,
        );
        final migrated = migrate(baseline, entry.key);
        final migratedJson = jsonEncode(migrated.toJson());
        nextBindings[entry.key] = migratedJson == baselineJson
            ? binding
            : binding.copyWith(materializedBaselineJson: migratedJson);
        didMigrateBinding = didMigrateBinding || migratedJson != baselineJson;
      } catch (_) {
        // Leave an invalid advisory baseline untouched; the normal recovery
        // and dirty-state paths will continue to handle it as before.
        nextBindings[entry.key] = binding;
      }
    }
    final nextSaveState = saveState.copyWith(saves: nextSaves);
    final hasDraftChanges = !_jsonEqual(
      sessions.state.map((key, value) => MapEntry(key, value.toJson())),
      nextDrafts.map((key, value) => MapEntry(key, value.toJson())),
    );
    final hasSaveChanges = !_jsonEqual(
      saveState.saves.map((save) => save.toJson()).toList(),
      nextSaves.map((save) => save.toJson()).toList(),
    );
    if (!hasDraftChanges && !hasSaveChanges && !didMigrateBinding) return;

    final journalProjectId =
        saveState.selectedProjectId ??
        defaultsByProject.keys.firstOrNull ??
        'strum-anchor-migration';
    await ref
        .read(writerSaveSyncProvider.notifier)
        .commitWriterTransaction(
          projectId: journalProjectId,
          saveSystemState: nextSaveState,
          writerDrafts: nextDrafts,
          writerBindings: {
            for (final entry in nextBindings.entries)
              entry.key: entry.value.toJson(),
          },
          commitMemory: () {
            sessions.commitState(nextDrafts);
            bindings.commitState(nextBindings);
            saveNotifier.state = nextSaveState;
            final selectedId = saveState.selectedProjectId;
            if (selectedId != null && nextDrafts[selectedId] != null) {
              _hydrating = true;
              _applyState(nextDrafts[selectedId]!, persistDraft: false);
              _hydrating = false;
            }
          },
        );
  }

  Future<void> acknowledgeWriterReconciliationConflicts(
    String projectId,
  ) async {
    if (ref.read(saveSystemProvider).selectedProjectId != projectId) return;
    await _commitWriterStateWithoutHistory(
      state,
      clearReconciliationMarkers: true,
    );
    ref.read(writerReconciliationConflictsProvider.notifier).state = ref
        .read(writerReconciliationConflictsProvider)
        .where((conflict) => conflict.projectId != projectId)
        .toList();
  }

  /// Suppresses history while the prepared snapshot is published in memory.
  /// The persistence transaction completes asynchronously; keeping history
  /// suppressed while it drains would discard edits made in the meantime.
  Future<void> _commitWriterStateWithoutHistory(
    SongwriterProjectSnapshot next, {
    Map<String, String> saveNames = const {},
    Map<String, SaveEntry> adoptSaves = const {},
    String? bindSaveId,
    String? rebaselineSaveId,
    bool resetBinding = false,
    bool detectReconciliationConflicts = false,
    bool clearReconciliationMarkers = false,
  }) {
    final wasSuppressed = _suppressHistory;
    _suppressHistory = true;
    try {
      return _commitWriterState(
        next,
        saveNames: saveNames,
        adoptSaves: adoptSaves,
        bindSaveId: bindSaveId,
        rebaselineSaveId: rebaselineSaveId,
        resetBinding: resetBinding,
        detectReconciliationConflicts: detectReconciliationConflicts,
        clearReconciliationMarkers: clearReconciliationMarkers,
      );
    } finally {
      _suppressHistory = wasSuppressed;
    }
  }
}

final songwriterProvider =
    NotifierProvider<SongwriterNotifier, SongwriterProjectSnapshot>(
      SongwriterNotifier.new,
    );
