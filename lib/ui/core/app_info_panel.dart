/// Reusable help sheet that documents all gestures and features per instrument.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../store/workspace_navigation_store.dart';
import '../../theme/studio_theme.dart';

// ── Public API ───────────────────────────────────────────────────────────────

/// Shows the app-wide gesture and feature guide as a modal bottom sheet.
///
/// [initialTab] selects the default tab: 0 = Fretboard, 1 = Piano,
/// 2 = Piano Roll, 3 = Writer. The Writer page starts its guided tour, unless
/// [canStartWriterTour] is false because an editor covers the Writer.
Future<void> showAppInfoPanel(
  BuildContext context, {
  int initialTab = 0,
  bool canStartWriterTour = true,
}) async {
  final app = ProviderScope.containerOf(context, listen: false);
  final startTour = await showStudioModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    builder: (_) => _AppInfoSheet(
      initialTab: initialTab,
      canStartWriterTour: canStartWriterTour,
    ),
  );
  if (startTour != true) return;
  app
      .read(workspaceNavigationProvider.notifier)
      .open(AppWorkspace.writer, tour: true);
}

// ── Sheet ────────────────────────────────────────────────────────────────────

class _AppInfoSheet extends StatefulWidget {
  final int initialTab;
  final bool canStartWriterTour;

  const _AppInfoSheet({
    required this.initialTab,
    required this.canStartWriterTour,
  });

  @override
  State<_AppInfoSheet> createState() => _AppInfoSheetState();
}

