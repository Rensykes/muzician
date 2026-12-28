/// The one place to open, create, import, rename, configure and delete
/// projects. Every screen shows it.
library;

import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../features/_mockup_shell.dart' show showWidgetSheet;
import '../features/songwriter/songwriter_import_flow.dart';
import '../features/songwriter/writer_project_gate.dart';
import '../models/harmony_lane_instrument.dart';
import '../models/project_config.dart';
import '../models/save_system.dart';
import '../models/songwriter.dart';
import '../schema/rules/save_system_rules.dart';
import '../store/save_system_store.dart';
import '../store/settings_store.dart';
import '../store/songwriter_sessions_store.dart';
import '../store/songwriter_store.dart';
import '../store/workspace_navigation_store.dart';
import '../theme/studio_theme.dart';
import 'action_sheet.dart';
import 'core/muzician_dialog.dart';
import 'core/update_project_key_dialog.dart' show projectKeyLabel;
import 'project_config_sheet.dart';

/// The projects, the open one first, with **New project** and **Import a song**
/// above them and the Dump below, unless [allowDump] is false. A tap opens a
/// project; what changes or deletes it is behind its `•••`.
class ProjectPickerSheet extends ConsumerStatefulWidget {
  final bool allowDump;
  const ProjectPickerSheet({super.key, this.allowDump = true});

  static Future<void> show(BuildContext context, {bool allowDump = true}) =>
      showWidgetSheet(
        context: context,
        title: 'Projects',
        child: ProjectPickerSheet(allowDump: allowDump),
      );

  @override
  ConsumerState<ProjectPickerSheet> createState() => _ProjectPickerSheetState();
}

class _ProjectPickerSheetState extends ConsumerState<ProjectPickerSheet> {
  bool _busy = false;

