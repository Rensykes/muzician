import 'dart:async';

import 'package:flutter/foundation.dart'
    show LicenseEntryWithLineBreaks, LicenseRegistry;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'features/_mockup_shell.dart';
import 'features/fretboard/fretboard_feature.dart';
import 'features/fretboard/fretboard_audition_controls.dart';
import 'features/instrument_shared/instrument_binding.dart';
import 'features/instrument_shared/instrument_screen.dart';
import 'features/instrument_shared/linked_edit.dart';
import 'features/instrument_shared/scale_dock_state.dart';
import 'features/instrument_shared/shared_scale_picker.dart';
import 'ui/core/app_info_panel.dart';
import 'ui/core/shake_feedback_listener.dart';
import 'features/piano/piano_feature.dart';
import 'features/piano/piano_board.dart';
import 'features/piano_roll/piano_roll_screen_v2.dart';
import 'features/songwriter/songwriter_feature.dart';
import 'features/settings/settings_screen.dart';
import 'models/fretboard.dart' show FretboardInputMode, FretboardViewMode;
import 'models/piano.dart' show PianoViewMode;
import 'models/save_system.dart';
import 'store/app_bootstrap.dart';
import 'store/app_icon_sync.dart';
import 'store/persisted_data_recovery_store.dart';
import 'store/fretboard_store.dart';
import 'store/piano_store.dart';
import 'store/project_config_sync.dart';
import 'store/save_system_store.dart';
import 'schema/rules/save_system_rules.dart'
    show getWriterLinksForSave, resolveSaveInProject;
import 'store/settings_store.dart';
import 'store/workspace_navigation_store.dart';
import 'ui/project_chip.dart';
import 'ui/app_navigation.dart';
import 'ui/library_sheet.dart';
import 'store/record_audio_session.dart';
import 'store/audio_recorder_driver_impl.dart';
import 'store/audio_recorder_core.dart';

import 'store/songwriter_audio_sink.dart';
import 'theme/studio_theme.dart';
import 'utils/note_player.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  LicenseRegistry.addLicense(() async* {
    final license = await rootBundle.loadString('assets/fonts/OFL.txt');
    yield LicenseEntryWithLineBreaks(const ['Outfit'], license);
  });
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarBrightness: Brightness.dark,
      statusBarIconBrightness: Brightness.light,
    ),
  );
  runApp(
    ProviderScope(
      overrides: [
        audioRecorderDriverProvider.overrideWith(
          (ref) => RecordPackageDriver(),
        ),
        songwriterAudioClipSinkProvider.overrideWith(
          (ref) => ref.watch(productionSongwriterAudioClipSinkProvider),
        ),
        recordAudioSessionProvider.overrideWithValue(
          const AudioPlayersRecordAudioSession(),
        ),
      ],
      child: const MuzicianApp(),
    ),
  );
}

class MuzicianApp extends ConsumerWidget {
  const MuzicianApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final variant = ref.watch(settingsProvider.select((s) => s.themeVariant));
    return StudioThemeSource(
      variant: variant,
      child: MaterialApp(
        title: 'Muzician',
        debugShowCheckedModeBanner: false,
        theme: StudioTheme.data(variant),
        home: const _AppShell(),
      ),
    );
  }
}

// ── App Shell with bottom navigation ────────────────────────────────────────

class _AppShell extends ConsumerStatefulWidget {
  const _AppShell();

