# Menu e lane: piano di riorganizzazione

> **Per chi esegue:** ogni pacchetto (P0–P11) va affidato a una sessione separata, in un proprio git worktree creato da `feat/studio-flow`. Leggere §1–§6 per il contesto, poi solo il proprio pacchetto in §8. D1–D6 sono tutte decise (§9).
>
> **Aggiornamento, 25/12, secondo giro:** decisioni dell'utente registrate in §9 e §10; nuovi §6.8 (ritmo) e §6.9 (strumenti e suoni); nuovi pacchetti P10 e P11; P9 passa alla wave 4. Le schede di P0 e P1 non sono cambiate.

**Obiettivo:** meno voci per menu, un solo modo di fare ogni cosa, stesso gesto con lo stesso risultato in tutta l'app, e lane che restano riconoscibili da una sezione all'altra. Nessun dato salvato va perso.

**Base:** `feat/studio-flow` a `461c611`, albero pulito. `origin/main` ha lo stesso contenuto più il commit di merge della PR #72. Nessuna issue aperta.

**Come è stato verificato:** lettura del codice, dei test e delle guide. I comportamenti marcati **[provato]** sono stati eseguiti con test temporanei fuori dal repository; il resto è letto dal codice. L'app non è stata avviata per questo piano: larghezze e ingombri sono calcolati dal codice e vanno confermati nei pacchetti UI.

I numeri di riga si riferiscono a `461c611`. Dopo P0 i blocchi di `songwriter_screen_sheet.dart` cambiano file: cercare per nome del widget.

---

## 1. Diagnosi in breve

1. **I menu mescolano oggetti diversi.** Il menu `•••` del Writer ha 12 voci (14 con più sezioni) in un'unica lista: progetti, trasporto, cronologia, versioni, vista, aiuto. Quello della sezione arriva a 11 voci, di cui la prima è **Remove section**, senza colore distruttivo.
2. **Lo stesso gesto fa cose diverse.** Il nome del progetto apre il selettore su Fretboard, Piano e Roll; nel Writer apre il rinomina. Il Writer non ha alcun selettore di progetto.
3. **La stessa parola indica cose diverse.** *Import* è un file nel Writer e un salvataggio nel Roll. *Save* nel Roll apre la Library. Una lane è "lane", "track" o "part" a seconda dello schermo.
4. **Le azioni di una lane sono sparse in quattro posti:** icone nell'header Harmony, popup Melody, Mixer, menu della sezione. L'header di una lane cambia forma quando si aggiunge un secondo blocco.
5. **Aggiungere una lane è nascosto proprio nel caso normale.** Il pulsante visibile **Add lane** compare solo se la sezione non ha una lane Harmony (`songwriter_screen_sheet.dart` L697). Una sezione nuova ne ha sempre una.
6. **Le lane non hanno identità nella canzone.** Dopo **Move bars**, chi segue "Vocals" in Play along si trova "Gtr 1" nella sezione nuova, e il selettore mostra "Melody", "Melody 2" al posto dei nomi **[provato]**.
7. **Alcuni dati di progetto si perdono o si disallineano.** Il tempo cambiato nel Writer torna al vecchio valore al riavvio o al cambio di tonalità, e la cronologia si svuota **[provato]**. Duplicare una lane Harmony cancella gli accordi delle battute divise **[provato]**.
8. **Mancano i ritorni.** Da **Edit in Fretboard** non si torna al Writer. Dopo **Add to Writer** l'app salta al Writer a ogni accordo. Una frase del Piano Roll non può arrivare al Writer: va riscritta nell'editor Melody.
9. **Lo strumming è una lane staccata da ciò che suona.** Si aggiunge a parte, si collega a mano, e quando c'è si sente insieme al colpo dell'accordo a inizio battuta. Silenziare la Harmony lascia suonare lo strum **[provato]**.
10. **Le chitarre hanno un solo suono per tutta l'app.** Il controllo *Sound* di ogni Harmony cambia una preferenza globale: due chitarre non possono suonare una pulita e una distorta (§6.9).

---

## 2. Inventario

Frequenza stimata dall'uso previsto, non misurata: l'app non raccoglie dati. **A** = più volte per sessione, **M** = una volta per sessione, **B** = rara.

### 2.1 Shell e navigazione

| Superficie | Dove | Voci | Freq. | Problema |
|---|---|---|---|---|
| Barra / rail | `lib/main.dart` L323–355, `lib/ui/app_navigation.dart` | Fretboard, Piano, Roll, Writer, Settings | A | Writer usa la matita (`Icons.edit_outlined`), la stessa di *Rename*. Settings usa `tune_rounded`, la stessa di *Instrument setup* e del Mixer |
| Salto dopo handoff | `lib/main.dart` L253, L260 | `_setTab(3)` | A | Interrompe chi inserisce più accordi di fila |
| Apertura da Writer | `lib/main.dart` L438, L456 | *Show in…*, *Edit in…* | M | Nessun comando di ritorno |

### 2.2 Progetti

| Superficie | Dove | Voci | Freq. | Problema |
|---|---|---|---|---|
| `ProjectChip` | `lib/ui/project_chip.dart`, usato in Fretboard, Piano, Roll | tap → selettore | M | Assente nel Writer |
| Selettore | `lib/ui/project_picker_sheet.dart` L24–185 | lista, *New project*, *Edit project config*, *SPARE / Dump* | M | Cestino da 32 px su ogni riga (L692–711); nessun *Import*, nessun rinomina, nessun pulsante di chiusura |
| Creazione n. 1 | stesso file L103–136 | nome, strumento solo se manca il default | B | Due flussi con domande diverse |
| Creazione n. 2 | stesso file L189–214, dal menu Writer | nome, strumento sempre, *Keep / Discard / Cancel* | B | La bozza è già salvata per progetto: la terza domanda non serve a proteggere dati |
| Config | `lib/ui/project_config_sheet.dart` | nome, tonalità, tempo, metro | B | Unico posto per il metro; il nome cambiato qui non arriva all'header del Writer **[provato]** |

### 2.3 Header e menu del Writer

`lib/features/songwriter/songwriter_header.dart`

| Controllo | Riga | Cosa fa | Freq. | Problema |
|---|---|---|---|---|
| Nome progetto | L108–127 | rinomina | B | Gesto diverso dagli altri schermi |
| `Draft` / `Draft changed` | L129–147 | solo testo | M | Dice "Draft" anche quando la bozza è uguale alla versione salvata; non è toccabile |
| Undo | L149 | annulla | A | Redo manca: è solo nel menu |
| BPM | L617 | slider 40–240 | M | Tre editor di tempo diversi nell'app (slider, `BpmSheet` del Roll, campo testo) |
| Metro | L631 | testo inerte | B | Nel Roll lo stesso elemento è toccabile |
| KEY | L640 | tonalità | B | Visibile solo da 500 px; propone solo maggiore/minore, la config tutte le scale |
| Play along | L649 | apre il pannello | A | Ripetuto nel menu |

Menu `•••` (L306–492), nell'ordine attuale:

| # | Voce | Freq. | Destino |
|---|---|---|---|
| 1 | New project | B | Selettore progetti |
| 2 | Import | B | Selettore progetti |
| 3 | Play along | A | Tolto: c'è il pulsante |
| 4 | Undo | A | Tolto: c'è il pulsante |
| 5 | Redo | A | Pulsante nell'header |
| 6 | Save version | M | Resta; senza progetto non fa nulla e non lo dice (`songwriter_screen_sheet.dart` L99) |
| 7 | Writer versions | M | Resta come *Versions*; scorciatoia dallo stato `Draft ▾` |
| 8 | Project key | B | Strip e *Project settings* |
| 9 | Turn metronome on/off | M | Resta, come interruttore |
| 10–11 | Collapse all / Expand all | B | Una voce sola che cambia |
| 12 | Edit structure | B | Resta come *Reorder sections…* |
| 13 | Writer help | B | Resta |
| 14 | Rename project | B | *Project settings* |

### 2.4 Sezione

`_SectionHeading`, `songwriter_screen_sheet.dart` L1231–1665. Controlli diretti: nome (piega), `32 bars`, `×1`, `Mixer`, `•••`.

| # | Voce del popup | Visibile se | Problema |
|---|---|---|---|
| 1 | **Remove section** | sempre | Distruttiva per prima, colore neutro (L1511) |
| 2 | Move bars to new section… | ≥ 2 battute | |
| 3 | Reorder lanes… | ≥ 2 lane dello stesso tipo | È un'azione di lane |
| 4 | Move lane to section… | > 1 sezione | È un'azione di lane; chiede la lane in un menu a tendina |
| 5 | Merge with next section… | non ultima | |
| 6 | Rename section | sempre | |
| 7 | Add harmony lane | sempre | |
| 8–11 | Add drum / audio / melody / guitar strum lane | strum solo con Harmony Fretboard | L'azione più usata per costruire una canzone è in fondo |

Le voci appaiono e scompaiono, quindi la stessa azione cambia posizione tra una sezione e l'altra. Spostare una sezione è possibile solo da *Edit structure*. Su telefono il nome ha 98 px (78 sotto i 360): i nomi lunghi si tagliano.

### 2.5 Lane

| Lane | Header | Azioni disponibili oggi | Mancano o sono altrove |
|---|---|---|---|
| Harmony | L2073–2259 | tap sul nome = rinomina; icone da 15 px: cambia strumento (solo se vuota), duplica, elimina (non la prima) | muto, sposta, seguire; il suono chitarra è globale ma sembra della lane |
| Melody, un blocco | `_FlowTrack` + popup L5710–5891 | *Sound & repeats, Adjust placement, Delete placement, Repeat / reuse, Edit performance, Rename, Make Unique, Delete lane* | lane e blocco mescolati; *Rename* rinomina il salvataggio, non la lane |
| Melody, più blocchi | `laneControls` L5368–5577 | tendine Repeat e Sound, cestino | header diverso dalla riga sopra |
| Drum, un blocco | L4610, `_FlowTrack` | popup del salvataggio **oppure** cestino, secondo il collegamento | rinomina lane, ripeti |
| Drum, più blocchi | L4880 circa | cestino; `⋮` su ogni blocco | battute vuote non toccabili (L4861) |
| Guitar Strum | `laneControls` | tendina *Source*, cestino | nasce "Unassigned" **[provato]** e quindi tace |
| Save / Voicing | dentro la Harmony; riga a parte se l'àncora manca (L766) | — | nome interno "Save" visibile nei dialoghi |
| Audio | `songwriter_audio_lane_row.dart` | tieni premuto = elimina **senza annulla** (L90–96) | |
| Tutte | Mixer, `songwriter_mixer_sheet.dart` | rinomina, muto, volume, pan | solo una sezione per volta; l'icona "muto" sull'header rimanda qui e non si tocca |

Buon modello già presente: `showBarActionSheet` (L1707), con le azioni comuni in alto e l'eliminazione in rosso in fondo. La nuova grammatica parte da lì.

### 2.6 Strumenti

`lib/features/instrument_shared/instrument_screen.dart`, `writer_handoff.dart`

| Superficie | Voci | Problema |
|---|---|---|
| Menu Input / View | Free–Chord, Full–Solo | Buoni: un valore, con spunta |
| Riga sotto l'inspector | Scale, Library, icona `tune` | `instrumentSetupShortcut` ripete la scheda *Setup* |
| Barra della selezione (L1307) | dettagli, segnalibro *Save idea*, **Add to Writer** | *Save idea* apre l'intera Library |
| Add to Writer | scelta accordo → battuta → nome | Un passo per schermata; la battuta proposta non avanza |
| Aiuto | icona senza etichetta per lettori di schermo | |

### 2.7 Piano Roll, Library, Settings, Play along