  /// Runs one action at a time: a second tap while the first one is asking or
  /// writing does nothing.
  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    _busy = true;
    try {
      await action();
    } finally {
      _busy = false;
    }
  }

  void _close() => Navigator.of(context).pop();

  /// Opens the folder [folderId] returns, once the song on screen is safe.
  Future<void> _open(String Function() folderId) async {
    if (!await confirmLeavingSongWithoutProject(context, ref) || !mounted) {
      return;
    }
    ref.read(saveSystemProvider.notifier).selectProject(folderId());
    _close();
  }

  Future<void> _create() async {
    final result = await showWriterProjectCreationFlow(context, ref);
    if (mounted && result != null && result.succeeded) _close();
  }

  Future<void> _import() async {
    final navigation = ref.read(workspaceNavigationProvider.notifier);
    if (!await showWriterImportFlow(context, ref)) return;
    navigation.open(AppWorkspace.writer);
    // A Library can be open under this sheet: the Writer is behind both.
    if (mounted) {
      Navigator.of(context).popUntil((route) => route is! PopupRoute);
    }
  }

  void _showActions(SaveFolder project, String details) => unawaited(
    showActionSheet(
      context: context,
      title: project.name,
      subtitle: details,
      groups: [
        SheetActionGroup([
          SheetAction(
            key: const Key('projectSettings'),
            label: 'Project settings…',
            icon: Icons.tune_rounded,
            onTap: () =>
                unawaited(ProjectConfigSheet.show(context, project.id)),
          ),
          SheetAction(
            key: const Key('projectRename'),
            label: 'Rename…',
            icon: Icons.edit_outlined,
            onTap: () => unawaited(_rename(project)),
          ),
        ]),
        SheetActionGroup([
          SheetAction(
            key: const Key('projectDelete'),
            label: 'Delete project…',
            icon: Icons.delete_outline,
            destructive: true,
            onTap: () =>
                unawaited(_confirmDeleteProject(context, ref, project)),
          ),
        ]),
      ],
    ),
  );

  Future<void> _rename(SaveFolder project) async {
    final name = await showStudioDialog<String>(
      context: context,
      builder: (_) => _RenameProjectDialog(name: project.name),
    );
    if (name == null || !mounted) return;
    ref.read(saveSystemProvider.notifier).renameProject(project.id, name);
  }

  @override
  Widget build(BuildContext context) {
    final palette = StudioPalette.of(context);
    final projects = ref.watch(projectsListProvider);
    final dump = ref.watch(dumpFolderProvider);
    final selectedId = ref.watch(
      saveSystemProvider.select((s) => s.selectedProjectId),
    );
    final spelling = ref.watch(
      settingsProvider.select((settings) => settings.noteSpelling),
    );
    final open = projects.where((p) => p.id == selectedId).firstOrNull;
    final others = [
      for (final project in projects)
        if (project.id != selectedId) project,
    ];

    Widget projectRow(SaveFolder project) {
      final config = project.projectConfig ?? const ProjectConfig();
      final key = projectKeyLabel(
        config.keyRootPc,
        config.keyScaleName,
        spelling,
      );
      final details = [
        ?key,
        '${config.tempo}',
        '${config.beatsPerBar}/${config.beatUnit}',
      ].join(' · ');
      return _FolderRow(
        key: Key('projectRow_${project.id}'),
        name: project.name,
        details: details,
        isOpen: project.id == selectedId,
        onTap: () => project.id == selectedId
            ? _close()
            : unawaited(_run(() => _open(() => project.id))),
        trailing: IconButton(
          key: Key('projectActions_${project.id}'),
          tooltip: 'Actions for ${project.name}',
          icon: Icon(Icons.more_horiz, color: palette.textSecondary),
          onPressed: () => _showActions(project, details),
        ),
      );
    }

    final divider = Divider(
      height: 9,
      thickness: 1,
      color: palette.glassBorder,
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                key: const Key('projectPickerNew'),
                onPressed: () => unawaited(_run(_create)),
                icon: const Icon(Icons.add, size: 18),
                label: const Text('New project'),
              ),
              OutlinedButton.icon(
                key: const Key('projectPickerImport'),
                onPressed: () => unawaited(_run(_import)),
                icon: const Icon(Icons.file_upload_outlined, size: 18),
                label: const Text('Import a song'),
              ),
            ],
          ),
        ),
        divider,
        if (projects.isEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
            child: Text(
              'No projects yet.',
              style: TextStyle(color: palette.textMuted, fontSize: 14),
            ),
          ),
        if (open != null) ...[projectRow(open), if (others.isNotEmpty) divider],
        for (final project in others) projectRow(project),
        if (widget.allowDump) ...[
          divider,
          _FolderRow(
            key: const Key('projectRow_dump'),
            name: dump?.name ?? 'Dump',
            details: 'Ideas outside any project',
            isOpen: dump != null && dump.id == selectedId,
            onTap: () => dump != null && dump.id == selectedId
                ? _close()
                : unawaited(
                    _run(
                      () => _open(
                        ref.read(saveSystemProvider.notifier).ensureDumpFolder,
                      ),
                    ),
                  ),
          ),
        ],
      ],
    );
  }
}

/// A project or the Dump. The open one is checked.
class _FolderRow extends StatelessWidget {
  const _FolderRow({
    super.key,
    required this.name,
    required this.details,
    required this.isOpen,
    required this.onTap,
    this.trailing,
  });
  final String name;
  final String details;
  final bool isOpen;
  final VoidCallback onTap;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final palette = StudioPalette.of(context);
    return ListTile(
      selected: isOpen,
      contentPadding: const EdgeInsets.only(left: 16, right: 8),
      minLeadingWidth: 24,
      horizontalTitleGap: 12,
      leading: SizedBox(
        width: 24,
        child: isOpen ? Icon(Icons.check_rounded, color: palette.sky) : null,
      ),
      title: Text(
        name,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: palette.textPrimary,
          fontSize: 16,
          fontWeight: isOpen ? FontWeight.w600 : FontWeight.w400,
        ),
      ),
      subtitle: Text(
        details,
        style: TextStyle(color: palette.textSecondary, fontSize: 13),
      ),
      trailing: trailing,
      onTap: onTap,
    );
  }
}

