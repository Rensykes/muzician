/// SharedScalePicker – binding-parameterized root note + scale type selector
/// that highlights pitch-class rows across any instrument grid. Verbatim port
/// of the Piano Roll scale picker, generalized over [ScalePickerBinding].
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/harmonic_analysis.dart';
import '../../models/project_config.dart';
import '../../models/save_system.dart';
import '../../store/project_config_sync.dart';
import '../../store/save_system_store.dart';
import '../../store/settings_store.dart';
import '../../theme/studio_theme.dart';
import '../../ui/core/scale_conflict_dialog.dart';
import '../../ui/core/update_project_key_dialog.dart';
import '../../utils/note_utils.dart';
import 'instrument_binding.dart';

/// Visible height of every pill; the tap target around it stays 44px.
const _pillHeight = 36.0;
const _pillGap = 8.0;

Color _categoryColor(BuildContext context, ScaleCategory category) {
  final palette = StudioPalette.of(context);
  // Flow keeps one accent for tabs: its warm colour marks the chosen scale.
  if (palette.isStudio) return palette.sky;
  return switch (category) {
    ScaleCategory.common => palette.sky,
    ScaleCategory.modes => palette.violet,
    ScaleCategory.extended => palette.emerald,
  };
}

/// The host supplies the title; the picker owns its side margin, so its
/// scrolling rows run to the edge while everything starts on one line.
class SharedScalePicker extends ConsumerStatefulWidget {
  final ScalePickerBinding binding;

  /// Side margin. Hosts that are already padded pass 0.
  final double margin;

  const SharedScalePicker({super.key, required this.binding, this.margin = 16});

  @override
  ConsumerState<SharedScalePicker> createState() => _SharedScalePickerState();
}

class _SharedScalePickerState extends ConsumerState<SharedScalePicker> {
  String? _selectedRoot;
  String? _selectedScale;
  ScaleCategory _activeCategory = ScaleCategory.common;
  bool _initialSyncDone = false;
  int _scaleSyncRevision = 0;

  void _clearLocalScale() {
    HapticFeedback.mediumImpact();
    setState(() {
      _selectedRoot = null;
      _selectedScale = null;
      _initialSyncDone = false;
    });
    widget.binding.actions(ref).setHighlightedNotes([]);
    ref.read(widget.binding.activeScale.notifier).state = null;
  }

  bool _samePitchClassSet(List<String> a, List<String> b) {
    final left = a.toSet();
    final right = b.toSet();
    return left.length == right.length && left.containsAll(right);
  }

