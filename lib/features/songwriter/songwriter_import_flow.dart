/// Writer import of song files.
///
/// Picks a file and dispatches on its extension:
///
/// * `.json` — a `muzician-exchange` version 1 file, validated against the
///   bundled schema and opened as a new Writer project, with its chord shapes
///   filed in the project's Harmony library;
/// * `.mid` / `.midi` — a Standard MIDI File, converted by
///   [importMidiFile] into a Writer project of Melody and Drum lanes, followed
///   by a summary of what the Writer model could not keep.
///
/// Refusals (wrong format, wrong version, schema violations, corrupt or
/// unreadable files) are shown in a dialog and leave the current project
/// untouched.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/harmony_lane_instrument.dart';
import '../../models/project_config.dart';
import '../../schema/rules/midi_import_rules.dart';
import '../../schema/rules/muzician_exchange_import_rules.dart';
import '../../store/songwriter_store.dart' show WriterProjectLibrarySeed;
import '../../theme/studio_theme.dart';
import '../../ui/core/muzician_dialog.dart';
import '../../ui/project_picker_sheet.dart';

/// File extensions the import accepts.
const writerImportExtensions = ['json', 'mid', 'midi'];

/// Opens the file picker and imports the chosen file as a new Writer project.
/// Returns without doing anything when the picker is cancelled.
Future<void> showWriterImportFlow(BuildContext context, WidgetRef ref) async {
  final picked = await FilePicker.platform.pickFiles(
    type: FileType.custom,
    allowedExtensions: writerImportExtensions,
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
  if (!context.mounted) return;
  await importWriterFileBytes(context, ref, fileName: file!.name, bytes: bytes);
}

/// Whether [bytes] named [fileName] is a Standard MIDI File: by extension,
/// or by the `MThd` header when the name says nothing.
///
/// The header check is a fallback for callers that hand over bytes directly
/// (and for pickers that ignore the extension filter). It is not a way for a
/// user to import a file the picker's `json` / `mid` / `midi` filter hides:
/// whether that filter lets a `.mid` be chosen on iOS and Android has not been
/// verified on a device.
bool isMidiImportFile(String fileName, Uint8List bytes) {
  final lower = fileName.toLowerCase();
  if (lower.endsWith('.mid') || lower.endsWith('.midi')) return true;
  if (lower.endsWith('.json')) return false;
  return bytes.length >= 4 &&
      String.fromCharCodes(bytes.sublist(0, 4)) == 'MThd';
}

/// Imports the already read file [bytes] as a new Writer project, choosing the
/// reader by [fileName] (see [isMidiImportFile]).
Future<void> importWriterFileBytes(
  BuildContext context,
  WidgetRef ref, {
  required String fileName,
  required Uint8List bytes,
}) => isMidiImportFile(fileName, bytes)
    ? _importMidi(context, ref, fileName: fileName, bytes: bytes)
    : _importExchange(context, ref, bytes);

Future<void> _importExchange(
  BuildContext context,
  WidgetRef ref,
  Uint8List bytes,
) async {
  final MuzicianExchangeImport imported;
  try {
    final schema = jsonDecode(
      await rootBundle.loadString(muzicianExchangeSchemaAsset),
    ) as Map<String, dynamic>;
    imported = importMuzicianExchange(utf8.decode(bytes), schema: schema);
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
  final project = imported.project;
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
    initialLibrary: muzicianExchangeLibrarySeed(imported),
    // A file is a whole song: it needs no project to start from.
    requireSelectedProject: false,
  );
  if (!context.mounted || result?.succeeded != true) return;
  ScaffoldMessenger.maybeOf(context)
    ?..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(muzicianExchangeImportSummary(name, imported)),
        duration: Duration(seconds: imported.libraryNotice == null ? 4 : 8),
      ),
    );
}

/// The library folder and saves for [imported], or null when it has none.
WriterProjectLibrarySeed? muzicianExchangeLibrarySeed(
  MuzicianExchangeImport imported,
) => imported.libraryChords.isEmpty
    ? null
    : WriterProjectLibrarySeed(
        folderName: muzicianExchangeLibraryFolderName,
        saves: [
          for (final chord in imported.libraryChords)
            (id: chord.id, name: chord.name, snapshot: chord.snapshot),
        ],
      );

