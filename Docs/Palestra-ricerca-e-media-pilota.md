# Palestra — copertura e verifica del pilota

Base 0.8.18 build 40, commit `0fd5a8f74877d6a13aa97400b6078cbaa4ea9cb1`. Implementazione locale della ricerca e del lotto pilota.

Il perimetro segue i movimenti da rendere ricercabili. “Presente” indica un’identità ottenibile dal catalogo o una variante strutturata di quell’identità. “Manca” indica una risorsa dedicata assente dal pilota. “Non verificato” indica una fonte, corrispondenza o esecuzione ancora da controllare. I JPG storici sono censiti come riferimenti, con Unlicense dichiarata dal progetto free-exercise-db e verifica dei diritti per singola foto ancora aperta.

## Matrice

| Famiglia | Attrezzo principale e variante | Esercizio presente | Variante presente | Foto o illustrazione verificata | GIF verificata | Licenza verificata |
|---|---|---|---|---|---|---|
| Spinte orizzontali | Bilanciere · panca piana | Sì, `bench_press` e `catalog:Barbell_Bench_Press_-_Medium_Grip` restano distinti | Base | PNG locale Pivot, visione verificata | Manca | Origine ImageGen documentata, licenza distinta non documentata |
| Spinte orizzontali | Bilanciere · panca con fermo | Sì, `bench_press` | `paused: true`, posizione e durata esplicite quando indicate | Manca una dimostrazione del fermo al petto | Manca | Non applicabile |
| Spinte orizzontali | Macchina · chest press a pacco pesi | Sì, `catalog:Machine_Bench_Press` | Voce distinta | Manca un abbinamento verificato. Il PNG Workout Guide mostra la spinta orizzontale, ma dall’illustrazione non si conferma il meccanismo della macchina della voce. JPG storico censito | Manca | Attribuzione della posa candidata verificata, diritti del JPG per file non verificati |
| Spinte orizzontali | Macchina · chest press a leva | Sì, `catalog:Leverage_Chest_Press` | Voce distinta | Manca una posa verificata della macchina a dischi. JPG storico censito | Manca | JPG per file non verificato |
| Spinte verticali | Macchina · shoulder press a pacco pesi | Sì, `catalog:Machine_Shoulder_Military_Press` | Voce distinta | Tre PNG verificati visivamente. La figura mostra sedile, spinta sopra la testa e pacco pesi. Confrontati con record e foto del macchinario | Manca | CC BY-SA 4.0, crediti per posa |
| Spinte verticali | Macchina · shoulder press a leva | Sì, `catalog:Leverage_Shoulder_Press` | Voce distinta | Manca una posa verificata della macchina a dischi. JPG storico censito | Manca | JPG per file non verificato |
| Spinte orizzontali | Corpo libero · piegamenti classici | Sì, `catalog:Pushups` | Base a terra | PNG verificato con appoggi di mani e piedi. Una posa statica | Manca | CC BY-SA 4.0, crediti Bryl Lim ed Everkinetic |
| Spinte orizzontali | Corpo libero · mani su rialzo | Sì, `catalog:Incline_Push-Up` | Voce distinta. Il rialzo è un accessorio | Tre PNG verificati con mani sul rialzo e piedi a terra | Manca | CC BY-SA 4.0, crediti per posa |
| Corpo intero e addome | Kettlebell · get-up stile affondo | Sì, `catalog:Kettlebell_Turkish_Get-Up_Lunge_style` | Affondo | Manca una sequenza verificata. JPG storico censito | Manca | JPG per file non verificato |
| Corpo intero e addome | Kettlebell · get-up stile squat | Sì, `catalog:Kettlebell_Turkish_Get-Up_Squat_style` | Squat | Manca una sequenza verificata. JPG storico censito | Manca | JPG per file non verificato |
| Corpo intero e addome | Kettlebell · get-up con pausa sul ginocchio | I due esercizi base sono presenti | Da definire stile e fase della pausa sulla prescrizione. V3 può usare `paused` e `pausePosition` sulla chiave esistente | Manca | Manca | Non applicabile |
| Tirate orizzontali e verticali | Bilanciere, manubri, cavi, macchine, corpo libero · appoggio, presa, assistenza | Da censire | Non verificato | Non verificata | Non verificata | Non verificata |
| Gambe · squat, anche e affondi | Bilanciere, manubri, kettlebell, macchine, corpo libero · carico, fermo, unilateralità | Da censire | Non verificato | Non verificata | Non verificata | Non verificata |
| Addome e trasporti | Cavi, kettlebell, manubri, corpo libero · dinamico, isometrico, sul lato | Da censire | Non verificato | Non verificata | Non verificata | Non verificata |
| Mobilità | Corpo libero, supporti, elastici · in piedi, a terra, transizioni | Da censire | Non verificato | Non verificata | Non verificata | Non verificata |

Il catalogo offline mantiene tutte le 884 voci. Le classificazioni sono indici di ricerca, con metadati espliciti del pilota e una classificazione generale per muscoli, categoria e termini di movimento. Le voci a cui non si può attribuire una famiglia restano raggiungibili da “Tutto il catalogo” e dalla ricerca. L’assenza di un’indicazione di posizione o di transizione non viene interpretata come una posizione o transizione specifica.