  @override
  Widget build(BuildContext context) {
    final spelling = ref.watch(
      settingsProvider.select((settings) => settings.noteSpelling),
    );
    final highlightedNotes = ref.watch(widget.binding.highlightedNotes);
    final pendingScale = ref.watch(widget.binding.pendingScale);
    final activeScaleRaw = ref.watch(widget.binding.activeScale);
    final selectedFolder = ref.watch(selectedProjectProvider);
    final projectKey = ref.watch(activeProjectKeyProvider);
    final isProject = selectedFolder?.kind == SaveFolderKind.project;
    final activeScale = isProject ? projectKey : activeScaleRaw;
    final isProjectLocked = isProject && projectKey != null;
    final binding = widget.binding;
    final chordOffKey = binding is InstrumentBinding
        ? ref.watch(binding.chordOffKey)
        : false;
    final chipColor = chordOffKey && isProjectLocked
        ? StudioPalette.of(context).orange
        : StudioPalette.of(context).emerald;

    // Re-run initial sync when the selected project changes, including when
    // both the old and new projects have no key.
    ref.listen(selectedProjectProvider, (_, _) {
      _scaleSyncRevision++;
      _initialSyncDone = false;
      final folder = ref.read(selectedProjectProvider);
      final key = ref.read(activeProjectKeyProvider);
      setState(() {
        _selectedRoot = key?.root;
        _selectedScale = key?.scaleName;
        if (folder?.kind == SaveFolderKind.project && key == null) {
          _selectedRoot = null;
          _selectedScale = null;
        }
      });
    });

    // Restore from committed active state once per widget lifecycle.
    if (!_initialSyncDone && activeScale != null && pendingScale == null) {
      final notes = getScaleNotes(activeScale.root, activeScale.scaleName);
      final highlightLooksStale =
          highlightedNotes.isNotEmpty &&
          notes.isNotEmpty &&
          !_samePitchClassSet(highlightedNotes, notes);
      final expectedFolderId = selectedFolder?.id;
      final expectedProjectKey = projectKey;
      final expectedRevision = ++_scaleSyncRevision;
      _initialSyncDone = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (expectedRevision != _scaleSyncRevision ||
            ref.read(selectedProjectProvider)?.id != expectedFolderId ||
            ref.read(activeProjectKeyProvider) != expectedProjectKey) {
          return;
        }
        if (highlightLooksStale && !isProject) {
          ref.read(widget.binding.activeScale.notifier).state = null;
          setState(() {
            _selectedRoot = null;
            _selectedScale = null;
          });
          return;
        }
        var cat = ScaleCategory.common;
        for (final entry in scaleGroups.entries) {
          if (entry.value.any((s) => s.$1 == activeScale.scaleName)) {
            cat = entry.key;
            break;
          }
        }
        setState(() {
          _selectedRoot = activeScale.root;
          _selectedScale = activeScale.scaleName;
          _activeCategory = cat;
        });
        if (notes.isNotEmpty) {
          widget.binding.actions(ref).setHighlightedNotes(notes);
        }
      });
    }

    // Sync from detection panel
    if (pendingScale != null) {
      final expectedFolderId = selectedFolder?.id;
      final expectedRevision = ++_scaleSyncRevision;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted ||
            expectedRevision != _scaleSyncRevision ||
            ref.read(selectedProjectProvider)?.id != expectedFolderId) {
          return;
        }
        if (isProject) {
          // Detection results are a local preview. A project key can change
          // only through the confirmed ProjectConfig path.
          ref.read(widget.binding.pendingScale.notifier).state = null;
          return;
        }
        var cat = ScaleCategory.common;
        for (final entry in scaleGroups.entries) {
          if (entry.value.any((s) => s.$1 == pendingScale.scaleName)) {
            cat = entry.key;
            break;
          }
        }
        setState(() {
          _selectedRoot = pendingScale.root;
          _selectedScale = pendingScale.scaleName;
          _activeCategory = cat;
          _initialSyncDone = true;
        });
        final notes = getScaleNotes(pendingScale.root, pendingScale.scaleName);
        if (notes.isNotEmpty) {
          widget.binding.actions(ref).setHighlightedNotes(notes);
        }
        ref.read(widget.binding.activeScale.notifier).state = pendingScale;
        ref.read(widget.binding.pendingScale.notifier).state = null;
      });
    }

    // Reset pills if highlight was cleared from outside.
    ref.listen(widget.binding.highlightedNotes, (prev, next) {
      if (next.isEmpty && (prev?.isNotEmpty ?? false)) {
        setState(() {
          _selectedRoot = null;
          _selectedScale = null;
          _initialSyncDone = false;
        });
        ref.read(widget.binding.activeScale.notifier).state = null;
      }
    });

    final palette = StudioPalette.of(context);
    final scalesForCategory = scaleGroups[_activeCategory] ?? [];
    final isActive =
        highlightedNotes.isNotEmpty &&
        _selectedRoot != null &&
        _selectedScale != null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Current scale
        Padding(
          padding: EdgeInsets.symmetric(horizontal: widget.margin),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Align(
              alignment: Alignment.centerLeft,
              child: isActive
                  ? _CurrentScaleChip(
                      label: formatScaleLabel(
                        ScaleDetectionResult(
                          root: _selectedRoot!,
                          scaleName: _selectedScale!,
                        ),
                        spelling: spelling,
                      ),
                      color: chipColor,
                      icon: !isProjectLocked
                          ? null
                          : chordOffKey
                          ? Icons.warning_amber_rounded
                          : Icons.lock_outline_rounded,
                      clearKey: Key(
                        isProjectLocked
                            ? 'sharedScaleClearProjectKey'
                            : 'sharedScaleLocalClear',
                      ),
                      clearLabel: isProjectLocked
                          ? 'Clear project key'
                          : 'Clear scale selection',
                      onClear: isProjectLocked
                          ? _clearProjectKey
                          : _clearLocalScale,
                    )
                  : Text(
                      'Pick a root and a scale to highlight',
                      style: TextStyle(color: palette.textMuted, fontSize: 13),
                    ),
            ),
          ),
        ),
        const SizedBox(height: 12),
        // Root pills
        _PillRow(
          key: const Key('sharedScaleRootList'),
          margin: widget.margin,
          itemCount: chromaticNotes.length,
          itemBuilder: (i) {
            final note = chromaticNotes[i];
            return _Pill(
              key: ValueKey('sharedScaleRoot_$note'),
              artworkKey: ValueKey('sharedScaleRootArtwork_$note'),
              label: formatRootChoiceLabel(note, spelling: spelling),
              selected: note == _selectedRoot,
              onTap: () {
                HapticFeedback.lightImpact();
                final newRoot = note == _selectedRoot ? null : note;
                if (newRoot == null) {
                  if (isProject && projectKey != null) {
                    setState(() => _selectedRoot = projectKey.root);
                  } else {
                    setState(() => _selectedRoot = null);
                    widget.binding.actions(ref).setHighlightedNotes([]);
                  }
                } else if (_selectedScale != null) {
                  _tryApplyScale(newRoot, _selectedScale!, spelling);
                } else {
                  setState(() => _selectedRoot = newRoot);
                }
              },
            );
          },
        ),
        const SizedBox(height: 12),
        // Category tabs
        Padding(
          padding: EdgeInsets.symmetric(horizontal: widget.margin),
          child: DecoratedBox(
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: palette.glassBorder)),
            ),
            child: Row(
              children: [
                for (final cat in ScaleCategory.values)
                  Expanded(
                    child: _CategoryTab(
                      key: ValueKey('sharedScaleCategory_${cat.name}'),
                      label: scaleCategoryLabels[cat]!,
                      color: _categoryColor(context, cat),
                      selected: cat == _activeCategory,
                      onTap: () => setState(() => _activeCategory = cat),
                    ),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        // Scale pills
        _PillRow(
          key: const Key('sharedScaleTypeList'),
          margin: widget.margin,
          itemCount: scalesForCategory.length,
          itemBuilder: (i) {
            final (name, label) = scalesForCategory[i];
            return _Pill(
              key: ValueKey('sharedScaleType_$name'),
              artworkKey: ValueKey('sharedScaleTypeArtwork_$name'),
              label: label,
              selected: name == _selectedScale,
              onTap: () {
                HapticFeedback.lightImpact();
                final newScale = name == _selectedScale ? null : name;
                if (newScale == null) {
                  if (isProject && projectKey != null) {
                    setState(() => _selectedScale = projectKey.scaleName);
                  } else {
                    setState(() => _selectedScale = null);
                    widget.binding.actions(ref).setHighlightedNotes([]);
                  }
                } else if (_selectedRoot != null) {
                  _tryApplyScale(_selectedRoot!, newScale, spelling);
                } else {
                  setState(() => _selectedScale = newScale);
                }
              },
            );
          },
        ),
        const SizedBox(height: 16),
      ],
    );
  }

  Future<void> _tryApplyScale(
    String root,
    String scaleName,
    NoteSpelling spelling,
  ) async {
    final scaleNotes = getScaleNotes(root, scaleName);
    if (scaleNotes.isEmpty) return;
    final folder = ref.read(selectedProjectProvider);
    if (folder?.kind == SaveFolderKind.project) {
      final projectKey = ref.read(activeProjectKeyProvider);
      if (projectKey?.root == root && projectKey?.scaleName == scaleName) {
        setState(() {
          _selectedRoot = root;
          _selectedScale = scaleName;
        });
        return;
      }
      final config = folder!.projectConfig ?? const ProjectConfig();
      final applied = await requestProjectKeyChange(
        context,
        ref,
        keyRootPc: chromaticNotes.indexOf(root),
        keyScaleName: scaleName,
        expectedProjectId: folder.id,
        expectedConfig: config,
      );
      if (!mounted) return;
      if (applied) {
        setState(() {
          _selectedRoot = root;
          _selectedScale = scaleName;
          _initialSyncDone = false;
        });
      } else {
        final confirmedKey = ref.read(activeProjectKeyProvider);
        setState(() {
          _selectedRoot = confirmedKey?.root;
          _selectedScale = confirmedKey?.scaleName;
          _initialSyncDone = false;
        });
      }
      return;
    }

    final scaleSet = scaleNotes.toSet();
    final conflicts = ref
        .read(widget.binding.selectedPitchClasses)
        .toSet()
        .where((pc) => !scaleSet.contains(pc))
        .toList();
    if (conflicts.isEmpty) {
      setState(() {
        _selectedRoot = root;
        _selectedScale = scaleName;
      });
      widget.binding.actions(ref).setHighlightedNotes(scaleNotes);
      ref.read(widget.binding.activeScale.notifier).state = (
        root: root,
        scaleName: scaleName,
      );
      return;
    }
    if (!mounted) return;
    final confirmed = await showStudioDialog<bool>(
      context: context,
      builder: (ctx) => ScaleConflictDialog(
        conflictingNotes: conflicts
            .map((note) => formatRootChoiceLabel(note, spelling: spelling))
            .toList(),
      ),
    );
    final currentFolder = ref.read(selectedProjectProvider);
    if (!mounted ||
        currentFolder?.id != folder?.id ||
        currentFolder?.kind != folder?.kind) {
      return;
    }
    if (confirmed == true) {
      widget.binding.actions(ref).removeNotesByPitchClass(conflicts);
      setState(() {
        _selectedRoot = root;
        _selectedScale = scaleName;
      });
      widget.binding.actions(ref).setHighlightedNotes(scaleNotes);
      ref.read(widget.binding.activeScale.notifier).state = (
        root: root,
        scaleName: scaleName,
      );
    }
  }

  Future<void> _clearProjectKey() async {
    final folder = ref.read(selectedProjectProvider);
    if (folder == null || folder.kind != SaveFolderKind.project) return;
    final config = folder.projectConfig ?? const ProjectConfig();
    await requestProjectKeyChange(
      context,
      ref,
      keyRootPc: null,
      keyScaleName: null,
      expectedProjectId: folder.id,
      expectedConfig: config,
    );
  }
}