| Superficie | Problema |
|---|---|
| Roll, riga utilità (`piano_roll_screen_v2.dart` L368–410): *Quick, Scale, Hum recorder, Save, Import* | *Save* = Library; *Import* = salvataggi, con un vecchio navigatore a cartelle |
| Roll → Writer | Nessun percorso. *Writer versions → Section blocks* elenca i salvataggi `piano_roll`, ma **Add to Writer** è ammesso solo per `WriterBlockSnapshot` (`songwriter_save_panel.dart` L405–418; `_writerBlockOf` in `songwriter_store.dart` L1465) |
| Roll, ingranaggio | Metronomo e suono; il metronomo è un'impostazione globale presente anche nel menu Writer ma non in Settings |
| Library, popup `libraryMore` (`save_browser_panel.dart` L1131–1167): Rename, Move to folder…, Delete | Ripete *Organise* e contraddice la regola di `AGENTS.md` "Keep browsing free of edit controls"; Delete neutro |
| Settings (`main.dart` L1140–1447) | Lista piatta: Appearance, Data Recovery, Feedback, note, strumento, volume, scala |
| Aiuto (`lib/ui/core/app_info_panel.dart`) | Schede Fretboard, Piano, Roll; niente Writer |
| Play along, selettore (`songwriter_play_along.dart` L3588) | Lo chiama "More tracks"; altrove "lane" e "part" |

---

## 3. Percorsi principali

Tocchi contati sul codice, escluse la scelta delle note e la digitazione.

| Percorso | Oggi | Dove si inceppa | Obiettivo |
|---|---|---|---|
| Accordo sul Fretboard → Writer | **4** (Add to Writer, accordo, battuta, conferma nome), poi l'app cambia scheda; **5** per ogni accordo successivo | La scelta dell'accordo appare anche con un solo candidato; battuta sempre da cercare; ritorno a mano | **2** (Add to Writer, Add), si resta sul Fretboard |
| Importare un brano e fare pratica | 3 + scelta file dal menu Writer | Chi cerca *Import* tra i progetti non lo trova. Silenziare uno strumento in tutto il brano costa 3 tocchi **per sezione** (Mixer, muto, chiudi): 24 su 8 sezioni | 3 + file; muto in tutto il brano in 3 |
| Canzone da zero | 1 per la sezione; 2 per ogni lane, in un popup fino a 11 voci; strum: altri 2 per assegnare *Source*, altrimenti tace | *Add lane* nascosto; strum muto senza spiegazione | 2 per ogni traccia, strum già assegnato |
| Cambiare progetto dal Writer | **4** (altra scheda, chip, progetto, Writer) | Manca il selettore | **2** |
| Salvare una versione | 3 (`•••`, Save version, scelta) | Senza progetto non succede nulla | 2–3, con spiegazione se manca il progetto |
| Ripristinare una versione | 4 (`•••`, Writer versions, versione, Load) | Voce sepolta nel menu | 3 (`Draft ▾`, versione, Load) |
| Correggere una diteggiatura collegata | 5 + modifica (battuta, Edit in Fretboard, Library, Update, scheda Writer) | L'aggiornamento è dentro la Library; ritorno a mano | 3 + modifica |

---

## 4. Le lane

### 4.1 Come funzionano

`SongLaneKind { harmony, save, drum, audio, melody, guitarStrum }` (`lib/models/songwriter.dart` L9). Ogni `SongSection` possiede la sua lista di `SongLane`, con id propri. Non esiste un legame tra la lane "Vocals" della Parte 1 e quella della Parte 2.

Il legame viene però ricostruito in tre modi, con regole diverse:

| Chi | Regola | Effetto |
|---|---|---|
| Play along (`songwriter_play_along_rules.dart` L142–345) | tipo + posizione nella sezione | Se una sezione ha una lane in meno, da lì in poi segue un altro strumento |
| *Merge with next* (`songwriter_section_ops_rules.dart` L156) | tipo, nome, strumento/suono, volume, pan, muto, àncora | Basta un volume diverso e la lane si sdoppia |
| Import GP / MIDI (`writer_note_tracks_import_rules.dart` L483–590) | stesso nome, una lane per traccia in ogni sezione, anche vuota | L'unico caso allineato, finché non si modifica |

*Move bars* clona solo le lane con contenuto nell'intervallo (`songwriter_section_split_rules.dart`): le altre "spariscono" nella sezione nuova e le posizioni slittano.

Prova eseguita: sezione con Vocals, Gtr 1, Gtr 2; Vocals suona solo nella battuta 1. Dopo *Move bars 5–8* la sezione nuova contiene Gtr 1 e Gtr 2. Le opzioni di Play along passano da "Vocals, Gtr 1, Gtr 2" a "Melody, Melody 2, Gtr 2", e la posizione 0 vale Vocals prima e Gtr 1 dopo **[provato]**.

### 4.2 Dove la complessità arriva all'utente

- **Harmony, Save, Strum sono tre tipi ma una cosa sola:** gli accordi, la loro diteggiatura, il modo di suonarli. Save si mixa con la Harmony (`mixGoverningLane`), Strum ne legge gli accordi. L'utente vede tre "lane" e una tendina *Source*.
- **Volume, muto, nome, suono valgono per una sezione.** Un brano importato in 8 sezioni chiede 8 volte la stessa modifica.
- **L'ordine è fisso per tipo**, ma i dialoghi mostrano un ordine diverso dal foglio (`_groupOrder` in `songwriter_section_ops_dialogs.dart` L74).

### 4.3 Opzioni

| | A. Solo presentazione | B. A + identità di traccia | C. Tracce globali |
|---|---|---|---|
| Idea | Header e menu unici; Save mostrato come diteggiatura della Harmony; Strum sotto la sua Harmony e già assegnato | Ogni `SongLane` riceve un `trackId` opzionale: le lane restano nelle sezioni, ma l'app sa quali sono la stessa traccia | Le tracce appartengono alla canzone, le sezioni diventano intervalli di tempo |
| Per l'utente | Menu chiari; resta il lavoro sezione per sezione e il difetto di Play along | Muto, volume, nome e suono in tutta la canzone; Play along segue la traccia giusta; le tracce mancanti si riaggiungono con un tocco | Come B, più una vista lineare |
| Formato dati | Nessuna modifica | Un campo JSON in più, facoltativo | Nuovo formato per bozze e versioni salvate, con doppia lettura |
| Migrazione | Nessuna | Automatica alla lettura, ripetibile, senza toccare blocchi, id o nomi enum | Di ogni progetto e versione; difficile da annullare |
| Codice coinvolto | Solo UI | Modello, regole di sezione, import, Play along, Mixer | Anche riproduzione, ripetizioni, split/merge, cartelle dei salvataggi, quasi tutti i 72 file di test Writer |
| Rischio | Basso | Medio, contenuto dal ripiego sulla regola attuale | Alto |
| Costo | 1 pacchetto (P4) | + 2 pacchetti (P6, P9) | Una riscrittura del Writer |

**Scelta dell'utente: B, in due tempi** (D1). All'utente si mostrano quattro tipi di traccia: **Chords** (accordi, con il loro voicing e il loro ritmo; ogni lane Harmony resta una traccia a sé), **Notes** (Melody), **Drums**, **Audio**. Una lane Save senza àncora resta una riga propria. A arriva con P4 e vale da sola. P6 aggiunge `trackId`, P9 lo usa per il Mixer della canzone. C è scartata: B dà gli stessi vantaggi quotidiani, e le ripetizioni e i testi per sezione, che oggi funzionano, andrebbero ripensati.

### 4.4 Regole di `trackId` (P6)

1. Campo `String? trackId` in `SongLane`, chiave JSON omessa se nulla. Campo `laneTrackVersion` in `SongwriterProjectSnapshot`, sul modello di `strumAnchorMigrationVersion` (L806, L890, L941).
2. `SongLaneKind` non cambia. Un nome sconosciuto viene letto come `save` (`_laneKindFromName`, L24): rinominare o togliere un valore trasformerebbe le lane in silenzio.
3. Assegnazione alla lettura (`assignTrackIds`, funzione pura): sezioni in ordine; chiave = tipo + strumento Harmony + nome normalizzato; la n-esima lane con una chiave nella sezione corrisponde alla n-esima traccia con quella chiave. L'id della traccia è l'id della prima lane incontrata, quindi il risultato è identico a ogni lettura.
4. Le lane Save e Guitar Strum ancorate non hanno una traccia propria: seguono la Harmony àncora. Una Save o una Strum senza àncora valida ha un `trackId` suo e resta una riga visibile.
5. *Duplicate*, *Move to section* e *Delete* agiscono sulla traccia di accordi intera: Harmony, voicing e ritmo insieme. *Move bars* conserva `trackId`. *Duplicate* ne crea uno nuovo. *Move to section* lo conserva se la destinazione non ha già quella traccia, altrimenti ne crea uno nuovo. *Merge* fonde con le condizioni di oggi e senza perdite; se due lane con lo stesso `trackId` non si possono fondere, la seconda ne riceve uno nuovo.
6. Una versione precedente dell'app ignora il campo e lo toglie quando salva; alla lettura successiva viene ricostruito. Nessun blocco viene toccato.
7. Play along conserva `trackId` seguito; senza, vale la regola attuale per posizione.

---

## 5. Grammatica comune

| # | Regola |
|---|---|
| G1 | **Controllo diretto** per ciò che si usa più volte per sessione. **Popup** solo per scegliere un valore, con spunta su quello attuale. **Foglio** per le azioni su un oggetto. **Dialog** per testo, conferme e rifiuti motivati. **Schermo intero** per gli editor. |
| G2 | `•••` è sempre `Icons.more_horiz`, a destra del nome dell'oggetto, e apre un foglio che ha per titolo quel nome. Etichetta accessibile: "Actions for <nome>". |
| G3 | Ordine nel foglio: fino a 3 azioni comuni come pulsanti; proprietà con il valore attuale a destra; organizzazione (sposta, dividi, unisci); divisore; eliminazione. |
| G4 | L'eliminazione è ultima, rossa, e si chiama sempre **Delete**. Se l'annulla la copre: subito, con avviso **Undo**. Se non la copre (progetti, salvataggi, cartelle, versioni): conferma con il conteggio di ciò che si perde. |
| G5 | Un'azione sta in un menu e al massimo in una scorciatoia visibile. Undo, Redo, Play e Play along solo come pulsanti. |
| G6 | Le voci non spariscono: se non disponibili sono spente e dicono perché ("Needs 2 bars or more"). |
| G7 | Toccare un nome apre o piega, non rinomina. *Rename…* è una voce del foglio. |
| G8 | Puntini finali quando serve un altro passo. |
| G9 | Ogni foglio ha titolo e pulsante di chiusura (già richiesto da `DESIGN.md`). |
| G10 | Un'icona, un significato (tabella sotto). |
| G11 | Nessun gesto nascosto come unica strada: tieni premuto è solo una scorciatoia. |

**Parole.** *Project* (contenitore), *Section*, *Track* (oggi lane; vedi D2), i quattro tipi *Chords*, *Notes*, *Drums*, *Audio*, *Rhythm* (come si suona una traccia di accordi; mai "Guitar Strum lane"), *Block* (contenuto in una traccia), *Version* (salvataggio con nome del Writer), *Library* (idee salvate), *Voicing* (mai "Save lane"), *Import* (solo file).

**Icone.**

| Significato | Icona | Oggi |
|---|---|---|
| Scheda Writer | `article_outlined` | matita |
| Rinomina | `edit_outlined` | uguale a Writer |
| Settings dell'app | `settings_outlined` | `tune_rounded` |
| Setup strumento, Project settings | `tune_rounded` | anche Settings e Mixer |
| Mixer | `equalizer` | `tune` |
| Versions | `history` | cartella |
| Library | `library_music_outlined` | varia |
| Suona una chitarra (accordi o note) | `grid_on_rounded`, la stessa della scheda Fretboard | nota. Material non ha un'icona di chitarra |
| Suona un piano (accordi o note) | `piano_outlined`, la stessa della scheda Piano | nota, anche per la chitarra |
| Drum kit / Audio | `graphic_eq` / `mic` | variano tra Writer, Mixer e Play along |
| Tipo *Notes* in **Add track** | `music_note_outlined` | usata anche per Harmony e Strum |
| Ritmo | `swap_vert_rounded` | nota, uguale a Melody |

**Componente.** `lib/ui/action_sheet.dart`, `showActionSheet(context, title, subtitle, primary, groups)` con righe che accettano icona, etichetta, valore a destra, interruttore, motivo se spenta, distruttiva. Sostituisce l'interno di `showBarActionSheet` e serve sezione, traccia, blocco, progetto e menu Writer.

---

## 6. Architettura proposta

