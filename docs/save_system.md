# Save System

The save system provides project-scoped folders and canonical snapshots for
Fretboard, Piano, Piano Roll, Writer, and reusable drum loops. Recoverable
Writer blocks link to shared saves through managed section folders and their
lane-category subfolders. A shared save keeps one snapshot even when several
Writer placements use it. A block whose save and fallback content are both
unavailable remains visible as broken in Writer.

---

## Architecture

```
lib/
  models/save_system.dart          ← data types (snapshots for all instruments)
  models/project_config.dart       ← ProjectConfig immutable value class
  schema/rules/save_system_rules.dart ← validation & UUID helpers
  store/save_system_store.dart     ← Riverpod NotifierProvider
  store/project_config_sync.dart   ← pushes config to instrument stores
  store/settings_store.dart        ← app-wide preferences provider
  ui/save_browser_panel.dart       ← the Library: search, filters, cards by folder, Organise
  features/save_system/
    save_system.dart               ← feature barrel export
```

---

## Data Model (`lib/models/save_system.dart`)

### Projects + Dump

Every top-level folder has a `kind`:

| Kind | Meaning |
|---|---|
| `normal` | Ordinary project subfolder, or a Writer-managed section/category folder. |
| `project` | A user-facing project root. Carries a `ProjectConfig` (key, tempo, time signature, default Harmony instrument). |
| `dump` | Single global spare folder (at most one). Holds ad-hoc saves until copied into a real project. |

`SaveSystemState.selectedProjectId` identifies the active project (`project` or `dump`). Persisted in the v3 blob. Writer requires `kind == project` (Dump is rejected). Fretboard / Piano / Roll accept either.

`ProjectConfig` (defined in `lib/models/project_config.dart`):

| Field | Type | Default |
|---|---|---|
| `keyRootPc` | `int?` (0-11) | null |
| `keyScaleName` | `String?` | null |
| `tempo` | `int` | 120 |
| `beatsPerBar` | `int` | 4 |
| `beatUnit` | `int` | 4 |
| `defaultHarmonyInstrument` | `HarmonyLaneInstrument` | Fretboard |

When a project is selected, tempo and time-signature follow its config.
**Project settings** retrofits eligible saves in the project's subtree and asks
first only when the key changes. Writer, Fretboard, and Piano also let the user set, change, or clear
the project's tonic and scale/mode after confirmation. Cancel keeps the prior
key. Instrument Save loads retain the active project key, including Piano Roll.
Named Writer versions are immutable and are not retrofitted; the active Writer
session follows the current project config.

**New project** in the project picker creates and selects an independent project
root with an empty Writer session, after asking for its name and for Piano or
Fretboard, stored in the new project's `ProjectConfig`. The outgoing project
always keeps its Writer session and its named saves. The project and the outgoing
session are persisted together through the shared Writer journal transaction, so
a failed write creates nothing.

### Migration

Storage key bumped to `@muzician/save-system/v3`. When no valid v3 state exists,
startup validates the known legacy save-system keys
(`@muzician/save-system/v2`, `@muzician/save_system`) and singular session keys
(`@muzician/song_session/v1`, `@muzician/songwriter_session/v1`) before the
existing migration clears them. Valid legacy payloads keep that migration
policy. A malformed legacy string is kept in place and
shown in the startup recovery prompt until the user chooses **Start fresh**.

