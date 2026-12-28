/// What happens to a song that belongs to no project. It lives only on screen,
/// and opening a project replaces it, so it is offered a project of its own:
/// when the user opens another project, from any screen, and when an action of
/// the Writer needs a project.
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/harmony_lane_instrument.dart';
import '../../models/project_config.dart';
import '../../models/save_system.dart';
import '../../models/songwriter.dart';
import '../../schema/rules/save_system_rules.dart';
import '../../store/save_system_store.dart';
import '../../store/songwriter_store.dart';
import '../../ui/core/muzician_dialog.dart';
import '../../ui/project_picker_sheet.dart';
import '../../theme/studio_theme.dart';

/// Whether opening a project would lose the song on screen. A song in a
/// project or in the Dump is kept as that folder's draft.
bool hasSongWithoutProject(WidgetRef ref) =>
    ref.read(selectedProjectProvider) == null &&
    ref.read(songwriterProvider).sections.isNotEmpty;

enum SongWithoutProjectChoice { keep, replace }

/// Asks what to do with a song without a project before [consequence]. Null
/// when the user cancelled.
Future<SongWithoutProjectChoice?> askAboutSongWithoutProject(
  BuildContext context, {
  required String consequence,
  String replaceLabel = 'Replace song',
}) => showStudioDialog<SongWithoutProjectChoice>(
  context: context,
  builder: (context) => MuzicianDialog(
    title: 'This song has no project yet',
    content: Text(consequence),
    actions: [
      MuzicianDialogButton('Cancel', onPressed: () => Navigator.pop(context)),
      MuzicianDialogButton(
        replaceLabel,
        buttonKey: const Key('writerGateReplaceSong'),
        emphasis: MuzicianDialogEmphasis.destructive,
        onPressed: () =>
            Navigator.pop(context, SongWithoutProjectChoice.replace),
      ),
      MuzicianDialogButton(
        'Keep in new project',
        buttonKey: const Key('writerGateKeepSong'),
        emphasis: MuzicianDialogEmphasis.primary,
        onPressed: () => Navigator.pop(context, SongWithoutProjectChoice.keep),
      ),
    ],
  ),
);

/// Call it before opening another project. True when nothing would be lost,
/// when the song now has a project of its own, or when the user gave it up.
Future<bool> confirmLeavingSongWithoutProject(
  BuildContext context,
  WidgetRef ref, {
  String consequence = 'Opening another project replaces the song.',
}) async {
  if (!hasSongWithoutProject(ref)) return true;
  final choice = await askAboutSongWithoutProject(
    context,
    consequence: consequence,
  );
  if (choice == null || !context.mounted) return false;
  return choice == SongWithoutProjectChoice.replace ||
      await _keepInNewProject(context, ref);
}

/// Whether the song on screen belongs to a project, after offering it one when
/// it does not. [reason] says why the action needs a project. False when the
/// user cancelled or opened another project, which holds another song.
Future<bool> ensureWriterProject(
  BuildContext context,
  WidgetRef ref, {
  required String reason,
}) async {
  if (ref.read(selectedProjectProvider)?.kind == SaveFolderKind.project) {
    return true;
  }
  return _askForProject(context, ref, reason: reason);
}

enum _Answer { keepSong, chooseProject }

Future<bool> _askForProject(
  BuildContext context,
  WidgetRef ref, {
  required String reason,
}) async {
  final inDump = ref.read(selectedProjectProvider) != null;
  final hasSong = ref.read(songwriterProvider).sections.isNotEmpty;
  final answer = await showStudioDialog<_Answer>(
    context: context,
    builder: (context) => MuzicianDialog(
      title: !hasSong
          ? 'No project is open'
          : inDump
          ? 'This song is in the Dump'
          : 'This song has no project yet',
      content: Text(
        [
          reason,
          // The picker itself asks before it replaces a song without a project.
          if (hasSong && inDump)
            'Opening another project leaves the song in the Dump.',
        ].join(' '),
      ),
      actions: [
        MuzicianDialogButton('Cancel', onPressed: () => Navigator.pop(context)),
        MuzicianDialogButton(
          'Choose project',
          buttonKey: const Key('writerGateChooseProject'),
          emphasis: hasSong
              ? MuzicianDialogEmphasis.normal
              : MuzicianDialogEmphasis.primary,
          onPressed: () => Navigator.pop(context, _Answer.chooseProject),
        ),
        if (hasSong)
          MuzicianDialogButton(
            inDump ? 'Copy to new project' : 'Keep in new project',
            buttonKey: const Key('writerGateKeepSong'),
            emphasis: MuzicianDialogEmphasis.primary,
            onPressed: () => Navigator.pop(context, _Answer.keepSong),
          ),
      ],
    ),
  );
  if (answer == null || !context.mounted) return false;
  if (answer == _Answer.keepSong) return _keepInNewProject(context, ref);
  await ProjectPickerSheet.show(context, allowDump: false);
  return false;
}

Future<bool> _keepInNewProject(BuildContext context, WidgetRef ref) async {
  final name = await showStudioDialog<String>(
    context: context,
    builder: (_) => const _ProjectNameDialog(),
  );
  if (name == null || !context.mounted) return false;
  final notifier = ref.read(songwriterProvider.notifier);
  final SongwriterProjectSnapshot song = notifier.materializeCurrentContent();
  final instrument = notifier.projectDefaultHarmonyInstrumentForSelectedProject;
  final result = await createWriterProjectWithPrompts(
    context,
    ref,
    name: name,
    defaultHarmonyInstrument: instrument,
    projectConfig: projectConfigForSong(song, instrument),
    initialSession: song,
    requireSelectedProject: false,
  );
  return result.succeeded;
}

/// The settings of a project created to hold [song].
ProjectConfig projectConfigForSong(
  SongwriterProjectSnapshot song,
  HarmonyLaneInstrument instrument,
) => ProjectConfig(
  keyRootPc: song.config.keyRoot,
  keyScaleName: song.config.keyScaleName,
  tempo: song.config.tempo,
  beatsPerBar: song.config.beatsPerBar,
  beatUnit: song.config.beatUnit,
  defaultHarmonyInstrument: instrument,
);

class _ProjectNameDialog extends StatefulWidget {
  const _ProjectNameDialog();

  @override
  State<_ProjectNameDialog> createState() => _ProjectNameDialogState();
}

class _ProjectNameDialogState extends State<_ProjectNameDialog> {
  final _name = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _create() {
    if (isValidFolderName(_name.text)) {
      Navigator.pop(context, _name.text.trim());
    }
  }

  @override
  Widget build(BuildContext context) => MuzicianDialog(
    title: 'New project',
    content: TextField(
      key: const Key('writerGateProjectName'),
      controller: _name,
      autofocus: true,
      maxLength: 60,
      textCapitalization: TextCapitalization.sentences,
      decoration: const InputDecoration(labelText: 'Name'),
      onChanged: (_) => setState(() {}),
      onSubmitted: (_) => _create(),
    ),
    actions: [
      MuzicianDialogButton('Cancel', onPressed: () => Navigator.pop(context)),
      MuzicianDialogButton(
        'Create',
        buttonKey: const Key('writerGateCreate'),
        emphasis: MuzicianDialogEmphasis.primary,
        onPressed: isValidFolderName(_name.text) ? _create : null,
      ),
    ],
  );
}