### 6.1 Selettore progetti (tutti gli schermi, Writer incluso)

```text
┌──────────────────────────────────────────┐
│ Projects                               ✕ │
│ [ + New project ]   [ ⤒ Import a song ]  │
├──────────────────────────────────────────┤
│ ✓ cloud-sick 2                       ••• │
│   A minor · 159 · 4/4                    │
├──────────────────────────────────────────┤
│   Sultans demo                       ••• │
│   D minor · 148 · 4/4                    │
│   Blues in E                         ••• │
│   E major · 92 · 12/8                    │
├──────────────────────────────────────────┤
│   Dump · ideas outside any project       │
└──────────────────────────────────────────┘
```

- Il progetto attivo è in cima; gli altri mantengono l'ordine attuale.
- `•••` di un progetto: **Project settings…**, **Rename…**, divisore, **Delete project…** (rosso, con conferma e conteggio).
- **New project**: un solo foglio con nome e strumento Harmony (preselezionato dal default in Settings). Il progetto precedente conserva sempre la sua bozza.
- **Import a song**: il flusso esistente, raggiungibile da ogni scheda; alla fine apre il Writer.

### 6.2 Header del Writer

```text
390 px
┌──────────────────────────────────────────┐
│ cloud-sick 2 ▾       Draft ▾   ↶  ↷  ••• │
├──────────────────────────────────────────┤
│ ▷  159 BPM  4/4  Am       [Play along →] │
└──────────────────────────────────────────┘
```

- Il titolo è il nome del progetto e apre il selettore. La parola "Writer" resta da 1100 px in su; sotto, la dice la navigazione.
- Stato toccabile, apre *Versions*: **Draft** (nessuna versione), **Saved** (uguale alla versione attiva), **Edited** (diversa, arancio).
- Redo accanto a Undo. Sotto i 360 px Redo passa nel menu e lo stato diventa un'icona.
- BPM apre il `BpmSheet` del Roll. Metro e tonalità aprono *Project settings*, con la conferma già esistente per la tonalità. Sotto i 360 px la tonalità resta solo in *Project settings*.

### 6.3 Menu del Writer (da 12–14 a 7 voci)

```text
┌──────────────────────────────────────────┐
│ cloud-sick 2                           ✕ │
│ 159 BPM · 4/4 · A minor                  │
├ VERSIONS ────────────────────────────────┤
│ ⤓ Save version                           │
│ ↺ Versions                      3 saved  │
├ SONG ────────────────────────────────────┤
│ ⚙ Project settings…                      │
│ ≡ Reorder sections…                      │
├ VIEW ────────────────────────────────────┤
│ ⇅ Collapse all sections                  │
│ ♪ Metronome                       [ on ] │
│ ? Writer tour                            │
└──────────────────────────────────────────┘
```

P9 aggiunge **Mixer** in *SONG*.

### 6.4 Sezione

```text
│ Part 1 ▾            32 bars   ×1   ▥  ••• │      ▥ = Mixer; con testo da 600 px

┌──────────────────────────────────────────┐
│ Part 1                                 ✕ │
│ 32 bars · ×1 · 5 tracks                  │
│ [ ▷ Play from here ]  [ + Add track ]    │
├──────────────────────────────────────────┤
│ ✎ Rename…                                │
├ ARRANGE ─────────────────────────────────┤
│ ↑ Move up                                │
│ ↓ Move down                              │
│ ⑂ Move bars to new section…              │
│ ⊕ Merge with next section…               │
├──────────────────────────────────────────┤
│ 🗑 Delete section                    rosso│
└──────────────────────────────────────────┘
```

*Move up / down* usa `reorderSections`, già nello store. *Reorder lanes* e *Move lane* passano alla traccia.

In fondo a **ogni** sezione aperta, sempre visibile:

```text
│ + Add track            + Lyrics           │

┌──────────────────────────────────────────┐
│ Add track to Part 1                    ✕ │
├ IN THIS SONG ─────────────── (da P6) ────┤
│ ▦ Guitar chords 2     Distorted · Folk   │
│ ▤ Vocals                          Piano  │
├ NEW ─────────────────────────────────────┤
│   Chords       [ ▦ Guitar ]  [ ▤ Piano ] │
│   Notes        [ ▦ Guitar ]  [ ▤ Piano ] │
│   Drums                                  │
│   Audio        record or import          │
└──────────────────────────────────────────┘
  ▦ chitarra   ▤ piano
```

Lo strumento si sceglie qui, con un tocco, per accordi e note. *Notes · Guitar* nasce con *Clean guitar*. Lo strumming non è più una traccia da aggiungere: è il *Rhythm* di una traccia di accordi (§6.8). *+ Lyrics* compare solo se la sezione non ha testo.

### 6.5 Traccia

Un solo header, qualunque sia il tipo o il numero di blocchi:

```text
│ ◉ ▦ Distortion Guitar 1     Distorted ▾  🔊 ••• │
   │ │ │                       │            │  └ foglio della traccia
   │ │ │                       │            └ muto: un tocco, arancio se muta
   │ │ │                       └ popup del suono; testo fermo per Piano chords, Drums e Audio
   │ │ └ nome, apre il foglio
   │ └ icona di ciò che suona: chitarra, piano, batteria, microfono
   └ segue in Play along (solo tipi che si possono seguire)
```

Sotto i 360 px il suono resta solo nel foglio. Ogni bersaglio è di almeno 44 px.

```text
┌──────────────────────────────────────────┐
│ Distortion Guitar 1                    ✕ │
│ Notes · Part 1                           │
│ [ ◉ Follow ]  [ 🔇 Mute ]  [ ▥ Mixer ]    │
├──────────────────────────────────────────┤
│ Sound                 Distorted guitar › │
│ Repeat                              ×1 › │
│ ✎ Rename…                                │
├ BLOCKS ──────────────────────────────────┤
│ Riff A                        bars 1–4 › │
│ Riff B                        bars 5–8 › │
├ ARRANGE ─────────────────────────────────┤
│ ↑ Move up                                │
│ ↓ Move down                              │
│ ⇥ Move to section…                       │
│ ⧉ Duplicate                (solo Chords) │
├──────────────────────────────────────────┤
│ 🗑 Delete track                      rosso│
└──────────────────────────────────────────┘
```

| Tipo | Proprietà nel foglio |
|---|---|
| Chords | *Rhythm*, *Sound* (solo chitarra), *Instrument* (spento con motivo se la traccia ha accordi). Foglio completo in §6.8 |
| Notes | *Sound*, *Repeat* |
| Drums | nessuna; il pattern si apre toccando il blocco |
| Audio | *Record or import…* |
| Strum senza àncora valida | riga a sé con *Plays…* (sceglie la traccia di accordi) e *Delete*. Compare solo in progetti vecchi |

Foglio del blocco, unico per Melody, Drum e Strum, raggiunto da *BLOCKS* o dal `•••` accanto al blocco quando ce n'è più d'uno: **Edit**, **Play from here**, **Repeat / reuse…** come pulsanti; poi *Placement…*, *Edit performance…*, *Rename saved idea…*, *Make unique*; infine **Delete block**. Toccare il blocco continua ad aprire l'editor.

Foglio della battuta con accordi: struttura attuale, con quattro voci vicine ridotte a due.

| Oggi | Cosa fa | Domani |
|---|---|---|
| *Add chord*, *Change chord* | scelta teorica dell'accordo | restano; dentro c'è **From Library** |
| *Add from library*, *Replace chord* | scelta tra gli accordi salvati per lo strumento | confluiscono in **From Library**. `showHarmonyChordSheet` ha già `onPickFromLibrary`, usato da *Add chord* e non da *Change chord* (L3403) |
| *Voicings & library* | altre forme dello stesso accordo | **Voicings** |

Le regole sulla battuta divisa di `AGENTS.md` non cambiano.

Ordine nel foglio della sezione: Chords, ciascuna con voicing e ritmo → Notes → Drums → Audio → testi. I dialoghi usano lo stesso ordine. L'ordinamento resta dentro il tipo.

### 6.6 Strumenti e Add to Writer

```text
┌──────────────────────────────────────────┐
│ Add to Writer                          ✕ │
│ What    (•) Am7   ( ) C6   ( ) Exact     │
│ Where   Part 1 ▾   Harmony ▾             │
│         [1][2][3]▐4▌[5][6][7][8]         │
│ Name    Am7                              │
│                           [ Add to bar 4 ]│
└──────────────────────────────────────────┘
```

- Precompilato: miglior accordo riconosciuto, ultima sezione usata nella sessione, prima battuta libera dopo l'ultimo inserimento. Da qui i 2 tocchi.
- Battuta occupata: contrassegnata; sceglierla cambia il pulsante in **Replace bar 4** e mostra cosa si sostituisce. Una sola conferma, nel foglio stesso, con le stesse verifiche di oggi.
- Senza progetto o senza sezioni: scelta dentro lo stesso foglio (*New 8-bar section*).
- Dopo: avviso "Added Am7 · Part 1, bar 4" con **Open Writer** (vedi D3).
- Modifica collegata: striscia sopra lo strumento, "Editing Am7 from Writer", con **Update** e **Back to Writer**.
- *Save idea* apre un foglio con nome e cartella, non la Library intera. Si toglie l'icona `tune` che ripete la scheda *Setup*.

### 6.7 Roll, Library, Settings

- Roll: *Save* → **Library**; *Import* → **Add from Library**, con la Library nuova in modalità di scelta (`onPick`, già in `save_browser_panel.dart` L71). L'ingranaggio diventa **Roll setup**.
- Library: `libraryMore` contiene solo **Organise…**, che apre *Organise* con quel salvataggio già selezionato. Delete rosso.
- Settings a gruppi: *Appearance*; *Music* (bemolli, strumento Harmony predefinito); *Sound* (volume, suono chitarra, metronomo); *Display* (evidenziazione scala); *Data & feedback*.
- Aiuto: aggiunta la scheda Writer, che avvia il tour.

### 6.8 Ritmo di una traccia di accordi

**Oggi**

| Situazione | Cosa si sente |
|---|---|
| Harmony senza strum | un colpo dell'accordo all'inizio di ogni battuta, al massimo 0,7 s; nelle battute divise, un colpo per ogni accordo nuovo |
| Harmony con strum | il colpo **e** le pennate insieme: sulla prima pennata l'accordo parte due volte **[provato]** |
| Harmony muta, strum attivo | solo le pennate **[provato]** |
| Harmony eliminata | lo strum resta senza sorgente e tace **[provato]** |
| Harmony su Piano | non può avere strum: l'assegnazione è rifiutata **[provato]** |

Un pattern (`GuitarStrumPattern`) è una griglia di sedicesimi con pennate giù e su, lunga 1, 2 o 4 battute, condivisa da tutto il progetto e ripetuta dentro il blocco. L'editor (`guitar_strum_pattern_sheet.dart`) non ha nome, ascolto né modelli pronti. Non esistono accenti, pennate stoppate o corde singole.

**Proposta: il ritmo è una proprietà della traccia di accordi**, come lo strumento. Nessuna lane da aggiungere, nessuna sorgente da scegliere.

