# Writer — Feature Guide

This guide covers the **Writer** arrangement surface: how each feature behaves,
how to use it, and where it lives in the code.

---

## Workspace roles and entry

**Writer** is the section, chord, and lyric sketch. It is the only arrangement
workspace in the app.

A new install opens Writer. On later starts the app restores the last content
workspace among Fretboard, Piano, Roll, and Writer; visiting Settings
does not replace that choice. If saved workspace data cannot be read, the app
keeps workspaces closed and offers Retry or Start fresh. Start fresh first
preserves the original stored strings in **Settings → Data Recovery**, where
each backup can be read, copied, exported, or deleted after confirmation.

**New project** starts from the default chord instrument in Settings; when none
is set, the first choice becomes that default. Each new section starts
with a chord track on its project's instrument; **+ Add track** makes
further chord tracks for Guitar or Piano. A chord track with no chords, rhythm or
voicings can still change its **Instrument**, in its sheet.

Each guitar chord track has its own **Sound**, clean or distorted, in its header;
its rhythm and voicings play with it, and the other tracks keep theirs. A track
that says *app default* follows **Default guitar sound** in Settings, as do
older Notes tracks without a sound. Changing it leaves the saved chord and its
notes intact.

### Create a separate project from Writer

Tap the project's name at the top of the Writer, or the project chip of any other
screen, and choose **New project**. One sheet asks for the name and for the
instrument of the first chord track, **Guitar** or **Piano**; the one set in
Settings is already chosen. **Create project** opens the new project with an empty
Writer song. The project you leave keeps its song as you left it, and
**Cancel** creates nothing.

A song written before any project was open is only on screen. When you open or
create a project, from any screen, the app asks first: **Keep in new project** gives
the song a project of its own, **Replace song** (**Start empty** for a new
project) gives it up, **Cancel** leaves everything as it was.

In the same list **•••** beside a project offers **Project settings…**,
**Rename…** and **Delete project…**, which says what would be lost before it
deletes.

The project key is tonic plus scale/mode. Set, change, or clear it in **Project
settings**, which the key in Writer's header opens, or from the Fretboard/Piano
scale controls, then confirm the project update. Cancel leaves the previous key and selected notes untouched.
The confirmed key is shared across Writer and the instrument tabs; loading
an instrument Save, including one in Roll, does not override it. Dump and
no-project scale choices remain local.

**Settings → Prefer flat note names** controls spelling throughout the workspaces:
for example D# minor pentatonic becomes Eb minor pentatonic. It changes labels,
preserving the key, pitches, and custom names. **Change chord** uses a seven-degree
wheel when supported; for pentatonic and other unsupported scales it opens the
root/quality picker directly, with the current key retained. Wheel labels follow
the device's text-size setting, and each degree is available as a labeled
accessibility action.

### Bring an idea from an instrument

**Add to Writer**, on the Fretboard and the Piano, puts the selected chord in the
song; on the Roll it puts the whole phrase, notes and timing unchanged. One sheet
opens with the section, the track and the first free bars already filled in, so
one more tap adds it. A chord keeps the fingering, or the keys, you selected. You
stay on the instrument, and the notice offers **Open Writer**. A saved idea has
the same action in the Library, also from **Versions** › **Section blocks** in
the Writer. A taken bar says what it holds; only a chord can be replaced, and the
button then says so (*Replace bar 4*).

### Preview a bar's chord

Tap a chord bar and choose **Preview on Fretboard** or **Preview on Piano**: the
instrument is the one of the bar's chord track. A dialog draws the chord without
leaving Writer, and stays open until you tap outside it or **Close**.

- The first diagram is **This bar**: the shape the bar plays, with its own
  tuning and capo on the Fretboard. ◀ ▶ step through other ways to play the
  same chord: the twelve most common Fretboard shapes in that tuning, or root
  position and each inversion between C3 and B5 on the Piano. Fretboard dots
  carry their chord degree (R, 3, 5, ♭7…).
- A bar with several chords, such as an imported one, shows them as one
  segmented bar at the top, each chord as wide as it lasts and labelled with
  the beat it starts on; tap one to show it. The title carries the chord's
  Roman numeral, and the subtitle where it starts (`bar 2, beat 3`).
- **Open in Fretboard** / **Open in Piano** goes to the instrument with the
  bar's shape, as **Edit in Fretboard** / **Edit in Piano** does (an imported
  chord opens without a linked edit).
- Nothing changes: stepping through voicings never edits the bar, its save or
  the instrument tabs. To use another voicing, open **Voicings**.

Long-pressing a bar deletes it, with Undo, as **Delete chord** in its sheet does.

**Code:** `lib/schema/rules/songwriter_chord_preview_rules.dart` (which shapes,
in which order) and `lib/features/songwriter/songwriter_chord_preview.dart`
(the dialog), opened from `_previewChord` in
`lib/features/songwriter/songwriter_harmony_lane_row.dart`.

### Split a bar into several chords

