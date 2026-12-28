# Cosa resta da fare in Play Console

I passi sono in ordine. Niente è stato caricato: li fai tu, o li fa Claude quando dai l'ok.

## 1. Prepara la versione nuova dell'app

- [ ] Unisci i menu nuovi e le icone Lime. Le immagini e il video mostrano quella versione, quindi l'app pubblicata deve essere la stessa.
- [ ] Prima di creare il pacchetto, sistema le tre cose del punto 7.
- [ ] Crea un AAB nuovo. Quello già caricato (2.0.0, codice 74) è di prima dei menu nuovi: il codice deve essere **più alto di 74**.

## 2. Carica il video su YouTube

- [ ] Carica `muzician-demo-1080p.mp4`. Il file non è nel repo.
- [ ] Titolo e descrizione sono in [listing-en.md](listing-en.md), in fondo.
- [ ] Visibilità **Pubblico** o **Non in elenco**: con «Privato» Google Play non lo accetta.
- [ ] Contenuto **non** per bambini, senza limiti di età, incorporamento permesso, **monetizzazione spenta**.
- [ ] Copia il link normale del video, senza il minuto di partenza.

## 3. Cambia la scheda in inglese

Play Console → **Cresci** → **Presenza sullo Store** → **Scheda dello Store principale**.

| Campo | Cosa mettere |
|---|---|
| Descrizione breve e completa | I due testi di [listing-en.md](listing-en.md) |
| Icona | `graphics/icon-512.png` |
| Grafica in evidenza | `graphics/feature-graphic-1024x500.png` |
| Video | Il link di YouTube |
| Screenshot del telefono | Gli 8 file di `screenshots/phone/`, nell'ordine dei numeri |
| Tablet da 7 pollici | I 4 file di `screenshots/tablet-7in/` |
| Tablet da 10 pollici | I 4 file di `screenshots/tablet-10in/` |

- [ ] Togli le immagini vecchie prima di salvare.

## 4. Aggiungi l'italiano

- [ ] Nella stessa pagina: **Gestisci traduzioni** → aggiungi **Italiano (it-IT)**.
- [ ] Incolla i due testi di [listing-it.md](listing-it.md). Per le immagini Google usa quelle inglesi.

## 5. Controlla la dichiarazione sull'intelligenza artificiale

La scelta attuale è «Don't label assets», fatta con l'icona vecchia.

- [ ] L'icona nuova (la nota con il cappello) sembra creata con l'intelligenza artificiale. **Se è così, cambia la scelta** e segna l'icona e la grafica in evidenza, che usa lo stesso disegno.
- [ ] Screenshot e video sono riprese vere dell'app con un titolo sopra: non vanno segnati.

## 6. Ricontrolla «Sicurezza dei dati»

Ancora vero, confrontato con il codice:

- escono solo i messaggi di feedback e l'email facoltativa, cifrati, solo quando si preme Send;
- niente pubblicità, account o statistiche;
- il microfono si usa solo quando si preme Record (Hum recorder e tracce audio). L'audio resta sul dispositivo, quindi per Google **non è un dato raccolto**.

Da decidere:

- [ ] Insieme al feedback partono versione dell'app e di Android, e la libreria di Google aggiunge il modello del telefono. Per prudenza puoi aggiungere **Informazioni sulle app e prestazioni → Diagnostica**: raccolto, facoltativo, non condiviso.

## 7. Tre correzioni consigliate prima dell'AAB

- [ ] **Privacy.** La pagina pubblicata non parla del permesso del microfono né del modello del telefono. Testo pronto:

  > **Microphone.** Muzician asks for the microphone only when you start the Hum recorder or record an audio track. The sound is used on your device, to write the notes or to keep your take, and is never sent anywhere.
  >
  > **Technical details.** When you send feedback, the Google library that delivers it also sends basic device details, such as the model, the system version and where the app was installed from.

- [ ] **Dispositivi senza microfono.** Oggi l'app risulta richiederlo per forza e Google Play la nasconde a chi non ce l'ha. In `AndroidManifest.xml` serve `<uses-feature android:name="android.hardware.microphone" android:required="false" />`.
- [ ] **Nome sotto l'icona.** Sul telefono si legge «muzician»: in `android:label` va scritto `Muzician`.

## 8. Avvia il test chiuso

- [ ] **Test e release** → **Test** → **Test chiuso** → crea la release con l'AAB nuovo.
- [ ] Aggiungi la lista dei tester: ne servono almeno 12, iscritti per 14 giorni di fila. Il test interno non conta.
- [ ] Apri **Panoramica della pubblicazione** e premi **Invia per la revisione**. Le modifiche salvate finora non sono mai state inviate.
- [ ] Quando Google approva, manda ai tester il link di iscrizione.