  @override
  ConsumerState<_AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<_AppShell> {
  int _tabIndex = 3;
  final _workspaceStackKey = GlobalKey(debugLabel: 'workspaceStack');
  _LinkedEdit? _linkedEdit;
  bool _hydrating = true;
  StartupRecoveryRequired? _recoveryRequired;
  StartupStorageFailure? _startupFailure;

  @override
  void initState() {
    super.initState();
    Future.microtask(_hydrateAndOpen);
  }

  Future<void> _hydrateAndOpen() async {
    if (!mounted) return;
    setState(() {
      _hydrating = true;
      _recoveryRequired = null;
      _startupFailure = null;
    });
    try {
      await hydrateStores(ref.read);
      await ref.read(dataRecoveryProvider.notifier).hydrate();
    } on StartupRecoveryRequired catch (recovery) {
      if (!mounted) return;
      setState(() {
        _hydrating = false;
        _recoveryRequired = recovery;
      });
      return;
    } on StartupStorageFailure catch (failure) {
      if (!mounted) return;
      setState(() {
        _hydrating = false;
        _startupFailure = failure;
      });
      return;
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _hydrating = false;
        _startupFailure = StartupStorageFailure(
          'Could not load saved workspaces. Try again.',
          error,
        );
      });
      return;
    }