A bar can hold more than one chord without importing a file. Tap a bar —
empty, with a chord, imported or already split — and choose **Split bar**
(**Change split** on a split bar): the sheet offers the beat groupings of the
time signature, each drawn as a small bar of parts as wide as they last — in
4/4 **2 + 2**, **3 + 1**, **1 + 3**, **2 + 1 + 1**, **1 + 2 + 1**,
**1 + 1 + 2** and **1 + 1 + 1 + 1**; in 3/4 **2 + 1**, **1 + 2** and
**1 + 1 + 1**; longer bars keep parts of at least two beats (6/8: **3 + 3**,
**4 + 2**, **2 + 4**, **2 + 2 + 2**).

- On a bar with a chord, each part starts as a copy of it with its voicing,
  and a part that repeats the chord before it inside the bar is held, not
  struck again, so the bar sounds the same until you change a part. Right
  after the split the chord sheet asks for each following part in turn,
  titled `Bar 1 · beat 3 · part 2 of 3`; close it to keep that part and the
  rest as they are.
- On an empty bar, **Split bar** asks for the chord of every part in turn; the
  first one is required (closing its sheet leaves the bar empty), the others
  repeat the chord before them if you close their sheet.
- A chord lasting several bars is split bar by bar, every bar the same way.
- Tap the bar again: **Chords in this bar** lists each part with the beat it
  starts on, its length and numeral, and a **Change** button that opens the
  usual chord wheel for that part alone (no lyric field: lyrics stay on the
  bar); imported parts also keep their **Fretboard** and **Piano** buttons,
  which go under the name when the sheet is narrow. The part gets a voicing on
  the track's instrument, built as a whole bar's chord would be.
- **Change split** regroups the bar: each new part keeps the chord that
  sounded where it starts. **Merge bar** turns it back into one chord, the
  first part's. Split, Change split, Change and Merge are each one undo step;
  Split, Change split and Merge also offer Undo in a snack bar.
- A split bar hides **Change chord**, **Voicings**, **Edit in Fretboard/Piano**
  and **Save a copy to Library…**, which act on the whole bar and would drop the
  split; **Delete bar** removes the whole bar.
  The bar keeps its placement, lyrics and canonical Save.
- Parts you choose in the Writer follow the Sharps/Flats preference and their
  numerals follow the project key. Imported parts keep their file's names,
  numerals and shapes when you split or regroup the bar, until you **Change**
  one: it then becomes a Writer chord.
- Changing the time signature keeps every part on its beat: a part whose beat
  no longer exists is dropped, and the last part of a bar grows or shrinks to
  the new bar end. A split left with one part repeating the bar's chord is a
  plain bar again. The change can be undone like any other.
- Silent placeholders cannot be split.

**Code:** `barSplitPatterns` in
`lib/schema/rules/songwriter_bar_split_rules.dart`, `splitHarmonyBar`,
`updateHarmonySegment` and `mergeHarmonyBar` in
`lib/store/songwriter_store.dart`, and the sheet: `_splitBar` in
`lib/features/songwriter/songwriter_harmony_lane_row.dart`, `SplitPatternPicker` in
`lib/features/songwriter/songwriter_bar_actions.dart`.

### Import a muzician-exchange file

**Import a song**, on the start screen of an empty Writer and in the project
list of every screen, opens a
`.muzician.json` file — the small, versioned format other tools such as tab-lab
export — and creates a new project from it. The file is checked against the bundled
`schemas/muzician-exchange.v1.schema.json`; a wrong `format`, an unsupported
`version`, a schema violation or text that is not JSON is refused in a dialog,
and the current project stays as it was.

No project needs to be open: a file is a whole song, so Import creates its own
project even from the Dump or a fresh install, and opens it in the Writer. The
Dump or the project you leave keeps its sketch; a song without a project is
offered one first, as with **New project**.

An accepted file becomes a new Save System project named after its `title`:

- `tempo` (rounded to a whole BPM), `timeSignature` and `key` become the
  project's settings, so the header shows the file's values.
- Each file section becomes a section with its name, `repeat` and a guitar
  chord track. Fractional `bars` round up to whole bars and the remainder of
  the last bar stays silent.
- Chords become chord blocks, one per run of bars. Every chord of that run is
  kept as a tick-based segment, so a chord lasting one or two beats plays on its
  own beat, and the cell lists each chord with its own name and Roman numeral.
- Names and Roman numerals are shown exactly as written in the file; imported
  blocks carry no chord root or quality, so the app never renames or re-derives
  them, and the Sharps/Flats preference leaves them alone.
- Each distinct chord is saved to the project's **Imported chords** folder,
  so it shows in the Library and can be placed on other bars: as a
  **Piano** shape of the file's `midi` pitches, and as a **Fretboard** shape of
  its `voicing` when the file's tuning is one of the Fretboard presets. A chord
  repeated with the same shape is saved once; another shape of the same name
  is saved as `Name (2)`. The saves keep the exact notes: their names are the file's,
  with no inferred root, quality or numeral.
- Playback sounds each chord's library shape for the track's instrument,
  falling back to the file's `midi` pitches if its saves are deleted.
