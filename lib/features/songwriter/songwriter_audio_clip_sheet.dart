import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/arrangement_content.dart' show AudioAsset;
import '../../models/songwriter.dart';
import '../../schema/rules/songwriter_playback_rules.dart';
import '../../schema/rules/songwriter_segment_rules.dart';
import '../../schema/rules/songwriter_slice_rules.dart';
import '../../store/save_system_store.dart';
import '../../store/settings_store.dart';
import '../../store/songwriter_audio_audition_store.dart';
import '../../store/songwriter_playback_store.dart';
import '../../store/songwriter_slice_controller.dart';
import '../../store/songwriter_store.dart';
import '../../store/songwriter_stretch_controller.dart';
import '../../theme/studio_theme.dart';
import '../../utils/note_utils.dart';
import 'songwriter_audio_clip_body.dart';
import '../_mockup_shell.dart' show showWidgetSheet;
import 'harmony_chord_sheet.dart';
import 'songwriter_audio_lane_row.dart' show fitGlyph;
import 'songwriter_slice_markers.dart';

Future<void> showSongwriterAudioClipSheet({
  required BuildContext context,
  required String sectionId,
  required String laneId,
  required String clipId,
}) => showWidgetSheet(
  context: context,
  title: 'Audio Clip',
  child: SongwriterAudioClipBody(
    sectionId: sectionId,
    laneId: laneId,
    clipId: clipId,
  ),
);

class SongwriterAudioClipBody extends ConsumerStatefulWidget {
  const SongwriterAudioClipBody({
    super.key,
    required this.sectionId,
    required this.laneId,
    required this.clipId,
  });
  final String sectionId;
  final String laneId;
  final String clipId;

  @override
  ConsumerState<SongwriterAudioClipBody> createState() =>
      _SongwriterAudioClipBodyState();
}

