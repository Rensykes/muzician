# Fretboard

The Studio Fretboard is a playable six-string workbench for exploring notes,
loading voicings and saving ideas. It uses the native `GuitarFretboard`
`CustomPainter`, with native fret geometry and horizontal scrolling.
The default is Standard tuning, 24 frets, capo off and Free input mode.

## Workspace

Project context has its own row above the full Fretboard title. The **?** action
(**Fretboard help**) opens shared help. Compact **Free/Chord** and **Full/Solo**
menus sit together above the board, in every layout including short landscape.
Each menu explains its choices and retains a minimum 44px touch target. Tuning
and capo are in the **Setup** tab.

One compact selection row below the instrument shows the detected
chord or selected-note count with its notes, **Save idea** and **Add to
Writer**. The row explains why Free or invalid shapes cannot enter Writer and
preserves recognized versus exact-note handoff; tap the chord for the exact MIDI
notes. Selection actions stay in this single location across Notes, Voicings
and Setup, including when the inspector is collapsed. **Save idea** asks for a
name and a folder and saves there, without opening the Library. **Add to
Writer** opens one sheet and leaves you on the Fretboard
([songwriter.md](songwriter.md#fretboard-and-piano-handoff)).

**Library** opens the project's saves: tap a card to hear it, then **Load** or
**Add to Writer**; search by name, chord or note; the folder button organises
them ([save_system.md](save_system.md)). It also holds linked-Save updates.
**Scale** opens the shared scale picker. While a scale or project key
is applied the button is outlined and tinted, its name is in the header and in
the button's accessible label, and an off-key chord turns it to the warning
colour and icon.

The inline inspector defaults to **Voicings**. Notes / Voicings / Setup tabs
and the Scale / Library footer remain reachable while its content scrolls.
Collapsing and reopening preserves the selection and each mounted panel's state.
Compact portrait keeps the playable surface above a bounded inspector; wide
layouts under 640px body height put the inspector beside the instrument, while
wide layouts with at least 640px body height dock it below a full-width scaled
canvas (three columns at 1100px or wider). In short landscape (a phone held
sideways: wider than tall, under 500px high, at least 600px wide) the board
takes the full width and the inspector is a side panel, closed by default, that
the **Inspector** button in the header opens and closes; the panel has no second
collapse control, and its tab, scroll positions and the board scroll survive
rotation. Scrolling
the inspector does not scroll the instrument out of view. Very short portrait
layouts use a single-row header and keep the complete 212px canvas pinned. Audition controls, the selection row and a bounded
inspector scroll together below it, preserving all six strings and usable
controls at enlarged text sizes.

| Tab | Controls |
| --- | --- |
| Notes | Selected pitch classes, chord detection, compatible scales and Clear |
| Voicings | From notes / By chord / Shapes search and a horizontal native-diagram carousel |
| Setup | Tuning and capo; Clear all selections remains a secondary action |

### Voicing search

- **From notes** captures the selected pitch classes. Each candidate contains
  every captured note, but may add chord tones. C + E can therefore suggest C,
  Cmaj7, Am and Fmaj7 when realizations fit the instrument. Octave, bass and
  position are not fixed by this filter. When a scale is active, every candidate
  chord tone must belong to it. The project key takes precedence over a local
  scale; without either, the search uses the full chord catalogue. Setting,
  changing or clearing the scale refreshes results without changing the query
  or selected notes. A query containing an outside note returns no suggestions.
- **By chord** chooses a root and quality independently of the captured notes,
  showing available generated realizations within the current instrument bounds.
- Compatible chords are interleaved so hundreds of shapes for one chord do not
  hide the other completions. Both modes retain their criteria when switching. Manual instrument edits
  refresh the note query. The refresh action, **Use current notes**, explicitly recaptures the
  selection after applying a result.
- Tap a card to apply its native notes. **Applied** identifies that result;
  applying does not rewrite search criteria, change result order or reset the
  horizontal carousel. Explicit **By chord** choices retain key-conflict
  confirmation before applying.
- **Shapes** lists the moveable shapes for the chosen chord type, from a
  curated library covering every chord type: E, A, D, C and G shapes,
  compact shapes and power chords. Each card names the shape and its root
  string and labels every dot with its chord degree (R, ♭3, 3, 5, ♭7, 9…).
  Cards show each shape at its lowest position for the chosen root; a shape
  that cannot fit the tuning, capo or fret range is left out. Tapping a card
  places it on the board.
- The ◀ ▶ buttons on the line above the cards slide the placed shape one fret
  down or up the neck. The chord root, the root selector and the line's
  label (`Cadd9 · C shape · fret 3`) follow; a button is disabled when the
  next fret would leave the board or put a note behind the nut or capo.
  Sliding is an explicit choice and keeps the project-key confirmation. A
  manual edit on the board ends the slide.
- Shapes are stored as intervals above the root string, so they slide to any
  root and adapt to other tunings: a retuned string moves its note to the fret
  that keeps the same interval (Drop D turns the E shape's low strings into a
  one-finger barre). A placement must fit the four-fret hand span. At the nut,
  the CAGED shapes are the open chords.
- Selecting a detected chord opens By chord in the existing inline picker,
  or keeps Shapes when it is open.
  Empty selection and no-result states explain what to change; the filter is
  never silently relaxed.

Generation uses every supported root/quality. Guitar results cover the configured
physical fret range, requiring every chord tone within a four-fret hand span
plus open/capo strings. Muted inner strings are allowed; results are generated
shapes, not finger-assignment guarantees. There is no arbitrary 24-result cap.

Guitar results are ordered most common first:

1. Placements of the moveable-shape library: open chords (shapes that ring an
   open or capo string) first, then each shape's lowest placement before its
   higher octave, then the more common shape families, then lower position.
2. Root in the bass, no muted inner string, playable with four fingers (a
   barre counts once when every string under it is fretted).
3. Other shapes playable with four fingers: inversions and inner mutes.
4. Shapes needing more than four fingers.

Within tiers 2–4, fuller shapes and lower positions come first. For C this puts
`x32010`, then the A shape at 3 and the E shape at 8, ahead of C/E with the
open low E. Cards are unchanged; only their order is. From notes interleaves
each chord's ordered list as before.

Notes Clear deselects notes; Setup Clear all stays in the workspace. Project-key
changes keep their existing confirmation flow. Root/quality controls adapt to
the inspector width, and cards continue to scroll horizontally at larger text
sizes. Scale and Library are outside the scrolling panel content.

The Studio canvas is 212px tall, with six native 28px string rows,
unchanged 66px fret spacing, and 36×28px note hit regions. These musical targets
remain smaller than named 44px controls; voicing diagrams provide an alternative
for entering complete chords. The renderer keeps its pointer scroll guard,
physical capo mapping and horizontal scrolling. Legacy/controlled hosts keep
their existing geometry.

Mint and Lime share this layout: the menus sit beside the title, and the notes,
**Save idea** and **Add to Writer** on one row. Sheets, diagrams and the native
canvas consume the inherited immutable palette and repaint when it changes.
Theme switching keeps the project, notes, focus, picker and committed state.
Unthemed legacy hosts retain the previous fixed Scale/Chord dock composition.

## Playing and settings

Only the primary mouse button plays or selects a fret. Right-click and
middle-click are ignored on web and desktop.

- **Sound:** Clean electric is the default; choose Distorted for a driven electric
  tone. The choice is remembered on this device. It is the same as **Default
  guitar sound** in Settings: new guitar tracks in Writer start with it, and the
  ones that say *app default* follow it. Tapping a fret auditions that pitch with the chosen
  tone and the existing note-volume setting.
- **Strum:** the down/up controls below the canvas sweep the selected strings in
  physical order, with staggered attacks. Unselected strings stay silent, equal
  pitches on different strings remain separate, and tuning/capo are respected.
  A selection with more than one position on a string must be simplified before
  strumming. A valid shape can be auditioned in Free or Chord mode, without chord
  recognition or changing its notes. The controls remain outside the inspector.
- **Free:** select multiple positions on a string. Ideas remain savable and
  loadable; changing to Chord does not silently remove duplicate positions.
- **Chord:** tapping a new fret replaces the selected position on that string;
  tapping it again deselects it. Writer requires a nonempty valid shape with
  at most one position per string.
- **Full/Solo:** Full labels every position in both Free and Chord input modes.
  Solo labels only selected positions; an empty selection shows no note bubbles.
  Pitch-class focus does not reveal additional labels in Solo. Strings and frets
  stay visible and playable in both views. Saved mode identifiers remain
  compatible with older Saves.
- **Frets:** new boards expose frets 0–24, with position markers through 24 and
  double markers at 12 and 24. Older Saves open on the complete 24-fret board
  while retaining their notes, tuning and capo. Stored Saves are not rewritten
  until explicitly saved again.
- **Tuning:** 26 presets grouped by structure. **Standard** keeps the standard
  intervals from E down to B; **Drop** lowers the bottom string (Drop D down to
  Drop A, plus Double Drop D); **Open** rings a chord on the open strings (D,
  Dm, E, G, Gm, A, C); **Alternate** holds DADGAD, FACGCE, DAEAC#E, CGDGBD, All
  Fourths and New Standard. Tuning choices use stored MIDI pitches; display
  spelling follows Sharps/Flats. The panel opens on the group of the current
  tuning and follows it when an import or a Save changes it.
- **Capo:** Off or physical frets 1–11. The capo scrolls into view and selected
  pitches transpose by the capo delta. Voicing loading uses physical frets;
  the renderer never applies capo offset twice.
- **Tap versus scroll:** the native pointer-down/up distance guard rejects
  note insertion during a drag. Tap audition and horizontal scrolling keep
  their existing behavior.

When a local scale is active, adding an outside note uses the existing
out-of-key dialog and optional persistent suppression. A real project uses
the project off-scale safeguard. Applying a scale with conflicting selected
notes asks before removing those notes.

## Project key and spelling

A selected project's tonic and scale/mode are canonical for Writer, Fretboard
and Piano. Setting, changing or clearing that key from Scale or a compatible
scale chip requires confirmation, including the first key on an unkeyed
project. Cancel retains the previous key. Confirming updates the shared key
without transposing selected notes; loading an instrument Save does not
replace it. Dump or no project keeps scale choices local. Tempo and meter are
available through the project context chip.

Settings → Prefer flat note names changes musical labels only, including
board notes, detection, roots, diatonic chords and scale labels. MIDI pitches,
custom Save names and exact Harmony labels stay literal and unchanged.

## Implementation

- `lib/main.dart`: instrument composition and existing setup/save builders.
- `lib/features/instrument_shared/instrument_screen.dart`: Studio composition,
  summary/actions and inspector; legacy fallback remains explicit.
- `lib/features/instrument_shared/shared_detection_panel.dart` and
  `shared_scale_picker.dart`: binding-driven detection/key controls.
- `lib/features/fretboard/fretboard.dart`: native board, pointer guard,
  one-shot scroll-to-fret and immutable painter palette.
- `chord_voicing_picker.dart` / `chord_diagram.dart`: search/application state
  and centered native mini-diagrams with balanced string-grid margins and
  optional chord-degree labels. Shared voicing rules and the common-first
  ordering live in `lib/schema/rules/instrument_voicing_search_rules.dart`;
  the moveable-shape library, placement and degree labels in
  `lib/schema/rules/moveable_shape_rules.dart`.
- `capo_control.dart`, `tuning_selector.dart`, `fretboard_save_panel.dart`:
  instrument settings and Library integration.
- `lib/models/fretboard.dart`, `lib/schema/rules/fretboard_rules.dart`,
  `lib/store/fretboard_store.dart`: immutable model, musical rules and state.

## Saves and Writer handoff

Saving a fretboard selection outside Writer stores an idea in the selected
project root, including its Free or Chord input mode. Loading restores that
mode. Free remains savable, loadable, and playable for exploration on the
instrument. Writer accepts only Chord mode with a nonempty valid selection
and at most one position per string; changing modes does not silently delete
duplicate-string notes. Free is excluded from Writer handoff, saved-source
reuse, linked editing, and playback. Free-to-melody conversion is outside this
phase.

In the Library, **Add to Writer** explicitly links that existing save, from any
folder of the project, to a selected Writer section and placement without
moving or copying it; its ID and folder stay unchanged as it becomes a
Harmony Save. Dump ideas stay in Dump. A fresh **Add to Writer**
creates a new named save, on the next free bar unless you choose another. Harmony
chord saves keep the symbolic Writer chord together with its native Fretboard
realization. **Exact notes** accepts valid Chord selections
even when the app recognizes no chord, preserving native positions and the
chosen name for Harmony Library reuse. Unknown Harmony offers **Change
chord** and native editing; theory actions wait for a symbolic chord
identity. Symbolic Harmony native edits must match its chord pitch classes
and normalize the pending-chord label. Exact Harmony native edits preserve
the name and update its notes without inventing a root or quality.

Editing a Writer chord on the instrument shows a strip above it, **Editing Am7
from Writer**, with **Update**, **Back to Writer** and **Stop editing** (✕).
Going back never clears the selection, and changes not yet written stay with
the strip. The Library offers the same update.

If a linked Save is used by multiple Writer blocks, updating it offers
**Update all placements** or **Save a copy to Library…**, which saves the edit
in the project and leaves Writer blocks unchanged.
Use **Change chord** › **From library** on a Writer block to apply that Save to one placement,
preserving its bar, duration, repeats, and lyrics. A Fretboard realization
that does not fit the valid tuning, capo, and fret range produces an actionable
settings error and does not change the chord or Save. Renaming a shared linked
Save changes its name for all placements.
