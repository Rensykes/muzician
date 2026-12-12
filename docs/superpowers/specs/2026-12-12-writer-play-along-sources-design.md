# Writer: fonti del play along per lane — design doc

Data: 2026-12-12. Stato: **design approvato nelle scelte dall'utente, da
costruire dopo**. Ricognizione di partenza:
`docs/superpowers/specs/2026-12-12-writer-play-along-sources-recon.md`.
Issue GitHub: #56 (Rensykes/muzician).

## 1. Intento e perché

> In Writer dobbiamo avere la possibilità di selezionare la fonte del play
> along. Questo ci deve permettere di trasporre sulla base del suono in piano o
> fretboard le note, per esempio se importo un MIDI voglio vedere sulla
> fretboard quali note di chitarra vengono suonate in maniera analoga col
> piano. Deve esserci anche la possibilità di selezionare il piano roll, questo
> deve essere fattibile per ogni lane. Deve includere anche la batteria che
> deve mostrare un Sequencer.

Oggi il play along (`lib/features/songwriter/songwriter_play_along.dart`)
segue solo gli accordi della Harmony lane scelta: pannello
`SongwriterPlayAlongPanel`, corpo `_PlayAlongChords`, fullscreen
`_PlayAlongFullScreen`/`_FullScreenChords`, diagrammi da
`chordPreviewBarView` (`songwriter_chord_preview.dart`). Una lane Melody
importata da MIDI durante il playback non ha nessuna vista "mentre suona":
l'utente chiede di seguirla in Piano, Fretboard (con diteggiatura calcolata) o
Piano roll, e la batteria in un sequencer a step.

## 2. Obiettivi, non-obiettivi, anti-obiettivi

**Obiettivi**

- Nel pannello play along, l'utente sceglie una lane qualunque (tranne Audio)
  e una **Vista**, e vede quella lane mentre suona.
- Le note di una Melody importata/nativa compaiono su Piano, Fretboard e Piano
  roll; la diteggiatura Fretboard è calcolata, con le posizioni salvate
  (import Guitar Pro) che vincono.
- La batteria si vede come sequencer a step che avanza col trasporto Writer.
- Harmony e Guitar Strum restano accordo-ora/prossimo esattamente come oggi.

**Non-obiettivi**

- Vista multi-lane simultanea (più viste impilate): fuori.
- Salvare la scelta nel progetto: la vista è di sessione, come tutte le
  `PracticeOptions`.
- Editoriale: nessun editing di note/drum dal pannello; gli editor esistenti
  restano gli unici posti dove si modifica.
- Cambiare suono, playback, strum o persistenza.

**Anti-obiettivi** (la funzione è un fallimento se accade anche una sola cosa)

- Il playback cambia di una nota (`flattenPlaybackEvents` intatto).
- Gli strum cambiano voce/ordini (`strokeGroups`, `playSequencedStroke`
  intatti).
- Una nota fuori estensione sparisce o fa rifiutare la vista.
- Il pannello si ricostruisce a ogni tick (jank su telefono).
- Il progetto viene scritto dalla scelta di vista/lane (undo, journal,
  Save System intatti).

## 3. Vincoli

- `AGENTS.md`: Writer è l'unico workspace di arrangiamento; le opzioni di
  pratica (`PracticeOptions`, `lib/store/songwriter_practice_store.dart`) sono
  solo di sessione e non scrivono mai il progetto; la musica sta in
  `lib/schema/rules/`, lo stato in `lib/store/`, la UI in `lib/features/`.
- Nessuna modifica al modello persistente: niente campi nuovi su `SongLane`
  (`lib/models/songwriter.dart`, `SongLaneKind { harmony, save, drum, audio,
  melody, guitarStrum }`), niente `toJson/fromJson`, niente migrazioni.
- `flattenPlaybackEvents` (`lib/schema/rules/songwriter_playback_rules.dart`)
  non si tocca. La timeline per lane è una funzione di sola lettura nuova,
  dimostrata equivalente da test (§8.1).
- Tuning/capo/tasti Fretboard e range Piano sono globali
  (`fretboardProvider`, `pianoProvider`): la vista li legge, non li scrive.
- Ogni `Widget`/funzione nominata qui esiste già oppure è dichiarata **nuova**
  col nome proposto.

