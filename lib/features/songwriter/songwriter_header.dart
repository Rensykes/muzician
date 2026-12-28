/// The Writer's header: which project is open and how it stands against its
/// versions, then the strip that plays it and shows its tempo, meter and key.
library;

import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/songwriter.dart';
import '../../schema/rules/save_system_rules.dart';
import '../../theme/studio_theme.dart';
import '../../store/settings_store.dart';
import '../../store/save_system_store.dart';
import '../../store/songwriter_playback_store.dart';
import '../../store/songwriter_practice_store.dart';
import '../../store/songwriter_store.dart';
import '../../store/writer_save_binding_store.dart';
import '../../ui/project_config_sheet.dart';
import '../../ui/project_picker_sheet.dart';
import '../../ui/transport_strip.dart';
import '../../utils/note_utils.dart';
import '../_mockup_shell.dart';
import 'songwriter_menu.dart';
import 'songwriter_play_along.dart';
import 'writer_project_gate.dart';

/// How the song on screen stands against its saved versions.
enum _VersionStatus {
  draft('Draft', 'Draft, no version saved yet'),
  saved('Saved', 'Saved, same as the open version'),
  edited('Edited', 'Edited since the open version');

  const _VersionStatus(this.label, this.description);
  final String label;
  final String description;
}

final _versionStatusProvider = Provider.autoDispose<_VersionStatus>((ref) {
  final saveState = ref.watch(saveSystemProvider);
  final projectId = saveState.selectedProjectId;
  final saveId = ref.watch(writerSaveBindingProvider)[projectId]?.activeSaveId;
  final hasVersion =
      projectId != null &&
      saveId != null &&
      resolveSaveInProject(saveState, projectId, saveId)?.snapshot
          is SongwriterProjectSnapshot;
  if (!hasVersion) return _VersionStatus.draft;
  return ref.watch(writerDirtyProvider)
      ? _VersionStatus.edited
      : _VersionStatus.saved;
});

class SongwriterHeader extends ConsumerWidget {
  const SongwriterHeader({
    super.key,
    this.onSaveVersion,
    this.onOpenVersions,
    this.onReorderSections,
    this.onStartTour,
    this.projectCoachKey,
    this.transportCoachKey,
  });

  final VoidCallback? onSaveVersion;
  final VoidCallback? onOpenVersions;
  final VoidCallback? onReorderSections;
  final VoidCallback? onStartTour;

  /// Tour targets: the project's name and the strip.
  final Key? projectCoachKey;
  final Key? transportCoachKey;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = StudioPalette.of(context);
    final project = ref.watch(songwriterProvider);
    final folder = ref.watch(selectedProjectProvider);
    final status = ref.watch(_versionStatusProvider);
    final notifier = ref.read(songwriterProvider.notifier);
    final empty = project.sections.isEmpty;
    final title = folder?.name ?? (empty ? 'New song' : project.name);

    final size = MediaQuery.sizeOf(context);
    final short = size.height < 500;
    final wide = size.width >= 1100;
    final narrow = size.width < 360;
    final largeText = MediaQuery.textScalerOf(context).scale(14) >= 19;
    final inset = wide
        ? 32.0
        : short
        ? 20.0
        : 16.0;
    // Removing the last section must not take Undo with it.
    final showHistory = !empty || notifier.canUndo || notifier.canRedo;

    return Padding(
      padding: EdgeInsets.symmetric(horizontal: inset),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: short
                ? 48
                : wide
                ? 76
                : 56,
            child: Row(
              children: [
                if (wide) ...[
                  const Text(
                    'Writer',
                    style: TextStyle(
                      fontSize: 34,
                      letterSpacing: -1,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(width: 24),
                ],
                Expanded(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: KeyedSubtree(
                      key: projectCoachKey,
                      child: _ProjectButton(
                        name: title,
                        fontSize: wide ? 18 : 20,
                        onTap: () =>
                            unawaited(ProjectPickerSheet.show(context)),
                      ),
                    ),
                  ),
                ),
                if (!empty || status != _VersionStatus.draft)
                  _VersionStatusButton(
                    status: status,
                    iconOnly: narrow || (largeText && size.width < 440),
                    onTap: () => onOpenVersions?.call(),
                  ),
                if (showHistory) ...[
                  _HeaderIcon(
                    key: const Key('writerUndoButton'),
                    icon: Icons.undo_rounded,
                    tooltip: 'Undo',
                    onPressed: notifier.canUndo ? notifier.undo : null,
                  ),
                  if (!narrow)
                    _HeaderIcon(
                      key: const Key('writerRedoButton'),
                      icon: Icons.redo_rounded,
                      tooltip: 'Redo',
                      onPressed: notifier.canRedo ? notifier.redo : null,
                    ),
                ],
                _HeaderIcon(
                  key: const Key('writerMenuButton'),
                  icon: Icons.more_horiz,
                  tooltip: 'Actions for $title',
                  onPressed: () => showWriterMenu(
                    context,
                    ref,
                    title: title,
                    subtitle: [
                      '${project.config.tempo} BPM',
                      _meterLabel(project.config),
                      _keyLabel(ref, project.config),
                    ].join(' · '),
                    showRedo: narrow && showHistory,
                    onSaveVersion: () => onSaveVersion?.call(),
                    onOpenVersions: () => onOpenVersions?.call(),
                    onProjectSettings: () =>
                        unawaited(_openProjectSettings(context, ref)),
                    onReorderSections: () => onReorderSections?.call(),
                    onStartTour: () => onStartTour?.call(),
                  ),
                ),
              ],
            ),
          ),
          Divider(height: 1, color: palette.glassBorder),
          if (!empty) ...[
            KeyedSubtree(
              key: transportCoachKey,
              child: _TransportStrip(
                config: project.config,
                showKey: !narrow,
                onProjectSettings: () =>
                    unawaited(_openProjectSettings(context, ref)),
              ),
            ),
            Divider(height: 1, color: palette.glassBorder),
          ],
        ],
      ),
    );
  }
}

