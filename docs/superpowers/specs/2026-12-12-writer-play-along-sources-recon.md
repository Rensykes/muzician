# Writer: fonte del play along per lane — ricognizione e approcci

Data: 2026-12-12. Stato: **ricognizione, non è il design doc**. Nessun codice di
prodotto toccato. Il design doc si scrive dopo che l'utente ha scelto
l'approccio.

## La richiesta, con le parole dell'utente

> In writer dobbiamo avere la possibilità di selezionare la fonte del play
> along. Questo ci deve permettere di trasporre sulla base del suono in piano o
> fretboard le note, per esempio, se importo un MIDI, io voglio vedere sulla
> fretboard quali note di chitarra vengono suonate in maniera analoga col piano.
> Deve esserci anche una possibilità di selezionare il piano roll, questo deve
> essere fattibile per ogni lane. Deve includere anche la batteria che deve
> mostrare per l'appunto un Sequencer.

Lettura: ogni lane del Writer può essere seguita durante il playback in una
vista scelta: **Piano**, **Fretboard**, **Piano roll**, e **Sequencer a step**
per la batteria. La parte nuova e difficile è la *trasposizione* (le note di
una lane in vista Fretboard, con una diteggiatura) e il fatto che valga per
ogni lane, non solo per l'armonia.

## 1. Findings

### 1.1 Modello delle lane (`lib/models/songwriter.dart`)

- `SongSection.lanes: List<SongLane>`; `SongLane.kind` è `SongLaneKind { harmony,
  save, drum, audio, melody, guitarStrum }`. Campi per lane: `blocks`, `repeat`,
  `volume`, `pan`, `muted`, `anchorLaneId` (strum → Harmony), `harmonyInstrument`
  (`HarmonyLaneInstrument { fretboard, piano }`, solo Harmony), `melodySound`
  (`MelodyLaneSound { piano, cleanGuitar, distortedGuitar }`, solo Melody).
- Il contenuto non sta nella lane ma nel progetto, per riferimento da
  `SongBlock`:
  - Melody: `SongBlock.patternId` → `SongwriterProjectSnapshot.melodyPatterns`
    (`NotePattern`: `lengthTicks`, `notes: List<NotePatternNote>` con `id`,
    `midiNote`, `startTick`, `durationTicks`, offset in ms, più range del roll).
  - Drum: `patternId` → `drumPatterns` (`DrumPattern.lanes:
    List<DrumLaneSequence>`, 8 `DrumLaneId`, ognuna con `activeTicks`).
  - Guitar strum: `patternId` → `guitarStrumPatterns` (eventi giù/su), gli
    accordi arrivano dalla Harmony lane ancorata (`anchorLaneId`).
  - Harmony: `chordSymbol/quality/rootPc/chordNotes`, `chordSegments` (battute
    divise, `ChordSegment.midiNotes`, `librarySaveIds`), oppure `saveId` verso
    un salvataggio Fretboard/Piano.
  - Audio: `audioClipId` → `audioClips`/`audioAssets`. Nessuna nota.
- **Esiste già un pezzo di "fonte" per le Melody**: `WriterMelodyPerformance`
  (`melodyPerformancesByPatternId[patternId]`) tiene un `instrument`
  (Piano/Fretboard) per *pattern* e `fretboardPositionsByNoteId`
  (`FretboardNotePosition { stringIndex, fret }`). Lo edita
  `SongwriterMelodyPerformanceEditor`
  (`songwriter_melody_performance_editor.dart`), che usa `PianoKeyboard` e
  `GuitarFretboard` in modo controllato. Ma:
  - `setMelodyPerformanceInstrument` (`songwriter_store.dart:4248`) rifiuta il
    cambio se **una sola** nota del pattern è fuori dallo strumento
    (`canOpenOnInstrument`: tutte le note devono stare nel range Piano
    selezionato / nelle corde×tasti della Fretboard globale). Non c'è nessun
    algoritmo che *scelga* una posizione: l'utente tocca la nota e poi una
    posizione valida (`fretboardPositionsForMidi` le elenca soltanto).
  - Le posizioni oggi le riempie solo l'import Guitar Pro
    (`writer_note_tracks_import_rules.dart:510`). Un pattern importato da MIDI
    non ha `WriterMelodyPerformance`.
  - Tuning, capo e numero di tasti sono **globali** (`fretboardProvider`), non
    per lane; `reconcileFretboardPositions` scarta in silenzio le posizioni che
    smettono di valere se si cambia accordatura.

