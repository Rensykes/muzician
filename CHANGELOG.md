# Changelog

All notable changes to Muzician are recorded here. User-visible changes are listed; internal refactors and test work appear only when they change behaviour.

The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and versions follow [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Added

- Piano Roll: **Add to Writer** puts the whole phrase in your song in two taps, on the first free bars of a Notes track, with the same notes, lengths and timing. If the section has no Notes track or no room, a new track (or a new section) is proposed, with the sound of the Roll when Writer has it. One **Undo** in Writer takes everything back, and the Roll stays as it was. Whole rolls saved in the **Library** have the same action, there and in the Writer's **Versions** › **Section blocks**.
- Library: tap a save to hear it before loading; search by name, chord or notes (`F A` finds every shape containing both); filter by chords, free ideas and saves used in Writer; choose a folder while saving; and use **Organise** to select several saves, move them, drag them into order and manage folders.
- Writer: while playing, every track shows what is sounding: the playhead crosses melody, drum and strum rows, and the notes, hits and strokes of the moment light up. Pausing Play along keeps them in place.
- Fretboard: 16 more tunings, now grouped as **Standard**, **Drop**, **Open** and **Alternate** in Setup: C#, C and B standard, Drop C#, A#, A and Double Drop D, Open Dm, E, Gm, A and C, DAEAC#E, CGDGBD, all fourths and New Standard. Guitar Pro tracks in these tunings now keep their string and fret.
- Writer: preview Guitar Pro tracks before opening or practising, explore draft phrases on Piano or Fretboard, audition harmony ideas and save independent muted variations. Play along supports either phone orientation.
- Appearance: **Studio Flow · Mint** and **Studio Flow · Lime**, two themes with a new layout and typeface for Writer, Fretboard, Piano, Piano Roll and Play along: one clear main action per screen, tracks drawn as note and drum previews, chord actions beside the chord, and a strip under the Piano keys that shows and moves the visible octaves. They replace Studio and Studio Muzician; Lime is the default, and a theme you had already chosen stays.
- Writer: a track can be moved up or down among the tracks of its kind, or to another section with **Move to section…** (refused when a block would fall past its end), and **Merge with next section…** joins two sections (the next section's bars go on this one's, with matching tracks fused and the rest passed over; refused when a repeat or an out-of-section block would be lost). **Move bars to new section…** leaves behind the tracks that have nothing in the moved interval. All safe with Undo.
- Writer: sections can be **folded** by tapping their name, or all at once from the Writer menu — a folded section shows only its heading and a summary line, nothing is saved or lost, and playback reopens the section it enters; and **Move bars to new section…** moves a chosen interval of bars, with every track's chords, notes, patterns and lyrics, into a new section right after the original (blocks crossing a boundary are split there, an interval that would cut an audio clip or a repeating pattern is refused with the reason shown), so a long import without section marks can be broken into manageable sections. Both are safe with Undo.
- Writer: **Play along** can follow any track: pick a Notes track to view it on Piano, Fretboard (a window of frets right of the nut around the sounding notes, with folded notes named) or Piano roll, or a Drums track as a read-only step sequencer that keeps the current column on screen; chord tracks keep the current/next chords.
- Fretboard and Piano: on a phone held in landscape the board takes the full width (about 11 frets or 17 keys in a 764 px-wide workspace, i.e. a 844 px-wide phone screen minus the navigation rail, instead of 6 and 10) and the inspector (Notes / Voicings / Setup) moves into a side panel, closed by default, opened with the **Inspector** button in the header, so selection, inspector tab and board scroll survive rotation. Portrait, tablet and desktop layouts are unchanged.
- Writer: **Import a song** also reads Guitar Pro 6, 7 and 8 files (`.gpx`, `.gp`) as a new project, with a reader written for Muzician (no third-party Guitar Pro library): the tempo (averaged when it changes), first time signature and key, rehearsal marks as section names, one Notes track per track of the file and one Drums track, songs over 32 bars split into sections, and a repeat of one section as its repeat count. Guitar notes keep their **string and fret** and play on the Fretboard, which the import sets to the file's guitar tuning (the dialog says so and offers **Restore** for the previous tuning; repeat counts are limited to 32); a note that has no string and fret in the file (Guitar Pro 6 voices, keys, strings), or sits on a bass, a seven-string or a non-preset tuning, is imported with its exact pitch and no Fretboard position instead of being dropped or put on string 0 / fret 0. A dialog counts what the Writer could not keep: tempo, meter and key changes, tuplets and fine timing, grace notes, drum sounds with no lane, repeats it could not keep, and the techniques and mixer it does not read. Guitar Pro 3, 4 and 5 files are read too (see the next entry); corrupt or non-Guitar Pro files are refused and the current project is unchanged. Not verified on a device: the iOS and Android file filter.
- Writer: **Import a song** also reads the binary Guitar Pro 3, 4 and 5 files (`.gp3`, `.gp4`, `.gp5`; versions 3.00, 4.00, 4.06, 5.00 and 5.10) with a second reader written for Muzician (no third-party Guitar Pro library, nothing copied from one): the same project as for Guitar Pro 6/7/8 — tempo (averaged when a beat changes it), first time signature and key, rehearsal marks as section names, one Notes track per track of the file and one Drums track, the **string and fret** of each guitar note on the Fretboard (the dialog sets the tuning and offers **Restore**), ties, a capo, repeats as a section's repeat count — and the same dialog of what was lost (grace notes, bends, slides, harmonics and other effects, chord diagrams, lyrics, mixer). A version outside that list, a truncated or corrupt file is refused with a specific message and the current project is unchanged (#53). The summary of every Guitar Pro import now also lists each kept repeat's final count (for example “Part 2” plays 3 times) and names chord diagrams among what is not imported; a score of more than 1,000,000 notes is refused.
- Writer: **Import a song** also reads Standard MIDI files (`.mid`, `.midi`) as a new project: the tempo (averaged when it changes), first time signature and key, one Notes track per track of the file (named after it, with its guitar or piano sound, volume and pan) and one Drums track from the drum channel, with songs longer than 32 bars split into sections (a marker starts a new one). A dialog lists what the Writer could not keep, with counts: tempo, time-signature and key changes, notes moved to the 4-steps-per-beat grid, notes cut short or merged, dropped drum sounds and out-of-range notes, velocity and controllers; it also says that no chords are detected. Corrupt, empty or non-MIDI files are refused, and the dialog says the current project is unchanged. Not verified on a device: on iOS and Android the file filter (`json`, `mid`, `midi`) may grey out `.mid` files.
- Writer: **Play along** follows the track you pick in its **Track** menu when the project has more than one; a section without that track stays empty.
- Writer: **Split bar** divides a bar by beats (in 4/4: 2+2, 3+1, 1+3, 2+1+1, 1+2+1, 1+1+2, 1+1+1+1) — an empty bar, a chord of one or more bars, or an imported bar — then asks for each part's chord in turn; parts that repeat the chord before them are held, not struck again. **Change** sets one part's chord, **Change split** regroups the bar and **Merge bar** turns it back into one chord, each with undo; a time-signature change keeps every part on its beat.
- Writer: **Play along** shows the chord being played and the next one, with the beats left before the change, on the chord track's instrument while the Writer plays, in a panel under the header or full screen. Practice options for the session: a one-bar count-in, 50–100 % tempo, a section loop and muting the chord lanes; none of them changes the project.
- Writer: **Preview on Fretboard** / **Preview on Piano** in a chord bar's menu shows the bar's chord on its track's instrument without leaving the Writer: the bar's own shape first, then other common voicings to step through, one chip per chord on bars with several chords, and a shortcut to open it in the instrument. Nothing in the bar changes.
- Fretboard: **Shapes** in Voicings lists the moveable shapes for a chord type (E, A, D, C and G shapes, compact and power shapes, for all 17 chord types), each labelled with its root string and chord degrees. Tap one to place it at the chosen root, then slide it along the neck with ◀ ▶: the chord name follows. Shapes adapt to the tuning and capo.
- Writer: **Import a song** reads a `muzician-exchange` v1 file, validates it against the bundled schema, and creates a new project from it — no project needs to be open — with the file's tempo, key, sections and chords; sub-bar chords play on their own beats and keep the names and Roman numerals written in the file.
- Writer: imported chords are saved to the project's Library as Fretboard and Piano shapes, and each chord of an imported bar, including sub-bar ones, opens in the Fretboard (with its tuning, capo and frets) or the Piano.
- Feedback capture: a composer in Settings, or a shake on a phone or tablet, sending the message with app version, platform, OS version, screen, locale and the tab you were on. Delivery goes through Firestore with create-only rules; nothing is readable back.
- Feedback is available on web, Android, iOS, macOS and Windows.
- Piano Roll: each roll keeps its own playback sound, with organ, synth lead and bell timbres, chosen in **Roll setup**.
- Hum to notes now works on web and desktop as well as mobile, with 16 ms PCM framing and an adaptive noise gate.
- Writer: a piano chord track can have a **rhythm** too, from **Rhythm** in its sheet, from **Plays…** on a rhythm without chords, or with **Add to Writer** on a saved one: the strokes are whole chords that take the place of the once-a-bar strike.
- Writer: **+ Add track** starts with **In this song**, the tracks other sections have and this one does not: one tap brings the track in with its name, instrument, sound, volume, pan and rhythm. The empty tracks are under **New**.
- Writer: a track is now the same track in every section. New sections go on with the song's first chord track, imported files keep one track per track of the file, and songs you already have get their tracks the first time they are opened, with nothing else changed.
- Writer: a chord track's **Rhythm** is chosen in three taps: **•••**, **Rhythm**, then one of the song's rhythms, a starter (**Every beat**, **Eighths**, **Off-beat**, **Folk**) or **New rhythm**. It goes to this section or to the whole song, on guitar and on piano, and **Listen** plays a bar of each before you choose, without changing the song.
- Writer: **Rhythm** in a chord's sheet changes only the bars of that chord, or the ones you pick.
- Writer: a rhythm has a name, says in how many places it is used, and **Edit a copy** changes it for one track only.
- Writer: every guitar track has its own sound, clean or distorted, in this section or in the whole song.
- Writer: **Play along** shows the strokes of the bar under Now and Next for a chord track with a rhythm, the one that sounds larger.
- Writer: **Mixer**, in the Writer's menu, sets a track in the whole song: mute, volume and pan go to every section that has it, in one **Undo**. Where the sections differ it says **Mixed**, or in how many the track is muted, and changes nothing until you do. A section's Mixer can be widened to **Whole song**.
- Writer: **Rename…** on a track of several sections gives the name to this section or to the whole song.
- App icon: a new icon, the note with a wizard hat, and it follows the theme on Android and iOS: lime with **Studio Flow · Lime**, mint with **Studio Flow · Mint**. iOS says that the icon changed; Android changes it when you leave the app.

### Changed

- Privacy page: describes when the microphone is used and the technical details sent with feedback.
- Library: redesigned for Fretboard, Piano, Piano Roll, drum loops and Writer saves. All the project's saves are listed at once under their folders, as cards with a chord box, keyboard, melody or drum preview; wide screens show folders, saves and details side by side, and going back to a narrow one shows every folder again. **Load** closes the Library. The list/grid switch and the previous/next arrows are gone.
- Library: **Add to Writer** (previously **Use in Writer**) also works for saves inside project folders, not only at the project root.
- Fretboard, Piano and Piano Roll: the **Scale** button is outlined and tinted while a scale is applied, and names it for screen readers.
- Scale drawer: consistent margins and spacing, centred labels and full-size touch targets.
- Writer: **Play along** practice tempo is now a −/+ stepper over the 50–100 % presets, bordered like the other practice toggles and clamped at both ends; it still applies live while playing (#70).
- Writer: **Play along** dropdown triggers (tempo, Track, View, loop zone) are now plain text rows — small accent icon, current value, chevron, no box around them; menus and their checked choices are unchanged (#68).
- Writer: **Play along** on a phone now opens landscape-only full screen (rotating the phone if needed) and its ✕ closes play along and stops playback; the loop repeats a selectable section zone (with bar ranges, for every track and source, whole song as fallback), the menu triggers are filled surfaces with icon + current value, and a **Pause** button freezes/resumes the transport (#63, #64, #65, #66).
- Writer: **Play along** practice tempo and chord mute now act live while playing — changing the tempo re-prices the following ticks and toggling Mute silences/resumes only the chord tracks, with their rhythms and voicings, from that tick, with melody, drums and audio untouched; the first time play along opens, a short coach tour explains the controls, and on a phone play along opens straight into full screen (#58, #60).
- Writer: the play-along **Piano roll** view highlights the notes sounding now in the accent colour (#59).
- Menus: popup menus app-wide now use the glass surface, shape and text of the current theme, and the play-along Track/View/tempo menus check the current choice (#61).
- The app builds on Flutter's standalone `material_ui` package, since Material is deprecated in the framework itself; screens, dialogs and notifications look the same.
- Web: the Writer's sound is mixed on its own audio thread, so a busy screen no longer makes it crackle.
- Web: on the hosted app the Writer's notes sound about 28 ms sooner (a shorter audio buffer, 512 frames, now that the mixer is off the main thread); a page served without the COOP/COEP headers keeps the longer one.
- Writer: on the web too, chords, strums, notes, drums, the click and previews play on the low-latency engine (WebAssembly), from the first tap or click on the page.
- Writer: a bar with several chords reads like a lead sheet — each chord as wide as it lasts, with its numeral, over a strip of beat marks — and stacks the chords with their start beats when the cell is narrow; the chord that sounds lights up during playback.
- Writer: the bar sheet of a split bar lists its chords with start beat, length and numeral, each with a **Fretboard** and a **Piano** button, instead of one line per chord and instrument.
- Writer: the chord preview picks a chord of a split bar from a segmented bar shaped like the bar, and shows the chord's Roman numeral.
- Writer: **Play along** is a flat band with Now and Next tiles, the Roman numerals, a beat strip that follows the bar, a cue on the last beat before a change, four equal practice toggles and, full screen, a large Play/Stop button.
- Fretboard: **By chord** and **From notes** list the most common shapes first: open chords, then the moveable barre shapes, then playable root-position shapes, and inversions and shapes needing more than four fingers last.
- The Song workspace is gone. The Writer keeps the playback harness, the audio clip sink and the saves, and persisted Song data is discarded during hydration.
- Writer: what a section plays is drawn as **tracks**, all with the same header: follow in Play along, name, sound, mute and **•••**. A chord track holds its rhythm and its voicings in one frame, and Mute silences them together. The mute icon can now be tapped.
- Writer: a track's name or **•••** opens its sheet: **Follow**, **Mute** and **Mixer**, how it plays (sound, repeat, instrument, rhythm), its blocks, then **Rename…**, **Move up** / **Move down**, **Move to section…**, **Duplicate** and **Delete track**. Every kind of track has the same actions, and one that cannot run stays in place and says why.
- Writer: strumming is the **rhythm** of a chord track, chosen in the track's sheet instead of in a lane of its own. The **Source** menu is gone; a rhythm without chords stays visible, with **Plays…** to choose them.
- Writer: melody, drum, rhythm and audio blocks share one sheet: **Edit**, **Play from here**, **Repeat / reuse…**, **Placement…** (previously **Adjust placement**), **Rename saved idea…**, **Make unique…** and **Delete block**. Free bars of a drum track can be tapped to add a pattern there.
- Writer: deleting a track or a block happens at once, with **Undo**, instead of asking first. A chord track goes, and comes back, with its rhythm and voicings.
- Writer: the **Mixer** lists tracks in the order of the section, each rhythm under its chords.
- Writer: in a chord bar's sheet, **Add chord** and **Change chord** hold the choice **From library** (previously the separate **Add from library** and **Replace chord**); **Voicings**, **Save a copy to Library…**, **Rename saved idea…**, **Delete chord** and **Delete voicing** replace **Voicings & library**, **Create standalone Save**, **Rename** and **Remove save**.
- Writer: the header's title is the project's name and opens the project picker. Beside it **Draft**, **Saved** or **Edited** says how the song stands against its versions and opens them, and **Redo** joins **Undo**. BPM opens the same tempo sheet as the Piano Roll (up to 300 BPM); the time signature and the key open **Project settings**.
- Writer: the menu went from 12–14 entries to 7, in three groups: **Save version** and **Versions** (previously **Writer versions**), **Project settings…** and **Reorder sections…** (previously **Edit structure**), **Collapse all sections**, a **Metronome** switch and **Writer tour**. **New project** is in the project picker, **Rename project** and **Project key** are in **Project settings**, and **Import** is on the start screen of an empty Writer.
- Writer: a section's **•••** opens a sheet named after the section, with **Play from here**, **Add track**, **Rename…**, new **Move up** and **Move down**, **Move bars to new section…**, **Merge with next section…** and **Delete section** last. Actions that cannot run stay in place and say why. On phones the section's name has more room.
- Writer: every open section ends with **+ Add track**, whether or not it has chords. Chords and Notes ask for guitar or piano in the same sheet, so a new track takes two taps, and a guitar note track starts with the clean guitar sound.
- Writer: the tour, now started from the menu, explains the new header and sections.
- Projects: the list opened by the Writer's title and by the project chip of the other screens shows the open project first, with key, tempo and time signature for each. The settings and delete buttons on every row are now behind **•••**, with a new **Rename…**; **Delete project…** counts what would be lost before it deletes.
- Projects: **New project** asks for name and instrument in one sheet, with the instrument from Settings already chosen, and works without an open project. The project you leave always keeps its song, so **Keep** / **Discard** / **Cancel** is no longer asked.
- Projects: **Import a song** is in the project list of every screen and opens the imported song in the Writer.
- Projects: **Project settings** (previously **Project config**) asks for confirmation only when the key changes, once.
- Fretboard and Piano: **Add to Writer** is one sheet instead of three steps. The best chord, the section, the next free bar and the name are already filled in, so a chord takes two taps and the next one lands on the following bar. A taken bar shows its chord and is replaced only with **Replace bar…**, which says what goes away.
- Fretboard and Piano: after **Add to Writer** you stay on the instrument, and the notice offers **Open Writer**.
- Fretboard and Piano: a chord opened from Writer shows **Editing … from Writer** above the instrument, with **Update** and **Back to Writer**. Going back keeps the notes, also those not written yet.
- Fretboard and Piano: **Save idea** asks for a name and a folder right away instead of opening the Library.
- Fretboard and Piano: tuning, capo and range are only in the **Setup** tab; the icon beside **Library** that repeated it is gone. The **?** button has a name for screen readers.
- Fretboard and Piano: when a chord is used more than once in Writer, **Save a copy to Library…** replaces **Create standalone Save**.
- Piano Roll: **Library** (previously **Save**) keeps whole rolls, **Add from Library** (previously **Import**) stacks a chord saved on Fretboard or Piano, and **Roll setup** (previously **Roll Settings**) has the metronome and the sound. *Import* now always means a file.
- Piano Roll: **Add from Library** opens the same Library as everywhere else, with search, filters and previews, the open project first. It says which notes the visible range leaves out, and closes once the notes are added.
- Library: browsing no longer edits. A save's **⋯** is now **Organise…**, which opens Organise with that save already ticked; a folder's actions are in a sheet named after it.
- Settings: grouped as **Appearance**, **Music**, **Sound**, **Display** and **Data & feedback**, with the guitar sound and the metronome added. They are the same preferences as on Fretboard, in the Writer and in the Piano Roll.
- Navigation: the Writer tab is a page instead of a pencil, which now only means *rename*.
- Help: a **Writer** page, with a button that starts the Writer tour. The Fretboard page names the four groups of tunings.
- Writer: adding a section block from the Library uses the same sheet, with the bars to choose from instead of a number to type, and says before confirming when a rhythm has no chords to play.
- Writer: bass tracks imported from MIDI and Guitar Pro files play on the clean guitar, as a plucked string, instead of the piano. Songs already imported keep their sound.
- Writer: **Duplicate** on a chord track copies its rhythm with the chords.
- Writer: **Merge with next section…** no longer refuses two sections whose chord tracks have different rhythms: each stays a track of its own.
- Writer: **Move to section…** moves a chord track with its rhythm and its voicings, instead of being off when it has any, and says which of them does not fit when the other section is too short.
- Writer: **Duplicate** on a chord track also copies its voicings.
- Writer: **Play along** lists each track of the song once; a chord track and its rhythm are one entry.
- Writer: the strokes of a rhythm take the place of the once-a-bar chord and ring until the next one; **Also play the chord once per bar** brings it back. Rhythms made before have it on and sound as they did.
- Writer: the sound in a guitar track's header changes that track and no longer all guitars. Tracks without a choice of their own say **app default** and follow **Default guitar sound** (previously **Guitar sound**) in Settings; new tracks start with it and keep it.
- Writer: a track without a name of its own says what it plays, **Guitar chords 2**, **Piano melody**, **Drums** or **Audio** (previously **Harmony**, **Beat** and **Sample**), with the same name in its header, the Mixer, Play along and dialogs. Imported tracks say which instrument they were in the file.
- Writer: the track menu of **Play along** shows each track's icon and sound under its name.
- Writer: muting a chord track in the **Mixer** silences its rhythm too, as the mute in its header does. The rhythm keeps a mute of its own.
- Writer: the notice after an import and the list of saved chords say **Guitar** and **Library**, as the rest of the app does, instead of Fretboard and Harmony library.
- Writer, Settings and imports speak of chords, tracks and guitar in the texts that still said Harmony, lanes and Fretboard. The *Harmony* tab beside **Voicings** is **Thirds**, what it offers.
- Writer: voicings, saved chords and the melody's *Edit performance* use the icons of the Fretboard and Piano tabs.
- Android, iOS, macOS, Windows and web: the installed icon and the splash screen are the lime ones, on a matching dark background; on Android the icon fills the shape the launcher gives it.

### Fixed

- The splash screen no longer shows the Lime icon to someone whose app icon is Mint: on Android 13 and later it follows the theme, on iOS and older Android it is the dark background alone.
- Android: the app is named **Muzician** under its icon, and devices without a microphone can install it from Google Play.
- Writer: a chord added from the Fretboard or the Piano keeps the fingering or keys you selected, instead of getting a shape picked by Writer. **Play along** shows it, also after **Split bar**, and shows the shape picked for a chord in **Voicings** or the Library; shapes wider than four frets are drawn whole.
- Writer: the tour no longer breaks on the narrowest phones (320 px).
- Writer: changing the metronome or the hum sensitivity inside the note editor no longer resets the theme, note names and other settings to their defaults, and now applies to the whole app.
- Dialogs: titles and text use the app's typeface.
- Library: the result of updating a linked save or adding a block to Writer is now visible instead of hidden behind the sheet.
- Writer: **Undo** stays in the title row after the last section is removed.
- Writer: replacing a bar read from a file with a chord from an instrument plays the new chord instead of the old one.
- Piano Roll: the notes on **Add stack** wrap instead of overflowing with large text.
- Web: **Import audio file** in a Writer audio track now imports and plays WAV, MP3 and M4A clips instead of failing; imported clips last for the browser session and are silent after a reload.
- Menus and sheets opened from the Writer (a bar's menu, the chord sheet, audio, projects, feedback) show the press highlight on their items again; the sheet's colour hid it.
- Writer: playback on iPhone no longer lags behind the music or falls silent after a while: synthesised chords, strums, notes, drums, the click and previews play on a low-latency engine with their sounds in memory, instead of one native media player per note.
- Writer: **Change chord** on an imported bar holding a single chord now plays the new chord instead of the file's.
- Writer: the preview and play along show imported chord names as the file writes them (Ebsus2 stayed Ebsus2 instead of turning into D#sus2).
- Writer: full-screen play along no longer overflows on a small phone with large text.
- Writer: strum, drum and metronome playback no longer lag behind the timeline.
- Piano Roll: the select tool selects a note on tap, gesture state resets when a pointer is cancelled, and a roll's sound picker and sink stay scoped to that roll.
- Fretboard, Piano Roll and the Writer melody timeline ignore non-primary mouse buttons.
- Android deploys retry the Play upload when Google returns a transient 503.
- Writer: a tempo set in the Writer is stored in the project, so it no longer goes back to the old value after a restart or a key change.
- Writer: changing the tempo, the key or the project's name no longer empties or fills **Undo**: Undo and Redo bring back sections and their content and leave name, key, tempo and time signature as they are now. A new time signature still clears the history.
- Writer: renaming a project in its settings, undoing after a rename and loading an older version no longer leave the Writer and the project list with different names.
- Writer: duplicating a chord track keeps the chords of its split bars, and also works on tracks from older projects.
- Writer: adding a saved strum block to a section without a rhythm no longer creates a silent one: it plays the first chord track, and if the section has none, a message says to add one.
- Writer: deleting an audio clip with a long press now shows **Undo**; it used to remove the clip without a word.
- Writer: in drum tracks with several blocks, each hit sits under the playhead when it sounds; the hits used to be drawn a little off the bars above.
- Writer: moving a chord track to the top of its section no longer changes which chords its neighbours' voicings belong to.
- Writer: a song written before any project was open is no longer replaced without a word when you open a project from the Writer: you can keep it in a new project first. **Save version** without a project now explains why it needs one instead of doing nothing.
- A song written with no project open was still replaced without a word when a project was chosen from Fretboard, Piano or Piano Roll, or when a song was imported: every screen now offers to keep it in a new project first.
- Menus: a long value, such as a sound's name with large text, is shown in full under its label instead of being cut.
- Writer: **Move bars to new section…** keeps rhythms and drum loops playing in every bar. When a block was split, a pattern shorter than the block used to play only the first time through and leave the bars after it without rhythm or drums.
- Writer: **Play along** stays on the track you follow. In a section without that track, after **Move bars to new section…** for example, it used to show another one under the same name; now it stays empty until the track comes back.
- Writer: a rhythm of three bars, as **Move bars to new section…** could leave, opens in the editor and keeps its length instead of failing.
- Piano Roll: on a phone the time signature is no longer cut while no column is selected.
- Piano Roll: the **32t** snap is 32 steps; it used to set 16.
- Library: on the narrowest phones with large text, the title of **Add from Library** and the **Rename** button of **Organise** are no longer cut.
- Writer: in the preview of a rhythm, each stroke stands on its beat; towards the end of the bar they used to slip before it.

## [2.0.0] - 2026-10-28

### Added

- Studio workspace redesign: a graphite and mint visual system, one workspace per instrument, and a shared theme across Fretboard, Piano, Roll and Writer.
- Instrument UX V2: the instrument stays visible while a bounded Notes / Voicings / Setup inspector scrolls; compact Input and View menus replace the mode bars; a single Actions sheet holds note details, Save idea and Add to Writer; voicings browse From notes or By chord.
- Fretboard audition tones (clean and distorted) and Full/Solo note-label modes on both instruments.
- Writer: named multi-bar melodies with a Bars stepper and bar-aligned length, a wrapped melody timeline with single-pass note previews, a repeat picker with linked reuse, independent lane sounds, silent tails and placement limits.

### Changed

- Piano Roll pitch range moved into the unframed top toolbar.

### Fixed

- Writer: first melody save, resizing across autoscroll, repeat linkage and occupancy, and melody labels under larger accessibility text sizes.

## [1.0.0] - 2026-10-08

First public release, after the March 2026 rewrite from React Native to Flutter.

### Added

- Fretboard: 24-fret workspace with tunings and capo, chord and scale detection, voicings, and Save idea.
- Piano: 49 / 61 / 88-key ranges with chord and scale detection and the same save and voicing tools.
- Piano Roll: draw, split, paint and delete tools, a Stack Builder, a hum-to-notes recorder with adjustable sensitivity, and playback with a metronome.
- Writer: sections holding chords, lyrics and melodies, with versions and an auto-saved draft.
- Save system: project-scoped saves with folders and startup recovery for interrupted or malformed data.
- Web, Android, iOS, macOS and Windows builds, with Firebase hosting for web and previews.

[Unreleased]: https://github.com/Rensykes/muzician/compare/2.0.0...HEAD
[2.0.0]: https://github.com/Rensykes/muzician/compare/1.0.0...2.0.0
[1.0.0]: https://github.com/Rensykes/muzician/releases/tag/1.0.0