/// Creates a project from its name and first instrument, and opens it. The
/// project left behind keeps its draft; a song without a project is offered
/// the new one. Null when the user cancelled.
Future<WriterProjectCreationResult?> showWriterProjectCreationFlow(
  BuildContext context,
  WidgetRef ref,
) async {
  var keepsSong = false;
  if (hasSongWithoutProject(ref)) {
    final choice = await askAboutSongWithoutProject(
      context,
      consequence:
          'Keep it in the new project, or start empty and lose the song.',
      replaceLabel: 'Start empty',
    );
    if (choice == null || !context.mounted) return null;
    keepsSong = choice == SongWithoutProjectChoice.keep;
  }

  final settings = ref.read(settingsProvider.notifier);
  final defaultInstrument = ref
      .read(settingsProvider)
      .defaultNewProjectHarmonyInstrument;
  ({String name, HarmonyLaneInstrument instrument})? details;
  await showWidgetSheet(
    context: context,
    title: 'New project',
    child: _NewProjectForm(
      instrument: defaultInstrument,
      keepsSong: keepsSong,
      onCreate: (name, instrument) =>
          details = (name: name, instrument: instrument),
    ),
  );
  final chosen = details;
  if (chosen == null || !context.mounted) return null;

  final song = keepsSong
      ? ref.read(songwriterProvider.notifier).materializeCurrentContent()
      : null;
  final result = await createWriterProjectWithPrompts(
    context,
    ref,
    name: chosen.name,
    defaultHarmonyInstrument: chosen.instrument,
    projectConfig: song == null
        ? null
        : projectConfigForSong(song, chosen.instrument),
    initialSession: song,
    requireSelectedProject: false,
  );
  if (result.succeeded && defaultInstrument == null) {
    // The first project's instrument is the one proposed for the next.
    await settings.setDefaultNewProjectHarmonyInstrument(chosen.instrument);
  }
  return result;
}

/// Creates a project and opens it, showing a dialog when that fails. The
/// project that was open keeps its draft.
///
/// [projectConfig], [initialSession] and [initialLibrary] let a caller open the
/// new project with its own tempo / metre / key, Writer content and saves, as
/// an import does; with [requireSelectedProject] false it needs no project to
/// start from.
Future<WriterProjectCreationResult> createWriterProjectWithPrompts(
  BuildContext context,
  WidgetRef ref, {
  required String name,
  required HarmonyLaneInstrument defaultHarmonyInstrument,
  ProjectConfig? projectConfig,
  SongwriterProjectSnapshot? initialSession,
  WriterProjectLibrarySeed? initialLibrary,
  bool requireSelectedProject = true,
}) async {
  final result = await ref
      .read(songwriterProvider.notifier)
      .createSaveProject(
        name: name,
        defaultHarmonyInstrument: defaultHarmonyInstrument,
        disposition: WriterProjectCreationDisposition.keep,
        projectConfig: projectConfig,
        initialSession: initialSession,
        initialLibrary: initialLibrary,
        requireSelectedProject: requireSelectedProject,
      );
  if (!context.mounted || result.succeeded) return result;

  await showStudioDialog<void>(
    context: context,
    builder: (dialogContext) => MuzicianDialog(
      title: 'Could not create the project',
      content: Text(_writerProjectCreationError(result.status)),
      actions: [
        MuzicianDialogButton(
          'OK',
          emphasis: MuzicianDialogEmphasis.primary,
          onPressed: () => Navigator.pop(dialogContext),
        ),
      ],
    ),
  );
  return result;
}