```text
390 px                       ▦ chitarra   ▤ piano   ≋ batteria   ılı Mixer   ⇅ ritmo
│ Verse ▾           4 bars   ×2   ılı   ••• │
├───────────────────────────────────────────┤
│ ◉ ▦ Guitar chords       Clean ▾    🔊 ••• │
│   │ Am      │ F       │ C       │ G       │
│   ⇅ Folk     ↓   ↓ ↑   ↑ ↓ ↑              │
├───────────────────────────────────────────┤
│ ◉ ▦ Guitar chords 2     Distorted ▾ 🔊 •••│
│   │ Am      │ F       │ C       │ G       │
│   ⇅ Eighths  bars 1–2  ·  Every beat  3–4 │
├───────────────────────────────────────────┤
│ ◉ ▤ Piano chords        Piano      🔊 ••• │
│   │ Am7     │ Fmaj7   │ C       │ G/B     │
├───────────────────────────────────────────┤
│ ◉ ▦ Solo                Distorted ▾ 🔊 •••│
│   │ ▂▃▅▃▂   │         │ ▂▅▇▅    │         │
├───────────────────────────────────────────┤
│ ◉ ≋ Drums               Drum kit   🔊 ••• │
│   │ x·o·x·o·│ x·o·x·o·│ x·o·x·o·│ x·o·xxoo│
├───────────────────────────────────────────┤
│ + Add track             + Lyrics          │
└───────────────────────────────────────────┘

Foglio di una traccia di accordi per chitarra
┌──────────────────────────────────────────┐
│ ▦ Guitar chords                        ✕ │
│ Chords · Guitar · Verse                  │
│ [ ◉ Follow ]  [ 🔇 Mute ]  [ ılı Mixer ] │
├ HOW IT PLAYS ────────────────────────────┤
│ ⇅ Rhythm         Folk  ↓  ↓↑  ↑↓↑      › │
│ Sound            Clean guitar          › │
│ Instrument       Guitar                  │
│                  fixed: it has chords    │
├──────────────────────────────────────────┤
│ ✎ Rename…                                │
├ ARRANGE ─────────────────────────────────┤
│ ↑ Move up                                │
│ ↓ Move down                              │
│ ⇥ Move to section…       with its rhythm │
│ ⧉ Duplicate              with its rhythm │
├──────────────────────────────────────────┤
│ 🗑 Delete track                      rosso│
└──────────────────────────────────────────┘

Foglio Rhythm
┌──────────────────────────────────────────┐
│ Rhythm · Guitar chords                 ✕ │
│ [ This section ] [ Whole song ]          │
├──────────────────────────────────────────┤
│ ( ) Once per bar                      ▷  │
├ IN THIS PROJECT ─────────────────────────┤
│ (•) Folk         ↓   ↓ ↑   ↑ ↓ ↑      ▷ ✎│
│ ( ) Eighths      ↓ ↑ ↓ ↑ ↓ ↑ ↓ ↑      ▷ ✎│
├ STARTERS ────────────────────────────────┤
│ ( ) Every beat   ↓   ↓   ↓   ↓        ▷  │
│ ( ) Off-beat       ↑   ↑   ↑   ↑      ▷  │
├──────────────────────────────────────────┤
│ + New rhythm…                            │
│ Also play the chord once per bar  [ off ]│
└──────────────────────────────────────────┘
```

**Regole**

1. **Quanti:** un ritmo per traccia di accordi e per sezione, con la possibilità di cambiarlo su un gruppo di battute. *Whole song* lo scrive in tutte le sezioni dove c'è la traccia, in un solo passo di annulla. Il valore iniziale è *This section*.
2. **Per battuta:** nel foglio della battuta, la voce *Rhythm* chiede "from bar – to bar". Il blocco esistente si divide; le parti fuori dall'intervallo suonano come prima, anche a metà di un pattern di 2 o 4 battute (stessa tecnica di `slicedStrumPatternId` in *Move bars*). Una lane con `repeat` maggiore di 1 viene rifiutata con motivo.
3. **Senza ritmo:** *Once per bar*, cioè il comportamento di oggi. Non è mai muto.
4. **Con un ritmo nuovo:** le pennate **sostituiscono** il colpo nelle battute coperte e ogni pennata risuona fino alla successiva, al massimo una battuta. Oggi dura mezzo beat: tolto il colpo che la copre, suonerebbe mozza. L'interruttore *Also play the chord once per bar* rimette il colpo. Un pattern senza pennate non toglie il colpo. Le lane Voicing ancorate suonano come oggi.
5. **Ritmi già esistenti:** restano come sono, colpo più pennate da mezzo beat, con l'interruttore acceso. Nessuna canzone cambia suono da sola.
6. **Cambiare:** scegliere un ritmo riguarda questa traccia. Modificare le pennate (`✎`) riguarda tutti i punti che lo usano: l'editor lo dice ("Used in 3 places") e offre *Edit a copy*.
7. **Ascoltare:** `▷` suona una battuta del pattern sul primo accordo della traccia, con il suono della traccia. Si ferma chiudendo il foglio o avviando il trasporto.
8. **Togliere:** *Once per bar*. Il pattern resta in *In this project*; Undo ripristina tutto.
9. **Muto:** quello dell'header agisce su accordi e ritmo. Il Mixer tiene una riga *Rhythm* sotto la traccia, con volume, pan e muto suoi, perché i progetti esistenti possono averli diversi. Se ne suona solo una parte l'header lo mostra ("Only the rhythm plays"); il primo tocco silenzia tutto.
10. **Piano (D5):** stesso foglio e stessa griglia, con colpi pieni dell'accordo invece di pennate: niente ↓ ↑, note insieme.

**Dove stanno i dati**

- Restano `SongLaneKind.guitarStrum`, i suoi blocchi, `anchorLaneId` e `GuitarStrumPattern`. Il foglio crea, divide e toglie quelle lane al posto dell'utente. Nessuna migrazione.
- Un solo campo nuovo sulla lane Strum: `rhythmReplacesHit`, `bool?`, chiave JSON omessa se nullo. Vero = regola 4. Falso o assente = colpo e pennate da mezzo beat, come oggi. Una versione precedente dell'app lo ignora e suona colpo e pennate.
- Caso raro da rispettare: assegnando uno strum a una Harmony vuota e passando poi quella Harmony a Piano si ottiene uno strum ancorato al piano, che oggi tace. Con campo assente continua a tacere, finché l'utente non sceglie un ritmo.
- `trackId`: la lane Strum segue la sua Harmony (§4.4). Ogni sezione conserva i propri blocchi, quindi strofa e ritornello possono avere ritmi diversi. *In this song* in **Add track** porta con sé il ritmo della sezione più vicina.
- Una Strum rimasta senza sorgente resta visibile come riga a sé, con *Plays…*: non viene né tolta né collegata da sola.