### 1.2 Import: cosa ha già una lane

- MIDI (`midi_import_rules.dart` → `buildWriterProjectFromNoteTracks`): una
  Melody lane per traccia intonata, con `NotePattern` per sezione, `id` nota
  stabili, tick sulla griglia Writer (4 tick/beat), `melodySound` dal programma
  GM, volume/pan; **tutti i canali batteria in una sola Drum lane** con un
  `DrumPattern` per sezione (le note GM sono mappate su 8 corsie da
  `writerDrumLaneForGmNote`; ride, rim, cowbell ecc. sono scartate e contate).
  Niente accordi, nessuna posizione fretboard.
- Guitar Pro 3-8: stesso builder, in più `ImportedNote.position` → finisce in
  `WriterMelodyPerformance` con `instrument: fretboard`.
- muzician-exchange v1: Harmony lane con `chordSegments` e saveId Fretboard +
  Piano per ogni accordo (quindi le Harmony importate si vedono già su entrambi
  gli strumenti); note/melodie dipendono da cosa porta il file.
- Conclusione: i dati per le viste **Roll** e **Sequencer** ci sono già, per
  contenuti importati e nativi, senza cambi di modello. Quello che manca è solo
  la mappa nota → diteggiatura per la Fretboard.

### 1.3 Playback e play along oggi

- Trasporto: `SongwriterPlaybackNotifier` (`songwriter_playback_store.dart`),
  tick su `TickPacer`, `SongwriterPlaybackState.currentTick` (nullable) aggiornato
  a ogni tick. Gli eventi li prepara `flattenPlaybackEvents`
  (`songwriter_playback_rules.dart`): espande sezioni (`expandSections`), tiling
  della lane (`tileLaneBlocks`), finestra audibile a una passata per le Melody
  (`melodyBarCount`, coda silenziosa), loop del pattern per strum e batteria.
  Il risultato è indicizzato per tick e **senza id di lane**: non si può
  ricostruire "le note della lane X" da lì.
- Audio: tutte le voci sintetiche passano da `VoiceEngine` (SoLoud);
  `strokeGroups` per gli strum; le melodie vanno per nota
  (`sequencedNoteGroups`). `isGuitar` per le Melody segue `lane.melodySound`
  (o, se nullo, `WriterMelodyPerformance.instrument == fretboard`).
- Play along (`songwriter_play_along.dart`, `songwriter_play_along_rules.dart`,
  `songwriter_practice_store.dart`): oggi è **solo accordi**. Un pannello sotto
  l'header (`SongwriterPlayAlongPanel`, più schermo intero) mostra "Now / Next"
  dell'accordo della Harmony lane scelta, disegnato con i diagrammi di
  `chordPreviewBarView` (`songwriter_chord_preview.dart`, widget
  `chord_diagram.dart` / `piano_chord_diagram.dart`) sullo strumento della lane
  (`effectiveHarmonyInstrument`). `PlayAlongLaneSelector` sceglie la Harmony
  lane **per posizione** (`PracticeOptions.harmonyLaneIndex`), non per id,
  perché le lane hanno id diversi in ogni sezione.
- `PracticeOptions` è **solo di sessione** e non scrive mai il progetto (regola
  esplicita in `AGENTS.md`). Count-in, tempo, loop sezione e mute si agganciano
  al trasporto solo se il play along è aperto.
- Granularità: i provider derivati (`playAlongPositionProvider`,
  `playAlongBeatTickProvider`) cambiano una volta per accordo/beat, non a ogni
  tick, per non ricostruire i diagrammi. Una vista a note deve fare lo stesso
  (cambia a ogni onset/fine nota) e il playhead del roll va isolato.

### 1.4 Riuso dei canvas fuori dall'editor

