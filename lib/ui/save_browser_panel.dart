/// SaveBrowserPanel – the Library: every save of a project, on any screen.
///
/// Used by the Fretboard, Piano, Piano Roll, drum loop and Writer save panels,
/// each with its own filter and its own capture and load callbacks.
library;

import 'dart:math' as math;

import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../models/save_system.dart';
import '../schema/rules/save_library_rules.dart';
import '../schema/rules/save_system_rules.dart';
import '../store/fretboard_store.dart';
import '../store/piano_roll_store.dart';
import '../store/piano_store.dart';
import '../store/project_config_sync.dart';
import '../store/save_system_store.dart';
import '../store/settings_store.dart';
import '../theme/studio_theme.dart';
import '../utils/note_utils.dart';
import '../utils/save_audition_player.dart';
import 'action_sheet.dart';
import 'library_sheet.dart';
import 'save_card_label.dart' show snapshotOffKey;
import 'save_library_dialogs.dart';
import 'save_library_widgets.dart';
import 'save_previews/save_preview_thumbnail.dart';

// ─── Public Widget ────────────────────────────────────────────────────────────

class SaveBrowserPanel extends ConsumerStatefulWidget {
  /// When set, only saves with a matching [InstrumentSnapshot.instrument] are
  /// shown.
  final String? instrumentFilter;

  /// When set, only saves whose [InstrumentSnapshot.instrument] is in this
  /// allowlist are shown.
  ///
  /// Use this when a caller needs to permit *multiple* instrument types
  /// while still excluding others (for example, Writer's Section blocks accept
  /// `fretboard` / `piano` / `piano_roll` saves but must NOT surface
  /// `songwriter` arrangement-level saves).
  ///
  /// Independent from [instrumentFilter]; both can be set, in which case
  /// a save must satisfy both. Set to `null` to disable.
  final Set<String>? allowedInstruments;

  /// Leaves out the saves it refuses, for what the instrument alone cannot
  /// tell, e.g. whether a Writer block has notes.
  final bool Function(SaveEntry save)? accepts;

  /// Returns a snapshot of the current instrument state.
  ///
  /// When provided the Library offers to save it.
  final InstrumentSnapshot Function()? captureSnapshot;

  /// Called when the user loads a save.
  final void Function(InstrumentSnapshot snap)? onLoad;

  /// Async load path with the selected entry available. Return false to cancel
  /// before Save System session state is changed.
  final Future<bool> Function(SaveEntry entry)? onLoadEntry;

  /// Called with the new save id after the current state has been saved.
  final Future<void> Function(String saveId)? onSaved;

  /// Called with the loaded save's id when a save is loaded (alongside onLoad).
  final void Function(String saveId)? onLoadSaveId;

  /// Palette mode: when set, tapping a save returns it to the caller instead
  /// of selecting it, and there is nothing to organise.
  final void Function(SaveEntry entry)? onPick;

  /// Title of the sheet this Library fills.
  final String title;

  /// Shown when there is no save to list.
  final String? emptyMessage;

  /// The project (or Dump) whose saves are listed. null = every folder, the
  /// open project first.
  final String? rootFolderId;

  /// Renames the canonical entry for a save that is linked into Writer.
  /// Ordinary instrument browsers leave this null and show Writer ownership
  /// feedback instead of attempting a direct Save System rename.
  final bool Function(String saveId, String name)? onRenameLinkedSave;

  /// Shows Add to Writer for a save. The host owns destination selection and
  /// decides how to place the source block.
  final ValueChanged<SaveEntry>? onUseInWriter;

  /// Optional additional restriction for the Add to Writer action.
  final bool Function(SaveEntry entry)? canUseInWriter;

  /// Shown above the saves, e.g. the action that updates a linked save.
  final Widget? banner;

  const SaveBrowserPanel({
    super.key,
    this.instrumentFilter,
    this.allowedInstruments,
    this.accepts,
    this.captureSnapshot,
    this.onLoad,
    this.onLoadEntry,
    this.onSaved,
    this.onLoadSaveId,
    this.onPick,
    this.title = 'Library',
    this.emptyMessage,
    this.rootFolderId,
    this.onRenameLinkedSave,
    this.onUseInWriter,
    this.canUseInWriter,
    this.banner,
  });

  @override
  ConsumerState<SaveBrowserPanel> createState() => _SaveBrowserPanelState();
}

/// Organise, from the header or from one save.
const _organiseIcon = Icons.folder_outlined;

class _SaveBrowserPanelState extends ConsumerState<SaveBrowserPanel> {
  final _search = TextEditingController();
  final _audition = SaveAuditionPlayer();
  final _checked = <String>{};
  final _organiseScroll = ScrollController();

  /// On the row Organise opened for, so that it can be brought into view.
  final _organiseRow = GlobalKey();
  String? _organiseFor;
  var _filter = SaveLibraryFilter.all;
  bool _organising = false;
  String? _selectedId;

  /// Folder chosen in the wide layout's left column.
  String? _folderId;
  String? _notice;

  String get _query => _search.text.trim();

