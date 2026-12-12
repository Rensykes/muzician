# Writer: play-along rework 4 — tempo stepper

Decision (user, via form): after PR #69, the practice tempo control was the
only borderless control in a row of bordered toggles ("Il tasto per il
playback speed è l'unico senza bordo in una riga di bottoni"). Chosen:
STEPPER −/+. Issue #70.

## Design

`PracticeControls` replaces the tempo `PopupMenuButton` with
`_PracticeTempoStepper`: three segments [−] [value] [+] in one bordered
box that reuses `_PracticeToggle`'s exact language — height 44, radius 8,
`glassBorder` border (sky border + sky-tint background while the tempo is
below 100%, i.e. the toggle's `selected` state), semibold 13px value text,
thin glass dividers between segments. No new theme tokens.

Behaviour:

- Presets are the existing `_tempoChoices` [50, 60, 70, 75, 80, 90, 100].
  − steps to the next lower preset, + to the next higher (robust to a
  non-preset percent set through the API: nearest preset in that
  direction). Clamped: at 50 − is disabled (null tap, muted icon), at 100
  + is disabled. Every tap calls the existing
  `PracticeNotifier.setTempoPercent`, so live mid-run tempo (iteration 1)
  and count-in behaviour are untouched.
- Keys: `practiceTempo` on the stepper box (the value control), new
  `practiceTempoMinus` / `practiceTempoPlus` on the two buttons. The old
  `practiceTempo_<percent>` menu-item keys retire with the menu.
- Semantics: buttons labelled "Decrease practice tempo" / "Increase
  practice tempo" (enabled state exposed), whole-control tooltip keeps
  "Practice tempo — applies live while playing"; the value reads e.g.
  "90%".

Layout: the stepper cell takes flex 2 against flex 1 for the three toggles
in the controls row, so − / value / + each get a viable share at 390px and
in phone landscape without shrinking below 44px height or the buttons'
hit areas; padding inside segments is tightened instead.

## Unchanged (explicit non-goals)

Lane, View and loop-zone triggers stay text-only (iteration 3). Global
`PopupMenuTheme`, menu items and their checks unchanged. Playback, loop
zone, pause, mute and count-in behaviour unchanged.