| Pezzo | Dove | Riusabile? |
|---|---|---|
| Tastiera | `PianoKeyboard` (`piano_keyboard.dart`) | Sì in sola lettura: `controlledMidiNotes` + `hideToolbar`, già usata dall'editor performance. Limiti: legge `pianoProvider.currentRange` (globale; note fuori range non si vedono), 42px/tasto con scroll orizzontale (`_animateToMidi` è disattivato in modo controllato). Per il play along serve scroll/zoom per seguire le note. |
| Fretboard | `GuitarFretboard` (`fretboard.dart`) | Sì in sola lettura: `controlledMode` + `controlledNotes: List<FretboardOverlayNote{midiNote,stringIndex,fret}>`. Legge tuning/capo/tasti globali. Il painter confronta le note (`_sameOverlayNotes`) quindi ridisegna solo se cambiano. |
| Scala a larghezza piena | `ScaledInstrumentBoard`, `dockCanvasScale` (`instrument_shared/scaled_instrument_board.dart`) | Sì per adattare piano/fretboard al pannello. |
| Piano roll | `PianoRollGrid` (`piano_roll_grid.dart`, 1639 righe) | **No** per il play along: gesture di editing e stato in `pianoRollProvider` globale; l'editor Writer lo isola con un `ProviderContainer` + `_SeededPianoRollNotifier` (`songwriter_melody_pattern_editor.dart:34`), costoso per una vista live. Meglio un painter nuovo e leggero sul modello di `_MelodyPreviewPainter` (`songwriter_melody_preview.dart`, già disegna le note di un pattern in una finestra di tick) con playhead. |
| Step sequencer | `drum_machine_editor.dart` | `DrumMachineEditorBody` è agnostico dal progetto ma ha un suo trasporto (`drumPatternPlaybackProvider`) e toolbar; `_DrumGrid`, `_StepCell`, `_LaneLabelsColumn` sono **privati** e già accettano `playheadTick`. Va estratta una griglia in sola lettura pilotata dal tick del Writer. |
| Accordi | `chordPreviewBarView` + `chord_diagram.dart`/`piano_chord_diagram.dart` | Già usati dal play along. Restano la vista di default delle Harmony lane. |

Non esiste una "drum machine" a parte né altro sequencer: il solo è quello sopra.

### 1.5 Dove sta la UI delle lane e dove andrebbe il selettore

- Righe lane in `songwriter_screen_sheet.dart` (6115 righe): `_HarmonyLaneHeader`
  (:1817, strumento + tono chitarra), `_DrumLaneRow` (:4073), `_PatternLaneRow`
  (:4270, Melody **e** Guitar Strum; ha già i menu "Repeat" e "Sound").
- Il pannello è montato a `songwriter_screen_sheet.dart:227`
  (`if (playAlongOpen) const SongwriterPlayAlongPanel()`).
- Dove metterlo: nel pannello, accanto a `PlayAlongLaneSelector`, che oggi
  elenca solo le Harmony lane. Va esteso a tutte le lane con contenuto e
  affiancato da un selettore di vista filtrato per tipo di lane.
- **Collisione di nome**: nella riga strum "Source" significa già "sorgente
  Harmony" (`strumAnchor_…`, docs/writer_guide.md). Per la nuova funzione
  conviene "View"/"Vista" nell'interfaccia.

### 1.6 Cosa manca per trasporre una lane su un'altra vista

| Da → a | Stato | Cosa serve |
|---|---|---|
| Melody → Piano | Dati già pronti (`midiNote`). | Timeline "note in suono ora / prossime" per lane; auto-range/scroll tastiera. |
| Melody → Roll | Dati pronti. | Painter in sola lettura con finestra scorrevole e playhead. |
| Melody → Fretboard | **Mancante.** | Funzione pura che assegna una posizione a ogni nota: stessa altezza se suonabile (`fretboardPositionsForMidi`), scelta della corda per minimo spostamento della mano, gestione di più note insieme (corde distinte, span ≤ 4–5 tasti), fuori estensione (sotto la 6ª corda / sopra l'ultimo tasto) con piega d'ottava segnalata. Le posizioni salvate (Guitar Pro) vincono sul calcolo. |
| Harmony → Piano/Fretboard | Già c'è (diagrammi accordo). | Eventualmente le note della battuta su tastiera/roll. |
| Strum → Piano/Fretboard | Derivabile: accordo ancorato + direzione. | Opzionale. |
| Drum → Sequencer | Dati pronti (`DrumPattern`). | Griglia in sola lettura sul tick Writer; tiling per pattern più corto del blocco (`_tileDrumHits`). |
| Drum → Roll | Possibile via mappa GM inversa (8 corsie → note). | Decisione prodotto. |
| Audio | Nessuna nota. | Fuori ambito (nessuna vista). |

Anche la timeline per lane va scritta: `playAlongTimeline` oggi produce solo
accordi della Harmony lane. Le note di una Melody devono rispettare le stesse
regole del playback (finestra a una passata, coda silenziosa, ripetizioni di
lane `melodyOccurrences`, ripetizioni di sezione) e conviene dimostrarlo con un
test di equivalenza contro `flattenPlaybackEvents`.

### 1.7 Issue collegate (`gh issue list --state all`)

Nessuna issue aperta. Chiuse e rilevanti: #26 (play along con gli accordi),
#30 (scegliere la Harmony lane da seguire), #29 (restyle split bar / play
along), #24 (anteprima accordo sullo strumento), #48 (import MIDI), #49 e #53
(import Guitar Pro, con le posizioni fretboard), #21 (import muzician-exchange).
Nessuna copre la fonte del play along per lane: è una funzione nuova. Da aprire
come issue quando si approva l'approccio (convenzione del repo: riferire il
numero nei commit).