    // The icon follows the theme the user chose, known only from here on.
    ref.read(appIconSyncProvider);
    // Audio preview is optional and can take longer than workspace hydration.
    unawaited(
      NotePlayer.instance.init().catchError((
        Object error,
        StackTrace stackTrace,
      ) {
        debugPrint('NotePlayer initialization failed: $error\n$stackTrace');
      }),
    );
    try {
      // Mount the project config syncer after all persisted stores are ready.
      ref.read(projectConfigSyncProvider);
    } catch (_) {
      // A sync issue should not keep already hydrated workspaces inaccessible.
    }
    if (!mounted) return;
    setState(() {
      _tabIndex = contentWorkspaceTabForPreference(
        ref.read(settingsProvider).lastContentWorkspace,
      );
      _hydrating = false;
    });
  }

  Future<void> _startFreshFromRecovery() async {
    final recovery = _recoveryRequired;
    if (recovery == null) return;
    setState(() {
      _hydrating = true;
      _recoveryRequired = null;
      _startupFailure = null;
    });
    try {
      await ref
          .read(dataRecoveryProvider.notifier)
          .preserveAndClear(recovery.payloads);
    } on StartupStorageFailure catch (failure) {
      if (!mounted) return;
      setState(() {
        _hydrating = false;
        _startupFailure = failure;
      });
      return;
    }
    await _hydrateAndOpen();
  }

  @override
  Widget build(BuildContext context) {
    final selectedProjectId = ref.watch(
      saveSystemProvider.select((state) => state.selectedProjectId),
    );
    ref.listen<String?>(
      saveSystemProvider.select((state) => state.selectedProjectId),
      (previous, next) {
        if (_linkedEdit != null && _linkedEdit?.projectId != next) {
          _clearLinkedEditTarget();
        }
      },
    );
    final linkedEdit = _linkedEdit;
    if (linkedEdit != null) {
      ref.listen<bool>(
        saveSystemProvider.select(
          (state) =>
              state.selectedProjectId == linkedEdit.projectId &&
              getWriterLinksForSave(
                state,
                linkedEdit.projectId,
                linkedEdit.saveId,
              ).isNotEmpty,
        ),
        (previous, hasWriterLink) {
          if (!hasWriterLink && _linkedEdit == linkedEdit) {
            _clearLinkedEditTarget();
          }
        },
      );
    }
    _LinkedEdit? editOn(AppWorkspace workspace) =>
        linkedEdit?.workspace == workspace &&
            linkedEdit?.projectId == selectedProjectId
        ? linkedEdit
        : null;
    final showNavigation =
        !(_hydrating || _recoveryRequired != null || _startupFailure != null);
    ref.listen(workspaceNavigationProvider, (_, request) {
      if (request != null && showNavigation) _setTab(request.workspace.index);
    });
    final railMode =
        showNavigation && useNavigationRail(MediaQuery.sizeOf(context));
    final destinations = _navDestinations();
    final workspaces = KeyedSubtree(
      key: _workspaceStackKey,
      child: IndexedStack(
        index: _tabIndex,
        children: [
          _FretboardScreen(
            linkedEdit: editOn(AppWorkspace.fretboard),
            onLinkedEditEnd: _clearLinkedEditTarget,
            onDifferentSaveLoaded: _onInstrumentSaveLoaded,
          ),
          _PianoScreen(
            linkedEdit: editOn(AppWorkspace.piano),
            onLinkedEditEnd: _clearLinkedEditTarget,
            onDifferentSaveLoaded: _onInstrumentSaveLoaded,
          ),
          const PianoRollScreenV2(),

          SongwriterScreen(
            onEditInstrumentSave: _openLinkedSaveInInstrument,
            onShowInstrumentSave: _showSaveInInstrument,
          ),
          const SettingsScreen(key: ValueKey('settings_screen')),
        ],
      ),
    );
    return ShakeFeedbackListener(
      screenLabel: _screenLabelForTab(_tabIndex),
      // Startup, recovery and failure views are not a workspace: a shake
      // there would report a tab the user never reached.
      enabled: showNavigation,
      child: Scaffold(
        body: !showNavigation
            ? _buildStartupView()
            : railMode
            ? Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  StudioNavigationRail(
                    destinations: destinations,
                    selectedIndex: _tabIndex,
                  ),
                  Expanded(
                    child: MediaQuery.removePadding(
                      context: context,
                      removeLeft: true,
                      child: SafeArea(
                        top: false,
                        left: false,
                        right: false,
                        child: workspaces,
                      ),
                    ),
                  ),
                ],
              )
            : workspaces,
        bottomNavigationBar: showNavigation && !railMode
            ? StudioBottomNavBar(
                destinations: destinations,
                selectedIndex: _tabIndex,
              )
            : null,
      ),
    );
  }

  /// The diagnostics screen name for the tab currently shown in the shell.
  String _screenLabelForTab(int tabIndex) =>
      tabIndex >= 0 && tabIndex < contentWorkspaceNames.length
      ? contentWorkspaceNames[tabIndex]
      : 'settings';

  List<AppNavDestination> _navDestinations() => [
    AppNavDestination(
      tabIndex: 0,
      icon: Icons.music_note,
      label: 'Fretboard',
      onTap: () => _setTab(0),
    ),
    AppNavDestination(
      tabIndex: 1,
      icon: Icons.piano,
      label: 'Piano',
      onTap: () => _setTab(1),
    ),
    AppNavDestination(
      tabIndex: 2,
      icon: Icons.bar_chart_rounded,
      label: 'Roll',
      onTap: () => _setTab(2),
    ),
    AppNavDestination(
      tabIndex: 3,
      icon: Icons.edit_outlined,
      label: 'Writer',
      onTap: () => _setTab(3),
    ),
    AppNavDestination(
      tabIndex: 4,
      icon: Icons.settings_outlined,
      label: 'Settings',
      onTap: () => _setTab(4),
      pinnedToBottom: true,
    ),
  ];

  Widget _buildStartupView() {
    final recovery = _recoveryRequired;
    final failure = _startupFailure;
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: StudioPalette.of(context).gradientColors,
        ),
      ),
      child: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: recovery != null
                  ? _StartupRecoveryPrompt(
                      payloads: recovery.payloads,
                      onRetry: _hydrateAndOpen,
                      onStartFresh: _startFreshFromRecovery,
                    )
                  : failure != null
                  ? _StartupFailurePrompt(
                      message: failure.message,
                      onRetry: _hydrateAndOpen,
                    )
                  : Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        CircularProgressIndicator(),
                        SizedBox(height: 20),
                        Text(
                          'Loading your workspaces…',
                          style: TextStyle(
                            color: StudioPalette.of(context).textPrimary,
                            fontSize: 16,
                          ),
                        ),
                      ],
                    ),
            ),
          ),
        ),
      ),
    );
  }

  void _setTab(int index) {
    if (index != _tabIndex) {
      HapticFeedback.selectionClick();
      setState(() => _tabIndex = index);
      final workspace = contentWorkspacePreferenceForTab(index);
      if (workspace != null) {
        ref
            .read(settingsProvider.notifier)
            .setLastContentWorkspace(workspace)
            .catchError((_) {});
      }
    }
  }

  void _clearLinkedEditTarget() {
    if (_linkedEdit != null) setState(() => _linkedEdit = null);
  }

  void _onInstrumentSaveLoaded(String saveId) {
    if (_linkedEdit != null && saveId != _linkedEdit?.saveId) {
      _clearLinkedEditTarget();
    }
  }

  /// Loads a save's shape into its instrument to look at it. Unlike
  /// [_openLinkedSaveInInstrument] it starts no linked edit: changes stay in
  /// the instrument until saved there.
  void _showSaveInInstrument(SaveEntry entry) {
    final snapshot = entry.snapshot is HarmonyChordSnapshot
        ? (entry.snapshot as HarmonyChordSnapshot).instrumentState
        : entry.snapshot;
    switch (snapshot) {
      case FretboardSnapshot():
        _clearLinkedEditTarget();
        loadFretboardSnapshot(ref, snapshot);
        _setTab(0);
      case PianoSnapshot():
        _clearLinkedEditTarget();
        loadPianoSnapshot(ref, snapshot);
        _setTab(1);
      default:
        return;
    }
  }

  void _openLinkedSaveInInstrument(SaveEntry requested) {
    final saveState = ref.read(saveSystemProvider);
    final projectId = saveState.selectedProjectId;
    final canonical = projectId == null
        ? null
        : resolveSaveInProject(saveState, projectId, requested.id);
    if (projectId == null ||
        canonical == null ||
        getWriterLinksForSave(saveState, projectId, requested.id).isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('This linked Writer save is unavailable.'),
        ),
      );
      return;
    }

    final snapshot = canonical.snapshot is HarmonyChordSnapshot
        ? (canonical.snapshot as HarmonyChordSnapshot).instrumentState
        : canonical.snapshot;
    switch (snapshot) {
      case FretboardSnapshot():
        loadFretboardSnapshot(ref, snapshot);
        setState(
          () => _linkedEdit = _LinkedEdit(
            saveId: canonical.id,
            projectId: projectId,
            workspace: AppWorkspace.fretboard,
          ),
        );
        _setTab(0);
      case PianoSnapshot():
        loadPianoSnapshot(ref, snapshot);
        setState(
          () => _linkedEdit = _LinkedEdit(
            saveId: canonical.id,
            projectId: projectId,
            workspace: AppWorkspace.piano,
          ),
        );
        _setTab(1);
      default:
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'This linked save cannot be edited in Fretboard or Piano.',
            ),
          ),
        );
    }
  }
}

