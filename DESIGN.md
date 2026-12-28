---
name: Muzician Studio
description: A touch-first songwriting workbench with interchangeable dark palettes.
register: product
default-theme: flowLime
status: implemented-refined
---

# Muzician — Studio design system

Chosen direction: Studio original, 18 October 2026. Implementation and review evidence are in [PROGRESS.md](docs/studio-redesign/PROGRESS.md); the four Studio workspaces and shared theme system are implemented. [PRODUCT.md](PRODUCT.md) governs music and persistence contracts.

Current instrument UX V2 implementation and runtime evidence: [delivery record](docs/instrument-ux-v2/PROGRESS.md).

## Scene and visual intent

A guitarist or pianist writes during rehearsal in moderate/dim light, holding an instrument and reaching for a phone or tablet. Use a dark neutral workbench, a large musical surface, restrained emphasis and explicit controls. Avoid a full DAW console, decorative glow, default glass effects, card-within-card layouts and gradients in text. The original Studio triptych and Roll concept were visual references during the October 2026 exploration; those mockups are kept outside this repository. Correct diagrams come from existing renderers, never from image pixels.

## Themes and semantic roles

Settings → Appearance exposes two palettes, Studio Flow · Lime (default) and Studio Flow · Mint. They share behavior, composition and typeface and differ only in colour. Missing and unknown preference values resolve to Lime; the retired `studio` and `studioMuzician` resolve to Mint. The app icon has one picture per palette (`assets/branding/`) and the splash is the Lime one on its own background, `#111112`; see [docs/app_icon.md](docs/app_icon.md). `StudioPalette.isStudio` is false only for `StudioPalette.legacy`, the look of hosts mounted without an app theme. No system/light mode in this phase. Shared components resolve the nearest inherited palette so a dialog is not silently restyled by a global mutable singleton.

Studio Flow · Mint uses petrol `#10191C` with mint `#81EAC7` and amber `#FFCB83`. Studio Flow · Lime uses black `#0E0E10` with lime `#E4FA67` and peach `#FFAC85`. Both use flat backgrounds. In Writer, the Guitar Pro preview stacks on compact screens and splits into overview and import details on wide screens. A note-only section shows its material before **+ Add track**. Compact practice opens full screen without rotation; the instrument preview in Explore is independent of the saved performance target.

Studio Flow composition, matched against the approved mockups:

- An applied scale is a state of the **Scale** control itself, on Fretboard, Piano and Piano Roll: root-note colour, tinted fill and outline, never colour alone; an off-key chord turns it to the warning colour with its icon.
- Drawers: one 16px side margin shared by title, chips, tabs and rows, 8px between pills, 36px pills inside 44px targets with centred labels.
- Playback: the playhead crosses every track, and what sounds now stands out by colour and size: notes and strum strokes take the playback colour, drum hits, already in that colour, turn to the primary text colour. Only the row under the playhead listens to the tick.
- Typeface: Outfit (bundled, OFL) for every label, including canvas text and buttons. Read it from `StudioPalette.fontFamily` wherever a painter or a button's own `textStyle` bypasses the theme.
- One main filled action per screen (**Add to Writer**, **Play along**, **Play**, **Create & open Writer**, **Update**); otherwise a fill only marks the active tool or segment, and menus stay neutral. Radius 10, flat cards without borders, hairline dividers between sections.
- Writer: project and version-status row, transport row, then sections with tracks drawn as real note and drum previews. Bars are numbered through the song, not per section.
- Fretboard and Piano: menus beside the title, board, then the chord symbol with its notes, Save idea and Add to Writer on one row, then the inspector. Unselected notes stay legible but quiet; selected ones take the accent.
- Piano adds a 44px overview strip under the keys: the whole range, the selected notes and the visible octaves. Dragging or tapping it scrolls the keyboard and never changes the selection.

| Role | Mint | Lime |
| --- | --- | --- |
| Canvas | #10191C | #0E0E10 |
| Surface / navigation | #182529 | #19191C |
| Raised inspector/dialog | #233539 | #29292D |
| Primary text | #F4F9F7 | #F5F4F1 |
| Secondary text | #B0C4C5 | #C6C5CC |
| Muted readable label | #A2B8B9 | #AAA9B3 |
| Divider / decorative border | #405357 | #434348 |
| Primary action / active nav / selected single note | #81EAC7 | #E4FA67 |
| On primary action | #0C2820 | #141806 |
| Normal note / secondary emphasis | #72C7AF | #B7CA67 |
| Harmony / multi-selection | #C5CFAB | #C5CFAB |
| Root note / chosen or applied scale | #E5C07B | #FFC98F |
| Warning / playback | #FFCB83 | #FFAC85 |
| Destructive / error | #F08B88 | #F08B88 |