## 2. Approcci

### A. "Segui una lane qualunque": il pannello del play along diventa generale (consigliato)

**Cosa vede l'utente.** Nel pannello del play along, accanto a "Lane" compare
"Vista". Sceglie una lane (anche Melody 2 o Drums, non solo Harmony) e una vista
tra quelle valide per quella lane. Il corpo del pannello mostra:

```
Play along · Verse 1                       [Lane: Lead · Melody ▾] [Vista: Fretboard ▾] ⛶ ✕
┌────────────────────────────────────────────────────────────────────────────┐
│ e ──────●(5)───────────────────  ● ora  ○ prossime   (ottava -1: 2 note)  │
│ B ───────────────────────────                                              │
│ G ...                                                                      │
└────────────────────────────────────────────────────────────────────────────┘
 ▮▮▮▯  beat strip + opzioni di pratica (invariate)
```

Piano: tastiera con i tasti accesi. Roll: finestra di ±2 battute con playhead.
Drums: sequencer a step con la colonna che avanza. Harmony: come oggi (Now/Next).

**Riusa.** `PianoKeyboard` e `GuitarFretboard` in modo controllato,
`ScaledInstrumentBoard`, `SongwriterMelodyPreview`/`melodyPreviewNotes` come
base del roll, `PracticeOptions` (sessione), `expandSections`, `tileLaneBlocks`,
`melodyBarCount`, `fretboardPositionsForMidi`, i test del play along.

**Da costruire.** (1) Modulo di regole puro `songwriter_play_along_notes_rules.dart`:
timeline per lane (note e hit batteria), `fitFretboardPositions` (la mappa
nota → diteggiatura). (2) `PracticeOptions` con lane seguita (tipo + posizione)
e vista. (3) Una "scena" per vista nel pannello; estrazione di `_DrumGrid` in
una griglia in sola lettura. (4) Test mirrati, doc, README, CHANGELOG.

**Trade-off.** Una lane per volta: su telefono è la scelta giusta (il pannello
ha già pochi pixel). Niente nel progetto cambia: nessuna migrazione JSON, nessun
impatto su undo, Save System, Writer versions. Il costo è che la scelta si perde
a fine sessione, e non si vedono due lane insieme.

**Rischio principale.** La diteggiatura automatica: musicalmente deve essere
credibile (note simultanee, estensione, salti), altrimenti la vista "sembra
sbagliata" anche se le altezze sono giuste. Secondo: la timeline per lane deve
coincidere col playback (coda silenziosa, ripetizioni).

**Dimensione.** Medio.

### B. Vista per lane, salvata nel progetto, con strisce in linea e più lane insieme

**Cosa vede l'utente.** Ogni riga lane ha un selettore di vista salvato con il
progetto (`SongLane.playAlongView`). Durante il playback ogni lane con una vista
mostra sotto di sé una striscia viva (mini-tastiera, mini-fretboard, mini-roll,
mini-sequencer); il pannello può impilarne più d'una.

**Riusa.** Le stesse scene di A, più i menu già presenti nelle righe
(`_PatternLaneRow`, `_DrumLaneRow`, `_HarmonyLaneHeader`).

**Da costruire.** Tutto quello di A, più: campo nuovo su `SongLane`
(`copyWith`, `toJson/fromJson`, ripristino da snapshot/versioni, `withChordLanesMuted`
e ogni punto che ricostruisce una lane), comando di store con un solo passo di
undo, layout con più canvas simultanei su telefono, coerenza con i riferimenti
Save System e con il journal di persistenza condiviso.