/// The confirmation shown after a successful import.
String muzicianExchangeImportSummary(
  String projectName,
  MuzicianExchangeImport imported,
) {
  int count(HarmonyLaneInstrument instrument) => imported.libraryChords
      .where((chord) => chord.snapshot.harmonyInstrument == instrument)
      .length;
  final shapes = [
    for (final (instrument, label) in const [
      (HarmonyLaneInstrument.fretboard, 'Fretboard'),
      (HarmonyLaneInstrument.piano, 'Piano'),
    ])
      if (count(instrument) > 0) '${count(instrument)} $label',
  ];
  final total = imported.libraryChords.length;
  final library = shapes.isEmpty
      ? ''
      : ' ${shapes.join(' and ')} shape${total == 1 ? '' : 's'} added to the '
            'Harmony library in “$muzicianExchangeLibraryFolderName”.';
  final notice = imported.libraryNotice == null
      ? ''
      : ' ${imported.libraryNotice}';
  return 'Imported “$projectName”.$library$notice';
}

Future<void> _importMidi(
  BuildContext context,
  WidgetRef ref, {
  required String fileName,
  required Uint8List bytes,
}) async {
  final name = midiImportProjectName(fileName);
  final MidiImport imported;
  try {
    imported = importMidiFile(bytes, name: name);
  } on MidiImportException catch (error) {
    if (context.mounted) await _showImportError(context, error.message);
    return;
  } catch (_) {
    if (context.mounted) {
      await _showImportError(
        context,
        'The selected file could not be read as a MIDI file.',
      );
    }
    return;
  }

  if (!context.mounted) return;
  final project = imported.project;
  final result = await createWriterProjectWithPrompts(
    context,
    ref,
    name: name,
    defaultHarmonyInstrument: HarmonyLaneInstrument.piano,
    projectConfig: ProjectConfig(
      keyRootPc: project.config.keyRoot,
      keyScaleName: project.config.keyScaleName,
      tempo: project.config.tempo,
      beatsPerBar: project.config.beatsPerBar,
      beatUnit: project.config.beatUnit,
      defaultHarmonyInstrument: HarmonyLaneInstrument.piano,
    ),
    initialSession: project,
    // A file is a whole song: it needs no project to start from.
    requireSelectedProject: false,
  );
  if (!context.mounted || result?.succeeded != true) return;
  await showStudioDialog<void>(
    context: context,
    builder: (_) =>
        MidiImportSummaryDialog(name: name, report: imported.report),
  );
}

/// The dialog shown after a MIDI import: the outcome in one line, then what
/// the Writer could not keep ([MidiImportReport.losses]).
class MidiImportSummaryDialog extends StatefulWidget {
  const MidiImportSummaryDialog({
    super.key,
    required this.name,
    required this.report,
  });

  final String name;
  final MidiImportReport report;

  @override
  State<MidiImportSummaryDialog> createState() =>
      _MidiImportSummaryDialogState();
}

class _MidiImportSummaryDialogState extends State<MidiImportSummaryDialog> {
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MuzicianDialog(
    title: 'Imported “${widget.name}”',
    // The list can be longer than a phone screen: the bar shows it scrolls.
    content: Scrollbar(
      controller: _scroll,
      thumbVisibility: true,
      child: SingleChildScrollView(
        key: const Key('writerMidiImportSummary'),
        controller: _scroll,
        child: Padding(
          padding: const EdgeInsets.only(right: 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(widget.report.headline),
              const SizedBox(height: 12),
              const Text('Not carried over:'),
              for (final line in widget.report.losses)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text('• $line'),
                ),
            ],
          ),
        ),
      ),
    ),
    actions: [
      MuzicianDialogButton(
        'OK',
        buttonKey: const Key('writerMidiImportSummaryOk'),
        emphasis: MuzicianDialogEmphasis.primary,
        onPressed: () => Navigator.pop(context),
      ),
    ],
  );
}

/// The project name for a MIDI file called [fileName]: the name without its
/// extension, tidied like an exchange title.
String midiImportProjectName(String fileName) {
  final stem = fileName.replaceFirst(
    RegExp(r'\.(mid|midi)$', caseSensitive: false),
    '',
  );
  final name = muzicianExchangeProjectName(
    stem.replaceAll(RegExp(r'[_]+'), ' '),
  );
  return name == 'Imported song' ? 'Imported MIDI' : name;
}

Future<void> _showImportError(BuildContext context, String message) =>
    showStudioDialog<void>(
      context: context,
      builder: (dialogContext) => MuzicianDialog(
        title: 'Could not import this file',
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(message),
            const SizedBox(height: 8),
            const Text('Your current project is unchanged.'),
          ],
        ),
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