  @override
  void didUpdateWidget(covariant SaveBrowserPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.rootFolderId == widget.rootFolderId) return;
    _audition.stop();
    _checked.clear();
    _filter = SaveLibraryFilter.all;
    _selectedId = _folderId = _notice = null;
  }

  @override
  void dispose() {
    _audition.stop();
    _search.dispose();
    _organiseScroll.dispose();
    super.dispose();
  }

  // ── What is listed ────────────────────────────────────────────────────────

  /// What this Library calls its saves.
  String get _noun => switch (widget.instrumentFilter) {
    'fretboard' || 'piano' => 'shape',
    'piano_roll' => 'phrase',
    'drum_loop' => 'loop',
    'songwriter' => 'version',
    _ => widget.allowedInstruments == null ? 'save' : 'block',
  };

  String _counted(int n) => '$n $_noun${n == 1 ? '' : 's'}';

  bool _accepts(SaveEntry save) {
    final instrument = save.snapshot.instrument;
    final filter = widget.instrumentFilter;
    final allowed = widget.allowedInstruments;
    return (filter == null || instrument == filter) &&
        (allowed == null || allowed.contains(instrument)) &&
        (widget.accepts?.call(save) ?? true);
  }

  List<SaveLibraryGroup> _groups(
    SaveSystemState state, {
    bool includeEmpty = false,
  }) => buildSaveLibrary(
    state,
    rootFolderId: widget.rootFolderId,
    firstFolderId: state.selectedProjectId,
    accepts: _accepts,
    includeEmpty: includeEmpty,
  );

  /// Folders the user owns, plus the project itself.
  List<LibraryFolderChoice> _ownFolders() => [
    for (final group in _groups(
      ref.read(saveSystemProvider),
      includeEmpty: true,
    ))
      if (!group.isWriterSection) (id: group.folderId, title: group.title),
  ];

  bool _isLinked(String saveId) => ref
      .read(saveSystemProvider)
      .writerLinks
      .any((link) => link.saveId == saveId);

  SaveDescription _describe(
    SaveEntry save,
    SaveSystemState state,
    Set<String> linked,
    NoteSpelling spelling,
    ({String root, String scaleName})? projectKey,
  ) => SaveDescription(
    save: save,
    subtitle: saveSubtitle(save, spelling),
    status:
        _recoveryLabel(save, state) ??
        (state.activeSession?.saveId == save.id ? 'Loaded' : null),
    inWriter: linked.contains(save.id),
    offKey: snapshotOffKey(
      save.snapshot,
      scaleRoot: projectKey?.root,
      scaleName: projectKey?.scaleName,
    ),
  );

  String? _recoveryLabel(SaveEntry save, SaveSystemState state) {
    final originalSaveId = save.recoveredFromSaveId;
    if (originalSaveId != null) {
      final original = state.saves
          .where((candidate) => candidate.id == originalSaveId)
          .firstOrNull;
      return original == null
          ? 'Recovered version'
          : 'Recovered · “${original.name}”';
    }
    final recovered = state.saves
        .where((candidate) => candidate.recoveredFromSaveId == save.id)
        .map((candidate) => '“${candidate.name}”');
    return recovered.isEmpty ? null : 'Original · ${recovered.join(', ')}';
  }

  /// Where [save] is listed, e.g. `Riva › Verse, Chorus`.
  String _pathOf(
    SaveEntry save,
    List<SaveLibraryGroup> groups,
    String? rootName,
  ) {
    final titles = [
      for (final group in groups)
        if (!group.isRoot && group.saves.any((s) => s.id == save.id))
          group.title,
    ];
    return [?rootName, if (titles.isNotEmpty) titles.join(', ')].join(' › ');
  }

  // ── Actions ───────────────────────────────────────────────────────────────

  void _explain(String message) => setState(() => _notice = message);

  void _explainMutation(String fallback) {
    final message = ref.read(saveSystemProvider.notifier).lastMutationError;
    _explain(message == null || message.isEmpty ? fallback : message);
  }

  void _tapSave(SaveEntry save) {
    final pick = widget.onPick;
    if (pick != null) {
      pick(save);
      return;
    }
    HapticFeedback.selectionClick();
    final select = _selectedId != save.id;
    setState(() {
      _notice = null;
      _selectedId = select ? save.id : null;
    });
    if (select) {
      _audition.play(
        save.snapshot,
        sink: ref.read(saveAuditionSinkProvider),
        tempo: ref.read(selectedProjectProvider)?.projectConfig?.tempo ?? 120,
      );
    } else {
      _audition.stop();
    }
  }

  Future<void> _load(SaveEntry save) async {
    _audition.stop();
    final close = LibrarySheetScope.maybeOf(context)?.close;
    final onLoadEntry = widget.onLoadEntry;
    if (onLoadEntry != null) {
      if (!await onLoadEntry(save) || !mounted) return;
      ref.read(saveSystemProvider.notifier).loadSave(save.id, (_) {});
    } else {
      final onLoad = widget.onLoad;
      if (onLoad == null) return;
      ref.read(saveSystemProvider.notifier).loadSave(save.id, onLoad);
      widget.onLoadSaveId?.call(save.id);
    }
    HapticFeedback.mediumImpact();
    // The loaded save is what the user came for: show it.
    close?.call();
  }

  void _addToWriter(SaveEntry save) {
    _audition.stop();
    widget.onUseInWriter?.call(save);
  }

  Future<void> _saveCurrent() async {
    final capture = widget.captureSnapshot;
    if (capture == null) return;
    _audition.stop();
    final folders = _ownFolders();
    final suggestions = _nameSuggestions(ref.read);
    final result = await showLibraryNameDialog(
      context,
      title: 'Save this ${_savedAs()}',
      confirm: 'Save',
      initial: suggestions.firstOrNull ?? '',
      hint: 'e.g. Verse 1',
      suggestions: suggestions,
      folders: folders,
      folderId: folders.any((folder) => folder.id == _folderId)
          ? _folderId
          : folders.firstOrNull?.id,
    );
    final folderId = result?.folderId ?? folders.firstOrNull?.id;
    if (result == null || folderId == null || !mounted) return;
    final id = ref
        .read(saveSystemProvider.notifier)
        .saveSnapshot(result.name, folderId, capture());
    if (id == null) {
      _explainMutation('Could not save here.');
      return;
    }
    HapticFeedback.mediumImpact();
    setState(() {
      _notice = null;
      _selectedId = id;
      _search.clear();
      _filter = SaveLibraryFilter.all;
      if (_folderId != folderId) _folderId = null;
    });
    try {
      await widget.onSaved?.call(id);
    } catch (_) {
      if (!mounted) return;
      _explain(
        'Could not finish saving this Writer version. Any pending write will '
        'be recovered on next launch.',
      );
    }
  }

  String _savedAs() => switch (_noun) {
    'loop' || 'version' || 'phrase' => _noun,
    _ => 'idea',
  };

  Future<void> _rename(SaveEntry save) async {
    final linked = _isLinked(save.id);
    final renameLinked = widget.onRenameLinkedSave;
    if (linked && renameLinked == null) {
      _explain('Rename this linked save from Writer.');
      return;
    }
    final result = await showLibraryNameDialog(
      context,
      title: 'Rename',
      confirm: 'Rename',
      initial: save.name,
    );
    if (result == null || !mounted) return;
    final renamed = linked
        ? renameLinked!(save.id, result.name)
        : ref
              .read(saveSystemProvider.notifier)
              .renameSave(save.id, result.name);
    if (!renamed) _explainMutation('Could not rename this save.');
  }

  /// Moves [saves] to a folder chosen by the user. True when they moved.
  Future<bool> _move(List<SaveEntry> saves) async {
    final notifier = ref.read(saveSystemProvider.notifier);
    final folders = ref.read(saveSystemProvider).folders;
    final kept = saves
        .where(
          (save) =>
              _isLinked(save.id) &&
              isWriterManagedFolderOrDescendant(folders, save.folderId),
        )
        .firstOrNull;
    if (kept != null) {
      _explain('Writer keeps “${kept.name}” in its section.');
      return false;
    }
    final from = saves.map((save) => save.folderId).toSet();
    final choice = await showLibraryMoveDialog(
      context,
      title: saves.length == 1
          ? 'Move “${saves.single.name}”'
          : 'Move ${_counted(saves.length)}',
      folders: _ownFolders(),
      currentFolderId: from.length == 1 ? from.single : null,
    );
    if (choice == null || !mounted) return false;
    final folderId = choice.createNew
        ? await _newFolder(widget.rootFolderId)
        : choice.folderId;
    if (folderId == null || !mounted) return false;
    if (!notifier.moveSaves([for (final save in saves) save.id], folderId)) {
      _explainMutation('Could not move here.');
      return false;
    }
    HapticFeedback.mediumImpact();
    return true;
  }

  /// Deletes [saves] after a confirmation. True when they are gone.
  Future<bool> _delete(List<SaveEntry> saves) async {
    if (saves.any((save) => _isLinked(save.id))) {
      _explain('Remove linked Writer blocks before deleting this save.');
      return false;
    }
    final confirmed = await confirmLibraryDelete(
      context,
      message: saves.length == 1
          ? 'Delete “${saves.single.name}”?'
          : 'Delete ${_counted(saves.length)}?',
    );
    if (!confirmed || !mounted) return false;
    _audition.stop();
    if (!ref
        .read(saveSystemProvider.notifier)
        .deleteSaves(saves.map((save) => save.id))) {
      _explainMutation('Could not delete this save.');
      return false;
    }
    HapticFeedback.mediumImpact();
    return true;
  }

  Future<String?> _newFolder(String? parentId) async {
    final result = await showLibraryNameDialog(
      context,
      title: 'New folder',
      confirm: 'Create',
      hint: 'Folder name',
    );
    if (result == null || !mounted) return null;
    final id = ref
        .read(saveSystemProvider.notifier)
        .createSaveFolder(result.name, parentId);
    if (id == null) _explainMutation('Could not create this folder.');
    return id;
  }

  Future<void> _renameFolder(SaveFolder folder) async {
    final result = await showLibraryNameDialog(
      context,
      title: 'Rename folder',
      confirm: 'Rename',
      initial: folder.name,
      hint: 'Folder name',
    );
    if (result == null || !mounted) return;
    if (!ref
        .read(saveSystemProvider.notifier)
        .renameFolder(folder.id, result.name)) {
      _explainMutation('Could not rename this folder.');
    }
  }

  void _openFolderActions(SaveFolder folder) {
    final notifier = ref.read(saveSystemProvider.notifier);
    final siblings = getChildFolders(
      ref.read(saveSystemProvider).folders,
      folder.parentId,
    );
    final at = siblings.indexWhere((sibling) => sibling.id == folder.id);
    // Writer keeps its sections together: a folder does not go past them.
    String? blocked(SaveFolder? next, String edge) => next == null
        ? 'Already the $edge folder'
        : next.writerSectionId != null
        ? 'Writer’s sections stay in their place'
        : null;
    setState(() => _notice = null);
    showActionSheet(
      context: context,
      title: folder.name,
      groups: [
        SheetActionGroup([
          SheetAction(
            label: 'Rename…',
            icon: Icons.edit_outlined,
            onTap: () => _renameFolder(folder),
          ),
          SheetAction(
            label: 'New folder inside…',
            icon: Icons.create_new_folder_outlined,
            onTap: () => _newFolder(folder.id),
          ),
        ]),
        SheetActionGroup([
          SheetAction(
            label: 'Move up',
            icon: Icons.arrow_upward_rounded,
            disabledReason: blocked(at > 0 ? siblings[at - 1] : null, 'first'),
            onTap: () => notifier.moveFolderUp(folder.id),
          ),
          SheetAction(
            label: 'Move down',
            icon: Icons.arrow_downward_rounded,
            disabledReason: blocked(siblings.elementAtOrNull(at + 1), 'last'),
            onTap: () => notifier.moveFolderDown(folder.id),
          ),
        ]),
        SheetActionGroup([
          SheetAction(
            label: 'Delete folder…',
            icon: Icons.delete_outline_rounded,
            destructive: true,
            onTap: () => _deleteFolder(folder),
          ),
        ]),
      ],
    );
  }

  Future<void> _deleteFolder(SaveFolder folder) async {
    final state = ref.read(saveSystemProvider);
    final subtree = getSubtreeFolderIds(state.folders, folder.id);
    final inside = state.saves.where((s) => subtree.contains(s.folderId));
    final hidden = inside.where((save) => !_accepts(save)).length;
    final confirmed = await confirmLibraryDelete(
      context,
      message: inside.isEmpty
          ? 'Delete “${folder.name}”?'
          : 'Delete “${folder.name}” and the ${inside.length} '
                'save${inside.length == 1 ? '' : 's'} in it?'
                '${hidden == 0 ? '' : ' $hidden of them belong${hidden == 1 ? 's' : ''} to other instruments.'}',
    );
    if (!confirmed || !mounted) return;
    if (!ref.read(saveSystemProvider.notifier).deleteFolder(folder.id)) {
      _explainMutation('Could not delete this folder.');
      return;
    }
    HapticFeedback.mediumImpact();
  }

  /// Opens or closes Organise. [save] starts out ticked and in view.
  void _setOrganising(bool value, {SaveEntry? save}) {
    _audition.stop();
    setState(() {
      _organising = value;
      _organiseFor = save?.id;
      _notice = _selectedId = _folderId = null;
      _checked.clear();
      if (save != null) _checked.add(save.id);
      _search.clear();
      _filter = SaveLibraryFilter.all;
    });
    if (save != null) _revealOrganiseRow();
  }

  /// Scrolls Organise to the row it was opened for. Rows are built as they come
  /// into view, so a far one is reached a screen at a time.
  void _revealOrganiseRow() =>
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final row = _organiseRow.currentContext;
        if (row != null) {
          Scrollable.ensureVisible(row, alignment: .3);
          return;
        }
        if (!_organiseScroll.hasClients) return;
        final position = _organiseScroll.position;
        if (position.pixels >= position.maxScrollExtent) return;
        _organiseScroll.jumpTo(
          math.min(
            position.pixels + position.viewportDimension,
            position.maxScrollExtent,
          ),
        );
        _revealOrganiseRow();
      });

  void _reorder(List<SaveEntry> saves, int from, int to) {
    if (from == to) return;
    final next = [...saves];
    final moved = next.removeAt(from);
    next.insert(to, moved);
    final before = to + 1 < next.length ? next[to + 1].id : null;
    if (!ref
        .read(saveSystemProvider.notifier)
        .reorderSave(moved.id, beforeId: before)) {
      _explainMutation('Could not reorder this save.');
    }
  }

  /// Names for what is on the instrument now: chord, notes over the scale,
  /// notes.
  List<String> _nameSuggestions(
    T Function<T>(ProviderListenable<T> provider) read,
  ) {
    final spelling = read(settingsProvider).noteSpelling;
    final List<String> selectedNotes;
    final List<String> highlightedNotes;
    switch (widget.instrumentFilter) {
      case 'fretboard':
        final s = read(fretboardProvider);
        selectedNotes = s.selectedNotes;
        highlightedNotes = s.highlightedNotes;
      case 'piano':
        final s = read(pianoProvider);
        selectedNotes = s.selectedNotes;
        highlightedNotes = s.highlightedNotes;
      case 'piano_roll':
        // For piano roll, derive suggestions from notes at the selected column.
        final s = read(pianoRollProvider);
        final column = s.selectedColumnTick;
        selectedNotes = s.notes
            .where((note) => column == null || note.startTick == column)
            .map((note) => note.pitchClass)
            .toSet()
            .toList();
        highlightedNotes = s.highlightedNotes;
      default:
        return const [];
    }
    if (selectedNotes.isEmpty) return const [];

    String shown(String note) =>
        formatRootChoiceLabel(note, spelling: spelling);
    final snapshot = widget.captureSnapshot?.call();
    final chord = snapshot == null
        ? null
        : saveChordLabel(saveFacts(snapshot), spelling);
    final notes = selectedNotes.map(shown).join(' ');
    final tones = highlightedNotes.toSet();
    String? scale;
    if (tones.isNotEmpty) {
      scales:
      for (final root in chromaticNotes) {
        for (final MapEntry(key: name, value: steps)
            in scaleIntervals.entries) {
          final candidate = {
            for (final step in steps)
              chromaticNotes[(noteToPC[root]! + step) % 12],
          };
          if (candidate.length == tones.length &&
              candidate.containsAll(tones)) {
            scale = '${shown(root)} $name';
            break scales;
          }
        }
      }
    }
    return {?chord, if (scale != null) '$notes | $scale', notes}.toList();
  }

  // ── Build ─────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(saveSystemProvider);
    final spelling = ref.watch(settingsProvider.select((s) => s.noteSpelling));
    final projectKey = ref.watch(activeProjectKeyProvider);
    final groups = _groups(state, includeEmpty: _organising);
    final saves = {
      for (final group in groups)
        for (final save in group.saves) save.id: save,
    };
    final linked = {for (final link in state.writerLinks) link.saveId};
    final rootName = state.folders
        .where((folder) => folder.id == widget.rootFolderId)
        .firstOrNull
        ?.name;
    final view = _LibraryView(
      groups: groups,
      saves: saves,
      linked: linked,
      rootName: rootName,
      describe: (save) => _describe(save, state, linked, spelling, projectKey),
    );
    return LayoutBuilder(
      builder: (context, box) {
        final text = MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 1.5);
        final short = box.hasBoundedHeight && box.maxHeight < 420 * text;
        if (_organising) return _buildOrganise(context, view, box);
        if (box.hasBoundedHeight && box.maxWidth >= 720 * text) {
          return _buildWide(context, view, short: short);
        }
        // No folder column here to undo the choice made in the wide layout.
        _folderId = null;
        return _buildCompact(context, view, box, short: short);
      },
    );
  }

  /// Safe area below the last row or bar, which only a Library sheet leaves to
  /// its content.
  double _bottomInset(BuildContext context) =>
      LibrarySheetScope.maybeOf(context) == null
      ? 0
      : MediaQuery.paddingOf(context).bottom;

  bool _ownsHeader(BuildContext context) {
    final scope = LibrarySheetScope.maybeOf(context);
    return scope != null && !scope.headerDrawn;
  }

  Widget _organiseButton(BuildContext context) => IconButton(
    key: const Key('libraryOrganise'),
    tooltip: 'Organise',
    onPressed: () => _setOrganising(true),
    icon: Icon(
      _organiseIcon,
      size: 22,
      color: StudioPalette.of(context).textSecondary,
    ),
  );

  Widget _searchField(BuildContext context) {
    final palette = StudioPalette.of(context);
    OutlineInputBorder border(Color color) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: BorderSide(color: color),
    );
    return TextField(
      key: const Key('librarySearch'),
      controller: _search,
      textInputAction: TextInputAction.search,
      autocorrect: false,
      style: TextStyle(color: palette.textPrimary, fontSize: 15),
      decoration: InputDecoration(
        filled: true,
        fillColor: palette.scaffoldBg,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(vertical: 13),
        hintText: switch (_noun) {
          'loop' || 'version' => 'Search ${_noun}s by name',
          _ => 'Search name, chord or note',
        },
        hintMaxLines: 1,
        hintStyle: TextStyle(color: palette.textMuted, fontSize: 15),
        prefixIcon: Icon(Icons.search, size: 20, color: palette.textSecondary),
        suffixIcon: _search.text.isEmpty
            ? null
            : IconButton(
                tooltip: 'Clear search',
                onPressed: () => setState(_search.clear),
                icon: Icon(
                  Icons.close_rounded,
                  size: 18,
                  color: palette.textSecondary,
                ),
              ),
        enabledBorder: border(palette.glassBorder),
        focusedBorder: border(palette.sky),
      ),
      onChanged: (_) => setState(() => _notice = null),
    );
  }

  Widget? _filterChips(_LibraryView view, {required EdgeInsets padding}) {
    final filters = usefulSaveFilters(
      view.saves.values,
      view.linked,
      current: _filter,
    );
    if (filters.isEmpty) return null;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: padding,
      child: Row(
        spacing: 8,
        children: [
          for (final filter in filters)
            LibraryChip(
              key: Key('libraryFilter-${filter.name}'),
              label: filter.label,
              selected: filter == _filter,
              onTap: () => setState(() {
                _filter = filter;
                _notice = null;
              }),
            ),
        ],
      ),
    );
  }

  List<Widget> _tools(BuildContext context, _LibraryView view) {
    final chips = _filterChips(
      view,
      padding: const EdgeInsets.symmetric(horizontal: 16),
    );
    return [
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: _searchField(context),
      ),
      if (chips != null)
        Padding(padding: const EdgeInsets.only(top: 6), child: chips),
    ];
  }

  List<SaveEntry> _shown(_LibraryView view, SaveLibraryGroup group) => [
    for (final save in group.saves)
      if (_filter.matches(save, view.linked)) save,
  ];

  /// Search hits, best first; folder order breaks ties.
  List<({SaveEntry save, bool byNotes})> _results(_LibraryView view) {
    final hits = <({SaveEntry save, SaveMatch match, int index})>[];
    for (final (i, save) in view.saves.values.indexed) {
      if (!_filter.matches(save, view.linked)) continue;
      final match = matchSave(save, _query);
      if (match != null) hits.add((save: save, match: match, index: i));
    }
    hits.sort((a, b) {
      final byRank = a.match.rank.compareTo(b.match.rank);
      return byRank != 0 ? byRank : a.index.compareTo(b.index);
    });
    return [
      for (final hit in hits) (save: hit.save, byNotes: hit.match.byNotes),
    ];
  }

  String? _headerDetail(_LibraryView view) {
    final count = _query.isEmpty
        ? _counted(view.saves.length)
        : switch (_results(view).length) {
            1 => '1 result',
            final n => '$n results',
          };
    return _ownsHeader(context) ? [?view.rootName, count].join(' · ') : count;
  }

  /// The saves, as slivers: cards by folder, or rows while searching.
  List<Widget> _contentSlivers(
    BuildContext context,
    _LibraryView view, {
    required double margin,
  }) {
    final palette = StudioPalette.of(context);
    Widget message(String text, {Widget? action}) => SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 32, 24, 24),
        child: Column(
          children: [
            Text(
              text,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: palette.textSecondary,
                fontSize: 14,
                height: 1.4,
              ),
            ),
            if (action != null) ...[const SizedBox(height: 8), action],
          ],
        ),
      ),
    );
    if (view.saves.isEmpty) {
      return [
        message(
          widget.emptyMessage ??
              (widget.captureSnapshot == null
                  ? 'No ${_noun}s in this project yet.'
                  : 'No ${_noun}s in this project yet.\n'
                        'Save the current ${_savedAs()} to find it here.'),
        ),
      ];
    }
    if (_query.isNotEmpty) {
      final results = _results(view);
      if (results.isEmpty) {
        return [
          message(
            'Nothing matches “$_query”.',
            action: TextButton(
              onPressed: () => setState(() {
                _search.clear();
                _filter = SaveLibraryFilter.all;
              }),
              child: const Text('Show all'),
            ),
          ),
        ];
      }
      final spelling = ref.read(settingsProvider).noteSpelling;
      final asked = notesInQuery(_query)
          ?.map((n) => formatRootChoiceLabel(n, spelling: spelling))
          .join(' ');
      return [
        SliverPadding(
          padding: EdgeInsets.symmetric(horizontal: margin),
          sliver: SliverList.builder(
            itemCount: results.length,
            itemBuilder: (context, i) {
              final (:save, :byNotes) = results[i];
              final description = view.describe(save);
              final path = _pathOf(save, view.groups, view.rootName);
              return SaveRow(
                key: Key('librarySave-${save.id}'),
                description: description,
                subtitle: [
                  byNotes ? 'contains $asked' : description.subtitle,
                  if (path.isNotEmpty) path,
                ].join(' · '),
                selected: save.id == _selectedId,
                onTap: () => _tapSave(save),
              );
            },
          ),
        ),
      ];
    }
    final scale = MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 1.7);
    final only = view.groups.length == 1 && view.groups.single.isRoot;
    final slivers = <Widget>[];
    for (final group in view.groups) {
      if (_folderId != null && _folderId != group.folderId) continue;
      final saves = _shown(view, group);
      if (saves.isEmpty) continue;
      final descriptions = [for (final save in saves) view.describe(save)];
      slivers.add(
        SliverPadding(
          padding: EdgeInsets.symmetric(horizontal: margin),
          sliver: SliverMainAxisGroup(
            slivers: [
              // One unnamed folder needs no heading.
              SliverToBoxAdapter(
                child: only
                    ? const SizedBox(height: 8)
                    : LibraryGroupHeading(
                        title: group.title,
                        count: saves.length,
                      ),
              ),
              SliverGrid.builder(
                gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                  maxCrossAxisExtent: 142 * scale,
                  mainAxisExtent: saveCardExtent(
                    context,
                    statusLines: descriptions
                        .map((d) => d.statusLines)
                        .reduce(math.max),
                  ),
                  crossAxisSpacing: 8,
                  mainAxisSpacing: 8,
                ),
                itemCount: saves.length,
                itemBuilder: (context, i) => SaveCard(
                  key: Key('librarySave-${saves[i].id}'),
                  description: descriptions[i],
                  selected: saves[i].id == _selectedId,
                  onTap: () => _tapSave(saves[i]),
                ),
              ),
              const SliverToBoxAdapter(child: SizedBox(height: 6)),
            ],
          ),
        ),
      );
    }
    return slivers.isEmpty
        ? [message('No ${_noun}s here with this filter.')]
        : slivers;
  }

  Widget _scroll(
    List<Widget> slivers, {
    required bool bounded,
    ScrollController? controller,
  }) {
    final view = CustomScrollView(
      controller: controller,
      shrinkWrap: !bounded,
      physics: bounded ? null : const NeverScrollableScrollPhysics(),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      slivers: [
        ...slivers,
        const SliverToBoxAdapter(child: SizedBox(height: 16)),
      ],
    );
    return bounded ? Expanded(child: view) : view;
  }

  // ── Compact ───────────────────────────────────────────────────────────────

  Widget _buildCompact(
    BuildContext context,
    _LibraryView view,
    BoxConstraints box, {
    required bool short,
  }) {
    final selected = view.saves[_selectedId];
    final typing = MediaQuery.viewInsetsOf(context).bottom > 0;
    final top = [
      if (widget.banner case final banner?)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
          child: banner,
        ),
      if (view.saves.isNotEmpty) ..._tools(context, view),
    ];
    return Column(
      mainAxisSize: box.hasBoundedHeight ? MainAxisSize.max : MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LibraryHeader(
          title: _ownsHeader(context) ? widget.title : null,
          detail: _headerDetail(view),
          actions: [if (widget.onPick == null) _organiseButton(context)],
        ),
        // A short sheet keeps its height for the saves.
        if (!short) ...top,
        _scroll([
          if (short)
            SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: top,
              ),
            ),
          ..._contentSlivers(context, view, margin: 16),
        ], bounded: box.hasBoundedHeight),
        if (_notice case final notice?)
          LibraryNotice(
            message: notice,
            onClose: () => setState(() => _notice = null),
          ),
        if (selected != null)
          _bottomBar(
            context,
            _selectedBar(context, view, selected, compact: short),
          )
        else if (widget.captureSnapshot != null && !typing)
          _bottomBar(context, _saveButton()),
      ],
    );
  }

  Widget _bottomBar(BuildContext context, Widget child) => DecoratedBox(
    decoration: BoxDecoration(
      border: Border(
        top: BorderSide(color: StudioPalette.of(context).glassBorder),
      ),
    ),
    child: Padding(
      padding: EdgeInsets.fromLTRB(
        16,
        12,
        16,
        math.max(12, _bottomInset(context)),
      ),
      child: child,
    ),
  );

  Widget _saveButton() {
    final chord = _nameSuggestions(ref.watch).firstOrNull;
    final label = 'Save this ${_savedAs()}';
    return FilledButton.icon(
      key: const Key('saveBrowserSaveHere'),
      style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(46)),
      onPressed: _saveCurrent,
      icon: const Icon(Icons.bookmark_border_rounded, size: 18),
      label: Text(
        // Long note lists belong to the dialog, not to the button.
        chord == null || chord.length > 12 ? label : '$label · $chord',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
    );
  }

  Widget _selectedBar(
    BuildContext context,
    _LibraryView view,
    SaveEntry save, {
    bool compact = false,
    bool stacked = false,
  }) {
    final palette = StudioPalette.of(context);
    final description = view.describe(save);
    final path = _pathOf(save, view.groups, view.rootName);
    final muted = TextStyle(color: palette.textMuted, fontSize: 13);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            if (!compact) ...[
              SavePreviewThumbnail(
                snapshot: save.snapshot,
                width: 76,
                height: 62,
              ),
              const SizedBox(width: 12),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    save.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: palette.textPrimary,
                      fontSize: compact ? 15 : 18,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    [?description.status, description.subtitle].join(' · '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: muted,
                  ),
                  if (!compact && path.isNotEmpty)
                    Text(
                      path,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: muted,
                    ),
                ],
              ),
            ),
            IconButton(
              key: const Key('libraryDeselect'),
              tooltip: 'Deselect',
              onPressed: () => _tapSave(save),
              icon: Icon(
                Icons.close_rounded,
                size: 20,
                color: palette.textSecondary,
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        _saveActions(context, save, stacked: stacked),
      ],
    );
  }

  bool get _canLoad => widget.onLoad != null || widget.onLoadEntry != null;

  bool _canAddToWriter(SaveEntry save) =>
      widget.onUseInWriter != null &&
      (widget.canUseInWriter?.call(save) ?? true);

  Widget _loadButton(SaveEntry save) => FilledButton(
    key: const Key('libraryLoad'),
    style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(46)),
    onPressed: () => _load(save),
    child: Text(
      ref.read(saveSystemProvider).activeSession?.saveId == save.id
          ? 'Reload'
          : 'Load',
    ),
  );

  Widget _writerButton(SaveEntry save) {
    const key = Key('useWriterSaveButton');
    const child = Text(
      'Add to Writer',
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
    const size = Size.fromHeight(46);
    // The first available action is the filled one.
    return _canLoad
        ? OutlinedButton(
            key: key,
            style: OutlinedButton.styleFrom(
              minimumSize: size,
              side: BorderSide(color: StudioPalette.of(context).glassBorder),
            ),
            onPressed: () => _addToWriter(save),
            child: child,
          )
        : FilledButton(
            key: key,
            style: FilledButton.styleFrom(minimumSize: size),
            onPressed: () => _addToWriter(save),
            child: child,
          );
  }

  /// The way from a save to its rename, move and delete, which all live in
  /// Organise.
  Widget _organiseSaveButton(
    BuildContext context,
    SaveEntry save, {
    bool labelled = false,
  }) {
    const key = Key('libraryOrganiseSave');
    const label = 'Organise…';
    const icon = Icon(_organiseIcon, size: 20);
    void open() => _setOrganising(true, save: save);
    final palette = StudioPalette.of(context);
    final style = OutlinedButton.styleFrom(
      foregroundColor: palette.textPrimary,
      minimumSize: labelled ? const Size.fromHeight(46) : const Size(46, 46),
      padding: labelled ? null : EdgeInsets.zero,
      side: BorderSide(color: palette.glassBorder),
    );
    return labelled
        ? OutlinedButton.icon(
            key: key,
            style: style,
            onPressed: open,
            icon: icon,
            label: const Text(label),
          )
        : Tooltip(
            message: label,
            child: OutlinedButton(
              key: key,
              style: style,
              onPressed: open,
              child: icon,
            ),
          );
  }

  Widget _saveActions(
    BuildContext context,
    SaveEntry save, {
    required bool stacked,
  }) {
    final load = _canLoad ? _loadButton(save) : null;
    final writer = _canAddToWriter(save) ? _writerButton(save) : null;
    final large = MediaQuery.textScalerOf(context).scale(1) > 1.3;
    if (load != null && writer != null && (stacked || large)) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          load,
          Row(
            spacing: 8,
            children: [
              Expanded(child: writer),
              _organiseSaveButton(context, save),
            ],
          ),
        ],
      );
    }
    if (load == null && writer == null) {
      return _organiseSaveButton(context, save, labelled: true);
    }
    return Row(
      spacing: 8,
      children: [
        if (load != null) Expanded(child: load),
        if (writer != null) Expanded(child: writer),
        _organiseSaveButton(context, save),
      ],
    );
  }

  // ── Wide ──────────────────────────────────────────────────────────────────

  Widget _buildWide(
    BuildContext context,
    _LibraryView view, {
    required bool short,
  }) {
    final palette = StudioPalette.of(context);
    final rule = BorderSide(color: palette.glassBorder);
    // A folder can vanish while it is chosen: fall back to everything.
    if (_folderId != null &&
        !view.groups.any((group) => group.folderId == _folderId)) {
      _folderId = null;
    }
    final selected = view.saves[_selectedId];
    final chips = view.saves.isEmpty
        ? null
        : _filterChips(
            view,
            padding: const EdgeInsets.symmetric(horizontal: 18),
          );
    final tools = [
      if (view.saves.isNotEmpty)
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 0, 18, 0),
          child: _searchField(context),
        ),
      if (chips != null)
        Padding(padding: const EdgeInsets.only(top: 6), child: chips),
    ];
    final inset = _bottomInset(context);
    void openFolder(SaveLibraryGroup? group) => setState(() {
      _folderId = group?.folderId;
      _search.clear();
      _notice = null;
      // The detail describes something in view.
      if (group != null && !group.saves.any((s) => s.id == _selectedId)) {
        _selectedId = null;
      }
    });
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LibraryHeader(
          title: _ownsHeader(context) ? widget.title : null,
          detail: _headerDetail(view),
          actions: [if (widget.onPick == null) _organiseButton(context)],
        ),
        if (widget.banner case final banner?)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
            child: banner,
          ),
        Expanded(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                width: 210,
                decoration: BoxDecoration(border: Border(right: rule)),
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(10, 4, 10, 10),
                  children: [
                    LibraryFolderTile(
                      key: const Key('libraryFolder-all'),
                      title: 'All ${_noun}s',
                      count: view.saves.length,
                      selected: _folderId == null,
                      onTap: () => openFolder(null),
                    ),
                    for (final group in view.groups)
                      LibraryFolderTile(
                        key: Key('libraryFolder-${group.folderId}'),
                        title: group.title,
                        count: group.saves.length,
                        selected: _folderId == group.folderId,
                        onTap: () => openFolder(group),
                      ),
                  ],
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (!short) ...tools,
                    _scroll([
                      if (short)
                        SliverToBoxAdapter(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: tools,
                          ),
                        ),
                      ..._contentSlivers(context, view, margin: 18),
                    ], bounded: true),
                    if (_notice case final notice?)
                      LibraryNotice(
                        message: notice,
                        onClose: () => setState(() => _notice = null),
                      ),
                  ],
                ),
              ),
              // A pick leaves at once: there is nothing to detail.
              if (widget.onPick == null)
                Container(
                  width: 280,
                  decoration: BoxDecoration(border: Border(left: rule)),
                  padding: EdgeInsets.fromLTRB(18, 4, 18, math.max(16, inset)),
                  child: _detailPane(context, view, selected, short: short),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _detailPane(
    BuildContext context,
    _LibraryView view,
    SaveEntry? save, {
    required bool short,
  }) {
    if (save != null && short) {
      return SingleChildScrollView(
        child: _selectedBar(context, view, save, stacked: true),
      );
    }
    final palette = StudioPalette.of(context);
    final muted = TextStyle(
      color: palette.textMuted,
      fontSize: 14,
      height: 1.45,
    );
    final List<Widget> about;
    if (save == null) {
      about = [
        if (view.saves.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(
              widget.instrumentFilter == 'songwriter'
                  ? 'Tap a version to see its actions.'
                  : 'Tap a $_noun to hear it and see its actions.',
              style: muted,
            ),
          ),
      ];
    } else {
      final description = view.describe(save);
      final path = _pathOf(save, view.groups, view.rootName);
      about = [
        SavePreviewThumbnail(
          snapshot: save.snapshot,
          width: double.infinity,
          height: 170,
        ),
        const SizedBox(height: 14),
        Text(
          save.name,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: palette.textPrimary,
            fontSize: 24,
            fontWeight: FontWeight.w700,
            letterSpacing: -.4,
          ),
        ),
        const SizedBox(height: 4),
        for (final line in [
          ?description.status,
          description.subtitle,
          if (path.isNotEmpty) path,
          if (description.inWriter) 'Used in Writer',
          if (description.offKey) 'Has notes outside the project key',
        ])
          Text(line, style: muted),
      ];
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 10,
      children: [
        Expanded(
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: about,
            ),
          ),
        ),
        if (save != null) ...[
          if (_canLoad) _loadButton(save),
          if (_canAddToWriter(save)) _writerButton(save),
          _organiseSaveButton(context, save, labelled: true),
        ] else if (widget.captureSnapshot != null)
          _saveButton(),
      ],
    );
  }

  // ── Organise ──────────────────────────────────────────────────────────────

  Widget _buildOrganise(
    BuildContext context,
    _LibraryView view,
    BoxConstraints box,
  ) {
    final palette = StudioPalette.of(context);
    final checked = [
      for (final save in view.saves.values)
        if (_checked.contains(save.id)) save,
    ];
    final revealedIn = view.groups
        .where((group) => group.saves.any((save) => save.id == _organiseFor))
        .firstOrNull;
    Future<void> run(Future<bool> Function(List<SaveEntry>) action) async {
      setState(() => _notice = null);
      if (await action(checked) && mounted) setState(_checked.clear);
    }

    final outlined = OutlinedButton.styleFrom(
      minimumSize: const Size.fromHeight(46),
      side: BorderSide(color: palette.glassBorder),
    );
    // Three across: the narrowest phones have no room for the usual padding.
    final third = outlined.copyWith(
      padding: const WidgetStatePropertyAll(
        EdgeInsets.symmetric(horizontal: 4),
      ),
    );
    Widget action(String label, VoidCallback? onPressed, {Color? color}) =>
        Expanded(
          child: OutlinedButton(
            key: Key('libraryOrganise-$label'),
            style: color == null
                ? third
                : third.copyWith(
                    foregroundColor: WidgetStateProperty.resolveWith(
                      (states) =>
                          states.contains(WidgetState.disabled) ? null : color,
                    ),
                  ),
            onPressed: onPressed,
            child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
        );
    return Center(
      heightFactor: box.hasBoundedHeight ? null : 1,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640),
        child: Column(
          mainAxisSize: box.hasBoundedHeight
              ? MainAxisSize.max
              : MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            LibraryHeader(
              title: 'Organise',
              detail: checked.isEmpty ? null : '${checked.length} selected',
              showClose: false,
              actions: [
                TextButton(
                  key: const Key('libraryOrganiseDone'),
                  onPressed: () => _setOrganising(false),
                  child: const Text('Done'),
                ),
              ],
            ),
            _scroll(
              [
                for (final group in view.groups)
                  if (group.saves.isNotEmpty ||
                      !group.isRoot && !group.isWriterSection)
                    ..._organiseGroup(
                      context,
                      view,
                      group,
                      // A save linked from two sections has a row in each.
                      revealed: group == revealedIn,
                    ),
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                    child: OutlinedButton.icon(
                      key: const Key('saveBrowserNewFolder'),
                      style: outlined,
                      onPressed: () {
                        setState(() => _notice = null);
                        _newFolder(widget.rootFolderId);
                      },
                      icon: const Icon(Icons.add, size: 18),
                      label: const Text('New folder'),
                    ),
                  ),
                ),
              ],
              bounded: box.hasBoundedHeight,
              controller: _organiseScroll,
            ),
            if (_notice case final notice?)
              LibraryNotice(
                message: notice,
                onClose: () => setState(() => _notice = null),
              ),
            _bottomBar(
              context,
              Row(
                spacing: 8,
                children: [
                  action('Move', checked.isEmpty ? null : () => run(_move)),
                  action(
                    'Rename',
                    checked.length == 1
                        ? () {
                            setState(() => _notice = null);
                            _rename(checked.single);
                          }
                        : null,
                  ),
                  action(
                    'Delete',
                    checked.isEmpty ? null : () => run(_delete),
                    color: palette.red,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _organiseGroup(
    BuildContext context,
    _LibraryView view,
    SaveLibraryGroup group, {
    required bool revealed,
  }) {
    final palette = StudioPalette.of(context);
    final saves = group.saves;
    Widget row(int i, {Widget? trailing, bool sortable = false}) {
      final save = saves[i];
      return KeyedSubtree(
        key: Key('libraryRow-${group.folderId}-${save.id}'),
        child: SaveRow(
          key: revealed && save.id == _organiseFor ? _organiseRow : null,
          description: view.describe(save),
          checked: _checked.contains(save.id),
          onTap: () => setState(() {
            _notice = null;
            if (!_checked.remove(save.id)) _checked.add(save.id);
          }),
          trailing: trailing,
          semanticActions: !sortable
              ? null
              : {
                  if (i > 0)
                    const CustomSemanticsAction(label: 'Move up'): () =>
                        _reorder(saves, i, i - 1),
                  if (i < saves.length - 1)
                    const CustomSemanticsAction(label: 'Move down'): () =>
                        _reorder(saves, i, i + 1),
                },
        ),
      );
    }

    final Widget list;
    if (saves.isEmpty) {
      list = SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Text(
            group.otherSaves == 0
                ? 'Empty'
                : 'No ${_noun}s · ${group.otherSaves} from other instruments',
            style: TextStyle(color: palette.textMuted, fontSize: 13),
          ),
        ),
      );
    } else if (group.isWriterSection || saves.length == 1) {
      list = SliverList.builder(
        itemCount: saves.length,
        itemBuilder: (context, i) => row(i),
      );
    } else {
      list = SliverReorderableList(
        itemCount: saves.length,
        onReorderItem: (from, to) => _reorder(saves, from, to),
        proxyDecorator: (child, _, _) => Material(
          color: palette.surface,
          elevation: 6,
          borderRadius: BorderRadius.circular(10),
          child: child,
        ),
        itemBuilder: (context, i) => row(
          i,
          sortable: true,
          trailing: ReorderableDragStartListener(
            index: i,
            child: Tooltip(
              message: 'Drag to reorder',
              child: SizedBox(
                key: Key('libraryDrag-${saves[i].id}'),
                width: 44,
                height: 44,
                child: Icon(
                  Icons.drag_handle_rounded,
                  size: 20,
                  color: palette.textMuted,
                ),
              ),
            ),
          ),
        ),
      );
    }
    return [
      SliverPadding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        sliver: SliverMainAxisGroup(
          slivers: [
            SliverToBoxAdapter(
              child: LibraryGroupHeading(
                title: group.title,
                trailing: group.isRoot
                    ? null
                    : group.isWriterSection
                    ? Tooltip(
                        message: 'Writer manages this section',
                        child: SizedBox(
                          width: 44,
                          height: 44,
                          child: Icon(
                            Icons.lock_outline,
                            size: 16,
                            color: palette.textMuted,
                          ),
                        ),
                      )
                    : _folderMenu(context, group),
              ),
            ),
            list,
          ],
        ),
      ),
    ];
  }

  Widget _folderMenu(BuildContext context, SaveLibraryGroup group) {
    final folder = ref
        .read(saveSystemProvider)
        .folders
        .where((folder) => folder.id == group.folderId)
        .firstOrNull;
    if (folder == null) return const SizedBox.shrink();
    return IconButton(
      key: Key('libraryFolderMenu-${folder.id}'),
      tooltip: 'Actions for ${folder.name}',
      onPressed: () => _openFolderActions(folder),
      icon: Icon(
        Icons.more_horiz,
        size: 20,
        color: StudioPalette.of(context).textSecondary,
      ),
    );
  }
}

/// What one build of the Library works on.
class _LibraryView {
  const _LibraryView({
    required this.groups,
    required this.saves,
    required this.linked,
    required this.rootName,
    required this.describe,
  });

  final List<SaveLibraryGroup> groups;

  /// Every listed save once, in display order.
  final Map<String, SaveEntry> saves;
  final Set<String> linked;
  final String? rootName;
  final SaveDescription Function(SaveEntry save) describe;
}