/// One edit of a Writer chord on an instrument. Compared by identity: opening
/// the same chord again is another edit.
class _LinkedEdit {
  _LinkedEdit({
    required this.saveId,
    required this.projectId,
    required this.workspace,
  });

  final String saveId;
  final String projectId;
  final AppWorkspace workspace;
}

class _StartupFailurePrompt extends StatelessWidget {
  const _StartupFailurePrompt({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(
        Icons.storage_rounded,
        color: StudioPalette.of(context).orange,
        size: 42,
      ),
      const SizedBox(height: 14),
      Text(
        'Could not load your workspaces',
        textAlign: TextAlign.center,
        style: TextStyle(
          color: StudioPalette.of(context).textPrimary,
          fontSize: 20,
          fontWeight: FontWeight.w700,
        ),
      ),
      const SizedBox(height: 8),
      Text(
        message,
        textAlign: TextAlign.center,
        style: TextStyle(color: StudioPalette.of(context).textSecondary),
      ),
      const SizedBox(height: 20),
      FilledButton.icon(
        onPressed: onRetry,
        icon: const Icon(Icons.refresh),
        label: const Text('Retry'),
      ),
    ],
  );
}

class _StartupRecoveryPrompt extends StatelessWidget {
  const _StartupRecoveryPrompt({
    required this.payloads,
    required this.onRetry,
    required this.onStartFresh,
  });