class _SongwriterAudioClipBodyState
    extends ConsumerState<SongwriterAudioClipBody> {
  // ── Slice mode (ephemeral; not persisted) ──
  bool _sliceMode = false;
  double _sensitivity = 0.5;
  // Cut positions as fractions 0..1 across the clip's TRIMMED region. Seeded
  // from auto-detected onsets, then editable by add/move/delete gestures.
  List<double> _markerFracs = const [];

  /// Length of the clip's trimmed region, in samples. The slice controller's
  /// onsets and the marker fractions both live in this region space (region
  /// origin = `clip.trimStartMs`), so onset/total conversions use this.
  int _regionSamples(AudioAsset asset, AudioClip clip) {
    final sr = asset.sampleRate <= 0 ? 44100 : asset.sampleRate;
    final regionMs =
        (clip.trimEndMs == 0 ? asset.durationMs : clip.trimEndMs) -
        clip.trimStartMs;
    return (regionMs * sr / 1000).round();
  }

  @override
  void dispose() {
    // Stop anything still sounding when the sheet pops — both the in-drawer
    // audition loop and the project transport (the user may have started it to
    // watch the playhead). Guarded: in widget tests the enclosing ProviderScope
    // container can be torn down before this widget unmounts, making `ref`
    // unusable.
    try {
      ref.read(songwriterAudioAuditionProvider.notifier).stop();
      ref.read(songwriterPlaybackProvider.notifier).stopPlayback();
    } catch (_) {
      // Provider container already disposed — nothing left to stop.
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final sectionId = widget.sectionId;
    final laneId = widget.laneId;
    final clipId = widget.clipId;

    final project = ref.watch(songwriterProvider);
    final clip = project.audioClips.where((c) => c.id == clipId).firstOrNull;
    if (clip == null) return const SizedBox.shrink();
    final asset = project.audioAssets
        .where((a) => a.id == clip.assetId)
        .firstOrNull;
    final section = project.sections
        .where((s) => s.id == sectionId)
        .firstOrNull;
    final block = section?.lanes
        .where((l) => l.id == laneId)
        .expand((l) => l.blocks)
        .where((b) => b.audioClipId == clipId)
        .firstOrNull;
    if (asset == null || section == null || block == null) {
      return const SizedBox.shrink();
    }
    final store = ref.read(songwriterProvider.notifier);
    // Largest span that still fits the section from this block's start: a block
    // at startBar S may run to the section end, i.e. span = lengthBars - S.
    // (Previously `lengthBars - 1`, which capped an 8-bar section at 7 and
    // ignored startBar entirely.)
    final maxSpan = (section.lengthBars - block.startBar).clamp(
      1,
      section.lengthBars < 1 ? 1 : section.lengthBars,
    );

    void rerenderIfStretch() {
      final cur = ref
          .read(songwriterProvider)
          .audioClips
          .where((c) => c.id == clipId)
          .firstOrNull;
      if (cur != null && cur.fitMode == AudioFitMode.stretch) {
        ref.read(songwriterStretchControllerProvider).rerender(clipId);
      }
    }

    final regionSamples = _regionSamples(asset, clip);
    // Slicing needs decoded PCM. `peaks` is only populated for recorded WAVs
    // (mp3/m4a/web imports carry empty peaks), so it's our WAV proxy + gate.
    final canSlice = asset.peaks.isNotEmpty;

    // New detection results refresh the auto markers. Simplest honest policy:
    // replace the marker set with the latest detection; the user's add/move/
    // delete edits then apply on top until the next detect() lands.
    ref.listen<SliceDetectionState>(songwriterSliceControllerProvider, (
      prev,
      next,
    ) {
      if (!_sliceMode || next.processing) return;
      if (regionSamples <= 0) return;
      setState(() {
        _markerFracs = [
          for (final o in next.onsets) (o / regionSamples).clamp(0.0, 1.0),
        ];
      });
    });

    void enterSliceMode() {
      setState(() {
        _sliceMode = true;
        // Seed immediately from any onsets already in the controller so the
        // markers show even before the debounced detect() pass returns.
        final existing = ref.read(songwriterSliceControllerProvider).onsets;
        _markerFracs = regionSamples <= 0
            ? const []
            : [for (final o in existing) (o / regionSamples).clamp(0.0, 1.0)];
      });
      ref
          .read(songwriterSliceControllerProvider.notifier)
          .detect(clipId: clipId, sensitivity: _sensitivity);
    }

    void exitSliceMode() {
      ref.read(songwriterSliceControllerProvider.notifier).clear();
      setState(() {
        _sliceMode = false;
        _markerFracs = const [];
      });
    }

    Future<void> scatter() async {
      if (_markerFracs.isEmpty) return;
      final totalSamples = regionSamples;
      final cutSamples = (_markerFracs.toList()..sort())
          .map((f) => (f * totalSamples).round())
          .toList();
      final plan = slicePlacements(
        cutSamples: cutSamples,
        totalSamples: totalSamples,
        sampleRate: asset.sampleRate <= 0 ? 44100 : asset.sampleRate,
        startBar: block.startBar,
        sectionLengthBars: section.lengthBars,
      );
      // CRITICAL: plan.slices trims are region-local (0-based within the
      // trimmed region). `scatterSlices` -> `setClipTrim` stores
      // ASSET-ABSOLUTE ms, so shift every slice by the region origin
      // (clip.trimStartMs) before placing. Without this, slices would play
      // audio from the wrong offset in the asset.
      final absoluteSlices = [
        for (final s in plan.slices)
          PlacedSlice(
            trimStartMs: s.trimStartMs + clip.trimStartMs,
            trimEndMs: s.trimEndMs + clip.trimStartMs,
            bar: s.bar,
          ),
      ];
      final placedIds = ref
          .read(songwriterProvider.notifier)
          .scatterSlices(
            sectionId: sectionId,
            laneId: laneId,
            sourceBlockId: block.id,
            slices: absoluteSlices,
          );
      // Each scattered clip is stretch-fit; kick its grid render so bars lock
      // to tempo immediately. Fire-and-forget — the tiles show a processing
      // badge while each render runs.
      final stretch = ref.read(songwriterStretchControllerProvider);
      for (final id in placedIds) {
        stretch.rerender(id);
      }
      ref.read(songwriterSliceControllerProvider.notifier).clear();
      if (!context.mounted) return;
      if (plan.droppedCount > 0) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Placed ${placedIds.length} slices, ${plan.droppedCount} '
              'dropped — section ran out of bars.',
            ),
          ),
        );
      }
      await Navigator.of(context).maybePop();
    }

    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            height: 80,
            child: Stack(
              children: [
                Positioned.fill(
                  child: _TrimWaveform(
                    asset: asset,
                    clip: clip,
                    spanBars: block.spanBars,
                    onTrim: (startMs, endMs) {
                      store.setClipTrim(
                        clipId: clipId,
                        trimStartMs: startMs,
                        trimEndMs: endMs,
                      );
                      rerenderIfStretch();
                    },
                  ),
                ),
                // Slice cut markers live on top of the waveform in the same
                // box, so a marker fraction maps to the same x as the trim
                // handles. Shown only while slicing.
                if (_sliceMode)
                  Positioned.fill(
                    child: SongwriterSliceMarkers(
                      markers: _markerFracs,
                      onAdd: (f) {
                        // Reject a marker dropped on top of an existing one or
                        // the 0/1 edges — two coincident cuts would carve a
                        // degenerate (zero/too-short) slice. The minimum gap is
                        // ~30 ms expressed as a fraction of the trimmed region.
                        final minFrac = regionSamples > 0
                            ? (asset.sampleRate * 0.03) / regionSamples
                            : 0.02;
                        if (f <= minFrac || f >= 1 - minFrac) return;
                        for (final m in _markerFracs) {
                          if ((m - f).abs() < minFrac) return;
                        }
                        setState(
                          () => _markerFracs = [..._markerFracs, f]..sort(),
                        );
                      },
                      onMove: (i, f) => setState(() {
                        final next = [..._markerFracs];
                        next[i] = f;
                        _markerFracs = next;
                      }),
                      onDelete: (i) => setState(() {
                        final next = [..._markerFracs]..removeAt(i);
                        _markerFracs = next;
                      }),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          _SliceControls(
            sliceMode: _sliceMode,
            canSlice: canSlice,
            sensitivity: _sensitivity,
            cutCount: _markerFracs.length,
            onToggle: () => _sliceMode ? exitSliceMode() : enterSliceMode(),
            onSensitivity: (v) {
              setState(() => _sensitivity = v);
              ref
                  .read(songwriterSliceControllerProvider.notifier)
                  .detect(clipId: clipId, sensitivity: v);
            },
            onScatter: _markerFracs.isEmpty ? null : scatter,
          ),
          const SizedBox(height: 8),
          _SegmentRow(
            clipId: clipId,
            segments: clip.segments,
            spanBars: block.spanBars,
            config: project.config,
          ),
          const SizedBox(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (final mode in AudioFitMode.values)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: ChoiceChip(
                    key: Key('clipFit_${mode.name}'),
                    avatar: Icon(fitGlyph(mode), size: 16),
                    label: Text(mode.name),
                    selected: clip.fitMode == mode,
                    onSelected: (_) {
                      store.setClipFitMode(clipId: clipId, fitMode: mode);
                      if (mode == AudioFitMode.stretch) {
                        ref
                            .read(songwriterStretchControllerProvider)
                            .rerender(clipId);
                      }
                    },
                  ),
                ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              IconButton(
                key: const ValueKey('clipSpanMinus'),
                icon: const Icon(Icons.remove),
                onPressed: () {
                  final newSpan = (block.spanBars - 1).clamp(1, maxSpan);
                  store.runHistoryGroup(() {
                    store.setBlockPlacement(
                      sectionId: sectionId,
                      laneId: laneId,
                      blockId: block.id,
                      startBar: block.startBar,
                      spanBars: newSpan,
                    );
                    store.clampClipSegments(
                      clipId: clipId,
                      spanTotalTicks: clipSpanTicks(newSpan, project.config),
                    );
                  });
                  rerenderIfStretch();
                },
              ),
              Text(
                '${block.spanBars} bar(s)',
                style: TextStyle(color: StudioPalette.of(context).textPrimary),
              ),
              IconButton(
                key: const ValueKey('clipSpanPlus'),
                icon: const Icon(Icons.add),
                onPressed: () {
                  final newSpan = (block.spanBars + 1).clamp(1, maxSpan);
                  store.runHistoryGroup(() {
                    store.setBlockPlacement(
                      sectionId: sectionId,
                      laneId: laneId,
                      blockId: block.id,
                      startBar: block.startBar,
                      spanBars: newSpan,
                    );
                    store.clampClipSegments(
                      clipId: clipId,
                      spanTotalTicks: clipSpanTicks(newSpan, project.config),
                    );
                  });
                  rerenderIfStretch();
                },
              ),
            ],
          ),
          const SizedBox(height: 16),
          _AuditionRow(
            asset: asset,
            trimStartMs: clip.trimStartMs,
            trimEndMs: clip.trimEndMs,
            tempo: project.config.tempo,
            loop: clip.fitMode == AudioFitMode.loop,
            bed: () => sectionAuditionBed(
              section,
              project.config,
              ref.read(saveSystemProvider).saves,
              projectId: ref.read(saveSystemProvider).selectedProjectId,
              folders: ref.read(saveSystemProvider).folders,
              drumPatterns: project.drumPatterns,
            ),
          ),
          if (ref.watch(songwriterStretchProcessingProvider).contains(clipId))
            Padding(
              padding: EdgeInsets.only(top: 12),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  SizedBox(width: 8),
                  Text(
                    'Stretching…',
                    style: TextStyle(
                      color: StudioPalette.of(context).textSecondary,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// Slice-mode controls: a toggle to enter/leave slice mode, and (while in
/// slice mode) a sensitivity slider, a cut-count label, and a "Scatter to
/// bars" action. The toggle is disabled for non-WAV clips (no decoded PCM to
/// detect onsets from).
class _SliceControls extends StatelessWidget {
  const _SliceControls({
    required this.sliceMode,
    required this.canSlice,
    required this.sensitivity,
    required this.cutCount,
    required this.onToggle,
    required this.onSensitivity,
    required this.onScatter,
  });
  final bool sliceMode;
  final bool canSlice;
  final double sensitivity;
  final int cutCount;
  final VoidCallback onToggle;
  final ValueChanged<double> onSensitivity;
  final VoidCallback? onScatter;

  @override
  Widget build(BuildContext context) {
    // cutCount markers => cutCount + 1 regions (when there is at least 1 cut).
    final regions = cutCount == 0 ? 0 : cutCount + 1;
    final toggle = OutlinedButton.icon(
      key: const ValueKey('clipSliceToggle'),
      onPressed: canSlice ? onToggle : null,
      icon: const Icon(Icons.content_cut, size: 16),
      label: Text(sliceMode ? 'Slicing' : 'Slice'),
      style: OutlinedButton.styleFrom(
        foregroundColor: sliceMode
            ? StudioPalette.of(context).sky
            : StudioPalette.of(context).textPrimary,
      ),
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (canSlice)
              toggle
            else
              Tooltip(
                message: 'Slicing needs a recorded (WAV) clip.',
                child: toggle,
              ),
          ],
        ),
        if (sliceMode) ...[
          const SizedBox(height: 8),
          Row(
            children: [
              Icon(
                Icons.graphic_eq,
                size: 16,
                color: StudioPalette.of(context).textSecondary,
              ),
              Expanded(
                child: Slider(
                  key: const ValueKey('clipSensitivity'),
                  value: sensitivity,
                  onChanged: onSensitivity,
                ),
              ),
              Text(
                '$cutCount cut(s)',
                style: TextStyle(
                  color: StudioPalette.of(context).textSecondary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          FilledButton.icon(
            key: const ValueKey('clipScatter'),
            onPressed: onScatter,
            icon: const Icon(Icons.grid_view, size: 16),
            label: Text(
              regions <= 1
                  ? 'Scatter to bars'
                  : 'Scatter $regions slices to bars',
            ),
          ),
        ],
      ],
    );
  }
}

class _TrimWaveform extends StatefulWidget {
  const _TrimWaveform({
    required this.asset,
    required this.clip,
    required this.spanBars,
    required this.onTrim,
  });
  final AudioAsset asset;
  final AudioClip clip;
  final int spanBars;
  final void Function(int startMs, int endMs) onTrim;
  @override
  State<_TrimWaveform> createState() => _TrimWaveformState();
}

class _TrimWaveformState extends State<_TrimWaveform> {
  late double _start = widget.asset.durationMs == 0
      ? 0.0
      : widget.clip.trimStartMs / widget.asset.durationMs;
  late double _end = widget.asset.durationMs == 0
      ? 1.0
      : (widget.clip.trimEndMs == 0
                ? widget.asset.durationMs
                : widget.clip.trimEndMs) /
            widget.asset.durationMs;

  void _commit() => widget.onTrim(
    (_start * widget.asset.durationMs).round(),
    (_end * widget.asset.durationMs).round(),
  );

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, cons) {
        final w = cons.maxWidth;
        return Stack(
          children: [
            Positioned.fill(
              child: AudioClipBody(
                name: widget.asset.sourceLabel,
                durationMs: widget.asset.durationMs,
                format: widget.asset.format,
                peaks: widget.asset.peaks,
                isBroken: false,
              ),
            ),
            // Bar boundaries across the clip span, so the user can see how the
            // audio divides into bars (equal split, matching the beat grid
            // below and the linear bar layout used everywhere else).
            Positioned.fill(
              child: IgnorePointer(
                child: CustomPaint(
                  painter: _BarDividerPainter(
                    bars: widget.spanBars,
                    color: StudioPalette.of(
                      context,
                    ).textPrimary.withValues(alpha: 0.22),
                  ),
                ),
              ),
            ),
            _handle(w, _start, const Key('clipTrimStart'), (nx) {
              setState(() => _start = nx.clamp(0.0, _end - 0.02));
            }),
            _handle(w, _end, const Key('clipTrimEnd'), (nx) {
              setState(() => _end = nx.clamp(_start + 0.02, 1.0));
            }),
          ],
        );
      },
    );
  }

  Widget _handle(
    double w,
    double frac,
    Key key,
    void Function(double nx) onMove,
  ) {
    return Positioned(
      left: (frac * w - 8).clamp(0.0, w - 16),
      top: 0,
      bottom: 0,
      child: GestureDetector(
        key: key,
        onHorizontalDragUpdate: (d) => onMove(((frac * w) + d.delta.dx) / w),
        onHorizontalDragEnd: (_) => _commit(),
        child: Container(
          width: 16,
          alignment: Alignment.center,
          child: Container(width: 3, color: StudioPalette.of(context).sky),
        ),
      ),
    );
  }
}

/// Vertical bar-boundary lines over the clip waveform, dividing it into
/// [bars] equal segments with a small 1-based bar number per segment.
class _BarDividerPainter extends CustomPainter {
  _BarDividerPainter({required this.bars, required this.color});
  final int bars;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final n = bars < 1 ? 1 : bars;
    final barWidth = size.width / n;
    final line = Paint()
      ..color = color
      ..strokeWidth = 1;
    for (var i = 1; i < n; i++) {
      final x = i * barWidth;
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), line);
    }
    for (var i = 0; i < n; i++) {
      final tp = TextPainter(
        text: TextSpan(
          text: '${i + 1}',
          style: TextStyle(color: color, fontSize: 9),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(i * barWidth + 2, 1));
    }
  }

  @override
  bool shouldRepaint(_BarDividerPainter old) =>
      old.bars != bars || old.color != color;
}

/// A beat grid laid over the clip. Each beat cell shows the covering chord
/// segment (symbol + Roman numeral) or is empty-and-tappable. Tapping an empty
/// cell opens the harmony picker and adds a segment; tapping a filled cell
/// removes it. Silent annotations only — no synth.
class _SegmentRow extends ConsumerWidget {
  const _SegmentRow({
    required this.clipId,
    required this.segments,
    required this.spanBars,
    required this.config,
  });
  final String clipId;
  final List<ChordSegment> segments;
  final int spanBars;
  final SongwriterConfig config;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final spelling = ref.watch(
      settingsProvider.select((settings) => settings.noteSpelling),
    );
    final beats = spanBars * config.beatsPerBar;
    final tpb = config.ticksPerBeat;
    final store = ref.read(songwriterProvider.notifier);
    return Row(
      children: [
        for (var beat = 0; beat < beats; beat++)
          Expanded(
            child: GestureDetector(
              key: Key('segBeat_$beat'),
              behavior: HitTestBehavior.opaque,
              onTap: () async {
                final tick = beat * tpb;
                final existing = segmentAtTick(segments, tick);
                if (existing != null) {
                  store.removeChordSegment(
                    clipId: clipId,
                    segmentId: existing.id,
                  );
                  return;
                }
                await _addAt(context, store, tick);
              },
              child: Container(
                margin: const EdgeInsets.symmetric(horizontal: 1),
                height: 34,
                decoration: BoxDecoration(
                  color: segmentAtTick(segments, beat * tpb) != null
                      ? StudioPalette.of(context).sky.withValues(alpha: 0.18)
                      : StudioPalette.of(
                          context,
                        ).textPrimary.withValues(alpha: 0.03),
                  border: Border.all(
                    color: StudioPalette.of(context).glassBorder,
                  ),
                  borderRadius: BorderRadius.circular(4),
                ),
                alignment: Alignment.center,
                child: _label(
                  context,
                  segmentAtTick(segments, beat * tpb),
                  spelling,
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _label(
    BuildContext context,
    ChordSegment? seg,
    NoteSpelling spelling,
  ) {
    if (seg == null) return const SizedBox.shrink();
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Text(
          seg.chordSymbol == null
              ? '◆'
              : seg.chordRootPc == null || seg.chordQuality == null
              ? seg.chordSymbol!
              : formatRecognizedChordLabel(
                  symbol: seg.chordSymbol!,
                  rootPc: seg.chordRootPc!,
                  quality: seg.chordQuality!,
                  spelling: spelling,
                ),
          style: TextStyle(
            color: StudioPalette.of(context).textPrimary,
            fontSize: 12,
            fontWeight: FontWeight.w700,
          ),
        ),
        if (seg.romanNumeral != null)
          Text(
            seg.romanNumeral!,
            style: TextStyle(
              color: StudioPalette.of(context).textMuted,
              fontSize: 9,
            ),
          ),
      ],
    );
  }

  /// Lets the user mark a beat with a harmony chord OR a save reference.
  Future<void> _addAt(
    BuildContext context,
    SongwriterNotifier store,
    int tick,
  ) async {
    final tpb = config.ticksPerBeat;
    final choice = await showStudioModalBottomSheet<String>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              key: const ValueKey('segAddChord'),
              leading: Icon(
                Icons.piano_outlined,
                color: StudioPalette.of(context).textPrimary,
              ),
              title: Text(
                'Chord',
                style: TextStyle(color: StudioPalette.of(context).textPrimary),
              ),
              onTap: () => Navigator.pop(context, 'chord'),
            ),
            ListTile(
              key: const ValueKey('segAddSave'),
              leading: Icon(
                Icons.library_music_outlined,
                color: StudioPalette.of(context).textPrimary,
              ),
              title: Text(
                'From a save',
                style: TextStyle(color: StudioPalette.of(context).textPrimary),
              ),
              onTap: () => Navigator.pop(context, 'save'),
            ),
          ],
        ),
      ),
    );
    if (choice == 'chord') {
      if (!context.mounted) return;
      final picked = await showHarmonyChordSheet(
        context,
        startBar: 0,
        spanBars: 1,
        keyRoot: config.keyRoot,
        keyScaleName: config.keyScaleName,
      );
      if (picked == null || picked.isSilent) return;
      store.addChordSegment(
        clipId: clipId,
        startTick: tick,
        spanTicks: tpb,
        chordSymbol: picked.chordSymbol,
        chordQuality: picked.chordQuality,
        chordRootPc: picked.chordRootPc,
        chordNotes: picked.chordNotes,
        romanNumeral: picked.romanNumeral,
      );
    } else if (choice == 'save') {
      if (!context.mounted) return;
      final saveId = await _pickSave(context, store);
      if (saveId == null) return;
      store.addChordSegment(
        clipId: clipId,
        startTick: tick,
        spanTicks: tpb,
        saveId: saveId,
      );
    }
  }

  Future<String?> _pickSave(BuildContext context, SongwriterNotifier store) {
    final saves = store.searchableSavesForLibraryMatch();
    return showStudioModalBottomSheet<String>(
      context: context,
      builder: (context) => SafeArea(
        child: saves.isEmpty
            ? Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'No saves in this project',
                  style: TextStyle(
                    color: StudioPalette.of(context).textSecondary,
                  ),
                ),
              )
            : ListView(
                shrinkWrap: true,
                children: [
                  for (final s in saves)
                    ListTile(
                      key: Key('segSavePick_${s.id}'),
                      title: Text(
                        s.name,
                        style: TextStyle(
                          color: StudioPalette.of(context).textPrimary,
                        ),
                      ),
                      onTap: () => Navigator.pop(context, s.id),
                    ),
                ],
              ),
      ),
    );
  }
}