**Alternative scartate:** strum come traccia a parte (è la confusione segnalata dall'utente); ritmo scritto dentro ogni accordo (moltiplica i dati e perde la ripetizione); un solo ritmo per tutta la canzone (strofa e ritornello di solito cambiano).

### 6.9 Strumenti e suoni

**Cosa esiste davvero.** L'app non contiene campioni: ogni suono è calcolato (`lib/utils/`), salvo le registrazioni dell'utente.

| Suono | Accordi | Note | Dove |
|---|---|---|---|
| Piano | sì | sì | Writer, strumenti, Roll |
| Clean guitar | sì, pennate comprese | sì | Writer, strumenti, Roll |
| Distorted guitar | sì, pennate comprese | sì | Writer, strumenti, Roll |
| Drum kit, 8 pezzi | — | — | Writer |
| Organ, Synth lead, Bell | no | solo colpi da 0,7 s, che non seguono la durata della nota | solo Roll |
| Basso, archi, fiati, voce | non esistono | non esistono | — |

**Difetti di oggi**

- *Sound* nell'header Harmony scrive `AppSettings.guitarTone`: cambia tutte le Harmony su chitarra, gli strum, le Melody senza suono proprio e il Fretboard. Solo le Melody hanno un suono per lane (`melodySound`).
- Tutte le tracce importate che non sono chitarre suonano con il piano, basso compreso (`writerSoundForGmProgram`: programmi 32, 33, 40, 56, 73 → piano **[provato]**), e nulla lo dice.
- Nome predefinito "Harmony", "Harmony 2": non dice se è chitarra o piano. Nel Mixer ogni Harmony ha l'icona del piano.
- In Play along la chitarra di accordi compare due volte: come Harmony e come Guitar strum.

**Proposta**

1. **Suono per traccia.** Campo `guitarTone` facoltativo sulla lane Harmony; accordi e ritmo lo usano insieme. Assente = segue la preferenza dell'app, come oggi, e il foglio lo dice ("Clean guitar · app default"). Cambiarlo dall'header riguarda solo quella traccia. Le tracce nuove nascono con un valore proprio, copiato dalla preferenza. La preferenza diventa *Default guitar sound* in Settings: vale per il Fretboard, le tracce nuove e quelle senza scelta.
2. **Icona e testo, non colori.** L'icona dice cosa suona, il testo accanto dice quale suono. Nessun colore per strumento: `DESIGN.md` riserva i colori a selezione, riproduzione e avvisi e vieta accenti arbitrari sugli oggetti musicali.
3. **Nomi automatici** quando l'utente non ne ha dato uno: *Guitar chords*, *Guitar chords 2*, *Piano chords*, *Guitar melody*, *Piano melody*, *Drums*, *Audio*. Il numero conta le tracce uguali nella canzone. Il nome è calcolato, non salvato, e segue il suono. Le etichette generate dalle versioni precedenti ("Harmony", "Harmony 2", "Melody", "Beat", "Sample") si mostrano allo stesso modo ma non vengono riscritte. Ogni altro nome resta letterale.
4. **Tracce importate.** Conservano il nome del file. Un campo facoltativo `sourceProgram` ricorda lo strumento originale, e il foglio dice ad esempio "Notes · Bass in the file, plays on Clean guitar". Nelle importazioni nuove il basso (programmi 32–39) usa la corda pizzicata della chitarra invece del piano: la voce è intonata fino al Mi grave, MIDI 28 **[provato]**; il timbro va giudicato a orecchio. I progetti già importati non cambiano.
5. **Cambiare strumento.** Sulle note basta il suono. Sugli accordi lo strumento si sceglie alla creazione e si blocca quando ci sono accordi, come oggi: ogni accordo conserva una diteggiatura vera per quello strumento.
6. **Play along** elenca tracce, non lane: ogni voce ha icona, nome e "Chords · Clean" oppure "Notes · Piano". La traccia di accordi compare una volta sola; chitarra e piano aprono la vista del proprio strumento. Se ha un ritmo, sotto Now / Next scorrono le pennate della battuta, con quella corrente in evidenza.

**Solo presentazione o anche motore**

| Cambiamento | Presentazione | Modello | Riproduzione |
|---|---|---|---|
| Ritmo dentro la traccia, foglio, nomi, icone, modelli pronti, ascolto | sì | no | no |
| Ritmo per battute | sì | no, solo operazioni sui blocchi | no |
| Ritmo al posto del colpo | sì | un campo | eventi: salta il colpo, allunga le pennate |
| Suono per traccia di accordi | sì | un campo | `SongwriterNoteGroup` e `SongwriterStrokeGroup` portano il suono; oggi il sink delle pennate lo accetta già, ma nessuno glielo passa |
| Ritmo per piano (D5) | sì | no: si accetta un'àncora Piano, che le versioni precedenti trattano come non assegnata, quindi muta e senza perdite | le pennate diventano accordi pieni; `PlaybackVoiceSpec.sequencedChord` sa già suonarli al piano con qualunque durata |
| Strumento d'origine nelle importazioni | sì | un campo | no |
| Suoni nuovi (D6) | sì | valori nuovi | sintesi nuova, da giudicare a orecchio |

---

## 7. Regole per tutti i pacchetti

**Fatto quando:**
- `dart format` sui file toccati; `flutter analyze` senza nuove segnalazioni oltre alle circa 205 deprecazioni note (#37); test mirati e poi `flutter test` completo verdi.
- Per la UI: schermate con dati reali a 390×844, 844×390, 1024×768 e larghezza 320, scala testo 1 e 1,5, tema Mint e Lime.
- Aggiornati `CHANGELOG.md` sotto `## [Unreleased]` nello stesso commit, la guida della funzione, e `README.md` se cambia la panoramica.
- Commit in stile Conventional, chiusi da `Co-Authored-By: Claude Opus 5.6 <noreply@anthropic.com>`. Nessun merge, push o installazione senza il consenso dell'utente.

**Test nel tema giusto.** 56 dei 72 file di test del Writer usano `testWidgets` senza montare un tema Studio, quindi provano l'aspetto `legacy` che gli utenti non vedono (conteggio per ricerca testuale). I nuovi fogli non devono avere un ramo `isStudio`, e i test nuovi montano un tema Studio. Le chiavi esistenti vanno conservate quando l'azione resta la stessa.

**Vincoli di `AGENTS.md` da non toccare:** operazioni di sezione e lane senza perdita o rifiutate, un solo passo di annulla; numerali e simboli importati letterali; Library solo tramite `showLibrarySheet`; chiavi `nav_<Label>`; opzioni di Play along solo di sessione; ridisegno per tick solo in `SongwriterPlayheadRow` e `SongwriterPlayingTick`; conferma per la tonalità di progetto.

**File condivisi.** `CHANGELOG.md`, `DESIGN.md`, `AGENTS.md`, `README.md`, `docs/songwriter.md` e `docs/writer_guide.md` sono toccati da più pacchetti:
- ogni pacchetto modifica solo le sezioni indicate nella sua scheda e aggiunge righe nuove al CHANGELOG in fondo alla propria lista;
- i merge su `feat/studio-flow` sono uno alla volta, nell'ordine indicato, con rebase prima di ciascuno; nei conflitti sul CHANGELOG si tengono entrambe le righe;
- la revisione d'insieme dei documenti è in P9.

---

## 8. Pacchetti

### Note da P11 (valgono sopra ogni altra indicazione)

Dettagli in `P11-handover.md`. Tutti i pacchetti da P0 a P8, P10 e P11 sono uniti: resta P9.

- I nomi delle tracce sono calcolati in `songwriter_name_rules.dart` (`Guitar chords 2`, `Piano melody`) e non si salvano. Ritmo e suono per tutta la canzone usano `wholeSong:` nello store; `addTrackRhythm` e `removeTrackRhythm` non esistono più.
- **P9, difetti minori da chiudere:** `songwriter_import_flow.dart` dice "Fretboard" dove l'app dice "Guitar"; `songwriter_audio_clip_sheet.dart` usa `Icons.piano` invece di `piano_outlined`; il pannello di Play along in orizzontale su telefono (non a schermo intero) va scrollato.
- Test a tempo reale instabili sotto carico, anche `piano_roll_playback_store_test` e `drum_pattern_playback_store_test` ("wall-anchored"): passano da soli.

### Note da P6 (valgono sopra ogni altra indicazione)

Dettagli in `P6-handover.md`.

- **All'unione di P6 con P8:** applicare `raccordo-P6-P8.patch` (cartella delle note): **New Notes track** passa `newTrack: true` ad `addLane`. Provato: 2551 test verdi. Aggiornare `AGENTS.md` come scritto in `P6-handover.md`.
- **P11:** le tracce hanno un'identità (`SongLane.trackId`, `trackAnchor`, `songTracks`): *Whole song* di *Rhythm* e *Sound* si appoggia a quella. Il codice che copia una lane nella sezione le dà un `trackId` suo.
- **P9:** *Rename* e *Mixer* *Whole song* usano `songTracks`. Limiti noti di P6: il nome si cambia una sezione alla volta; le tracce senza nome sono numerate per sezione; *Move to section* può lasciare una sezione senza tracce di accordi.

### Note da P8 (valgono sopra ogni altra indicazione)

Dettagli in `P8-handover.md`.

- Chi porta un'idea nel Writer passa da `offerToWriter` (`writer_handoff.dart`); un'idea di più battute imposta `WriterSource.spanBars`.
- **P9:** errore di accessibilità per un fotogramma nella lista nascosta del Writer (due tracce aggiunte di fila con un foglio aperto sopra; c'era già prima di P8, P8 lo rende più facile). Nel Roll a 390 px "SIG 4/4" si taglia quando non c'è una colonna selezionata (`transport_strip.dart`, non toccato da P8). `setSnapTicks` si ferma a 16 ma il menu offre 32t. In *Versions › Section blocks* i roll salvati non hanno **Add to Writer**.
- All'unione di P8 con P10 confligge solo `writer_handoff_rules_test.dart`: tenere i due test nuovi di P8 e il test del ritmo di P10, togliere il vecchio "a rhythm needs guitar chords to play".

### Note da P7 e P10 (valgono sopra ogni altra indicazione)

Dettagli in `P7-handover.md` e `P10-handover.md`, nella cartella delle note di consegna. Entrambi sono uniti.

- **P6:** *Merge* lascia due tracce di accordi quando i ritmi non si fondono. Le lane nuove nascono senza `label` (il nome lo calcola `laneDisplayName`); i progetti vecchi hanno ancora `Harmony`, `Beat`, `Sample`, `Melody` scritti: `trackId` non può basarsi sull'etichetta. *Move bars* tiene già ritmi e batterie (`patternPartsFrom` in `songwriter_pattern_turn_rules.dart`): chi taglia blocchi parta da lì. `barIntervalMoveProblem` parla ancora di "lane".
- **P11:** *Add rhythm…* usa ancora `addTrackRhythm`; per i ritmi nuovi `assignRhythm`. Le tracce nuove non copiano la preferenza in `guitarTone`: va fatto insieme al menu *Sound*. L'editor del ritmo offre solo 1, 2 o 4 battute, ma i progetti in cui il vecchio *Move bars* ha creato pattern di 3 battute li conservano: l'editor deve reggerli (difetto letto nel codice, non provato). Un pattern girato si chiama "Folk from bar 2".
- **P9:** `docs/writer_guide.md` ha ancora *Guitar-strum lanes*, **Unresolved** e **Unassigned**. L'aiuto del Fretboard parla di 10 accordature. `_mockup_shell.dart` ha una barra di navigazione finta mai usata. A 320 px con testo 1.5 si accorciano *Add from Library* e *Rename*.
- Chi crea un `ProviderContainer` sostituisce `settingsProvider` con `SharedSettingsNotifier(app)`.
- Il profilo su iPhone con due chitarre e un piano (`WRITER_PROFILE_SCENARIO=two_guitars_piano`) non è stato eseguito: l'utente ha ascoltato e approvato l'unione.

### Note da P2 e P5 (valgono sopra ogni altra indicazione)

- Ogni nuovo codice che apre un progetto per conto dell'utente chiama prima `confirmLeavingSongWithoutProject` (`writer_project_gate.dart`).
- **P8:** il foglio è `showAddToWriterSheet` (`add_to_writer_sheet.dart`) con una `WriterSource` (`laneKind: melody`, `add` che torna `null` o il motivo del rifiuto). Il foglio cerca una battuta libera, non N di fila: serve la durata nella `WriterSource`. L'avviso con **Open Writer** sta in `startWriterHandoff`: renderlo comune.
- **P10:** in `insertInstrumentSelectionAtBar` con `replaceBlockId` passare `clearChordSegments: true` e togliere l'aggiramento in `_insertHarmony`. `canStartGuitarStrumLane` (`writer_handoff_rules.dart`) e il messaggio "no guitar chords" cambiano quando il piano ha il ritmo.
- **P9:** `docs/writer_guide.md` descrive ancora il vecchio *Add to Writer*. `WriterProjectCreationDisposition.discard` lo usano solo i test. `showWriterProjectCreationFlow` **non** si toglie: è il flusso del selettore.
- Test instabili anche sul codice di partenza, da sistemare a parte: `shake_feedback_listener_test` (aspetta 20 ms; con 400 passa), `audio_player_sink_in_memory_test`, `playback_profile_source_test` ("rethrows source-binding errors", dipende dall'ordine). Non lanciare due suite insieme sullo stesso Mac.

### Note da P3 e P4 (valgono sopra ogni altra indicazione)

- **P2:** il Writer apre il selettore con `openWriterProjectPicker` (`writer_project_gate.dart`), che chiede prima di sostituire un brano senza progetto. La stessa perdita è ancora possibile da `ProjectChip` sugli altri schermi: chiuderla. Finché P2 non c'è, *Import* è solo nella schermata iniziale di un Writer vuoto. Aggiornare `docs/writer_guide.md` § Create a separate project from Writer. P2 prende anche `lib/ui/action_sheet.dart`: `SheetAction.value` viene tagliato con testo grande ("record or i…" a 320 px, scala 1,5).
- **P5:** prende anche `harmony_save_edit_dialog.dart`; nei pannelli Fretboard e Piano e lì, "Create standalone Save" diventa **Save a copy to Library…**.
- **P7:** prende anche `songwriter_melody_timeline.dart`: per gli screen reader dice ancora "Use Adjust placement", ora **Placement…**.
- **P10:** *Harmony*, *Beat*, *Sample* e i rifiuti che dicono "lane" vengono da `songwriter_rules.dart` e `songwriter_section_ops_rules.dart`.
- **P6 e P11:** `SongTrack` (`songwriter_track.dart`) dice quali lane formano una traccia; partire da `sectionTracks`, `deleteTrack`, `moveTrack`, `setTrackMuted`, `addTrackRhythm`. `HarmonyLaneHeader`, `FlowTrack` e `laneControls` non esistono più. *In this song* va in `showAddTrackSheet`.
- **P9:** in `docs/writer_guide.md` restano *Adjust placement*, *Make Unique* e *Create standalone Save*.
- Formattare solo i propri file: `dart format` sulle cartelle intere ne riscrive 21 non toccati.
- Helper dei test: `test/support/studio_host.dart`, `writer_actions.dart`, `writer_tracks.dart`.

### Note dalla wave 0 (valgono sopra ogni altra indicazione)

- `flutter analyze` parte da **0 segnalazioni**, non da circa 205: qualunque segnalazione è nuova.
- `AGENTS.md` è escluso da git, quindi **non esiste nei worktree**: leggerlo in `/Users/francescolacriola/dev/ws/muzician/AGENTS.md`. Le sue modifiche le fa chi orchestra, dopo il merge: indicarle nel rapporto.
- I numeri di riga di §2, §6 e §8 verso `songwriter_screen_sheet.dart`, `songwriter_header.dart` e `main.dart` sono superati: cercare per simbolo. I widget ora pubblici sono `SectionHeading`, `SectionFooter`, `SectionInstance`, `HarmonyLaneHeader`, `BarRow`, `PatternLaneRow`, `DrumLaneRow`, `FlowTrack`, `SectionLyrics`.
- **P4** possiede anche `lib/ui/action_sheet.dart`: mancano la `›` dopo i valori e i pulsanti con stato (*Follow*, *Mute*) di §6.5.
- **P3** conserva `promptHarmonyLaneInstrument` finché P4 lo usa, e non cambia le firme dei dialoghi di `songwriter_section_ops_dialogs.dart`. `+ Lyrics` sta in `SectionFooter`: chiamare `SectionLyrics`, senza modificarlo.
- **P7** aggiunge `3 => Icons.article_outlined` in `app_navigation.dart`. `showActionSheet` è costruito su `showWidgetSheet` di `_mockup_shell.dart`: una modifica visiva lì cambia tutti i fogli.
- Cambio di scheda: `ref.read(workspaceNavigationProvider.notifier).open(AppWorkspace.writer)`.
- **P5**, da P1: se la sezione non ha una Harmony Fretboard, *Add to Writer* di un blocco strum non aggiunge nulla e lo dice solo dopo la conferma. Il nuovo foglio deve dirlo prima.

### Wave e dipendenze

| Wave | Pacchetti in parallelo | Ordine di merge | Taglia |
|---|---|---|---|
| 0 | P0, P1 | P1, P0 | L, M |
| 1 | P2, P3, P4, P5, P7, P10 | P4, P3, P2, P5, P7, P10 | M, L, L, M, M, L |
| 2 | P6, P8 | P6, P8 | L, M |
| 3 | P11 | — | L |
| 4 | P9 | — | M |

P4 va unito prima di P3: P3 toglie dal menu sezione le azioni di lane che P4 rimette nel foglio della traccia. Se servono meno sessioni insieme, P7 può slittare alla wave 2. P10 invece deve stare prima di P6: toccano entrambi modello, store e regole di sezione. P10 non ha interfaccia: finché P11 non è unito, le uniche novità sono il basso nelle importazioni nuove e il ritmo copiato da *Duplicate*.

### Proprietà dei file

Nella stessa wave nessun file di codice ha due proprietari.

| File | W0 | W1 | W2 | W3 | W4 |
|---|---|---|---|---|---|
| `songwriter_screen_sheet.dart` | P0 | P3 | — | — | P9 |
| `songwriter_header.dart`, `songwriter_menu.dart` | P0 | P3 | — | — | P9 |
| `songwriter_section_heading.dart` | P0 | P3 | — | — | — |
| `songwriter_add_lane.dart` | P0 | P3 | P6 | P11 | — |
| `songwriter_section_instance.dart`, `*_lane_row.dart`, `songwriter_lane_header.dart` | P0 | P4 | P6 (solo header) | P11 | — |
| `songwriter_bar_actions.dart` | P0 | P4 | — | P11 | — |
| `songwriter_section_lyrics.dart` | P0 | P4 | — | — | — |
| `songwriter_lane_sheet.dart`, `songwriter_mixer_sheet.dart` | — | P4 | P6 (solo lane_sheet) | P11 | P9 |
| `songwriter_section_ops_dialogs.dart`, `songwriter_block_preview.dart` | — | P4 | — | — | P9 |
| `guitar_strum_pattern_sheet.dart`, nuovo `songwriter_rhythm_sheet.dart` | — | — | — | P11 | — |
| `lib/ui/action_sheet.dart` | P0 | — | — | — | — |
| `lib/models/songwriter.dart`, `songwriter_rules.dart`, `songwriter_section_ops_rules.dart`, regole di import | — | P10 | P6 | P11 (solo nomi in `songwriter_rules.dart`) | — |
| `songwriter_playback_rules.dart`, `songwriter_playback_store.dart`, `lib/profile_writer_playback.dart`, nuovo `songwriter_rhythm_rules.dart` | — | P10 | — | — | — |
| `songwriter_section_split_rules.dart`, `songwriter_practice_store.dart` | — | — | P6 | — | — |
| `songwriter_play_along.dart` e regole di Play along | — | — | P6 | P11 | — |
| `songwriter_store.dart` | P1 | P10 | P6 | P11 | P9 |
| `project_config_sync.dart` | P1 | — | — | — | — |
| `lib/ui/project_*.dart`, `songwriter_import_flow.dart` | — | P2 | — | — | P9 |
| `lib/main.dart` | P0 | P5 | — | — | — |
| `writer_handoff.dart`, `instrument_screen.dart` | — | P5 | P8 (solo handoff) | — | — |
| `piano_roll_screen_v2.dart`, pannelli Roll | — | P7 | P8 | — | — |
| `save_browser_panel.dart`, `app_navigation.dart`, `app_info_panel.dart`, `_mockup_shell.dart` | — | P7 | — | — | — |
| `settings_screen.dart` | P0 | P7 | — | P11 (un testo) | — |
| `songwriter_coach_steps.dart`, `songwriter_save_panel.dart` | — | P3 | — | — | P9 (solo tour) |

---

### P0 — Scomposizione, senza cambi di comportamento

**Branch:** `refactor/writer-split` · **Dipende da:** nulla

**Obiettivo:** dividere il file da 7080 righe perché la wave 1 possa lavorare in parallelo, e creare i due componenti condivisi.

**Lavoro**
1. Da `songwriter_screen_sheet.dart`, in `lib/features/songwriter/`:
   - `songwriter_section_instance.dart`: `_SectionInstance`, `_UnresolvedSaveLaneRow`
   - `songwriter_section_heading.dart`: `_SectionHeading`, `_sectionHasReorderableLanes`, `_openStepper`, `_StepperDialog`
   - `songwriter_section_lyrics.dart`: `_SectionLyrics` e i suoi dialog
   - `songwriter_add_lane.dart`: `_laneChoices`, `_addPatternLane`, `_addHarmonyLane`, `_promptHarmonyLaneInstrument` e la riga inline di L697–756 come widget a sé, montato **sempre** da `_SectionInstance` e responsabile di decidere se mostrarsi (così P3 non tocca `_SectionInstance`)
   - `songwriter_bar_actions.dart`: `BarAction`, `BarChordLinks`, `showBarActionSheet`, selettore di divisione
   - `songwriter_harmony_lane_row.dart`: `_HarmonyLaneHeader`, `_HarmonyGuitarSound`, `_BarRow`, `_BarCell` e funzioni collegate
   - `songwriter_lane_header.dart`: `_FlowTrack`, `_FollowPart`, `_isFollowed`, `_partIndex`, `_flowTrackInset`
   - `songwriter_drum_lane_row.dart`, `songwriter_pattern_lane_row.dart` (con il dialog di posizionamento e i painter)
   - `songwriter_menu.dart`: `_showOverflowMenu` e `_MenuTile`, da `songwriter_header.dart`
2. Riesportare da `songwriter_screen_sheet.dart` i simboli pubblici spostati: 27 file di test lo importano.
3. Togliere il codice morto `melodyActions` (L5996–6081), dopo averne confermato l'irraggiungibilità.
4. `lib/ui/action_sheet.dart` (§5), con `showBarActionSheet` come primo utilizzatore: stesse chiavi, stesso aspetto.
5. `_SettingsScreen` e `_SettingsGroup` da `main.dart` a `lib/features/settings/settings_screen.dart`.
6. `lib/store/workspace_navigation_store.dart`: richiesta di cambio scheda ascoltata da `_AppShell`. Serve a P2 e P5.

**Accettazione**
- Nessun test esistente modificato, salvo gli import; suite verde.
- Nessun nuovo file oltre 2.500 righe; `songwriter_screen_sheet.dart` sotto le 800.
- Schermate prima e dopo identiche a 390×844 e 1024×768.

**Test nuovi:** `test/ui/action_sheet_test.dart` (ordine, chiusura, voce spenta con motivo, distruttiva ultima, scala 1,5 a 320 px); cambio scheda tramite provider.

**Documenti:** grammatica (§5) in `DESIGN.md` § Shared workspace structure; percorsi in `docs/songwriter.md`. Nessuna riga nel CHANGELOG: l'hook `.githooks/pre-commit` prevede `--no-verify` per modifiche invisibili.

**Rischio:** chiavi o `State` che cambiano identità. Spostare senza ritoccare, un file per commit.

---

### P1 — Proprietà di progetto e difetti dei dati

**Branch:** `fix/project-properties` · **Dipende da:** nulla

**Obiettivo:** nome, tonalità, tempo e metro hanno una sola fonte, `ProjectConfig`; nessuna azione di lane perde contenuto.

**File:** `lib/store/songwriter_store.dart`, `lib/store/project_config_sync.dart`, `lib/store/save_system_store.dart` se serve.

**Lavoro**
1. `setTempo` e `setMeter` (L2223, L2226) aggiornano prima lo stato del Writer, poi il `ProjectConfig` del progetto selezionato. `syncProjectConfig` esce già senza effetti se i valori coincidono (L2303). Senza progetto reale il tempo resta locale, come oggi.
2. Nome, tonalità, tempo e metro escono dalla cronologia: Undo e Redo ripristinano sezioni e contenuti, e riapplicano le proprietà correnti ricalcolando i numerali. Un cambio di tempo o tonalità non svuota più la cronologia; un cambio di metro sì, perché rimappa le parti delle battute.
3. Rinominare da qualsiasi punto aggiorna cartella e Writer.
4. `_copyHarmonyBlockForDuplicate` (L2668) conserva `chordSegments`. `duplicateHarmonyLane` usa lo strumento effettivo quando `harmonyInstrument` è nullo, invece di non fare nulla.
5. `addLane(guitarStrum)` assegna subito la prima Harmony Fretboard libera (`availableGuitarStrumHarmonyLanes`). La migrazione `migrateLegacyStrumAnchors` non cambia: le lane esistenti non assegnate restano tali.

**Accettazione (i difetti provati, ora corretti)**
- Tempo 120 → 159 nel Writer; nuovo `ProviderContainer`: 159. Cambio di tonalità: 159, e Undo ancora disponibile.
- Rinomina dalla config: cartella e Writer uguali; dopo Undo restano uguali.
- Lane Harmony con battuta divisa in 2: la copia ha 2 parti.
- Nuova lane Strum: àncora valorizzata e riproduzione non vuota.

**Test:** `project_config_sync_test.dart` (il test di avvio 137 → 120 va riscritto: con la scrittura nel progetto quel disallineamento non nasce più, ma la config del progetto resta autorevole), `songwriter_history_test.dart`, `songwriter_project_folder_test.dart`, `songwriter_lane_ops_test.dart`, `songwriter_split_bar_store_test.dart`, `songwriter_anchor_migration_store_test.dart`.

**Documenti:** `docs/songwriter.md` § Project Config (oggi dice che il tempo si modifica solo dalla config) e § Undo / Redo; `docs/save_system.md` § Project Config Sync; CHANGELOG *Fixed*.

---

### P2 — Selettore progetti unico

**Branch:** `feat/project-switcher` · **Dipende da:** P0, P1

**Obiettivo:** §6.1.

**File:** `lib/ui/project_picker_sheet.dart`, `project_config_sheet.dart`, `project_chip.dart`, `project_required_placeholder.dart`, `lib/features/songwriter/songwriter_import_flow.dart`.

**Lavoro**
- Foglio con intestazione, chiusura, *New project* e *Import a song* in alto, attivo per primo, `•••` per riga.
- Un solo flusso di creazione. `showWriterProjectCreationFlow` resta come involucro fino a P9, perché P3 ne toglie la chiamata in parallelo. Import continua a usare `requireSelectedProject: false`.
- La config si chiama *Project settings*; una sola conferma, solo se cambia la tonalità.
- `showWriterImportFlow` restituisce l'esito (oggi `Future<void>`), così il selettore apre il Writer solo se il progetto è stato creato.
- Firma di `ProjectPickerSheet.show(context, allowDump:)` invariata.

**Accettazione:** due tocchi per cambiare progetto; nessuna azione distruttiva sulla riga; Import da Fretboard crea il progetto e apre il Writer; annullare l'import lascia tutto com'era; il progetto lasciato conserva la bozza; Dump e "nessun progetto" funzionano come prima.

**Test:** `test/ui/project_picker_sheet_test.dart`, `songwriter_project_creation_test.dart`, `songwriter_project_creation_ui_test.dart`, `songwriter_import_flow_test.dart`, `project_delete_writer_cascade_test.dart`.

**Documenti:** `docs/save_system.md` § Widgets; `docs/writer_guide.md` § Create a separate project from Writer; CHANGELOG *Changed*.

---

### P3 — Header, menu e sezioni del Writer

**Branch:** `feat/writer-header-sections` · **Dipende da:** P0, P1; merge dopo P4

**Obiettivo:** §6.2, §6.3, §6.4 (senza *In this song*).

**File:** `songwriter_header.dart`, `songwriter_menu.dart`, `songwriter_section_heading.dart`, `songwriter_add_lane.dart`, `songwriter_screen_sheet.dart`, `songwriter_structure_editor.dart`, `songwriter_coach_steps.dart`, `writer_save_choice_dialog.dart`, `songwriter_save_panel.dart` (solo etichette).

**Lavoro**
- Nome progetto → selettore; stato Draft / Saved / Edited → *Versions*; Redo; BPM con `BpmSheet`; metro e tonalità → *Project settings*.
- Menu da 7 voci. **Save version** senza progetto apre il selettore e spiega perché.
- Foglio della sezione e riga **+ Add track** sempre visibile, con i quattro tipi di §6.4: *Chords* e *Notes* chiedono lo strumento nello stesso foglio, al posto del dialog attuale. La voce per aggiungere uno strum sparisce: passa al *Rhythm* della traccia (P4). **Delete section** in fondo, rossa, con Undo.
- Mixer come icona sotto i 600 px e il nome della sezione prende lo spazio liberato.
- Tour riscritto sui nuovi elementi.

**Accettazione:** nel menu nessuna voce ripete un pulsante visibile, salvo *Versions*; Redo raggiungibile in un tocco da 360 px; **+ Add track** in ogni sezione aperta, con e senza Harmony; creare una traccia di accordi o di note per chitarra o piano costa 2 tocchi; almeno 140 px per il nome della sezione a 390 px, contro i 98 di oggi; nessun overflow a 320 px con scala 1,5.

**Test:** `songwriter_header_overflow_test`, `songwriter_studio_test`, `songwriter_header_project_key_test`, `songwriter_project_name_test`, `writer_save_flow_test`, `songwriter_section_fold_test`, `songwriter_lane_ops_test`, `songwriter_structure_editor_test`, `songwriter_coach_test`; in `songwriter_pattern_lane_test.dart` L199 l'asserzione che nel Writer non ci sia `ProjectChip` va sostituita con la presenza del selettore (concordare con P4, che possiede il resto di quel file: la modifica è di P3, una riga).

**Documenti:** `DESIGN.md` § Writer (header, sezione); `docs/writer_guide.md` § Interactive in-app guide e voci di menu; CHANGELOG *Changed*.

---

### P4 — Tracce: header, foglio, blocchi

**Branch:** `feat/writer-tracks-ui` · **Dipende da:** P0, P1; primo merge della wave 1

**Obiettivo:** §6.5, opzione A delle lane.

**File:** `songwriter_lane_header.dart`, nuovo `songwriter_lane_sheet.dart`, `songwriter_harmony_lane_row.dart`, `songwriter_drum_lane_row.dart`, `songwriter_pattern_lane_row.dart`, `songwriter_audio_lane_row.dart`, `songwriter_section_instance.dart`, `songwriter_bar_actions.dart`, `songwriter_section_lyrics.dart`, `songwriter_block_preview.dart`, `songwriter_lane_delete_control.dart`, `songwriter_section_ops_dialogs.dart`, `songwriter_mixer_sheet.dart`.

**Lavoro**
- Un header per tutti i tipi, uguale con zero, uno o più blocchi. Muto diretto.
- Foglio della traccia e foglio del blocco. *Move up / down* sostituisce il dialog *Reorder lanes*; *Move to section…* riceve la lane e chiede solo la destinazione.
- Una traccia di accordi è una riga sola: Harmony, voicing e strum ancorato, sotto un unico header. La riga del ritmo compare solo se c'è uno strum; senza tendina *Source*. Una Strum senza sorgente valida resta una riga a sé con *Plays…*.
- *Rhythm* nel foglio della traccia, nella forma che i dati di oggi permettono: *Add rhythm* crea lane, pattern e blocco sulla sezione chiamando lo store (non `songwriter_add_lane.dart`, che è di P3), la assegna a quella traccia con `setLaneAnchorLane` (con due chitarre l'assegnazione automatica di P1 prende la prima libera, non per forza questa) e apre l'editor esistente; se c'è già, lo apre; *Remove rhythm* lo toglie. Su piano la voce è spenta con motivo. Il foglio completo arriva con P11.
- *Mute*, *Delete* e l'ordine agiscono sulla traccia intera in un solo `runHistoryGroup`, strum compreso: oggi eliminare la Harmony lascia uno strum muto. Stato parziale come in §6.8, regola 9. Nel Mixer la riga dello strum sta sotto la sua traccia e si chiama *Rhythm*.
- *Move to section…* su una traccia con ritmo o voicing resta spenta con il motivo di oggi, finché P6 non sposta la traccia intera. *Duplicate* invece resta attiva e copia i soli accordi, come oggi; il ritmo segue da P10.
- Icona dello strumento prima del nome (§5). *Sound* resta la preferenza globale di oggi, con la dicitura "shared by all guitars", finché P11 non la rende propria della traccia.
- "Voicing" al posto di "Save" in ogni testo; `_groupOrder` uguale all'ordine del foglio.
- Tieni premuto su un blocco audio: annullabile come gli altri. Battute vuote di Drum toccabili.
- *Delete track*: subito con Undo, compresi ritmo e Voicing ancorati (i Voicing li rimuove già lo store, L2890).
- Harmony principale: *Delete* spento con motivo, come oggi non è offerto.

**Accettazione:** ogni azione della tabella §2.5 è raggiungibile (tabella di corrispondenza vecchia → nuova nella PR); nessuna azione di blocco nel foglio della traccia, se non come rimando; eliminare e annullare restituisce uno stato uguale al precedente, anche per una traccia di accordi con ritmo; un progetto con strum non assegnato mostra ancora quella riga; la riproduzione evidenzia ancora solo la riga corrente; nessun overflow a 320 px.

**Test:** `songwriter_harmony_lanes_test`, `songwriter_pattern_lane_test`, `songwriter_timeline_test`, `songwriter_lane_block_actions_test`, `songwriter_sheet_drum_lane_test`, `songwriter_bar_menu_test`, `songwriter_mixer_sheet_test`, `songwriter_lane_playback_feedback_test`, `songwriter_play_along_scenes_test`; nuovo `songwriter_lane_sheet_test.dart` con un caso per tipo di traccia.

**Documenti:** `docs/songwriter.md` § Melody and guitar-strum lanes; `DESIGN.md` § Writer (tracce); CHANGELOG *Changed* e *Fixed* (audio).

---

### P5 — Dagli strumenti al Writer e ritorno

**Branch:** `feat/instrument-writer-roundtrip` · **Dipende da:** P0, P1, D3

**Obiettivo:** §6.6.

**File:** `lib/features/instrument_shared/writer_handoff.dart`, `instrument_screen.dart`, `instrument_binding.dart` se serve, `lib/main.dart`, pannelli di salvataggio Fretboard e Piano, nuovo `lib/store/writer_handoff_target_store.dart` (solo sessione).

**Lavoro**
- Un foglio al posto di tre passaggi, con destinazione precompilata. Restano tutte le verifiche attuali: selezione cambiata, progetto cambiato, salvataggio cambiato, battuta ripetuta.
- Dopo l'inserimento: comportamento secondo D3.
- Striscia della modifica collegata con **Update** e **Back to Writer**.
- *Save idea* diretto; via `instrumentSetupShortcut`; etichetta all'icona di aiuto.

**Accettazione:** con un accordo riconosciuto e una battuta libera bastano 2 tocchi; quattro inserimenti di fila occupano quattro battute successive senza cambiare scheda (D3 = resta); sostituire richiede un'azione esplicita; *Exact* conserva note e nome; il ritorno al Writer non cancella la selezione sullo strumento.

**Test:** `writer_handoff_test`, `linked_instrument_edit_target_test`, `songwriter_instrument_handoff_test`, `studio_flow_instrument_test`, `instrument_screen_v2_layout_test`, `save_browser_use_in_writer_target_test`; `main_navigation_rail_test` resta a P7.

**Documenti:** `docs/songwriter.md` § Fretboard and Piano handoff; `docs/fretboard.md`, `docs/piano.md`; `DESIGN.md` § Fretboard and Piano; CHANGELOG *Changed*.

---

### P7 — Roll, Library, Settings, navigazione

**Branch:** `feat/menu-grammar-rest` · **Dipende da:** P0

**Obiettivo:** §6.7 e icone di §5.

**File:** `lib/features/piano_roll/piano_roll_screen_v2.dart`, `piano_roll_save_panel.dart`, `piano_roll_save_stack_loader.dart`, `lib/ui/save_browser_panel.dart`, `lib/ui/app_navigation.dart`, `lib/ui/core/app_info_panel.dart`, `lib/features/settings/settings_screen.dart`, `lib/features/_mockup_shell.dart` (chiusura in `showPickerSheet`).

**Lavoro:** etichette e icone; Library in modalità di scelta al posto del vecchio navigatore, mantenendo gli stessi tipi ammessi; `libraryMore` → *Organise…*; Delete rosso; gruppi in Settings, con suono chitarra e metronomo collegati alle stesse preferenze di oggi. Le icone della navigazione si cambiano in `app_navigation.dart`, senza toccare `main.dart`.

**Accettazione:** nessuna icona con due significati tra navigazione e azioni; sfogliare la Library non offre modifiche; "Import" compare solo per i file; cambiare il metronomo in Settings, Writer o Roll aggiorna gli altri due.

**Test:** `piano_roll_studio_test`, `piano_roll_screen_v2_test`, `piano_roll_save_panel_test`, `piano_roll_save_stack_loader_spelling_test`, `save_library_test`, `save_browser_*`, `app_navigation_test`, `main_navigation_rail_test`.

**Documenti:** `docs/piano_roll.md`, `docs/save_system.md` § Widgets (Library); CHANGELOG *Changed*.

---

### P6 — Identità di traccia

**Branch:** `feat/track-identity` · **Dipende da:** P1, P3, P4, P10

**Obiettivo:** §4.4, Play along corretto, *In this song* in **Add track**.

**File:** `lib/models/songwriter.dart`, nuovo `lib/schema/rules/songwriter_track_rules.dart`, `songwriter_rules.dart`, `songwriter_section_split_rules.dart`, `songwriter_section_ops_rules.dart`, `writer_note_tracks_import_rules.dart`, `muzician_exchange_import_rules.dart`, `songwriter_play_along_rules.dart`, `songwriter_play_along_notes_rules.dart`, `lib/store/songwriter_store.dart`, `songwriter_practice_store.dart`, `songwriter_play_along.dart`, `songwriter_lane_header.dart`, `songwriter_lane_sheet.dart` (solo *Move to section*), `songwriter_add_lane.dart`.

**Lavoro**
- Campo e assegnazione alla lettura in tutti gli ingressi (bozza, versione, import, avvio a freddo). Strum e Save ancorate seguono la loro Harmony.
- Operazioni di sezione secondo §4.4. *Move to section* sposta la traccia di accordi intera; oggi `laneMoveProblem` la rifiuta se ha uno strum o un voicing. Restano i rifiuti per blocchi oltre la fine della destinazione.
- Play along per `trackId`. La traccia di accordi è una sola voce: l'opzione separata per lo strum resta solo dove non c'è continuità con una Harmony.
- **Add track** propone le tracce della canzone assenti nella sezione, con nome, suono, volume, pan, strumento e ritmo della più vicina.

**Accettazione**
- Il caso di §4.1: dopo *Move bars* il selettore mostra ancora Vocals, Gtr 1, Gtr 2; seguendo Vocals, la sezione nuova resta vuota e non mostra Gtr 1.
- Leggere, salvare e rileggere un progetto senza `trackId` dà lo stesso risultato; tutto tranne i campi nuovi è identico.
- Un JSON con `trackId` si legge anche ignorando il campo (compatibilità all'indietro).
- Nomi di `SongLaneKind` invariati, con un test che li elenca.
- Progetto GP di prova: numero di tracce uguale a quello del file.
- Spostare una traccia di accordi con ritmo e voicing in un'altra sezione: stesse battute, stesso ritmo, àncore valide, un solo Undo.
- Due tracce di accordi con ritmi diversi restano distinte dopo *Move bars* e *Merge*.

**Test:** nuovo `songwriter_track_rules_test.dart`; `songwriter_section_ops_rules_test`, `songwriter_lane_section_ops_test`, test di split, import GP / MIDI / exchange, `songwriter_play_along_*`, `songwriter_store_cold_start_test`, `project_snapshot_history_test`.

**Documenti:** `docs/songwriter.md` § Data Model, § Rules, § Play-along practice; `AGENTS.md` (paragrafi su operazioni di sezione e Play along); CHANGELOG *Added* e *Fixed*.

---

### P8 — Dal Roll al Writer

**Branch:** `feat/roll-to-writer` · **Dipende da:** P5, P7, D4 = sì

**Obiettivo:** **Add to Writer** nel Roll, con lo stesso foglio di P5.

**File:** `piano_roll_screen_v2.dart`, `piano_roll_save_panel.dart`, `writer_handoff.dart`.

**Lavoro:** oggi non esiste un percorso (§2.7), quindi è una funzione nuova. La conversione c'è già: `notePatternFromPianoRollState` in `lib/schema/rules/pattern_bridge_rules.dart`. L'inserimento usa i metodi esistenti dello store in un solo `runHistoryGroup`: `addMelodyPattern`, `updateMelodyPattern`, `addMelodyBlock`, più `addLane` se manca una traccia Melody. Se servisse un metodo nuovo in `songwriter_store.dart`, aggiungerlo solo dopo il merge di P6. La durata segue la regola delle battute intere (1–32). Una traccia creata qui prende il suono del Roll se è Piano, Clean guitar o Distorted guitar; Organ, Synth lead e Bell non esistono nel Writer: la traccia nasce Piano e il foglio lo dice prima di aggiungere.

**Accettazione:** 2 tocchi verso la prima posizione libera; note, durate e micro-spostamenti identici nel Writer; un solo Undo toglie tutto; frase vuota o oltre 32 battute: pulsante spento con motivo; metro del Roll diverso dal progetto: rifiuto motivato; il Roll resta com'era.

**Test:** `piano_roll_studio_test`, `writer_handoff_test`, `piano_roll_save_panel_test`.

**Documenti:** `docs/piano_roll.md`; `DESIGN.md` § Piano Roll, che oggi esclude *Add to Writer*; CHANGELOG *Added*.

---

### P10 — Ritmo e suono per traccia: modello e riproduzione

**Branch:** `feat/track-rhythm-engine` · **Dipende da:** P1 · **Prima di:** P6

**Obiettivo:** §6.8 e §6.9 senza interfaccia. Le canzoni esistenti suonano identiche.

**File:** `lib/models/songwriter.dart`, `lib/schema/rules/songwriter_playback_rules.dart`, `songwriter_rules.dart`, `songwriter_section_ops_rules.dart`, nuovo `songwriter_rhythm_rules.dart`, `writer_note_tracks_import_rules.dart`, `guitar_pro_import_rules.dart`, `midi_import_rules.dart`, `lib/store/songwriter_store.dart`, `songwriter_playback_store.dart`, `lib/profile_writer_playback.dart`.

**Lavoro**
1. Tre campi facoltativi su `SongLane`, chiave JSON omessa se nulli: `guitarTone` (Harmony), `rhythmReplacesHit` (Strum), `sourceProgram` (Melody). Un valore sconosciuto si legge come nullo.
2. **Suono:** `SongwriterNoteGroup` e `SongwriterStrokeGroup` portano `GuitarTone?`; due tracce con suoni diversi non si fondono nella stessa voce. `playbackVoicePlan` prepara il suono giusto. Il sink della chitarra riceve un `typedef` proprio con `guitarTone`, senza cambiare quello del piano: i sostituti da aggiornare sono in 3 file di test e nel profilo.
3. **Colpo:** con `rhythmReplacesHit` vero, nelle battute coperte da un blocco udibile e con almeno una pennata il colpo della Harmony non parte, e ogni pennata dura fino alla successiva, al massimo una battuta. Le lane Voicing non cambiano.
4. **Piano:** `guitarStrumAnchorLane` e `availableGuitarStrumHarmonyLanes` accettano una Harmony su Piano. Le pennate escono come accordo pieno, senza sfasamento, sul percorso `sequencedChord`. Con campo assente resta muto.
5. **Operazioni pure** in `songwriter_rhythm_rules.dart`, ciascuna con un metodo dello store e un solo passo di annulla: assegnare un ritmo a una sezione o a un intervallo di battute, toglierlo, duplicare il pattern per modificarne una copia. Modelli pronti generati per il metro del progetto, senza salvarli finché non vengono scelti.
6. `duplicateHarmonyLane` copia suono e ritmo. *Merge* fonde due lane solo se hanno lo stesso `guitarTone` e lo stesso `rhythmReplacesHit`; altrimenti restano distinte, come oggi per `melodySound`.
7. Import: `sourceProgram` dal file; programmi 32–39 → `cleanGuitar`.

**Accettazione**
- Un progetto senza campi nuovi produce gli stessi eventi e le stesse voci di prima (confronto completo su Harmony, strum, Melody, batteria).
- Due Harmony su chitarra, una *Clean* e una *Distorted*, stesso volume e pan: due voci distinte, ciascuna con il suo suono, strum compreso. Cambiare la preferenza globale non le tocca.
- Ritmo nuovo su 4 battute, con blocco solo sulle prime 2: pennate senza colpo nelle prime 2, un colpo per battuta nelle altre.
- Cambiare ritmo alla battuta 3 di un pattern di 2 battute: le battute vicine producono gli stessi eventi di prima.
- Muto degli accordi in Play along: tacciono colpi e pennate, anche su piano.
- Un progetto con i campi nuovi, letto ignorandoli, conserva accordi, blocchi e pattern.

**Test:** `songwriter_playback_rules_test`, `songwriter_voice_plan_test`, `songwriter_playback_test`, `songwriter_playback_lifecycle_test`, `songwriter_practice_playback_test`, `songwriter_anchor_migration_store_test`, `songwriter_lane_ops_test`, `songwriter_section_ops_rules_test`, test di import GP e MIDI; nuovo `songwriter_rhythm_rules_test.dart`.

**Verifica a orecchio e su telefono:** pennate lunghe, basso pizzicato e colpi di piano ascoltati dall'utente prima del merge; `lib/profile_writer_playback.dart` su iPhone con due chitarre e un piano in ottavi, perché le pennate più lunghe pesano di più in preparazione e memoria.

**Documenti:** `docs/songwriter.md` § Data Model e § Melody and guitar-strum lanes (tabella di cosa suona); `AGENTS.md` (paragrafi su strum, voci e suono delle lane); CHANGELOG *Changed* per il basso importato.

---

### P11 — Ritmo e suono per traccia: interfaccia

**Branch:** `feat/track-rhythm-ui` · **Dipende da:** P4, P6, P7, P10

**Obiettivo:** fogli e nomi di §6.8 e §6.9.

**File:** nuovo `songwriter_rhythm_sheet.dart`, `guitar_strum_pattern_sheet.dart`, `songwriter_lane_sheet.dart`, `songwriter_lane_header.dart`, `songwriter_harmony_lane_row.dart`, `songwriter_pattern_lane_row.dart`, `songwriter_bar_actions.dart`, `songwriter_add_lane.dart`, `songwriter_mixer_sheet.dart`, `songwriter_play_along.dart`, `songwriter_play_along_rules.dart`, `songwriter_rules.dart` (nomi automatici), `lib/store/songwriter_store.dart` (operazioni *Whole song*), `settings_screen.dart` (dicitura *Default guitar sound*).

**Lavoro**
- Foglio *Rhythm* con *This section / Whole song*, ritmi del progetto, modelli, ascolto, *Also play the chord once per bar*. *Rhythm* anche nel foglio della battuta, con intervallo.
- Editor: nome, ascolto, *Clear*, "Used in N places" con *Edit a copy*. Per una traccia di piano i passi sono acceso/spento; le direzioni già presenti si conservano finché il passo non viene spento.
- *Sound* scrive sulla traccia, con *This section / Whole song* se la traccia è in più sezioni; le tracce senza scelta mostrano "app default".
- Nomi automatici e icone uguali in header, Mixer, Play along, dialoghi, export.
- Play along: icona e sottotitolo per traccia; pennate della battuta sotto Now / Next.

**Accettazione**
- Dare un ritmo a una traccia di chitarra: 3 tocchi (`•••`, *Rhythm*, scelta). Il ritmo si sente subito, senza altri collegamenti.
- Due tracce di chitarra nella stessa sezione con ritmi e suoni diversi, riconoscibili nell'header a 390 px e distinte all'ascolto.
- Il testo "Strum" compare solo per una lane senza sorgente; "Source" non compare più.
- Aprire il foglio o ascoltare un ritmo non modifica il progetto. Ogni scelta è un passo di annulla.
- Un progetto precedente mostra i suoi strum come *Rhythm* con l'interruttore acceso e suona come prima.
- Le pennate in Play along seguono il playhead ridisegnando solo la riga corrente.

**Test:** `guitar_strum_meter_test`, `songwriter_bar_menu_test`, `songwriter_lane_sheet_test`, `songwriter_mixer_sheet_test`, `songwriter_lane_ops_test`, `songwriter_play_along_*`; nuovo `songwriter_rhythm_sheet_test.dart`.

**Documenti:** `docs/songwriter.md` (accordi, ritmo, suono per traccia), `docs/writer_guide.md` § strumming, `DESIGN.md` § Writer e icone, `docs/fretboard.md` se cita il suono condiviso; `AGENTS.md`; CHANGELOG *Added* e *Changed*.

---

### P9 — Mixer della canzone e chiusura

**Branch:** `feat/song-mixer` · **Dipende da:** tutti

**Obiettivo:** agire su una traccia in tutta la canzone; documenti coerenti.

**File:** `songwriter_mixer_sheet.dart`, `songwriter_lane_sheet.dart`, `songwriter_menu.dart`, `songwriter_store.dart`, `songwriter_coach_steps.dart`, documenti.

**Lavoro**
- Mixer con scelta **This section / Whole song**. In *Whole song* una riga per traccia; se le sezioni differiscono mostra "Mixed" e scrive solo dopo un gesto dell'utente. Un gesto, un passo di annulla.
- *Whole song* mostra la riga *Rhythm* sotto la sua traccia di accordi, come nel Mixer di sezione.
- Nel foglio della traccia, *Rename* chiede **This section / Whole song** solo se la traccia è in più sezioni, con lo stesso controllo che P11 usa per *Sound* e *Rhythm*.
- Togliere l'involucro `showWriterProjectCreationFlow`.
- Rilettura di `README.md`, `PRODUCT.md`, `DESIGN.md`, `AGENTS.md`, guide; schermate finali.

**Accettazione:** dal menu del Writer, silenziare una traccia in 8 sezioni in 3 tocchi (`•••`, Mixer, muto) e un solo Undo; aprire il Mixer non modifica nulla; nessuna guida descrive un menu che non esiste più.

**Test:** `songwriter_mixer_sheet_test`, `songwriter_lane_ops_test`, `songwriter_history_test`.

---

## 9. Decisioni

### Prese (25/12)

| | Scelta dell'utente |
|---|---|
| D1 — Quanto cambiare le lane | **b)** Raggruppate per scopo (Chords, Notes, Drums, Audio) più identità di traccia tra le sezioni. Ogni Harmony resta una traccia a sé; una Save senza àncora resta una riga propria |
| D2 — Come si chiamano | **Track**, conseguenza di D1 = b. Non è stata chiesta a parte |
| D3 — Dopo *Add to Writer* | **a)** Si resta sullo strumento, con *Open Writer* nell'avviso |
| D4 — *Add to Writer* dal Piano Roll | **a)** Sì |
| D5 — Ritmo anche agli accordi di piano | **a)** Sì: stessa griglia, colpi pieni al posto delle pennate (P10 punto 4, P11) |
| D6 — Suoni per le tracce | **a)** Quelli che esistono: Piano, Clean guitar, Distorted guitar, batteria, scelti traccia per traccia. Nessun pacchetto per suoni nuovi |

---

## 10. Assunzioni

Accettate dall'utente il 25/12:
- Con l'annulla disponibile, l'eliminazione di una traccia non chiede più conferma: oggi la chiede.
- *Keep / Discard / Cancel* alla creazione di un progetto sparisce, perché la bozza di ogni progetto è già conservata. Chi vuole scartare ricarica la versione salvata.
- Nome, tonalità, tempo e metro non si annullano più con Undo: oggi il tempo e il nome del Writer sì. In cambio la cronologia non si svuota.

Da confermare solo se non vanno bene:
- I testi dell'app restano in inglese.
- *Dump* conserva nome e comportamento.
- L'ordine delle tracce resta per tipo.
- Un ritmo nuovo sostituisce il colpo di inizio battuta; quelli esistenti restano come sono (§6.8, regole 4 e 5).
- Nessun colore per strumento (§6.9).

## 11. Rischi

| Rischio | Contromisura |
|---|---|
| P0 introduce differenze invisibili ai test, che provano soprattutto l'aspetto `legacy` | Confronto di schermate con tema Studio; solo spostamenti |
| Azioni perse nel passaggio ai nuovi fogli | Tabella vecchia → nuova obbligatoria in P3 e P4 |
| `trackId` assegna male lane con lo stesso nome nella stessa sezione | Regola per ordine tra omonime; il ripiego è il comportamento di oggi |
| Tempo scritto nel progetto influenza Roll e strumenti | È già così per la config; un test copre il Roll |
| Conflitti sui documenti | Merge in sequenza (§7) |
| P10 cambia il suono di canzoni esistenti | Campi assenti = percorso di oggi; test di uguaglianza degli eventi e delle voci |
| Pennate più lunghe: più memoria e preparazione su telefono | Profilo su iPhone in P10; limite di una battuta |
| Un pattern condiviso modificato per una traccia cambia anche le altre | "Used in N places" e *Edit a copy* |
| Una versione precedente dell'app salva il progetto e perde i campi nuovi | Si perdono solo scelta del suono e del colpo; accordi, blocchi e pattern restano |

## 12. Fuori ambito

Da valutare dopo, non inclusi nei pacchetti: **Duplicate section** (non esiste nello store e richiede una scelta sui salvataggi collegati), solo per traccia, eliminazione dei rami `legacy` e conversione dei loro test, ordinamento libero tra tipi di traccia, vista lineare della canzone; suoni nuovi (D6 = b); pennate con accenti, stoppate o su corde singole; arpeggi; convertire una traccia di accordi con contenuto da chitarra a piano.