class _AppInfoSheetState extends State<_AppInfoSheet>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(
      length: 4,
      vsync: this,
      initialIndex: widget.initialTab,
    );
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final height = MediaQuery.sizeOf(context).height * 0.88;
    return Container(
      height: height,
      decoration: BoxDecoration(
        color: StudioPalette.of(context).surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.1),
          width: 0.5,
        ),
      ),
      child: Column(
        children: [
          _DragHandle(),
          _Header(onClose: () => Navigator.of(context).pop()),
          const SizedBox(height: 4),
          _TabBar(controller: _tabController),
          Expanded(
            child: TabBarView(
              controller: _tabController,
              children: [
                const _FretboardInfoTab(),
                const _PianoInfoTab(),
                const _PianoRollInfoTab(),
                _WriterInfoTab(
                  onStartTour: widget.canStartWriterTour
                      ? () => Navigator.of(context).pop(true)
                      : null,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ── Sub-widgets ──────────────────────────────────────────────────────────────

class _DragHandle extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 10, bottom: 4),
      child: Container(
        width: 40,
        height: 4,
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.2),
          borderRadius: BorderRadius.circular(2),
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  final VoidCallback onClose;

  const _Header({required this.onClose});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 10, 16, 0),
      child: Row(
        children: [
          Icon(
            Icons.help_outline_rounded,
            color: StudioPalette.of(context).sky,
            size: 20,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Gestures & Features',
              style: TextStyle(
                color: StudioPalette.of(context).textPrimary,
                fontSize: 18,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          IconButton(
            tooltip: 'Close',
            onPressed: onClose,
            icon: Icon(
              Icons.close_rounded,
              color: StudioPalette.of(context).textSecondary,
              size: 22,
            ),
          ),
        ],
      ),
    );
  }
}

class _TabBar extends StatelessWidget {
  final TabController controller;

  const _TabBar({required this.controller});

  @override
  Widget build(BuildContext context) {
    // Four names do not fit side by side on a phone, or with large text.
    final roomy =
        MediaQuery.sizeOf(context).width >=
        480 * MediaQuery.textScalerOf(context).scale(1);
    return TabBar(
      controller: controller,
      isScrollable: !roomy,
      tabAlignment: roomy ? null : TabAlignment.center,
      indicatorColor: StudioPalette.of(context).sky,
      indicatorWeight: 2,
      labelColor: StudioPalette.of(context).sky,
      unselectedLabelColor: StudioPalette.of(context).textMuted,
      labelStyle: TextStyle(
        fontFamily: StudioPalette.of(context).fontFamily,
        fontSize: 13,
        fontWeight: FontWeight.w700,
      ),
      unselectedLabelStyle: TextStyle(
        fontFamily: StudioPalette.of(context).fontFamily,
        fontSize: 13,
        fontWeight: FontWeight.w500,
      ),
      dividerColor: (StudioPalette.of(context).isStudio
          ? StudioPalette.of(context).glassBg
          : Colors.white.withValues(alpha: 0.08)),
      tabs: const [
        Tab(text: 'Fretboard'),
        Tab(text: 'Piano'),
        Tab(text: 'Piano Roll'),
        Tab(text: 'Writer'),
      ],
    );
  }
}

// ── Tab content ──────────────────────────────────────────────────────────────

class _FretboardInfoTab extends StatelessWidget {
  const _FretboardInfoTab();

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      children: [
        _Section(
          icon: Icons.dashboard_outlined,
          title: 'Studio workspace',
          color: StudioPalette.of(context).emerald,
          entries: [
            _Entry(
              icon: Icons.tune_rounded,
              label: 'Notes, Voicings & Setup',
              desc:
                  'The inspector keeps note detection under Notes, chord shapes '
                  'under Voicings, and guitar tuning, capo, and display controls '
                  'under Setup. Tools scroll independently while the instrument stays visible; '
                  'tabs and collapse preserve picker state.',
              color: StudioPalette.of(context).emerald,
            ),
            _Entry(
              icon: Icons.music_note_rounded,
              label: 'Guitar sound & strum',
              desc:
                  'Choose Clean or Distorted electric sound below the fretboard. '
                  'Down/up strum buttons play the selected strings in order. '
                  'Select one position per string to strum; unselected strings '
                  'stay silent. Sound is remembered on this device, and new '
                  'guitar tracks in Writer start with it.',
              color: StudioPalette.of(context).emerald,
            ),
            _Entry(
              icon: Icons.bookmarks_outlined,
              label: 'Save idea, Library & Add to Writer',
              desc:
                  'Save idea keeps the current selection under a name and a folder. '
                  'Library finds, plays and organises what you saved. Add to '
                  'Writer puts a chord on the next free bar of your song, and '
                  'you stay here to add another. It needs Chord mode with one '
                  'note per string; Free-mode ideas can still be saved.',
              color: StudioPalette.of(context).emerald,
            ),
          ],
        ),
        SizedBox(height: 16),
        _Section(
          icon: Icons.touch_app_outlined,
          title: 'Gestures',
          color: StudioPalette.of(context).sky,
          entries: [
            _Entry(
              icon: Icons.touch_app,
              label: 'Tap a fret cell',
              desc:
                  'Selects or deselects the note at that string and fret. In Chord '
                  'mode, only one note per string is allowed at a time.',
              color: StudioPalette.of(context).sky,
            ),
          ],
        ),
        SizedBox(height: 16),
        _Section(
          icon: Icons.layers_outlined,
          title: 'Input & View Modes',
          color: StudioPalette.of(context).violet,
          entries: [
            _Entry(
              icon: Icons.toggle_on_outlined,
              label: 'Free mode',
              desc: 'Select any note on any string, no restrictions.',
              color: StudioPalette.of(context).violet,
            ),
            _Entry(
              icon: Icons.music_note,
              label: 'Chord mode',
              desc:
                  'Enforces one note per string, matching standard guitar voicing '
                  'rules.',
              color: StudioPalette.of(context).violet,
            ),
            _Entry(
              icon: Icons.grid_on,
              label: 'Full view',
              desc: 'Shows all note labels in both Free and Chord input modes.',
              color: StudioPalette.of(context).violet,
            ),
            _Entry(
              icon: Icons.visibility_outlined,
              label: 'Solo view',
              desc: 'Shows only selected note labels; the instrument stays playable.',
              color: StudioPalette.of(context).violet,
            ),
          ],
        ),
        SizedBox(height: 16),
        _Section(
          icon: Icons.build_outlined,
          title: 'Panels & Tools',
          color: StudioPalette.of(context).orange,
          entries: [
            _Entry(
              icon: Icons.tune,
              label: 'Tuning',
              desc:
                  'Choose from 10 presets: Standard, Drop D, Open G, Open D, Open '
                  'E, DADGAD, Half-step Down, Full-step Down, Open A, Open C.',
              color: StudioPalette.of(context).orange,
            ),
            _Entry(
              icon: Icons.compress,
              label: 'Capo',
              desc:
                  'Set capo position from fret 0 (no capo) to fret 11. All '
                  'open-string pitches are shifted up accordingly.',
              color: StudioPalette.of(context).orange,
            ),
            _Entry(
              icon: Icons.grid_view_outlined,
              label: 'Voicings',
              desc:
                  'From notes finds shapes containing all selected pitch classes. '
                  'By chord browses an independent root and quality. Swipe diagrams '
                  'horizontally and tap to apply without changing the query. '
                  'Use current notes refreshes the filter; manual edits refresh it automatically.',
              color: StudioPalette.of(context).orange,
            ),
            _Entry(
              icon: Icons.stacked_line_chart,
              label: 'Scale',
              desc:
                  'Highlights scale tones across every string. The root has a '
                  'distinct semantic accent; its hue follows the selected theme.',
              color: StudioPalette.of(context).orange,
            ),
            _Entry(
              icon: Icons.search,
              label: 'Detection',
              desc: 'Detection now uses the exact selected notes, so inversions such as C/E and friendlier spellings such as Bb or Eb can appear on the result chips.',
              color: StudioPalette.of(context).orange,
            ),
            _Entry(
              icon: Icons.library_music_outlined,
              label: 'Library',
              desc:
                  'Tap a save to hear it, then Load it. Search by name, chord or '
                  'note. Organise, the folder button, moves, renames, reorders '
                  'and deletes. Save this idea adds the current voicing.',
              color: StudioPalette.of(context).orange,
            ),
          ],
        ),
      ],
    );
  }
}

class _PianoInfoTab extends StatelessWidget {
  const _PianoInfoTab();

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      children: [
        _Section(
          icon: Icons.dashboard_outlined,
          title: 'Studio workspace',
          color: StudioPalette.of(context).emerald,
          entries: [
            _Entry(
              icon: Icons.tune_rounded,
              label: 'Notes, Voicings & Setup',
              desc:
                  'The inspector keeps selected-note detection under Notes, '
                  'horizontal voicing search under Voicings, and keyboard range '
                  'and display controls under Setup. Tools scroll independently '
                  'while the keyboard stays visible.',
              color: StudioPalette.of(context).emerald,
            ),
            _Entry(
              icon: Icons.bookmarks_outlined,
              label: 'Save idea, Library & Add to Writer',
              desc:
                  'Save idea keeps the current selection under a name and a folder. '
                  'Library finds, plays and organises what you saved. Add to '
                  'Writer puts the notes on the next free bar of your song, '
                  'whether or not they form a recognized chord, and you stay '
                  'here to add more.',
              color: StudioPalette.of(context).emerald,
            ),
          ],
        ),
        SizedBox(height: 16),
        _Section(
          icon: Icons.touch_app_outlined,
          title: 'Gestures',
          color: StudioPalette.of(context).sky,
          entries: [
            _Entry(
              icon: Icons.touch_app,
              label: 'Tap a key',
              desc: 'Selects or deselects that piano key.',
              color: StudioPalette.of(context).sky,
            ),
            _Entry(
              icon: Icons.swipe_outlined,
              label: 'Pan / drag along the keyboard',
              desc:
                  'Scrolls the keyboard horizontally. Most useful on 61-key and '
                  '88-key layouts where the keyboard exceeds the screen width.',
              color: StudioPalette.of(context).sky,
            ),
          ],
        ),
        SizedBox(height: 16),
        _Section(
          icon: Icons.build_outlined,
          title: 'Panels & Tools',
          color: StudioPalette.of(context).violet,
          entries: [
            _Entry(
              icon: Icons.piano_outlined,
              label: 'Range selector',
              desc:
                  'Switch between 49-key (C3–C7), 61-key (C2–C7), and 88-key '
                  '(A0–C8) keyboard layouts.',
              color: StudioPalette.of(context).violet,
            ),
            _Entry(
              icon: Icons.grid_view_outlined,
              label: 'Voicings',
              desc:
                  'From notes requires all selected pitch classes. By chord browses '
                  'a root and quality across available registers and inversions. '
                  'Swipe horizontally and tap to apply exact MIDI keys without '
                  'changing the query. Use current notes refreshes it explicitly.',
              color: StudioPalette.of(context).violet,
            ),
            _Entry(
              icon: Icons.stacked_line_chart,
              label: 'Scale picker',
              desc:
                  'Highlights scale tones across the keyboard. The root has a '
                  'distinct semantic accent; its hue follows the selected theme.',
              color: StudioPalette.of(context).violet,
            ),
            _Entry(
              icon: Icons.search,
              label: 'Detection',
              desc: 'Detection now uses the exact selected notes, so inversions such as C/E and friendlier spellings such as Bb or Eb can appear on the result chips.',
              color: StudioPalette.of(context).violet,
            ),
            _Entry(
              icon: Icons.library_music_outlined,
              label: 'Library',
              desc:
                  'Tap a save to hear it, then Load it. Search by name, chord or '
                  'note. Organise, the folder button, moves, renames, reorders '
                  'and deletes. Save this idea adds the current voicing.',
              color: StudioPalette.of(context).violet,
            ),
          ],
        ),
        SizedBox(height: 16),
        _Section(
          icon: Icons.info_outline_rounded,
          title: 'Behaviour Notes',
          color: StudioPalette.of(context).teal,
          entries: [
            _Entry(
              icon: Icons.warning_amber_outlined,
              label: 'Out-of-key alert',
              desc:
                  'Adding a note outside the highlighted scale shows a confirmation '
                  'dialog. You can permanently disable it in Settings.',
              color: StudioPalette.of(context).teal,
            ),
            _Entry(
              icon: Icons.palette_outlined,
              label: 'Colour coding',
              desc:
                  'Selection, scale, chord, and root notes use distinct semantic '
                  'colors. Their hues follow the selected theme; piano keys keep '
                  'their white/black identity.',
              color: StudioPalette.of(context).teal,
            ),
          ],
        ),
      ],
    );
  }
}