**Trade-off.** È la lettura più letterale di "per ogni lane" e permette di
vedere batteria e linea di chitarra insieme. Costa una migrazione del modello,
tocca la persistenza e contraddice la regola "le opzioni di pratica non scrivono
il progetto" (la vista sarebbe dato di progetto, non di pratica). Più canvas
vivi nello stesso frame.

**Rischio principale.** Regressioni nel salvataggio/ripristino delle lane e
prestazioni su telefono con 3-4 viste vive; il pannello supera lo spazio
disponibile.

**Dimensione.** Grande.

### C. "Dato prima di tutto": la trasposizione si salva e si edita (estende `WriterMelodyPerformance`)

**Cosa vede l'utente.** Nell'editor performance del pattern un pulsante
"Mappa su Fretboard" calcola le posizioni di tutte le note e le scrive nel
progetto; le correzioni a mano restano. Il play along legge
`performance.instrument` per scegliere la vista; Roll e Sequencer sono gli
editor esistenti aperti in sola lettura.

**Riusa.** `WriterMelodyPerformance`, `setMelodyPerformanceInstrument`,
`setMelodyNoteFretboardPosition`, `SongwriterMelodyPerformanceEditor`, i test
`songwriter_melody_performance_editor_test.dart`.

**Da costruire.** L'algoritmo di fit (come in A) più un comando di store che lo
applica a un pattern; la lettura nel play along.

**Trade-off.** Poca UI nuova e posizioni modificabili e persistenti. Ma salva
dati derivati (si invalidano quando cambia accordatura/capo, vedi
`reconcileFretboardPositions`), è per *pattern* e non per lane (una lane con più
pattern avrebbe viste miste), non copre la batteria, e non dà un "ora/prossime"
vivo senza comunque costruire la timeline di A.

**Rischio principale.** Dati stantii e un modello (`melodyPerformancesByPatternId`)
già delicato (duplicazione pattern, Make Unique, ripristino).

**Dimensione.** Piccolo-medio, ma non consegna la funzione chiesta.

### Raccomandazione: A

Consegna esattamente la richiesta (scegliere la fonte, vedere un MIDI sulla
fretboard, roll e sequencer, per qualunque lane) senza toccare modello, persistenza
né playback. Costruisce lo strato che serve anche a B (timeline per lane, fit
fretboard, scene di vista), quindi B diventa un'aggiunta se serve la vista
simultanea o salvata. Da C prende l'unica idea economica: se un pattern ha già
posizioni salvate (Guitar Pro) quelle vincono sul calcolo. Non scelgo B ora
perché il suo costo maggiore (migrazione e layout multi-canvas) non è
giustificato da nulla nella richiesta; non scelgo C perché salva dati derivati e
lascia fuori batteria e vista viva.

## 3. Decisioni che spettano all'utente

1. **Una lane per volta o più lane insieme?** *Una (A)* / *più, impilate (B)*.
2. **La vista scelta si salva col progetto o dura la sessione?** *Sessione, come
   le altre opzioni di pratica* / *salvata per lane*.