String _meterLabel(SongwriterConfig config) =>
    '${config.beatsPerBar}/${config.beatUnit}';

/// The key in words, or cut short when [short]: `A minor`, `Am`. A major key
/// keeps its `maj`: a lone `C` after the meter reads as common time.
String _keyLabel(WidgetRef ref, SongwriterConfig config, {bool short = false}) {
  final root = config.keyRoot;
  if (root == null) return short ? 'Key' : 'No key';
  final note = formatRootChoiceLabel(
    chromaticNotes[root],
    spelling: ref.read(settingsProvider).noteSpelling,
  );
  final scale = config.keyScaleName ?? '';
  return switch (scale) {
    'major' when short => '$note maj',
    'minor' when short => '${note}m',
    _ => '$note $scale'.trim(),
  };
}

Future<void> _openProjectSettings(BuildContext context, WidgetRef ref) async {
  final ready = await ensureWriterProject(
    context,
    ref,
    reason: 'Name, meter and key belong to a project.',
  );
  final projectId = ref.read(saveSystemProvider).selectedProjectId;
  if (!ready || projectId == null || !context.mounted) return;
  await ProjectConfigSheet.show(context, projectId);
}

/// The name of the open project. It opens the project picker.
class _ProjectButton extends StatelessWidget {
  const _ProjectButton({
    required this.name,
    required this.fontSize,
    required this.onTap,
  });
  final String name;
  final double fontSize;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = StudioPalette.of(context);
    return Tooltip(
      message: name,
      excludeFromSemantics: true,
      child: Semantics(
        button: true,
        label: 'Project: $name',
        excludeSemantics: true,
        onTap: onTap,
        child: InkWell(
          key: const Key('writerProjectPicker'),
          onTap: onTap,
          borderRadius: BorderRadius.circular(6),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44, minWidth: 44),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: palette.textPrimary,
                      fontSize: fontSize,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -.4,
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                Icon(
                  Icons.keyboard_arrow_down,
                  size: 18,
                  color: palette.textSecondary,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Draft, Saved or Edited. It opens the versions.
class _VersionStatusButton extends StatelessWidget {
  const _VersionStatusButton({
    required this.status,
    required this.iconOnly,
    required this.onTap,
  });
  final _VersionStatus status;
  final bool iconOnly;
  final VoidCallback onTap;

  static const _key = Key('writerVersionStatus');

  @override
  Widget build(BuildContext context) {
    final palette = StudioPalette.of(context);
    final edited = status == _VersionStatus.edited;
    final color = edited ? palette.orange : palette.textSecondary;
    if (iconOnly) {
      return _HeaderIcon(
        key: _key,
        icon: Icons.history,
        tooltip: status.description,
        color: color,
        marked: edited,
        onPressed: onTap,
      );
    }
    return Tooltip(
      message: status.description,
      child: TextButton(
        key: _key,
        style: _stripButtonStyle(palette, color: color, fontSize: 13),
        onPressed: onTap,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(status.label),
            const SizedBox(width: 2),
            const Icon(Icons.keyboard_arrow_down, size: 16),
          ],
        ),
      ),
    );
  }
}

/// A 44-pixel icon button: the header has no room for the default 48.
class _HeaderIcon extends StatelessWidget {
  const _HeaderIcon({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.color,
    this.marked = false,
  });
  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final Color? color;

  /// Adds a dot, so that the state does not rest on [color] alone.
  final bool marked;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: tooltip,
    onPressed: onPressed,
    color: color,
    style: IconButton.styleFrom(
      fixedSize: const Size(44, 44),
      minimumSize: const Size(44, 44),
      padding: EdgeInsets.zero,
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    ),
    icon: Badge(
      isLabelVisible: marked,
      smallSize: 7,
      backgroundColor: StudioPalette.of(context).orange,
      child: Icon(icon, size: 20),
    ),
  );
}

ButtonStyle _stripButtonStyle(
  StudioPalette palette, {
  required Color color,
  double fontSize = 14,
  FontWeight weight = FontWeight.w600,
}) => TextButton.styleFrom(
  foregroundColor: color,
  minimumSize: const Size(44, 44),
  padding: const EdgeInsets.symmetric(horizontal: 6),
  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
  textStyle: TextStyle(
    fontFamily: palette.fontFamily,
    fontSize: fontSize,
    fontWeight: weight,
  ),
);

/// Play, tempo, meter and key, with **Play along** at the end. It wraps when
/// large text leaves no room for one row.
class _TransportStrip extends ConsumerWidget {
  const _TransportStrip({
    required this.config,
    required this.showKey,
    required this.onProjectSettings,
  });
  final SongwriterConfig config;
  final bool showKey;
  final VoidCallback onProjectSettings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = StudioPalette.of(context);
    final size = MediaQuery.sizeOf(context);
    final playing = ref.watch(
      songwriterPlaybackProvider.select(
        (s) => s.status == SongwriterPlaybackStatus.playing,
      ),
    );
    // The key is spelled with the user's accidentals.
    ref.watch(settingsProvider.select((s) => s.noteSpelling));
    final quiet = _stripButtonStyle(palette, color: palette.textSecondary);
    return Padding(
      padding: EdgeInsets.symmetric(
        vertical: size.height < 500
            ? 2
            : size.width >= 1100
            ? 12
            : 8,
      ),
      child: LayoutBuilder(
        builder: (context, bounds) {
          final roomy = bounds.maxWidth >= 500;
          return Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  _HeaderIcon(
                    key: const Key('songwriterPlay'),
                    icon: playing
                        ? Icons.stop_rounded
                        : Icons.play_arrow_outlined,
                    tooltip: playing ? 'Stop Writer' : 'Play Writer',
                    onPressed: () => _togglePlay(ref, playing: playing),
                  ),
                  TextButton(
                    key: const Key('writerTempo'),
                    style: _stripButtonStyle(
                      palette,
                      color: palette.textPrimary,
                      fontSize: 15,
                      weight: FontWeight.w800,
                    ),
                    onPressed: () => _openTempo(context),
                    child: Text('${config.tempo} BPM'),
                  ),
                  if (roomy) const SizedBox(width: 6),
                  TextButton(
                    key: const Key('writerMeter'),
                    style: quiet,
                    onPressed: onProjectSettings,
                    child: Text(
                      _meterLabel(config),
                      semanticsLabel: 'Meter ${_meterLabel(config)}',
                    ),
                  ),
                  if (showKey)
                    ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: roomy
                            ? bounds.maxWidth * .32
                            : MediaQuery.textScalerOf(context).scale(76),
                      ),
                      child: TextButton(
                        key: const Key('writerKey'),
                        style: quiet,
                        onPressed: onProjectSettings,
                        child: Text(
                          _keyLabel(ref, config, short: !roomy),
                          semanticsLabel: 'Key: ${_keyLabel(ref, config)}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                ],
              ),
              const _PlayAlongButton(),
            ],
          );
        },
      ),
    );
  }

  void _togglePlay(WidgetRef ref, {required bool playing}) {
    final transport = ref.read(songwriterPlaybackProvider.notifier);
    if (playing) {
      transport.stopPlayback();
    } else {
      transport.startPlayback(startTick: ref.read(songwriterStartTickProvider));
    }
  }

  void _openTempo(BuildContext context) => unawaited(
    showWidgetSheet(
      context: context,
      title: 'Tempo',
      child: const _TempoSheet(),
    ),
  );
}

