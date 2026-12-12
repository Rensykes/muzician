# Writer: play-along rework 3 — minimal text triggers

Decision (user, via mockup): variant A MINIMAL for the play-along dropdown
triggers, after on-device feedback on PR #67 ("the button that opens the
dropdown still looks tacky"). Issue #68.

## What changes

`_PlayAlongTrigger` in `lib/features/songwriter/songwriter_play_along.dart`
loses its box entirely: no filled `Material` surface, no border, no
elevation/shadow, no pill radius. It is now a text row — small sky icon
(16px), current value in foreground semibold text, small muted chevron
(16px) — with a 44px minimum height that is hit area (padding) only, so
visually it aligns with the surrounding text controls. This applies to all
four triggers: tempo (`practiceTempo`), Lane (`playAlongLane`), View
(`playAlongView`) and loop-zone (`practiceLoopSection`). Keys unchanged.
The loop-zone value stays one line with ellipsis (`Flexible`, the
iteration-1 overflow fix), and its tooltip now carries the full value text
plus the boundary note.

## Press feedback (chosen option)

No splash at all was considered via a scoped `NoSplash` theme around each
`PopupMenuButton`, but the popup route captures themes from the button
(`capturedThemes.wrap`), which would also silence the menu items' own
feedback — and the items must not change. The chosen discreet option is
therefore the `PopupMenuButton`'s own InkWell ripple, square-clipped to
the text row (`borderRadius: BorderRadius.zero`, `enableFeedback: false`
for sound/haptics): a minimal bounded ripple over the panel surface, no
coloured block behind the text. Reliable on all platforms, zero behaviour
change.

## What stays identical

- Global `PopupMenuTheme` (iteration 1) and all menu items, checks and
  accents — untouched.
- Menu opening, selection, initial values and all practice state.
- Semantics: buttons keep their labels; long triggers keep tooltips
  (loop-zone tooltip now shows the complete zone text).
- No other control or panel changes.

## Verification

Widget tests assert the opposite of iteration 2's surface checks: no
`Material`/`Container` box on the trigger subtree, icon + value +
chevron present, hit height >= 44, keys unchanged, and the tempo menu
still opens and selects (75%) as before.