- A tuning with no Fretboard preset adds Piano shapes only. A voicing behind
  the capo, past fret 24 or with two notes on one string adds no Fretboard
  shape, and pitches outside the 88 keys add no Piano shape. The import
  confirmation says which chords were left out; they still play from the file.

**How a bar with several chords looks.** A bar reads like a lead sheet: each
chord is as wide as it lasts, with its Roman numeral under it, thin rules
between the chords and a strip of beat marks along the bottom, cut where the
chord changes. When a cell is too narrow for a one-beat chord to sit beside the
others (four bars to a row on a phone), the chords stack instead, each after
the beat it starts on (`1 Cmadd11`, `3 Ebsus2`, `4 F7sus/D`), with the numeral
when there is room. While the bar plays, the chord that sounds is tinted and
its beat marks light up.

**Look at a chord on the Fretboard or Piano.** Tap an imported bar with several
chords: its action sheet, titled with the bar number, lists **Chords in this bar** — each with the
beat it starts on, how long it lasts and its numeral — and a **Fretboard** and
a **Piano** button per chord. They open that instrument's tab with the chord's
shape — on the Fretboard with its tuning, capo and frets.
This only shows the shape — it is not a linked edit, so changes stay in the
instrument until you save them there. To look without leaving Writer, use
**Preview** (see *Preview a bar's chord*), which steps through the bar's chords.

To replace an imported chord use **Change chord**, or **Change** beside it when
its bar has several: it becomes a Writer chord, while the others keep what the
file says.

**Code:** `lib/schema/rules/muzician_exchange_import_rules.dart` (validation and
mapping), `lib/utils/json_schema_validator.dart` (schema subset),
`lib/features/songwriter/songwriter_import_flow.dart` (file picker and dialogs),
`SongBlock.chordSegments` in `lib/models/songwriter.dart`, the segment paths
(`segmentMidiNotes`) in `lib/schema/rules/songwriter_playback_rules.dart`, the
library seed in `SongwriterNotifier.createSaveProject`, and
`_showSaveInInstrument` in `lib/main.dart`.

### Import a MIDI file

**Import a song** also opens a Standard MIDI file (`.mid` or
`.midi`) and creates a new project from it, like the exchange file above: no
project needs to be open, and a file that is empty, not MIDI, damaged or
truncated, timed in SMPTE frames, in MIDI format 2, or without a note the Writer
can hold is refused in a dialog that says **Your current project is
unchanged.**

This is "get the notes into the Writer", not a round trip: a MIDI file holds
more than the Writer can keep.

- **Settings.** The tempo, the first time signature and the key signature become
  the project's. A file with several tempos gets their average (kept between 20
  and 300 BPM); later time-signature and key changes are ignored. A 3/2 file is
  counted in quarter notes (6/4) and an even x/16 in eighths, with the same bar
  length; a time signature the Writer cannot write falls back to 4/4.
- **Tracks.** Every track with notes becomes a **Notes** track with its name
  (a track using several channels gives one per channel, named after its
  instrument). Guitar programs pick the clean or distorted guitar sound, bass
  programs the clean guitar, every other program the piano. The channel volume (CC7) and pan (CC10) set the
  track's volume and pan; a volume of 0 set before the channel plays is ignored,
  so the track does not import muted. Channel 10 becomes one **Drums** track: kick
  (35, 36), snare (37, 38, 40), clap (39), closed hat (42, 44), open hat (46),
  low tom (41, 43, 45), high tom (47, 48, 50) and crash (49, 57).
- **Sections.** Sections are at most 32 bars: a longer song is cut into parts
  ("Part 1", "Part 2"…), and a marker in the file starts a section named after
  it (at most 32 sections; extra markers are ignored). A note held across the
  cut is split in two, so it sounds again at the next section. A song stops at
  256 bars.
- **What is lost** is listed in a dialog after the import, with counts: tempo
  changes, notes moved to the grid (4 steps per beat, so swing, triplets and
  32nds are rounded), notes cut short where the same pitch starts again, notes
  or drum hits merged on the same step, drum sounds the Writer does not have
  (ride, rim, cowbell…), notes outside the Roll range (A0–C8), later meter and
  key changes, and the end of a song past 256 bars. Velocity, pitch bend,
  aftertouch and controllers other than volume and pan are never imported, and
  **no chords are detected**: a MIDI file holds notes, not chords, so the
  project has no chord track.
- **Picking the file.** The picker offers `json`, `mid` and `midi`. That filter
  has not been verified on a device: on iOS and Android a `.mid` may appear
  greyed out. The app also recognises a MIDI file by its `MThd` header when it
  is handed bytes without a telling name, but that is only a fallback for the
  code path and for pickers that ignore the filter, not a way for you to import
  a file the filter hides.

**Code:** `lib/schema/rules/midi_import_rules.dart` (reading and mapping),
`lib/schema/rules/writer_note_tracks_import_rules.dart` (sections, tracks and
limits, shared with other note-based importers) and
`lib/features/songwriter/songwriter_import_flow.dart` (file picker, summary and
error dialogs).