class _AuditionRow extends ConsumerWidget {
  const _AuditionRow({
    required this.asset,
    required this.trimStartMs,
    required this.trimEndMs,
    required this.tempo,
    required this.loop,
    required this.bed,
  });
  final AudioAsset asset;
  final int trimStartMs;
  final int trimEndMs;
  final int tempo;
  final bool loop;
  final SongwriterAuditionBed Function() bed;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Watch only (status, mode): currentTick changes every tick during
    // with-section playback, and rebuilding the row per tick would re-run the
    // bed() flatten needlessly.
    final (status, mode) = ref.watch(
      songwriterAudioAuditionProvider.select((s) => (s.status, s.mode)),
    );
    final n = ref.read(songwriterAudioAuditionProvider.notifier);
    final playing = status == SongwriterAudioAuditionStatus.playing;
    final computed = bed();
    final hasBed =
        computed.notesByTick.isNotEmpty || computed.drumByTick.isNotEmpty;

    Future<void> startWith(SongwriterAudioAuditionMode auditionMode) async {
      // One owner of the audio sink: stop the project transport first.
      ref.read(songwriterPlaybackProvider.notifier).stopPlayback();
      n.stop();
      await n.start(
        asset: asset,
        trimStartMs: trimStartMs,
        trimEndMs: trimEndMs,
        tempo: tempo,
        mode: auditionMode,
        loop: loop,
        bed: auditionMode == SongwriterAudioAuditionMode.withSection
            ? computed
            : null,
      );
    }

    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        IconButton(
          key: const ValueKey('clipAuditionPlay'),
          icon: Icon(playing ? Icons.stop : Icons.play_arrow),
          onPressed: () => playing ? n.stop() : startWith(mode),
        ),
        const SizedBox(width: 8),
        ChoiceChip(
          key: const ValueKey('clipAuditionAlone'),
          label: const Text('Alone'),
          selected: mode == SongwriterAudioAuditionMode.alone,
          onSelected: (_) => playing
              ? startWith(SongwriterAudioAuditionMode.alone)
              : n.setMode(SongwriterAudioAuditionMode.alone),
        ),
        const SizedBox(width: 6),
        ChoiceChip(
          key: const ValueKey('clipAuditionWithSection'),
          label: const Text('With section'),
          selected: mode == SongwriterAudioAuditionMode.withSection,
          onSelected: hasBed
              ? (_) => playing
                    ? startWith(SongwriterAudioAuditionMode.withSection)
                    : n.setMode(SongwriterAudioAuditionMode.withSection)
              : null,
        ),
      ],
    );
  }
}
