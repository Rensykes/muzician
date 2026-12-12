# Writer: play-along rework 2 — design

Iteration 2 of the play-along rework (PR #62 merged as `2b99a67`), from
on-device iPhone feedback. Decisions taken with the user (lead brief).

Issues:

- #63 — mobile landscape-only full screen + close button that closes
- #64 — selectable loop zone for all sources and lanes
- #65 — redesigned play-along menu triggers
- #66 — Pause button in the transport

## #63 Mobile landscape-only full screen, close means close

On a narrow surface (< 600px) opening play along locks the device to
landscape (`SystemChrome.setPreferredOrientations([landscapeLeft,
landscapeRight])` in `togglePlayAlongOpen`) and pushes the existing in-app
`Dialog.fullscreen` post-frame; there is no inline panel layout and no
settled portrait layout. Desktop/web >= 600 is unchanged (panel + manual
full screen, no orientation lock).

All exits run one cleanup in `showPlayAlongFullScreen`'s `finally`:
orientations are restored to all values, and for the mobile-forced surface
playback is stopped and `setOpen(false)` is applied — so the close button,
Android/system back, route pop and errors all behave the same. There are no
duplicated static flags; the route-currency guard from iteration 1 remains
the only double-open protection.

The top button on the mobile-forced surface is now `Icons.close` with
tooltip/semantics "Close play along" (it closes play-along and stops
playback; no invisible audio). On desktop manual full screen the same button
keeps its previous meaning (exit to the panel, playback continues) — the
mobile surface *is* play-along, the desktop one is an auxiliary view.

The portrait-stacked `_FullScreenChords` variant is kept only for narrow
desktop windows (resized browser windows can still be tall and narrow); on a
phone the landscape lock means it is never settled into. During the rotation
transition a portrait frame may render briefly; that is harmless.

Tutorial sequencing: orientation lock -> post-frame dialog -> post-frame
tour. The coach overlay previously dismissed itself on any size change;
it now tracks the new size and recomputes the spotlight rect per build
(rects were already recomputed every build, so continuation is safe), which
keeps the first-opening tour alive across the forced rotation. Step texts
updated for forced landscape + the close X.

## #64 Selectable loop zone, all sources and lanes

The loop is a transport-level tick range, independent of the followed lane
and of where the timeline came from (native sections, GP/MIDI imports,
expanded repeats all flatten to the same expanded timeline):

- `PracticeOptions.loopSectionId` (session-only, stable section id; null =
  whole song). Semantics: repeats resolve by `resolvePracticeLoopZone` —
  the expanded occurrence containing the playhead wins, otherwise the first
  occurrence; unknown/null/empty timelines fall back to the whole song
  (0..total), labelled as such, never a crash.
- The tick loop resolves the zone live each tick: at `tick + 1 == zone.end`
  it jumps to `zone.start`, resetting the event/clip cursors exactly like
  the previous pass loop. Loop off = no jumps (unchanged). Changing the zone
  mid-run applies from the next zone boundary (tooltip says so).
- UI: the Loop toggle (`practiceLoop`, unchanged) gains, while on, a
  `practiceLoopSection` selector underneath the toggle row. The trigger
  reads `Loop: <section> (bars A–B)` for the occurrence holding the
  playhead (or `Loop: Whole song (bars 1–N)`), and its menu lists every
  section of the expanded timeline with name + bar range (the visual zone
  selection; there is no separate timeline surface in the panel to attach
  chips to, so the list with ranges and the current-zone check is the
  visual selection), plus the whole-song fallback item. Selecting a zone
  also enables the loop.

Known limit: `practiceLoopJumps` (previous pass->pass map) is retained in
the rules for compatibility/tests but the transport no longer uses it.

## #65 Menu triggers rebuilt

One shared `_PlayAlongTrigger` draws all play-along menu triggers (tempo,
Lane, View, loop zone): filled `Material` surface (`dialogBg`, sky-tinted
when a non-default state is selected), radius-10 shape with glass/sky
border, accent icon left, current value in foreground semibold, chevron
right, minHeight 44. `PopupMenuButton` keeps supplying InkWell
hover/pressed/focus and tap handling around it, and keeps the existing keys
(`practiceTempo`, `playAlongLane`, `playAlongView`, new
`practiceLoopSection`). The iteration-1 global `PopupMenuThemeData` and the
checked menu items are unchanged; only the triggers changed.

## #66 Pause in the transport

New `SongwriterPlaybackStatus.paused`. `pausePlayback()` (only while
playing) parks the tick loop on a gate completer and freezes the pacer
clock (`TickPacer.begin/endPause` absorbs the paused span, so resume does
not burst catch-up ticks). No new ticks or events are dispatched and a
count-in in progress freezes with the clock (its countdown state is kept).
`resumePlayback()` (also reached by the existing Play buttons, since
`startPlayback` resumes a paused transport) continues from the frozen tick
without count-in again. Stop generation-gates the parked loop, clears
count-in and returns to idle (parked start tick applies, as before).
Live tempo/mute changes during pause are read on resume like any other
tick; the loop zone stays live after resume. Sounding voices ring out
naturally (durations are short); pause does not hard-stop voices.

UI: `_PauseButton` (key `practicePause`, enabled only while playing) sits
beside the fullscreen Play/Stop button; the Play button reads Resume while
paused. The Writer header transport inherits the same semantics through
`startPlayback`.

## Known limits

- Orientation lock is best-effort on desktop/web (no-op there by design);
  it is only requested on the < 600px surface at opening time. A landscape
  phone (>= 600px wide) follows the existing wide path (panel), per the
  agreed threshold.
- Recorded clips keep their Play-time scheduling (iteration-1 limit).
- The loop selector row appears under the toggles only while Loop is on;
  this makes the panel taller in that state by design.
