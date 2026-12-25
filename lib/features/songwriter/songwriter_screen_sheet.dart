/// Notation-Sheet (lead-sheet inspired) — the sole Writer layout.
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/songwriter.dart';
import '../../models/save_system.dart';
import '../../store/save_system_store.dart';
import '../../store/writer_save_binding_store.dart';
import '../../ui/library_sheet.dart';
import '../../store/songwriter_playback_store.dart';
import '../../store/songwriter_stretch_controller.dart';
import 'writer_save_choice_dialog.dart';
import '../../store/songwriter_store.dart';
import '../../ui/core/coach_overlay.dart';
import 'songwriter_coach_steps.dart';
import '../../theme/studio_theme.dart';
import 'songwriter_header.dart';
import 'songwriter_import_flow.dart';
import 'songwriter_save_panel.dart';
import 'songwriter_structure_editor.dart';
import 'songwriter_play_along.dart';
import '../../store/songwriter_practice_store.dart';
import 'songwriter_flow_preview.dart';
import '../../store/songwriter_view_store.dart';
import 'songwriter_add_lane.dart';
import 'songwriter_section_heading.dart';
import 'songwriter_section_instance.dart';

export 'songwriter_bar_actions.dart'
    show BarAction, BarChordLinks, showBarActionSheet;

class SongwriterScreenSheet extends ConsumerStatefulWidget {
  const SongwriterScreenSheet({
    super.key,
    this.onEditInstrumentSave,
    this.onShowInstrumentSave,
    this.onEditMelodyPerformance,
  });

  final ValueChanged<SaveEntry>? onEditInstrumentSave;

  /// Shows a Harmony save's shape in its instrument without a linked edit,
  /// e.g. a sub-bar chord of an imported bar.
  final ValueChanged<SaveEntry>? onShowInstrumentSave;
  final ValueChanged<String>? onEditMelodyPerformance;

  @override
  ConsumerState<SongwriterScreenSheet> createState() =>
      _SongwriterScreenSheetState();
}

class _SongwriterScreenSheetState extends ConsumerState<SongwriterScreenSheet> {
  final _coachKeys = WriterCoachKeys();

  void _openSaveLoad(BuildContext context, {int initialTabIndex = 0}) {
    showLibrarySheet(
      context: context,
      child: SongwriterSavePanel(initialTabIndex: initialTabIndex),
    );
  }

  Future<void> _saveProject(BuildContext ctx) async {
    final projectId = ref.read(saveSystemProvider).selectedProjectId;
    if (projectId == null) return;
    final binding = ref.read(writerSaveBindingProvider)[projectId];
    final id = binding?.activeSaveId;
    SaveEntry? entry;
    if (id != null) {
      for (final s in ref.read(saveSystemProvider).saves) {
        if (s.id == id) {
          entry = s;
          break;
        }
      }
    }
    if (entry == null) {
      _openSaveLoad(ctx);
      return;
    }
    if (binding!.alwaysOverwrite) {
      await _overwrite(entry);
      return;
    }
    final choice = await showWriterSaveChoiceDialog(ctx, saveName: entry.name);
    if (!mounted) return;
    if (choice == null) return;
    if (choice.action == WriterSaveAction.saveAsNew) {
      // ignore: use_build_context_synchronously
      _openSaveLoad(context);
      return;
    }
    if (choice.dontAskAgain) {
      ref
          .read(writerSaveBindingProvider.notifier)
          .setAlwaysOverwrite(projectId, true);
    }
    await _overwrite(entry);
  }