class _PillRow extends StatelessWidget {
  const _PillRow({
    super.key,
    required this.margin,
    required this.itemCount,
    required this.itemBuilder,
  });
  final double margin;
  final int itemCount;
  final Widget Function(int index) itemBuilder;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 44,
    child: ListView.separated(
      scrollDirection: Axis.horizontal,
      padding: EdgeInsets.symmetric(horizontal: margin),
      itemCount: itemCount,
      separatorBuilder: (_, _) => const SizedBox(width: _pillGap),
      itemBuilder: (_, i) => itemBuilder(i),
    ),
  );
}

class _Pill extends StatelessWidget {
  const _Pill({
    super.key,
    required this.artworkKey,
    required this.label,
    required this.selected,
    required this.onTap,
  });
  final Key artworkKey;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = StudioPalette.of(context);
    return Semantics(
      button: true,
      selected: selected,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Center(
          child: Container(
            key: artworkKey,
            constraints: const BoxConstraints(
              minWidth: 44,
              minHeight: _pillHeight,
            ),
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(22),
              color: selected
                  ? palette.emerald.withValues(alpha: 0.16)
                  : Colors.white.withValues(alpha: 0.05),
              border: Border.all(
                color: selected
                    ? palette.emerald
                    : Colors.white.withValues(alpha: 0.1),
              ),
            ),
            // Short names such as C sit in the middle of the minimum width.
            child: Center(
              widthFactor: 1,
              heightFactor: 1,
              child: Text(
                label,
                style: TextStyle(
                  color: selected ? palette.emerald : palette.textSecondary,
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
}

/// The applied scale with its clear action. The 44px clear target sits flush in
/// the chip's end, so both ends have the same visible padding.
class _CurrentScaleChip extends StatelessWidget {
  const _CurrentScaleChip({
    required this.label,
    required this.color,
    required this.icon,
    required this.clearKey,
    required this.clearLabel,
    required this.onClear,
  });
  final String label;
  final Color color;
  final IconData? icon;
  final Key clearKey;
  final String clearLabel;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.only(left: 14),
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.12),
      borderRadius: BorderRadius.circular(22),
      border: Border.all(color: color.withValues(alpha: 0.5)),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (icon != null) ...[
          Icon(icon, size: 16, color: color),
          const SizedBox(width: 8),
        ],
        Flexible(
          child: Text(
            label,
            style: TextStyle(
              color: color,
              fontSize: 14,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        Semantics(
          key: clearKey,
          button: true,
          label: clearLabel,
          onTap: onClear,
          child: ExcludeSemantics(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onClear,
              child: SizedBox(
                width: 44,
                height: 44,
                child: Icon(Icons.close_rounded, size: 16, color: color),
              ),
            ),
          ),
        ),
      ],
    ),
  );
}

class _CategoryTab extends StatelessWidget {
  const _CategoryTab({
    super.key,
    required this.label,
    required this.color,
    required this.selected,
    required this.onTap,
  });
  final String label;
  final Color color;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: selected,
    label: label,
    onTap: onTap,
    child: ExcludeSemantics(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: SizedBox(
          height: 44,
          child: DecoratedBox(
            decoration: BoxDecoration(
              border: Border(
                bottom: BorderSide(
                  color: selected ? color : Colors.transparent,
                  width: 2,
                ),
              ),
            ),
            child: Center(
              child: Text(
                label,
                style: TextStyle(
                  color: selected
                      ? color
                      : StudioPalette.of(context).textSecondary,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
