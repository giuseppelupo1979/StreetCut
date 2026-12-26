# StreetCut

**Da una ripresa in soggettiva a un montaggio fotografico sincronizzato.** StreetCut legge l’ora di registrazione del video e gli orari EXIF delle fotografie. Quando arriva il momento di uno scatto, mostra la foto sopra il video mentre la voce e i rumori della strada continuano. Puoi conservare tutta l’uscita oppure raccogliere solo i momenti intorno agli scatti.

**Versione 0.5.0** · macOS 14 o successivo · Mac con chip Apple Silicon

[Scarica l’app per Mac](https://github.com/giuseppelupo1979/StreetCut/releases/download/v0.5.0/StreetCut-0.5.0-macOS-arm64.zip) · [Tutte le versioni](https://github.com/giuseppelupo1979/StreetCut/releases) · [Video dimostrativo](StreetCut-Demo.mp4)

![Finestra principale di StreetCut con l’esempio di Palermo, la foto con la comparsa Lampo, i dati EXIF e i controlli di sincronizzazione e montaggio](docs/streetcut.png)

| Obiettivo | Cosa scegliere |
|---|---|
| Preparare la parte centrale di un video YouTube | Mantieni il video integrale ed esporta un MP4 |
| Creare una selezione breve | Attiva **Taglia intorno agli scatti** e indica quanto conservare |
| Rifinire il racconto, aggiungere musica o cambiare i tempi | Esporta il progetto modificabile per Final Cut Pro |

**Novità della 0.5.0.** StreetCut misura da solo la differenza fra gli orologi di videocamera e fotocamera, unisce le riprese divise in più file, può far entrare la foto con un lampo, codifica con l’acceleratore del Mac, riprende le esportazioni interrotte e rilegge il filmato prima di consegnarlo.

StreetCut elabora i file sul Mac. Non modifica gli originali. Il repository è privato e per il download devi accedere a GitHub con un account autorizzato.

## Installazione

### App pronta all’uso

1. Scarica lo ZIP della [release 0.5.0](https://github.com/giuseppelupo1979/StreetCut/releases/tag/v0.5.0) e aprilo nel Finder.
2. Trascina **StreetCut.app** nella cartella **Applicazioni**. Per aggiornare una copia precedente, termina prima tutte le sessioni di StreetCut.
3. Apri StreetCut. La build ha una firma locale ad hoc e non è notarizzata da Apple. Se macOS ne impedisce l’avvio, verifica la provenienza del pacchetto. Se riconosci il file e ti fidi della sorgente, dopo il primo tentativo apri **Impostazioni di Sistema → Privacy e sicurezza** e usa **Apri comunque** se disponibile. Puoi anche compilare dai sorgenti seguendo i passaggi qui sotto.
4. Per esportare in MP4 installa FFmpeg. L’anteprima e l’esportazione XML funzionano anche senza FFmpeg. Final Cut Pro serve solo per aprire il progetto modificabile.

Per controllare l’integrità dello ZIP confronta il risultato di questo comando con il file SHA256 pubblicato nella stessa release.

```bash
cd ~/Downloads
shasum -a 256 StreetCut-0.5.0-macOS-arm64.zip
```

### FFmpeg per gli MP4

Se hai [Homebrew](https://brew.sh/it/), apri Terminale ed esegui

```bash
brew install ffmpeg
ffmpeg -hide_banner -encoders | grep videotoolbox
```

Verifica che compaiano `h264_videotoolbox` e `hevc_videotoolbox`. Se mancano servono `libx264` e `libx265`, più lenti. StreetCut cerca l’eseguibile in `/opt/homebrew/bin/ffmpeg`, `/usr/local/bin/ffmpeg` e `/opt/local/bin/ffmpeg`. Una versione installata con MacPorts funziona se include i codificatori richiesti.

### Compilazione dai sorgenti

Installa gli strumenti da riga di comando di Xcode con `xcode-select --install` se mancano. Con GitHub CLI autenticata esegui

```bash
gh repo clone giuseppelupo1979/StreetCut
cd StreetCut
./build.sh
open StreetCut.app
```

In alternativa scarica i sorgenti con **Code → Download ZIP**, estraili, entra nella cartella da Terminale ed esegui `bash build.sh`. Lo script compila per arm64, include l’icona e l’esempio di Palermo e firma l’app localmente. Puoi spostare l’app in Applicazioni.

## Prima prova in un minuto

Apri **Apri esempio • Palermo** e premi **Riproduci montaggio**. Le fotografie compaiono a 3,00 e 10,00 secondi. Le scene illustrate e gli orari simulati sono già inclusi nell’app. Il video dimostrativo nel repository è una presentazione illustrata, con interfaccia e dati simulati. I suoi sorgenti sono nella cartella [demo](demo).

## Preparare le cartelle

Organizza una cartella per uscita, sul Mac o sul disco esterno che preferisci.

```text
Uscita/
├── Video POV/       filmati originali
├── Fotografie/      scatti sviluppati con EXIF
└── Esportazioni/    MP4 e progetti Final Cut
```

Salva i risultati fuori dalla cartella dei video. In questo modo una nuova analisi non includerà il montaggio precedente come sorgente.

## Anteprima e selezione

- Scegli un filmato a sinistra. Il pulsante di riproduzione sotto il visore controlla il filmato selezionato. Il cursore e le frecce permettono di cercare il fotogramma desiderato.
- Seleziona una miniatura per raggiungere lo scatto abbinato. La spunta sotto la foto decide se includerla nel risultato. **Mostra foto** cambia solo la visibilità in anteprima.
- **Riproduci montaggio** segue gli intervalli scelti. Puoi fermarlo con **Ferma montaggio**. L’indicazione **Timeline** mostra la durata prevista dopo i tagli.
- Dopo il salvataggio, **Mostra ultima esportazione** seleziona il risultato nel Finder.

## Esportazione rapida in MP4

Subito sotto **Esporta per Final Cut Pro…**, premi **Esporta in MP4…**. Ogni esportazione propone **4K UHD (3840 × 2160)** e **H.265 (HEVC)**. Puoi scegliere Full HD e H.264 (AVC) nei menu della finestra di salvataggio. La codifica usa l’acceleratore video del Mac. Su un M1 Max un minuto di 4K con sei foto richiede circa 40 secondi, controllo finale compreso. Entrambi i codec sono disponibili alle due risoluzioni. Il filmato con audio AAC stereo segue i tagli, la frequenza e lo stile scelti. Puoi annullare durante il rendering. Al termine Finder mostra il filmato.

### Riprendere un’esportazione interrotta

Il filmato viene preparato a pezzi. Se annulli, chiudi l’app o il Mac si spegne, i pezzi già pronti restano in una cartella nascosta accanto al file che stavi creando. Nel pannello a destra compare **Esportazione interrotta**.

- **Riprendi** continua da dove era arrivata, con le foto e le impostazioni di allora. Funziona anche dopo aver riaperto l’app, senza scegliere di nuovo le cartelle.
- **Elimina le parti** libera lo spazio. Foto e filmati originali non vengono toccati.
- Se invece esporti di nuovo con lo stesso nome dopo aver cambiato una foto, vengono rifatti solo i pezzi diversi.

Quando il filmato è completo la cartella nascosta sparisce da sola.

### Controllo del file

Prima di salvare il risultato StreetCut lo rilegge. Conta i fotogrammi, confronta ogni foto con quella che dovrebbe apparire e misura se il clic parte insieme alla foto. L’esito compare sotto i pulsanti di esportazione. Se mancano fotogrammi o una traccia, il file non viene salvato e un messaggio spiega il motivo. I clic coperti da rumori forti vengono indicati come non misurabili.

Sotto la durata della timeline trovi una prima stima per il 4K H.265. Nella finestra di salvataggio **Dimensione stimata** si aggiorna quando cambi codec o risoluzione. Il calcolo usa la durata dopo i tagli e il flusso scelto dall’app, circa 60 Mbit/s per il 4K H.265 a 25 fps. Include l’audio ed esclude i pezzi temporanei, che occupano all’incirca altrettanto. Un montaggio con molte fotografie o scene semplici può pesare meno. Le uscite lunghe sono grandi: 40 minuti in 4K H.265 occupano circa 18 GB e durante l’esportazione ne servono circa 40 liberi. Se lo spazio non basta StreetCut lo dice prima di iniziare. In Full HD ne servono circa 16.

Per gli MP4 serve FFmpeg, installato con Homebrew o MacPorts. Se la tua versione non include VideoToolbox, StreetCut usa libx264 e libx265, molto più lenti. Usa materiale SDR per questa versione.

I campi **Scarto**, **Prima del clic** e **Dopo il clic** aggiornano il montaggio mentre scrivi. Puoi usare la virgola o il punto decimale e avviare direttamente la riproduzione o l’esportazione senza premere Invio. Se il valore è incompleto, correggilo seguendo l’avviso nel pannello.

## Stile e otturatore

Nel pannello a destra, **Fotografie** imposta lo stile per l’intero montaggio. Scegli una miniatura e premi **Anteprima foto selezionata**. Cambiando cornice o carattere puoi vedere subito il risultato. **Torna al video** ripristina la vista del cursore.

- **Cornice** offre Bianco caldo, Bianco, Grafite e Nessuna. Il bordo segue le proporzioni della foto, anche panoramica o verticale.
- **Dati EXIF** offre Classico, Monospazio, Editoriale e Nascosti. In assenza di dati il margine è uniforme.
- **Comparsa** decide come arriva la foto. **Stacco** la mostra e la toglie di netto. **Lampo** aggiunge un lampo bianco, poi la foto appare sul video sfocato con un lento avvicinamento e si dissolve. Nell’anteprima il video è solo scurito, nell’esportazione è anche sfocato. Le foto che durano meno di 0,6 secondi usano sempre lo stacco.
- **Clic** offre Classico, Discreto, Secco e Silenzioso. Il pulsante con l’altoparlante permette di ascoltare la scelta. Le tre varianti elaborano il suono di sistema Shutter di macOS. Il clic coincide con la comparsa della foto, incluso il ritardo impostato. Conserva Otturatore.wav insieme alle fotografie esportate. In Final Cut i clic sono clip audio separate.

## Sincronizzazione automatica

Premi **Sincronizza da solo** nel pannello a destra. Al momento dello scatto lo schermo della fotocamera diventa nero. StreetCut cerca questi istanti nel video intorno all’orario di ogni foto e tiene lo scarto che si ripete uguale su più scatti. Alla fine indica il valore trovato e quanti scatti lo confermano. Puoi annullare durante la ricerca.

- Servono almeno 3 foto con i centesimi di secondo negli EXIF in cui il POV inquadra lo schermo acceso della fotocamera. Con 5 o più il risultato è molto più facile da ottenere. Con il mirino elettronico o con lo schermo spento il metodo non funziona.
- Se le coincidenze potrebbero essere casuali StreetCut lo dice e non cambia nulla. In quel caso usa **Allinea lo scatto al cursore**.
- La ricerca copre differenze fino a 15 secondi. Per scarti maggiori, come un fuso sbagliato, avvicinati prima a mano.
- Con più riprese o più fotocamere ogni coppia riceve il proprio scarto. Il campo diventa **Correzione** e si somma a tutti i valori misurati.

Se la videocamera divide una ripresa lunga in più file, come `VID_20261213_085546_005.mp4` e `VID_20261213_085546_006.mp4`, StreetCut li riconosce e fa iniziare ogni file dove finisce il precedente. Nell’elenco compaiono come **Continuazione**.

## Una nuova uscita

1. Seleziona le cartelle Video POV e Fotografie, poi Analizza cartelle. L'app legge solo il primo livello. Usa MP4, MOV o M4V standard riproducibili da AVFoundation e JPEG, HEIC, TIFF o PNG sviluppati. Per FreeFrame esporta prima il filmato stabilizzato. Conserva gli orari originali.
2. Controlla la data del video e delle foto. In assenza di metadati l'app segnala l'uso delle date del file. Un orario EXIF senza fuso viene interpretato nel fuso del Mac. La data QuickTime viene considerata l'inizio della ripresa.
3. Per correggere gli orologi premi **Sincronizza da solo**. Per farlo a mano seleziona la miniatura, scegli il filmato, cerca lo scatto e premi Allinea lo scatto al cursore. Uno scarto positivo sposta tutte le foto in avanti. Non viene corretta la deriva progressiva.
4. Deseleziona gli scatti indesiderati. Per impostazione iniziale StreetCut mantiene tutti i filmati integrali in sequenza. Attiva **Taglia intorno agli scatti** per digitare i secondi **Prima del clic** e **Dopo il clic**. Il riferimento è la comparsa della foto, anche con otturatore silenzioso. Il tempo dopo il clic include la foto e ne limita la durata se è più breve. Gli intervalli sovrapposti si uniscono. Due foto nello stesso fotogramma richiedono una scelta. Una foto vicina alla fine della clip può durare meno del previsto.
5. Regola durata, ritardo ed EXIF. La frequenza originale viene letta dal video e utilizzata automaticamente in anteprima, MP4 e Final Cut, comprese le frequenze frazionarie. Per le riprese a frequenza variabile viene usato un valore nominale costante. Se la frequenza manca o le clip hanno frequenze diverse, StreetCut chiede di verificare i file. Valori iniziali 4K UHD, ritardo 0 s e foto 3 s. Con i tagli attivi i valori iniziali sono 6 s prima del clic e 5 s dopo. Le frecce avanzano di un fotogramma della timeline. L'anteprima usa il tempo sorgente e può avere pause tra tagli.
6. Esporta per Final Cut Pro e scegli una destinazione. Importa StreetCut.fcpxmld con File > Importa > XML in Final Cut Pro. Mantieni in posizione i filmati originali e la cartella Fotografie generata. Le clip fotografiche sono PNG 4K separati con eventuali EXIF impressi. Con **Lampo** sono invece filmati 4K già pronti, uno per foto, con lo sfondo già impresso: se li sposti sulla timeline lo sfondo non cambia. I video sono collegati e conservano l'audio originale. L'esempio fa riferimento al video interno all'app.

## Problemi comuni

| Sintomo | Controllo consigliato |
|---|---|
| Una foto è indicata come **Da verificare** | Confronta l’ora EXIF con l’intervallo del filmato. Controlla se il ritardo porta la foto oltre la fine o se un altro scatto occupa lo stesso fotogramma. |
| Le foto appaiono tutte in anticipo o in ritardo | Premi **Sincronizza da solo**. Se non basta, verifica fuso orario e metadati e correggi lo scarto con uno scatto di riferimento. Se gli orologi sono sincronizzati, lascia lo scarto a zero. |
| Uno scatto dura meno del previsto | Controlla lo scatto successivo, la fine della ripresa e il valore **Dopo il clic**. Fra due foto vicine StreetCut lascia un secondo di video, così si vede la scena del secondo scatto. Se gli scatti distano meno di 2,5 secondi la prima foto resta 1,5 secondi e il video si riduce. |
| Una foto è indicata come **ravvicinata** | Fra questa foto e la precedente resta meno di un secondo di video. Sembrerà scattata nella stessa scena: valuta di escluderne una. |
| Una foto è indicata come **inizio ripresa** | Compare a meno di un secondo dall’inizio della ripresa, quindi la sua scena si vede appena. Può sembrare scattata nella ripresa precedente. |
| La scansione rifiuta i filmati | Verifica la riproducibilità in macOS, la presenza dei file al primo livello e che le clip abbiano la stessa frequenza. |
| Il clic non è disponibile | Verifica il suono di sistema Shutter oppure scegli **Silenzioso**. |
| L’esportazione si è interrotta | Premi **Riprendi** nel riquadro **Esportazione interrotta**. Se i file sono su un disco esterno, ricollegalo prima. |
| L’esportazione MP4 non parte | Controlla FFmpeg, il codificatore scelto, lo spazio disponibile e i permessi di scrittura nella cartella di destinazione. |
| Final Cut non trova i file | Conserva il filmato originale, i PNG e il WAV nei percorsi di esportazione. Per i vecchi XML genera un nuovo pacchetto con la versione aggiornata. |

## Limiti e verifiche

Le sessioni non vengono salvate tra gli avvii, tranne le esportazioni MP4 interrotte. Una nuova analisi ripristina le impostazioni e le selezioni iniziali. Nessun riconoscimento audio dello scatto o sviluppo RAW. Previste riprese con timecode sorgente a zero. Verificare manualmente frame rate frazionari, video HDR e riprese da più camere. App firmata localmente ad hoc, non notarizzata.

### Compatibilità Final Cut Pro

Per un progetto esportato con una versione precedente, apri StreetCut 0.5.0 e genera un nuovo pacchetto. Il vecchio XML resta invariato. Con **Stacco** ogni PNG è una fotografia senza durata intrinseca. La durata è specificata sulla timeline, con i clic collegati come elementi audio separati. Conserva anche Otturatore.wav se hai abilitato il suono.

Il collaudo con Final Cut Pro 13 ha usato il filmato GO Ultra 4K a 29,97 fps, sei fotografie e sei clic. Sono state importate in librerie separate la versione integrale e quella con sei segmenti. Anche la comparsa **Lampo** è stata importata e riprodotta fino alla fine, con il video integrale di Palermo e con tre tratti di una passeggiata reale in 4K. Di quest’ultima è stata verificata anche la riapertura della libreria. La validazione dello schema da sola non verifica il comportamento di Final Cut. Per ripetere il collaudo, apri la timeline, controlla le sovrapposizioni e la traccia audio, riproduci il progetto, chiudi la libreria e riaprila.

## Sviluppo

Apri Package.swift in Xcode o esegui ./build.sh dalla directory del progetto con Swift e SDK macOS installati. Lo script ricrea l'app nella stessa cartella, include icona e esempio e firma localmente. Solo l’esportazione MP4 richiede FFmpeg. Per il test integrato esegui ./test.sh. Il test legge il materiale incluso, verifica sincronizzazione, ricerca automatica dello scarto, riprese divise in più file, tagli, doppioni, audio presente e scatti fuori intervallo, produce una timeline di prova in una cartella temporanea e la convalida se è disponibile lo schema FCPXML 1.15.

Con `STREETCUT_TEST_MP4=1 ./test.sh` il test controlla anche codec, risoluzione, tracce e durata delle quattro combinazioni MP4. Verifica anche interruzione e ripresa, la comparsa Lampo, i colori delle foto e che ogni fotogramma resti al suo posto.

## Licenza

Il **codice StreetCut è sotto licenza MIT** (Copyright © 2026 Giuseppe Lupo): [testo della licenza](LICENSE). Le fotografie, i filmati, l'esempio illustrato, il logo e le altre risorse visive e audiovisive non rientrano nella MIT e restano riservati ai rispettivi titolari. I font Geist mantengono la loro licenza OFL 1.1. Tutti i dettagli sono in [LICENSES.md](LICENSES.md).