class _PianoRollInfoTab extends StatelessWidget {
  const _PianoRollInfoTab();

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      children: [
        // ── Studio Layout ───────────────────────────────────────────────
        _Section(
          icon: Icons.dashboard_outlined,
          title: 'Studio layout',
          color: StudioPalette.of(context).emerald,
          entries: [
            _Entry(
              icon: Icons.smartphone_outlined,
              label: 'Compact and short screens',
              desc:
                  'The timeline stays primary beneath the project context, '
                  'transport, and five editing tools. The Stack Builder and '
                  'Selection inspector sits below the grid; short screens keep '
                  'its contents and utility actions reachable by scrolling.',
              color: StudioPalette.of(context).emerald,
            ),
            _Entry(
              icon: Icons.tablet_android_outlined,
              label: 'Wide screens',
              desc:
                  'The grid remains the main surface beside a contextual '
                  'inspector for Stack Builder and Selection. Transport and '
                  'utility actions remain available alongside the editor.',
              color: StudioPalette.of(context).emerald,
            ),
          ],
        ),
        SizedBox(height: 16),
        // ── Web Support ─────────────────────────────────────────────────
        _Section(
          icon: Icons.web_outlined,
          title: 'Web Support',
          color: StudioPalette.of(context).orange,
          entries: [
            _Entry(
              icon: Icons.check_circle_outline,
              label: 'Fully supported on web',
              desc:
                  'Editor grid, playback, stack builder, Library, detection, '
                  'scale highlighting, keyboard shortcuts, and Ctrl/Alt + wheel '
                  'zoom all work in the browser.',
              color: StudioPalette.of(context).orange,
            ),
            _Entry(
              icon: Icons.mic_outlined,
              label: 'Hum recorder',
              desc:
                  'Records in the browser too, once you allow the microphone.',
              color: StudioPalette.of(context).orange,
            ),
          ],
        ),
        SizedBox(height: 16),
        // ── Gestures ────────────────────────────────────────────────────
        _Section(
          icon: Icons.touch_app_outlined,
          title: 'Gestures',
          color: StudioPalette.of(context).sky,
          entries: [
            _Entry(
              icon: Icons.select_all_rounded,
              label: 'Select tool',
              desc:
                  'Switch to Select, then drag a box across the grid to select any notes '
                  'the box touches. Use Draw afterward to move or resize the selected group.',
              color: StudioPalette.of(context).sky,
            ),
            _Entry(
              icon: Icons.touch_app,
              label: 'Tap an empty cell',
              desc:
                  'Adds a new note of 1 tick (1/16th note) at that pitch and '
                  'beat position.',
              color: StudioPalette.of(context).sky,
            ),
            _Entry(
              icon: Icons.touch_app_outlined,
              label: 'Double-tap an empty cell',
              desc:
                  'Inserts a note at the current snap duration (e.g. 1/4 note). '
                  'Uses the active snap value from the toolbar.',
              color: StudioPalette.of(context).sky,
            ),
            _Entry(
              icon: Icons.view_column_outlined,
              label: 'Selected column vs selected notes',
              desc:
                  'The selected column is a timeline position used for detection '
                  'and playback start. Selected notes are the notes you are '
                  'actively editing. They are related, but separate.',
              color: StudioPalette.of(context).sky,
            ),
            _Entry(
              icon: Icons.mouse_outlined,
              label: 'Tap an existing note',
              desc:
                  'Solo-selects that note (replaces the current note selection). '
                  'Also previews that pitch. Use double-tap to add or remove '
                  'that note from a multi-selection.',
              color: StudioPalette.of(context).sky,
            ),
            _Entry(
              icon: Icons.playlist_add_check_circle_outlined,
              label: 'Select notes at current column',
              desc:
                  'Use Select column in the Selection area or its compact action '
                  'icon to select all notes active at the current column tick.',
              color: StudioPalette.of(context).sky,
            ),
            _Entry(
              icon: Icons.open_with_outlined,
              label: 'Drag selected note(s)',
              desc:
                  'Drags the selected note group together. Horizontal drag snaps '
                  'to the nearest beat '
                  '(quarter note in 4/4, eighth note in 4/8). Vertical drag '
                  'shifts pitch one semitone per row.',
              color: StudioPalette.of(context).sky,
            ),
            _Entry(
              icon: Icons.swap_horiz_outlined,
              label: 'Drag right edge of a note',
              desc:
                  'Resizes note duration. If the note is selected, the current '
                  'multi-selection resizes together. Minimum duration is one '
                  '1/16th note (1 tick). The resize handle is the rightmost 16 px '
                  'of the note.',
              color: StudioPalette.of(context).sky,
            ),
            _Entry(
              icon: Icons.timer_outlined,
              label: 'Long press a note (500 ms)',
              desc: 'Deletes the note immediately.',
              color: StudioPalette.of(context).sky,
            ),
            _Entry(
              icon: Icons.straighten_outlined,
              label: 'Tap the ruler',
              desc:
                  'Sets the detection column. The detection panel then shows all '
                  'active notes, chords, and scales at that beat.',
              color: StudioPalette.of(context).sky,
            ),
            _Entry(
              icon: Icons.drag_handle_outlined,
              label: 'Drag the ruler (scrub)',
              desc:
                  'Drag horizontally across the ruler to scrub the selected '
                  'column continuously. The detection panel updates in real '
                  'time as you drag. Ideal for scanning a timeline.',
              color: StudioPalette.of(context).sky,
            ),
            _Entry(
              icon: Icons.pinch_outlined,
              label: 'Pinch with two fingers',
              desc:
                  'Zoom: horizontal spread scales cell width (10–80 px); vertical '
                  'spread scales row height (10–40 px).',
              color: StudioPalette.of(context).sky,
            ),
            _Entry(
              icon: Icons.pan_tool_alt_outlined,
              label: 'Single-finger drag on empty area',
              desc: 'Scrolls the grid both horizontally and vertically.',
              color: StudioPalette.of(context).sky,
            ),
            _Entry(
              icon: Icons.content_cut_outlined,
              label: 'Split tool',
              desc:
                  'Tap a note to split at the tapped position. If that note is '
                  'selected, the current multi-selection splits at the same tick. '
                  'Long‑press still deletes in Split mode. Choose Split from the '
                  'five editing tools.',
              color: StudioPalette.of(context).sky,
            ),
            _Entry(
              icon: Icons.view_column_outlined,
              label: 'Select column',
              desc:
                  'Secondary shortcut: tap or drag the ruler to select all notes active '
                  'at the current column tick. Use Select tool for area‑based multi‑selection.',
              color: StudioPalette.of(context).sky,
            ),
          ],
        ),
        SizedBox(height: 16),
        // ── Keyboard Shortcuts ──────────────────────────────────────────
        _Section(
          icon: Icons.keyboard_outlined,
          title: 'Keyboard Shortcuts (desktop/web)',
          color: StudioPalette.of(context).teal,
          entries: [
            _Entry(
              icon: Icons.space_bar_outlined,
              label: 'Space',
              desc: 'Start or stop playback.',
              color: StudioPalette.of(context).teal,
            ),
            _Entry(
              icon: Icons.backspace_outlined,
              label: 'Delete / Backspace',
              desc:
                  'Delete all currently selected notes (same as the UI delete '
                  'selection action).',
              color: StudioPalette.of(context).teal,
            ),
            _Entry(
              icon: Icons.zoom_in_outlined,
              label: 'Ctrl / Cmd + scroll wheel',
              desc: 'Horizontal zoom — scales cell width (10–80 px range).',
              color: StudioPalette.of(context).teal,
            ),
            _Entry(
              icon: Icons.zoom_out_map_outlined,
              label: 'Alt / Option + scroll wheel',
              desc: 'Vertical zoom — scales row height (10–40 px range).',
              color: StudioPalette.of(context).teal,
            ),
          ],
        ),
        SizedBox(height: 16),
        // ── Toolbar & Controls ──────────────────────────────────────────
        _Section(
          icon: Icons.build_outlined,
          title: 'Toolbar Controls',
          color: StudioPalette.of(context).orange,
          entries: [
            _Entry(
              icon: Icons.speed_outlined,
              label: 'Tempo',
              desc: 'Set BPM with − and + steppers. Range: 20–300 BPM.',
              color: StudioPalette.of(context).orange,
            ),
            _Entry(
              icon: Icons.brush_outlined,
              label: 'Five tools & Snap',
              desc:
                  'Draw adds, moves, and resizes notes; Select makes a note-group '
                  'marquee; Split cuts notes; Paint adds notes while brushing; '
                  'Delete removes notes while brushing. Snap, beside the tools, '
                  'goes from 1 to 32 ticks.',
              color: StudioPalette.of(context).orange,
            ),
            _Entry(
              icon: Icons.article_outlined,
              label: 'Add to Writer',
              desc:
                  'Puts the whole phrase, up to 32 bars, on the first free bars '
                  'of a Notes track of your song. The Roll stays as it is. '
                  'Saves in the Library have it too.',
              color: StudioPalette.of(context).orange,
            ),
            _Entry(
              icon: Icons.calendar_view_week_outlined,
              label: 'Measures',
              desc:
                  'Expand or shrink the timeline. Notes beyond the new end tick '
                  'are automatically removed.',
              color: StudioPalette.of(context).orange,
            ),
            _Entry(
              icon: Icons.access_time_outlined,
              label: 'Time signature',
              desc:
                  'Choose 4/4, 3/4, 6/8, and more. Affects beat snapping granularity '
                  'and ruler markers.',
              color: StudioPalette.of(context).orange,
            ),
            _Entry(
              icon: Icons.key_outlined,
              label: 'Key',
              desc:
                  'Sets the reference key for the detection panel (optional). '
                  'Accepts major or minor keys.',
              color: StudioPalette.of(context).orange,
            ),
            _Entry(
              icon: Icons.keyboard_arrow_up_rounded,
              label: 'Pitch window (▲ / ▼)',
              desc:
                  'Shifts the visible MIDI range up or down by 12 semitones '
                  '(one octave) per tap. Also shows current C3–C6 range.',
              color: StudioPalette.of(context).orange,
            ),
            _Entry(
              icon: Icons.play_arrow_rounded,
              label: 'Playback',
              desc:
                  'Tap Play to hear the roll from the selected column through '
                  'the end of the timeline. Tap Stop to cancel. Playback is '
                  'disabled while humming is active. Also triggered by Space key.',
              color: StudioPalette.of(context).orange,
            ),
            _Entry(
              icon: Icons.delete_sweep_outlined,
              label: 'Clear',
              desc: 'Removes all notes from the entire timeline.',
              color: StudioPalette.of(context).orange,
            ),
          ],
        ),
        SizedBox(height: 16),
        // ── Panels ──────────────────────────────────────────────────────
        _Section(
          icon: Icons.layers_outlined,
          title: 'Panels',
          color: StudioPalette.of(context).violet,
          entries: [
            _Entry(
              icon: Icons.content_paste_rounded,
              label: 'Quick',
              desc:
                  'Copies selected notes to the selected column. With no notes '
                  'selected, it repeats the last added stack at the selected column.',
              color: StudioPalette.of(context).violet,
            ),
            _Entry(
              icon: Icons.layers_outlined,
              label: 'Stack Builder',
              desc:
                  'Build a chord stack from root, quality, inversion, and duration, '
                  'or edit individual notes with the advanced controls. Custom '
                  'voicings can contain up to 10 notes; exact duplicate notes are '
                  'rejected. Add Stack places the result at the current column.',
              color: StudioPalette.of(context).violet,
            ),
            _Entry(
              icon: Icons.stacked_line_chart_outlined,
              label: 'Scale picker',
              desc:
                  'Highlight scale tones (major, minor, pentatonic, blues, '
                  'chromatic) across the grid. Applying a scale checks '
                  'existing notes first, then blocks new notes, stack inserts, '
                  'and pitch moves that would fall outside the active scale. '
                  'Clear the scale pill with × to return to chromatic entry.',
              color: StudioPalette.of(context).violet,
            ),
            _Entry(
              icon: Icons.library_add_outlined,
              label: 'Add from Library',
              desc:
                  'Pick a chord saved on Fretboard or Piano, in any project, and '
                  'stack its notes at the current column. Exact MIDI keeps the '
                  'octaves; Pitch Class moves the notes into the visible range.',
              color: StudioPalette.of(context).violet,
            ),
            _Entry(
              icon: Icons.library_music_outlined,
              label: 'Library',
              desc:
                  'Save this phrase keeps the whole roll (notes, tempo, time '
                  'signature, pitch range, selection, snap, scale highlight and '
                  'sound). Tap a phrase to hear it, then Load it. Organise, the '
                  'folder button, moves, renames, reorders and deletes.',
              color: StudioPalette.of(context).violet,
            ),
            _Entry(
              icon: Icons.tune_rounded,
              label: 'Roll setup',
              desc:
                  'Metronome, the same switch as in Settings and in the Writer '
                  'menu, and the sound this roll plays with.',
              color: StudioPalette.of(context).violet,
            ),
            _Entry(
              icon: Icons.mic_outlined,
              label: 'Hum recorder',
              desc:
                  'Capture humming and convert its pitches into notes on the '
                  'timeline. This is not an audio-track or MIDI-file recorder. '
                  'Includes a pitch sensitivity setting (Strict / Balanced / '
                  'Forgiving) and a "Jump to latest" button.',
              color: StudioPalette.of(context).violet,
            ),
            _Entry(
              icon: Icons.search,
              label: 'Detection panel',
              desc:
                  'Shows note chips, matching chords (up to 8), and matching '
                  'scales (up to 8) for all notes active at the selected column. '
                  'Uses shared exact‑note detection APIs from note_utils.dart. '
                  'Tap × on a chip to delete that note.',
              color: StudioPalette.of(context).violet,
            ),
          ],
        ),
        SizedBox(height: 16),
        // ── Timeline Math ───────────────────────────────────────────────
        _Section(
          icon: Icons.calculate_outlined,
          title: 'Timeline Math',
          color: StudioPalette.of(context).teal,
          entries: [
            _Entry(
              icon: Icons.calculate_outlined,
              label: '1 tick = 1/16th note',
              desc:
                  '4 ticks = 1 quarter note · 1 measure (4/4) = 16 ticks · total '
                  'ticks = ticksPerMeasure × totalMeasures.',
              color: StudioPalette.of(context).teal,
            ),
            _Entry(
              icon: Icons.music_note,
              label: 'Beat snapping',
              desc:
                  'Dragged notes snap to the nearest quarter-note tick in 4/4 time '
                  'and to the nearest eighth-note tick in 4/8 time. Active snap '
                  'preset (1t–32t) also controls double‑tap insertion length.',
              color: StudioPalette.of(context).teal,
            ),
          ],
        ),
        SizedBox(height: 8),
      ],
    );
  }
}