### Import a Guitar Pro file

**Import a song** also opens a Guitar Pro file: `.gpx` (Guitar Pro 6), `.gp` (Guitar Pro 7
and 8) or the older binary `.gp3`, `.gp4` and `.gp5` (Guitar Pro 3, 4 and 5).
Review the sections, tracks, tuning and conversion limits before creating a project.
Pick a starting section and a part to follow. **Create & open Writer** and
**Create & practice** both import all tracks into one new project. Cancel
leaves the current project, tuning and practice choices alone.

The first button of a track's header (circle and icon) makes Play along follow
it. When stopped, this also cues that section occurrence. A track with saved
guitar positions starts on Fretboard, other melodies on Piano and drums on
the sequencer. **View** changes how a melody looks, not how it sounds.
Use **+ Add track** below the tracks, then **Chords**, if you want to write chords.

- **Tracks.** Every track with notes becomes a **Notes** track with its name
  (guitar and bass tracks get a guitar sound, the rest the piano); drum tracks
  become one **Drums** track. The tempo (averaged when it changes), the first time
  signature and key, and the rehearsal marks (they name sections) are carried over.
- **String and fret.** On a guitar track in one of the 26 Fretboard tunings
  (Setup → Standard, Drop, Open, Alternate), each note keeps its string and fret and Play along
  shows it there on the **Fretboard**. Fret positions are valid for the tuning the Fretboard is
  set to, so the preview offers the file's guitar tuning or **Keep** to leave
  the current global tuning unchanged. If two guitars use different tunings, the preview names each
  one and you switch the Fretboard tuning to see the other. A capo is added to the
  frets.
- **Notes without a position.** A note that has no string and fret in the file
  (Guitar Pro 6 keeps voices, keys and strings that way), a bass or seven-string
  track, a tuning that is not a Fretboard preset, or a fret past 24 is imported
  **with its exact pitch and no Fretboard position** — it is never dropped and
  never turned into "string 0, fret 0". The dialog counts them and names the
  tracks; you can place one in the performance editor.
- **Repeats.** A repeat of up to 32 bars that forms one section becomes that
  section's repeat count (at most 32; a larger count is limited and the dialog
  says so); a longer one, or one split by a rehearsal mark, plays once, and the
  dialog says so. Alternate endings (1st/2nd time) are not modelled. **Caution:**
  for Guitar Pro 6/7/8 the import reads a repeat's count as the total number of
  plays (2 = twice), checked only on files made for the tests, so verify a
  repeated passage after importing one. Guitar Pro 3/4/5 files store the count
  differently per version; the import reads it as repeats after the first in 3
  and 4 and as total plays in 5, an assumption **not confirmed against Guitar
  Pro's own play count** (only that the same one-repeat test bar, saved in the
  three versions, comes out as twice). The dialog lists each repeat's final count
  (for example “Verse” plays 2 times), so check it against the tab.
- **The dialog** lists what came across with a difference (the Fretboard tuning
  change, notes kept by pitch only, ties, repeats) apart from **Not carried over**
  (the losses). Tuning changes only after project creation succeeds.
  The import runs on the main thread, which is instant for real scores
  but could briefly freeze the app on a very large file (the limit is 32 MB).
- **What is lost** is counted in the dialog: tempo, time-signature and key
  changes (a bar in another meter keeps its place; notes past the project's bar
  are dropped), tuplets and fine timing (rounded to 4 steps per beat), grace
  notes, drum sounds the Writer does not have, and the MIDI-style counts (merged,
  cut-short and out-of-range notes). Bends, slides, hammer-ons, harmonics,
  vibrato, dead notes, dynamics, lyrics, mixer and effects are not imported, the
  voices of a bar are merged, **no chords are detected**, and track volume and pan
  are not read.
- **Guitar Pro 3, 4 and 5 (`.gp3`, `.gp4`, `.gp5`)** import the same way, with the
  same dialog: versions 3.00, 4.00, 4.06, 5.00 and 5.10 are read. Chord diagrams,
  text, lyrics, mixer changes (except a tempo change on a beat, which counts as a
  tempo change) and the note effects are skipped; the two voices of a Guitar Pro
  5 bar are merged. A file of another version (the dialog names it), a truncated
  or corrupt one, or one with no notes is refused and the current project stays
  as it was. A file that is empty, damaged or not Guitar Pro is refused in a
  dialog that says **Your current project is unchanged.**

**Code:** `lib/schema/rules/guitar_pro_import_rules.dart` (the XML score and the
mapping shared by every version), `lib/schema/rules/guitar_pro_binary_rules.dart`
(Guitar Pro 3/4/5), `lib/schema/rules/guitar_pro_score_rules.dart` (the score both
readers fill), `lib/schema/rules/guitar_pro_container_rules.dart` (the `.gp` zip and
the `.gpx` `BCFZ`/`BCFS` container), the shared step in
`lib/schema/rules/writer_note_tracks_import_rules.dart`, and
`lib/features/songwriter/songwriter_import_flow.dart`.