## 4. Approcci considerati

Dettaglio e trade-off nella ricognizione (§2). Sintesi:

- **A. Segui una lane qualunque nel pannello (SCELTO).** Il pannello diventa
  generale: selettore lane esteso a tutte le lane con vista + selettore
  "Vista" filtrato per tipo. Una lane per volta, scelta di sessione su
  `PracticeOptions`. Nessun impatto su modello/persistenza/playback. Costruisce
  lo strato (timeline per lane, fit fretboard, scene) che un eventuale B
  riuserebbe.
- **B. Vista per lane salvata nel progetto, strisce in linea, più lane
  insieme.** Richiede `SongLane.playAlongView` persistente, migrazione JSON,
  un passo di undo, più canvas vivi su telefono; contraddice la regola di
  sessione delle opzioni di pratica. Respinto: costo non giustificato dalla
  richiesta.
- **C. Trasposizione salvata in `WriterMelodyPerformance`.** Salva dati
  derivati che si invalidano a ogni cambio di accordatura/capo
  (`reconcileFretboardPositions`), è per pattern e non per lane, non copre la
  batteria, e serve comunque la timeline di A per la vista viva. Respinto.
  Da C si prende solo: le posizioni salvate vincono sul calcolo.

## 5. Parti decise dall'utente (non riaprire)

1. **Approccio A**: il pannello segue una lane qualunque; la vista scelta vale
   per la sessione e non viene salvata nel progetto.
2. **Note fuori estensione** della chitarra: piegate d'ottava e segnalate come
   trasposte (mai buchi, mai vista rifiutata).
3. **Batteria**: sequencer a step in sola lettura nel pannello; la drum machine
   resta l'unico posto dove si modifica.
4. **Harmony e Guitar Strum**: restano accordo-ora/prossimo; niente Roll per
   loro.
5. Scegliere la vista **non cambia il suono**: resta quello della lane
   (`SongLane.melodySound`, fallback `WriterMelodyPerformance.instrument`
   come in `flattenPlaybackEvents`).
6. Il selettore si chiama in UI **"Vista"** ("Source" nella riga strum è già
   la sorgente Harmony).
7. La lane Audio non ha vista: esclusa dal selettore lane.

## 6. Comportamento visto dall'utente, per tipo di lane

Il selettore lane oggi (`PlayAlongLaneSelector`, chiave `playAlongLane`,
elenca solo le Harmony) viene esteso; accanto compare "Vista" quando la lane
seguita ammette una scelta. Una lane per volta, nel pannello e nel fullscreen
(entrambi condividono le stesse scene).