Backgrounds are flat. Disabled styling is separate from readable help text. Required text contrast ≥4.5:1, large text ≥3:1, interactive boundary/focus/selection ≥3:1. Decorative dividers need not reach 3:1; they must not be the only control boundary. Measure relevant token pairs in tests.

Musical states use labels/position/outline as well as color. Preserve piano white/black key identity and guitar strings/fret markers. Roll: normal notes use teal, active-column notes use the primary accent, selected notes add a2px outline and multiple selection uses harmony color; active column and moving playhead remain distinct. Do not recolor musical objects with arbitrary rainbow accents.

## Runtime contract

Use an immutable context-resolved `ThemeExtension` for semantic colors, background stops and dimensions, backed by ThemeData. Keep legacy Muzician constants available for compatibility views. No mutable global theme variables. Painters receive the resolved immutable palette, and `shouldRepaint` includes palette changes. Root theme changes rebuild presentation without re-creating providers or using theme-based keys on workspaces. Flutter routes/sheets must use a scope-aware wrapper: Studio resolves the live app-level inherited theme source above Navigator (also above isolated editor containers). Capture only the host scope kind, never a ThemeData snapshot. Shared modal surfaces resolve colors inside that live wrapper. Open/nested dialogs must update without losing input/scroll state.

## Type, space and geometry

Every label uses the bundled Outfit, with weight and tabular figures for numerical readouts; no remote fonts/dependency required. Titles 24–28/700, section titles 18–20/700, body/actions 14–16, labels 12–13. Use tabular figures for BPM, bar/beat and octave. Preserve user text scale; wrap/reflow instead of globally clamping it. Musical canvas labels follow the existing renderer geometry, with readable minimums and a documented accessibility limitation where appropriate.

Spacing scale: 4, 8, 12, 16, 24, 32. Compact outer inset 16; wide 24. Radius: controls and panels 10, modal 16. Borders 1px; modest shadow only for transient overlays. Interactive controls ≥44×44 logical pixels (48 where practical). Canvas key cells and note handles retain existing instrument geometry and gestures; do not claim all musical hit regions meet 44px. Provide visible selection/edit alternatives and do not shrink them further.

## Shared workspace structure

Project context comes first in a quiet 44px row with a plain project-name disclosure, followed by the full title; full workspace title does not compete with the project name and three icons. Long project names can ellipsize with full semantic label/tooltip. Keep five labelled navigation destinations. Landscape viewports at least 680px wide (keeping ≥600px for the workspace beside the 80px rail) use a compact left navigation rail (80px, icon + label, Settings pinned at the bottom); portrait and narrow viewports keep the bottom bar with safe-area handling. Switching between rail and bar never recreates workspaces.

For Fretboard/Piano, compact portrait pins the playable canvas above a bounded inspector. Tabs and Scale/Library remain outside the inspector content scroll; each panel keeps its own scroll position. Short landscape and wide layouts under 640px body height use a side inspector. Wide layouts with at least 640px body height use a dock: the canvas spans the full width, scaled from 1.0× at 640px to at most 1.25× at 1040px, with audition and selection beneath it, and the inspector dock fills the remaining height. At 1100px content width or wider the dock shows Notes, Voicings and Setup side by side, with Scale, Library and collapse in its header; narrower docks keep the tabbed inspector. Panel state persists across all tiers. Adapt auxiliary content to available height and scaled text instead of allowing inspector scrolling to displace the instrument. Respect keyboard viewInsets, safe areas and nested scroll constraints. Very short portrait layouts use the compact single-row header and scroll audition, selection and the bounded inspector below the pinned full canvas. Never crop strings or keys to fit controls; retain 44px control targets.

The Library is one sheet for every kind of save. Saves are listed at once under their folder headings, never behind navigation; a card leads with a recognizable miniature (vertical chord box, keyboard, notes, drum rows), then name, then chord and notes. Tapping a card plays and selects it; actions live in one fixed bar, or in the details pane when folders, saves and details fit side by side. Housekeeping (move, reorder, rename, delete, folders) stays in a separate Organise state so that browsing carries no edit controls. Feedback appears inside the sheet, or on the screen below after the sheet closes, never behind it.

