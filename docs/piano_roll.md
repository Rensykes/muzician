# Piano Roll

Musical labels follow **Settings → Prefer flat note names**, including pitch
sidebar notes, detection, scale/root choices, hum previews, and saved-stack
details. Sharps is the default; Flats displays Eb for D# and Gb for F# without
changing MIDI notes, octaves, project keys, or custom names.

A quantized, timeline-based note editor rendered with `CustomPainter`. Supports five tap-mode tools (Draw / Select / Scissors / Paint / Delete), explicit area selection via Select tool, marquee rectangle, drag-to-move (pitch + position), drag-to-resize, pinch-to-zoom (both axes), beat snapping, Stack Builder and Quick, live chord/scale detection per selected column, Hum-to-MIDI recording on mobile, web and desktop, a selectable playback sound, transport with optional metronome, and responsive Studio layout with a bounded contextual inspector.

---

## Selection Model

### Mouse buttons

Only the primary mouse button drives the roll. Right-click and middle-click are
ignored on web and desktop, so they never start a marquee, brush, move or
resize; the browser's own context menu is unaffected. Keyboard copy and paste
still work in text fields.

### Selected column vs selected notes

- **Selected column** (`selectedColumnTick`) is a timeline anchor used for detection and playback start.
- **Selected notes** (`selectedNoteIds`) are the notes currently targeted for edit actions.
- They often overlap in practice, but they are separate concepts.

### Selection workflows

- **Select tool (primary)**: Switch to `Select`, then drag a marquee rectangle across the grid. All notes the box touches (partial overlap) are selected. Each new marquee replaces the previous selection.
- **Double-tap (refinement)**: In Draw or Select, double-tap a note to add or remove it from the current selection.
- **Tap a note (Select)**: solo-select that note, audition it and anchor the selected column; a drag still marquees.
- **Tap a note (Draw)**: solo-select that note (replace current note selection).
- **Select column (secondary shortcut)**: Use the selection action to select all notes active at `selectedColumnTick` without changing the active tool.
- **Move a selected group (Draw)**: drag a selected note body to move all selected notes together.
- **Resize a selected group (Draw)**: drag the right edge of a selected note to resize the whole current selection.
- **Split a selected group**: in scissors mode, split on a selected note to split the whole current selection at that tick.
- **Delete selected notes**: use the UI delete-selection action or `Delete` / `Backspace` (desktop/web).

---

## Architecture

`PianoRollScreenV2` is the only piano-roll shell. The previous V1 composition
inline in `lib/main.dart` (with `PianoRollPlaybackConfig` / `PianoRollEditConfig`
/ `PianoRollPitchConfig` panel cards) and the unused `piano_roll_screen_v2_mockup.dart`
have been removed. The Roll tab in the app navigation mounts
`PianoRollScreenV2` directly.

```
lib/
  models/
    piano_roll.dart                       ← canonical editor state
    piano_roll_composer.dart              ← quality/duration label maps (constants)
    piano_roll_stack_builder.dart         ← stack builder state model
    piano_roll_playback.dart              ← playback transport state
    hum_to_midi.dart                      ← hum recording types (PitchFrame, etc.)
    harmonic_analysis.dart                ← shared chord/scale detection types
    save_system.dart                      ← PianoRollSnapshot (persistence)
  schema/rules/
    piano_roll_rules.dart                 ← tick math, MIDI helpers, defaults
    piano_roll_import_rules.dart          ← stack building, snapshot-import mapping
    roll_handoff_rules.dart               ← length, sound and meter of a phrase for Writer
    piano_roll_playback_rules.dart        ← playback sequencing
    piano_roll_stack_builder_rules.dart   ← canonical generation, recognition, retargeting
    mono_pitch_rules.dart                 ← hum-to-MIDI pitch estimation
  store/
    piano_roll_store.dart                 ← Riverpod NotifierProvider
    piano_roll_playback_store.dart        ← playback transport provider
    piano_roll_stack_builder_store.dart   ← builder state transitions
    hum_to_midi_store.dart                ← hum recording provider
    settings_store.dart                   ← metronome + app-wide preferences
  features/piano_roll/
    piano_roll_grid.dart                  ← main editor canvas (PianoRollGrid)
    piano_roll_screen_v2.dart             ← adaptive layout shell (Roll tab body)
    piano_roll_stack_builder.dart         ← unified Stack Builder (Canonico/Avanzato)
    piano_roll_save_stack_loader.dart     ← Add from Library: stack a saved chord
    piano_roll_save_panel.dart            ← Library: save and load whole rolls
    piano_roll_writer_handoff.dart        ← Add to Writer for the Roll or a saved one
    piano_roll_detection_panel.dart       ← detect chord/scale at selected column
    piano_roll_hum_recorder.dart          ← hum → MIDI (mobile, web, desktop)
  features/instrument_shared/
    shared_scale_picker.dart              ← shared project-aware scale picker
  theme/
    studio_theme.dart                     ← inherited palettes and live route scope
```

### Shared Providers

| Provider | State type | Purpose |
|---|---|---|
| `pianoRollProvider` | `PianoRollState` | Canonical editor: notes, config, range, selection, tool, snap, highlights |
| `pianoRollStackBuilderProvider` | `PianoRollStackBuilderState` | Stack Builder: MIDI notes, duration, view mode, recognition |
| `pianoRollPlaybackProvider` | `PianoRollPlaybackState` | Playback transport: status, current tick, start point |
| `humToMidiProvider` | `HumToMidiState` | Hum-to-MIDI recording pipeline (mobile, web, desktop) |
| `pianoRollPendingScaleProvider` | `({String root, String scaleName})?` | Temp scale preview (detection panel) |
| `pianoRollActiveScaleProvider` | `({String root, String scaleName})?` | Committed scale selection (persists across drawer) |
| `pianoRollScrollToTickProvider` | `int?` | One-shot scroll-to-tick signal |

---

## Data Model (`lib/models/piano_roll.dart`)

