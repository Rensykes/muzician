import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../models/project_config.dart';
import '../../models/save_system.dart';
import '../../theme/studio_theme.dart';
import '../../ui/core/muzician_dialog.dart';
import '../../store/settings_store.dart';
import '../../store/save_system_store.dart';
import '../../store/songwriter_playback_store.dart';
import '../../store/songwriter_practice_store.dart';
import '../../store/songwriter_store.dart';
import '../../store/writer_save_binding_store.dart';
import '../../ui/project_picker_sheet.dart';
import '../../ui/core/update_project_key_dialog.dart';
import '../../utils/note_utils.dart';
import '../_mockup_shell.dart';

class SongwriterHeader extends ConsumerWidget {
  const SongwriterHeader({
    super.key,
    this.onOpenSaveLoad,
    this.onOpenStructure,
    this.onStartTour,
    this.onSave,
    this.onImport,
  });

  final VoidCallback? onOpenSaveLoad;
  final VoidCallback? onOpenStructure;
  final VoidCallback? onStartTour;
  final VoidCallback? onSave;
  final VoidCallback? onImport;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final project = ref.watch(songwriterProvider);
    final spelling = ref.watch(
      settingsProvider.select((settings) => settings.noteSpelling),
    );
    final config = project.config;
    final dirty = ref.watch(writerDirtyProvider);
    final keyLabel = config.keyRoot == null
        ? 'No key'
        : '${formatRootChoiceLabel(chromaticNotes[config.keyRoot!], spelling: spelling)} ${config.keyScaleName ?? ''}'
              .trim();
    if (StudioPalette.of(context).isStudio) {
      final palette = StudioPalette.of(context);
      final notifier = ref.read(songwriterProvider.notifier);
      final selectedProjectId = ref.watch(
        saveSystemProvider.select((state) => state.selectedProjectId),
      );
      final hasNamedVersion =
          ref
              .watch(writerSaveBindingProvider)[selectedProjectId]
              ?.activeSaveId !=
          null;
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(
                  child: Tooltip(
                    message: project.name,
                    child: InkWell(
                      onTap: () => _editProjectName(context, ref, project.name),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 44),
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: Text(
                            project.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: palette.textSecondary,
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Tooltip(
                  message: dirty && hasNamedVersion
                      ? 'Draft is saved automatically. Changes differ from the named Writer version.'
                      : 'Draft is saved automatically. Save version creates or updates a named Writer version.',
                  child: Text(
                    dirty && hasNamedVersion ? 'Draft changed' : 'Draft',
                    key: dirty ? const Key('writerUnsavedBadge') : null,
                    style: TextStyle(
                      color: dirty && hasNamedVersion
                          ? palette.orange
                          : palette.textMuted,
                      fontSize: 12,
                    ),
                  ),
                ),
                const _PlayAlongButton(),
                if (onStartTour != null)
                  IconButton(
                    key: const Key('writerHelpButton'),
                    tooltip: 'Writer help',
                    onPressed: onStartTour,
                    icon: const Icon(Icons.help_outline_rounded, size: 19),
                  ),
                _WriterMenuButton(
                  onPressed: () => _showOverflowMenu(context, ref),
                ),
              ],
            ),
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 4,
              children: [
                Text(
                  'Writer',
                  style: TextStyle(
                    color: palette.textPrimary,
                    fontSize: 26,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (onSave != null)
                      TextButton(
                        key: const Key('writerSaveButton'),
                        onPressed: onSave,
                        style: TextButton.styleFrom(
                          minimumSize: const Size(44, 44),
                          foregroundColor: palette.textSecondary,
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                        ),
                        child: const Text('Save version'),
                      ),
                    IconButton(
                      key: const Key('writerUndoButton'),
                      tooltip: 'Undo',
                      onPressed: notifier.canUndo ? notifier.undo : null,
                      icon: const Icon(Icons.undo_rounded, size: 20),
                    ),
                    IconButton(
                      key: const Key('writerRedoButton'),
                      tooltip: 'Redo',
                      onPressed: notifier.canRedo ? notifier.redo : null,
                      icon: const Icon(Icons.redo_rounded, size: 20),
                    ),
                    IconButton(
                      key: const Key('writerVersionsButton'),
                      tooltip: 'Writer versions',
                      onPressed: onOpenSaveLoad,
                      icon: const Icon(Icons.folder_open_rounded, size: 20),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 4),
            _WriterConfigStrip(
              keyLabel: keyLabel,
              tempo: config.tempo,
              onKeyTap: () => _editKey(context, ref),
              onTempoTap: () => _editTempo(context, ref),
            ),
          ],
        ),
      );
    }
    // Landscape phones are height-starved: drop the title row and reach the
    // overflow menu from a trailing button on the config strip instead.
    final compact = MediaQuery.sizeOf(context).height < 500;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const SizedBox(height: 4),
        if (!compact)
          SizedBox(
            height: 52,
            child: LayoutBuilder(
              builder: (context, constraints) {
                final narrow = constraints.maxWidth < 420;
                return Padding(
                  padding: EdgeInsets.fromLTRB(
                    narrow ? 12 : 20,
                    0,
                    narrow ? 8 : 12,
                    0,
                  ),
                  child: Row(
                    children: [
                      GestureDetector(
                        onTap: () => _showOverflowMenu(context, ref),
                        child: Text(
                          'Writer',
                          style: TextStyle(
                            color: StudioPalette.of(context).textPrimary,
                            fontSize: 22,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.3,
                          ),
                        ),
                      ),
                      SizedBox(width: narrow ? 8 : 12),
                      Expanded(
                        child: GestureDetector(
                          onTap: () => _editProjectName(
                            context,
                            ref,
                            ref.read(songwriterProvider).name,
                          ),
                          child: Text(
                            project.name,
                            style: TextStyle(
                              color: StudioPalette.of(context).textMuted,
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                      if (dirty)
                        Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: Semantics(
                            label: 'Unsaved changes',
                            child: Container(
                              key: const Key('writerUnsavedBadge'),
                              child: narrow
                                  ? Icon(
                                      Icons.circle,
                                      size: 8,
                                      color: StudioPalette.of(context).orange,
                                    )
                                  : Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          Icons.circle,
                                          size: 8,
                                          color: StudioPalette.of(
                                            context,
                                          ).orange,
                                        ),
                                        SizedBox(width: 4),
                                        Text(
                                          'Unsaved',
                                          style: TextStyle(
                                            color: StudioPalette.of(
                                              context,
                                            ).orange,
                                            fontSize: 11,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ],
                                    ),
                            ),
                          ),
                        ),
                      if (onSave != null)
                        IconBtn(
                          key: const Key('writerSaveButton'),
                          icon: Icons.save_rounded,
                          color: dirty
                              ? StudioPalette.of(context).orange
                              : StudioPalette.of(context).textDim,
                          onTap: onSave!,
                        ),
                      // A narrow phone has no room: play along is in the menu.
                      if (!narrow) const _PlayAlongButton(),
                      if (onStartTour != null)
                        IconBtn(
                          key: const Key('writerHelpButton'),
                          icon: Icons.help_outline_rounded,
                          onTap: onStartTour!,
                        ),
                      _WriterMenuButton(
                        onPressed: () => _showOverflowMenu(context, ref),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        if (!compact) const SizedBox(height: 4),
        _WriterConfigStrip(
          keyLabel: keyLabel,
          tempo: config.tempo,
          onKeyTap: () => _editKey(context, ref),
          onTempoTap: () => _editTempo(context, ref),
          onOverflow: compact ? () => _showOverflowMenu(context, ref) : null,
          onHelp: compact ? onStartTour : null,
        ),
      ],
    );
  }

  void _showOverflowMenu(BuildContext context, WidgetRef ref) {
    final notifier = ref.read(songwriterProvider.notifier);
    late final Future<void> sheetClosed;
    sheetClosed = showWidgetSheet(
      context: context,
      title: 'Writer',
      child: Builder(
        builder: (sheetContext) => Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text(
                'Sketch sections with chords and lyrics. Send a Fretboard or Piano selection to place it in a Writer bar.',
                style: TextStyle(
                  color: StudioPalette.of(sheetContext).textSecondary,
                  fontSize: 13,
                  height: 1.4,
                ),
              ),
            ),
            _MenuTile(
              key: const Key('writerMenuTile_new_project'),
              icon: Icons.add_box_outlined,
              label: 'New project',
              keyboardAccessible: true,
              onTap: () {
                Navigator.pop(context);
                unawaited(
                  sheetClosed.then((_) async {
                    if (!context.mounted) return;
                    await showWriterProjectCreationFlow(context, ref);
                  }),
                );
              },
            ),
            if (onImport != null)
              _MenuTile(
                icon: Icons.file_open_rounded,
                label: 'Import',
                keyboardAccessible: true,
                onTap: () {
                  Navigator.pop(context);
                  unawaited(
                    sheetClosed.then((_) async {
                      if (!context.mounted) return;
                      onImport?.call();
                    }),
                  );
                },
              ),
            _MenuTile(
              key: const Key('writerMenuTile_play_along'),
              icon: Icons.queue_music,
              label: ref.read(songwriterPracticeProvider).open
                  ? 'Close play along'
                  : 'Play along',
              keyboardAccessible: true,
              onTap: () {
                Navigator.pop(context);
                ref
                    .read(songwriterPracticeProvider.notifier)
                    .setOpen(!ref.read(songwriterPracticeProvider).open);
              },
            ),
            _MenuTile(
              icon: Icons.undo_rounded,
              label: 'Undo',
              enabled: notifier.canUndo,
              keyboardAccessible: true,
              onTap: () {
                Navigator.pop(context);
                notifier.undo();
              },
            ),
            _MenuTile(
              icon: Icons.redo_rounded,
              label: 'Redo',
              enabled: notifier.canRedo,
              keyboardAccessible: true,
              onTap: () {
                Navigator.pop(context);
                notifier.redo();
              },
            ),
            _MenuTile(
              icon: Icons.save_rounded,
              label: StudioPalette.of(sheetContext).isStudio
                  ? 'Save version'
                  : 'Save',
              onTap: () {
                Navigator.pop(context);
                onSave?.call();
              },
            ),
            _MenuTile(
              icon: Icons.folder_open_rounded,
              label: StudioPalette.of(sheetContext).isStudio
                  ? 'Writer versions'
                  : 'Browse saves',
              onTap: () {
                Navigator.pop(context);
                onOpenSaveLoad?.call();
              },
            ),
            _MenuTile(
              icon: Icons.account_tree_rounded,
              label: 'Edit structure',
              onTap: () {
                Navigator.pop(context);
                onOpenStructure?.call();
              },
            ),
            if (onStartTour != null)
              _MenuTile(
                icon: Icons.help_outline_rounded,
                label: 'Writer help',
                onTap: () {
                  Navigator.pop(context);
                  unawaited(
                    sheetClosed.then((_) {
                      onStartTour?.call();
                    }),
                  );
                },
              ),
            _MenuTile(
              icon: Icons.edit_rounded,
              label: 'Rename project',
              onTap: () {
                Navigator.pop(context);
                _editProjectName(
                  context,
                  ref,
                  ref.read(songwriterProvider).name,
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  void _editTempo(BuildContext context, WidgetRef ref) {
    final notifier = ref.read(songwriterProvider.notifier);
    final current = ref.read(songwriterProvider).config.tempo;
    showWidgetSheet(
      context: context,
      title: 'Tempo',
      child: _TempoSheet(initial: current, onChanged: notifier.setTempo),
    );
  }

  void _editKey(BuildContext context, WidgetRef ref) {
    final initialFolder = ref.read(selectedProjectProvider);
    final initialProjectConfig =
        initialFolder?.projectConfig ?? const ProjectConfig();
    late final Future<void> sheetClosed;
    void chooseKey(int? root, String? scale) {
      Navigator.pop(context);
      unawaited(
        sheetClosed.then((_) async {
          if (!context.mounted) return;
          final currentFolder = ref.read(selectedProjectProvider);
          if (initialFolder?.id != currentFolder?.id ||
              initialFolder?.kind != currentFolder?.kind) {
            return;
          }
          if (initialFolder?.kind == SaveFolderKind.project) {
            await requestProjectKeyChange(
              context,
              ref,
              keyRootPc: root,
              keyScaleName: scale,
              expectedProjectId: initialFolder!.id,
              expectedConfig: initialProjectConfig,
            );
            return;
          }
          ref.read(songwriterProvider.notifier).setKey(root, scale);
        }),
      );
    }

    sheetClosed = showWidgetSheet(
      context: context,
      title: 'Key',
      child: _KeySheet(onPick: chooseKey, onClear: () => chooseKey(null, null)),
    );
  }
}

class _WriterConfigStrip extends ConsumerWidget {
  const _WriterConfigStrip({
    required this.keyLabel,
    required this.tempo,
    required this.onKeyTap,
    required this.onTempoTap,
    this.onOverflow,
    this.onHelp,
  });
  final String keyLabel;
  final int tempo;
  final VoidCallback onKeyTap;
  final VoidCallback onTempoTap;

  /// Compact (landscape) mode: the title row is hidden, so the strip hosts
  /// the overflow-menu button.
  final VoidCallback? onOverflow;

  /// Compact mode: the strip also hosts the coach-tour help button.
  final VoidCallback? onHelp;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final playing = ref.watch(
      songwriterPlaybackProvider.select(
        (s) => s.status == SongwriterPlaybackStatus.playing,
      ),
    );
    final metronomeOn = ref.watch(
      settingsProvider.select((s) => s.metronomeEnabled),
    );
    if (StudioPalette.of(context).isStudio) {
      final palette = StudioPalette.of(context);
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 4,
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 220),
              child: _ConfigReadout(
                label: 'KEY',
                value: keyLabel,
                onTap: onKeyTap,
              ),
            ),
            _ConfigReadout(label: 'BPM', value: '$tempo', onTap: onTempoTap),
            IconButton(
              key: const Key('songwriterPlay'),
              tooltip: playing ? 'Stop Writer' : 'Play Writer',
              icon: Icon(
                playing ? Icons.stop_rounded : Icons.play_arrow_rounded,
              ),
              onPressed: () {
                final transport = ref.read(songwriterPlaybackProvider.notifier);
                if (playing) {
                  transport.stopPlayback();
                } else {
                  transport.startPlayback(
                    startTick: ref.read(songwriterStartTickProvider),
                  );
                }
              },
            ),
            IconButton(
              tooltip: metronomeOn ? 'Metronome on' : 'Metronome off',
              icon: Icon(metronomeOn ? Icons.music_note : Icons.music_off),
              color: metronomeOn ? palette.sky : palette.textSecondary,
              onPressed: () => ref
                  .read(settingsProvider.notifier)
                  .setMetronomeEnabled(!metronomeOn),
            ),
          ],
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
      child: Container(
        constraints: const BoxConstraints(minHeight: 56),
        padding: const EdgeInsets.symmetric(horizontal: 4),
        decoration: BoxDecoration(
          color: StudioPalette.of(context).glassBg,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: StudioPalette.of(context).glassBorder),
        ),
        child: Row(
          children: [
            Flexible(
              child: _ConfigReadout(
                label: 'KEY',
                value: keyLabel,
                onTap: onKeyTap,
              ),
            ),
            _stripDivider(context),
            _ConfigReadout(label: 'BPM', value: '$tempo', onTap: onTempoTap),
            _stripDivider(context),
            IconBtn(
              key: const Key('songwriterPlay'),
              icon: playing ? Icons.stop_rounded : Icons.play_arrow_rounded,
              onTap: () {
                final t = ref.read(songwriterPlaybackProvider.notifier);
                if (playing) {
                  t.stopPlayback();
                } else {
                  t.startPlayback(
                    startTick: ref.read(songwriterStartTickProvider),
                  );
                }
              },
            ),
            IconBtn(
              icon: metronomeOn ? Icons.music_note : Icons.music_off,
              onTap: () => ref
                  .read(settingsProvider.notifier)
                  .setMetronomeEnabled(!metronomeOn),
            ),
            if (onHelp != null)
              IconBtn(
                key: const Key('writerHelpButton'),
                icon: Icons.help_outline_rounded,
                onTap: onHelp!,
              ),
            if (onOverflow != null) _WriterMenuButton(onPressed: onOverflow!),
          ],
        ),
      ),
    );
  }

  static Widget _stripDivider(BuildContext context) => Container(
    width: 1,
    height: 24,
    color: StudioPalette.of(context).glassBorder,
  );
}

/// Opens and closes play along; lit while it is open. Where the header has no
/// room for it (no title row, or a narrow glass header) play along is in the
/// Writer menu.
class _PlayAlongButton extends ConsumerWidget {
  const _PlayAlongButton();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = StudioPalette.of(context);
    final open = ref.watch(songwriterPracticeProvider.select((p) => p.open));
    return IconButton(
      key: const Key('songwriterPlayAlong'),
      tooltip: open ? 'Close play along' : 'Play along',
      isSelected: open,
      color: open ? palette.sky : palette.textSecondary,
      icon: const Icon(Icons.queue_music, size: 20),
      onPressed: () =>
          ref.read(songwriterPracticeProvider.notifier).setOpen(!open),
    );
  }
}

class _WriterMenuButton extends StatelessWidget {
  const _WriterMenuButton({required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: 'Writer menu',
    child: Semantics(
      button: true,
      label: 'Writer menu',
      excludeSemantics: true,
      child: IconBtn(
        key: const Key('writerMenuButton'),
        icon: Icons.more_vert,
        onTap: onPressed,
      ),
    ),
  );
}

class _ConfigReadout extends StatelessWidget {
  const _ConfigReadout({
    required this.label,
    required this.value,
    required this.onTap,
  });
  final String label;
  final String value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    if (StudioPalette.of(context).isStudio) {
      return Semantics(
        button: true,
        label: '$label $value',
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Center(
                widthFactor: 1,
                child: Text(
                  label == 'BPM' ? '$value BPM' : value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: StudioPalette.of(context).textSecondary,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: StudioPalette.of(context).textMuted,
                fontSize: 10,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.8,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: StudioPalette.of(context).textPrimary,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

void _editProjectName(BuildContext context, WidgetRef ref, String current) {
  final controller = TextEditingController(text: current);
  showStudioDialog<void>(
    context: context,
    builder: (context) => MuzicianDialog(
      title: 'Project name',
      content: TextField(
        key: const Key('projectNameField'),
        controller: controller,
        autofocus: true,
        style: TextStyle(color: StudioPalette.of(context).textPrimary),
        decoration: InputDecoration(
          labelText: 'Name',
          labelStyle: TextStyle(color: StudioPalette.of(context).textMuted),
          enabledBorder: OutlineInputBorder(
            borderSide: BorderSide(
              color: StudioPalette.of(context).glassBorder,
            ),
          ),
          focusedBorder: OutlineInputBorder(
            borderSide: BorderSide(color: StudioPalette.of(context).sky),
          ),
        ),
      ),
      actions: [
        MuzicianDialogButton('Cancel', onPressed: () => Navigator.pop(context)),
        MuzicianDialogButton(
          'Save',
          emphasis: MuzicianDialogEmphasis.primary,
          onPressed: () {
            ref
                .read(songwriterProvider.notifier)
                .setProjectName(controller.text);
            Navigator.pop(context);
          },
        ),
      ],
    ),
  );
}

class _TempoSheet extends StatefulWidget {
  const _TempoSheet({required this.initial, required this.onChanged});
  final int initial;
  final ValueChanged<int> onChanged;
  @override
  State<_TempoSheet> createState() => _TempoSheetState();
}

class _TempoSheetState extends State<_TempoSheet> {
  late double _bpm = widget.initial.toDouble().clamp(40, 240).toDouble();
  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('${_bpm.round()} BPM'),
          Slider(
            min: 40,
            max: 240,
            value: _bpm.clamp(40, 240).toDouble(),
            onChanged: (v) => setState(() => _bpm = v),
            onChangeEnd: (v) => widget.onChanged(v.round()),
          ),
        ],
      ),
    );
  }
}

class _KeySheet extends ConsumerWidget {
  const _KeySheet({required this.onPick, required this.onClear});
  final void Function(int root, String scale) onPick;
  final VoidCallback onClear;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final spelling = ref.watch(
      settingsProvider.select((settings) => settings.noteSpelling),
    );
    const scales = ['major', 'minor'];
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final scale in scales) ...[
            Text(
              scale.isEmpty
                  ? scale
                  : scale[0].toUpperCase() + scale.substring(1),
              style: TextStyle(
                color: StudioPalette.of(context).textSecondary,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (var pc = 0; pc < 12; pc++)
                  _GlassPill(
                    key: ValueKey('keyPill_${scale}_$pc'),
                    label: formatRootChoiceLabel(
                      chromaticNotes[pc],
                      spelling: spelling,
                    ),
                    onTap: () {
                      onPick(pc, scale);
                    },
                  ),
              ],
            ),
            const SizedBox(height: 12),
          ],
          _GlassTextButton(
            label: 'Clear key',
            onTap: () {
              onClear();
            },
          ),
        ],
      ),
    );
  }
}

class _GlassPill extends StatelessWidget {
  const _GlassPill({super.key, required this.label, required this.onTap});
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: StudioPalette.of(context).textPrimary.withValues(alpha: 0.04),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: StudioPalette.of(context).glassBorder),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: StudioPalette.of(context).textPrimary,
            fontSize: 13,
            fontWeight: FontWeight.w500,
          ),
        ),
      ),
    );
  }
}