Shared controls: project/title header, opaque workspace panel, labelled primary/secondary action, inspector tabs, section heading and theme-aware modal helper. Create only components actually reused. Modal sheets scroll, have a named title and close action, preserve context and can be dismissed without applying unrelated changes. Do not present a decorative handle as a promise of multiple drag detents unless implemented.

### Actions, menus and sheets

New and reworked surfaces follow this grammar; older menus move to it as they are reworked.

- **Pick the surface by the job.** A direct control for what is used several times a session. A popup only to choose a value, with the current one checked. A sheet for the actions of an object. A dialog for text, confirmations and explained refusals. Full screen for editors.
- **Overflow** is always `Icons.more_horiz`, right of the object's name. It opens a sheet titled with that name and reads "Actions for <name>".
- **Order in a sheet:** up to three frequent actions as buttons; properties with their current value at the end of the row; arranging (move, split, merge); a divider; deletion.
- **Deletion** is last, red and always called **Delete**. When undo covers it, it happens at once with an **Undo** notice. When undo does not (projects, saves, folders, versions), a confirmation counts what will be lost.
- **One home.** An action lives in one menu and at most one visible shortcut. Undo, Redo, Play and Play along are buttons only.
- **Actions do not disappear.** An unavailable one stays, dimmed, and says why ("Needs 2 bars or more").
- **Tapping a name** opens or folds; it does not rename. **Rename…** is a row in the sheet.
- **An ellipsis** ends a label when another step follows.
- **Every sheet** has a title and a close button.
- **One icon, one meaning** (table below).
- **No gesture is the only way.** A long press is only ever a shortcut.

Words: *Project* (the container), *Section*, *Track* (called lane in the code), its kinds *Chords*, *Notes*, *Drums* and *Audio*, *Rhythm* (how a chord track is played), *Block* (content placed in a track), *Version* (a named Writer save), *Library* (saved ideas), *Voicing*, *Import* (files only).

| Meaning | Icon |
|---|---|
| Writer tab | `article_outlined` |
| Rename | `edit_outlined` |
| App Settings | `settings_outlined` |
| Instrument setup, Project settings | `tune_rounded` |
| Mixer | `equalizer` |
| Versions | `history` |
| Library | `library_music_outlined` |
| Add from Library, picking a save to use here | `library_add_outlined` |
| Organise the Library | `folder_outlined` |
| Played on guitar, chords or notes | `grid_on_rounded`, as the Fretboard tab |
| Played on piano, chords or notes | `piano_outlined`, as the Piano tab |
| Drum kit, Audio | `graphic_eq`, `mic` |
| The *Chords* and *Notes* kinds when adding a track | `layers_outlined`, `music_note_outlined` |
| Rhythm | `swap_vert_rounded` |
| A stroke of a rhythm: down, up; a whole chord on Piano | `arrow_downward_rounded`, `arrow_upward_rounded`; `circle` |

`showActionSheet` (`lib/ui/action_sheet.dart`) draws the sheet: title, optional subtitle, buttons, then groups of rows with an optional value (and a chevron while the row opens something; a value that does not fit on two lines goes under the label, in full), a note, an in-place switch or the reason they are off. A button can hold a state and flip in place. A sheet that only picks a value checks the current one. It puts destructive rows last by itself and has no variant for hosts without a Studio theme.

## Projects

One sheet, *Projects*, opened by the Writer's title and by the project chip elsewhere. **New project** and **Import a song** as buttons at the top; then the open project, checked, and the others in their order, each with `A minor · 159 · 4/4` and its `•••`; then *Dump*, "Ideas outside any project". A tap opens a project and closes the sheet: no row deletes or edits. `•••`: Project settings…, Rename…, and **Delete project…** last, in red, with a dialog that counts what is lost because no Undo covers it. *New project* is one sheet with the name and Guitar or Piano; the project left behind keeps its draft without a question. *Project settings* asks once, and only for a new key.

## Fretboard and Piano

Order: project/title → compact labeled Input/View menus → playable canvas → single selection disclosure → inspector. Input (Free/Chord) and View (Full/Solo) use neutral controls with 44px minimum touch targets and explanatory menu choices. Selection opens one live-theme action sheet for exact notes, Save idea and Add to Writer; do not repeat summaries or actions in inspector tabs. The disclosure remains available with the inspector collapsed. Default inspector Voicings; tabs Notes / Voicings / Setup. Allow collapse and reopen without clearing selection or recreating panels. Notes contains full detection; Voicings provides From notes / By chord search with native diagrams in a horizontal carousel; Setup exposes native controls. Distinguish captured search criteria from the applied selection with an Applied label/check. Applying a result must not change criteria, result order or carousel offset. Manual note edits refresh the note query; Use current notes is the explicit refresh action. Root/quality controls must remain readable in a narrow inspector and reflow where needed. Scale and library remain explicitly reachable without duplicate state or dead controls.