class _WriterInfoTab extends StatelessWidget {
  const _WriterInfoTab({required this.onStartTour});

  /// Null while the Writer cannot show its tour.
  final VoidCallback? onStartTour;

  @override
  Widget build(BuildContext context) {
    final palette = StudioPalette.of(context);
    return ListView(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      children: [
        Text(
          'The Writer puts chords, notes, drums and audio in order, section by '
          'section. The tour points at each part on the screen.',
          style: TextStyle(
            color: palette.textSecondary,
            fontSize: 14,
            height: 1.4,
          ),
        ),
        const SizedBox(height: 12),
        FilledButton.icon(
          key: const Key('helpStartWriterTour'),
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(46)),
          onPressed: onStartTour,
          icon: const Icon(Icons.play_arrow_rounded, size: 20),
          label: const Text('Start the Writer tour'),
        ),
        if (onStartTour == null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              'Close the note editor first.',
              style: TextStyle(color: palette.textMuted, fontSize: 13),
            ),
          ),
        const SizedBox(height: 16),
        _Section(
          icon: Icons.dashboard_outlined,
          title: 'The song',
          color: palette.emerald,
          entries: [
            _Entry(
              icon: Icons.article_outlined,
              label: 'Project and versions',
              desc:
                  'The title is the project: tap it to open another one, start a '
                  'new one or import a song. Draft, Saved or Edited, beside it, '
                  'opens the versions.',
              color: palette.emerald,
            ),
            _Entry(
              icon: Icons.view_agenda_outlined,
              label: 'Sections',
              desc:
                  'Tap a section\'s name to fold it. Its ••• plays, renames, '
                  'moves, splits, merges or deletes it.',
              color: palette.emerald,
            ),
            _Entry(
              icon: Icons.add_rounded,
              label: 'Tracks',
              desc:
                  '+ Add track, at the foot of a section, adds chords, notes, '
                  'drums or audio. A track\'s ••• has its sound, mute, mixer, '
                  'rhythm and order. Mixer in the Writer\'s own ••• sets a '
                  'track in the whole song.',
              color: palette.emerald,
            ),
            _Entry(
              icon: Icons.touch_app_outlined,
              label: 'Bars',
              desc:
                  'Tap an empty bar to add a chord or a pattern. Tap a full one '
                  'to change it.',
              color: palette.emerald,
            ),
          ],
        ),
        const SizedBox(height: 16),
        _Section(
          icon: Icons.play_circle_outline,
          title: 'Playing',
          color: palette.violet,
          entries: [
            _Entry(
              icon: Icons.play_arrow_rounded,
              label: 'Play, tempo and key',
              desc:
                  'Tap the BPM to change the tempo; the time signature and the '
                  'key open Project settings.',
              color: palette.violet,
            ),
            _Entry(
              icon: Icons.queue_music_rounded,
              label: 'Play along',
              desc:
                  'Follows a track on your instrument while the song plays, with '
                  'count-in, slower tempo and loop.',
              color: palette.violet,
            ),
          ],
        ),
      ],
    );
  }
}

