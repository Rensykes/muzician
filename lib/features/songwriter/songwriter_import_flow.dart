/// Writer import of song files.
///
/// Picks a file and dispatches on its extension:
///
/// * `.json` — a `muzician-exchange` version 1 file, validated against the
///   bundled schema and opened as a new Writer project, with its chord shapes
///   filed in the project's Harmony library;
/// * `.mid` / `.midi` — a Standard MIDI File, converted by
///   [importMidiFile] into a Writer project of Melody and Drum lanes, followed
///   by a summary of what the Writer model could not keep;
/// * `.gp` / `.gpx` / `.gp3` / `.gp4` / `.gp5` — a Guitar Pro 3 to 8 score,
///   converted by [importGuitarProFile] with the string and fret of its
///   guitar notes. A preview offers Writer or practice before creation.
///   A version it does not read is refused with an explanation naming it.
///
/// Refusals (wrong format, wrong version, schema violations, corrupt or
/// unreadable files) are shown in a dialog and leave the current project
/// untouched.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../models/harmony_lane_instrument.dart';
import '../../models/project_config.dart';
import '../../schema/rules/guitar_pro_import_rules.dart';
import '../../schema/rules/midi_import_rules.dart';
import '../../schema/rules/muzician_exchange_import_rules.dart';
import '../../store/fretboard_store.dart' show fretboardProvider;
import '../../store/songwriter_playback_store.dart'
    show songwriterStartTickProvider;
import '../../store/songwriter_practice_store.dart'
    show songwriterPracticeProvider;
import '../../store/songwriter_store.dart' show WriterProjectLibrarySeed;
import '../../theme/studio_theme.dart';
import '../../ui/core/muzician_dialog.dart';
import '../../ui/project_picker_sheet.dart';
import 'songwriter_guitar_pro_preview.dart';
import 'songwriter_play_along.dart' show togglePlayAlongOpen;

/// File extensions the import accepts.
const writerImportExtensions = [
  'json',
  'mid',
  'midi',
  'gp',
  'gpx',
  // Guitar Pro 3/4/5 (binary): imported like `.gp` / `.gpx`.
  'gp3',
  'gp4',
  'gp5',
];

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

/// Whether [bytes] named [fileName] is a Guitar Pro file: by extension
/// (`.gp`, `.gpx`, `.gp3`, `.gp4`, `.gp5`), or by a
/// `BCFZ` / `BCFS` / `FICHIER GUITAR PRO` header when the name says nothing.
bool isGuitarProImportFile(String fileName, Uint8List bytes) {
  final lower = fileName.toLowerCase();
  if (RegExp(r'\.(gp|gpx|gp3|gp4|gp5)$').hasMatch(lower)) return true;
  if (lower.endsWith('.json') ||
      lower.endsWith('.mid') ||
      lower.endsWith('.midi')) {
    return false;
  }
  String head(int from, int to) =>
      bytes.length >= to ? String.fromCharCodes(bytes.sublist(from, to)) : '';
  return head(0, 4) == 'BCFZ' ||
      head(0, 4) == 'BCFS' ||
      head(1, 19) == 'FICHIER GUITAR PRO';
}

/// Imports the already read file [bytes] as a new Writer project, choosing the
/// reader by [fileName] (see [isMidiImportFile], [isGuitarProImportFile]).
Future<void> importWriterFileBytes(
  BuildContext context,
  WidgetRef ref, {
  required String fileName,
  required Uint8List bytes,
}) {
  if (isMidiImportFile(fileName, bytes)) {
    return _importMidi(context, ref, fileName: fileName, bytes: bytes);
  }
  if (isGuitarProImportFile(fileName, bytes)) {
    return _importGuitarPro(context, ref, fileName: fileName, bytes: bytes);
  }
  return _importExchange(context, ref, bytes);
}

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
    builder: (_) => WriterImportSummaryDialog(
      name: name,
      headline: imported.report.headline,
      lines: imported.report.losses,
    ),
  );
}

Future<void> _importGuitarPro(
  BuildContext context,
  WidgetRef ref, {
  required String fileName,
  required Uint8List bytes,
}) async {
  final name = guitarProImportProjectName(fileName);
  final GuitarProImport imported;
  try {
    imported = importGuitarProFile(bytes, name: name);
  } on GuitarProImportException catch (error) {
    if (context.mounted) {
      await _showImportError(context, error.message);
    }
    return;
  } catch (_) {
    if (context.mounted) {
      await _showImportError(
        context,
        'The selected file could not be read as a Guitar Pro file.',
      );
    }
    return;
  }

  if (!context.mounted) {
    return;
  }
  final choice = await showStudioDialog<GuitarProPreviewChoice>(
    context: context,
    builder: (_) =>
        GuitarProImportPreview(fileName: fileName, imported: imported),
  );
  if (!context.mounted || choice == null) {
    return;
  }

  final project = imported.project;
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
    // A file is a whole song: it needs no project to start from.
    requireSelectedProject: false,
  );
  if (!context.mounted || result?.succeeded != true) {
    return;
  }

  // Nothing in the preview or the outgoing-draft prompt changes the session.
  // Follow the full imported score, without filtering its tracks or sections.
  if (choice.tuning case final tuning?) {
    ref.read(fretboardProvider.notifier).setTuning(tuning);
  }
  ref.read(songwriterStartTickProvider.notifier).setTick(choice.startTick);
  ref.read(songwriterPracticeProvider.notifier)
    ..setFollowedLane(choice.lane.kind, choice.lane.index)
    ..setFollowedView(choice.view);
  if (choice.practice != ref.read(songwriterPracticeProvider).open) {
    togglePlayAlongOpen(context, ref);
  }
}

/// The MIDI import outcome and what Writer could not keep.
class WriterImportSummaryDialog extends StatefulWidget {
  const WriterImportSummaryDialog({
    super.key,
    required this.name,
    required this.headline,
    required this.lines,
  });

  final String name;
  final String headline;
  final List<String> lines;

  @override
  State<WriterImportSummaryDialog> createState() =>
      _WriterImportSummaryDialogState();
}

class _WriterImportSummaryDialogState extends State<WriterImportSummaryDialog> {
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
        key: const Key('writerImportSummary'),
        controller: _scroll,
        child: Padding(
          padding: const EdgeInsets.only(right: 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(widget.headline),
              const SizedBox(height: 12),
              const Text('Not carried over:'),
              for (final line in widget.lines)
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
        buttonKey: const Key('writerImportSummaryOk'),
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

/// The project name for a Guitar Pro file called [fileName]: the name without
/// its extension, tidied like an exchange title.
String guitarProImportProjectName(String fileName) {
  final stem = fileName.replaceFirst(
    RegExp(r'\.(gpx|gp[345]?)$', caseSensitive: false),
    '',
  );
  final name = muzicianExchangeProjectName(
    stem.replaceAll(RegExp(r'[_]+'), ' '),
  );
  return name == 'Imported song' ? 'Imported Guitar Pro' : name;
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
