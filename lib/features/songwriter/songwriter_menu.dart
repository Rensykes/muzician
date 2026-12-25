/// The Writer's ••• menu and its rows.
library;

import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../theme/studio_theme.dart';
import '../../store/settings_store.dart';
import '../../store/songwriter_practice_store.dart';
import '../../store/songwriter_store.dart';
import '../../store/songwriter_view_store.dart';
import '../../ui/project_picker_sheet.dart';
import '../_mockup_shell.dart';
import 'songwriter_play_along.dart';

/// The Writer's ••• menu. Entries that open another surface close this sheet
/// first; the header passes in the edits it also opens from its own strip.
void showWriterMenu(
  BuildContext context,
  WidgetRef ref, {
  VoidCallback? onImport,
  VoidCallback? onSave,
  VoidCallback? onOpenSaveLoad,
  VoidCallback? onOpenStructure,
  VoidCallback? onStartTour,
  required VoidCallback onEditKey,
  required VoidCallback onRenameProject,
}) {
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
                    onImport();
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
              togglePlayAlongOpen(context, ref);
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
          if (StudioPalette.of(context).isStudio) ...[
            _MenuTile(
              icon: Icons.key,
              label: 'Project key',
              onTap: () {
                Navigator.pop(context);
                onEditKey();
              },
            ),
            _MenuTile(
              icon: Icons.music_note_outlined,
              label: ref.read(settingsProvider).metronomeEnabled
                  ? 'Turn metronome off'
                  : 'Turn metronome on',
              onTap: () {
                Navigator.pop(context);
                ref
                    .read(settingsProvider.notifier)
                    .setMetronomeEnabled(
                      !ref.read(settingsProvider).metronomeEnabled,
                    );
              },
            ),
            if (ref.read(songwriterProvider).sections.length > 1)
              for (final collapse in [true, false])
                _MenuTile(
                  icon: collapse ? Icons.unfold_less : Icons.unfold_more,
                  label: collapse ? 'Collapse all' : 'Expand all',
                  onTap: () {
                    Navigator.pop(context);
                    final view = ref.read(
                      writerCollapsedSectionsProvider.notifier,
                    );
                    if (collapse) {
                      view.collapseAll(
                        ref.read(songwriterProvider).sections.map((s) => s.id),
                      );
                    } else {
                      view.expandAll();
                    }
                  },
                ),
          ],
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
                    onStartTour();
                  }),
                );
              },
            ),
          _MenuTile(
            icon: Icons.edit_rounded,
            label: 'Rename project',
            onTap: () {
              Navigator.pop(context);
              onRenameProject();
            },
          ),
        ],
      ),
    ),
  );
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
