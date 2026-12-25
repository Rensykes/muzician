/// The free-text lyrics of a section and the per-verse lyric dialog of a bar.
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/songwriter.dart';
import '../../store/songwriter_store.dart';
import '../../theme/studio_theme.dart';
import '../../ui/core/muzician_dialog.dart';

/// Free-text lyrics block for one verse (repeat instance) of a section.
/// Tapping opens a multi-line editor; the text is stored on the section, not
/// on any bar.
class SectionLyrics extends ConsumerWidget {
  const SectionLyrics({
    super.key,
    required this.section,
    required this.instanceIndex,
  });

  final SongSection section;
  final int instanceIndex;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = instanceIndex < section.lyrics.length
        ? section.lyrics[instanceIndex]
        : '';
    final palette = StudioPalette.of(context);
    if (palette.isStudio && text.isEmpty) {
      return Align(
        alignment: Alignment.centerRight,
        child: TextButton.icon(
          key: Key('sectionLyrics_${section.id}_$instanceIndex'),
          style: TextButton.styleFrom(foregroundColor: palette.textSecondary),
          onPressed: () => edit(context, ref, text),
          icon: const Icon(Icons.add, size: 18),
          label: const Text('Add lyrics'),
        ),
      );
    }
    return GestureDetector(
      key: Key('sectionLyrics_${section.id}_$instanceIndex'),
      behavior: HitTestBehavior.opaque,
      onTap: () => edit(context, ref, text),
      child: Container(
        width: double.infinity,
        constraints: const BoxConstraints(minHeight: 44),
        margin: const EdgeInsets.only(left: 4, right: 4),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: StudioPalette.of(context).sky.withValues(alpha: 0.10),
          border: Border.all(
            color: StudioPalette.of(context).sky.withValues(alpha: 0.35),
          ),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: EdgeInsets.only(top: 1, right: 8),
              child: Icon(
                Icons.lyrics_outlined,
                size: 14,
                color: StudioPalette.of(context).textMuted,
              ),
            ),
            Expanded(
              child: Text(
                text.isEmpty ? 'Add lyrics…' : text,
                style: TextStyle(
                  fontSize: 13,
                  height: 1.35,
                  color: text.isEmpty
                      ? StudioPalette.of(context).textMuted
                      : StudioPalette.of(context).textPrimary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void edit(BuildContext context, WidgetRef ref, String current) {
    showStudioDialog<void>(
      context: context,
      builder: (context) => _SectionLyricsDialog(
        initialText: current,
        onSave: (text) => ref
            .read(songwriterProvider.notifier)
            .setSectionLyric(
              sectionId: section.id,
              verseIndex: instanceIndex,
              text: text,
            ),
      ),
    );
  }
}

class _SectionLyricsDialog extends StatefulWidget {
  const _SectionLyricsDialog({required this.initialText, required this.onSave});
  final String initialText;
  final ValueChanged<String> onSave;

  @override
  State<_SectionLyricsDialog> createState() => _SectionLyricsDialogState();
}

class _SectionLyricsDialogState extends State<_SectionLyricsDialog> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initialText,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MuzicianDialog(
      title: 'Lyrics',
      content: TextField(
        key: const Key('sectionLyricsField'),
        controller: _controller,
        autofocus: true,
        maxLines: null,
        minLines: 3,
        style: TextStyle(color: StudioPalette.of(context).textPrimary),
        decoration: const InputDecoration(hintText: 'Type the lyrics…'),
      ),
      actions: [
        MuzicianDialogButton('Cancel', onPressed: () => Navigator.pop(context)),
        MuzicianDialogButton(
          'Save',
          buttonKey: const Key('sectionLyricsSave'),
          emphasis: MuzicianDialogEmphasis.primary,
          onPressed: () {
            widget.onSave(_controller.text);
            Navigator.pop(context);
          },
        ),
      ],
    );
  }
}

class VerseLyricDialog extends StatefulWidget {
  const VerseLyricDialog({
    super.key,
    required this.verseNumber,
    required this.initialText,
    required this.onSave,
  });
  final int verseNumber;
  final String initialText;
  final ValueChanged<String> onSave;

  @override
  State<VerseLyricDialog> createState() => _VerseLyricDialogState();
}

class _VerseLyricDialogState extends State<VerseLyricDialog> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initialText,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MuzicianDialog(
      title: 'Lyrics — Verse ${widget.verseNumber}',
      content: TextField(
        key: const Key('verseLyricField'),
        controller: _controller,
        autofocus: true,
        maxLines: null,
        minLines: 2,
        style: TextStyle(color: StudioPalette.of(context).textPrimary),
        decoration: const InputDecoration(hintText: 'Words for this verse…'),
      ),
      actions: [
        MuzicianDialogButton('Cancel', onPressed: () => Navigator.pop(context)),
        MuzicianDialogButton(
          'Save',
          buttonKey: const Key('verseLyricSave'),
          emphasis: MuzicianDialogEmphasis.primary,
          onPressed: () {
            widget.onSave(_controller.text);
            Navigator.pop(context);
          },
        ),
      ],
    );
  }
}