## Provenienza per risorsa

- **Panca piana.** `ExerciseBenchPress` era già incorporata nella build 40. Illustrazione originale Pivot generata con ImageGen. La copia di base non è stata modificata. L’immagine identifica la panca piana e mostra in colore gruppi muscolari illustrativi.
- **Workout Guide.** Tutti i PNG di seguito sono di **Bryl Lim**, dalla revisione [aac599224bb9780305239607ef98540b7e0ce389](https://github.com/bryllim/workout-guide/tree/aac599224bb9780305239607ef98540b7e0ce389), con licenza [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/). Pivot conserva i byte originali e cambia solo i nomi delle risorse nel bundle. Gli appoggi e l’attrezzo sono stati verificati visivamente nei PNG. La revisione e le attribuzioni delle singole pose sono nel [manifesto originale](https://github.com/bryllim/workout-guide/blob/aac599224bb9780305239607ef98540b7e0ce389/packages/workout-guide/manifest.json).
- **Piegamento classico, posa 1.** Il manifesto indica Everkinetic come fonte di Bryl Lim. Il [record originale 0077](https://github.com/everkinetic/data/blob/446bb9a3d0c3beb6b84f7c9d77dfc8af707a2ab6/src/exercises/0077/0077.json) identifica il piegamento a corpo libero. La [posa originale SVG](https://github.com/everkinetic/data/blob/446bb9a3d0c3beb6b84f7c9d77dfc8af707a2ab6/dist/svg/0077-tension.svg) è coperta dalla [licenza del progetto Everkinetic](https://github.com/everkinetic/data/blob/446bb9a3d0c3beb6b84f7c9d77dfc8af707a2ab6/LICENSE.md). Workout Guide indica rasterizzazione su fondo trasparente, conversione monocromatica e tracciatura vettoriale.
- **Chest press candidata.** Il [record Everkinetic 0066](https://github.com/everkinetic/data/blob/446bb9a3d0c3beb6b84f7c9d77dfc8af707a2ab6/src/exercises/0066/0066.json) documenta la macchina orizzontale. Il meccanismo richiesto per una corrispondenza affidabile con i record Pivot resta non verificato. I PNG candidati non sono inclusi.

| Asset incluso | SHA-256 |
|---|---|
| `Pilot-push-up-1` | `b294834ba2a586492bad7f8bffe5bc4e0478044542499ed9a14a1ef7d1a32333` |
| `Pilot-incline-push-up-1` | `d6e19d0fea52f31912458a833ec503d7b0ea49d5194f50c23b11b84fc838c705` |
| `Pilot-incline-push-up-2` | `d323a7cd3162f5227e568bc7f500cea887db2056ab42f72f846bc3a1e2bce22c` |
| `Pilot-incline-push-up-3` | `178df06fded8730267cb098d8ebd49b6ac4a0d69f6215c69fb86c6aecca6945c` |
| `Pilot-machine-shoulder-press-1` | `9660bb6f8718c569844604fce162f8036e9311642e4028955e243587de56b033` |
| `Pilot-machine-shoulder-press-2` | `ff94bf50d1262b59b69d877b3d9e06c375468abb0b11dcff1e9cccfabd261dca` |
| `Pilot-machine-shoulder-press-3` | `9d1f54d159f1e2cb4f88e132f2c4fa97fe7830b902ca3c8a6dcb8f3e3f4ba313` |

## Prova iOS da eseguire su Mac

Nel test esistente di importazione e selezione esercizi sono aggiunti i passaggi Palestra → Spinte → Corpo libero → Mani rialzate, apertura della posa, aggiunta, riapertura, rimozione del singolo filtro e reset. Il test allega immagini della ricerca filtrata e della scheda media quando eseguito. Completare la prova con testo grande, una ricerca lunga per verificare la posizione esatta della griglia, il passaggio a un secondo allenamento e l’apertura delle pose senza rete. Eseguire anche i test già presenti su recupero, Live Activity e guide V3.

Le pose del pilota sono risorse del bundle e possono essere lette senza rete. Nessuna GIF del pilota è qualificata. Le GIF personali V3 conservano i controlli di riproduzione già esistenti. La ricerca mantiene il proprio stato di navigazione in memoria nella vista dell’allenamento.

## Esito delle verifiche locali

- 56 test Python del progetto superati. I controlli delle suite Swift usano un totale previsto di 1.200 casi e includono i cinque nuovi casi di ricerca e media.
- Sintassi analizzata per i sorgenti Swift modificati. I file nuovi non riportano errori nel parser usato. I tre errori del parser nei file esistenti si presentavano già sulla base.
- Sette nuovi PNG decodificati e confrontati byte per byte con le pose della fonte. Manifesto, file dell’asset catalog e hash coincidono. I metadati delle 884 voci, il modello di identità, le chiavi V3, la logica del timer e i sorgenti della Live Activity sono identici alla base.
- Windows non dispone di Swift o del simulatore iOS. I cinque test Swift mirati e il test di interfaccia aggiornato sono preparati. Compilazione iOS, esecuzione dei test nativi e screenshot dei percorsi sono ancora da verificare su Mac. L’immagine delle pose documenta gli asset inclusi.