| Lane | Selettore "Vista" | Cosa si vede durante il playback |
|---|---|---|
| `melody` | Piano · Fretboard · Piano roll | Piano: `PianoKeyboard` controllata (`controlledMidiNotes`, `hideToolbar`) con le note in suono ora. Fretboard: `GuitarFretboard` controllata (`controlledMode`, `controlledNotes: List<FretboardOverlayNote>`) con le posizioni calcolate/salvate; dicitura con conteggio delle note trasposte d'ottava (es. "2 note −1 ottava"). Piano roll: finestra scorrevole con playhead, note prima/dopo visibili. |
| `drum` | Sequencer (fisso) | Griglia a step in sola lettura del `DrumPattern` del blocco che contiene il tick corrente, con tilatura se il pattern è più corto del blocco; colonna corrente = `(tick − inizioBlocco) % pattern.lengthTicks`. Fuori da ogni blocco della lane seguita (o blocco senza pattern): stato vuoto, nessuna griglia ereditata da blocchi vicini. Nessun tap che modifica qualcosa. |
| `harmony` | Assente (vista fissa) | Come oggi: accordo ora/prossimo con `chordPreviewBarView` sullo strumento della lane (`effectiveHarmonyInstrument`). |
| `guitarStrum` | Assente (vista fissa) | Accordo ora/prossimo della lane Harmony ancorata (`anchorLaneId`, via `guitarStrumAnchorLane`); è una Fretboard Harmony per costruzione. La posizione è offerta nel selettore se l'àncora risolve in almeno una sezione; nella passata corrente con àncora assente/stale/non-Fretboard il pannello mostra lo stato vuoto (testo dedicato, stile "No chord here" esistente) e **non** ripiega su un'altra lane. |
| `save` | Assente | **Chiamata del designer** (non dell'utente): le Save lane non sono selezionabili separatamente; sono voicing ancorati alla Harmony lane (`saveAnchorLane`) e già rappresentati dalla vista Harmony. Seguire la Harmony segue anche loro. |
| `audio` | — | Esclusa dal selettore (decisione 7). |

Note trasversali:

- Piano/Fretboard mostrano le **note in suono al tick corrente**; l'anteprima
  del "prossimo" vive nel Piano roll (finestra ±2 battute circa intorno al
  playhead) e negli Now/Next di Harmony/Strum. La dicitura sulle trasposizioni
  Fretboard conta **solo le note in suono ora** (l'insieme mostrato), con le
  due direzioni se presenti (es. "2 note −1 ottava, 1 nota +1 ottava"): fa
  parte dello stato selezionato della scena, non del fit completo del pattern.
- **Kind effettivo vs memorizzato** (chiamata del designer, dal builder
  check): `PracticeOptions` conserva il kind scelto, ma se in *nessuna*
  sezione esiste una lane di quel kind (progetto MIDI senza Harmony, caso
  che motiva la funzione), il kind effettivo diventa il primo disponibile
  nell'ordine Melody → Drum → Harmony → Guitar Strum ancorata, senza
  riscrivere la scelta memorizzata. In un progetto con Harmony (default
  attuale) nulla cambia. Per sezione, la lane effettiva è: posizione scelta
  tra le lane del kind, altrimenti la prima lane di quel kind nella sezione.
- **Titolo di sezione**: derivato dal tick espanso
  (`sectionAtGlobalBar(expandSections(sections), tick ~/ measureTicks)`,
  esistente), indipendentemente dalla lane seguita e dall'accordo corrente.
  Oggi `_PlayAlongTitle` lo ricava da `playAlongPositionProvider`: in un
  progetto senza Harmony resterebbe "—"; la nuova derivazione lo corregge
  anche nelle battute silenziose.
- Cambiare Vista non cambia mai il suono (decisione 5): una Melody con
  `melodySound: piano` vista in Fretboard continua a suonare pianoforte.
- Se la sezione corrente non ha una lane della posizione scelta, si ripiega
  sulla prima lane valida di quel tipo, poi sulla Harmony primaria (stessa
  logica di affidamento di `playAlongLane`).

### Stato di sessione (fetta UI, non la prima fetta)

`PracticeOptions` (`songwriter_practice_store.dart`) guadagna, al posto di
`harmonyLaneIndex` (mai persistito: nessun `toJson` da migrare, solo i
provider in `songwriter_play_along.dart` e i test lo leggono):

- `followedLaneKind: SongLaneKind` (default `harmony`, comportamento attuale);
- `followedLaneIndex: int` — posizione **tra le lane dello stesso tipo** nella
  sezione (generalizza `harmonyLaneIndex`, che è la posizione tra le Harmony);
- `followedView` — nuova enum dichiarata in
  `songwriter_play_along_rules.dart`, es. `PlayAlongView { piano, fretboard,
  pianoRoll, sequencer }`. Per Harmony/Save/Strum è ignorata (vista fissa).
  Quando cambia lane e la vista salvata non è valida per il nuovo tipo,
  ripiego sul default del tipo: Melody → Piano, Drum → Sequencer.

La generalizzazione delle opzioni lane sta in
`songwriter_play_along_rules.dart` accanto a `playAlongLane`/
`playAlongLaneOptions` esistenti: nuova funzione dichiarata
`playAlongFollowOptions(sections, {required defaultInstrument})` che produce,
per posizione+tipo, etichetta (`SongLane.label` o `laneKindFallbackLabel`),
strumento Harmony quando concorda, e se la posizione ha contenuto visibile in
almeno una sezione. Le lane Audio non compaiono mai; le Guitar Strum compaiono
solo se in qualche sezione l'àncora risolve.

## 7. Riuso verificato (esiste) e nuovo dichiarato

Esiste, riusato com'è:

- `PianoKeyboard` (`lib/features/piano/piano_keyboard.dart`):
  `controlledMidiNotes` + `hideToolbar`, sola lettura. **Limite noto**:
  legge `pianoProvider.currentRange` globale; note fuori range non si vedono.
  Nella fetta UI serve un range locale per le note seguite senza scrivere
  `pianoProvider` (parametro opzionale nuovo su `PianoKeyboard` oppure
  painter dedicato: §9). **Politica del range locale** (chiamata del
  designer): range = min/max MIDI delle note della lane seguita nella
  passata di sezione corrente, stabile per tutta la passata (mai
  ricalcolato a ogni onset, la tastiera non deve saltare); così nessuna nota
  della lane nella sezione è fuori range. Se il range è largo, vale lo
  scroll orizzontale esistente di `PianoKeyboard` (in controlled mode lo
  scroll automatico `_animateToMidi` è disattivato: posizione iniziale e
  meccanismo sono del costruttore, §9).
- `GuitarFretboard` (`lib/features/fretboard/fretboard.dart`):
  `controlledMode` + `controlledNotes` (`FretboardOverlayNote {midiNote,
  stringIndex, fret}`, zero-based corda alta prima). Il painter confronta le
  note e ridisegna solo se cambiano.
- `ScaledInstrumentBoard` (`lib/features/instrument_shared/
  scaled_instrument_board.dart`) per scalare Piano/Fretboard nel pannello.
- `chordPreviewBarView` per Now/Next invariati.
- `SongwriterMelodyPreview`/`melodyPreviewNotes`
  (`songwriter_melody_preview.dart`): modello del `_MelodyPreviewPainter`,
  **non** riusabile com'è per il Roll (pattern-locale, senza playhead, senza
  ripetizioni di lane/sezione).
- `PianoRollGrid` (`piano_roll_grid.dart`): **non** riusato (editing + stato
  globale `pianoRollProvider`).
- `_DrumGrid`/`_StepCell`/`_LaneLabelsColumn`
  (`lib/features/songwriter/drum_machine_editor.dart`, privati, accettano già
  `playheadTick`): va estratta una griglia in sola lettura; `DrumMachineEditorBody`
  **non** si riusa (trasporto e toolbar propri).
- Regole: `expandSections`, `tileLaneBlocks`, `melodyBarCount`
  (`songwriter_rules.dart`); `fretboardPositionsForMidi`,
  `isValidFretboardNotePosition`, `reconcileFretboardPositions`
  (`songwriter_melody_instrument_rules.dart`).

Nuovo dichiarato (nomi proposti, da confermare nel piano):

- `lib/schema/rules/songwriter_play_along_notes_rules.dart` — modulo puro
  della prima fetta (§8) con `playAlongMelodyNotes`, `playAlongDrumHits`,
  `fitFretboardPositions`, `FittedFretboardNote`, `PlayAlongNote`,
  `PlayAlongDrumHit`.
- Painter Piano roll nuovo, sul modello di `_MelodyPreviewPainter`, che
  consuma `List<PlayAlongNote>` in tick globali con playhead isolato.
- Griglia drum in sola lettura estratta da `_DrumGrid`
  (callback `onToggle`/`onLaneMenu` assenti/null).
- Provider derivati nuovi in `songwriter_play_along.dart` sul modello di
  `playAlongTimelineProvider`/`playAlongPositionProvider`:
  timeline note/hit per la lane seguita; scena corrente selezionata dai soli
  insiemi di note in suono (mai dal tick grezzo, tranne playhead isolato).

## 8. La prima fetta (prima della UI): modulo di regole puro + test

Obiettivo della fetta: dimostrare, senza UI, che (a) la timeline per lane
coincide col playback e (b) la diteggiatura automatica è credibile. Nessuna
modifica a `lib/features/`, `lib/store/`, modelli o `flattenPlaybackEvents`.

### 8.1 Timeline per lane

File nuovo: `lib/schema/rules/songwriter_play_along_notes_rules.dart`.

Tipi nuovi (dichiarati):

```dart
class PlayAlongNote {
  final String noteId;     // NotePatternNote.id del pattern di origine
  final String patternId;
  final int midiNote;
  final int startTick;     // globale, espanso
  final int endTick;       // esclusivo, già tagliato alla finestra udibile
  final String sectionId;
  final int repeatIndex;
}

class PlayAlongDrumHit {
  final DrumLaneId laneId;
  final int tick;          // globale, espanso
  final String patternId;  // pattern del blocco di origine (serve alla scena
                           // sequencer per sapere quale griglia disegnare)
  final String sectionId;
  final int repeatIndex;
}
```

Funzioni nuove:

```dart
List<PlayAlongNote> playAlongMelodyNotes(
  SongwriterProjectSnapshot project, {int laneIndex = 0});
List<PlayAlongDrumHit> playAlongDrumHits(
  SongwriterProjectSnapshot project, {int laneIndex = 0});
```

Semantica, speculare ai rami `melody`/`drum` di `flattenPlaybackEvents`:

- Sezioni espanse con `expandSections(project.sections)`; per sezione si prende
  la lane alla posizione `laneIndex` **tra le lane di quel tipo** (fallback:
  prima lane di quel tipo; assente → nessun contributo di quella sezione).
- Blocchi con `tileLaneBlocks(lane, sectionLengthBars: section.lengthBars)`,
  tagliati a fine sezione (`min(block.endBar, section.lengthBars)`).
- **Finestra a una passata (Melody)**: `effectiveLengthTicks =
  melodyBarCount(pattern, measureTicks) * measureTicks`;
  `playEndTick = min(endTick, startTick + effectiveLengthTicks)`. Le note con
  `startTick < 0 || startTick >= effectiveLengthTicks` sono escluse (coda
  silenziosa e note legacy oltre l'ultima battuta inclusi). Durata:
  `min(max(1, note.durationTicks), playEndTick - tick)`, nota esclusa se
  `tick >= playEndTick`. Il pattern **non** loopa dentro il blocco; i repeat
  di lane e di sezione producono occorrenze nuove.
- **Batteria**: il pattern `DrumPattern` (via `block.patternId`) è tilato su
  `[startTick, endTick)` ripetendo ogni `pattern.lengthTicks`, come
  `_tileDrumHits` (privata in playback rules: qui si duplica il ciclo di
  tilatura, ~10 righe; il test di equivalenza è la guardia anti-drift;
  estrarre un helper condiviso è una chiamata del costruttore a patto di non
  cambiare il comportamento di playback).
- Come `flattenPlaybackEvents`, nessun filtro `block.isSilent` per Melody/Drum
  (il ramo Harmony sì, ma qui non riguarda).
- **Mute — chiamata del designer**: la timeline *ignora* `SongLane.muted`,
  come `playAlongTimeline` ignora il mute delle Harmony (il pannello serve a
  suonare la lane mancante). L'equivalenza con playback (§8.3) vale quindi su
  lane non muti.
- Output ordinato: note per `(startTick, noteId)`; hit per `(tick, laneId)`.
  Pattern mancante o `lengthTicks <= 0` → contributo vuoto, mai eccezione.

### 8.2 `fitFretboardPositions`

Stesso file nuovo. Tipi/firma dichiarati:

```dart
class FittedFretboardNote {
  final String noteId;
  final int midiNote;          // altezza vera
  final int displayedMidiNote; // altezza mostrata (dopo eventuale piega)
  final FretboardNotePosition position; // stringIndex/fret fisici
  int get octaveShift => displayedMidiNote - midiNote; // 0, ±12, ±24, …
}

List<FittedFretboardNote> fitFretboardPositions({
  required NotePattern pattern,
  required Map<String, FretboardNotePosition> savedPositions,
  required FretboardState state,
});
```

`savedPositions` è `WriterMelodyPerformance.fretboardPositionsByNoteId` del
pattern (vuota per pattern da MIDI). `FretboardState` è il globale corrente
(`lib/models/fretboard.dart`: tuning, `capo`, `numFrets`).

Algoritmo (deterministico; i pesi numerici sono del costruttore entro questi
vincoli):

1. Processa le note in ordine `(startTick, id)`.
2. **Posizione salvata vincente**: se `savedPositions[note.id]` esiste ed è
   valida con `isValidFretboardNotePosition(midiNote: note.midiNote, ...)`
   sullo stato corrente, usala così com'è (altezza vera, `octaveShift 0`).
   Se è invalida (accordatura/capo/tasti cambiati, o la nota non esiste più
   in quella forma), scartala e calcola (mai mostrare una posizione che suona
   un'altra altezza).
3. Altrimenti candidati = `fretboardPositionsForMidi(midiNote, state)`.
   Scelta greedy con costo crescente per: corda già occupata da una nota
   simultanea (intervalli sovrapposti) ≫ span della mano > 4 tasti
   (escluse le corde a vuoto, `fret == state.capo`) ≫ distanza del tasto dalla
   nota precedente ≫ distanza di corda dalla precedente. Tie-break
   deterministico finale: ordine di enumerazione di
   `fretboardPositionsForMidi`.
4. **Fuori estensione**: se nessun candidato all'altezza vera, piega per
   ottave (±12, ±24, …) cercando la piega più piccola che dà candidati; a
   parità preferisci quella verso il centro dello strumento. La nota non
   viene mai scartata: l'output ha sempre `pattern.notes.length` elementi.
5. Simultaneità oltre il numero di corde (polifonia > corde): riuso di corda
   ammesso come ultima risorsa (la vista mostra entrambe le note).

### 8.3 Test della prima fetta

File nuovo: `test/schema/rules/songwriter_play_along_notes_rules_test.dart`
(specchio di `lib/schema/rules/`, come da convenzione del repo).

Equivalenza con `flattenPlaybackEvents` — è il criterio di accettazione:

- **Melody**: progetto con *una* Melody lane non muta (così il flatten, privo
  di id lane, è confrontabile). Casi: pattern con nota a cavallo di battuta;
  pattern legacy con `lengthTicks` più lungo dell'ultima nota (coda
  silenziosa: le note oltre `melodyBarCount` non compaiono); blocco più
  lungo del pattern (nessun loop interno); `SongLane.repeat = 2`; sezione con
  `repeat = 2`. Per ogni caso, il multiset ordinato
  `(startTick, midiNote, endTick, noteId)` di `playAlongMelodyNotes` è uguale
  a quello estratto da `flattenPlaybackEvents(project, const [])` leggendo
  `SongwriterPlaybackEvent.sequencedNoteGroups[].notes`.
- **Drum**: progetto con una Drum lane; pattern più corto del blocco (tilatura),
  repeat di sezione. Il multiset `(tick, laneId)` è uguale a quello dei
  `drumGroups` del flatten.
- **Clipping**: blocco che si estende oltre fine sezione; nota tagliata a
  `playEndTick` (durata accorciata, non prolungata).
- **Vuoti**: pattern assente, `lengthTicks == 0`, note con durata 0
  (trattata come 1 come nel playback) → nessun crash, lista vuota/coerente.

`fitFretboardPositions`:

- Posizione salvata valida vince anche quando il calcolo darebbe altro;
  salvata invalida (capo diverso) viene ricalcolata all'altezza vera.
- Nota in estensione: posizione valida (`isValidFretboardNotePosition` true),
  `octaveShift == 0`, `displayedMidiNote == midiNote`.
- Due note simultanee: corde distinte.
- Linea melodica: la scelta minimizza gli spostamenti in un caso costruito
  (ancora sul tasto precedente, non salta di corda in modo gratuito).
- Sotto la corda più bassa del tuning: piega +12, `octaveShift == 12`;
  sopra l'ultimo tasto: piega −12. Nota estrema: piega multipla, mai assente
  (lunghezza output == numero note, tutti gli id presenti).
- `numFrets` piccolo nello stato forza la piega anche per note normalmente
  in estensione.
- Determinismo: due chiamate consecutive danno lo stesso output ordinato
  `(startTick, id)`.

Comando di verifica della fetta (dopo formatting secondo `AGENTS.md`):
`flutter test test/schema/rules/songwriter_play_along_notes_rules_test.dart`
più `flutter analyze` sui file toccati. Nessun test esistente deve cambiare
esito, in particolare `test/schema/rules/songwriter_playback_rules_test.dart`
e `test/schema/rules/songwriter_play_along_rules_test.dart`.

## 9. Cosa resta al costruttore (chiamate già prese qui marcate)

Prese dal designer, da non riaprire senza motivo:

- Save lane non selezionabile (§6); mute ignorato dalla timeline (§8.1);
  Piano/Fretboard mostrano le note in suono ora, niente "prossime" finché il
  painter non ha un campo dedicato (§6); default Vista per tipo (§6);
  kind effettivo quando il kind memorizzato è assente dal progetto e titolo
  dal tick espanso (§6); sequencer = pattern del blocco corrente, vuoto
  fuori dai blocchi (§6); Strum con àncora non risolvibile nella passata
  corrente = stato vuoto, niente ripiego su altre lane (§6); politica del
  range Piano locale per passata di sezione (§7); conteggio trasposizioni
  sulle sole note in suono ora (§6).

Lasciato al costruttore (non cambia cosa viene costruito):

- Pesi numerici del costo in `fitFretboardPositions`, entro i vincoli di
  §8.2 punto 3.
- Range locale del Piano nel pannello: parametro opzionale su `PianoKeyboard`
  vs painter dedicato; vincolo: mai scrivere `pianoProvider`.
- Larghezza della finestra del Piano roll (proposta ±2 battute) e come
  isolare il playhead (`RepaintBoundary`/painter separato).
- Forma dell'estrazione della griglia drum in sola lettura e del painter roll
  (nomi definitivi).
- Se il ciclo di tilatura drum va duplicato in
  `songwriter_play_along_notes_rules.dart` o estratto in helper condiviso,
  purché `flattenPlaybackEvents` resti invariato nella fetta 1.

Fette successive alla prima (fuori da questo doc, nel piano): stato di
sessione + selettore "Vista" e scene Piano/Fretboard/Harmony nel pannello;
poi Piano roll e sequencer drum; infine widget test su viewport compatto e
largo, guida Writer, README, `CHANGELOG.md` `[Unreleased]`, revisione
`AGENTS.md` (regola play-along) come richiede il repo.

## 10. Rischi

- **Playback intatto**: `flattenPlaybackEvents` non si tocca (§3); l'equivalenza
  è dimostrata dai test di §8.3, inclusi finestra a una passata, coda
  silenziosa, repeat di lane/sezione e pattern legacy non allineati.
- **Strum intatto**: la vista Strum legge accordo e àncora, mai gli
  `strokeGroups`; nessun percorso audio passa di qui.
- **Posizioni Guitar Pro vincenti**: §8.2 punto 2; invalide → ricalcolo
  all'altezza vera, mai una posizione che suona un'altra altezza zittita.
- **Canvas aggiornato solo quando cambiano le note in suono**: provider con
  `select` sull'insieme delle note in suono (confronto d'insieme), non sul
  tick; playhead del roll isolato; `PianoKeyboard` costruisce un widget per
  tasto, quindi range locale stretto intorno alle note della lane.
- **Stato globale**: cambio tuning/capo/range durante il play along ricalcola
  fit e viste (in lettura); nessuna scrittura su `fretboardProvider`/
  `pianoProvider` dal pannello.
- **Credibilità della diteggiatura**: è il rischio musicale principale; la
  fetta 1 esiste per misurarlo con i test prima di costruire la UI.

## 11. Esito del builder check (2026-12-12)

Un subagente fresco ha letto questo doc (prompt `builder-check-prompt.md`
della skill brainstorming) e ha restituito 5 punti. Nessuno riapre le
decisioni dell'utente (§5): sono stati risolti come chiamate del designer e
integrati nelle sezioni indicate.

1. **Progetti senza Harmony** (default kind, fallback, titolo "—"): risolto
   in §6 (kind effettivo senza riscrivere la scelta memorizzata; titolo dal
   tick espanso via `sectionAtGlobalBar`).
2. **Sequencer: quale pattern, gap fuori blocco**: risolto in §6 e §8.1
   (`patternId` aggiunto a `PlayAlongDrumHit` nella prima fetta; griglia del
   blocco corrente; stato vuoto fuori dai blocchi).
3. **Strum con àncora non risolvibile nella sezione**: risolto in §6 (offerta
   se risolve in ≥1 sezione; stato vuoto nella passata, nessun ripiego).
4. **Vista Piano: politica del range locale**: risolto in §7 (range per
   passata di sezione, stabile; meccanismo lasciato al costruttore in §9).
5. **Dicitura trasposizioni: ambito del conteggio** (minore): risolto in §6
   (sole note in suono ora, entrambe le direzioni).