// ── Reusable Section & Entry ─────────────────────────────────────────────────

class _Section extends StatelessWidget {
  final IconData icon;
  final String title;
  final Color color;
  final List<_Entry> entries;

  const _Section({
    required this.icon,
    required this.title,
    required this.color,
    required this.entries,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(icon, size: 13, color: color),
            const SizedBox(width: 6),
            Text(
              title.toUpperCase(),
              style: TextStyle(
                color: color,
                fontSize: 11,
                fontWeight: FontWeight.w800,
                letterSpacing: 1.0,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Container(
          decoration: BoxDecoration(
            color: (StudioPalette.of(context).isStudio
                ? StudioPalette.of(context).glassBg
                : Colors.white.withValues(alpha: 0.03)),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: (StudioPalette.of(context).isStudio
                  ? StudioPalette.of(context).glassBg
                  : Colors.white.withValues(alpha: 0.07)),
              width: 0.5,
            ),
          ),
          child: Column(
            children: [
              for (var i = 0; i < entries.length; i++) ...[
                entries[i],
                if (i < entries.length - 1)
                  Divider(
                    height: 1,
                    thickness: 0.5,
                    color: (StudioPalette.of(context).isStudio
                        ? StudioPalette.of(context).glassBg
                        : Colors.white.withValues(alpha: 0.05)),
                    indent: 56,
                    endIndent: 14,
                  ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _Entry extends StatelessWidget {
  final IconData icon;
  final String label;
  final String desc;
  final Color color;

  const _Entry({
    required this.icon,
    required this.label,
    required this.desc,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 30,
            height: 30,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(icon, size: 15, color: color),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    color: StudioPalette.of(context).textSecondary,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  desc,
                  style: TextStyle(
                    color: StudioPalette.of(context).textMuted,
                    fontSize: 12,
                    height: 1.45,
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