| Type | Description |
|---|---|
| `PianoRollNote` | One note: `id`, `midiNote`, `pitchClass`, `noteWithOctave`, `startTick`, `durationTicks` |
| `TimeSignature` | `beatsPerMeasure` + `beatUnit` (4 or 8) |
| `PianoRollConfig` | `tempo` (BPM), `key`, `timeSignature`, `totalMeasures` |
| `PianoRollTool` | Enum: `draw`, `select`, `scissors`, `paint`, `delete`. `draw` = add/move/resize · `select` = marquee area selection · `scissors` = split · `paint` = brush insert · `delete` = brush remove (see [Tool Modes](#tool-modes)) |
| `PianoRollImportedRange` | `startTick`, `endTickExclusive` — tracks latest hum import range |
| `PianoRollState` | Full state: `config`, `notes`, `pitchRangeStart`, `pitchRangeEnd`, `selectedColumnTick`, `selectedNoteIds`, `activeTool`, `snapTicks`, `highlightedNotes`, `latestImportedRange`, `sound` |
| `PianoRollSound` | Playback timbre enum: `piano`, `cleanGuitar`, `distortedGuitar`, `organ`, `synthLead`, `bell`. Stored by `name`; unknown/missing names fall back to `piano` (see [Sound](#sound)) |

### Stack Builder State (`lib/models/piano_roll_stack_builder.dart`)

| Field | Default | Purpose |
|---|---|---|
| `midiNotes` | `[60, 64, 67]` (C4, E4, G4) | Final stack notes (max 10) |
| `durationTicks` | `4` (quarter) | Note duration for each stack note |
| `activeView` | `canonical` | `canonical` or `advanced` editing mode |
| `recognition` | — | Derived: `recognizedRoot`, `recognizedQuality`, `recognizedInversionIndex`, `isCustomVoicing` |

### Composer State (`lib/models/piano_roll_composer.dart`)

Legacy state type kept for its quality/duration label maps. The store and widget have been replaced by the unified Stack Builder.

---

## Schema / Rules (`lib/schema/rules/piano_roll_rules.dart`)

| Export | Description |
|---|---|
| `ticksPerQuarter` | `4` — 1 tick = 1/16th note |
| `minTempo` / `maxTempo` | `20` / `300` BPM |
| `minMidi` / `maxMidi` | `21` (A0) / `108` (C8) |
| `ticksPerMeasure(ts)` | Ticks in one measure for a given signature |
| `totalTicks(ts, measures)` | Total ticks in the timeline |
| `getNotesAtTick(notes, tick)` | Notes that are active at a given tick |
| `midiToPitchClass(midi)` | `"C#"`, `"D"`, etc. |
| `midiToNoteWithOctave(midi)` | `"C#4"`, `"D3"`, etc. |
| `validateTimeSignature(ts)` | Returns `({bool valid, List<String> errors})` |
| `getDefaultPianoRollState()` | 120 BPM, 4/4, 4 measures, C3–C6 window |

### Import Rules (`lib/schema/rules/piano_roll_import_rules.dart`)

| Export | Description |
|---|---|
| `bestMidiInRangeForPitchClass(pc, lo, hi)` | Finds the MIDI note in range closest to range center |
| `buildChordStackMidis(root, quality, anchor, lo, hi)` | Builds a chord stack of MIDI notes from root + quality |
| `extractSnapshotImportMidis(snapshot, ...)` | Extracts MIDI notes from instrument snapshots for import |

Import rules handle `FretboardSnapshot` (tuning + fret → MIDI) and `PianoSnapshot` (direct MIDI). `PianoRollSnapshot` returns empty from this path — full roll load uses the Library. `HarmonyChordSnapshot` holds its shape in `instrumentState`: pass that to keep its exact positions.

---

## PianoRollSnapshot (`lib/models/save_system.dart`)

First-class piano-roll persistence. Saves the full session for later resume.

### Persisted fields

| Field | Purpose |
|---|---|
| `tempo` | BPM |
| `key` | Key string (e.g. "C major") or `null` |
| `numerator` / `denominator` | Time signature (e.g. 4/4) |
| `totalMeasures` | Timeline length |
| `notes` | List of `{midiNote, startTick, durationTicks}` maps |
| `pitchRangeStart` / `pitchRangeEnd` | Visible MIDI window |
| `selectedColumnTick` | Detection column anchor |
| `snapTicks` | Snap granularity |
| `highlightedNotes` | Pitch-class list for scale highlighting |
| `sound` | Playback timbre (`PianoRollSound.name`); missing/unknown values load as `piano` (see [Sound](#sound)) |

### NOT persisted

| Field | Reason |
|---|---|
| `selectedNoteIds` | Transient note selection |
| Playback transport state | Not part of the session |
| `latestImportedRange` | Import navigation is ephemeral |

### Derivable fields

- `selectedNotes`: pitch classes at the saved `selectedColumnTick` (or all unique PCs if none)
- `pendingChord`: first detected chord from `selectedNotes`
- `pendingScale`: first detected scale from `selectedNotes`

### Save/load flow

```
PianoRollSavePanel → SaveBrowserPanel (filter: 'piano_roll')
  ├── Save: captureSnapshot() → PianoRollSnapshot → saveSystemProvider
  ├── Load: loadSnapshot(snap) → pianoRollProvider.loadSnapshot()
  └── Add to Writer: startRollHandoff(reuseSave) → songwriterProvider, the Roll untouched
```

**Add from Library** (`PianoRollSaveStackLoader`) leaves `PianoRollSnapshot` entries out: whole rolls are loaded from the Library.

---

## Store (`lib/store/piano_roll_store.dart`)

Provider: `pianoRollProvider` (Riverpod `NotifierProvider<PianoRollNotifier, PianoRollState>`)

### Key actions

| Method | Description |
|---|---|
| `setTempo(bpm)` | Update BPM, clamped to 20–300 |
| `setKey(key)` | Set key string (e.g. `"C major"`) or `null` |
| `setTimeSignature(ts)` | Update signature, trims out-of-range notes |
| `setTotalMeasures(n)` | Expand / shrink timeline, trims notes |
| `toggleCellNote(midi, tick, duration)` | Add note if absent; remove if present at same position |
| `addNote(midi, tick, duration)` | Add unconditionally |
| `removeNote(id)` | Delete by ID |
| `moveNote(id, newTick, newMidi)` | Reposition (beat-snapped by the grid) |
| `resizeNote(id, durationTicks)` | Change note length (1/16th minimum) |
| `splitNote(id, tick)` | Split a note at a tick position into two notes |
| `addNoteStack(midiList, tick, duration)` | Add multiple notes at the same tick (chord) |
| `selectColumn(tick)` | Set `selectedColumnTick` for detection panel |
| `selectNote(id)` | Highlight a specific note |
| `setSelection(ids)` | Replace current selection (used by Select tool marquee commit and double-tap refinement) |
| `clearSelection()` | Clear note selection without touching `selectedColumnTick` |
| `deleteSelectedNotes()` | Remove the whole current note selection |
| `selectNotesAtTick(tick)` | Select all notes active at a given tick and sync `selectedColumnTick` |
| `resizeNotesBatch(updates)` | Apply per-note duration updates to a selected group |
| `splitSelectedNotesAtTick(tick)` | Split every selected note that spans the given absolute tick |
| `setPitchRange(start, end)` | Shift the visible MIDI window |
| `shiftPitchRange(semitones)` | Scroll the pitch window ± semitones |
| `setActiveTool(tool)` | Switch between `draw` / `select` / `scissors` / `paint` / `delete` |
| `setSnapTicks(n)` | Set snap granularity (1, 2, 4, 8, 16, 32) |
| `setHighlightedNotes(pcs)` | Set pitch classes to highlight on the grid |
| `clearHighlightedNotes()` | Remove all highlights |
| `clearNotes()` | Remove all notes |
| `loadSnapshot(snap)` | Restore full session from a `PianoRollSnapshot` |
| `setSound(sound)` | Set the roll's `PianoRollSound` (persisted and read by playback/auditions) |
| `reset()` | Revert to default state |

### Stack builder store (`lib/store/piano_roll_stack_builder_store.dart`)

Provider: `pianoRollStackBuilderProvider` — single source of truth for the unified Stack Builder widget. Replaces the old `pianoRollComposerProvider`.

| Method | Description |
|---|---|
| `switchView(view)` | Toggle between Canonico / Avanzato (preserves notes) |
| `setCanonicalRoot(root)` | Retarget stack to new root via rules layer |
| `setCanonicalQuality(quality)` | Retarget stack to new quality |
| `setCanonicalInversion(index)` | Change inversion (0=Root, 1=1st, 2=2nd, 3=3rd) |
| `setDurationTicks(ticks)` | Update note duration |
| `addAbsoluteNote(midi)` | Add a MIDI note to the stack (advanced view) |
| `duplicateNoteAt(index)` | Duplicate note at index (advanced view) |
| `removeNoteAt(index)` | Remove note at index (advanced view) |
| `reorderNotes(oldIdx, newIdx)` | Reorder notes (advanced view) |
| `replaceNoteAt(index, midi)` | Replace a note (advanced view) |
| `insertDegreeShortcut(degree)` | Insert note by chord degree number (1–9) |
| `addStack()` | Insert current builder notes into the piano roll at `selectedColumnTick` |

---

## Hum to MIDI & Web Support

Hum-to-MIDI records on **mobile, web and desktop** through the `record` package, which streams raw PCM on every platform. Browsers require **HTTPS or `localhost`** and prompt for microphone permission; macOS requires the audio-input entitlement (already present in `macos/Runner/*.entitlements`). If permission is denied the panel shows "Microphone permission denied"; if the platform or device has no usable microphone it shows "Microphone unavailable".

### Web capability split

| Supported on web | NOT supported on web |
|---|---|
| Editor grid (all gestures) | |
| Playback transport | |
| Stack composer | |
| Library (PianoRollSnapshot) | |
| Add from Library (Fretboard/Piano chords) | |
| Detection panel | |
| Scale/highlight tools | |
| Keyboard shortcuts | |
| Ctrl+wheel / Alt+wheel zoom | |
| Hum to MIDI capture | |

### Recording pipeline

The same pure-Dart pipeline runs on every platform; only the `record` plugin's microphone backend differs per OS/browser:

| Stage | Code | Responsibility |
|---|---|---|
| 1. PCM capture & windowing | `lib/utils/hum_pcm_framer.dart` (`HumPcmFramer`, fed by `lib/utils/mic_pitch_session.dart`) | Buffer raw 16 kHz mono PCM16, slide a 1024-sample window with a **256-sample hop** (~62 `PitchFrame`/sec), gate silence with an adaptive `NoiseFloorTracker` |
| 2. Pitch estimation | `lib/schema/rules/mono_pitch_rules.dart` (`estimateDominantFrequencyFromSamples`, called by `analyzeHumWindow`) | YIN with CMNDF, local-minimum descent, parabolic interpolation → `(frequencyHz, confidence)`; each frame is timestamped at the analysis window's **centre**, not its start, so an onset is not detected early |
| 3. Pitch smoothing | `lib/schema/rules/mono_pitch_rules.dart` (`smoothPitchFrames`) | 5-frame median over voiced frame frequencies; removes isolated octave errors and one-frame glitches without delaying real pitch changes |
| 4. Segmentation | `lib/schema/rules/mono_pitch_rules.dart` (`segmentStableNotes`) | Group consecutive same-MIDI frames into `DetectedMonoNote { startMs, endMs, midiNote, confidence }` with hysteresis; a pitch switch that commits after `switchFrames` frames is back-dated to the switch's first frame, and a same-pitch re-attack separated by an unvoiced gap longer than `reattackGapMs` splits into two notes instead of bridging |
| 5. Quantization & normalization | `quantizeNotesToTicks` + `normalizeQuantizedHumNotesMonophonically` | Map ms → ticks, snap, drop overlaps |

### Tunable parameters

All in `lib/schema/rules/mono_pitch_rules.dart`:

| Constant | Value | Effect of raising it |
|---|---|---|
| `minHumFrequencyHz` / `maxHumFrequencyHz` | 80 / 1000 | Sets the YIN lag search range and rejects out-of-range pitches |
| `minHumAmplitude` | 0.02 | Floor of the adaptive gate; higher → more aggressive silence gate, fewer breath/noise false positives |
| `maxHumGate` | 0.12 | Ceiling of the adaptive gate (`NoiseFloorTracker.gate`), so a noisy room can never raise the gate above this |
| `_yinThreshold` | 0.15 | Higher → accept weaker pitches (more recall, less precision) |
| `minStableConfidence` | 0.6 | Confidence = `1 − cmndf[bestLag]`. Higher → drop borderline frames |
| `minStableNoteMs` | 80 | Floor on note duration even at the most permissive sensitivity preset |
| `maxMergeGapMs` | 180 | Silence within a note merges if shorter than this |

`NoiseFloorTracker` (in the same file) learns the ambient noise floor only from unvoiced frames: it rises toward a louder frame's amplitude at `riseRate` (0.02) and snaps down immediately to a quieter one, each multiplied by `multiplier` (2.5) and clamped to `[minHumAmplitude, maxHumGate]`.

### User-facing pitch sensitivity

The Hum panel exposes a three-way `SegmentedButton` (Strict / Balanced / Forgiving). Each preset overrides four knobs:

| Preset | `switchFrames` | `deadbandCents` | `minNoteMs` | `reattackGapMs` |
|---|---|---|---|---|
| Strict | 2 | 0 | 80 | 70 |
| Balanced (default) | 4 | 35 | 120 | 80 |
| Forgiving | 7 | 60 | 180 | disabled (never splits on re-attack) |

`reattackGapMs` is the unvoiced gap, in ms, between the last and next voiced frame at which two same-pitch notes are split instead of bridged. Balanced uses 80 rather than a rounder number because a real 1024-sample/256-sample-hop window reports a note as voiced up to ~48 ms before its true onset, so measured rests read ~40-48 ms shorter than they really are; 80 keeps the strict < balanced < forgiving ordering while still splitting a real 140 ms rest (measured gap 96 ms).

The selector is disabled while recording or processing.

---

## Playback

Onset-sequencer transport that plays notes via the synthesised `NotePlayer` engine.

### Transport bar

| Control | Action |
|---|---|
| **⏮ Rewind** | Stops playback and resets the playhead by calling `selectColumn(0)`. |
| **▶ / ⏸ Play/Pause** | `startPlayback()` / `stopPlayback()` on `pianoRollPlaybackProvider`. |
| **⏹ Stop** | Stops playback and clears the column selection (`selectColumn(null)`). |
| **BPM readout** | Tap opens `_BpmSheet`: numeric `TextField` + ±1/±10 step buttons + slider (40–300). Vertical-drag on the readout still fine-tunes ±1 BPM per 4 px. |
| **BAR readout** | Live tick → bar/beat display (`1.2.0` style). |
| **SIG readout** | Tap opens a picker sheet with `2/4`, `3/4`, `4/4`, `5/4`, `6/8`, `7/8`, `12/8` → `setTimeSignature(...)`. |
| **RANGE readout** | Shows the visible pitch window. Vertical drag shifts by an octave per 24 px, long-press resets to MIDI 48–84, tap opens `−1 octave` / `+1 octave` / `Clear`. |

### Playback semantics

| Condition | Behavior |
|---|---|
| Idle + column selected | Plays from that tick to the end of the timeline. |
| Idle + no column selected | Plays from tick 0 to the end of the timeline. |
| Playing playhead | The grid and ruler show the current tick and scroll horizontally to keep it in view. |
| Playing | `currentTick` advances tick-by-tick at `60000 / tempo / ticksPerQuarter` ms each. |
| Hum is requesting permission / recording / processing | Starting playback is blocked; `message = "Playback unavailable while humming"`. |
| No notes anywhere at/after start + metronome off | `message = "Nothing to play from the selected column"`. |
| No notes anywhere at/after start + metronome on | Loop runs anyway — metronome alone is valid playback. |

### Metronome

One switch for the whole app, shown in [Roll setup](#roll-setup), in the Writer menu and in Settings → Sound. When `AppSettings.metronomeEnabled` is `true` the playback loop emits a click on every beat boundary (`tick % beatTicks == 0`) — accented click on the downbeat (`tick % measureTicks == 0`), softer click on the other beats. Beat length follows the time signature: `beatTicks = 4` for `x/4` signatures, `2` for `x/8`.

| Layer | Code |
|---|---|
| Click synthesis (2000 Hz accent / 1500 Hz weak, ~35 ms sine with anti-pop fade-in) | `NotePlayer.playClick({accent})` |
| Cache keys (negative range so they cannot collide with MIDI note caches) | `-1` (accent) / `-2` (weak) |
| Click sink (injectable for tests) | `pianoRollMetronomeSinkProvider` |
| Wire-in | `PianoRollPlaybackNotifier.startPlayback()` |

### Scope

| In scope | Out of scope |
|---|---|
| Play / Pause / Stop / Rewind | Loop / cycle markers |
| Start from selected column | Pause + resume from the same tick |
| Run to end of timeline | Looped playback regions |
| Tap-to-edit BPM and time signature | Multi-track / velocity editing |
| Metronome (accent on downbeat) | MIDI export |
| Onset-only sequencing (duration-accurate note-offs deferred) | Count-in / pre-roll |
| Metronome-only playback when no notes | Pitch-range auto-growth |

---

## Roll setup

Sheet opened from the `tune_rounded` button in the Piano Roll header. Exposes:

| Setting | Persistence | Default | Effect |
|---|---|---|---|
| `metronomeEnabled` | `SharedPreferences` (via `AppSettings`) | `true` | Plays a click on every beat during playback (accent on downbeat). |
| Sound picker | `PianoRollState.sound` → `PianoRollSnapshot.sound` | `piano` | Picks the timbre used for playback and grid note auditions (see [Sound](#sound)). |

The metronome is the app's preference, not the roll's. Writer's note editor keeps its roll in a container of its own, where `SharedSettingsNotifier` passes the app's settings through: a second `SettingsNotifier` there would start from the defaults and store them over the user's preferences.

The sheet lives in `lib/features/piano_roll/piano_roll_screen_v2.dart` (`_SettingsSheet`); the persisted metronome field is `AppSettings.metronomeEnabled`; the mutator is `SettingsNotifier.setMetronomeEnabled(bool)`. The sound picker renders one `_SoundPill` per `PianoRollSound` value and calls `pianoRollProvider.notifier.setSound(option)`. Test helpers should override the setting via direct state assignment to bypass `SharedPreferences` — see `test/store/piano_roll_playback_store_test.dart` for the pattern.

---

## Sound

Each piano roll has one playback timbre, `PianoRollState.sound` (a `PianoRollSound`), picked from the Sound row of [Roll setup](#roll-setup):

| Value | Label | Renderer |
|---|---|---|
| `piano` (default) | Piano | `NotePlayer`'s existing sampled piano |
| `cleanGuitar` | Clean guitar | `NotePlayer`'s existing clean electric guitar |
| `distortedGuitar` | Distorted guitar | `NotePlayer`'s existing distorted electric guitar |
| `organ` | Organ | `lib/utils/timbre_synth.dart` (`TimbreSynth.render`) |
| `synthLead` | Synth lead | `lib/utils/timbre_synth.dart` (`TimbreSynth.render`) |
| `bell` | Bell | `lib/utils/timbre_synth.dart` (`TimbreSynth.render`) |

`PianoRollSound.fromName` falls back to `piano` for `null` or unrecognized names, so saves made before this feature — and saves from a newer app version with a sound this build doesn't know — always load without error.

- **Persistence:** saved as `PianoRollSnapshot.sound` (the enum's `name`, see [PianoRollSnapshot](#pianorollsnapshot-libmodelssave_systemdart)); `lib/store/save_system_store.dart`'s project-config rewrite carries `snap.sound` forward when it rebuilds a `PianoRollSnapshot`'s tempo/key/signature fields.
- **Playback:** the default `pianoRollPlaybackSinkProvider` reads `pianoRollProvider`'s `sound` at the moment each note plays (via `pianoRollTimbrePlayerProvider` → `NotePlayer.previewTimbre`), so changing the sound mid-edit applies to the next playback without restarting.
- **Grid auditions:** tapping/dragging a note in `PianoRollGrid` previews it with the same roll sound.
- **Out of scope:** Writer's embedded note editors are unaffected — they keep their existing legacy sound handling. `PianoRollScreenV2(showSound: false)` hides the Sound section of Roll setup in both embedded hosts, since their `NotePattern`s have no field to persist a picked sound.

---

## Tool Modes

`PianoRollState.activeTool` drives the grid's tap behaviour. All five modes are reachable from the named Studio tool row (which wraps on tall screens and scrolls horizontally on short ones), the legacy Edit & Pitch rail, or directly via `pianoRollProvider.setActiveTool(...)`.

| Tool | Icon | Tap on empty cell | Tap on note | Drag |
|---|---|---|---|---|
| `draw` | ✏ `edit_rounded` | Insert 1-tick note (or snap-length on double-tap). | Select / multi-select (double-tap). Long-press (500 ms) deletes. | Move / resize the note. |
| `select` | Ⓢ `select_all_rounded` | Draws a marquee to select notes in area. | Solo-select it (audition + column anchor); double-tap to add/remove from selection. | Draws marquee; on release, all intersected notes are selected. |
| `scissors` | ✂ `content_cut_rounded` | No-op. | Split the note at the tap position. | No-op (no move/resize in this mode). |
| `paint` | 🖌 `brush_rounded` | Insert a note at `snapTicks` duration. | No-op (cell already occupied). | Continues inserting notes along the drag path, snap-aligned; cells already occupied are skipped. |
| `delete` | 🗑 `delete_outline_rounded` | No-op. | Remove the note. | Removes every note touched along the drag path. |

### Implementation

| Layer | File |
|---|---|
| Enum | `lib/models/piano_roll.dart` |
| Tap/drag wiring | `lib/features/piano_roll/piano_roll_grid.dart` (`_DragMode.paintBrush`, `_DragMode.deleteBrush`, `_paintAt`, `_deleteAt`, brushed-cell/id sets) |
| Studio tool row; legacy Edit & Pitch rail and portrait segment | `lib/features/piano_roll/piano_roll_screen_v2.dart` (`_StudioToolRow`, `_EditPitchControls`, `_ToolModeSegment`) |

### Continuous-tool guarantees

`paint` and `delete` are **continuous tools** — they act on `onPointerDown` and keep acting on every `onPointerMove`, bypassing the 8 px slop gate, the long-press timer, and the grid-scroll fallback. Each drag tracks already-touched cells (paint) or note ids (delete) so dwelling on the same target never produces duplicate state changes.

### Cursor hover (desktop)

| Tool | Empty cell | Over a note |
|---|---|---|
| `draw` | basic | move / resize-right (last 16 px) |
| `select` | crosshair | basic (double-tap to add/remove) |
| `scissors` | basic | precise (with scissors x-position painted) |
| `paint` | precise | precise |
| `delete` | forbidden | precise |

---

## Studio layout and utilities

Mint and Lime share one layout. `PianoRollScreenV2` resolves the
inherited `StudioPalette`; it never selects appearance from an isolated editor's
settings container. Theme switching retains notes, time column, tool, selection,
grid zoom/scroll and the open Stack Builder wizard. All three painters receive the
immutable palette and repaint when it changes.

- **Header:** full Piano Roll title, with project context, help and Roll setup
  on a separate row. Long project names retain a full tooltip and semantic label.
- **Add to Writer:** the filled action beside the title. See
  [Add to Writer](#add-to-writer).
- **Transport:** unframed rewind, play/pause, stop, tempo, bar/beat, time
  signature and the pitch-range readout. Readouts scroll horizontally when
  space is tight; the range readout stays pinned at the right.
- **Tools:** named Draw, Select, Split, Paint and Delete actions above the grid.
  The active tool is highlighted. Snap shares the same borderless row in a
  horizontal scroll.
- **Pitch range:** the unframed transport's `C3–C6` readout is the control.
  Drag vertically to shift by octaves, long-press to reset to MIDI 48–84, or
  tap for explicit `−1 octave`, `+1 octave` and `Clear` choices. The readout
  updates immediately and is available on phones as well as tablets.
- **Grid:** the central editing surface, with distinct white/black pitch keys,
  restrained alternating rows and octave labels on notes when their width
  permits. On tall tablets the pitch rows start immediately under the ruler,
  aligned with the keyboard sidebar. It preserves the raw pointer, resize, pinch and synchronized
  scrolling behavior described below.
- **Inspector:** underlined Stack Builder / Selection tabs. At widths
  of at least 700px it is a 320px side rail. Below 700px it is an inline dock
  capped at 33% of available height (80–220px), including tabs. The Chord
  builder presents Root, Quality, Inversion and Duration as four compact menus
  above a mint Add stack action with the actual note preview. Field choosers
  have a named title and close action and follow live theme changes. Ordinary phone
  portrait layouts show the complete builder without scrolling. Custom opens
  the existing lossless note editor. The body scrolls at short heights or large
  text sizes, and the inspector can collapse; opening it keeps useful grid space. Short landscape
  uses the side rail so its contextual controls scroll independently. Below
  500px height, the title and project remain distinct within a compact row,
  and utilities follow the tools in the same horizontal strip to preserve grid
  height beneath app navigation or a keyboard.
- **Selection:** time-column status, Select column, Clear selection, Delete
  selection and detection. A ruler column is a time anchor; clearing selected
  notes keeps that anchor.
- **Pitch range:** the readout shows the current window. Drag it vertically to
  shift by an octave, long-press to restore MIDI 48–84, or tap for the same
  actions in a small menu. It remains outside the inspector and updates as the
  range changes.
- **Utility strip:** Quick, Scale, Hum recorder, Library and Add from Library.
  Scroll the strip horizontally to reach later actions on compact screens.

Quick copies selected notes to the selected column, or repeats the last added
stack when there is no note selection. It does nothing until either source is
available. Hum recorder records humming into notes on mobile, web and desktop
platforms; it does not record an audio track.

Scale, Hum recorder, Library, Add from Library and Roll setup open named,
scrollable sheets.
These follow the live Studio theme while open, including nested confirmation
dialogs. Library saves and loads whole rolls; Add from Library stacks the notes
of a chord saved on Piano or Fretboard. No velocity lane or automation is added.

### Add to Writer

**Add to Writer** takes every note of the Roll, from bar 1 to the bar the last
note ends in, to a Notes track of the song. It opens the sheet shared with
Fretboard and Piano with the first free bars already chosen, so it takes two
taps; the Roll is never changed. Placement, new tracks, sounds and undo are in
[songwriter.md](songwriter.md#from-the-piano-roll).

The button is off with no notes, or when the phrase ends after bar 32 (a roll
saved in a longer meter can); a tap on it then says why. A phrase in another
meter than the song's is refused in the sheet. Opening a project from the sheet
gives the Roll that project's meter: the sheet then asks to start again, since
the phrase on the Roll is no longer the one it was opened for.

It never takes a row from the grid: when its words do not fit beside the title
it shows the Writer icon alone. With `showSavePanels: false`, as in Writer's own
note editor, it is not there.

---

## Widgets

### `PianoRollGrid`
The core editor. Three `CustomPainter` layers rendered inside synchronized scroll views:

| Painter | Draws |
|---|---|
| `_PitchSidebarPainter` | MIDI note labels (all white + black keys), black-key row shading |
| `_RulerPainter` | Measure numbers, beat dots, tick marks, selected-column marker |
| `_GridPainter` | Row backgrounds, grid lines, column highlight, note rectangles, resize handles |

The select marquee overlay is rendered as a `Positioned` widget in the grid `Stack` with Key `piano-roll-select-marquee`. It appears as a blue rectangle with translucent fill and a high-contrast border only during an active `Select`-tool drag.

**Scroll architecture:**
- Four `ScrollController`s: `_hScroll` + `_vScroll` (grid), `_rulerHScroll` (ruler synced to `_hScroll`), `_sidebarVScroll` (sidebar synced to `_vScroll`)
- All scroll views use `NeverScrollableScrollPhysics` — scroll is driven programmatically via `_manualScroll(delta)` in pointer move

**Pinch-to-zoom:**
- Tracked via raw `Listener` + `_pointers` map (pointer ID → position)
- When 2 fingers are down, horizontal spread scales `_cellW` (10–80 px), vertical spread scales `_rowH` (10–40 px)

**Wheel zoom (desktop/web):**
- `Ctrl`/`Cmd` + wheel: horizontal zoom (`_cellW` scaled by `delta * 0.5`, clamped 10–80)
- `Alt`/`Option` + wheel: vertical zoom (`_rowH` scaled by `delta * 0.5`, clamped 10–40)

**Gesture state machine (raw `Listener`):**

The state machine below applies to `draw`, `select`, and `scissors`. `paint` and `delete` are continuous tools and short-circuit the slop/long-press logic — see [Tool Modes](#tool-modes).

| Event | Single finger (`draw` / `select` / `scissors`) | Two fingers |
|---|---|---|
| `onPointerDown` | Record hit, start 500 ms long-press timer (skipped for `select`) | Enter pinch mode, record initial spread |
| `onPointerMove` (< 8 px) | No-op (inside slop threshold); `select` also no-op until slop is exceeded | Scale `_cellW` / `_rowH` |
| `onPointerMove` (≥ 8 px) | `draw`/`scissors`: if on note → move/resize; else → scroll. `select`: draw marquee rectangle, intersect notes | Scale `_cellW` / `_rowH` |
| `onPointerUp` | `draw`/`scissors`: if no movement → tap (add/select/split); if timer fired → already deleted. `select`: commit marquee selection via `setSelection(ids)`; a stationary tap on a note runs the tap-select path instead | Exit pinch if last finger lifted |

**Note interactions:**

Tap behaviour depends on the active tool — the table below covers `draw`; see [Tool Modes](#tool-modes) for the full per-tool matrix.

| Action | How to trigger |
|---|---|
| **Add note (1 tick)** | `draw` tool: tap on empty cell |
| **Add note (snap length)** | `draw` tool: double-tap on empty cell — inserts note at current snap duration |
| **Solo-select note + audition pitch** | `draw` tool: tap on existing note |
| **Add/remove note in selection** | `draw` tool: double-tap on existing note |
| **Select notes at current column** | Selection action: use **Select column** in the Studio Selection inspector (or the legacy selection action) to select all notes active at `selectedColumnTick` |
| **Move selected group** | `draw` tool: drag body of any selected note (horizontal = beat-snapped tick, vertical = semitone pitch) |
| **Resize selected group** | `draw` tool: drag the right-edge handle of a selected note (rightmost 16 px, snaps to 1/16th minimum) |
| **Split selected group** | `scissors` tool: tap a selected note — splits the current selection at the tapped position |
| **Paint notes along a path** | `paint` tool: drag — inserts snap-length notes on every cell touched (skips occupied cells) |
| **Delete a note by tap** | `delete` tool: tap on the note |
| **Sweep-delete** | `delete` tool: drag — removes every note touched |
| **Long-press delete** | `draw` tool: long-press (500 ms) on note |
| **Delete selected notes** | UI delete-selection action, or `Delete` / `Backspace` key (desktop/web) |
| **Play / Stop** | `Space` key (desktop/web) |

### Explicit selection actions

| Action | How to trigger |
|---|---|
| **Select tool** | Switch to `Select`, then drag a box across the grid. All notes the box touches are selected. |
| **Replace selection** | Every new marquee replaces the previous selection. |
| **Refine selection** | Double-tap a note to add or remove it from the current selection. |
| **Select column** | Secondary shortcut — selects all notes active at the current column tick. |
| **Edit after selection** | Switch back to `Draw` to move/resize, or `Scissors` to split the selected group. |

**Beat snapping (move):**
- Beat ticks = 4 (quarter note) for 4/4; = 2 (eighth) for 4/8 time signatures
- Snaps: `round(rawTick / beatTicks) * beatTicks`

**Ruler interactions:**
- **Tap** anywhere on the ruler row to set `selectedColumnTick` → triggers detection panel
- **Drag** across the ruler to scrub `selectedColumnTick` continuously — updates the column marker and detection panel in real time

---

### `PianoRollStackBuilder`
Unified chord stack editor replacing the old `Stack Selector` and `Stack Composer` flows. Provides two views on the same final note list:

- **Chord** in Studio (**Canonico** in legacy): Quick path — pick root, quality, inversion, and duration. Changes transform the current stack.
- **Custom** in Studio (**Avanzato** in legacy): Lossless editor — add, edit and remove individual notes; insert by note + octave picker or chord degree shortcut (1–9). Hard cap at 10 notes. Exact duplicates (e.g. `C4` + `C4`) are rejected; octave doublings (e.g. `C3` + `C4`) are allowed.

The builder recognises custom voicings (e.g. `G2 C3 E3 G3 C4` displays as "C maj • 2nd inv • Custom voicing"). Unrecognised stacks show "Unrecognized custom stack". Canonical and advanced views remain synchronised — switching tabs never resets the stack. In Studio, **Add stack** inserts at the current column and keeps the inline inspector open. In the legacy portrait sheet it inserts and dismisses the sheet immediately.

---

### `PianoRollSaveStackLoader`
**Add from Library**: the Library in pick mode (`SaveBrowserPanel.onPick`), then a placement step for the save that was tapped.

- **List**: the chords of every project, the open project's first, with search and filters. Rolls, Writer versions, drum loops and saves without notes are left out (`accepts`). Nothing can be edited here.
- **Placement**: "Exact MIDI" keeps the saved notes, octaves included; "Pitch Class" puts one of each note inside the visible range (`bestMidiInRangeForPitchClass`). It starts on Pitch Class when no saved note is visible, names the notes it will add, and says how many the visible range leaves out.
- **Add stack at bar.beat.tick**: calls `addNoteStack()` at the selected column, or after the last note, then closes the sheet. When the column already has notes it asks: **Keep both**, **Overwrite** or **Cancel**.

Supports `FretboardSnapshot` (MIDI via tuning + string + fret), `PianoSnapshot` (MIDI directly from selected keys) and `HarmonyChordSnapshot` (the shape it holds).

---

### `SharedScalePicker` with `pianoRollScaleBinding`
Shared project-aware scale picker: choose a root note and a scale from the common, mode or extended categories. Highlights all matching pitch-class rows on the grid in teal. The selection is stored as `highlightedNotes` in `PianoRollState`.

When a scale is active:
- existing out-of-scale notes are checked before applying the scale and can be removed via the confirmation flow
- new notes, pasted stacks, and pitch moves that would land outside the active scale are blocked
- the active scale pill can be cleared back to `null` with `✕` to return to full chromatic note entry

---

### `PianoRollDetectionPanel`
Shows at selected column (`selectedColumnTick`). Uses shared exact-note detection APIs from `lib/utils/note_utils.dart`:

- `detectChordResultsFromExactNotes(...)` — chord matches
- `detectScaleResultsFromExactNotes(...)` — scale matches
- `formatChordSymbol(...)` / `formatScaleLabel(...)` — display labels

Displays:
- **Note chips** — one per active note. Each chip: tap to select, `×` button to delete.
- **Chords** — detected chord names, matching exact pitch-class set
- **Scales** — detected scale names, where all selected PCs are subset of scale
- **Delete Selected Note** — deletes the current note selection when present

---

### `PianoRollSavePanel`
First-class piano-roll save/load UI, opened as the Library. Wraps `SaveBrowserPanel` with `instrumentFilter: 'piano_roll'`; tapping a phrase plays its first seconds:

- **Save**: captures current `PianoRollState` as a `PianoRollSnapshot`
- **Load**: applies a snapshot to restore tempo, signature, notes, range, selection, snap, and highlights, then closes the Library
- **Add to Writer**: puts the saved phrase in the song without loading it, for saves of the open project that have notes and end within 32 bars

Separate from Add from Library, which stacks one saved chord.

---

### `PianoRollHumRecorderPanel`
Hum-to-MIDI recording panel, available on mobile, web and desktop:

- Record / Stop buttons (disabled while processing)
- Live pitch readout during recording
- "Jump to latest" button after successful import
- Pitch sensitivity selector (Strict / Balanced / Forgiving)
- Error states: "Microphone permission denied", "Microphone unavailable"

---

## Timeline Math

```
ticksPerQuarter = 4
→ 1 tick         = 1/16th note
→ 4 ticks        = 1 quarter note
→ 4×beatsPerMeasure ticks = 1 measure (4/4)
→ totalTicks     = ticksPerMeasure × totalMeasures
```

Column width in pixels: `_cellW` (default 28 px, zoom range 10–80 px)  
Row height in pixels: `_rowH` (default 18 px, zoom range 10–40 px)

---

## State Flow

```
Transport strip / inspector rail → pianoRollProvider.setTempo() / setTimeSignature() / …
                                │
                 PianoRollGrid repaints via ref.watch
                                │
     User taps cell → pianoRollProvider.toggleCellNote(midi, tick)
                                │
     User taps/drags ruler → pianoRollProvider.selectColumn(tick)
                                │
     PianoRollDetectionPanel shows chords/scales at that column
                                │
     User switches to Select → drag marquee → _onPointerUp
                                │       → pianoRollProvider.setSelection(ids)
                                │
     User switches to Draw/Scissors → edits the selected group
                                │
     Stack Builder → pianoRollStackBuilderProvider.setCanonicalRoot/Quality/Inversion
                  → addStack() → addNoteStack(current builder notes)
```

---

## Info Panel

File: `lib/ui/core/app_info_panel.dart`

A shared, dismissible help overlay available from every instrument screen. Opened by tapping the **?** button in the top-right corner of each screen header.

### Entry point

```dart
showAppInfoPanel(context, initialTab: 2); // 0 = Fretboard, 1 = Piano, 2 = Piano Roll
```

### Structure

Rendered as a modal bottom sheet at 88 % of screen height with a drag handle.

| Widget | Role |
|---|---|
| `_AppInfoSheet` | `StatefulWidget` owning a `TabController` |
| `_DragHandle` | Visual pull-down indicator |
| `_Header` | Title + close (×) button |
| `_TabBar` | Three tabs: Fretboard / Piano / Piano Roll |
| `_FretboardInfoTab` | Gesture + mode + tool entries for the fretboard |
| `_PianoInfoTab` | Gesture + tool + behaviour entries for the piano |
| `_PianoRollInfoTab` | Gesture + toolbar + panel + layout + shortcut + timeline-math entries |
| `_Section` | Section header (icon + uppercase label) + card container |
| `_Entry` | Icon badge + bold label + description text |

---

## Project lock

When a project is selected, Roll inherits its key, tempo, and time-signature.
Tempo and meter are in **Project settings**, under **•••** beside the project in
the list the header's project chip opens (`ProjectChip` in `PianoRollScreenV2`). The shared scale picker
asks for confirmation before changing or clearing the project key. Dump and
"no project" leave scale choices local.

**Scale dock / key resolution:** The piano roll's header shows a `ProjectChip`
when a project is active. The `projectConfigSyncProvider` pushes the project
key into the `highlightedNotes` pitch-class list so the grid reflects the
project scale automatically. Loading a Save in the same project preserves
the project's key and scale highlights, clears stale pending scale metadata,
and retains the Save's notes. An embedded Save scale cannot override the
project. Clearing the project key clears its scale context in Roll as well.
Dump and no-project Save loads retain their local scale behavior.

**Key-aware detection:** When a column is selected, the detection panel
(`PianoRollDetectionPanel`) benefits from the project key context. The
project scale is pushed into `highlightedNotes` via
`projectConfigSyncProvider`, so note/chord/scale detection works against the
project's tonal centre.

## Standalone Roll vs. Writer Melody Editor

The standalone `Roll` tab (`PianoRollScreenV2`) uses `pianoRollProvider` with the default container and the selected Studio appearance. Writer's isolated melody editor inherits that Studio appearance while leaving out Scale, Library, Add from Library and Add to Writer.
Both use `PianoRollGrid` and `PianoRollDetectionPanel`, but the provider scope keeps their states independent. Utility and tempo sheets retain the launching editor container, so their Consumers edit that pattern rather than the standalone Roll.
The embedded editor opens on the first note and omits the standalone project selector. Closing does not commit the draft. **Save** or **Update** writes the pattern back to Writer. **Explore** previews draft pitches and possible harmonies without changing either instrument. **Save copy** from a populated placement saves the whole edited phrase to a separate muted lane, leaving the original untouched. See the [Writer guide](writer_guide.md).

### Studio visual refinement (19 October 2026)

Compact portrait keeps the active tool labelled, the other four tools available as labelled-by-tooltip icons, and Snap visible. The utility row uses Quick / Scale / Hum / Library / Add; Hum retains the full Hum recorder tooltip and panel title. While a scale or project key is applied, Scale is outlined and tinted and its tooltip names it. Large text and short viewports retain scrolling rather than compressing targets below44px.

The ruler identifies each measure as bar:1 and labels its subsequent beats when zoom permits. Stronger beat lines, accented active-column notes and a2px selected-note outline distinguish musical state. With adequate vertical space, column context and existing selection actions sit under the grid while Stack Builder stays open. Wide canonical builders use a bounded panel; Custom and other inspectors retain their available editing space. Added notes from toolbar/builder operations are revealed vertically when no grid gesture is active; this does not change pitches, timing or the gesture state machine.