  final List<MalformedPersistedPayload> payloads;
  final VoidCallback onRetry;
  final VoidCallback onStartFresh;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(
        Icons.warning_amber_rounded,
        color: StudioPalette.of(context).orange,
        size: 42,
      ),
      const SizedBox(height: 14),
      Text(
        'Some saved data could not be read',
        textAlign: TextAlign.center,
        style: TextStyle(
          color: StudioPalette.of(context).textPrimary,
          fontSize: 20,
          fontWeight: FontWeight.w700,
        ),
      ),
      const SizedBox(height: 8),
      Text(
        '${payloads.length} saved item${payloads.length == 1 ? '' : 's'} need recovery. '
        'The original data is still intact.',
        textAlign: TextAlign.center,
        style: TextStyle(color: StudioPalette.of(context).textSecondary),
      ),
      const SizedBox(height: 18),
      for (final payload in payloads)
        Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Text(
            payload.storageKey,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: StudioPalette.of(context).textMuted,
              fontSize: 12,
            ),
          ),
        ),
      const SizedBox(height: 18),
      Wrap(
        alignment: WrapAlignment.center,
        spacing: 12,
        runSpacing: 8,
        children: [
          OutlinedButton.icon(
            onPressed: onRetry,
            icon: const Icon(Icons.refresh),
            label: const Text('Retry'),
          ),
          FilledButton.icon(
            onPressed: onStartFresh,
            icon: const Icon(Icons.restart_alt),
            label: const Text('Start fresh'),
          ),
        ],
      ),
      const SizedBox(height: 10),
      Text(
        'Start fresh first copies the original data to Settings → Data Recovery.',
        textAlign: TextAlign.center,
        style: TextStyle(
          color: StudioPalette.of(context).textMuted,
          fontSize: 12,
        ),
      ),
    ],
  );
}

/// The strip of [edit], when this instrument holds one.
Widget? _linkedEditStrip(
  WidgetRef ref,
  InstrumentBinding binding,
  _LinkedEdit? edit,
  VoidCallback onEnd,
) => edit == null
    ? null
    : LinkedEditStrip(
        key: ObjectKey(edit),
        binding: binding,
        projectId: edit.projectId,
        saveId: edit.saveId,
        onBack: () => ref
            .read(workspaceNavigationProvider.notifier)
            .open(AppWorkspace.writer),
        onEnd: onEnd,
      );

class _HelpButton extends StatelessWidget {
  const _HelpButton({required this.label, required this.tab});

  final String label;

  /// The page of the shared help it opens.
  final int tab;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: label,
    excludeFromSemantics: true,
    child: Semantics(
      label: label,
      button: true,
      child: IconBtn(
        icon: Icons.help_outline_rounded,
        onTap: () => showAppInfoPanel(context, initialTab: tab),
      ),
    ),
  );
}

// ── Fretboard Screen ────────────────────────────────────────────────────────

class _FretboardScreen extends ConsumerStatefulWidget {
  const _FretboardScreen({
    required this.linkedEdit,
    required this.onLinkedEditEnd,
    required this.onDifferentSaveLoaded,
  });

  final _LinkedEdit? linkedEdit;
  final VoidCallback onLinkedEditEnd;
  final ValueChanged<String> onDifferentSaveLoaded;

  @override
  ConsumerState<_FretboardScreen> createState() => _FretboardScreenState();
}