| Type | Description |
|---|---|
| `PendingChord` | Root + quality pending detection (`root`, `quality`, `symbol`) |
| `PendingScale` | Root + scale name pending detection |
| `InstrumentSnapshot` | Abstract class — `FretboardSnapshot`, `PianoSnapshot`, `HarmonyChordSnapshot`, `PianoRollSnapshot`, `SongwriterProjectSnapshot`, `WriterBlockSnapshot`, `DrumLoopSnapshot` |
| `HarmonyChordSnapshot` | Recognized chord or named exact Harmony content, native Piano/Fretboard snapshot, and fixed lane instrument identity |
| `FretboardSnapshot` | Fretboard save: tuning, capo, selected cells, notes, view mode, pending chord/scale |
| `PianoSnapshot` | Piano save: key range, selected keys, notes, view mode, pending chord/scale |
| `PianoRollSnapshot` | Piano roll session: tempo, time signature, notes, range, snap, highlights, derivable chord/scale |
| `WriterBlockSnapshot` | Writer-native content for a harmony, silent, drum, melody, strum, or audio block, including a default lyric seed for new placements and optional melody performance mapping; audio bytes stay in the audio repository |
| `SaveFolder` | Named folder node with optional parent ID, metadata, and ordering |
| `SaveEntry` | Canonical saved content: ID, name, physical folder ID, snapshot, origin (`manual` or `writer`), timestamp, and ordering |
| `WriterSaveLink` | Link from one Writer source block to its section folder and canonical save; holds no duplicate snapshot |
| `ProgressionFolderMeta` | Metadata attached to a folder: source type, progression ID, key |
| `ProgressionChordMeta` | Metadata attached to a save: chord symbol, root, Roman numeral, chord notes |
| `ActiveSession` | Current navigation context: `saveId` + `folderId` |
| `AppSettings` | Device preferences — includes the appearance theme, optional default Harmony instrument for future projects, and last content workspace |
| `SaveSystemState` | Root state: `folders`, `saves`, Writer links, `activeSession`, `hydrated`, and `selectedProjectId` |

> `SaveFolder.writerSectionId` marks a Writer-managed section or one of its category folders; `writerLaneKind` identifies the category child. Ordinary folders have neither field. `SaveSystemState.writerLinks` is additive in v3 and defaults to an empty list for older payloads. Legacy saves default to origin `manual`. Snapshots implement `toJson` / `fromJson` for `SharedPreferences` persistence.

## Startup hydration and Data Recovery

The app keeps the content workspaces unmounted until saved settings, sessions,
Writer save links, and the save-system state have hydrated. A pending coordinated
Writer/save transaction is replayed before Writer is shown, so its canonical
saves, draft, and named-save binding recover together. A settings read
failure falls back to default settings. A session or save-system read failure
keeps the workspaces closed and offers **Retry**. Malformed persisted JSON is
shown with **Retry** and **Start fresh**; the original string stays in place
until the user chooses Start fresh.

Start fresh copies each malformed original string to a separate
`@muzician/data-recovery/v1/` preference and verifies the copy before removing
the source key. Settings then exposes preserved entries under **Data Recovery**
as read-only raw text. Each entry offers **Copy**, **Export**, and confirmed
**Delete backup**; deletion removes only that entry. Recovery backups remain
until explicitly deleted.

The Settings screen has five groups, each under its heading: **Appearance**
(theme), **Music** (flat note names, default chord instrument), **Sound**
(preview volume, default guitar sound, metronome), **Display** (skip the out-of-key
warning) and **Data & feedback** (recovery, Send feedback).

Export preserves the stored string's UTF-8 bytes without decoding or
re-encoding JSON. Filenames include a sanitized source key and a unique backup
ID. Android and iOS use the native share sheet, with the initiating Export
control anchoring the iPadOS share popover; macOS, Windows, and Linux use a save
dialog and then write those bytes. Web uses the browser Share API when available
and `share_plus`'s download fallback otherwise. Web feedback reflects that the
file was shared or downloaded; dismissing the share UI produces no success
message.

---

## Snapshot Types

Each instrument produces a subtype of `InstrumentSnapshot`, stored inside a `SaveEntry`.

### FretboardSnapshot (`type: 'fretboard'`)

Captures the fretboard layout (tuning, capo, number of frets), selected fret
coordinates, note names, view mode, and `inputMode` (Free/Chord). Loading restores
that mode. A missing or unknown mode is Free and is not eligible for Writer.
Free remains available for ordinary Save/load and exploration. Writer requires
Chord mode with a nonempty valid selection and one position per string.

### HarmonyChordSnapshot (`type: 'harmony_chord'`)

One canonical Save contains its Writer content and native Piano/Fretboard
realization. Named exact Harmony has a user label and pitch classes, with root,
quality, and Roman numeral absent; its native snapshot preserves exact MIDI
notes and positions. Recognition is not a prerequisite for reuse or
Change/Replace. Native edits update the exact selection without inventing a
chord identity. Add to Writer promotes an eligible native Save of the project
under the same ID and folder in the placement's journal transaction; existing
Save/Voicing links continue resolving its native notes.

### PianoSnapshot (`type: 'piano'`)

Captures the piano range name, selected key coordinates, note names, and view mode. `pendingChord` and `pendingScale` are derived from the selected notes.

