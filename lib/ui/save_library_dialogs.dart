/// Dialogs of the Library: naming, choosing a folder, confirming a deletion.
library;

import 'package:material_ui/material_ui.dart';

import '../theme/studio_theme.dart';
import 'core/muzician_dialog.dart';

/// A folder a save can be filed in.
typedef LibraryFolderChoice = ({String id, String title});

/// Asks for a name. With [folders], also where to file it. Null on cancel or
/// when the name is empty.
Future<({String name, String? folderId})?> showLibraryNameDialog(
  BuildContext context, {
  required String title,
  required String confirm,
  String initial = '',
  String hint = 'Name',
  List<String> suggestions = const [],
  List<LibraryFolderChoice> folders = const [],
  String? folderId,
}) async {
  final result = await showStudioDialog<({String name, String? folderId})>(
    context: context,
    builder: (_) => _NameDialog(
      title: title,
      confirm: confirm,
      initial: initial,
      hint: hint,
      suggestions: suggestions,
      folders: folders,
      folderId: folderId,
    ),
  );
  return result == null || result.name.isEmpty ? null : result;
}

class _NameDialog extends StatefulWidget {
  const _NameDialog({
    required this.title,
    required this.confirm,
    required this.initial,
    required this.hint,
    required this.suggestions,
    required this.folders,
    required this.folderId,
  });

  final String title;
  final String confirm;
  final String initial;
  final String hint;
  final List<String> suggestions;
  final List<LibraryFolderChoice> folders;
  final String? folderId;

  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  late final _name = TextEditingController(text: widget.initial);
  late String? _folderId = widget.folderId;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _submit() =>
      Navigator.pop(context, (name: _name.text.trim(), folderId: _folderId));

  @override
  Widget build(BuildContext context) {
    final palette = StudioPalette.of(context);
    return MuzicianDialog(
      title: widget.title,
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              key: const Key('libraryNameField'),
              controller: _name,
              // Suggestions stay readable: the keyboard opens on tap.
              autofocus: widget.suggestions.isEmpty,
              style: TextStyle(color: palette.textPrimary),
              decoration: InputDecoration(hintText: widget.hint),
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) => _submit(),
            ),
            if (widget.suggestions.length > 1) ...[
              const SizedBox(height: 4),
              Wrap(
                spacing: 8,
                children: [
                  for (final suggestion in widget.suggestions)
                    LibraryChip(
                      label: suggestion,
                      selected: _name.text.trim() == suggestion,
                      onTap: () => setState(() => _name.text = suggestion),
                    ),
                ],
              ),
            ],
            if (widget.folders.length > 1) ...[
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                key: const Key('librarySaveFolder'),
                initialValue: _folderId,
                isExpanded: true,
                dropdownColor: palette.surface,
                decoration: const InputDecoration(labelText: 'Folder'),
                items: [
                  for (final folder in widget.folders)
                    DropdownMenuItem(
                      value: folder.id,
                      child: Text(
                        folder.title,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: (value) => setState(() => _folderId = value),
              ),
            ],
          ],
        ),
      ),
      actions: [
        MuzicianDialogButton('Cancel', onPressed: () => Navigator.pop(context)),
        MuzicianDialogButton(
          widget.confirm,
          buttonKey: const Key('libraryNameConfirm'),
          emphasis: MuzicianDialogEmphasis.primary,
          onPressed: _name.text.trim().isEmpty ? null : _submit,
        ),
      ],
    );
  }
}

/// Where to move saves: an existing folder or a new one ([createNew]).
Future<({String? folderId, bool createNew})?> showLibraryMoveDialog(
  BuildContext context, {
  required String title,
  required List<LibraryFolderChoice> folders,
  String? currentFolderId,
}) => showStudioDialog<({String? folderId, bool createNew})>(
  context: context,
  builder: (context) {
    final palette = StudioPalette.of(context);
    Widget row({
      required Key key,
      required IconData icon,
      required String label,
      required bool current,
      required ({String? folderId, bool createNew}) result,
    }) => ListTile(
      key: key,
      contentPadding: const EdgeInsets.symmetric(horizontal: 8),
      minTileHeight: 48,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      enabled: !current,
      leading: Icon(icon, size: 20),
      iconColor: palette.textSecondary,
      textColor: palette.textPrimary,
      title: Text(label, style: const TextStyle(fontSize: 14)),
      trailing: current
          ? Text(
              'Here now',
              style: TextStyle(color: palette.textMuted, fontSize: 12),
            )
          : null,
      onTap: () => Navigator.pop(context, result),
    );
    return MuzicianDialog(
      title: title,
      content: SizedBox(
        width: 360,
        child: SingleChildScrollView(
          child: Material(
            type: MaterialType.transparency,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final folder in folders)
                  row(
                    key: Key('libraryMoveTo-${folder.id}'),
                    icon: Icons.folder_outlined,
                    label: folder.title,
                    current: folder.id == currentFolderId,
                    result: (folderId: folder.id, createNew: false),
                  ),
                row(
                  key: const Key('libraryMoveToNew'),
                  icon: Icons.create_new_folder_outlined,
                  label: 'New folder…',
                  current: false,
                  result: (folderId: null, createNew: true),
                ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        MuzicianDialogButton('Cancel', onPressed: () => Navigator.pop(context)),
      ],
    );
  },
);

Future<bool> confirmLibraryDelete(
  BuildContext context, {
  required String message,
}) async =>
    await showStudioDialog<bool>(
      context: context,
      builder: (context) => MuzicianDialog(
        content: Text(message),
        actions: [
          MuzicianDialogButton(
            'Cancel',
            onPressed: () => Navigator.pop(context, false),
          ),
          MuzicianDialogButton(
            'Delete',
            buttonKey: const Key('libraryConfirmDelete'),
            emphasis: MuzicianDialogEmphasis.destructive,
            onPressed: () => Navigator.pop(context, true),
          ),
        ],
      ),
    ) ??
    false;

/// Pill with a 44px target, used for filters and name suggestions.
class LibraryChip extends StatelessWidget {
  const LibraryChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.color,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  /// Marks the selected chip. The Library's own colour when null.
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final palette = StudioPalette.of(context);
    final color = this.color ?? palette.emerald;
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      excludeSemantics: true,
      onTap: onTap,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44, minWidth: 44),
          child: Center(
            widthFactor: 1,
            heightFactor: 1,
            child: Container(
              constraints: const BoxConstraints(minHeight: 34),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              decoration: BoxDecoration(
                color: selected
                    ? color.withValues(alpha: .16)
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(22),
                border: Border.all(
                  color: selected ? color : palette.glassBorder,
                ),
              ),
              child: Center(
                widthFactor: 1,
                heightFactor: 1,
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: selected ? color : palette.textSecondary,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
