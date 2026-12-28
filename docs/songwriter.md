# Songwriter

Writer is Muzician's section, chord, and lyric sketch. A song is a list of
**sections** (verse, chorus, … — free, optional labels); each section stacks
parallel **lanes** for harmony, saved voicings, drums, melody, guitar strum,
and audio. Recoverable block content links to a canonical save in the selected
project's Save System; placement and lyrics stay with the Writer block. If a
save and its fallback content are both unavailable, Writer keeps the block
visible as broken rather than inventing replacement content.
Use Writer to shape the song's sections.

Writer is the first workspace on a new install. After startup it restores the
last available content workspace (Fretboard, Piano, Roll, or Writer). Opening
Settings does not change that preference.

## Studio workspace

Writer follows the appearance chosen in Settings. The first row of the header
holds the project's name, which opens the project picker, the version status,
**Undo**, **Redo** and the Writer menu (`•••`); Undo stays available after the
last section is removed. The status says how the song stands against its named
versions and opens them: **Draft** (no version yet), **Saved** (same as the open
version) or **Edited** (different). It is never a warning that the song may be
lost: the active session is saved automatically.

The second row holds play/stop, BPM, time signature, key and **Play along**. BPM
opens the tempo sheet; time signature and key open **Project settings**, where a
new key still requires confirmation. The rows wrap at narrow widths and larger
text sizes, and every control keeps a 44-pixel touch target. Below 360 pixels
Redo moves into the menu, the status is an icon and the key is only in **Project
settings**.

The Writer menu has three groups: *Versions* (**Save version**, **Versions**),
*Song* (**Mixer** for the whole song, **Project settings…**, **Reorder
sections…**) and *View* (**Collapse all sections** or **Expand all sections**,
**Metronome**, **Writer tour**). New projects and imports are in the project
picker.

Only the primary mouse button drags or resizes a melody block. Right-click and
middle-click are ignored on web and desktop.

A section's heading has its name, bars, repeat count, **Mixer** and `•••` in a
compact row, reflowing when space is limited. The `•••` sheet has **Play from
here**, **Add track**, **Rename…**, **Move up**, **Move down**, **Move bars to new
section…**, **Merge with next section…** and **Delete section**, which happens at
once and is recoverable with Undo. Tapping the name folds the section to its
heading plus a one-line summary (bars, repeats, track count); **Collapse all
sections** in the Writer menu does the same for every section. Folding is session
view state only — it is not saved with the project, does not mark the song as
edited and does not enter Undo — and playback entering a folded section unfolds
it.