class _GlassTextButton extends StatelessWidget {
  const _GlassTextButton({required this.label, required this.onTap});
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Text(
        label,
        style: TextStyle(
          color: StudioPalette.of(context).textSecondary,
          fontSize: 14,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

class _MenuTile extends StatefulWidget {
  const _MenuTile({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.enabled = true,
    this.keyboardAccessible = false,
  });
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool enabled;
  final bool keyboardAccessible;

  @override
  State<_MenuTile> createState() => _MenuTileState();
}

class _MenuTileState extends State<_MenuTile> {
  bool _showFocusHighlight = false;

  @override
  Widget build(BuildContext context) {
    final tile = GestureDetector(
      onTap: widget.enabled ? widget.onTap : null,
      child: Container(
        key: widget.keyboardAccessible
            ? Key('writerMenuTile_${widget.label.toLowerCase()}')
            : null,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(
          color: _showFocusHighlight
              ? StudioPalette.of(context).sky.withValues(alpha: 0.08)
              : null,
          border: _showFocusHighlight
              ? Border.all(color: StudioPalette.of(context).sky, width: 1.5)
              : Border(
                  bottom: BorderSide(
                    color: StudioPalette.of(context).glassBorder,
                  ),
                ),
        ),
        child: Row(
          children: [
            Icon(
              widget.icon,
              size: 20,
              color: widget.enabled
                  ? StudioPalette.of(context).textSecondary
                  : StudioPalette.of(context).textDim,
            ),
            const SizedBox(width: 14),
            Text(
              widget.label,
              style: TextStyle(
                color: widget.enabled
                    ? StudioPalette.of(context).textPrimary
                    : StudioPalette.of(context).textDim,
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );

    if (!widget.keyboardAccessible) return tile;

    return FocusableActionDetector(
      enabled: widget.enabled,
      onShowFocusHighlight: (show) {
        if (_showFocusHighlight != show) {
          setState(() => _showFocusHighlight = show);
        }
      },
      shortcuts: const {
        SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
        SingleActivator(LogicalKeyboardKey.space): ActivateIntent(),
      },
      actions: {
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) {
            widget.onTap();
            return null;
          },
        ),
      },
      child: Semantics(
        container: true,
        excludeSemantics: true,
        button: true,
        enabled: widget.enabled,
        focusable: widget.enabled,
        focused: _showFocusHighlight,
        label: widget.label,
        onTap: widget.enabled ? widget.onTap : null,
        child: tile,
      ),
    );
  }
}
