# Muzician

A Flutter songwriting workspace for exploring harmony on guitar and piano, capturing ideas, and developing them into song arrangements and demos.

Product direction and design guidance live in [PRODUCT.md](PRODUCT.md) and [DESIGN.md](DESIGN.md); release history lives in [CHANGELOG.md](CHANGELOG.md).

**[Try it in the browser](https://muzician.bytebakehouseinc.xyz)** — free, nothing to install. No account, no cloud sync, no analytics: projects, lyrics and audio stay on the device. A Play closed test covers Android; iOS is not distributed yet.

<p align="center">
  <img src="docs/studio-redesign/evidence/02-fretboard-studio-portrait.png" width="49%" alt="Fretboard with chord detection" />
  <img src="docs/studio-redesign/evidence/04-piano-studio-portrait.png" width="49%" alt="Piano with scale highlight" />
  <img src="docs/studio-redesign/evidence/05-roll-studio-portrait.png" width="49%" alt="Piano roll with hum-to-notes recorder" />
  <img src="docs/studio-redesign/evidence/01-writer-studio-portrait.png" width="49%" alt="Writer with sections, chords, melody and lyrics" />
</p>

## Tech Stack

| Layer | Technology |
|---|---|
| Framework | Flutter 3.x+ (Impeller) |
| Language | Dart (sound null safety) |
| State | Riverpod 2.x (`NotifierProvider`) |
| Persistence | `shared_preferences` |
| Rendering | `CustomPainter` + `RepaintBoundary` |
| Music theory | `music_notes` (Dart) |
| Audio | `audioplayers` for playback; `record` for capture |
| Generated files | `share_plus` and `file_picker` for platform delivery |
| File import | `dart_midi_pro` (MIDI); `archive` + `xml` (Guitar Pro 6/7/8) and a byte reader (Guitar Pro 3/4/5), both written in-house |
| IDs | `uuid` |

## Features

The navigation (a bottom bar in portrait, a left rail in landscape) is labeled **Fretboard**, **Piano**, **Roll**, **Writer**, and **Settings**. Save System is a shared project feature rather than a navigation destination.

Fretboard and Piano keep the instrument visible while a bounded Notes / Voicings / Setup inspector scrolls independently. Compact Input/View menus replace full-width mode bars. A single selection **Actions** sheet holds note details, Save idea and Add to Writer across all inspector tabs. Voicings use a horizontal carousel with **From notes** suggestions filtered by selected pitch classes and the active scale, when set, plus independent **By chord** browsing; guitar results list the most common shapes first, and **Shapes** places moveable shapes for a chord type and slides them along the neck. See the [V2 implementation plan](docs/instrument-ux-v2/PLAN.md) and [verification evidence](docs/instrument-ux-v2/PROGRESS.md).

| Feature | Description | Docs |
|---|---|---|
| **Fretboard** | Studio 24-fret guitar workspace with Full/Solo note labels, clean/distorted electric sound, down/up strum audition, a compact Notes / Voicings / Setup inspector with common-first voicings and slidable moveable shapes, tuning and capo, Save idea, and Chord-only Writer Harmony handoff | [docs/fretboard.md](docs/fretboard.md) |
| **Piano** | Studio piano workspace with Full/Solo note labels, a compact Notes / Voicings / Setup inspector, 49 / 61 / 88-key ranges, Scale and Library shortcuts, Save idea, and recognized or exact-note Writer Harmony | [docs/piano.md](docs/piano.md) |
| **Piano Roll** | Studio timeline editor (navigation label **Roll**) with all five tools, a Stack Builder / Selection inspector, Quick, snap, pitch-range, **Hum recorder** (mobile, web, desktop) and a per-roll playback sound | [docs/piano_roll.md](docs/piano_roll.md) |
| **Writer** | Studio section sketch with **Save version**, **Writer versions**, and an auto-persisted **Draft**; removable Drums, Sample, Guitar Strum and Melody lanes, named multi-bar melodies with a Bars stepper and whole-bar length, a wrapped Melody timeline with single-pass note previews, placement limits and silent tails, unresolved-content warnings and bar-snapped resizing, repeat-aware linked reuse, independent lane sounds (new lanes default to Piano; legacy lanes retain pattern sounds), Harmony guitar tone selection, foldable sections (a view-only collapse with Collapse all/Expand all), **Move bars to new section…** to move a bar interval into its own section (lanes with nothing in the interval are not cloned), **Reorder lanes…** within each kind group, **Move lane to section…** for one whole lane, and **Merge with next section…** to append a section to this one with its lanes fused or passed over, **Split bar** to put several chords in one bar by beats, a read-only **Preview** of any bar's chords on its lane's Fretboard or Piano, **Play along** following any lane during playback — current/next chords for Harmony and Guitar Strum lanes, Piano, Fretboard and Piano roll views for Melody lanes, a read-only step sequencer for Drum lanes (panel or full screen; on a phone play along opens landscape-only full screen, with a one-time coach tour) — and practice count-in, live slower tempo, a selectable section loop zone, pause, and live chord-lane mute, project-scoped undo/redo, **Import** of `muzician-exchange` v1 files, filing their chords in the Harmony library as Fretboard and Piano shapes and opening any bar's chords in either instrument, **Import** of Standard MIDI files (`.mid`/`.midi`) as Melody and Drum lanes, and of Guitar Pro 3/4/5/6/7/8 files (`.gp3`/`.gp4`/`.gp5`/`.gpx`/`.gp`, read by in-house readers) with the string and fret of guitar notes shown on the Fretboard and notes that have none kept by pitch, each with a summary of what the Writer could not keep (no chords are detected; the mobile file filter is not verified on a device) | [docs/songwriter.md](docs/songwriter.md), [Writer guide](docs/writer_guide.md) |
| **Save System** | Project-scoped saves with Writer-managed section/category folders, composite Harmony chord snapshots, shared canonical content, protected linked work, and startup recovery for malformed or interrupted saved data | [docs/save_system.md](docs/save_system.md) |
| **Settings** | Compact, divider-grouped device preferences for Studio / Studio Muzician appearance, Sharps/Flats spelling, project Harmony defaults, preview volume and scale warnings; preserved recovery backups remain available here; on web, Android, iOS, macOS and Windows, **Send feedback** opens the in-app feedback composer | [docs/save_system.md](docs/save_system.md), [docs/feedback.md](docs/feedback.md) |
| **Feedback** | Settings → **Send feedback** (web, Android, iOS, macOS and Windows), or shake an Android or iOS device: sends a message, an optional reply email and coarse app/device details to the developer; projects, lyrics, saves and audio never leave the device | [docs/feedback.md](docs/feedback.md), [privacy policy](https://muzician.bytebakehouseinc.xyz/privacy) |

## Project Structure

```
lib/
  main.dart                   ← App shell, tab navigation, screen layouts
  theme/
    studio_theme.dart         ← Immutable Studio palettes and semantic UI colors
    muzician_theme.dart       ← Legacy palette retained for compatibility views
  models/                     ← Immutable data types
  schema/rules/               ← Validation, music math, default state factories
  store/                      ← Riverpod providers and project-scoped undo history
  utils/                      ← Cross-platform helpers (note playback, pitch detection)
    note_utils.dart           ← Chord/scale detection, formatting
    note_player.dart          ← Synthesised audio note playback engine
    note_player_io.dart       ← IO (mobile/desktop) audio backend
    note_player_web.dart      ← Web audio backend
    mic_pitch_session.dart    ← Thin `record` mic wrapper (mobile, web, desktop), feeds HumPcmFramer
    hum_pcm_framer.dart       ← Pure PCM16 → PitchFrame windowing (no microphone needed to test)
    timbre_synth.dart         ← Organ / synth lead / bell sample renderers
  ui/
    save_browser_panel.dart   ← Reusable folder-browser save/load panel
    core/                     ← Shared dialogs and info panels
  features/
    fretboard/                ← Guitar fretboard, tuning, capo, and voicings
    piano/                    ← Piano keyboard and harmony tools
    piano_roll/               ← Note editor and hum-to-MIDI
    songwriter/               ← Section, chord, lyric, melody, drum, strum, and audio writing
    save_system/              ← Save system barrel export
docs/
  fretboard.md
  piano.md
  piano_roll.md
  songwriter.md
  writer_guide.md
  save_system.md
  feedback.md
  superpowers/
    HANDOFF-songwriter.md
    plans/                    ← Implementation plans, including the approved songwriting workflow plan
    specs/                    ← Design specifications
```

## Notes (Fretboard & Piano)

- **Note spelling:** Settings → **Prefer flat note names** switches musical labels between Sharps (default) and Flats throughout the app. A D# minor pentatonic project displays as Eb minor pentatonic when enabled. Custom Save names and named exact Harmony stay literal; changing spelling does not change the project key or notes.

- **Out-of-key confirmation:** When a scale highlight is active and the user tries to add a note that falls outside the highlighted scale, the app shows an "out-of-key" confirmation dialog (with a "Don't show again" option). See [lib/ui/core/out_of_key_dialog.dart](lib/ui/core/out_of_key_dialog.dart).

- **View modes:** Both fretboard and piano offer **Full** (all note labels) and **Solo** (selected positions only), independently of Chord/Free input. Serialized values remain `exact` / `exactFocus` for compatibility. See [lib/features/fretboard/fretboard.dart](lib/features/fretboard/fretboard.dart) and [lib/features/piano/piano_keyboard.dart](lib/features/piano/piano_keyboard.dart).

- **Appearance:** Settings → **Appearance** switches between **Studio** (default graphite / mint) and **Studio Muzician** (night / sky / teal / violet). The choice is saved on this device and applies to Fretboard, Piano, Piano Roll, Writer, and shared panels.


## Running the App

```bash
# Install dependencies
flutter pub get

# iOS Simulator
open -a Simulator
flutter run

# Physical iPhone (or use Codex environment action: Deploy to iPhone)
bash scripts/run_ios_iphone.sh

# Android
flutter run -d <device-id>

# Specific device
flutter devices
flutter run -d <id>

# Tests and static analysis
flutter test
dart analyze
```

For a physical iPhone, connect and unlock the device, trust this Mac, enable iOS Developer Mode, and sign in to an Apple development account in Xcode so automatic signing can create a provisioning profile. The Codex environment's **Deploy to iPhone** action builds a signed Release app, installs it, and launches it directly without attaching the Flutter debugger; you can disconnect the phone after it opens. If more than one physical iPhone is connected, set `MUZICIAN_IOS_DEVICE_ID` to the intended device ID before running the script. The action uses the newest full Xcode installed in `/Applications`, so it can deploy to devices running newer iOS versions even when an older Xcode remains selected globally.

## Architecture Notes

- All heavy rendering (fretboard, keyboard, piano roll grid) uses `CustomPainter` with `RepaintBoundary` to isolate repaints.
- The piano roll uses a raw `Listener` (not `GestureDetector`) for pointer events to bypass Flutter's gesture arena — necessary for reliable resize and pitch-drag on iOS touch.
- Pinch-to-zoom on the piano roll is tracked via a `Map<int, Offset>` keyed by pointer ID, updating `_cellW` / `_rowH` in `setState` on every move.
- State is never mutated — all store methods return a new `copyWith` state.

## License

MIT — see [LICENSE](LICENSE). The licence covers the code; the Muzician name and logo are not licensed with it.