/// Opens and closes play along; lit while it is open.
class _PlayAlongButton extends ConsumerWidget {
  const _PlayAlongButton();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final open = ref.watch(songwriterPracticeProvider.select((p) => p.open));
    return FilledButton.icon(
      key: const Key('songwriterPlayAlong'),
      style: FilledButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 14),
      ),
      onPressed: () => togglePlayAlongOpen(context, ref),
      iconAlignment: IconAlignment.end,
      icon: Icon(open ? Icons.close : Icons.arrow_forward, size: 18),
      label: Text(open ? 'Close' : 'Play along'),
    );
  }
}

/// The Roll's tempo editor on the song's tempo. A drag is applied once, when
/// it ends: each new tempo is written to the project and re-renders the
/// stretched clips.
class _TempoSheet extends ConsumerStatefulWidget {
  const _TempoSheet();

  @override
  ConsumerState<_TempoSheet> createState() => _TempoSheetState();
}

class _TempoSheetState extends ConsumerState<_TempoSheet> {
  int? _dragged;

  void _set(int bpm) => ref.read(songwriterProvider.notifier).setTempo(bpm);

  @override
  Widget build(BuildContext context) {
    final tempo = ref.watch(songwriterProvider.select((p) => p.config.tempo));
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: BpmSheet(
        currentBpm: _dragged ?? tempo,
        onChangeStart: () => _dragged = tempo,
        onChanged: (bpm) =>
            _dragged == null ? _set(bpm) : setState(() => _dragged = bpm),
        onChangeEnd: () {
          final bpm = _dragged;
          setState(() => _dragged = null);
          if (bpm != null) _set(bpm);
        },
      ),
    );
  }
}