  Future<void> _overwrite(SaveEntry entry) async {
    final saved = await ref
        .read(songwriterProvider.notifier)
        .overwriteNamedSave(entry.id);
    if (!mounted) return;
    if (!saved) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        const SnackBar(content: Text('Could not save this Writer version.')),
      );
      return;
    }
    HapticFeedback.mediumImpact();
    final messenger = ScaffoldMessenger.maybeOf(context);
    messenger?.showSnackBar(
      const SnackBar(content: Text('Saved'), duration: Duration(seconds: 1)),
    );
  }

  void _openStructure(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: StudioRouteTheme.builder(
          context,
          (_) => const SongwriterStructureEditor(),
        ),
        fullscreenDialog: true,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(songwriterStretchTempoWatcherProvider);
    final project = ref.watch(songwriterProvider);
    final notifier = ref.read(songwriterProvider.notifier);
    final flow = StudioPalette.of(context).isStudio;
    final selectedProjectId = ref.watch(
      saveSystemProvider.select((saveState) => saveState.selectedProjectId),
    );
    final playAlongOpen = ref.watch(
      songwriterPracticeProvider.select((practice) => practice.open),
    );
    final reconciliationConflicts = ref
        .watch(writerReconciliationConflictsProvider)
        .where((conflict) => conflict.projectId == selectedProjectId)
        .toList();
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: StudioPalette.of(context).gradientColors,
        ),
      ),
      child: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            KeyedSubtree(
              key: _coachKeys.header,
              child: SongwriterHeader(
                onOpenSaveLoad: () => _openSaveLoad(context),
                onOpenStructure: () => _openStructure(context),
                onStartTour: () =>
                    startCoachTour(context, writerCoachSteps(_coachKeys)),
                onSave: () => _saveProject(context),
                onImport: () => showWriterImportFlow(context, ref),
              ),
            ),
            if (reconciliationConflicts.isNotEmpty && selectedProjectId != null)
              MaterialBanner(
                key: const Key('writerReconciliationConflictBanner'),
                backgroundColor: StudioPalette.of(context).orange
                    .withValues(alpha: 0.10),
                forceActionsBelow: true,
                content: Text(
                  reconciliationConflicts.length == 1
                      ? 'A Writer block had two saved versions. Both were kept, and the arrangement uses the recovered version.'
                      : '${reconciliationConflicts.length} Writer blocks had two saved versions. Both were kept, and the arrangement uses the recovered versions.',
                  style: TextStyle(
                    color: StudioPalette.of(context).textPrimary,
                  ),
                ),
                actions: [
                  TextButton(
                    key: const Key('writerReconciliationReviewSaves'),
                    onPressed: () async {
                      await notifier.acknowledgeWriterReconciliationConflicts(
                        selectedProjectId,
                      );
                      if (!context.mounted) return;
                      _openSaveLoad(context, initialTabIndex: 1);
                    },
                    child: const Text('Review both versions'),
                  ),
                ],
              ),
            if (playAlongOpen) const SongwriterPlayAlongPanel(),
            Expanded(
              child: KeyedSubtree(
                key: _coachKeys.body,
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final twoColumns =
                        constraints.maxWidth >= 1100 &&
                        project.sections.length > 1;
                    final wide = flow && constraints.maxWidth >= 1000;
                    final inset = wide
                        ? 32.0
                        : (constraints.maxWidth < 700 ? 16.0 : 24.0);
                    final columnWidth = twoColumns
                        ? (constraints.maxWidth - 2 * inset - 24) / 2
                        : null;
                    if (flow && project.sections.isEmpty) {
                      return _FlowStart(
                        key: _coachKeys.addSection,
                        onAdd: () =>
                            notifier.addSection(label: null, lengthBars: 8),
                        onImport: () => showWriterImportFlow(context, ref),
                      );
                    }
                    return ListView(
                      padding: EdgeInsets.fromLTRB(
                        inset,
                        wide ? 20 : 4,
                        inset,
                        80,
                      ),
                      children: [
                        if (project.sections.isEmpty)
                          _EmptyState(
                            key: const Key('songwriterEmptyHint'),
                            onImport: () => showWriterImportFlow(context, ref),
                            onAddSection: () =>
                                notifier.addSection(label: null, lengthBars: 8),
                          ),
                        if (project.sections.length > 1 && !flow)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: Wrap(
                              children: [
                                TextButton.icon(
                                  key: const Key('writerCollapseAllSections'),
                                  style: TextButton.styleFrom(
                                    minimumSize: const Size(44, 44),
                                    foregroundColor: StudioPalette.of(context)
                                        .textSecondary,
                                  ),
                                  icon: const Icon(Icons.unfold_less, size: 18),
                                  label: const Text('Collapse all'),
                                  onPressed: () => ref
                                      .read(
                                        writerCollapsedSectionsProvider
                                            .notifier,
                                      )
                                      .collapseAll(
                                        project.sections.map((s) => s.id),
                                      ),
                                ),
                                TextButton.icon(
                                  key: const Key('writerExpandAllSections'),
                                  style: TextButton.styleFrom(
                                    minimumSize: const Size(44, 44),
                                    foregroundColor: StudioPalette.of(context)
                                        .textSecondary,
                                  ),
                                  icon: const Icon(Icons.unfold_more, size: 18),
                                  label: const Text('Expand all'),
                                  onPressed: () => ref
                                      .read(
                                        writerCollapsedSectionsProvider
                                            .notifier,
                                      )
                                      .expandAll(),
                                ),
                              ],
                            ),
                          ),
                        if (twoColumns)
                          // Wide layout: sections flow in two columns.
                          Wrap(
                            spacing: 24,
                            runSpacing: 24,
                            children: [
                              for (final section in project.sections)
                                SizedBox(
                                  width: columnWidth,
                                  child: _SectionSheet(
                                    sectionId: section.id,
                                    onEditInstrumentSave:
                                        widget.onEditInstrumentSave,
                                    onShowInstrumentSave:
                                        widget.onShowInstrumentSave,
                                    onEditMelodyPerformance:
                                        widget.onEditMelodyPerformance,
                                  ),
                                ),
                            ],
                          )
                        else
                          for (final section in project.sections)
                            Padding(
                              padding: EdgeInsets.only(bottom: flow ? 10 : 24),
                              child: _SectionSheet(
                                sectionId: section.id,
                                onEditInstrumentSave:
                                    widget.onEditInstrumentSave,
                                onShowInstrumentSave:
                                    widget.onShowInstrumentSave,
                                onEditMelodyPerformance:
                                    widget.onEditMelodyPerformance,
                              ),
                            ),
                        Padding(
                          padding: const EdgeInsets.only(top: 12),
                          child: KeyedSubtree(
                            key: _coachKeys.addSection,
                            child: _AddSectionRule(
                              key: const Key('songwriterAddSection'),
                              onTap: () {
                                HapticFeedback.lightImpact();
                                notifier.addSection(label: null, lengthBars: 8);
                              },
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SectionSheet extends ConsumerWidget {
  const _SectionSheet({
    required this.sectionId,
    this.onEditInstrumentSave,
    this.onShowInstrumentSave,
    this.onEditMelodyPerformance,
  });
  final String sectionId;
  final ValueChanged<SaveEntry>? onEditInstrumentSave;
  final ValueChanged<SaveEntry>? onShowInstrumentSave;
  final ValueChanged<String>? onEditMelodyPerformance;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final section = ref.watch(
      songwriterProvider.select(
        (p) => p.sections.firstWhere(
          (s) => s.id == sectionId,
          orElse: () => const SongSection(id: '', lengthBars: 0, order: 0),
        ),
      ),
    );
    if (section.id.isEmpty) return const SizedBox.shrink();
    final notifier = ref.read(songwriterProvider.notifier);
    final config = ref.watch(songwriterProvider.select((p) => p.config));
    final collapsed = ref.watch(
      writerCollapsedSectionsProvider.select((ids) => ids.contains(sectionId)),
    );
    // Playback entering a folded section unfolds it, so the playhead never
    // runs inside a hidden section.
    ref.listen(
      songwriterActivePositionProvider.select(
        (p) => p != null && p.sectionId == sectionId,
      ),
      (prev, next) {
        if (next && collapsed) {
          ref.read(writerCollapsedSectionsProvider.notifier).expand(sectionId);
        }
      },
    );

    var harmonyLanes = section.lanes
        .where((l) => l.kind == SongLaneKind.harmony)
        .toList();
    // Voicings without an anchor are drawn on the first Harmony row, so they
    // need the placeholder even beside a Melody or Drum lane.
    final hasUnanchoredVoicings = section.lanes.any(
      (lane) =>
          lane.kind == SongLaneKind.save &&
          lane.anchorLaneId == null &&
          lane.blocks.isNotEmpty,
    );
    if (harmonyLanes.isEmpty &&
        (hasUnanchoredVoicings ||
            !section.lanes.any(
              (lane) =>
                  lane.kind == SongLaneKind.melody ||
                  lane.kind == SongLaneKind.drum,
            ))) {
      // Placeholder so the empty bar grid still renders; the first chord tap
      // creates the real lane via onEnsureLane.
      harmonyLanes = const [
        SongLane(id: '', kind: SongLaneKind.harmony, order: 0),
      ];
    }

    if (collapsed) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionHeading(section: section),
          const SizedBox(height: 4),
          GestureDetector(
            key: Key('writerSectionCollapsedSummary_${section.id}'),
            behavior: HitTestBehavior.opaque,
            onTap: () => ref
                .read(writerCollapsedSectionsProvider.notifier)
                .expand(section.id),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 44),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  '${section.lengthBars} bars'
                  '${section.repeat > 1 ? ' ×${section.repeat}' : ''}'
                  ' · ${section.lanes.length} '
                  '${section.lanes.length == 1 ? 'lane' : 'lanes'}'
                  ' — tap to expand',
                  style: TextStyle(
                    color: StudioPalette.of(context).textMuted,
                    fontSize: 12,
                  ),
                ),
              ),
            ),
          ),
        ],
      );
    }

    final flow = StudioPalette.of(context).isStudio;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeading(section: section),
        SizedBox(height: flow ? 0 : 8),
        for (var i = 0; i < section.repeat.clamp(1, 32); i++)
          Padding(
            padding: EdgeInsets.only(bottom: i == section.repeat - 1 ? 0 : 18),
            child: SectionInstance(
              key: Key('sectionInstance_${section.id}_$i'),
              section: section,
              onEditInstrumentSave: onEditInstrumentSave,
              onShowInstrumentSave: onShowInstrumentSave,
              onEditMelodyPerformance: onEditMelodyPerformance,
              harmonyLanes: harmonyLanes,
              instanceIndex: i,
              keyRoot: config.keyRoot,
              keyScaleName: config.keyScaleName,
              onEnsureLane: () => notifier.addLane(
                sectionId: sectionId,
                kind: SongLaneKind.harmony,
                label: 'Harmony',
              ),
            ),
          ),
        if (harmonyLanes.isEmpty && !flow)
          TextButton.icon(
            icon: const Icon(Icons.add),
            label: const Text('Add Harmony'),
            onPressed: () => addHarmonyLane(context, ref, sectionId),
          ),
        // Save-lane blocks are rendered inline on the bar grid (badge over a
        // chord, or a standalone save cell), so no separate lane summary here.
      ],
    );
  }
}