class _FretboardScreenState extends ConsumerState<_FretboardScreen> {
  @override
  Widget build(BuildContext context) {
    final state = ref.watch(fretboardProvider);
    final notifier = ref.read(fretboardProvider.notifier);
    final activeScale = ref.watch(activeScaleProvider);
    final activeChord = ref.watch(activeChordProvider);
    final chordCommitted = ref.watch(fretboardChordCommittedProvider);
    final scaleInfo = resolveScaleDockState(ref, activeScale);
    final chordOffKey = ref.watch(fretboardBinding.chordOffKey);

    return InstrumentScreen(
      binding: fretboardBinding,
      title: 'Fretboard',
      appBarChipLabel: null,
      projectContext: const ProjectChip(),
      voicingsBuilder: (_) => const ChordVoicingPicker(),
      setupBuilder: (_) =>
          const _FretSettingsSheetContent(closeAfterClear: false),
      onSaveRequested: () => showLibrarySheet(
        context: context,
        child: FretboardSavePanel(
          linkedEditSaveId: widget.linkedEdit?.saveId,
          onDifferentSaveLoaded: widget.onDifferentSaveLoaded,
        ),
      ),
      auditionControls: const FretboardAuditionControls(),
      appBarActions: [_HelpButton(label: 'Fretboard help', tab: 0)],
      studioControls: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Wrap(
          spacing: 4,
          children: [
            InstrumentModeMenu<FretboardInputMode>(
              key: const Key('instrumentInputMode'),
              label: 'Input mode',
              current: state.inputMode,
              onSelect: notifier.setInputMode,
              options: const [
                (FretboardInputMode.free, 'Free', 'Multiple notes per string'),
                (FretboardInputMode.chord, 'Chord', 'One note per string'),
              ],
            ),
            InstrumentModeMenu<FretboardViewMode>(
              key: const Key('instrumentViewMode'),
              label: 'View mode',
              current: state.viewMode,
              onSelect: notifier.setViewMode,
              options: const [
                (FretboardViewMode.exact, 'Full', 'Show all note labels'),
                (
                  FretboardViewMode.exactFocus,
                  'Solo',
                  'Show selected note labels only',
                ),
              ],
            ),
          ],
        ),
      ),
      modeSegment: ModeSegment<FretboardInputMode>(
        current: state.inputMode,
        onSelect: notifier.setInputMode,
        options: const [
          (FretboardInputMode.free, Icons.touch_app_rounded, 'Free'),
          (FretboardInputMode.chord, Icons.library_music_rounded, 'Chord'),
        ],
      ),
      board: const GlassFrame(
        padding: EdgeInsets.symmetric(horizontal: 4, vertical: 4),
        child: GuitarFretboard(
          hideToolbar: true,
          palette: FretboardPalette.graphite,
        ),
      ),
      boardHeight: fretboardBoardHeight,
      emptyTitle: 'Tap the fretboard to begin',
      emptySubtitle:
          'Selected notes turn into detected chords and scales here.',
      detectionKey: const ValueKey('fret-detect'),
      linkedEdit: _linkedEditStrip(
        ref,
        fretboardBinding,
        widget.linkedEdit,
        widget.onLinkedEditEnd,
      ),
      scaleHasValue: scaleInfo.hasValue,
      scaleLabel: scaleInfo.label,
      scaleOffKey: chordOffKey,
      chordHasValue: activeChord != null || chordCommitted,
      onScalePanelRequested: () => showWidgetSheet(
        context: context,
        title: 'Scale',
        child: SharedScalePicker(binding: fretboardBinding),
      ),
      onChordPanelRequested: () => showWidgetSheet(
        context: context,
        title: 'Chord voicings',
        child: const Padding(
          padding: EdgeInsets.symmetric(horizontal: 16),
          child: ChordVoicingPicker(),
        ),
      ),
    );
  }
}

// ── Fret Settings Sheet Content ─────────────────────────────────────────────

class _FretSettingsSheetContent extends ConsumerWidget {
  const _FretSettingsSheetContent({this.closeAfterClear = true});