Full labels every playable note; Solo labels only exact selected positions,
independent of Chord/Free. Keep piano keys and guitar strings visible in both
views. The Fretboard canvas extends through fret 24 with horizontal scrolling.

Save idea asks for a name and a folder in one dialog. Add to Writer is one sheet, prefilled so that a recognized chord takes two taps: What (recognized chords, Exact notes), Where (section, track, bars; a taken bar shows what it holds), Name, and a button that names its effect (**Add to bar 4**, **Replace bar 4** in the warning colour, with what it replaces beside it). It has no second confirmation, stays open to say why it cannot add, and leaves the user on the instrument with a notice that offers **Open Writer** without covering Add to Writer. An idea of several bars marks them all in the grid and needs them free in a row; the button names them (**Add to bars 1–4**). A Writer chord being edited has a strip above the instrument with **Update**, **Back to Writer** and ✕. Setup has one home, its tab. Keep explanations for disabled guitar Free handoff. Show tuning/capo as readable controls and preserve capo positioning, one-note-per-string eligibility and scroll guards. Piano preserves actual MIDI keys, black-key overlays, range, octave/inversions and audition. No new global transport for Fretboard/Piano merely because it appeared in the image.

Fretboard has one compact audition row below its canvas: a Sound menu for Clean
or Distorted electric guitar and labelled Strum controls for down/up strokes.
Keep these 44px actions available when the inspector is collapsed. Empty or
ambiguous selections disable strumming and explain how to select one position
per string; audition never changes the selection.

Automatic **From notes** suggestions in Fretboard and Piano respect the active
scale as well as the captured notes. Changing or clearing the scale updates
results without changing the query or instrument selection. An incompatible
query shows the existing no-results state; do not silently relax either filter.
Explicit **By chord** browsing retains its key-conflict confirmation.

## Piano Roll

Grid remains central, with an unframed transport above and a compact tool row. Keep Draw, Select, Split, Paint and Delete accessible; active tool has a visible label. Expose snap in the borderless tool row; the transport's pitch-range readout shifts octaves by vertical drag, resets on long-press, and offers the same actions on tap. Retain Quick, rewind, selection clear/delete, column detection, scale, Save/Load, Import and Hum Recorder. Name recording 'Hum recorder' or explain it visibly. No velocity lane or automation invented by the mockup.

Add to Writer is the filled action of the screen, beside the title, and opens the same sheet as Fretboard and Piano for the whole phrase. It never takes a row from the grid: where the words do not fit (large text on a phone, a short narrow screen) it is the Writer icon alone, with its name for screen readers. While it is off (no notes, more than 32 bars) a tap on it says why. The Writer's own note editor does not have it.

Inspector: Stack Builder / Selection. Reuse the builder and detection logic. On wide screens the inspector sits beside the grid; on compact screens it has bounded/scrollable expansion so the grid keeps useful height. Embedded instances respect showScale/showSavePanels/showBackground and inherit host behavior.

## Writer

Header, first row: the project's name, which opens the project picker; the version status; **Undo**, **Redo** and the `•••` menu, 44px each. The word "Writer" appears from 1100px, below that the navigation says it. The status is **Draft** (no version yet), **Saved** (same as the open version) or **Edited** (different, in orange) and opens *Versions*. Second row, only with a section in the song: Play, BPM (the Roll's tempo sheet), meter and key (both open *Project settings*) and **Play along**. The key is short under 500px (`Am`, `C maj`) and in words above. Under 360px Redo moves into the menu, the status becomes the Versions icon with a dot when edited, and the key is left to *Project settings*; the status is an icon with large text too. The second row wraps rather than shrink its text.

Writer menu, titled with the project and `159 BPM · 4/4 · A minor`: *Versions* (Save version, Versions with their count), *Song* (Mixer, Project settings…, Reorder sections…), *View* (Collapse all sections or Expand all sections, Metronome, Writer tour). It repeats no button of the header except Versions. A song with no project exists only on screen: opening, creating or importing another project, from any screen, first offers to keep it in a new project, and saving a version or opening Project settings makes the same offer.

