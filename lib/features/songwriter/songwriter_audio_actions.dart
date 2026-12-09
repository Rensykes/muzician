import 'package:audioplayers/audioplayers.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';
import '../../theme/studio_theme.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/arrangement_content.dart' show AudioAsset;
import '../../models/songwriter.dart' show AudioFitMode;
import '../../schema/rules/piano_roll_playback_rules.dart' as pr_rules;
import '../../schema/rules/songwriter_audio_rules.dart';
import '../../schema/rules/songwriter_playback_rules.dart'
    show sectionAuditionBed;
import '../../schema/rules/songwriter_rules.dart';
import '../../store/save_system_store.dart';
import '../../store/audio_repository.dart';
import '../../store/songwriter_audio_recorder_store.dart'
    show SongwriterRecordMonitor;
import '../../store/songwriter_store.dart';
import 'songwriter_audio_picker_sheet.dart';
import 'songwriter_audio_recorder_sheet.dart';

/// Opens the record/import picker for an audio lane and commits the result as
/// an AudioAsset + AudioClip + audio block at [startBar].
Future<void> showSongwriterAudioPicker(
  WidgetRef ref, {
  required BuildContext context,
  required String sectionId,
  required String laneId,
  required int startBar,
  required int sectionLengthBars,
}) async {
  await showStudioModalBottomSheet<void>(
    context: context,
    builder: (context) => SongwriterAudioPickerSheet(
      onRecord: () async {
        Navigator.of(context).pop();
        final project = ref.read(songwriterProvider);
        final cfg = project.config;
        final measureTicks = cfg.measureTicks;
        // Bars available from this clip's start to the section end, and the
        // wall-clock duration of one bar at the project tempo — together they
        // drive the recorder's bar-progress indicator.
        final msPerBar =
            (pr_rules.tickDuration(cfg.tempo) * measureTicks).inMicroseconds /
            1000.0;
        final targetBars = audioBlockDefaultSpan(
          sectionLengthBars: sectionLengthBars,
          startBar: startBar,
        );
        // Record-time monitor template (backing + metronome both enabled; the
        // sheet's toggles flip them via copyWith). Null when the section can't
        // be resolved, which disables the backing/metronome toggles.
        final section = project.sections
            .where((s) => s.id == sectionId)
            .firstOrNull;
        SongwriterRecordMonitor? template;
        if (section != null) {
          final sectionClips = songwriterSectionSchedulableClips(
            project,
            sectionId,
          );
          template = SongwriterRecordMonitor(
            backing: true,
            metronome: true,
            tempo: cfg.tempo,
            beatTicks: cfg.ticksPerBeat,
            measureTicks: measureTicks,
            loopTicks: section.lengthBars * measureTicks,
            loopMs: sectionClips.loopMs,
            bed: sectionAuditionBed(
              section,
              cfg,
              ref.read(saveSystemProvider).saves,
              projectId: ref.read(saveSystemProvider).selectedProjectId,
              folders: ref.read(saveSystemProvider).folders,
              drumPatterns: project.drumPatterns,
            ),
            clips: sectionClips.clips,
          );
        }
        final asset = await showStudioModalBottomSheet<AudioAsset?>(
          context: context,
          isScrollControlled: true,
          isDismissible: false,
          enableDrag: false,
          builder: (context) => SongwriterAudioRecorderSheet(
            monitorTemplate: template,
            countInBarMs: songwriterAudioTickToMs(measureTicks, cfg),
            countInBeats: cfg.beatsPerBar,
            targetBars: targetBars,
            msPerBar: msPerBar,
          ),
        );
        if (asset != null) {
          // A mic take plays once and spans only the bars it actually fills
          // (rounded up), not the whole section.
          final recSpan = recordedClipSpanBars(
            durationMs: asset.durationMs,
            msPerBar: msPerBar,
            maxBars: targetBars,
          );
          _commit(
            ref,
            sectionId,
            laneId,
            startBar,
            sectionLengthBars,
            asset,
            fitMode: AudioFitMode.oneShot,
            spanBars: recSpan,
          );
        }
      },
      onImport: () async {
        Navigator.of(context).pop();
        final picked = await FilePicker.platform.pickFiles(
          type: FileType.custom,
          allowedExtensions: const ['wav', 'mp3', 'm4a'],
          withData: kIsWeb,
        );
        final file = picked?.files.isNotEmpty == true
            ? picked!.files.first
            : null;
        if (file == null) return;
        final asset = await importPickedAudioFile(
          ref.read(songwriterAudioRepositoryProvider),
          file,
        );
        if (asset == null) return;
        _commit(ref, sectionId, laneId, startBar, sectionLengthBars, asset);
      },
    ),
  );
}

/// Probes the length of a compressed clip; null when it cannot be read.
typedef AudioDurationProbe = Future<int?> Function(Source source);

Future<int?> _probeDurationMs(Source source) async {
  final probe = AudioPlayer();
  try {
    await probe.setSource(source);
    return (await probe.getDuration())?.inMilliseconds;
  } catch (_) {
    return null; // the repository falls back to 0
  } finally {
    await probe.dispose();
  }
}

/// Stores a file chosen with the picker and returns its asset, or null when
/// the pick carries neither bytes nor a readable path.
///
/// The web picker returns bytes (`withData`) and only a `blob:` URL as `path`,
/// which `dart:io` cannot read and which has no extension, so bytes win
/// whenever they are present; native pickers return a path.
Future<AudioAsset?> importPickedAudioFile(
  AudioRepository repo,
  PlatformFile file, {
  AudioDurationProbe probeDuration = _probeDurationMs,
}) async {
  final bytes = file.bytes;
  final path = bytes == null && !kIsWeb ? file.path : null;
  if (bytes == null && path == null) return null;
  final ext = file.name.split('.').last.toLowerCase();
  int? durationMs;
  if (ext != 'wav') {
    durationMs = await probeDuration(
      bytes != null
          ? BytesSource(bytes, mimeType: audioMimeType(ext))
          : DeviceFileSource(path!),
    );
  }
  if (bytes != null) {
    return repo.importExternalBytes(
      bytes: bytes,
      sourceLabel: file.name,
      explicitDurationMs: durationMs,
    );
  }
  return repo.importExternalFile(
    sourcePath: path!,
    sourceLabel: file.name,
    explicitDurationMs: durationMs,
  );
}

void _commit(
  WidgetRef ref,
  String sectionId,
  String laneId,
  int startBar,
  int sectionLengthBars,
  AudioAsset asset, {
  AudioFitMode fitMode = AudioFitMode.loop,
  int? spanBars,
}) {
  final store = ref.read(songwriterProvider.notifier);
  store.runHistoryGroup(() {
    store.addAudioAsset(asset);
    final clipId = store.addAudioClip(
      assetId: asset.id,
      durationMs: asset.durationMs,
      fitMode: fitMode,
    );
    final span =
        spanBars ??
        audioBlockDefaultSpan(
          sectionLengthBars: sectionLengthBars,
          startBar: startBar,
        );
    store.addAudioBlock(
      sectionId: sectionId,
      laneId: laneId,
      audioClipId: clipId,
      startBar: startBar,
      spanBars: span,
    );
  });
}