---

## 1. Writer playback

The Writer plays the whole arrangement: every track that is not muted, section
after section, with the repeats.

**What you hear**

- **Chords** sound once per bar: on the block's first bar and again on every
  bar it spans, unless a rhythm takes their place. A chord with exact notes
  plays its saved Piano keys or Fretboard positions in their original register.
  A chord known only by its symbol uses the block's `chordNotes` (stacked upward
  from octave 4), falling back to root + quality intervals.
  In a bar with several chords each one sounds on its own beat.
- **Voicings** sound the saved shape they reference — piano keys play their exact
  MIDI notes, fretboard shapes map string+fret through the tuning. A block whose
  saved item was deleted stays silent.
- **Drums** play their pattern hits at native (16th-note) resolution, tiled
  across the bars the block covers.
- **Notes** play duration-aware notes from named, reusable patterns edited
  in Piano Roll. A melody's length is its last note rounded up to whole bars.
  Tiles show the pattern's single-pass window and its block placement against
  the section timeline. A block shorter than its melody clips it at the
  placement edge; a block longer than its melody plays once and then holds a
  silent tail. Notes and voices also stop at the section edge, and melody
  content never loops past its last note.
- **Rhythm** is how a chord track is played: strokes on a 16th-note grid, down
  or up on Guitar, whole chords on Piano. Without one the chord sounds once per
  bar.
  - Open the track's **•••**, then **Rhythm**: pick one of the song's rhythms, a
    starter (*Every beat*, *Eighths*, *Off-beat*, *Folk*) or **New rhythm**. The
    button beside each plays a bar of it without changing the song.
  - *This section* or *Whole song* says where the choice goes. A chord's own
    sheet has **Rhythm** too, for its bars or the ones you choose.
  - The strokes take the place of the once-a-bar chord and ring until the next
    one; **Also play the chord once per bar** brings it back. Rhythms made in
    earlier versions have it on and sound as before.
  - The pencil edits the rhythm wherever it is used, and says in how many places;
    **Edit a copy** changes it for this track only. Each 44×44 step supports
    keyboard focus and Enter/Space activation.
  - A rhythm whose chord track is gone stays visible as a track of its own,
    silent until **Plays…** gives it one.
- The **metronome** is unchanged and still follows the Settings toggle.

**Tempo timing** — Writer uses four ticks per quarter note, so a tick lasts
`60,000 / (tempo × 4)` ms in every meter. At 120 BPM, a 4/4 bar lasts 2 seconds
and a 6/8 bar lasts 1.5 seconds. Writer playback, audio clip timing, and WAV note
positions use this same tick duration; the time signature changes ticks per bar,
not tick duration.

**Playhead**

While playing, the active bar cell is highlighted, a line crosses every track of
the section, and what sounds now stands out: the notes of each melody and the
strum strokes in the playback colour, the drum hits larger and white. A muted track shows the
line only. **Pause** in Play along keeps the line and the notes where they
stopped; Stop clears them. The sheet scrolls to each section as playback enters
it. Press play/stop from the Writer header.

**How to try it**

1. Open **Writer**, add a section, tap a bar, pick a chord from the wheel.
2. Optionally tap **+ Add track** at the foot of the section, choose **Drums**
   and tap in some hits.
3. Add a **Notes** track to create or reuse a pattern. In its Piano Roll editor,
   use **Bars** to extend the canvas to the melody's bars and the rename action
   to name it, then **Save**. Choose **Rhythm** in a chord track's **•••** to
   give it a strum.
4. Press play — chords stab, melody sustains for its note lengths, strums voice
   the anchored chords, drums groove, and the playhead sweeps.

**Code:** `lib/schema/rules/songwriter_playback_rules.dart`
(`flattenPlaybackEvents`, `chordMidiNotes`, `snapshotMidiNotes`,
`activePositionForBar`), driven by `lib/store/songwriter_playback_store.dart`.

### Play along

**Play along** opens a panel under the Writer header that follows playback on
the track you pick, so you can play along with it — its chords, its notes or
its beats. When the song has more than one, a **Track** menu in the panel — and
in full screen — picks which one: Notes, Drums, then Chords, each once, with its
icon, its name and its sound. A chord track includes its rhythm and voicings,
and Audio tracks have no view. A section without the track stays empty. When the
song has no track of the chosen kind at all (a MIDI import has no chords), the
panel follows the first available kind — Notes, then Drums, then Chords —
without
rewriting your choice. A **View** menu beside it picks how a Notes
track is drawn — **Piano**, **Fretboard** or **Piano roll**; a Drums track has
the fixed sequencer view, and chord tracks keep their chord view, with the
strokes of the bar under Now and Next when the track has a rhythm. The track and view choices last for the session, never change
the project, and never change the sound: a Notes track that sounds on piano
still sounds on piano when viewed on the Fretboard. The button is at the end
of the header's second row, at every size.