### PianoRollSnapshot (`type: 'piano_roll'`)

Full piano-roll session: tempo, key, time signature, total measures, notes, pitch window, snap, and highlighted scale notes.

- `selectedNotes` resolves pitch classes at the saved column tick (or all unique PCs if no tick is set).
- `pendingChord` and `pendingScale` are derived from those pitch classes.
- The Library shows a miniature of the notes, their count and the bars.

### SongwriterProjectSnapshot (`type: 'songwriter'`)

Named Writer version — ordered `SongSection`s, parallel `SongLane`s, and
`SongBlock`s with materialized fallback content for recoverable musical state.
The active Writer session resolves current content through each block's
canonical save first; fallback content lets a named version restore the content
as it was when saved. **Save version** creates or updates a named Writer
version; the active project draft is persisted automatically and remains
separate from that named version. Defined in `lib/models/songwriter.dart`; see
[`docs/songwriter.md`](songwriter.md).

- `selectedNotes` aggregates unique pitch classes across all harmony-block `chordNotes`.
- `pendingChord` and `pendingScale` return `null` — Songwriter saves do not produce chord/scale summaries.

### WriterBlockSnapshot

One placement-free Writer block's canonical musical content. Harmony and silent
blocks carry their chord or silent-block data; drum, melody, and strum blocks
carry pattern contents; audio blocks carry clip and source/derived asset
metadata. Melody block snapshots also carry the pattern's Piano/Fretboard
target and per-note physical mapping so canonical Save reuse and restore retain
performance state. `defaultLyrics` is copied into a new placement once and later
lyric edits remain local to that placement. Source audio bytes remain in
`AudioRepository`. Save-lane voicings continue to use `FretboardSnapshot`
or `PianoSnapshot`.

### DrumLoopSnapshot (`type: 'drum_loop'`)

A single reusable drum loop (one `DrumPattern`) saved to the library so custom grooves persist and can be reused across projects. Defined in `lib/models/save_system.dart`.