  final bool closeAfterClear;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(fretboardProvider);
    final notifier = ref.read(fretboardProvider.notifier);
    final hasFilters =
        state.selectedCells.isNotEmpty ||
        state.highlightedNotes.isNotEmpty ||
        state.focusedNotes.isNotEmpty;
    final studio = StudioPalette.of(context).isStudio;
    void clearSelections() {
      HapticFeedback.mediumImpact();
      notifier.clearSelectedNotes();
      notifier.setHighlightedNotes([]);
      ref.read(activeScaleProvider.notifier).state = null;
      ref.read(activeChordProvider.notifier).state = null;
      ref.read(fretboardChordCommittedProvider.notifier).state = false;
      if (closeAfterClear) Navigator.of(context).maybePop();
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (hasFilters && !studio) ...[
            ClearAllButton(onClear: clearSelections),
            const SizedBox(height: 16),
          ],
          if (!studio) ...[
            const _TuneSectionLabel('View mode'),
            ModeSegment<FretboardViewMode>(
              current: state.viewMode,
              onSelect: notifier.setViewMode,
              options: const [
                (FretboardViewMode.exact, Icons.visibility_rounded, 'Full'),
                (
                  FretboardViewMode.exactFocus,
                  Icons.center_focus_strong_rounded,
                  'Solo',
                ),
              ],
            ),
            SizedBox(height: studio ? 8 : 16),
          ],
          const _TuneSectionLabel('Tuning'),
          const TuningSelector(),
          SizedBox(height: studio ? 8 : 16),
          if (!studio) const _TuneSectionLabel('Capo'),
          const CapoControl(),
          if (hasFilters && studio) ...[
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                key: const Key('instrumentClearAllSelections'),
                onPressed: clearSelections,
                style: TextButton.styleFrom(
                  foregroundColor: StudioPalette.of(context).red,
                  minimumSize: const Size(44, 44),
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                ),
                icon: const Icon(Icons.delete_sweep_outlined, size: 18),
                label: const Text('Clear all selections'),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

// ── Tune Section Label ──────────────────────────────────────────────────────

class _TuneSectionLabel extends StatelessWidget {
  final String label;
  const _TuneSectionLabel(this.label);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(
        4,
        StudioPalette.of(context).isStudio ? 4 : 8,
        4,
        6,
      ),
      child: Text(
        label.toUpperCase(),
        style: TextStyle(
          color: StudioPalette.of(context).textMuted,
          fontSize: 10,
          fontWeight: FontWeight.w700,
          letterSpacing: 1.2,
        ),
      ),
    );
  }
}

// ── Piano Screen ────────────────────────────────────────────────────────────

class _PianoScreen extends ConsumerStatefulWidget {
  const _PianoScreen({
    required this.linkedEdit,
    required this.onLinkedEditEnd,
    required this.onDifferentSaveLoaded,
  });

  final _LinkedEdit? linkedEdit;
  final VoidCallback onLinkedEditEnd;
  final ValueChanged<String> onDifferentSaveLoaded;