- The panel is a flat band across the Writer. **Now** shows the chord being
  played large, with its Roman numeral and the shape the bar plays (as in
  *Preview a bar's chord*): the fingering it was added with from the Fretboard
  or the Library. A shape picked for the chord in **Voicings** or its
  **Library** tab is shown instead, while it has the chord's notes, and the
  parts of a split bar keep the bar's shape until you **Change** them. Under it a strip of beat marks follows the bar,
  lighting each beat as it sounds and cut where a chord of a split bar
  changes. **Next** shows the following chord smaller, dimmed, with the beats
  left before the change (**End** after the last chord); on the last beat
  before the change its tile is outlined in the accent colour. Sub-bar chords
  of imported bars change on their own beats. Stopped, the panel shows the
  chord Play will start on. When a tile is much wider than its diagram (a
  tablet), the diagram sits beside the name.
- A followed **Notes** track is drawn in the chosen **View**: on **Piano**,
  the notes sounding now light up on a keyboard ranged to the track's notes
  in the current section pass (your Piano range is untouched); on
  **Fretboard**, the same notes as guitar fingerings — saved Guitar Pro
  positions win, the others are calculated, and notes outside the guitar's
  range are folded by octaves and named under the board (for example `2
  notes -1 octave`), counting only the notes sounding at that moment; on
  **Piano roll**, the track's notes in a window from one bar before the
  playhead to three bars after it, with the notes sounding now highlighted
  in the accent colour over the rest.
- A followed **Drums** track shows its block's pattern as a read-only step
  sequencer: the current column advances with playback (wrapping when the
  pattern is shorter than the block), nothing is edited from the panel, and
  outside the track's blocks the panel says there are no beats. Stopped, it
  shows the pattern of the block holding the tick Play will start from.
- The title names the section and, when it repeats, the pass (`Verse 2/2`),
  taken from the playhead tick itself, so it also reads in a silent bar or
  in a project without chords.
- **Full screen** shows the same chords as large as the screen allows — side by
  side when wide and stacked when tall —
  under the section name and the bar position, with large **Play/Stop** and
  **Pause** buttons and the practice options. Below 600 px wide or 500 px
  high, opening Play along goes straight to full screen without forcing
  rotation. Close stops playback and cues the current bar in Writer. On
  larger windows exiting manual full screen returns to the panel and
  keeps playback running.
- The **first time** play along opens, a short coach tour points at the
  practice controls and at leaving play along (on a phone, at the full-screen
  exit). It is shown once per device; **Writer tour**, in the Writer menu,
  includes the same steps when the panel is open.
- Imported chord names stay exactly as the file writes them (`Ebsus2`, not
  `D#sus2`), in play along as in the preview.

Practice options apply only while play-along is open, last for the session and
never change the project:

- **Count-in** — one bar of metronome clicks before the music, counted down
  over the current chord, even with the metronome off. It applies from the
  next Play (it cannot be added mid-run).
- **Tempo** — 50 to 100 % of the project tempo. This is a live speed control:
  changing it while playing re-prices the following ticks at once, no new
  Play needed. Recorded audio clips are scheduled when Play starts, so below
  100 % at Play they stay silent (a recording cannot follow the slower tempo),
  and changing the tempo mid-run does not start or stop clips.
- **Loop** — repeats a chosen zone of the timeline (a section, by its bars)
  until you stop or turn it off. With Loop on, a **Loop: \<section\>
  (bars A–B)** selector under the toggles lists every section with its bar
  range; tap one to make it the zone. The zone is a transport range, so it
  repeats whatever tracks sound in it (chords, melody, drums) from any
  source (native sections, MIDI/Guitar Pro imports, repeats — a repeated
  section loops the pass holding the playhead). Changing the zone mid-run
  applies from the next zone boundary. **Whole song** is the fallback when
  no zone is chosen. **Pause** freezes playback at the current tick (also
  mid count-in); Play then reads Resume and continues from there, while
  Stop resets.
- **Mute** (mute chords) — silences the chord tracks only, with their rhythms
  and voicings, never the whole mix: notes, drums and
  audio keep playing, and the tracks' own mute is untouched. It is live:
  toggling it mid-run silences/resumes the chords from that tick on.

The options are 44px controls in a row — **Count-in**, the tempo as a
−/+ stepper over the presets 50–100 % (bordered like the toggles; its
border and value light up below 100 %), **Loop** and **Mute** — filled
with the accent colour while on. The Track, View and loop-zone
menus are plain text triggers (icon, current value, chevron) and check the
current choice. On a phone they sit under the chords; on
wider screens they sit in the panel's title row. The diagrams shrink on short
screens, and the label rows grow with the text size, so the Writer stays
usable.

**Code:** `lib/schema/rules/songwriter_bar_split_rules.dart` (a split bar's
slots, the sounding slot, beat labels) and
`lib/features/songwriter/songwriter_split_bar.dart` (the split cell and the
beat strip shared with the preview and play along).

**Code:** `lib/schema/rules/songwriter_play_along_rules.dart` (chord
timeline, track and view choices, loop jumps, practice tempo, chord mute),
`lib/schema/rules/songwriter_play_along_notes_rules.dart` (per-lane note
and drum timelines and the fretboard fingering fit),
`lib/store/songwriter_practice_store.dart` (the options), the count-in and
loop in `startPlayback` (`lib/store/songwriter_playback_store.dart`), and
the panel and full screen in `lib/features/songwriter/songwriter_play_along.dart`.

### Melody length, naming, reuse, and instrument performance

At an empty bar, choose **Use existing pattern** to place another block linked
to that pattern, or **Create new pattern** to start one in Piano Roll. Reuse
keeps the same notes and Piano/Fretboard mapping, so arrangements such as
A–B–A–B can share pattern A. A melody is named in its Piano Roll editor. Its
**Bars** stepper extends the canvas from 1 to 32 bars and cannot shrink below
the bar containing the last note. The melody Piano Roll locks tempo and time
signature to the project, so its bars always match the saved project. Saving
applies the edited name and notes and stores the length as the whole bars
containing the last note, with a one-bar minimum; a note ending inside a bar
still occupies that whole bar, with silence after it. Changing Bars or
shortening a placement never deletes notes. Renaming a shared melody updates
every linked block label; cancelling leaves the previous name and content.

A new block uses the melody's full bar count when that placement is valid. It
may instead be shortened or rejected if no valid placement is available, even
when bars appear free, because existing automatic repeat origins must be
preserved. Subsequent moves and resizing use the same rules, with one
compatibility exception: a retained over-long placement may move without
changing its span, but any resize must end within the placement limit. A
bar-aligned melody limits placements to its last-note bar. An older
non-bar-aligned stored length may use its rounded-up bar count for placement
validation and creation until the next melody save normalizes it. A placement
may shrink to any whole bar but cannot extend beyond that placement limit.
The block placement is shown separately in bars against the section's total
length. A shorter placement clips notes at the placement edge. A placement
longer than its melody, typically retained from an older project, keeps its
occupied bars, plays the melody once, and shows a silent tail; it never loops
the melody. Adding a Notes track creates a one-bar pattern and a one-bar
placement. On the first save after notes are added to that empty pattern, the
placement expands to the melody's full bar count when the whole span fits the
section and track. This happens whether you first add notes from the block tile
or from **Edit performance**. Every save also normalizes the stored length to
whole bars. Later saves never resize placements, so editing a reused
pattern's length does not change existing blocks. Legacy melodies stored longer
than 32 bars keep their notes, but playback and the hatched silent tail stop at
bar 32, so later notes stay inaudible until the melody is saved within the
editor cap.

The Melody timeline wraps in numbered four-bar rows. Each block's miniature,
non-interactive piano roll shows its notes across the single-pass window and
clipped edges, with pitch aligned across continuation rows and a separate name
strip. A diagonal hatch and summary mark the silent-tail bars of a longer
placement. Linked previews update together; missing patterns or
missing/incompatible canonical Saves show a warning instead of cached notes.
The detail row marks unresolved content so it is distinguishable from an empty
pattern. Use **Piano Roll** to edit notes.

**Try a different take.** Open a populated Melody block and change its notes
in Piano Roll. **Explore** uses your unsaved selection, or the current bar
if nothing is selected. Use the arrows to browse bars, including sustained
notes, and tap pitch chips to narrow the search. Switch between **Piano**
and **Fretboard** without changing the saved fingering or sound. Arrows in
the fret position list indicate a pitch moved to fit the guitar display.
**Harmony ideas** offers chords containing the included pitches, filtered
by the project scale when set. Tap a suggestion to hear it, not to add it.

**Save copy** saves the whole edited pattern, not just the explored notes.
Name the variation and confirm. Writer adds an independent, muted Notes
track at the original start bar. In **Mixer**, mute the original and unmute
the variation to compare. If the full variation would cross the section
boundary the editor stays open. **Update** instead edits the existing
pattern and its linked placements. **Save** still commits a new pattern.

A block crossing rows has continuation segments and one final-edge handle;
drag to resize in whole bars,
or use **Placement…** to move or resize without dragging. Resizing stops
at the placement limit: the last-note bar for normalized melodies, or the
rounded-up stored length for legacy non-bar-aligned patterns until their next
save. An over-long legacy placement can shrink directly to a valid span, while
a move that keeps its span leaves the silent tail in place, and
**Placement…** explains the melody limit when the requested length exceeds it. A
completed drag is one undo step;
cancelling leaves the placement unchanged. Automatic
repeats are marked and reserve their visible bars, including repeats clipped at
the section edge. Changes that overlap them or shift their existing origins by
changing the track's natural period are rejected; lower **Repeat** in the track's
sheet first when necessary. **Repeat / reuse…** picks a free start in the same track and makes
a new placement sharing the pattern and canonical Save. It copies the source
placement's span, capped by the melody's placement limit and the free space at
that start; it does not force the full melody length, so a short window can be
repeated as-is. A free start can still be rejected if no span preserves
existing repeats. Missing or unresolved content cannot be repeated. Shared edits
affect all linked placements; **Make unique…** detaches only the selected
placement, and resizing never changes the shared pattern. **Delete block** removes
one authored placement and its automatic repetitions without deleting its Save;
if that would move another block's repeats, lower the track's **Repeat** first. A
clipped placement can be resized back inside a shortened section. Incompatible
canonical Saves remain intact and content editing is disabled until resolved.

Each pattern has one Piano or Fretboard performance target. Piano uses each
note's MIDI key; Fretboard stores a playable string and physical fret for each
note and preserves those positions when the Writer session is reopened or the
pattern is reused from a canonical Writer Save. A fret position must match the
note's pitch under the current tuning, capo, and fret count. The selected
instrument performance view and its position editing are unavailable while any
note is outside that instrument's current playable range; the Piano Roll remains
available for correcting the notes. The target controls the physical view and
mapping, independently of the track's **Sound**. A new Notes track plays the
instrument it was made for, Piano or Clean guitar; choose Piano, Clean guitar,
or Distorted guitar per track. An older track without a sound keeps its
per-pattern Piano/Fretboard sound, and says which it is, using **Default guitar
sound** for Fretboard, until an explicit sound is chosen. The choice does not
change the performance mapping, other tracks, or **Default guitar sound** in
Settings; it takes effect at the next transport start.

---

## 2. Portrait & landscape

Writer reflows responsively — no separate layouts, no overflow at phone sizes
in either orientation.

- **Piano/Fretboard detection** — the shared results panel scrolls vertically
  when it exceeds the available height.
- **Writer** follows the selected appearance. The first row of the header has the
  project's name, which opens the project picker, the version status, **Undo**,
  **Redo** and the **•••** menu. The status is **Draft** (no version saved yet),
  **Saved** (the song equals the open version) or **Edited** (it differs) and
  opens the versions; the song itself is kept automatically either way. The
  second row has play, BPM, time signature, key and **Play along**: BPM opens the
  tempo sheet, time signature and key open **Project settings**. Controls wrap at
  larger text sizes. Below 360 logical pixels Redo is in the menu, the status is
  an icon and the key is only in Project settings.
- **Writer menu** (•••): **Save version** and **Versions**; **Mixer** for the
  whole song, **Project settings…** (name, tempo, meter, key) and **Reorder
  sections…**; **Collapse all sections** or **Expand all sections**,
  **Metronome** and **Writer tour**.
- **Mixer**: one row per track with name, mute, volume and pan, and one for the
  rhythm of a chord track under it. Opened from a section it sets that section,
  or the **Whole song**; opened from the Writer menu it sets the whole song, so a
  track goes silent everywhere with three taps (•••, **Mixer**, mute) and comes
  back with one **Undo**. Where the sections differ the row says **Mixed**, or in
  how many of them the track is muted, until you move something.
- **A song without a project** is only on screen. **Save version**, **Versions**
  and **Project settings…** ask to keep it in a new project or to choose another
  one. The project list asks too when you choose, create or import another one,
  because opening it replaces the song.
- **Section heading**: tap the name to fold the section; bars, repeats and
  **Mixer** are beside it. Its **•••** sheet has **Play from here**, **Add
  track**, **Rename…**, **Move up**, **Move down**, **Move bars to new section…**,
  **Merge with next section…** and **Delete section**, recoverable with Undo.
- **+ Add track**, at the foot of every open section, makes a **Chords** or
  **Notes** track for guitar or piano, a **Drums** track or an **Audio** track
  with one tap. **+ Lyrics** is beside it until the verse has text.
- **Section layout**: a single section fills the available width. Multiple
  sections use two columns at 1100 logical pixels or wider. Chord sheets put
  common actions first and retain all advanced actions. Chord rows use 64-pixel
  filled cells and 44-pixel add slots, growing for lyrics, distinct Save names,
  and larger text. A rhythm shows
  neutral placement strips with accented direction previews
  and groups its 44-pixel 16th steps by the project's canonical beat
  grid (four per quarter-note beat, two per eighth-note beat). Steps can wrap
  within their labelled group on compact screens; no group crosses a bar
  boundary. Open Writer sheets and isolated melody editors follow live theme
  changes while retaining edits.

**Code:** `lib/features/songwriter/songwriter_header.dart`,
`songwriter_menu.dart`, `songwriter_section_heading.dart`,
`songwriter_add_lane.dart`, `writer_project_gate.dart` and
`songwriter_screen_sheet.dart`.

---

## Interactive in-app guide

**Writer tour**, in the Writer's **•••** menu, launches a step-through
**coach-mark tour**: it dims the screen, spotlights one real UI element at a
time (project and versions, play and tempo, sections and tracks, add section)
and shows a tooltip with Back / Skip / Next. It runs only when you ask for it (no
auto-popup), works in portrait and landscape, and skips any step whose target
isn't on screen.

**Code:** engine `lib/ui/core/coach_overlay.dart` (`CoachStep`,
`startCoachTour`); step script
`lib/features/songwriter/songwriter_coach_steps.dart`.