**Move bars to new section…** moves a chosen bar interval into a new section right
after this one: blocks crossing a boundary are split there (harmony sub-bar segments
and melody notes are partitioned, clipped at the cut as an import cut
would), blocks after the interval shift left, and lane anchors are remapped
onto the new section's lanes. Drums and rhythms repeat their pattern, so each
part of a split block goes on from the bar the pattern had reached: parts that
start on its first bar keep the pattern and its save, the others play a copy
until the pass ends (for a rhythm, the turned copy described in
[What a rhythm plays](#what-a-rhythm-plays); for drums, the bars that are left).
Drums that play less than one pass, such as a long import, get only their own
bars. Only lanes carrying a block inside the
interval are cloned into the new section — a lane with nothing there stays
only in the source (which keeps every lane) — with one exception: a Harmony
lane that a moved Save/Guitar Strum lane anchors to (explicitly, or as a
Save lane's implicit primary) is cloned even when empty, so the moved lane
keeps resolving to the same harmony instead of silently rebinding. A cloned
lane stays on the track it was on (see
[Tracks through the song](#tracks-through-the-song)). The new
section plays once; the source keeps its repeat count and per-verse lyrics.
A move that would cut an audio clip or a pattern-repeating lane is refused
with the reason shown in the dialog, and a successful move is one Undo step.
This is how a long import with no section marks gets broken into manageable
sections: move an interval out, fold the rest.

**Move up** and **Move down** in a track's sheet move it among the tracks of its
kind, in the order the section draws them; the new order persists in the saved
lane `order`, and each tap is one Undo step. Moving a chord track to the top
makes it the primary one.

**Move to section…** in a track's sheet (shown with more than one section)
moves the whole track — same lane ids, blocks at the same bars — to the end of
another existing section. A chord track takes its rhythm and its voicings along,
still anchored to it. It stays the same track of the song, unless the
destination already has that track: then it becomes one of its own. The move is
refused, with the reason in the dialog, when a block of the track, of its rhythm
or of its voicings would end past the destination's length (the destination is
never lengthened implicitly). A rhythm or a voicing lane does not move without
its chord track; an explicitly unassigned Guitar Strum lane travels as-is. One
Undo step.

**Merge with next section…** in the section's sheet appends the next section's
bars to this one and removes it: the second section's blocks are offset by
this section's length, with patterns, canonical saves and block lyrics
untouched, and the merged section keeps this section's id, label, repeat
count and section lyrics (the absorbed section's own section lyrics are
dropped, and the dialog says so when it has any). Two lanes fuse into one
only when they are the same lane by a strict test — same kind and label,
same Harmony instrument and guitar sound, same melody sound, a rhythm that
treats the hit the same way, same volume/pan/mute, and anchors that fuse into
each other or are both unassigned — with the second lane's blocks offset into
it; otherwise the second lane passes over as a distinct lane, its anchor
remapped when its Harmony lane fused. Two chord tracks whose rhythms could not
fuse stay two tracks, each with its own rhythm. Lanes of the same track of the
song look for each other first, and one that cannot fuse becomes a track of its
own; lanes of different tracks fuse only when neither track is in the other
section and the second one is nowhere else in the song. Merging refuses,
with the reason in the dialog: an absorbed section whose repeat is not 1,
a repeating (tiling) lane in either section, a block placed past its own
section's end, an anchor-less Save lane that would silently gain or lose
its implicit primary Harmony lane, and two Guitar Strum lanes assigned to the
same Harmony source, which only a file can hold. Lane orders and section orders
are renumbered; one Undo step restores both sections.

What a section plays is drawn as **tracks**, described in
[Tracks](#tracks). Chord tracks show four-bar rows:
chord, degree when known, linked Save name, and the current verse's lyric.
Filled cells start at 64 pixels and empty add slots at 44; a distinct Save name
or a lyric adds the space its text needs. Larger text scales grow the cells.
Exact Harmony labels remain literal and gain no inferred degree. A single
section uses the available width; multiple sections flow into two columns
only at widths of at least 1100 logical pixels.

Tapping a chord opens its sheet: **Play from here**, **Preview on Fretboard** or
**Preview on Piano**, **Change chord** (with **From library** inside it), **Split
bar**, **Voicings**, **Rhythm** for its bars, **Edit in Fretboard** or **Edit in
Piano**, **Lyrics**, **Rename saved idea…**, **Save a copy to Library…** and
**Delete chord**. A bar with several chords lists them with a **Change** button
each, and has **Change split** and **Merge bar**. The sheet reuses the existing
editor flows rather than introducing a second editor with separate musical state.

Rhythm blocks use neutral strips with accented down/up previews. The rhythm
editor follows the canonical project beat grid:
four 16th steps for a quarter-note beat and two for an eighth-note beat. Beat
groups keep their bar/beat label and 44×44 step targets; steps can wrap inside their group on
compact screens. Groups never cross bar boundaries. The sheet scrolls for longer
patterns and short viewports. Down → up → off behavior is unchanged. Shared
drum editors also group steps by beat and scroll on short screens.

Writer's chord, library, mixer, audio, drum, strum, structure, and melody editors
follow live appearance changes. An open melody Piano Roll keeps its isolated
notes, tool, and snap setting; its rename action and **Bars** stepper edit the
melody name and canvas locally. **Save** or **Update** commits the pattern;
**Save copy** commits a separate variation.

**Mixer** (`showSongwriterMixerSheet`) has a strip per track, in the order of the
section, with volume, pan, name and mute, and one for the rhythm of a chord track
indented under it. The mute of a chord track silences its rhythm too, as the one
in the header does; the rhythm's own mute, volume and pan are for the rhythm only.

- From a section, or from a track's sheet, it starts on *This section*; *Whole
  song* is beside it when the song has more than one. From the Writer menu it is
  the mixer of the whole song.
- In the whole song a track is one strip for all the sections that have it
  (`trackLanes`). Where they differ, volume and pan say *Mixed*, with the thumb
  on their average, and a line under the name says in how many sections the track
  is muted. Opening the mixer writes nothing: a gesture gives all the sections the
  same value, as one Undo step, and the first tap on a mute silences what still
  sounds.

### Tracks

The data model keeps **lanes** (`SongLane`); the screen shows **tracks**
(`SongTrack` in `songwriter_track.dart`), each headed by the same row: follow
button with the kind's icon, name, sound, mute, and `•••`.

| Track | Lanes behind it |
|---|---|
| Chords | A Harmony lane, the Guitar Strum lane that takes its chords from it (its *rhythm*), and the Save lanes anchored to it (its *voicings*) |
| Notes | A Melody lane |
| Drums | A Drum lane |
| Audio | An Audio lane |
| Rhythm | A Guitar Strum lane with no valid chord track, or a second one on the same track |

Chord tracks come first, then voicings whose chord track is gone, notes, drums,
lone rhythms and audio.

#### Tracks through the song

Each section owns its lanes. `SongLane.trackId` says which lanes of different
sections are one track of the song, so that a track can be followed, moved and
brought into another section by what it is and not by its position. The rhythm
and the voicings of a chord track have no `trackId`: they are part of the track
of their Harmony lane. At most one lane of a section plays a given track.

`assignTrackIds` (`songwriter_track_rules.dart`) places every lane that has
none, when a project is read (draft, version, start of the app, import) and
after every edit: section by section, the nth lane with a kind, Harmony
instrument and name is the nth track of the song with them, and the track takes
the id of its first lane, so every read of an older project gives the same
tracks. Names that older versions wrote themselves (*Harmony*, *Beat*,
*Sample*, *Melody*) count as no name; `Harmony 2` counts as one. Nothing else in
the project changes. An older app ignores the field and drops it when it saves;
the next read finds the tracks again.

| Edit | The track |
|---|---|
| **New** in **Add track**, **Duplicate**, a muted melody variation | A new one |
| **In this song** in **Add track** | The chosen one |
| A new section, a lane that **Add to Writer** or a first chord creates | The song's track of that kind, instrument and name that the section lacks, else a new one |
| **Move bars**, **Move to section**, **Merge** | Kept, with the exceptions described with each action |
| MIDI and Guitar Pro import | One per track of the file |
| `muzician-exchange` import | One for the chords |

**Add track** opens with **In this song**: the tracks the section does not have,
with their sound and rhythm. Choosing one adds it with the name, instrument,
sound, volume and pan it has in the nearest section that has it (of two as near,
the one before). A chord track also gets that section's rhythm, over all the
bars. Chords, notes, hits and clips are not copied. One Undo step. **New** holds
the empty tracks.

**In the header.** The name and `•••` open the track's sheet. The button before
the name makes **Play along** follow the track; while nothing plays it also
moves the start to that section. The sound opens a menu: a notes track has its
own (**Piano**, **Clean guitar** or **Distorted guitar**; one from before tracks
had a sound says what its melodies play on), and so has a guitar chord track (see [Sound](#sound)). Piano chords,
drums and audio have one sound, shown as plain text. In a narrow window or with
large text the header leaves the sound to the sheet.
Mute acts on everything the track sounds with, so chords and rhythm go silent
together, as one Undo step; when only one of the two is muted, a line under the
name says which one plays and the button mutes the rest first.

**The track sheet** (`•••`, `showTrackSheet`) has, in order:

- **Follow**, **Mute** and **Mixer** (on this section);
- how it plays: sound, repeat (notes, from ×1 to the bars of the section),
  record or import (audio, in the first free bar), instrument (while the chord
  track is empty and has no rhythm or voicings), **Rhythm** with the name of the
  one it has, and, on a lone rhythm, **Plays…** to choose the chord track it
  takes its chords from; then **Rename…**;
- the blocks of a notes, drums, rhythm or audio track, each opening its own
  sheet; actions on a block live there and not in the track sheet;
- *Arrange*: move up/down among the tracks of the same kind, move to
  another section, duplicate (a chord track with its sound), both with its
  rhythm and its voicings;
- **Delete track**.

An action that cannot run stays in the sheet, dimmed, with the reason.

**Rhythm.** The **Rhythm** row of a chord track, on Guitar or on Piano, opens
the sheet that chooses it (`showRhythmSheet`): **Once per bar**, the rhythms of
the project, the starters, **New rhythm**. A choice is applied at once, as one
Undo step.

- *This section* or *Whole song* says where it goes: every section that has the
  track, still in one step. It starts on *This section*.
- From a chord's sheet (**Rhythm**), or from a free bar of the rhythm, the same
  sheet works on the bars of that chord, with *From bar* and *To bar* to change
  them. Some bars of a rhythm that repeats cannot change on their own: the sheet
  says so.
- **Listen** plays one bar of a rhythm on the first chord of the track with the
  sound of the track (`rhythmPreviewProvider`), and writes nothing. It stops
  when the sheet closes or the song starts.
- **Also play the chord once per bar** is `rhythmReplacesHit` turned round (see
  [What a rhythm plays](#what-a-rhythm-plays)): off for a new rhythm, on for the
  ones made before there was a choice.
- The pencil opens the editor: name, **Listen**, **Clear**, length and steps.
  *Used in N places* counts the tracks the pattern plays in, because an edit is
  heard in all of them; **Edit a copy** gives this track a pattern of its own
  first. On Piano a step is on or off. The length is 1, 2 or 4 bars; a pattern
  of another length, as the ones **Move bars** used to cut, opens as it is and
  keeps its length until another is chosen.

**Once per bar** takes the rhythm off and keeps the pattern in the project. A
rhythm that was never assigned, or whose chord track was removed, is drawn as a
track of its own with **Plays: None** and stays silent until assigned.

#### Sound

A guitar chord track stores its sound in `SongLane.guitarTone`. Without one it
follows **Default guitar sound** in Settings and says *app default*; projects
made before tracks had a sound are all like that and sound as they did. The
header changes the sound of that track only, and a new guitar track is born
with the value Settings has at that moment, so changing Settings later does not
change it. When the track is in several sections the choice opens a sheet with
*This section* and *Whole song*. A track read from MIDI or Guitar Pro says which
instrument it was in the file.

#### Names

A track without a name of its own is called by what it is, *Guitar chords*,
*Piano melody*, *Drums*, *Audio*, with a number from the second of the
song on. The name is computed (`songwriter_name_rules.dart`), the same in the
header, Mixer, Play along and dialogs, and is never saved. The Mixer of the whole
song calls a track by the name given in the first section that has one
(`songTrackName`). Names that older
versions wrote by themselves (*Harmony*, *Beat*…) are shown the same way and
left as they are in the project. **Rename…** holds the given name only; emptying
it goes back to the computed one. For a track of several sections it asks *This
section* or *Whole song*, one Undo step either way.

**Delete track** happens at once, with an **Undo** notice, and removes the
track from every repeat of the section; saved ideas stay in the Library. A
chord track goes with its rhythm and voicings in one Undo step. The first chord
track of a section cannot be deleted.

**Blocks.** A tap edits a block. Its `•••`, shown when the track has several
blocks and the tile has room, or its row in the track sheet, opens the block
sheet (`showBlockSheet`): **Edit**, **Play from here**, **Repeat / reuse…**,
**Placement…**, **Edit performance…** (notes), **Rename saved idea…**, **Make
unique…** and **Delete block**, which is immediate and undoable. Its subtitle
gives the bars, and for notes whether the placement clips the melody or leaves
a silent tail. A block whose melody, pattern, clip or saved idea is gone has a
broken-link button in place of `•••`; the sheet says what is missing and still
deletes the block. Free bars of drums and rhythm tracks are cells: a tap adds a
pattern there. An audio clip keeps the long press as a shortcut to delete it,
with Undo.

### Where the screen's code lives (`lib/features/songwriter/`)

| File | Holds |
|---|---|
| `songwriter_screen_sheet.dart` | The screen: save and import flows, tour, the list of sections, **Add section**, the empty states |
| `songwriter_header.dart` | Title row, transport, tempo and project-key dialogs |
| `songwriter_menu.dart` | The Writer menu |
| `songwriter_section_heading.dart` | A section's name, length, repeats, **Mixer** and menu |
| `songwriter_section_instance.dart` | One pass of a section: its ruler, its tracks in order, voicings whose chord track is gone |
| `songwriter_add_lane.dart` | The foot of a section (`SectionFooter`), the tracks **Add track** offers and what each one creates |
| `songwriter_section_lyrics.dart` | A verse's free text and a bar's verse lyric |
| `songwriter_track.dart` | `SongTrack`: which lanes make a track, its name, and the changes to the whole of it (mute, move, delete, rhythm, follow) |
| `songwriter_lane_header.dart` | What every track shares: its frame, its header and the Play along follow button |
| `songwriter_lane_sheet.dart` | The sheet of a track |
| `songwriter_rhythm_sheet.dart` | The *Rhythm* sheet, for a track or some of its bars |
| `guitar_strum_pattern_sheet.dart` | The editor of a rhythm |
| `songwriter_strokes.dart` | The strokes of a rhythm, drawn small |
| `songwriter_sound_sheet.dart` | The sound of a track and its names |
| `songwriter_track_scope.dart` | *This section* / *Whole song* |
| `songwriter_block_sheet.dart` | The sheet of a block, its placement and reuse dialogs, adding a block |
| `songwriter_harmony_lane_row.dart` | The bars of a chord track: chord and save cells, split and preview |
| `songwriter_block_bars.dart` | The bars of a drums or rhythm lane: block tiles and free cells |
| `songwriter_pattern_lane_row.dart` | A notes track, and a rhythm with no chord track |
| `songwriter_drum_lane_row.dart`, `songwriter_audio_lane_row.dart` | A drums track, an audio track |
| `songwriter_bar_actions.dart` | A bar's action sheet and the split picker |

A bar's action sheet is drawn by `showActionSheet` in `lib/ui/action_sheet.dart`,
the shared sheet for the actions of any object; its rules are in `DESIGN.md`
§ Shared workspace structure. To open another workspace from anywhere, call
`open` on `workspaceNavigationProvider` (`lib/store/workspace_navigation_store.dart`).

---

## Data Model (`lib/models/songwriter.dart`)

| Type | Description |
|---|---|
| `SongwriterProjectSnapshot` | `InstrumentSnapshot` subtype (`type: 'songwriter'`) — `config`, ordered `sections`, Writer-specific per-pattern performance state, the strum-anchor migration marker, and `laneTrackVersion` (0 when the lanes were saved before they had tracks). |
| `SongwriterConfig` | `tempo`, `beatsPerBar`, `beatUnit`, optional `keyRoot` (pitch class) + `keyScaleName`. |
| `SongSection` | `id`, optional `label`, `lengthBars`, `order`, `repeat`, `lanes`. |
| `SongLane` | `id`, `kind` (`harmony`, `save`, `drum`, `melody`, `guitarStrum`, or `audio`), optional `label`, `order`, `repeat`, `blocks`; Harmony lanes carry a fixed Piano or Fretboard identity, optionally with a `guitarTone` of their own; a strum lane stores its selected Harmony source and, in `rhythmReplacesHit`, whether its strokes take the place of the hit; a Melody lane may carry an explicit `melodySound` and, when imported, the file's General MIDI program (`sourceProgram`); `trackId` names the [track of the song](#tracks-through-the-song) the lane plays. These four keys are left out of the JSON when unset, and an unknown value reads as unset. |
| `SongBlock` | `id`, `startBar`, `spanBars` (+ `endBar` getter), canonical `saveId`, and local lyrics/placement; pattern lanes reference their pattern id; legacy content fields and `embedded` snapshot are fallback data. Harmony extras include `chordSymbol`, `chordQuality`, `chordRootPc`, `chordNotes`, and `romanNumeral`. |
| `NotePattern` / `GuitarStrumPattern` | Melody name and `lengthTicks` (normalized to whole bars on a melody save; legacy stored lengths may stay non-bar-aligned until then), pitches, local ticks, durations, and optional millisecond onset offsets; strum direction events on a 16th-note grid. Writer melody performance state is stored alongside the pattern. |
| `WriterMelodyPerformance` | Per-pattern Piano or Fretboard target; Piano uses each note's MIDI key, while Fretboard positions map note IDs to playable strings and physical frets. |

All types are immutable (`copyWith` / `toJson` / `fromJson`). A block resolves to
its valid same-project `SaveEntry` first, then to retained fallback content if
the save is missing or corrupt. An unrecoverable reference remains visibly
broken.

### Block saves, sharing, and section folders

Each Writer section has a managed folder directly under the selected project;
folder identity follows the section ID, so same-named sections remain separate
and section repeats do not create extra folders. Category folders beneath it
group linked saves by lane kind: Harmony, Voicing, Drum, Audio, Melody, and
Guitar strum. Each recoverable source block has one canonical `SaveEntry` and
one link to its section/category. Repeated renderings of the same source block
reuse that link. The Library lists linked entries once under their section,
without the category folders, while retaining one canonical save record.

The app-wide **Default chord instrument for new projects** setting selects
**Guitar** (Fretboard) or **Piano** for projects created through the usual project flow. If it
is unset, that flow asks before creating the first project and stores the
choice in Settings and the project's config. Each new section
starts with one primary Harmony lane using its project's default. Additional
Harmony lanes choose their instrument when created. An empty Harmony lane with
no anchored Save/Voicing lane can change instruments without changing its lane
ID. Existing projects keep their stored default.

**New project** in the project picker creates and selects a separate Save System
project with an empty Writer session. The outgoing project always keeps its
session, bound Save and named versions. A session written with no project open
belongs to no folder and would be replaced, so
`confirmLeavingSongWithoutProject` offers it a project first.

**Import a song**, in the project picker and on the start screen of an empty
Writer, reads a `muzician-exchange` version 1 file
(`.muzician.json`) and opens it as a new project. The file is validated against
the bundled `schemas/muzician-exchange.v1.schema.json`; a wrong `format`, an
unsupported `version`, a schema violation or unreadable text is refused in a
dialog and leaves the current project untouched. Tempo (rounded to whole BPM),
time signature and key become the new project's config. Each file section
becomes a section with a Fretboard Harmony lane; fractional `bars` round up to
whole bars and the remainder stays silent. Chords become one Harmony block per
run of bars, carrying every chord of that run as tick-based
`SongBlock.chordSegments`, so a 1- or 2-beat chord plays on its own beat. Blocks
keep the file's literal chord names and Roman numerals and carry no chord root or
quality, so nothing is renamed or re-derived. A cell lays its sub-bar chords
side by side, each as wide as it lasts, over a beat strip
(`barChordSlots` in `songwriter_bar_split_rules.dart`, drawn by
`SplitBarChords` in `songwriter_split_bar.dart`); a cell too narrow for a
one-beat chord stacks them with their start beats. The preview and play along
show imported names literally, as the cells do.

A bar can also be split in the Writer (**Split bar**, issue #28):
`splitHarmonyBar` turns any Harmony block — plain, imported or already split,
one bar or several — into `chordSegments` grouped by whole beats per bar
(`barSplitPatterns`, read back by `blockSplitPatternOf`), each a copy of the
chord sounding at its start (with its realized pitches as `midiNotes`, its
`authored` flag, saves and file numeral); an empty bar is added and split in
one history group, then the UI asks for each part's chord in turn; `updateHarmonySegment` sets one part's
chord from the chord sheet and builds its voicing with
`_buildHarmonyChordSnapshot`, storing only the pitches; `mergeHarmonyBar` keeps
the first part's chord through `updateHarmonyBlock` and clears the segments in
one history group. These segments are `ChordSegment.authored`: their names
follow the spelling preference and `_recomputeNumerals` re-derives their
numerals on a key change, while imported segments (not authored) stay literal
until `updateHarmonySegment` makes one authored (dropping its library saves).
Playback and play along skip a segment that only holds the previous chord on
inside a bar (`continuesPreviousChord`), so a split does not add strikes.
`setMeter` and `syncProjectConfig` refit segments with `remapSegmentsForMeter`
(parts keep bar and beat, bar-line ends follow the bar, parts past the new end
are dropped). `updateHarmonyBlock` clears a lone segment, so **Change chord** on
an imported single chord replaces what plays.
The block keeps its canonical Save; `_applyCanonicalSnapshots` copies Save
content with `copyWith`, so the segments survive reconciliation.

Import needs no open project: a file is a whole song, so it creates its project
whether a project, the Dump or nothing is selected. Leaving the Dump or a
project keeps its sketch; a song written with no project open is offered one
first, as **New project** does.

Every distinct chord becomes exact Harmony saves in an **Imported chords**
folder of the new project, so it appears in the Harmony library and the Save
System: a **Piano** save of its `midi` pitches (each pitch once, on the
smallest of the 49/61/88-key ranges that holds them) and, when the file's
tuning matches a Fretboard preset (FACGCE, DADGAD, standard and the others), a
**Fretboard** save of its `voicing` with the file's `capo`. Repeated chords with
the same shape share a save; a second shape of the same name on one instrument
is saved as `Name (2)`. Each segment lists its saves in
`ChordSegment.librarySaveIds`, and they are canonical: playback and Guitar
Strum sound the save for the lane's instrument (then the other one), falling
back to the file's `midi` when both are gone. A tuning with no preset adds
Piano saves only; a voicing behind the capo, past fret 24 or with two notes on a
string adds no Fretboard save, and pitches outside the 88 keys add no Piano
save. The import confirmation names what was left out; every chord still plays
from the file. The sheet of a bar with several chords gives each one a
**Fretboard** and a **Piano** button: they load that shape — with its tuning and
capo on the Fretboard — into the instrument tab to look at, without a linked
edit. **Change chord**, or **Change** beside one of several, replaces an imported
chord with a Writer chord; the others stay as the file wrote them.

### Import a MIDI file (`.mid` / `.midi`)

**Import a song** also accepts a Standard MIDI File and opens it as a new project
(`importMidiFile` in `midi_import_rules.dart`, reading with `dart_midi_pro`;
the flow picks by extension in `songwriter_import_flow.dart`). The shared step
"tracks of notes on the Writer grid → sections of at most 32 bars"
(`buildWriterProjectFromNoteTracks` in `writer_note_tracks_import_rules.dart`)
is reusable by other note-based importers. Sorting in both files goes through
`stableSorted`, so the same file always gives the same project.

What is kept: the tempo, the first time signature (by time, not by track
order) and the first key signature become the project config; each track (and
each channel of a multi-channel track) with notes becomes a Melody lane named
after its track name; channel 10 becomes one Drum lane, GM notes mapped to the
8 Writer drum lanes (35/36 kick, 37/38/40 snare, 39 clap, 42/44 closed hat, 46
open hat, 41/43/45 low tom, 47/48/50 high tom, 49/57 crash); the first GM
program of a channel picks the lane sound (24–28 and 31 clean guitar, 29–30
distorted guitar, 32–39, the basses, clean guitar, otherwise piano) and stays on
the lane as `sourceProgram`; the first channel volume (CC7) above 0 and
the first pan (CC10) set the lane's volume and pan (a CC7 of 0 is skipped so a
channel silenced before it plays does not import muted); markers name sections.
A song longer than 32 bars is split into sections of at most 32 bars (a marker
also starts a new section, at its nearest bar, up to `writerImportMaxSections`
= 32 sections; later markers are ignored and counted), and a note held across a
section boundary is split in two so every note sits on the right bar and tick
of its own section.

What is lost, and listed in the summary dialog after the import (each with a
count where there is one): the tempo map (the project uses the time-weighted
average, limited to 20–300 BPM), later time-signature changes and later key
changes; resolution finer than the grid (4 steps per beat, so swing, triplets
and 32nds are rounded: the count is over the file's notes, drums included, and
the headline says how many of them are in the project); velocity, pitch bend,
aftertouch and controllers other than CC7/CC10; notes outside the Roll range
(21–108); drum notes with no Writer lane (ride, rim, cowbell…); repeated notes
on the same pitch and step and drum hits on the same lane and step (merged);
notes cut short where the same pitch starts again or at the 256-bar limit; and
everything past 256 bars. x/2 meters are counted in quarters and even x/16
meters in eighths (said in the dialog); a meter with no Writer equivalent falls
back to 4/4 with a notice. Chords are not in a MIDI file and are not detected:
the dialog says so, and no Harmony lane is created. A file that is empty, not
MIDI, damaged or truncated, SMPTE-timed, format 2, or without importable notes
is refused in a dialog that says the current project is unchanged.

The picker filters by `json`, `mid`, `midi`, `gp`, `gpx`, `gp3`, `gp4` and
`gp5`. Whether that lets a `.mid`, `.gp`, `.gpx`, `.gp3`, `.gp4` or `.gp5` be
chosen on iOS and Android has **not been verified on a device** (no iOS SDK on
the development machine). `isMidiImportFile` also recognises an `MThd` header
when a name says nothing, but that is only a programmatic fallback (and for
pickers that ignore the filter), not a user path past the filter. Switching the
picker to `FileType.any` with a content check is a possible follow-up.

### Import a Guitar Pro file (`.gp` / `.gpx` / `.gp3`–`.gp5`)

**Import a song** also opens a Guitar Pro 6, 7 or 8 file (`.gpx` = GP6, `.gp` =
GP7/GP8) or a binary Guitar Pro 3, 4 or 5 file (see below) as a new project (`importGuitarProFile` in
`guitar_pro_import_rules.dart`; the containers are unpacked in
`guitar_pro_container_rules.dart`; the flow picks by extension in
`songwriter_import_flow.dart`). The reader is written in-house from the formats
observed in real files — no third-party GP reader is used or ported (the one
evaluated, `dart_gp_tab_reader`, is LGPL-3.0; Muzician is MIT) — on `archive` +
`xml`. It hands tracks of notes to the same shared step as MIDI
(`buildWriterProjectFromNoteTracks`), so sections, limits and their counts are
the same.

**Containers.** `.gp` is a zip whose score is `Content/score.gpif`. `.gpx` is
not a zip: it is a `BCFZ` bit-compressed stream wrapping a `BCFS` file system
(4096-byte sectors) that holds `score.gpif`; both layouts are described in the
header of `guitar_pro_container_rules.dart`. The score is GPIF XML in both. The
file is capped at 32 MB and the unpacked score at 32 MB (the largest real score
seen is 850 KB). The cap is applied to the bytes actually unpacked, not to the
size a header claims: a zip entry is inflated into an output that refuses to
grow past the cap (a header that understates its size cannot defeat it), and a
`BCFZ` length or a `BCFS` entry size over the cap is refused up front. The XML
is parsed with `package:xml`, which resolves only the five built-in entities:
a DOCTYPE entity (external or not) stays literal text, so there is no file or
URL access and no entity expansion (pinned by tests). **Known limit:** the import
runs synchronously on the UI isolate; a score near the cap blocks the UI while it
unpacks and parses (a real one takes about 0.1–0.2 s). Moving it to an isolate is
a possible follow-up.

**Binary Guitar Pro 3, 4 and 5** (`.gp3`, `.gp4`, `.gp5`; header `FICHIER GUITAR
PRO v3.00` / `v4.00` / `v4.06` / `v5.00` / `v5.10`) have no XML: they are a byte
stream of versioned structures, read by `readGuitarProBinary` in
`guitar_pro_binary_rules.dart` (layout in its header comment), written from the
bytes observed in real files and checked against another reader's output on the
same files as a behavioural oracle only (no code, comments or structure taken
from `dart_gp_tab_reader` or any LGPL/GPL reader). Both readers fill the same
intermediate score (`guitar_pro_score_rules.dart`: tracks, bars, tempo marks,
raw notes with string/fret) and one mapper, `mapGuitarProScore`, builds the
project and the report, so the preview and the option to keep the current tuning
are the same for every version. Differences from the XML formats: a version-3
chord diagram, the mixer-change layout and the track block differ per version
and are skipped by size; the strings of a file are listed highest first and are
converted to the shared lowest-first order; a version-5 bar has two voices
(merged on the lane); a tempo set by a mixer change on a beat is a tempo mark;
a percussion track's fret is the General MIDI drum note. A tied note takes the
fret of the note before it on that string, as the file stores none. Every beat
length is kept as an exact fraction of a tick, so tuplets add up without drift
before the grid rounding.

**Refused:** a version line outside the five above (names the version found),
a file that is truncated or has implausible counts (bars over 16 384, tracks
over 64, a note on a string the track does not have), one with no notes. Each
is a dialog that says **Your current project is unchanged.**

**Repeats.** The close byte is read as the number of repeats after the first
play in versions 3 and 4 (1 = twice) and as the total plays in version 5
(2 = twice). **This is an assumption, not confirmed against Guitar Pro's own
play count:** the only evidence is that the same one-repeat test score saved in
the three versions stores 1, 1 and 2. The dialog shows the final count of each
repeat kept ("“Verse” plays 2 times"), so a wrong reading is visible; the shared
step limits any count to 32. Alternate-ending bars are counted (the flag), not
modelled.

**Notes.** A note's pitch is its `Midi` property (GP7/8), `Octave`·12 + `Tone`
(GP6 notes with no string), or the track's tuning + `Fret` + capo; the three
agree wherever a file states more than one (checked note for note on a GP8 file
and the GP6 export of the same song). Durations are 960 ticks per quarter in
the file and are rounded to the Writer grid (4 ticks per beat), with dots and
tuplets applied first; a tie joins the note it continues, across bars too; all
the voices of a bar go on the track's lane (the same pitch on the same step
once). Grace notes take no time and are left out (counted).

**String and fret.** A track whose sound is a guitar (General MIDI 24–31, or no
sound named) and whose open strings are one of the six-string Fretboard
presets keeps each note's position in `WriterMelodyPerformance
.fretboardPositionsByNoteId` (`stringIndex` 0 = highest string = GP's last;
`fret` = pitch − open string, the physical fret, so a capo counts), with the
lane's instrument set to Fretboard. Positions are valid for the Fretboard's
current tuning only (`isValidFretboardNotePosition`), so after the import the
app sets the **Fretboard to the tuning most positioned notes use** and the
dialog says so; two guitars in different tunings are both stored, and the
dialog names each lane's tuning. Everything else is imported **by pitch only**
and said in the dialog:

- a note with **no string and fret in the file** (GP6 stores voice, keys,
  strings… that way) is imported with its exact pitch and **no Fretboard
  position** — never dropped and never turned into string 0 / fret 0;
- a note that has a string and fret but sits on a non-guitar track, a
  non-six-string tuning (a bass, a seven-string) or a tuning that is not a
  preset, or a fret past 24;
- a note with neither a pitch nor a usable string and fret is skipped (counted).

**Percussion** tracks become one Drum lane through the General MIDI map shared
with MIDI. GP7/8 give the drum as `Midi`, or the articulation's output number;
GP6 gives an `Element`/`Variation` pair, mapped through a table observed on a
real file (kick, snare, toms, closed/open/pedal hi-hat, crashes, ride); a hit
on a drum outside the table is dropped and counted, as is a drum with no Writer
lane.

**Config and structure.** Tempo: the time-weighted average of the tempo
automations (the number of changes is reported; a tempo counted in a beat other
than the quarter note is used as is, and said). Time signature and key: the
first ones win (x/2 and even x/16 are rewritten like MIDI; later changes are
counted). Every file bar is one Writer bar: a bar in another meter keeps its
place, and notes starting past the end of the project's bar are dropped
(counted). A rehearsal mark (`Section` text, or its letter) names a section.
A repeat open/close whose bars are exactly one section (the importer starts a
section at each end of a repeat of up to 32 bars) becomes `SongSection.repeat`
= the repeat's play count, **limited to 32** (the section view's maximum; playback
unrolls repeats, so a corrupt count must not run away; a limited count is
reported); a longer repeat, or one split by a mark, plays once (counted);
alternate endings (1st/2nd time) are not modelled: their bars are counted and
all play in order.

**Assumptions not confirmed on real files** (generated fixtures only): that a
`Repeat` element's `count` is the total number of plays (2 = twice; a close with
no usable count is read as twice) — neither real file has a repeat, so a wrong
reading would be off by one; that a GP7/8 `Midi` property already includes the
capo (every real note here has capo 0; on GP6 the capo is added to the fret), so
the capo is tested with fixtures only and a real capo'd file has not been seen;
that tempo unit 2 is the quarter note (the only unit in the real files; another
unit is used as is and said). The GP6 drum table comes from one real file pair.

**The preview** opens before switching projects. Choose a section and a part
to follow, then create the full project in Writer or start practice. It shows
the headline; **How it came across** (not
losses: the Fretboard tuning change, notes kept by pitch only, ties joined,
repeats that became a repeat count); **Not carried over** (the losses). The
tempo line gives the file's first tempo, its range and the average the project
uses. **Keep** opts out of changing the global tuning. Tuning and practice
choices apply only after the project is created. Strings and frets stay in
the project and show whenever the Fretboard is on the matching tuning.

**Lost, listed in the dialog:** tempo, meter and key changes, tuplets and fine
timing (rounded), grace notes, notes past the project's bar, drum sounds with
no lane, plus the same counts as MIDI (out-of-range, merged, cut short, markers
ignored, 256-bar limit). Bends, slides, hammer-ons, harmonics, vibrato, dead
notes, dynamics, lyrics, mixer and effects (RSE) are not imported, voices are
merged, no chords are detected (no Harmony lane), and lane volume and pan are
not read.

**Checked on real files** (outside the repo): `full-song.gp` (GP 8.1.4) and
`full-song.gpx` (GP 6, the same song) import to the same project, note for note
and position for position, on 11 lanes and 96 bars; the 982 percussion notes of
the GP6 file against 1106 in the GP8 one are 124 tambourine hits that exist only
in the `.gp`. Tests build their own `.gp`/`.gpx` files in code
(`test/support/guitar_pro_fixtures.dart`) and their own binary `.gp3`/`.gp4`/`.gp5`
files byte by byte (`test/support/guitar_pro_binary_fixtures.dart`).

**Checked on real binary files** (outside the repo; third-party test scores are
not committed): 41 files in versions 3.00, 4.06, 5.00 and 5.10 (the sample
`Demo v5.gp5`, 5 tracks, 49 bars, plus per-feature scores for chords, effects,
ties, repeats, alternate endings, voices, tempo and key changes) read to the
same bars, time signatures, repeat counts, tuning, capo, instrument, and every
note's bar, start, string, fret and duration as the oracle (durations and starts
within 1 tick on tuplets); `Demo v5.gp5` imports 1925 notes (761 + 126 + 9 + 389
on four guitar/bass tracks and 638 drum hits, 2 grace notes), of which 1239 pitched
notes after 46 ties are joined, 849 with a Fretboard position in Standard tuning,
638 drum hits, 6 sections and 1 repeat kept, tempo 165 → 160 average with 2 changes.
No real `.gp4` with version 4.00, nor a `.gp3` with a version-3 mixer change or
bend, was available: those layouts follow the real 4.06 and 3.00 files and the
fixtures only.

**Add chord** creates one Harmony block and one linked `HarmonyChordSnapshot`
in that section's Harmony folder. The snapshot keeps the Writer chord and its
native Piano/Fretboard realization together. No separate visible Save block is
created for the chord. Harmony library choices must match the lane instrument.
The block action sheet opens its native Piano or Fretboard editor, and
**Preview on Fretboard / Piano** draws the bar's chords read-only in a dialog:
the bar's own shape first, then common alternatives
(`songwriter_chord_preview_rules.dart`). Exact Piano
or valid Fretboard Chord selections also become Harmony, retaining the chosen
name and native notes even without recognition. They appear in the Library
and offer **Change chord**, with **From library** inside it. Root, quality, and Roman
numeral remain absent until the user explicitly chooses a chord; theory and
voicing suggestions require that identity. Exact Harmony playback retains
octaves and instrument positions in Writer and strums.
Free Fretboard selections remain savable and loadable for exploration but
cannot be imported into Writer or used in its playback. Chord selections
must have one valid position per string; a mode change does not remove
duplicate-string notes automatically.

Editing a shared Harmony save warns when it is linked in multiple places and
offers **Update all placements** or **Save a copy to Library…**. Updating all
changes the canonical save. Saving a copy puts the complete
composite in a manual Save in the project root and leaves Writer blocks and
links untouched; use **Change chord** › **From library** in Writer to bind it
to one placement. Replacement preserves that block's bar, duration, repeats, and local lyrics.
Both a fresh instrument selection and a reused Harmony Save retain the lane's
position and primary identity, preserving dependent Save and strum targets.
An exact-note replacement validates the newly selected native notes, including
their register, rather than the old realization. A refused handoff says why in
the sheet, which stays open.
The bar sheet of a chord offers **Save a copy to Library…**; **Make unique…**
keeps its detach behavior for other Writer block and Save-lane kinds.

Deleting a Harmony lane also deletes its dependent Save/Voicing lanes in the
same undoable change. A Save/Voicing lane with a stale explicit anchor stays
visible in its own unresolved row and offers only compatible Harmony lanes for
repair; it never falls back to the primary lane. Tap a Save block there to edit
it in its native instrument when that editor is available, or choose **Delete
voicing**. The row's bin deletes the whole lane, with Undo.

A Guitar Strum lane uses one explicitly selected Harmony source.
Within a section, each source can be assigned to only one Guitar Strum lane.
**Plays…** lists only the chord tracks without a rhythm. An unassigned strum
lane reserves nothing.
A strum lane can be added only when an unused source exists; it starts assigned
to the first one on Guitar, or else to the first one, so it plays at once. The
same holds for the lane that **Add to Writer** creates for a saved strum block:
in a section with no Harmony lane, nothing is added and a message says what is
missing. Selecting the primary lane still stores its ID. If its saved source is
removed, or it was never assigned, it is a track of its own, silent until
repaired, and never follows the primary lane. A strum lane assigned to a Piano
lane before pianos had rhythms has no `rhythmReplacesHit` and stays silent in
the same way; assigning it again, or changing the instrument of its source, sets
the field and it plays. A legacy null
anchor is migrated once from the old primary-Harmony rule only when that source
resolves to Fretboard. If it resolves to Piano or is absent, the anchor stays
unassigned; a versioned null anchor stays unassigned when a guitar lane is
added later.

Fretboard and Piano saves made outside Writer stay in the project folder
chosen for them as ideas. **Add to Writer** promotes an eligible native idea to a Harmony Save
under the same ID and folder; all placements share edits until one is made
unique. Existing Save/Voicing links retain that native realization. Writer-created
saves live in a section folder while linked. Removing their last block moves
them to the project root. Manually created saves keep their original folder.
Managed section folders cannot be directly renamed, moved, or deleted in the
Library. The Writer Section blocks view and the instrument Library can rename a linked save; the new name applies to every placement that
uses it. Remove or reposition its Writer block through Writer. Using a saved
Writer-native block restores its pattern or clip data and copies its default
lyrics into the new placement once; later lyric edits remain local.
`WriterBlockSnapshot.defaultLyrics` stores that initial seed, so edits to one
placement do not change what another new placement receives.
The block sheet of a linked block exposes **Rename saved idea…** and **Make
unique…**; see [Tracks](#tracks).

## Rules (`lib/schema/rules/songwriter_rules.dart`)

The chord wheel requires exactly seven scale degrees. With a pentatonic, blues,
whole-tone, diminished, or unsupported scale, **Change chord** opens the existing
root/quality picker directly while retaining the project key. A configured key
is never presented as missing merely because the wheel cannot represent it.
Wheel chord symbols and Roman numerals follow the device's text-size setting.
Each of the seven degrees exposes a labeled accessibility action that selects
the same chord as its visible wedge.

The key, chord tools, and musical previews use the global Sharps/Flats preference.
Custom Save names and exact Harmony labels stay literal; recognized slash chords
preserve their bass note when displayed in either spelling.

| Function | Purpose |
|---|---|
| `romanNumeralFor(chordRootPc, quality, keyRootPc?, keyScaleName?)` | Diatonic Roman numeral for a chord in a key, or `null` (no key / non-diatonic). Cased by quality (`dim` → `vii°`, minor → lowercase). |
| `resolveSnapshotChord(snapshot)` | The chord a save block resolves to, for degree display: prefers the snapshot's explicit `pendingChord`, else detects one from `selectedNotes` via `detectFirstChord`. Returns a `ResolvedChord(rootPc, quality, symbol)` or `null`. |
| `saveBlockRomanNumeral(snapshot, keyRootPc?, keyScaleName?)` | Convenience: `resolveSnapshotChord` + `romanNumeralFor`. The Roman numeral a save block maps to in the key, or `null`. |
| `blocksOverlap(existing, candidate)` | Half-open overlap check within a lane; touching edges and gaps are allowed; self (same id) ignored. |
| `makeSection` / `makeLane` / `makeSaveBlock` / `makeHarmonyBlock` | UUID-stamped factories. |
| `flattenedBarCount(sections)` | Total bars after expanding section repeats (Σ `lengthBars * repeat`). |
| `laneNaturalLength(lane)` | Lane pattern length = max `block.endBar` (0 if empty). |
| `tileLaneBlocks(lane, sectionLengthBars)` | Expands a lane's blocks, tiling the pattern `lane.repeat` times from bar 0, clipped to the section length (a placement starting at/after the section end is dropped; a block spanning past the end is kept). |

Which lanes are one track of the song is in `songwriter_track_rules.dart` (see
[Tracks through the song](#tracks-through-the-song)):

| Function | Purpose |
|---|---|
| `assignTrackIds(project, projectDefault)` | Gives a track to the lanes that have none; returns the same project when there are none. |
| `trackAnchor(section, lane)` | The Harmony lane a rhythm or a voicing lane is part of, or `null` for a lane that is a track of its own. |
| `laneTrackId(section, lane)` / `laneOfTrack(section, trackId)` | The track of a lane, and the lane of a track. |
| `songTracks(sections)` | The tracks of the song in the order they first appear, each with the sections it is in and the nearest one to a given section. |
| `trackLanes(sections, section, lane)` / `changeTrackLanes(project, …)` | The lanes a gesture on the *Whole song* reaches, a rhythm through its chord track, and the change to all of them. |
| `trackContinuation(section, lane)` / `trackRhythmPattern(section, lane)` | The empty lane that goes on with a track in another section, and the pattern its rhythm plays. |

### Repeat semantics

Playback flattening expands **section** repeats (whole section loops N×) and **lane**
repeats (the lane's block pattern tiles N× from bar 0, clipped to the section).

### Melody and guitar-strum lanes

Melody blocks point to named, reusable patterns. At an empty bar, choose **Use
existing pattern** to place another block linked to a selected pattern, or
**Create new pattern** to start one in Piano Roll; reuse preserves the shared
pattern and its performance mapping, including A–B–A–B arrangements. A melody's
length is derived from its last note and stored in whole bars, with a one-bar
minimum. In the melody editor, the **Bars** stepper extends the Piano Roll
canvas from 1 to 32 bars and cannot shrink below the bar containing the last
note; the rename action changes the pattern name. **Save** or **Update** applies both the name
and notes and quantizes the stored length to the last-note bar. A note ending
inside a bar still occupies that whole bar, with silence after it. Changing
Bars or shortening a placement never deletes notes. The melody Piano Roll locks
its tempo and time signature to the project, so Bars and the saved project bars
cannot diverge.

**Explore** uses the roll's current selection or the notes overlapping a
pattern bar, without writing instrument or Writer state. Suggestions use
the same pitch containment and key filter as instrument voicings. A
populated block's **Save copy** stages a new muted Melody lane, an
independent pattern and canonical Save in one Writer journal transaction.
Its full length must fit at the source start bar. A single undo removes the
placement without deleting the reusable Save. Valid original fingering
positions are retained for unchanged notes.

The block's `spanBars` is shown separately against the section's total bars. A
placement is a bar-aligned window over the melody: a new block uses the
melody's full bar count when that placement is valid, and may be shortened to
fit or rejected if no valid placement is available, even when bars appear
free, because existing automatic repeat origins must be preserved. A
bar-aligned melody limits placements to its last-note bar. An older
non-bar-aligned stored length may use its rounded-up bar count for placement
validation and creation until the next melody save normalizes it. A placement
may shrink to any whole bar but cannot extend beyond that placement limit.
Shortening clips playback at the placement edge while every note remains
stored. Adding a Melody lane creates a one-bar pattern and a one-bar placement;
on the first save after notes are added to that empty pattern, the placement
expands to the melody's full bar count when the whole span fits the section and
lane. This first-save rule runs in the Writer store and applies whether notes
were authored from the placement tile or through **Edit performance…**. Every
save also normalizes the stored length to whole bars. Later saves never resize
placements. A placement longer than the melody
(typically retained from an older project) keeps its occupied bars, plays the
melody once, and then shows a silent tail instead of looping. It may move only
with its unchanged span; any resize must end within the placement limit. A
later length edit to a reused pattern does not resize its existing blocks.
Legacy melodies stored longer than 32 bars keep their notes, but playback and
the silent-tail cue stop at bar 32; notes in the hatched bars after that are
inaudible until the melody is saved again within the 32-bar editor cap.

The Melody timeline wraps every four bars with numbered rows and continuation
segments. Blocks show a non-interactive miniature piano roll: horizontal notes
follow the placement's single-pass window and clipped edges, with consistent
pitch height across rows, below a separate name strip. A diagonal hatch and
summary mark bars occupied by a silent tail after the melody ends. Linked
previews refresh together; missing patterns and missing or incompatible
canonical Saves show a warning, not cached notes. Edit notes in Piano
Roll, not in the preview. Drag the final edge in whole bars to resize;
resizing stops at the placement limit: the last-note bar for normalized
melodies, or the rounded-up stored length for legacy non-bar-aligned patterns
until their next save. An over-long legacy placement can shrink directly to a
valid span, and moving it without changing its span keeps the occupied bars.
Releasing creates one undo step while cancelling leaves the placement
unchanged. Hold the drag near the top or
bottom of the Writer sheet to scroll to additional rows. The block's
sheet also offers **Placement…** to move or resize without a gesture; it
explains the melody limit when the requested length exceeds it. The sheet's
subtitle says whether the window clips, plays once, or has a silent tail.
Automatic lane repeats are marked as repeats and reserve their occupied bars;
their visible occupancy is clipped at the section edge. Placement changes also
cannot shift or remove existing automatic repeat origins by changing the lane's
natural period; the placement dialog explains repeat conflicts. Lower the
track's **Repeat** first, in its sheet, if needed. **Repeat / reuse…** selects an
available starting bar in the same lane and creates a linked placement. Reuse
copies the source placement's span, capped by the melody's placement limit and
the free space at the chosen start; it does not force the full melody length, so
a short window can be repeated as-is. A free start can still be rejected if no
span preserves existing repeats. Missing patterns and missing
or unresolved canonical Saves cannot be repeated. Reuse shares the pattern and
canonical Save, so shared edits affect both placements; **Make unique…** detaches
only the selected placement. Resizing does not alter the shared pattern. A
separate edit button and block actions remain available on narrow screens.
Missing references stay visible with a recovery action. **Delete block**
removes an authored placement and its own automatic repeats, but refuses to move
another block's repeat origins. A clipped block can be dragged back inside a
shortened section. Incompatible canonical Saves remain unchanged and cannot be
edited or made unique through the incompatible placement.

Each melody pattern has one Piano or Fretboard performance target. Piano
positions use the note's MIDI key. Fretboard positions store a playable string
and physical fret per note and must match the note's pitch under the current
tuning, capo, and fret count. The target and positions persist with the Writer
session and in canonical Writer block saves, so reopen and reuse preserve them.
The target chooses the physical view and mapping independently of the Melody
lane's **Sound**: Piano, Clean guitar, or Distorted guitar. Newly created Melody
lanes default to Piano, or to Clean guitar for a guitar track. Older lanes without
an explicit sound show the sound they play: each pattern's performance target
chooses piano or guitar, and guitar uses the shared device tone until a sound is
chosen. An explicit choice affects
only that lane, not the global guitar tone or performance mapping, and takes
effect on the next transport start. Positions follow a note through Piano Roll
edits by note ID and MIDI pitch; a removed or pitch-changed note must be mapped
again. The selected instrument
performance view and position editing are blocked if any note is outside the
current Piano range or Fretboard's playable positions; Piano Roll remains
available to correct notes. These Writer-only mappings are kept beside the
shared `NotePattern`, not added to the shared pattern schema.

Guitar-strum placements must stay within the section and not overlap authored
blocks in their lane; Melody's repeat-aware restrictions do not apply. Strum
blocks open a 16th-note grid with down, up, and off steps. Each tile previews
the pattern's ordered down/up events. A strum lane uses its explicitly selected
Harmony source; an unassigned or invalid source stays silent until repaired,
including when the primary Harmony lane changes. If the selected source has no
chord at a step, the strum is silent. When a melody or strum voice reaches the
edge it is clipped at, its duration is shortened by its onset delay so its
release stays inside the clipped window.

#### What a rhythm plays

`SongLane.rhythmReplacesHit` on the strum lane says how the strokes and the
once-a-bar hit of the chord track go together. Null is what every rhythm made
before the field has, so those songs sound as they did. A rhythm chosen in the
*Rhythm* sheet has `true`.

| `rhythmReplacesHit` | Chords on Guitar | Chords on Piano |
|---|---|---|
| null | Hit on every bar, plus strokes of half a beat at most | Hit only: the rhythm is silent |
| `false` | As null | Hit on every bar, plus chords of half a beat at most |
| `true` | Strokes only, each ringing until the next | Whole chords only, each held until the next |

With `true`:

- the hit is left out of the bars a block covers, when its pattern has at least
  one stroke; a bar of rest inside such a pattern is silent. Bars without a
  block, a pattern without strokes and a muted rhythm keep the hit
  (`barsWithoutChordHit`);
- a stroke rings until the next one of the lane, also across blocks and pattern
  passes, for one bar at most, and never over a hit that comes back or past the
  end of the chords;
- voicings keep their own hits.

On Guitar the chord tones start 12 ms apart, in the direction of the stroke. On
Piano they start together, whatever the direction.

**Changing a rhythm.** `songwriter_rhythm_rules.dart` gives a chord track a
rhythm in a whole section or in some of its bars (`assignRhythm`), takes it off
(`removeRhythm`), brings the hit back (`setRhythmReplacesHit`) and copies a
pattern to edit it for one track only (`copyRhythmPattern`). The bars outside
the range keep playing what they played: when the range ends inside a pattern of
several bars, what follows starts on a copy turned to that bar (*Folk from bar
2*) and goes back to the original, and its save, at the next pass. Only a stroke
still ringing at the start of the range is cut there. Some bars of a lane that
repeats cannot change on their own; the refusal says so. `starterRhythms` writes
four patterns for the project's meter (*Every beat*, *Eighths*, *Off-beat*,
*Folk*); one enters the project only when a track takes it. With `wholeSong` each
of these, and the sound, reaches every section of the track in one Undo step.

`rhythmPreviewEvents` (`songwriter_rhythm_preview_rules.dart`) flattens a copy of
the project with only the track, its first chord and the rhythm to hear, so
listening uses the same rules as the song and leaves the project alone.

All Writer ticks share one tempo conversion: four ticks per quarter note, or
`60,000 / (tempo × 4)` milliseconds per tick. The time signature sets the
number of ticks in a bar, not the wall-clock duration of a tick. At 120 BPM a
4/4 bar lasts 2 seconds and a 6/8 bar (12 ticks) lasts 1.5 seconds. Writer
playback, audio clip placement/seek/length, and WAV note positions use the same
conversion. Sub-tick onset offsets and boundary duration trims are preserved
when editing Writer note patterns.

### Play-along practice (`lib/schema/rules/songwriter_play_along_rules.dart`)

`songwriterPracticeProvider` holds the session-only play-along options; they
reach `startPlayback` only while play-along is open. Count-in runs one bar of
metronome on the transport clock before the first tick and publishes
`SongwriterPlaybackState.countInBeatsLeft`. A practice tempo scales the tick
(`practiceTickDuration`) and drops audio clips. **Loop** is read live at
each section-pass end (`practiceLoopJumps`) and moves the tick, the event cursor
and the clip cursor back to the pass start. **Mute** (the chords) flattens
`withChordLanesMuted(project)`, a copy; the stored lanes keep their mute.
The panel follows one track of the song. `playAlongFollowOptions` lists the
choices, each track once: Notes, Drums, then Chords, a chord track with its
rhythm and voicings as one entry; never Audio, or a rhythm or voicings without
chords. `PracticeOptions.followedTrackId` holds the choice and
`playAlongFollowed` resolves it (`playAlongFollowedProvider`): a section without
that track stays empty and never shows another one. Until a track is chosen, or
when the song no longer has it, the stored kind and place count: a Notes or
Drums track of the song, or, for chords, each section's lane at that place, else
its primary one. A kind the song lacks falls back to Notes, Drums, then Chords.
`playAlongLane` gives the lane to read in a section, and `playAlongTimeline` its
chords, sub-bar segments included. The panel shows them in the
session view of `PracticeOptions.followedView` (`PlayAlongView`, filtered by
kind with `playAlongViewsForKind`). For a chord track with a rhythm somewhere in
the song (`playAlongHasRhythm`) the strokes of the current bar are drawn under
Now and Next (`playAlongStrokesAt`), *Once per bar* where the bar has none; only
that row listens to the tick. Melody and Drum scenes read the read-only
per-lane timelines of `songwriter_play_along_notes_rules.dart`
(`playAlongMelodyNotes`, `playAlongDrumHits`, equivalent to
`flattenPlaybackEvents` for the same lane), the fretboard scene its
`fitFretboardPositions`, and the drum sequencer the block holding the tick
(`playAlongDrumSequencerAt`); viewing a lane never changes its sound. The
panel's beat strip reads
`playAlongBeatTickProvider`, which changes once per beat.

### Playback audio (`lib/schema/rules/songwriter_playback_rules.dart`)

`flattenPlaybackEvents(project, saves)` turns the whole project into a sorted,
tick-indexed event list the transport walks:

- **Harmony blocks** sound their chord as a per-bar stab (block start + every bar
  boundary inside the block, clipped to the section), except in the bars where
  their rhythm takes its place. Named exact Harmony
  uses native MIDI notes or fret positions in their original register.
  Symbolic Harmony uses `chordNotes` stacked ascending from octave 4, falling
  back to `chordRootPc` + `chordQuality` intervals. Silent blocks stay silent.
  A block that carries sub-bar `chordSegments` (see **Import a song** above) instead
  fires one stab per segment, on that segment's own tick, using the segment's
  `midiNotes` when it has them.
- **Save blocks** resolve their canonical save first, then retained fallback
  content, and sound the voicing the same way: piano keys use
  `PianoCoordinate.midiNote`, fretboard
  cells map string+fret through the tuning. Broken blocks are silent.
- **Drum lane blocks** fire their referenced `DrumPattern` hits at native tick
  resolution, tiled across the block's bar span.
- **Melody lane blocks** play duration-aware notes once from local tick zero,
  clip voices at the melody end, the placement edge, and the section boundary,
  and never loop. A placement longer than its melody sounds silence after the
  melody ends.
- **Guitar-strum blocks** resolve each down/up step against their explicitly
  selected Harmony source and stay silent when it is unassigned or has no
  playable Harmony at that step. Named exact Harmony uses its native
  register and positions here as in ordinary Writer playback.
  Each step is one `strokeGroups` entry on its event: the strings in stroke
  order (down: low to high, up: reversed) with their 12 ms onsets and their own
  clipped durations (`strokeStrings`). The transport sends it to
  `songwriterGuitarStrokeSinkProvider` and `NotePlayer.playSequencedStroke`
  sounds it as **one** voice: `GuitarSynth.renderStroke` mixes the strings into
  a single WAV (shared amplifier, as for simultaneous Harmony), so the stagger
  and per-string releases are sample-exact and independent of platform
  scheduling. The voice releases at the stroke's latest string end and stops
  through `stopSequencedNotes` like any sequenced voice. Melody notes keep the
  per-note `sequencedNoteGroups` path. Because the strings share one amplifier
  and gain, a stroke's level and distortion interaction differ slightly from
  six independent voices; the 12 ms stagger (not
  `GuitarSynth.strumSpacing`, which is the 25 ms Fretboard audition) is kept.
  On a Piano source the entry has `isGuitar: false`: its notes share one onset
  and one duration (`strokeDuration`) and go to `songwriterNoteSinkProvider`,
  like a stab.
- **Guitar sound.** Stabs, strokes and voicings carry the `guitarTone` of their
  Harmony lane; null follows the device preference. Guitars with different
  sounds never share a voice, also at the same volume and pan.
- The metronome click is unchanged and still gated by `settingsProvider.metronomeEnabled`.

Sinks are injectable providers (`songwriterNoteSinkProvider`,
`drumPatternPlaybackSinkProvider`, `songwriterMetronomeSinkProvider`) so tests can
capture events. The sheet UI highlights the active bar cell via
`songwriterActivePositionProvider` (global bar → section instance + local bar) and
auto-scrolls the active section into view.

Before the clock starts, `startPlayback` derives the run's synthesised voices
(`playbackVoicePlan` in `songwriter_playback_rules.dart`) and readies them through
`playbackVoicePrepareSinkProvider`: WAVs render on background isolates
(`compute`, synchronous fallback), land in `NotePlayer`'s existing caches under
the keys `PlaybackVoiceSpec` shares with the play paths, and sequenced players are
pre-created. A piano stroke is prepared as a `sequencedChord`, like a stab; a
guitar one as one `guitarStroke` spec (its WAV is
rendered off the UI isolate and LRU-bounded at 256 cached strokes, touched as a
set so a run's own strokes never evict each other). The sequenced player pool is
capped at 32 (the plan pre-creates its peak, at most 16); a voice that finds the
pool exhausted is dropped, and unchanged volume/balance are not re-sent to a
reused player. Pool players are created without audioplayers' per-frame
position updater (nothing here listens to position, and the updater queries the
platform for every ringing player each frame). Drum and click one-shots pick an
idle pool player that already holds their sample, because the Darwin player
rebuilds its native item whenever the source URL changes; a ringing player is
never reused for the same sample, so retriggers are not swallowed.
Every synthesised voice — Harmony stabs, strum strokes, melody notes, drums,
the click and instrument previews — plays on `VoiceEngine`
(`lib/utils/voice_engine.dart`, SoLoud via `flutter_soloud`):
preparation decodes each WAV into memory once (LRU-bounded at 512 sounds) and
a voice starts with one synchronous call carrying its volume and pan, with a
scheduled stop at its duration; Stop stops every ringing sequenced voice. The
media-player pool above is the fallback when the engine does not start. On the
web SoLoud runs as WebAssembly loaded by `init_soloud.js` in `web/index.html`;
the browser keeps its audio suspended until the first tap or click on the page.
Firebase Hosting serves COOP `same-origin` and COEP `require-corp`
(`firebase.json`), so the page is cross-origin isolated and SoLoud loads its
AudioWorklet build, which mixes off the main thread. Without the headers (a
plain static server, `flutter run -d chrome`) it falls back to a
ScriptProcessorNode on the main thread. The mixer period follows that choice
(`SoloudVoiceEngine.bufferFramesFor`, `webMixerRunsOffMainThread`): 512 frames
natively and on an isolated web page (a note ~28 ms sooner than at 2048, in
Chrome, with no dropout under main-thread load), 2048 frames on the web
without the headers. Cross-origin resources must allow embedding: gstatic
(CanvasKit, the Firebase SDK) sends `Cross-Origin-Resource-Policy:
cross-origin`, Firestore is fetched with CORS. On iOS
`NotePlayer.init` applies the playback audio context (as the clip sink does)
before SoLoud starts, so the session activates as playback. Recorded audio
clips keep `audioplayers`. A Dart build hook compiles the native mixer, with
the Xiph codecs off (`hooks.user_defines` in `pubspec.yaml`).
Audio clips are stored by `AudioRepository` (`lib/store/audio_repository.dart`):
one file per clip natively, and in memory on the web, where `dart:io` and
`path_provider` do not exist, so web clips last for the browser session and a
reload leaves their blocks silent. The web file picker returns bytes (`withData`)
and a `blob:` URL as `path`; **Import audio file** reads the bytes
(`importPickedAudioFile`, `importExternalBytes`) and the clip sink plays
in-memory clips with a `BytesSource`.
Preparation is best effort (a failure falls back to lazy synthesis)
and Stop during it aborts through `_version`. The drum audition loop prepares its
lanes the same way. Override the sink in tests so they need no audio.

### Drum pattern editor (`lib/features/songwriter/drum_machine_editor.dart`)

Drum-lane blocks open the shared `DrumMachineEditorBody` — a step grid plus a
transport row. Beyond tapping individual steps it offers:

- **Clear all** — a transport button (with a confirm dialog) empties every lane.
- **Per-lane fills** — each lane's menu places hits *every N steps* (with a start
  offset) or by a *Euclidean* (Bjorklund) distribution, plus clear-lane. Pure
  generators live in `lib/schema/rules/drum_fill_rules.dart`.
- **Backing audition** (Songwriter only) — a **Backing** toggle loops the section's
  harmony chords under the pattern (loops at section length; the pattern tiles).
  Source: `sectionHarmonyLoop` in `songwriter_playback_rules.dart`.
- **Drum library** (Songwriter only) — a **presets** picker (16 built-in loops/fills
  in `lib/schema/rules/drum_presets.dart`) and **My loops** (custom loops saved as
  `DrumLoopSnapshot` through the save system; see `docs/save_system.md`). Applying a
  preset or a loop overwrites the current pattern in place, keeping its id so the
  referencing block stays linked.

The Writer drum sheet opts into the library and backing via `enableLibrary` /
`backing` on `DrumMachineEditorBody`.

## Store (`lib/store/songwriter_store.dart`)

Provider: `songwriterProvider` (`NotifierProvider<SongwriterNotifier, SongwriterProjectSnapshot>`).

| Method | Description |
|---|---|
| `newProject()` | Reset the active project's Writer session. **New project** in the project picker does not use it: it creates a separate Save System project. |
| `setTempo(tempo)` / `setMeter(beatsPerBar, beatUnit)` | Set the Writer's value, then the selected project's `ProjectConfig`; local without a real project. A new meter refits split bars and clears undo history. |
| `setKey(root, scaleName)` | The Writer's own key, without a real project; recomputes harmony-lane Roman numerals. A project's key changes through its confirmation dialog. |
| `setProjectName(name)` | Renames the Writer project and its folder; a name the folder refuses changes neither. |
| `addSection` / `addLane` / `addSaveBlock` / `addHarmonyBlock` / `removeBlock` | CRUD; block adds that overlap are ignored. `addLane(newTrack: true)` starts a track of its own; otherwise the lane goes on with the song's track of its kind and name. |
| `addSongTrack(sectionId, trackId)` | Gives a section a track of the song it does not have, with its sound and rhythm; one Undo step. |
| `addMelodyPattern` / `addGuitarStrumPattern`, their block adders and update methods | Create and edit named melody patterns and strum patterns. Melody `lengthTicks` is normalized to whole bars on save; placement validation uses the last-note bar for normalized melodies and the rounded-up stored length for legacy non-bar-aligned patterns until their next save. |
| `setBlockPlacement(...)` | Move or resize while preserving pattern content; Melody validation also protects expanded repeat occupancy and existing repeat origins. |
| `setLaneMuted(...)` / `setLaneVolume(...)` / `setLanePan(...)` / `renameLane(...)` | Set a lane, or with `wholeSong` every section that has its track, as one Undo step. Values that are already there write nothing. |
| `assignRhythm(...)` / `removeRhythm(...)` / `setRhythmReplacesHit(...)` / `copyRhythmPattern(...)` | Change the rhythm of a chord track in a section or in some bars, one Undo step each; `lastRhythmError` says why one refused. |
| `setHarmonyLaneGuitarTone(...)` | Gives a guitar chord track its own sound; null follows the device preference again. |
| `repeatMelodyBlock(...)` / `setMelodyLaneSound(...)` | Create a linked placement at a valid start / set an explicit sound for one Melody lane. |
| `insertInstrumentSelectionAtBar(...)` | Adds a named, saved chord or exact Fretboard/Piano snapshot to a Writer lane at the place and under the name chosen in **Add to Writer**. |
| `makeBlockUnique(...)` | Copy the canonical save and detach the selected placement; one Writer history step. |
| `loadProject(project)` | Replace the active Writer session from a named Writer version, materializing its retained block content when shared saves have since changed. |

Writer's **Add chord** action creates a named canonical Harmony save, using the
chord symbol as its default name. Block actions can rename the save, replace a
chord from the compatible Harmony library, or open its native Piano/Fretboard
representation. A shared-save edit offers **Update all placements** or **Save a
copy to Library…**; the latter does not rebind blocks automatically.

The notifier no longer exposes a public `hydrate()`. Instead, `build()` listens
to `saveSystemProvider.selectedProjectId` changes. When the project changes the
outgoing session is immediately persisted via `songwriterSessionsProvider.put`
when its folder still exists, and the incoming session is loaded via `.get`. If
no session exists for the new project, `_defaultFor(next)` creates one seeded
from the folder's `ProjectConfig`. Deleting a project removes its Writer draft
and named-save binding in the same recoverable transaction as its Save System
tree, so selection changes cannot restore a deleted draft.

### Session auto-save

Sessions live in `@muzician/songwriter_sessions/v1` — a per-project map of
`Map<String, SongwriterProjectSnapshot>` keyed by project ID. On project switch
the outgoing session is persisted immediately and the incoming session is
loaded from the map (or seeded via `_defaultFor` when no session exists yet);
leaving the project clears to empty. Startup reconciles Writer blocks with
their section folders and canonical saves before exposing the workspace.
If a linked save and its retained Writer fallback differ during startup,
reconciliation keeps both: the block uses a new section save made from the
fallback, and the prior canonical save remains in its folder or moves to the
project root when it was Writer-owned and has no remaining links. A recovery
banner stays visible until **Review both versions** opens **Section blocks**, where both
versions can be inspected.

## Undo / Redo

**Undo** and **Redo** are in the first row of the header; below 360 pixels Redo is
in the Writer menu. Both have
accessible button labels, can be reached with Tab, and activate with Enter or
Space. The active project keeps up to 50 prior immutable snapshots in memory,
including melody and strum
patterns and audio references. Text dialogs apply once when saved, confirmed
pickers and other dialogs commit once, and canceling discards a text draft;
drag and slider gestures commit once on release. A new edit after Undo clears
Redo. Switching projects, creating a
new one, loading a version, or changing the meter
(which refits the parts of split bars) clears both history branches.

The project's name, key, tempo and meter are not undo steps. Undo and Redo
bring back sections and content under the current values: Roman numerals are
recomputed when the key differs from the snapshot's, and stretched audio clips
are rendered again when the tempo does. Changing the name, key or tempo keeps
both history branches.

Deleted Writer audio blocks leave their source files in the local
repository so undo can restore their references. Delete snackbars call the same
history Undo command and close if a later edit changes the history revision.

## Scale degrees on bar cells

Both bar-cell kinds in the sheet grid (`songwriter_harmony_lane_row.dart`) show a
Roman numeral under their label when the chord is diatonic to the project key:

- **Harmony cells** render `block.chordSymbol` + `block.romanNumeral` (computed
  at block creation and recomputed when the project key changes).
- **Save cells** resolve their snapshot's chord via `saveBlockRomanNumeral`
  (`pendingChord`, else detected from the saved notes) and render it under the
  save name, keyed `saveRoman_<blockId>_<instance>`.

A named exact Harmony Save intentionally has no chord identity; it does not
fall back to chord detection to invent a Roman numeral. A non-diatonic chord
(or no key) yields `null` and no numeral is shown — only
the symbol/name. Example in C major: a saved F-major voicing shows `IV`.

## Save / Load

The Writer save panel has two views:

- **Versions** save and load a whole `SongwriterProjectSnapshot`. Saving
  captures current canonical content for every resolvable block, including
  patterns, clips, and required audio metadata. Loading restores that version's
  recoverable musical content without overwriting shared root saves or changing
  the stored version.
  If a referenced save has changed since the version was captured, Writer
  creates a new Writer-owned save for that older content and keeps blocks that
  shared the same save linked together. A load starts clean against the
  materialized version.
- **Section blocks** browse, rename, and use individual linked block saves. Whole
  rolls saved in the Piano Roll are here too, and go in as a melody (see
  [From the Piano Roll](#from-the-piano-roll)).
  A same-project Writer-native save can be placed with **Add to Writer**,
  restoring its pattern or clip
  and seeding local lyrics. Reusing a save in another section adds a link to
  the same canonical save. The destination is the **Add to Writer** sheet of
  the instruments: a section or a new one, one of its matching tracks, and a
  bar, starting from the first free one; when the section has no matching
  track, Writer creates one. A section block never replaces another: a taken
  bar says what it holds. Guitar-strum placements keep the selected track's
  harmony anchor, and a section without guitar chords says before confirming
  that the rhythm would have nothing to play. A Writer block save is not
  offered as a whole-project load.

The panel is scoped to the selected project's folder, keeping both views inside
the project subtree. If a Writer version records different tempo, meter, or key,
Writer summarizes the difference before loading and applies the current
project config to the active session. The saved version remains unchanged.
Project config retrofits do not rewrite named Writer versions.

**Versions**, in the Writer menu or from the status, opens in the Library sheet: title and tabs stay fixed while
each tab scrolls its own saves, so they remain reachable on short screens.
Loading a version or adding a block closes it and shows the result in Writer.

`songwriterCaptureForTest` exposes the current snapshot for widget tests.

## Project Config

Writer uses `SaveSystemState.selectedProjectId` instead of the old
folder-name convention. A real project (kind `project`) owns its name, key,
tempo and meter; the Writer holds a copy. Renaming in the Writer or in the
project settings sheet changes both. The tempo set from the Writer's BPM control
or in that sheet is stored in the project, so it survives a restart and
reaches the Piano Roll; unlike the sheet's **Apply**, the BPM control does not
retime saved Piano Roll ideas. Without a real project the tempo stays local to
the Writer. The key in the header opens **Project settings**; setting, changing,
or clearing tonic and scale/mode asks for confirmation before updating the
project. Fretboard and Piano use the
same confirmed project-key workflow. Cancel leaves the project unchanged,
and a dialog opened for another project cannot update the current one.
Instrument handoff asks for a real project inside its own sheet if
there is no project selected or Dump is active.

`projectConfigSyncProvider` (`lib/store/project_config_sync.dart`) pushes the
active project's name, tempo, meter, and key into the Writer store whenever a
project is selected or changes. The project wins over a draft that disagrees.
Only a changed meter clears undo history. Key sync also recomputes Writer
Roman numerals. Project key is authoritative when loading an instrument Save,
including Piano Roll; the Save's embedded scale does not replace it. Dump and
no-project scale choices remain local. A named Writer version load keeps the
active project name and config after showing any config differences from that
version. When loading a project that has no session yet,
`_defaultFor` seeds a new `SongwriterProjectSnapshot` from the project folder's
`ProjectConfig` (name, tempo, beatsPerBar, beatUnit, keyRoot, keyScaleName).

Library-match scope is `getSavesInSubtree(folders, saves, selectedProjectId)`.

## Fretboard and Piano handoff

**Add to Writer** on either instrument opens one sheet
(`lib/features/songwriter/add_to_writer_sheet.dart`) with everything already
filled in, so a recognized chord takes two taps:

- **What**: the recognized chords, best first, and **Exact notes**. A detected
  chord keeps its symbol, root, quality and pitch names, and the shape selected
  on the instrument (`insertInstrumentSelectionAtBar(voicing:)`): its strings
  and frets, or its keys. **Exact notes** keeps the full instrument snapshot and the chosen
  name, needs no recognized chord, has no symbolic identity and appears in the
  Library; **Change chord** replaces it.
- **Where**: the section and the chord track, both as menus (a single matching
  track is only named; a missing one is announced and made), then the bars.
  A bar that is taken shows what it holds, repeats included. The sheet proposes
  the first free bar from the last idea added this session
  (`writerHandoffTargetProvider`), going round to the start of the section and
  on to the other sections, so consecutive ideas fill consecutive bars.
  **New 8-bar section** is one of the choices, and the only one in an empty
  song.
- **Name**: the name of the new save. It follows **What** until edited.

A taken bar is replaced only from its own button: choosing it turns **Add to
bar 4** into **Replace bar 4** (or **Replace bars 3–4**) and the sheet says what
goes away, and when a repeated chord changes in every copy. Replacing updates
the source block in place, preserving its ID, start, span, and repeat offsets.
A bar split between several chords asks for **Merge bar** in Writer first; a
Harmony Save from the Library can replace it directly.

After an addition the user stays on the instrument. A notice names the place
(**Added Am7 · Part 1, bar 4**) and offers **Open Writer** for a few seconds;
the selection survives the round trip.

The sheet stays open and says why when nothing can be added: the selection or
the save changed meanwhile, or another project became active. Without a real
project it offers **Choose project…** in place; a Writer song that has no
project yet is kept first (`ensureWriterProject`). Dismissing it changes
nothing. Free Fretboard selections remain savable and consultable outside
Writer. A saved Fretboard/Piano idea can be linked from the Library with **Add
to Writer**, through the same sheet without a name; a fresh selection creates a
new save. The blank Writer state also has a visible **Start an 8-bar section**
action.

### From the Piano Roll

**Add to Writer** in the Roll, or on a whole roll of the Library, opens the same
sheet for a melody (`lib/features/piano_roll/piano_roll_writer_handoff.dart`,
rules in `lib/schema/rules/roll_handoff_rules.dart`):

- **What** is the whole phrase, from bar 1 to the bar its last note ends in, so
  it takes 1–32 whole bars. Notes, lengths and micro-timing are copied as they
  are.
- **Where** needs that many free bars in a row (`WriterSource.spanBars`,
  `firstFreeBar`, `canPlaceAt`); all of them are marked in the grid. A melody is
  never replaced, and never put where it would move the copies of a repeating
  track.
- **New Notes track** is one of the tracks, and the one proposed when no Notes
  track has room. If the section is too short, another one or a new section
  long enough is proposed. The new track takes the sound of the Roll; for
  Organ, Synth lead and Bell, which Writer does not have, the sheet says that
  it plays Piano.
- A phrase in another meter than the song's is refused, with both named.

Section, track, melody and block are one undo step, and the Roll is never
written to. `offerToWriter` (`lib/features/instrument_shared/writer_handoff.dart`)
shows the sheet and the notice for every source.

### Editing a chord on its instrument

**Edit in Fretboard** / **Edit in Piano** on a Writer chord opens it with a
strip above the instrument, **Editing Am7 from Writer**
(`lib/features/instrument_shared/linked_edit.dart`):

- **Update** writes the shape back. Notes of another chord are refused and
  stay on the instrument; put them in the song with **Add to Writer**.
- **Back to Writer** only changes workspace. Changes not written yet stay on
  the instrument, with the strip, and a notice says so.
- **Stop editing** (✕) leaves the edit and keeps the notes.

The Library of that instrument offers the same update.

Section Bars and Repeat use plain text disclosures with 44-pixel targets; both open the existing steppers. Mixer shows its label, or an icon with a tooltip below 360 pixels. Chord-cell boundaries remain visible because they represent musical placement.

Studio Harmony cells in a mixed row share the tallest cell’s height so their top and bottom edges align. Entirely empty rows retain compact 44-pixel slots; scaled text, lyrics and Save names can increase row height.

### Playback correctness and voice lifetime

Harmony plays the saved native Piano register/inversion and Fretboard positions.
Clean/Distorted is the shared device preference exposed on Fretboard Harmony; a
Harmony lane's own `guitarTone` overrides it for its chords, rhythm and voicings,
and an explicit Melody lane guitar sound for that lane.
Simultaneous Harmony notes share one PCM source, reducing six-note chord source
bindings from six to one. The Distorted amplifier uses bass filtering, two
saturation stages and cabinet filtering with oversampling.

Generated notes release against their requested onset and duration, including
preparation time. Stop cancels pending starts; old voice cleanup cannot release
a new run's voice. Rapid strums end by the next stroke, short bars bound Harmony
stabs, and the transport completes after the final tick interval. These are
verified with deterministic platform and transport tests; physical iPhone
listening and latency measurements remain separate validation.

The October 2026 simulator check used populated, isolated fixtures with the
production instrument and Writer widgets on iPhone 18 Pro and iPad Pro 11-inch
(M5), running iOS/iPadOS 27. It exercised Full/Solo, Chord/Free, the shared
Clean/Distorted selector, note audition, and Writer Play/Stop. Compact and wide
layouts were inspected at runtime; the 320-pixel layout and enlarged text also
have widget regression coverage. This check does not measure physical-device
audio latency or establish a subjective listening assessment of the guitar tone.