  @override
  ConsumerState<_PianoScreen> createState() => _PianoScreenState();
}

class _PianoScreenState extends ConsumerState<_PianoScreen> {
  @override
  Widget build(BuildContext context) {
    final activeScale = ref.watch(pianoActiveScaleProvider);
    final activeChord = ref.watch(pianoActiveChordProvider);
    final chordCommitted = ref.watch(pianoChordCommittedProvider);
    final scaleInfo = resolveScaleDockState(ref, activeScale);
    final chordOffKey = ref.watch(pianoBinding.chordOffKey);

    return InstrumentScreen(
      binding: pianoBinding,
      title: 'Piano',
      appBarChipLabel: null,
      projectContext: const ProjectChip(),
      voicingsBuilder: (_) => const PianoChordPicker(),
      setupBuilder: (_) =>
          const _PianoSettingsSheetContent(closeAfterClear: false),
      onSaveRequested: () => showLibrarySheet(
        context: context,
        child: PianoSavePanel(
          linkedEditSaveId: widget.linkedEdit?.saveId,
          onDifferentSaveLoaded: widget.onDifferentSaveLoaded,
        ),
      ),
      appBarActions: [_HelpButton(label: 'Piano help', tab: 1)],
      studioControls: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Align(
          alignment: Alignment.centerLeft,
          child: InstrumentModeMenu<PianoViewMode>(
            key: const Key('instrumentViewMode'),
            label: 'View mode',
            current: ref.watch(pianoProvider).viewMode,
            onSelect: ref.read(pianoProvider.notifier).setViewMode,
            options: const [
              (PianoViewMode.exact, 'Full', 'Show all note labels'),
              (
                PianoViewMode.exactFocus,
                'Solo',
                'Show selected note labels only',
              ),
            ],
          ),
        ),
      ),
      board: const PianoBoard(),
      boardHeight: pianoKeyboardHeight,
      flowBoardExtraHeight: pianoOverviewExtraHeight,
      emptyTitle: 'Tap the keyboard to begin',
      emptySubtitle:
          'Selected notes turn into detected chords and scales here.',
      detectionKey: const ValueKey('piano-detect'),
      linkedEdit: _linkedEditStrip(
        ref,
        pianoBinding,
        widget.linkedEdit,
        widget.onLinkedEditEnd,
      ),
      scaleHasValue: scaleInfo.hasValue,
      scaleLabel: scaleInfo.label,
      scaleOffKey: chordOffKey,
      chordHasValue: activeChord != null || chordCommitted,
      onScalePanelRequested: () => showWidgetSheet(
        context: context,
        title: 'Scale',
        child: SharedScalePicker(binding: pianoBinding),
      ),
      onChordPanelRequested: () => showWidgetSheet(
        context: context,
        title: 'Chords',
        child: const Padding(
          padding: EdgeInsets.symmetric(horizontal: 16),
          child: PianoChordPicker(),
        ),
      ),
    );
  }
}

// ── Piano Settings Sheet Content ────────────────────────────────────────────

class _PianoSettingsSheetContent extends ConsumerWidget {
  const _PianoSettingsSheetContent({this.closeAfterClear = true});

  final bool closeAfterClear;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(pianoProvider);
    final notifier = ref.read(pianoProvider.notifier);
    final hasFilters =
        state.selectedKeys.isNotEmpty ||
        state.highlightedNotes.isNotEmpty ||
        state.focusedNotes.isNotEmpty;
    final studio = StudioPalette.of(context).isStudio;
    void clearSelections() {
      HapticFeedback.mediumImpact();
      notifier.clearSelectedNotes();
      notifier.setHighlightedNotes([]);
      ref.read(pianoActiveScaleProvider.notifier).state = null;
      ref.read(pianoActiveChordProvider.notifier).state = null;
      ref.read(pianoChordCommittedProvider.notifier).state = false;
      if (closeAfterClear) Navigator.of(context).maybePop();
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (hasFilters && !studio) ...[
            ClearAllButton(onClear: clearSelections),
            const SizedBox(height: 16),
          ],
          if (!studio) ...[
            const _TuneSectionLabel('View mode'),
            ModeSegment<PianoViewMode>(
              current: state.viewMode,
              onSelect: notifier.setViewMode,
              options: const [
                (PianoViewMode.exact, Icons.visibility_rounded, 'Full'),
                (
                  PianoViewMode.exactFocus,
                  Icons.center_focus_strong_rounded,
                  'Solo',
                ),
              ],
            ),
            SizedBox(height: studio ? 8 : 16),
          ],
          if (!studio) const _TuneSectionLabel('Range'),
          const PianoRangeSelector(),
          if (hasFilters && studio) ...[
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                key: const Key('instrumentClearAllSelections'),
                onPressed: clearSelections,
                style: TextButton.styleFrom(
                  foregroundColor: StudioPalette.of(context).red,
                  minimumSize: const Size(44, 44),
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                ),
                icon: const Icon(Icons.delete_sweep_outlined, size: 18),
                label: const Text('Clear all selections'),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
