# Cosa resta da fare in Play Console

**Stato (28 dicembre 2026):** test chiuso in revisione. Restano: esito della revisione, link YouTube, 12 tester per 14 giorni per la produzione. Stato di trader dichiarato il 28 dicembre: non-trader (da cambiare prima di attivare qualsiasi pagamento).

I passi sono in ordine. La build è caricata; scheda, video e test li fai tu, o li fa Claude quando dai l'ok.

## 1. Versione nuova dell'app

- [x] Menu nuovi e icone Lime uniti in `main` (PR 73).
- [x] AAB nuovo: build **77** sul test interno, come bozza (28 dicembre 2026).

## 2. Carica il video su YouTube

- [ ] Carica `muzician-demo-1080p.mp4`. Il file non è nel repo.
- [ ] Titolo e descrizione sono in [listing-en.md](listing-en.md), in fondo.
- [ ] Visibilità **Pubblico** o **Non in elenco**: con «Privato» Google Play non lo accetta.
- [ ] Contenuto **non** per bambini, senza limiti di età, incorporamento permesso, **monetizzazione spenta**.
- [ ] Copia il link normale del video, senza il minuto di partenza.

## 3. Scheda inglese e italiana (in bozza, 28 dicembre 2026)

- [x] Testi inglesi, icona, grafica in evidenza e screenshot di telefono e tablet caricati.
- [x] Traduzione **Italiano (it-IT)** con nome e descrizioni.
- [ ] Aggiungi il link del video di YouTube.
- [x] Scheda salvata, pronta in **Panoramica della pubblicazione**.

## 4. Dove sta la scheda

Play Console → **Grow users** → **Store listings** → **Default store listing**.

## 5. Dichiarazione sull'intelligenza artificiale (fatta)

- [x] Icona e grafica in evidenza segnate come create o modificate con l'IA (28 dicembre 2026). Screenshot e video no.

## 6. Ricontrolla «Sicurezza dei dati»

Ancora vero, confrontato con il codice:

- escono solo i messaggi di feedback e l'email facoltativa, cifrati, solo quando si preme Send;
- niente pubblicità, account o statistiche;
- il microfono si usa solo quando si preme Record (Hum recorder e tracce audio). L'audio resta sul dispositivo, quindi per Google **non è un dato raccolto**.

Da decidere:

- [ ] Insieme al feedback partono versione dell'app e di Android, e la libreria di Google aggiunge il modello del telefono. Per prudenza puoi aggiungere **Informazioni sulle app e prestazioni → Diagnostica**: raccolto, facoltativo, non condiviso.

## 7. Correzioni prima dell'AAB (fatte)

- [x] **Privacy.** La pagina `https://www.bytebakehouseinc.xyz/muzician/privacy/` parla di microfono e modello del telefono. In Play Console va usato questo indirizzo. `web/privacy.html` ha lo stesso testo e va online con il prossimo deploy del sito.
- [x] **Dispositivi senza microfono.** Il microfono non è più obbligatorio.
- [x] **Nome sotto l'icona.** Ora è `Muzician`.

## 8. Avvia il test chiuso

- [x] Release con la build 77 sulla traccia **Closed testing - Alpha**, in bozza (28 dicembre 2026), con note in inglese e italiano.
- [x] Paesi: tutti.
- [x] Tester: lista «Test in house» assegnata.
- [ ] Per la produzione servono almeno 12, iscritti per 14 giorni di fila (il test interno non conta). La lista «Test in house» ha 8 indirizzi.
- [x] Anteprima confermata e dichiarazione sull'ID pubblicità compilata («No»).
- [x] Inviate in revisione il 28 dicembre 2026 (15 modifiche, di solito entro 7 giorni).
- [ ] Quando Google approva, manda ai tester il link di iscrizione.