class _AddSectionRule extends StatelessWidget {
  const _AddSectionRule({super.key, required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(
          children: [
            Expanded(
              child: Container(
                height: 1,
                color: StudioPalette.of(context).glassBorder,
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                children: [
                  Icon(
                    Icons.add_rounded,
                    size: 16,
                    color: StudioPalette.of(context).sky,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    'Add section',
                    style: TextStyle(
                      color: StudioPalette.of(context).sky,
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.8,
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: Container(
                height: 1,
                color: StudioPalette.of(context).glassBorder,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FlowStart extends StatelessWidget {
  const _FlowStart({super.key, required this.onAdd, required this.onImport});

  final VoidCallback onAdd;
  final VoidCallback onImport;

  @override
  Widget build(BuildContext context) {
    final palette = StudioPalette.of(context);
    return LayoutBuilder(
      builder: (context, bounds) {
        final sideBySide = bounds.maxWidth > 600 && bounds.maxHeight < 440;
        final wide = bounds.maxWidth >= 920;
        final message = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'WRITER',
              style: TextStyle(
                letterSpacing: 1.6,
                color: palette.sky,
                fontWeight: FontWeight.w800,
                fontSize: 12,
              ),
            ),
            const SizedBox(height: 10),
            Text(
              'Start a song',
              style: TextStyle(
                fontSize: wide
                    ? 44
                    : sideBySide
                    ? 26
                    : 33,
                fontWeight: FontWeight.w800,
                letterSpacing: -1.2,
                height: 1.12,
              ),
            ),
            const SizedBox(height: 10),
            Text(
              'Write a first section or bring in a song you already have.',
              style: TextStyle(
                color: palette.textSecondary,
                fontSize: wide ? 18 : 15,
                height: 1.45,
              ),
            ),
            SizedBox(height: sideBySide ? 16 : 30),
            CustomPaint(
              size: Size(double.infinity, sideBySide ? 60 : 82),
              painter: FlowStaffPainter(palette),
            ),
          ],
        );
        final actions = Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(44, 54),
                side: BorderSide(color: palette.glassBorder),
              ),
              key: const Key('writerEmptyAddSection'),
              onPressed: onAdd,
              icon: const Icon(Icons.add),
              label: const Text('Start an 8-bar section'),
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              key: const Key('writerEmptyImport'),
              style: FilledButton.styleFrom(minimumSize: const Size(44, 54)),
              onPressed: onImport,
              icon: const Icon(Icons.upload_outlined),
              label: const Text('Import a song'),
            ),
            const SizedBox(height: 12),
            Text(
              'Guitar Pro    ·    MIDI    ·    Muzician',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, color: palette.textSecondary),
            ),
          ],
        );
        return Align(
          key: const Key('songwriterEmptyHint'),
          alignment: const Alignment(0, -.15),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(22),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 680),
              child: sideBySide
                  ? Row(
                      children: [
                        Expanded(child: message),
                        const SizedBox(width: 32),
                        Expanded(child: actions),
                      ],
                    )
                  : Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [message, const SizedBox(height: 32), actions],
                    ),
            ),
          ),
        );
      },
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({
    super.key,
    required this.onAddSection,
    required this.onImport,
  });

  final VoidCallback onAddSection;
  final VoidCallback onImport;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: 16,
        vertical: MediaQuery.sizeOf(context).height < 500 ? 4 : 32,
      ),
      child: Column(
        children: [
          Text(
            'Start a song',
            style: TextStyle(
              color: StudioPalette.of(context).textPrimary,
              fontSize: 18,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Write a first section or import Guitar Pro, MIDI or Muzician.',
            style: TextStyle(
              color: StudioPalette.of(context).textMuted,
              fontSize: 13,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 18),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 12,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                key: const Key('writerEmptyAddSection'),
                onPressed: onAddSection,
                icon: const Icon(Icons.add),
                label: const Text('Start an 8-bar section'),
              ),
              FilledButton.icon(
                key: const Key('writerEmptyImport'),
                onPressed: onImport,
                icon: const Icon(Icons.file_upload_outlined),
                label: const Text('Import a song'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