3. **Note fuori estensione sulla Fretboard** (basso o mano sinistra del piano
   sotto la 6ª corda, note acute oltre l'ultimo tasto): *piegare d'ottava e
   segnalarlo* (la "trasposizione" che hai nominato) / *mostrarle come "fuori
   tastiera" senza piegarle* / *rifiutare la vista*.
4. **La vista cambia anche il suono?** Scegliere Fretboard fa suonare la lane
   con la chitarra, oppure resta il suono già scelto (`melodySound`)? Propongo
   che resti indipendente.
5. **Batteria**: solo Sequencer a step in sola lettura, oppure anche Piano roll
   (corsie GM) e sequencer modificabile dal pannello? Propongo solo lettura:
   si edita dai fogli esistenti.
6. **Lane Harmony e Strum**: restano "accordo ora/prossimo" come oggi, con
   Piano/Fretboard dallo strumento della lane, oppure devono avere anche Roll
   (le note dell'accordo) come le altre?

Risolte da me guardando il codice (non servono all'utente): i dati per Roll e
Sequencer ci sono già nell'import MIDI e nel nativo; la UI va nel pannello e non
nelle righe lane (con A); le posizioni salvate di Guitar Pro vincono sul calcolo;
la scelta di lane è per posizione, come `harmonyLaneIndex`; nome UI "Vista" per
non collidere con "Source" della strum lane; Audio non ha vista.

## 4. Rischi di regressione

- **Playback**: non toccare `flattenPlaybackEvents`. La timeline per lane è una
  funzione di sola lettura, con un test di equivalenza contro gli eventi di
  playback (finestra a una passata, coda silenziosa, repeat di lane e sezione,
  melodie legacy non allineate alla battuta).
- **Strum**: i gruppi di corda (`strokeGroups`, `playSequencedStroke`) restano
  intatti; la vista strum, se c'è, deriva dall'accordo ancorato senza passare
  dal playback.
- **Import**: `WriterMelodyPerformance` e i suoi test non cambiano di semantica;
  il calcolo automatico non scrive nel progetto. Le posizioni Guitar Pro devono
  vincere e, se invalide per tuning/capo diversi, ripiegare sul calcolo.
- **Prestazioni del canvas**: aggiornare le viste solo quando cambia l'insieme
  delle note in suono (select con confronto di insieme), mai a ogni tick;
  `RepaintBoundary` e playhead isolato per il roll; `PianoKeyboard` costruisce
  un widget per tasto; verificare su telefono compatto e largo (regola del repo).
- **Stato globale**: piano range e tuning/capo/tasti sono globali; cambiarli in
  Fretboard/Piano cambia la vista e può rendere "fuori estensione" note prima
  valide. Il pannello deve usare auto-range per le note seguite senza scrivere
  `pianoProvider`.
- **Sessione**: `PracticeOptions` con lane per posizione: se la sezione seguente
  ha meno lane, ripiegare sulla prima valida (come `playAlongLane`).
- **Documentazione**: aggiornare `docs/writer_guide.md` (sezione "Play along"),
  `docs/songwriter.md`, README e `CHANGELOG.md` (`Unreleased`, riga in Added) e
  rivedere `AGENTS.md` (regola play-along).

## 5. Prossimo passo

Scelto l'approccio e le decisioni 1-6: aprire l'issue (etichetta
`enhancement`), scrivere il design doc
`docs/superpowers/specs/2026-12-12-writer-play-along-sources-design.md` e farlo
leggere dal builder check, poi il piano. Prima fetta consigliata (verificabile
senza UI): il modulo di regole puro con la timeline per lane e
`fitFretboardPositions`, con i suoi test. È anche il punto in cui si capisce se
la diteggiatura automatica è abbastanza credibile da costruirci sopra.

## 6. File letti che contano

- `lib/models/songwriter.dart`, `lib/models/arrangement_content.dart`,
  `lib/models/harmony_lane_instrument.dart`
- `lib/features/songwriter/songwriter_play_along.dart`,
  `lib/schema/rules/songwriter_play_along_rules.dart`,
  `lib/store/songwriter_practice_store.dart`
- `lib/store/songwriter_playback_store.dart`,
  `lib/schema/rules/songwriter_playback_rules.dart` (:553-830 per melody, drum,
  strum)
- `lib/schema/rules/writer_note_tracks_import_rules.dart`,
  `lib/schema/rules/midi_import_rules.dart`
- `lib/schema/rules/songwriter_melody_instrument_rules.dart`,
  `lib/features/songwriter/songwriter_melody_performance_editor.dart`,
  `lib/store/songwriter_store.dart` (:4246-4324)
- `lib/features/songwriter/songwriter_chord_preview.dart`,
  `lib/features/songwriter/songwriter_melody_preview.dart`,
  `lib/features/songwriter/drum_machine_editor.dart`
- `lib/features/piano/piano_keyboard.dart`,
  `lib/features/fretboard/fretboard.dart`,
  `lib/features/piano_roll/piano_roll_grid.dart`,
  `lib/features/songwriter/songwriter_melody_pattern_editor.dart`,
  `lib/features/instrument_shared/scaled_instrument_board.dart`
- `lib/features/songwriter/songwriter_screen_sheet.dart` (:168-227, :1817, :4073,
  :4270-4900), `lib/utils/tick_pacer.dart`
- `AGENTS.md`, `docs/writer_guide.md` (Play along), `docs/songwriter.md`
  (Play-along practice), `README.md`
