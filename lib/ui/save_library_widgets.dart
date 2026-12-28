/// The pieces the Library is drawn with. They hold no state: SaveBrowserPanel
/// resolves every label and decides what each tap does.
library;

import 'package:flutter/semantics.dart';
import 'package:material_ui/material_ui.dart';

import '../models/save_system.dart';
import '../theme/studio_theme.dart';
import 'save_previews/save_preview_thumbnail.dart';

/// Icon of Writer in the app navigation, reused to mark linked saves.
const IconData libraryWriterIcon = Icons.article_outlined;

/// Everything a card, a row or the detail shows about a save.
class SaveDescription {
  const SaveDescription({
    required this.save,
    required this.subtitle,
    this.status,
    this.inWriter = false,
    this.offKey = false,
  });

  final SaveEntry save;

  /// Chord and notes, or size and content.
  final String subtitle;

  /// Recovery or session state, shown before [subtitle].
  final String? status;
  final bool inWriter;
  final bool offKey;

  /// Lines a card keeps for [status]: a recovery label names another save.
  int get statusLines => switch (status?.length) {
    null => 0,
    <= 12 => 1,
    _ => 3,
  };

  String get semanticLabel => [
    save.name,
    ?status,
    subtitle.replaceAll('·', ' '),
    if (inWriter) 'used in Writer',
    if (offKey) 'has notes outside the project key',
  ].join(', ');
}

/// Height of a card, so that a lazy grid can lay it out before building it.
double saveCardExtent(BuildContext context, {required int statusLines}) {
  final text = MediaQuery.textScalerOf(context);
  return 86 + text.scale(14) * 1.3 + text.scale(12) * 1.35 * (1 + statusLines);
}

class SaveCard extends StatelessWidget {
  const SaveCard({
    super.key,
    required this.description,
    required this.selected,
    required this.onTap,
  });

