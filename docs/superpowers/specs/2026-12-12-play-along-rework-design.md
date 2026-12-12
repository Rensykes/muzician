# Writer: play-along rework — design

Decisions taken with the user (lead brief, 2026-12-12). Implementation detail
for the issues below; user-facing behaviour is described in
`docs/writer_guide.md` ("Play along").

Issues:

- #58 — practice controls live (tempo + chord mute mid-run) and tooltip semantics
- #59 — play-along Piano roll highlights sounding notes
- #60 — mobile forced full screen on open + first-opening tutorial
- #61 — global PopupMenuTheme + current item in play-along menus

## D1 — Mobile forced full screen (in-app only) — #60

There is no OS/browser fullscreen: iOS Safari does not support element
fullscreen, and the Flutter `Dialog.fullscreen` already is the mobile maximum.
Instead, opening play-along on a narrow surface (width < 600, the existing
full-screen breakpoint) goes straight into the existing in-app
`Dialog.fullscreen` (`playAlongFullScreenView`), with no inline panel layout
at open time, in portrait and landscape. Wide surfaces (>= 600) are unchanged:
inline panel plus the existing full-screen button. Exit is the existing
`playAlongFullScreenClose` button; closing full screen does not stop playback
(existing behaviour preserved).

Implementation: one toggle entry point, `togglePlayAlongOpen` in
`lib/features/songwriter/songwriter_play_along.dart`, used by the header
button and the Writer menu tile. On narrow surfaces it pushes the dialog from
a post-frame callback (never mid-build); `showPlayAlongFullScreen` has a
showing-guard so a double call cannot stack dialogs. The panel stays mounted
underneath the dialog and reappears when the dialog closes (existing
open/close semantics).

## D2 — Global popup menu theme + current item — #61

`StudioTheme.data` now defines a `PopupMenuThemeData` from the existing
palette tokens (`dialogBg` surface, `glassBorder` shape at radius 12,
elevation 8, transparent surface tint, palette text/icon styles), so every
`PopupMenuButton` in the app inherits it; the legacy isolated theme is
intentionally untouched. In the three play-along menus (tempo
`practiceTempo`, Lane `playAlongLane`, View `playAlongView`) the current item
shows a check icon and sky-accented semibold text via `_checkedMenuLabel`,
with a fixed 24px gutter keeping labels aligned. All widget keys unchanged.

## D3 — Piano roll sounding-note highlight — #59

`_PianoRollScene` watches `playAlongSoundingNotesProvider` by signature (the
same pattern as `_PianoScene`) and passes the sounding note ids to
`_PlayAlongRollPainter`. Active notes (`startTick <= tick < endTick`) get a
second paint pass in `palette.sky` — the accent the Piano/Fretboard scenes
light sounding notes with — drawn taller than the teal note bodies.
`shouldRepaint` compares the active id sets; the notes layer stays isolated
in its `RepaintBoundary`, and the separate per-tick playhead painter is
unchanged.

## D4 — First-opening tutorial — #60

The existing coach tour (`lib/ui/core/coach_overlay.dart`) gains play-along
steps in `lib/features/songwriter/songwriter_coach_steps.dart`: practice
controls (live semantics) and leave/full-screen guidance, with separate
`PlayAlongCoachKeys` for the panel surface and the full-screen surface (both
can be mounted at once on a phone). The tour auto-starts post-frame at the
first play-along opening only — on wide surfaces targeting the panel, on
phones from inside the full-screen dialog after it is built. The seen flag is
a new persisted `AppSettings.playAlongTutorialSeen` field
(SharedPreferences, following the `settings_store` pattern) and is set before
the tour starts, so it never re-opens automatically. The manual `?` help tour
is unchanged and also includes the play-along steps when the panel is open.

## D5 — Live practice tempo and chord mute — #58

- **Tempo**: the tick loop re-reads `songwriterPracticeProvider` every tick
  (`refreshLiveTickDuration` in `startPlayback`). `TickPacer` gained
  `setTickDuration`: boundaries already awaited keep their timing, later
  intervals use the new duration (piecewise accumulation; `elapsedTicks`
  keeps rising across count-in and loop jumps). Voice durations dispatched
  after the change (chord gate, sequenced notes, strum strings) use the new
  tick duration. A `tickDurationOverride` (tests/profiling) still wins.
  Recorded audio clips are scheduled at Play and are not started/stopped by
  mid-run tempo changes (existing limitation, preserved).
- **Chord mute**: events are always flattened from the project as written
  (no more flatten-time `withChordLanesMuted` snapshot for the transport).
  At dispatch, each tick reads `muteChordsActive` live: while on, Harmony /
  Save `noteGroups` and Guitar Strum `strokeGroups` are skipped; sequenced
  melody notes, drums and clips are unaffected, and unmuting resumes chords
  from that tick. The project is never mutated.
- **Count-in** remains next-Play by definition; its tooltip says so. Loop was
  already live and is unchanged. No widget keys were renamed.

Assumption recorded: D1's "no inline panel" is satisfied at opening time
(direct-to-fullscreen); exiting full screen returns to the still-open inline
panel, matching the pre-existing desktop semantics.