String _writerProjectCreationError(
  WriterProjectCreationStatus status,
) => switch (status) {
  WriterProjectCreationStatus.created => '',
  WriterProjectCreationStatus.cancelled => 'Creation was cancelled.',
  WriterProjectCreationStatus.dispositionRequired =>
    'Choose what to do with the current Writer session.',
  WriterProjectCreationStatus.invalidName =>
    'Enter a project name with 1 to 60 characters.',
  WriterProjectCreationStatus.noSelectedProject => 'Open a project first.',
  WriterProjectCreationStatus.busy =>
    'Another project change is in progress. Try again.',
  WriterProjectCreationStatus.storageFailure =>
    'The project could not be saved. Nothing else changed.',
  WriterProjectCreationStatus.recoveryRequired =>
    'Writer save recovery is required before another project can be created.',
};

class _NewProjectForm extends StatefulWidget {
  const _NewProjectForm({
    required this.instrument,
    required this.keepsSong,
    required this.onCreate,
  });

  /// Chosen when the form opens; null makes the user choose.
  final HarmonyLaneInstrument? instrument;
  final bool keepsSong;
  final void Function(String name, HarmonyLaneInstrument instrument) onCreate;

  @override
  State<_NewProjectForm> createState() => _NewProjectFormState();
}

class _NewProjectFormState extends State<_NewProjectForm> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  late HarmonyLaneInstrument? _instrument = widget.instrument;
  bool _showInstrumentError = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _submit() {
    final validName = _formKey.currentState!.validate();
    final instrument = _instrument;
    if (instrument == null) setState(() => _showInstrumentError = true);
    if (!validName || instrument == null) return;
    widget.onCreate(_name.text.trim(), instrument);
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final palette = StudioPalette.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
      child: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (widget.keepsSong)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text(
                  'The song on screen moves into this project.',
                  style: TextStyle(color: palette.textSecondary, fontSize: 13),
                ),
              ),
            TextFormField(
              key: const Key('writerProjectNameField'),
              controller: _name,
              autofocus: true,
              maxLength: 60,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(labelText: 'Name'),
              validator: (value) => isValidFolderName(value ?? '')
                  ? null
                  : 'Enter a name with 1 to 60 characters.',
              onFieldSubmitted: (_) => _submit(),
            ),
            const SizedBox(height: 8),
            Text(
              'Chords on',
              style: TextStyle(
                color: palette.textPrimary,
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              'The chord track every new section starts with. '
              'You can add the other one later.',
              style: TextStyle(color: palette.textSecondary, fontSize: 13),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final (instrument, icon, label) in const [
                  (
                    HarmonyLaneInstrument.fretboard,
                    Icons.grid_on_rounded,
                    'Guitar',
                  ),
                  (HarmonyLaneInstrument.piano, Icons.piano_outlined, 'Piano'),
                ])
                  _InstrumentButton(
                    key: Key('writerProjectInstrument_${instrument.name}'),
                    icon: icon,
                    label: label,
                    chosen: _instrument == instrument,
                    onTap: () => setState(() {
                      _instrument = instrument;
                      _showInstrumentError = false;
                    }),
                  ),
              ],
            ),
            if (_showInstrumentError)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  'Choose Guitar or Piano to continue.',
                  style: TextStyle(color: palette.red, fontSize: 13),
                ),
              ),
            const SizedBox(height: 16),
            Align(
              alignment: Alignment.centerRight,
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  TextButton(
                    key: const Key('writerProjectDetailsCancel'),
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('Cancel'),
                  ),
                  FilledButton(
                    key: const Key('writerProjectDetailsContinue'),
                    onPressed: _submit,
                    child: const Text('Create project'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// One of the instruments of a new project, filled when chosen.
class _InstrumentButton extends StatelessWidget {
  const _InstrumentButton({
    super.key,
    required this.icon,
    required this.label,
    required this.chosen,
    required this.onTap,
  });
  final IconData icon;
  final String label;
  final bool chosen;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = StudioPalette.of(context);
    return MergeSemantics(
      child: Semantics(
        inMutuallyExclusiveGroup: true,
        checked: chosen,
        child: OutlinedButton.icon(
          style: chosen
              ? OutlinedButton.styleFrom(
                  foregroundColor: palette.sky,
                  backgroundColor: palette.sky.withValues(alpha: 0.12),
                  side: BorderSide(color: palette.sky),
                )
              : null,
          onPressed: onTap,
          icon: Icon(icon, size: 18),
          label: Text(label),
        ),
      ),
    );
  }
}

class _RenameProjectDialog extends StatefulWidget {
  const _RenameProjectDialog({required this.name});
  final String name;

  @override
  State<_RenameProjectDialog> createState() => _RenameProjectDialogState();
}

class _RenameProjectDialogState extends State<_RenameProjectDialog> {
  late final _name = TextEditingController(
    text: widget.name,
  )..selection = TextSelection(baseOffset: 0, extentOffset: widget.name.length);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _rename() {
    if (isValidFolderName(_name.text)) {
      Navigator.pop(context, _name.text.trim());
    }
  }

  @override
  Widget build(BuildContext context) => MuzicianDialog(
    title: 'Rename project',
    content: TextField(
      key: const Key('projectRenameField'),
      controller: _name,
      autofocus: true,
      maxLength: 60,
      textCapitalization: TextCapitalization.sentences,
      decoration: const InputDecoration(labelText: 'Name'),
      onChanged: (_) => setState(() {}),
      onSubmitted: (_) => _rename(),
    ),
    actions: [
      MuzicianDialogButton('Cancel', onPressed: () => Navigator.pop(context)),
      MuzicianDialogButton(
        'Rename',
        buttonKey: const Key('projectRenameConfirm'),
        emphasis: MuzicianDialogEmphasis.primary,
        onPressed: isValidFolderName(_name.text) ? _rename : null,
      ),
    ],
  );
}

/// Deletes [project] after counting what goes with it: no undo covers it.
Future<void> _confirmDeleteProject(
  BuildContext context,
  WidgetRef ref,
  SaveFolder project,
) async {
  final state = ref.read(saveSystemProvider);
  final saves = getSavesInSubtree(state.folders, state.saves, project.id);
  final versions = saves
      .where((save) => save.snapshot is SongwriterProjectSnapshot)
      .length;
  final ideas = saves.length - versions;
  final subtree = getSubtreeFolderIds(state.folders, project.id);
  // The folders the Writer keeps for its sections are not the user's to lose.
  final folders = state.folders
      .where(
        (folder) =>
            folder.id != project.id &&
            subtree.contains(folder.id) &&
            folder.writerSectionId == null &&
            folder.writerLaneKind == null,
      )
      .length;
  final song = state.selectedProjectId == project.id
      ? ref.read(songwriterProvider)
      : ref.read(songwriterSessionsProvider)[project.id];
  final sections = song?.sections.length ?? 0;
  String count(int n, String one) => '$n $one${n == 1 ? '' : 's'}';
  final losses = [
    if (sections > 0) 'its Writer song (${count(sections, 'section')})',
    if (versions > 0) count(versions, 'version'),
    if (ideas > 0) count(ideas, 'saved idea'),
    if (folders > 0) count(folders, 'folder'),
  ];
  final last = losses.isEmpty ? null : losses.removeLast();
  final confirmed = await showStudioDialog<bool>(
    context: context,
    builder: (context) => MuzicianDialog(
      title: 'Delete “${project.name}”?',
      content: Text(
        last == null
            ? 'The project is empty. This cannot be undone.'
            : 'This deletes ${[if (losses.isNotEmpty) losses.join(', '), last].join(' and ')}. '
                  'It cannot be undone.',
      ),
      actions: [
        MuzicianDialogButton(
          'Cancel',
          onPressed: () => Navigator.pop(context, false),
        ),
        MuzicianDialogButton(
          'Delete',
          buttonKey: const Key('projectDeleteConfirm'),
          emphasis: MuzicianDialogEmphasis.destructive,
          onPressed: () => Navigator.pop(context, true),
        ),
      ],
    ),
  );
  if (confirmed != true || !context.mounted) return;
  await ref.read(saveSystemProvider.notifier).deleteProject(project.id);
}
