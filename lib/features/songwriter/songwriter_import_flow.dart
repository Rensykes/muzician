/// Writer import of `muzician-exchange` version 1 files.
///
/// Picks a `.muzician.json` file, validates it against the bundled schema and
/// opens it as a new Writer project. Refusals (wrong format, wrong version,
/// schema violations, unreadable files) are shown in a dialog and leave the
/// current project untouched.
library;

import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/harmony_lane_instrument.dart';
import '../../models/project_config.dart';
import '../../models/songwriter.dart';
import '../../schema/rules/muzician_exchange_import_rules.dart';
import '../../theme/studio_theme.dart';
import '../../ui/core/muzician_dialog.dart';
import '../../ui/project_picker_sheet.dart';

/// Opens the file picker and imports the chosen exchange file as a new
/// Writer project. Returns without doing anything when the picker is
/// cancelled.
Future<void> showWriterImportFlow(BuildContext context, WidgetRef ref) async {
  final picked = await FilePicker.platform.pickFiles(
    type: FileType.custom,
    allowedExtensions: const ['json'],
    withData: true,
  );
  final file = picked?.files.isNotEmpty == true ? picked!.files.first : null;
  final bytes = file?.bytes;
  if (bytes == null) {
    if (file == null) return; // cancelled
    if (context.mounted) {
      await _showImportError(context, 'The selected file could not be read.');
    }
    return;
  }

  final SongwriterProjectSnapshot project;
  try {
    final schema =
        jsonDecode(await rootBundle.loadString(muzicianExchangeSchemaAsset))
            as Map<String, dynamic>;
    project = importMuzicianExchange(utf8.decode(bytes), schema: schema);
  } on MuzicianExchangeException catch (error) {
    if (context.mounted) await _showImportError(context, error.message);
    return;
  } catch (_) {
    if (context.mounted) {
      await _showImportError(
        context,
        'The selected file could not be read as a muzician-exchange file.',
      );
    }
    return;
  }

  if (!context.mounted) return;
  final name = muzicianExchangeProjectName(project.name);
  final result = await createWriterProjectWithPrompts(
    context,
    ref,
    name: name,
    defaultHarmonyInstrument: HarmonyLaneInstrument.fretboard,
    projectConfig: ProjectConfig(
      keyRootPc: project.config.keyRoot,
      keyScaleName: project.config.keyScaleName,
      tempo: project.config.tempo,
      beatsPerBar: project.config.beatsPerBar,
      beatUnit: project.config.beatUnit,
      defaultHarmonyInstrument: HarmonyLaneInstrument.fretboard,
    ),
    initialSession: project,
  );
  if (!context.mounted || result?.succeeded != true) return;
  ScaffoldMessenger.maybeOf(context)
    ?..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text('Imported “$name”.')));
}

Future<void> _showImportError(BuildContext context, String message) =>
    showStudioDialog<void>(
      context: context,
      builder: (dialogContext) => MuzicianDialog(
        title: 'Could not import this file',
        content: Text(message),
        actions: [
          MuzicianDialogButton(
            'OK',
            buttonKey: const Key('writerImportErrorOk'),
            emphasis: MuzicianDialogEmphasis.primary,
            onPressed: () => Navigator.pop(dialogContext),
          ),
        ],
      ),
    );
