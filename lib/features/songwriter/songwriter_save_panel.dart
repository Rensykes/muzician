import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/project_config.dart';
import '../../models/save_system.dart';
import '../../models/songwriter.dart';
import '../../schema/rules/save_system_rules.dart';
import '../../store/save_system_store.dart';
import '../../store/settings_store.dart';
import '../../store/songwriter_store.dart';
import '../../theme/studio_theme.dart';
import '../../ui/core/muzician_dialog.dart';
import '../../ui/library_sheet.dart';
import '../../ui/save_browser_panel.dart';
import '../../utils/note_utils.dart';
import '../piano_roll/piano_roll_writer_handoff.dart';
import 'add_to_writer_sheet.dart';

/// Writer's named Writer versions and reusable Section blocks.
///
/// Whole-project loads are restricted to SongwriterProjectSnapshot entries.
/// Section blocks are browsed independently so a Writer-native block can
/// never be loaded as a project.
class SongwriterSavePanel extends ConsumerStatefulWidget {
  /// Optional host-owned handoff. When omitted, this panel opens Add to Writer
  /// for the selected block.
  final ValueChanged<SaveEntry>? onUseInWriter;

  /// Tab to show when the panel opens: 0 for Writer versions, 1 for Section blocks.
  final int initialTabIndex;

  const SongwriterSavePanel({
    super.key,
    this.onUseInWriter,
    this.initialTabIndex = 0,
  }) : assert(initialTabIndex >= 0 && initialTabIndex < 2);

  @override
  ConsumerState<SongwriterSavePanel> createState() =>
      _SongwriterSavePanelState();
}

class _SongwriterSavePanelState extends ConsumerState<SongwriterSavePanel> {
  static const _sectionBlockInstruments = {
    'writer_block',
    'fretboard',
    'piano',
    'piano_roll',
  };

  Future<void> _useInWriter(SaveEntry entry) async {
    final callback = widget.onUseInWriter;
    if (callback != null) {
      callback(entry);
      return;
    }
    if (!_canUseInWriter(entry)) return;
    final added = await showAddToWriterSheet(
      context: context,
      sources: [
        switch (entry.snapshot) {
          WriterBlockSnapshot(:final laneKind) => _blockSource(entry, laneKind),
          _ => savedRollSource(ref, entry),
        },
      ],
    );
    if (added == null || !mounted) return;
    _showFeedback(
      'Added ${entry.name} · ${added.sectionName}, '
      '${sourceBars(added.source, added.bar)}',
    );
  }

  bool _canUseInWriter(SaveEntry entry) => switch (entry.snapshot) {
    WriterBlockSnapshot(:final laneKind) => laneKind != SongLaneKind.harmony,
    _ => isWriterRoll(entry),
  };

  WriterSource _blockSource(SaveEntry entry, SongLaneKind laneKind) {
    final notifier = ref.read(songwriterProvider.notifier);
    return WriterSource(
      label: entry.name,
      laneKind: laneKind,
      add: (placement, _) =>
          notifier.insertWriterBlockFromSave(
            saveId: entry.id,
            sectionId: placement.sectionId,
            laneKind: laneKind,
            startBar: placement.startBar,
            laneId: placement.laneId,
            anchorLaneId: placement.anchorLaneId,
            expectedProjectId: placement.projectId,
            createSectionIfMissing: placement.sectionId == null,
            stagedSectionLengthBars: newWriterSectionBars,
          )
          ? null
          : notifier.lastHarmonyMutationError ??
                'That bar is taken or this save is no longer available.',
    );
  }