  final SaveDescription description;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = StudioPalette.of(context);
    final status = description.status;
    return Semantics(
      button: true,
      selected: selected,
      label: description.semanticLabel,
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        color: palette.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(
            color: selected ? palette.sky : Colors.transparent,
            width: 2,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Stack(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 10, 10, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SavePreviewThumbnail(
                      snapshot: description.save.snapshot,
                      width: double.infinity,
                      height: 60,
                      framed: false,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      description.save.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: palette.textPrimary,
                        fontSize: 14,
                        height: 1.3,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (status != null)
                      Text(
                        status,
                        maxLines: description.statusLines,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: palette.emerald,
                          fontSize: 12,
                          height: 1.35,
                        ),
                      ),
                    Text(
                      description.subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: palette.textMuted,
                        fontSize: 12,
                        height: 1.35,
                      ),
                    ),
                  ],
                ),
              ),
              Positioned(
                top: 6,
                right: 6,
                child: SaveMarks(description: description, selected: selected),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Corner marks: chosen, used in Writer, outside the project key.
class SaveMarks extends StatelessWidget {
  const SaveMarks({
    super.key,
    required this.description,
    this.selected = false,
    this.axis = Axis.vertical,
  });

  final SaveDescription description;
  final bool selected;
  final Axis axis;

  @override
  Widget build(BuildContext context) {
    final palette = StudioPalette.of(context);
    final marks = [
      if (selected)
        Icon(Icons.check_circle, size: 18, color: palette.sky)
      else if (description.inWriter)
        Icon(libraryWriterIcon, size: 14, color: palette.emerald),
      if (description.offKey)
        Icon(Icons.warning_amber_rounded, size: 14, color: palette.orange),
    ];
    return Flex(
      direction: axis,
      mainAxisSize: MainAxisSize.min,
      spacing: 4,
      children: marks,
    );
  }
}

/// A save on one line: search results and Organise.
class SaveRow extends StatelessWidget {
  const SaveRow({
    super.key,
    required this.description,
    required this.onTap,
    this.subtitle,
    this.selected = false,
    this.checked,
    this.trailing,
    this.semanticActions,
  });

  final SaveDescription description;
  final VoidCallback onTap;

  /// Replaces the description's own subtitle.
  final String? subtitle;
  final bool selected;

  /// Shows a checkbox when set.
  final bool? checked;
  final Widget? trailing;
  final Map<CustomSemanticsAction, VoidCallback>? semanticActions;

  @override
  Widget build(BuildContext context) {
    final palette = StudioPalette.of(context);
    final checked = this.checked;
    final line = [
      ?description.status,
      subtitle ?? description.subtitle,
    ].join(' · ');
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(color: palette.glassBorder.withValues(alpha: .6)),
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              button: checked == null,
              checked: checked,
              selected: checked == null && selected,
              label: '${description.semanticLabel}, ${subtitle ?? ''}',
              excludeSemantics: true,
              onTap: onTap,
              customSemanticsActions: semanticActions,
              child: InkWell(
                onTap: onTap,
                borderRadius: BorderRadius.circular(10),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 7),
                  child: Row(
                    children: [
                      if (checked != null) ...[
                        Icon(
                          checked
                              ? Icons.check_box_rounded
                              : Icons.check_box_outline_blank_rounded,
                          size: 24,
                          color: checked ? palette.sky : palette.textMuted,
                        ),
                        const SizedBox(width: 12),
                      ],
                      Container(
                        foregroundDecoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: selected ? palette.sky : Colors.transparent,
                            width: 2,
                          ),
                        ),
                        child: SavePreviewThumbnail(
                          snapshot: description.save.snapshot,
                          width: 56,
                          height: 44,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              description.save.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: selected
                                    ? palette.sky
                                    : palette.textPrimary,
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Text(
                              line,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: palette.textMuted,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      SaveMarks(
                        description: description,
                        axis: Axis.horizontal,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

/// Folder name with its count, or with [trailing] in Organise.
class LibraryGroupHeading extends StatelessWidget {
  const LibraryGroupHeading({
    super.key,
    required this.title,
    this.count,
    this.trailing,
  });

  final String title;
  final int? count;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final palette = StudioPalette.of(context);
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 44),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              header: true,
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: palette.textPrimary,
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
          if (count != null)
            Text(
              '$count',
              style: TextStyle(color: palette.textMuted, fontSize: 13),
            ),
          ?trailing,
        ],
      ),
    );
  }
}

/// A folder in the left column of the wide layout.
class LibraryFolderTile extends StatelessWidget {
  const LibraryFolderTile({
    super.key,
    required this.title,
    required this.count,
    required this.selected,
    required this.onTap,
  });

  final String title;
  final int count;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = StudioPalette.of(context);
    final color = selected ? palette.emerald : palette.textSecondary;
    return Semantics(
      button: true,
      selected: selected,
      label: '$title, $count',
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        color: selected
            ? palette.emerald.withValues(alpha: .14)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Row(
                spacing: 8,
                children: [
                  Expanded(
                    child: Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: color,
                        fontSize: 14,
                        fontWeight: selected
                            ? FontWeight.w600
                            : FontWeight.w400,
                      ),
                    ),
                  ),
                  Text('$count', style: TextStyle(color: color, fontSize: 13)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Explains why something did not happen, right above the actions.
class LibraryNotice extends StatelessWidget {
  const LibraryNotice({
    super.key,
    required this.message,
    required this.onClose,
  });

  final String message;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final palette = StudioPalette.of(context);
    return Semantics(
      liveRegion: true,
      container: true,
      child: Container(
        margin: const EdgeInsets.fromLTRB(16, 4, 16, 8),
        padding: const EdgeInsets.only(left: 12),
        decoration: BoxDecoration(
          color: palette.orange.withValues(alpha: .12),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          children: [
            Icon(Icons.info_outline, size: 18, color: palette.orange),
            const SizedBox(width: 10),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  message,
                  style: TextStyle(color: palette.textPrimary, fontSize: 13),
                ),
              ),
            ),
            IconButton(
              tooltip: 'Dismiss',
              onPressed: onClose,
              icon: Icon(
                Icons.close_rounded,
                size: 18,
                color: palette.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