- `selectedNotes` is empty; `pendingChord` / `pendingScale` return `null`.
- Saved + browsed via `DrumLoopSavePanel` (`lib/features/songwriter/drum_loop_save_panel.dart`), a `SaveBrowserPanel` filtered to `'drum_loop'`. Loading applies the loop into the drum pattern currently being edited (`onLoad` → the editor's `_applyLoadedPattern`, keeping the pattern id so the referencing block stays linked). Built-in (non-saved) presets are code-defined in `lib/schema/rules/drum_presets.dart`.

---

## Schema / Validation (`lib/schema/rules/save_system_rules.dart`)

Storage keys: `saveSystemStorageKey` (`@muzician/save-system/v3`), `legacySaveSystemStorageKeys`, `legacySessionKeys`.

| Helper | Purpose |
|---|---|
| `generateId()` | UUID v4 via `package:uuid` |
| `getDefaultSaveSystemState()` | Default empty state |
| `isValidFolderName(name)` | Non-empty, ≤ 60 chars |
| `isValidSaveName(name)` | Non-empty, ≤ 80 chars |
| `createFolder(name, parentId, siblingCount, [meta])` | Factory — new `SaveFolder` with UUID |
| `createSaveEntry(name, folderId, snapshot, siblingCount, [meta])` | Factory — new `SaveEntry` with UUID + timestamp |
| `getSavesInFolder(saves, folderId)` | All `SaveEntry`s in a folder (sorted) |
| `getChildFolders(folders, parentId)` | Direct child folders of a node (sorted) |
| `getDescendantFolderIds(folders, folderId)` | All descendant IDs (for safe delete) |
| `serialiseState({folders, saves, selectedProjectId})` | Encode full state to JSON string |
| `deserialiseState(raw)` | Parse JSON → `({folders, saves, selectedProjectId})?` |
| `getProjectFolders(folders)` | Top-level project folders (sorted) |
| `getDumpFolder(folders)` | The single dump folder or null |
| `getSubtreeFolderIds(folders, rootId)` | Set of all folder IDs in a subtree |
| `getSavesInSubtree(folders, saves, rootId)` | All saves under a subtree root |
| `isProjectRoot(f)` | True when folder is a top-level project |
| `isDumpRoot(f)` | True when folder is a top-level dump |
| `createProjectFolder(name, cfg, siblingCount)` | Factory — new project root `SaveFolder` |
| `createDumpFolder(siblingCount)` | Factory — new dump root `SaveFolder` |

---

## Store (`lib/store/save_system_store.dart`)

Provider: `saveSystemProvider` (Riverpod `NotifierProvider<SaveSystemNotifier, SaveSystemState>`)

### Key actions

| Method | Description |
|---|---|
| `hydrate()` | Load persisted state from `SharedPreferences` on app start |
| `persist()` | Serialize and save to `SharedPreferences` |
| `createSaveFolder(name, parentId)` | Add new folder, persist, return folder ID |
| `renameFolder(id, name)` | Update folder name |
| `deleteFolder(id)` | Remove an ordinary folder and descendants if none contain linked Writer saves; project roots use the project-wide delete path |
| `createProject(name, cfg)` | Create a new top-level project folder with config |
| `renameProject(id, name)` | Rename a project folder |
| `deleteProject(id)` | Delete a project and its subtree, Writer draft, and named-save binding in one recoverable transaction |
| `updateProjectConfig(id, cfg)` | Update a project's `ProjectConfig` |
| `ensureDumpFolder()` | Returns dump folder ID, creating it if needed |
| `selectProject(id)` | Set the active project selection (project or dump kind) |
| `applyProjectConfig(projectId, cfg, {retrofit})` | Update config and optionally retrofit eligible subtree saves |
| `moveFolderUp(id)` | Swap folder order with the sibling above it |
| `moveFolderDown(id)` | Swap folder order with the sibling below it |
| `saveSnapshot(name, folderId, snapshot)` | Create a new save entry in the given folder |
| `updateSnapshot(id, snapshot)` | Overwrite the snapshot of an existing save |
| `renameSave(id, name)` | Rename a save entry |
| `deleteSaves(ids)` | Remove several saves, or none when one is still used in Writer |
| `moveSaves(ids, folderId)` | File several saves at the end of a folder, or none of them |
| `reorderSave(id, {beforeId})` | Put a save right before another one in its folder, or last |
| `buildWriterStructure(projectId, next)` | Validate and prepare the Save System side of a Writer reconciliation without changing state or writing storage |
| `commitWriterStructure(projectId, next, {persist = true})` | Validate and publish the candidate Writer structure; set `persist: false` when the shared Writer transaction queue owns the write |
| `setActiveSession(session)` | Set the navigation active session |
| `loadSave(saveId, apply)` | Load a save's snapshot into an instrument via callback |

### Writer links and removal safeguards

Section folders are direct children of the project and are owned by Writer.
Each section contains category folders for Harmony, Voicing, Drum, Audio,
Melody, and Guitar strum. Renaming, reordering, removing, undoing, redoing, or
loading a named Writer version reconciles these folders and their links by
section and lane kind. Writer-origin saves live in the matching category while
linked and return to the project root after their final Writer link is removed.
A manual save linked from the root keeps its original folder. Linking a manual
root save does not duplicate or move it. A manual save is rehomed to the root
only if deleting its managed parent would otherwise orphan it.

The Writer store prepares block content, canonical saves, and links, then uses
`buildWriterStructure` and `commitWriterStructure` to validate and publish the
Save System state. `WriterSaveSyncNotifier.commitWriterTransaction` coordinates
that state with the Writer draft and named-save binding through the journal.

The Save System store rejects direct deletion of a linked save or managed
section folder, and rejects ordinary creation or rename/move operations inside
a managed section folder. The Writer Section blocks view can rename a linked
save; removing or repositioning its Writer block is managed in Writer. Deleting
an ordinary ancestor folder is also rejected when its descendants contain
linked saves. Deleting a project removes its Writer draft and named-save
binding along with the project tree. The shared journal makes all three
persisted payloads recover together after an interrupted write.

Save System writes, Writer drafts, and named-save bindings use a shared serial
queue for coordinated Writer changes. Each compound change records a pending
journal before writing the three payloads; startup replays an incomplete
journal before exposing workspaces.

---

### Top-level providers

| Provider | Type | Description |
|---|---|---|
| `selectedProjectProvider` | `Provider<SaveFolder?>` | Currently selected project or dump folder |
| `projectsListProvider` | `Provider<List<SaveFolder>>` | All top-level project folders |
| `dumpFolderProvider` | `Provider<SaveFolder?>` | The single dump folder (or null) |
| `isProjectLockedProvider` | `Provider<bool>` | True when a real project (not dump) is selected |
| `activeProjectKeyProvider` | `Provider<({String root, String scaleName})?>` | Active project's key as a readable pair, or null |

---

## Widgets

### The Library: `SaveBrowserPanel` (`lib/ui/save_browser_panel.dart`)
Every instrument, the drum editor and Writer open the same Library in a tall
sheet (`showLibrarySheet`, `lib/ui/library_sheet.dart`). It lists the saves of
the selected project under one heading per folder, with nothing to navigate:
**Unfiled** first, then the folders, nested ones as `Ideas › Intro`. Writer's
lane folders are not shown: a section lists its saves once, and one canonical
save linked from two sections appears in both. The rules behind the list are
pure functions in `lib/schema/rules/save_library_rules.dart`.

- **Cards** show a miniature (vertical chord box with muted/open strings, base
  fret and capo; keyboard; notes; drum rows; song sections), the name, and the
  chord with its notes. A page marks saves used in Writer, a warning sign
  notes outside the project key. A save opened last is marked **Loaded**.
- **Tap a card** to hear it (up to 4 s, `lib/schema/rules/save_audition_rules.dart`)
  and get its actions: **Load**, **Add to Writer** when the save is eligible,
  and **Organise…**, which opens Organise with that save ticked and in view.
  Tapping it again, or ✕, stops the sound and deselects. **Load** restores the
  save and closes the Library. Browsing itself edits nothing.
- **Search** covers names, chords and notes: an exact name comes first, then
  the chord, partial names, chords on the same root, and last the shapes that
  contain every note asked for, shown as `contains C E`. Either accidental
  spelling works. Results tell their folder.
- **Filters** (Chords, Free ideas, In Writer) appear only when they would
  narrow the list.
- **Save this idea / phrase / loop / version** asks for a name, with
  suggestions from the current chord, notes and scale, and for a folder.
- **Organise** (the folder button) selects several saves to move or delete,
  renames one, reorders by dragging the handle (or with the row's screen-reader
  actions), and creates folders. A folder's **•••** opens its sheet: **Rename…**,
  **New folder inside…**, **Move up**, **Move down** and **Delete folder…**.
  Writer section folders are locked. Deleting always asks first and says when a folder also
  holds saves of other instruments. Saves used in Writer cannot be deleted, and
  those in a section folder cannot be moved; the reason is shown in the sheet.

From 720 px (scaled with the text size) the Library has three panes: folders,
saves, details with the actions. A folder chosen there stops applying when the
Library becomes narrow, for example when the phone is turned upright. On short
screens search and filters scroll with the saves. All targets are at least 44×44 px.

**Pick mode** (`onPick`) is the same list without **Organise**, details or a save
button: a tap hands the save to the host. The Piano Roll's **Add from Library**
uses it.

When Writer reconciliation preserves two different versions of a save, the
recovered entry is labeled **Recovered · “original name”** and the original
entry is labeled **Original · “recovered name”**, so both versions can be
identified without interpreting internal save IDs. A linked instrument update
stays a full-width action above the saves; its result shows on the instrument
after the Library closes.

| Prop | Type | Description |
|---|---|---|
| `instrumentFilter` | `String?` | Filters saves to a single instrument type (`'fretboard'`, `'piano'`, `'piano_roll'`, `'songwriter'`, `'writer_block'`, `'drum_loop'`); Writer's Section blocks view can show mixed Writer and instrument save types |
| `allowedInstruments` | `Set<String>?` | Allowlist of snapshot types; when combined with `instrumentFilter`, a save must satisfy both filters |
| `captureSnapshot` | `InstrumentSnapshot Function()?` | Captures a snapshot from the current instrument state for saving |
| `onLoad` | `void Function(InstrumentSnapshot)?` | Applies a loaded snapshot to the current instrument |
| `onPick` | `void Function(SaveEntry)?` | Pick mode: a tap hands over the save (alternative to `onLoad`) |
| `accepts` | `bool Function(SaveEntry)?` | Leaves out the saves it refuses, on top of the filters above |
| `title` / `emptyMessage` | `String` / `String?` | Name of the sheet, `Library` by default, and what an empty list says |
| `onUseInWriter` / `canUseInWriter` | callbacks | Show **Add to Writer** for the saves that qualify; the host picks the destination |
| `banner` | `Widget?` | Shown above the saves, e.g. **Update linked save** |
| `rootFolderId` | `String?` | The project (or Dump) whose saves are listed; `null` = every project, the open one first |

### Projects: `ProjectPickerSheet` (`lib/ui/project_picker_sheet.dart`)
`ProjectPickerSheet.show(context, allowDump:)` is the one place to open, create,
import, rename, configure and delete projects. The Writer's title, the project
chip of the other screens and every "a project is needed" message open it.

- **New project** and **Import a song** are at the top. New project is one sheet
  with the name and the first instrument, already chosen when Settings has a
  default (`defaultNewProjectHarmonyInstrument`); the first choice becomes that
  default. Neither needs an open project.
- **The open project** comes first, checked, then the others in their order, each
  with key, tempo and meter. A tap opens it, and the sheet closes.
- **•••** beside a project has **Project settings…**, **Rename…** and
  **Delete project…**. Delete counts what goes with it: the sections of its
  Writer song, versions, saved ideas and the folders the user made.
- **Dump** is last. `allowDump: false` hides it where a real project is needed.
- **Import** opens the Writer once the project exists. Cancelling the file or its
  preview, or a file that cannot be read, changes nothing.

The project left behind always keeps its Writer draft. A song written with no
project open belongs to no folder, so opening a project would replace it:
`confirmLeavingSongWithoutProject`
(`lib/features/songwriter/writer_project_gate.dart`) asks first, with **Keep in
new project**, **Replace song** or **Cancel**. The picker and the import call it;
any other code that calls `selectProject` on the user's behalf must too.

`ProjectConfigSheet` (`lib/ui/project_config_sheet.dart`) is **Project
settings**: name, key, tempo and time signature. Apply asks once, and only when
the key changes; cancelling that question applies nothing.

### Instrument save panels
Each instrument has a thin save panel widget that wraps `SaveBrowserPanel` with the appropriate filter and capture/load callbacks:

| Panel | File | Filter |
|---|---|---|
| `FretboardSavePanel` | `lib/features/fretboard/fretboard_save_panel.dart` | `'fretboard'` |
| `PianoSavePanel` | `lib/features/piano/piano_save_panel.dart` | `'piano'` |
| `PianoRollSavePanel` | `lib/features/piano_roll/piano_roll_save_panel.dart` | `'piano_roll'` |
| `SongwriterSavePanel` | `lib/features/songwriter/songwriter_save_panel.dart` | `'songwriter'` |

The Writer panel separates whole-project **Versions** from individual
**Section blocks**. A Writer-native block save can be browsed, renamed, or used
in Writer, but is never loaded as a whole Writer version. Fretboard and Piano
ideas in any folder of a project have an explicit **Add to Writer** action; Dump
ideas stay in Dump. A whole roll has it too when it has notes and ends within
32 bars, in the Library of the Roll and among the **Section blocks**: it goes in
as a melody of its own, a copy that keeps no link to the save. Opening a linked voicing for editing offers **Update linked
save** only while that save still has a Writer link.

### `PianoRollSaveStackLoader` (`lib/features/piano_roll/piano_roll_save_stack_loader.dart`)
**Add from Library** in the Piano Roll: the Library in pick mode over every project's chords, then a placement step that stacks the chosen one on the timeline. `PianoRollSavePanel` is the Library of whole rolls.

---

## Settings Store (`lib/store/settings_store.dart`)

Provider: `settingsProvider` (Riverpod `NotifierProvider<SettingsNotifier, AppSettings>`)

Stores app-wide preferences persisted to `SharedPreferences`:

| Field | Default | Description |
|---|---|---|
| `suppressOutOfKeyAlert` | `false` | Suppress the out-of-key confirmation dialog |
| `noteVolume` | `0.8` | Playback volume (0.0–1.0) |
| `guitarTone` | `clean` | Device-local Clean or Distorted electric guitar, chosen in Settings (**Default guitar sound**) or in Fretboard's Sound menu; followed by the Writer's guitar tracks without a sound of their own and by older Melody lanes without one, and the sound a new guitar track starts with |
| `showNoteLabels` | `true` | Render note-name text on instrument canvases |
| `noteSpelling` | `sharps` | Global musical-label spelling; **Prefer flat note names** selects `flats` |
| `themeVariant` | `flowLime` | Device-local `flowLime` or `flowMint` palette; the app icon follows it on Android and iOS ([app_icon.md](app_icon.md)) |
| `humSensitivity` | `balanced` | Hum-to-MIDI pitch sensitivity preset |
| `metronomeEnabled` | `true` | Click on every beat in the Writer and the Piano Roll; one switch, shown in Settings, the Writer menu and Roll setup |

Settings belong to the device. An editor that keeps its state in a container of
its own must override `settingsProvider` with `SharedSettingsNotifier(app)`, as
Writer's note editor does: a second `SettingsNotifier` starts from the defaults
and its first change would store them over the user's preferences.

Appearance and spelling are persisted in the existing settings JSON. Missing or
unknown theme values select **Studio Flow · Lime**, the default; the retired
`studio` and `studioMuzician` still select **Studio Flow · Mint**. Any change in
Settings writes the whole JSON, so a device that ran an earlier version usually
has `flowMint` stored and keeps it. Missing or unknown spelling values use
Sharps. Settings → **Appearance** offers both themes. The device-local theme applies
to Fretboard, Piano, Piano Roll, Writer, and shared panels. Theme selection is independent of project config
and named Saves. Spelling is also a presentation preference: recognized chord
summaries retain their quality and slash bass, while custom Save names, exact
Harmony labels, lyrics, and pattern names stay literal. Switching spelling
never rewrites snapshots or the shared key.

---

## State Flow

```
App start
  │
  ├─ hydrate settings
  ├─ replay pending Writer/save journal    ← finish a coordinated write first
  ├─ hydrate Writer draft and binding stores
  ├─ saveSystemProvider.hydrate()          ← load from SharedPreferences
  │
  ├─ restore selected project or create Dump
  ├─ reconcile Writer if a real project is selected ← restore section folders / saves
  │
  └─ read projectConfigSyncProvider        ← push key/tempo/signature
                                               into all instrument stores
                         │
               User opens SaveBrowserPanel
                         │
              Searches, organises, creates saves
                         │
          saveSystemProvider.saveSnapshot(...)
                         │
                 _persist() → SharedPreferences (JSON)
```

---

## Project Config Sync (`lib/store/project_config_sync.dart`)

Provider: `projectConfigSyncProvider` (mounted once in `main.dart`).

Watches `selectedProjectProvider` and, when the active project changes (or is set on startup), pushes the project's name and `ProjectConfig` — key, tempo, time signature — into all four instrument stores:

| Instrument | Fields pushed |
|---|---|
| Fretboard | `setHighlightedNotes(scaleNotes)` * |
| Piano | `setHighlightedNotes(scaleNotes)` * |
| Piano Roll | `setTempo`, `setTimeSignature`; `setKey`, `setHighlightedNotes` * |
| Songwriter | `syncProjectConfig` (name, tempo, time signature, key) |

\* Only when another project is selected or the key changes, so a new name, tempo or time signature leaves the scale highlight as the user set it.

The project is the single source of these properties. The Writer's `setTempo`, `setMeter` and `setProjectName` update the Writer first and then the project folder, so the sync that follows finds nothing to change. When a Writer draft and its project disagree at startup, the project wins. The sync is never an undo step; only a changed time signature clears the Writer's undo history.

`activeProjectKeyProvider` exposes the active project's key as a `({String root, String scaleName})?` record for use in instrument headers and other UI.

---

## Project Config (`lib/models/project_config.dart`)

`ProjectConfig` is an immutable value class carried by every `SaveFolder` with `kind == project`:

| Field | Type | Default |
|---|---|---|
| `keyRootPc` | `int?` (0-11) | null |
| `keyScaleName` | `String?` | null |
| `tempo` | `int` | 120 |
| `beatsPerBar` | `int` | 4 |
| `beatUnit` | `int` | 4 |

`ProjectConfigSheet` (**Project settings**) calls `applyProjectConfig()`, which
retrofits eligible saves in the project's subtree. Named
`SongwriterProjectSnapshot` versions are immutable and skipped. The active
Writer session still follows the project config; loading a version whose tempo,
meter, or key differs shows the difference before applying the current config.
Subfolder saves under a project are locked to the parent project's config;
key/tempo/time-signature controls in instrument toolbars are disabled when
`isProjectLockedProvider` is true.