  Future<bool> _loadWriterVersion(SaveEntry entry) async {
    final snapshot = entry.snapshot;
    if (snapshot is! SongwriterProjectSnapshot) return false;
    final saveState = ref.read(saveSystemProvider);
    final projectId = saveState.selectedProjectId;
    if (projectId == null) return false;
    final folder = saveState.folders
        .where((candidate) => candidate.id == projectId)
        .firstOrNull;
    final current = folder?.projectConfig ?? const ProjectConfig();
    final differences = <String>[];
    if (snapshot.config.tempo != current.tempo) {
      differences.add('Tempo: ${snapshot.config.tempo} → ${current.tempo} BPM');
    }
    if (snapshot.config.beatsPerBar != current.beatsPerBar ||
        snapshot.config.beatUnit != current.beatUnit) {
      differences.add(
        'Meter: ${snapshot.config.beatsPerBar}/${snapshot.config.beatUnit} → '
        '${current.beatsPerBar}/${current.beatUnit}',
      );
    }
    if (snapshot.config.keyRoot != current.keyRootPc ||
        snapshot.config.keyScaleName != current.keyScaleName) {
      final spelling = ref.read(settingsProvider).noteSpelling;
      String keyLabel(int? root, String? scale) {
        if (root == null) return 'No key';
        final note = formatRootChoiceLabel(
          chromaticNotes[root % chromaticNotes.length],
          spelling: spelling,
        );
        return scale == null ? note : '$note $scale';
      }

      differences.add(
        'Key: ${keyLabel(snapshot.config.keyRoot, snapshot.config.keyScaleName)}'
        ' → ${keyLabel(current.keyRootPc, current.keyScaleName)}',
      );
    }
    if (differences.isNotEmpty) {
      final confirmed = await showStudioDialog<bool>(
        context: context,
        builder: (context) => MuzicianDialog(
          title: 'Project settings differ',
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'This version was saved with different settings. Loading it '
                'keeps the current project settings:',
              ),
              const SizedBox(height: 10),
              for (final difference in differences)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Text('• $difference'),
                ),
            ],
          ),
          actions: [
            MuzicianDialogButton(
              'Cancel',
              onPressed: () => Navigator.pop(context, false),
            ),
            MuzicianDialogButton(
              'Load version',
              emphasis: MuzicianDialogEmphasis.primary,
              onPressed: () => Navigator.pop(context, true),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return false;
    }
    try {
      await ref
          .read(songwriterProvider.notifier)
          .loadProject(snapshot, saveId: entry.id);
    } catch (_) {
      if (mounted) {
        _showFeedback(
          'Could not finish loading this version. Any pending write will be recovered on next launch.',
        );
      }
      return false;
    }
    return mounted;
  }

  void _showFeedback(String message) {
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
    // The message shows on the screen below the Library.
    LibrarySheetScope.maybeOf(context)?.close();
  }

  @override
  Widget build(BuildContext context) {
    final selected = ref.watch(selectedProjectProvider);
    final saveState = ref.watch(saveSystemProvider);
    if (selected == null || selected.kind == SaveFolderKind.dump) {
      return const LibraryProjectRequired(
        title: 'Writer saves',
        message: 'Versions are kept inside a project,\nnot in the Dump.',
        allowDump: false,
      );
    }
    final notifier = ref.read(songwriterProvider.notifier);
    final sheet = LibrarySheetScope.maybeOf(context);
    Widget below(Widget library) => sheet == null
        ? library
        : LibrarySheetScope(
            close: sheet.close,
            headerDrawn: true,
            child: library,
          );

    return DefaultTabController(
      length: 2,
      initialIndex: widget.initialTabIndex,
      child: Column(
        mainAxisSize: MainAxisSize.max,
        children: [
          if (sheet != null)
            LibraryHeader(title: 'Writer saves', detail: selected.name),
          TabBar(
            labelColor: StudioPalette.of(context).sky,
            unselectedLabelColor: StudioPalette.of(context).textSecondary,
            indicatorColor: StudioPalette.of(context).sky,
            dividerColor: StudioPalette.of(context).glassBorder,
            tabs: const [
              Tab(text: 'Versions'),
              Tab(text: 'Section blocks'),
            ],
          ),
          Expanded(
            child: TabBarView(
              children: [
                below(
                  SaveBrowserPanel(
                    rootFolderId: selected.id,
                    instrumentFilter: 'songwriter',
                    captureSnapshot: () => notifier.materializeCurrentContent(),
                    onLoadEntry: _loadWriterVersion,
                    onSaved: (saveId) => notifier.bindNamedSave(saveId),
                  ),
                ),
                below(
                  SaveBrowserPanel(
                    rootFolderId: selected.id,
                    allowedInstruments: _sectionBlockInstruments,
                    onRenameLinkedSave: (saveId, name) =>
                        notifier.renameLinkedSave(saveId: saveId, name: name),
                    onUseInWriter: _useInWriter,
                    canUseInWriter: (entry) =>
                        isFolderInProject(
                          saveState.folders,
                          entry.folderId,
                          selected.id,
                        ) &&
                        _canUseInWriter(entry),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

@visibleForTesting
SongwriterProjectSnapshot songwriterCaptureForTest(ProviderContainer c) =>
    c.read(songwriterProvider);