Writer uses unframed transport and metadata disclosures, compact section spacing,
and divider-separated Mixer rows instead of nested bordered cards. Retain visible
musical cell boundaries and 44px control targets.

The *Mixer* sheet has *This section* / *Whole song* at the top when it was opened from a section of a longer song, and says under it what it sets. A chord track's rhythm is a row of its own, indented under it. A value that is not the same in every section reads *Mixed*, its slider in the quiet text colour with the thumb on the average; a partial mute is a line under the name, in orange, never a third state of the button.

Section heading: name, bars, `×N`, Mixer (icon, with its word from 600px) and `•••`. The name takes the space the rest leaves, at least 140px at 390px wide; with large text bars and repeats go on a second row. Tapping the name collapses the section to its heading and a plain summary line (session view state, never saved or undone; playback reopens the section it enters).

Section sheet: **Play from here** and **Add track** as buttons; Rename…; *Arrange* (Move up, Move down, Move bars to new section…, Merge with next section…); **Delete section** last, in red, with Undo. Every open section ends with a row that is always there: **+ Add track** and, while the verse has no text, **+ Lyrics**. *Add track* starts with *In this song*, the tracks other sections have and this one does not, each with its sound and rhythm in a line under the name; *New* follows and offers Chords and Notes with a **Guitar** and a **Piano** button each, then Drums and Audio: one tap makes the track. The two titles appear only when there is something in the first group. A guitar note track starts on Clean guitar. A strum is not a track to add, it is the *Rhythm* of a chord track.

**Tracks.** Lanes are drawn as tracks: a chord track carries its rhythm and its voicings inside its own frame, everything else is a track of its own, and a rhythm without chords stays visible as one. Every track has the same 44px header, in the same columns: follow button with the kind icon, name, sound at the right, mute, `•••`; the name and `•••` open its sheet. A track being followed has the primary colour on icon and name; a muted one has an orange mute button; when only the chords or only the rhythm are muted, a line under the name says which part plays. The sound is a plain text disclosure when there is a choice and quiet text when there is none; it belongs to that track, and one that follows Settings says *app default*. A track without a given name is called by what it is (*Guitar chords 2*), the same everywhere.

The track sheet follows the grammar above: *Follow*, *Mute* and *Mixer* as buttons (the first two show their state), how it plays and *Rename…*, the blocks as links to their own sheets, *Arrange*, *Delete track*. No block action appears in it. A block has its own sheet, reached by its `•••` or from that list; a tap on the block edits it. The `•••` appears only when a track has several blocks; an audio clip too narrow for it relies on the track sheet. Missing content replaces it with an orange broken link, always shown. Free bars are cells one can tap, with a quiet `+`. Deleting a track or a block is immediate and undoable, never confirmed.

The *Rhythm* sheet only picks a value: *This section* / *Whole song* at the top, or *From bar* / *To bar* when it was opened from a bar; then **Once per bar**, the song's rhythms and the starters, each with its strokes drawn small, the current one checked, a listen button at the end of the row and a pencil on the song's own; **New rhythm**; the switch **Also play the chord once per bar** last. A choice applies at once and the sheet stays open, so that rhythms can be compared. Listening never changes the song. The editor warns when a rhythm is used in more than one place and offers **Edit a copy** beside the warning.

Chord tracks have four-cell rows with chord/degree/lyrics and Save identity. Expose frequent chord actions contextually while keeping every existing advanced menu action. No Add to Writer inside Writer. Keep exact labels literal and theory absent when unknown. **Move bars to new section…** opens a ranged dialog whose refusal (cut audio clip, pattern-repeating lane, whole section) prints in place and disables Move; lanes with no block in the interval are not cloned into the new section (an anchor Harmony lane a moved lane needs is). **Move to section…** (track sheet) and **Merge with next section…** open picker/confirmation dialogs whose refusals (placement past the destination, crossing anchors, a repeating absorbed section, an out-of-section block) print in place and disable the action. **Move up** / **Move down** in the track sheet move a track only within its kind, the order the section draws.

A bar with several chords reads like a lead sheet inside the usual cell height: chords side by side, each as wide as it lasts, thin rules between them and a 3px beat strip along the bottom, cut wider at each change. When a one-beat chord would be under 44px wide, the chords stack with their start beats instead. The sounding chord gets a primary tint and lit beat marks. The same beat strip (one mark per beat, lit up to the sounding beat) and proportional segments recur in the chord preview's chord selector and under play along's current chord, so a split reads the same everywhere. **Split bar** offers its groupings as a two-column grid (three on wide sheets) of 64px tiles, each a small bar of rounded parts as wide as they last over a tabular `2 + 1 + 1` label, the current grouping outlined and tinted in primary. Play along is a flat surface band under the header (no floating card): raised Now/Next tiles, Now with the overline in primary, Next dimmed and outlined in primary on the last beat before the change; practice options are four equal rectangular 44px toggles, primary-filled when on; under Now and Next, a chord track with a rhythm shows the strokes of the bar, the sounding one larger and in primary, or *Once per bar*, and the row keeps its height; with several tracks a 44px track menu (kind icon, name, sound on a second line) sits in the title row (under the header on a narrow full screen); full screen ends with a 52px rectangular Play/Stop button.

Melody uses named patterns whose length is normalized to whole bars from the
last note on save, with a 1–32 bar **Bars** stepper and rename action in the
Piano Roll editor. The timeline uses numbered, four-bar wrapped rows with
related continuation segments, a final-edge resize handle and a visible `•••`
per block. Keep an accessible **Placement…** alternative, clear
automatic-repeat markers and conflict feedback, and the placement limit with a
silent-tail hatch for longer retained placements. Normalized melodies limit
placements to the last-note bar; legacy non-bar-aligned stored lengths may use
their rounded-up bar count until the next save normalizes them. An over-long
retained placement may move unchanged, but any resize must fit the limit.
Melody playback and previews never loop past the melody end. Repeat / reuse
selects a free start and preserves shared pattern and Save linkage; Make unique
detaches the selected placement. A notes track has its own sound: Piano by
default, with Clean guitar and Distorted guitar choices; unset legacy tracks
show the sound they play. Explicit track sound is independent of the
pattern's instrument mapping and of *Default guitar sound* in Settings. Preserve
these controls and the wrapped layout in all themes and at compact and wide
sizes.

Wide layout: avoid a single half-width section with an empty column. Use full-width bounded section content or a real contextual inspector; do not invent an inspector with fake actions. Pattern editor groups steps using the canonical project beat grid (four per quarter beat, two per eighth beat), with 44px steps and wrapping within a labelled beat when needed. Groups never cross a bar boundary; existing timing rules remain authoritative. A rhythm without a chord track stays visible and silent, with **Plays: None** in its sheet. Audio/melody/drum/lyrics must stay reachable even when not illustrated in the concept.

## Visual fidelity revision — 19 October 2026

The initial implementation passed functional review but did not match the chosen composition. Studio uses rectangular 6–8px controls, mint filled primary actions, outlined secondary actions, and underlined inspector tabs without a redundant INSPECTOR banner. Avoid pill-shaped defaults and oversized empty-state copy. In phone portrait, target 200–230px instrument canvases and a compact horizontal detection/action row so the first native voicing previews appear above navigation. Writer combines section metadata in one row where possible and uses compact chord cells (about 64px populated, 44px empty), exposing more lanes without scrolling. Preserve scaled-text reflow and essential 44px toolbar touch targets. Music cell geometry can adapt to density while maintaining existing hit-testing and scroll guards; provide larger landscape/editor views and native picker alternatives.

Compare real populated screenshots with the references before declaring completion; passing layout tests alone does not establish fidelity.

The final visual pass also uses readable bar/beat ruler labels, a contextual column strip when height allows, and a bounded wide Roll builder. New notes added outside a grid gesture are revealed vertically. Writer Bars/Repeat are plain disclosures; Mixer has a label on wide layouts. Native evidence and before/after comparison are in `docs/studio-redesign/comparison.html`.

## Verification and preservation

Instrument inspectors size to their active content and align results at the top. The phone workspace or wide inspector rail owns vertical scrolling; embedded Notes must not reserve a fixed-height viewport. Setup uses one horizontal inset and removes additive native-widget spacing and repeated headings. Configuration comes first, with a subdued 44px Clear all selections action last. Verify populated Notes and Setup as well as Voicings; a single default-tab capture is insufficient.

Test 390×844 portrait and 844×390 landscape plus 1024×768 wide where applicable; 320px width and text scale 1.5 for headers/forms. Verify no overflow/unbounded viewport, controls reachable with scroll, theme changes reflected inside open dialogs and painters, settings restored on restart and no changes to notes/history/project when switching. Use screenshots of real populated data to compare hierarchy to Studio. Preserve all existing music/key/Save safeguards. Update feature guides and README after each implemented phase; do not label planned controls as shipped.
