# Programmazione Training V2

Implementazione privata basata su Pivot 0.8.15 build 37, commit a8c6a20cfd3c29b8f4f42a35b6d9f56149bec0b2. La candidata Workout V2 usa la versione 0.8.16 build 38.

## Ispezione e riuso

Sono stati letti Training.swift, TrainingPhase, TrainingProgress/History/SessionTools/Completion, PivotStore.importTrainingPDF/installTrainingPlan/saveTraining, TrainingPlanEditor, TrainingView e TrainingReportPDF prima di intervenire. I nuovi dati riusano TrainingDay, TrainingExercise, TrainingSet, TrainingSession, TrainingLibrary, il writer di PivotStore, il completamento condiviso e il renderer PDF esistenti. Il nuovo editor protegge i campi V2 dal vecchio editor V1.

V1 conserva marker, limiti, campi e validazione legacy. TrainingLegacyPayload isola lo schema originale: anche una chiave sconosciuta che ora ha un significato in V2 continua a essere ignorata in V1. Non si interpretano note come percentuali, tempo, pause o collegamenti V2. La correzione storica dei tre giorni bench/deadlift/squat continua solo nei piani legacy; V2 mantiene l'ordine dichiarato.

## Modello finale

- TrainingPlan: payload V1 della settimana selezionata per la navigazione esistente; program e selectedWeekID opzionali. orderedDays applica la correzione solo ai piani legacy.
- TrainingProgram: id UUID, name, formatVersion=2, trainingMaxes [chiave:kg], weeks, blocks opzionali, checkpointAfterWeeks opzionale, trainingMaxRevisions opzionale.
- TrainingBlock: id, name, weekIDs contigui, ordinati e senza sovrapposizioni fra blocchi.
- TrainingWeek: id stabile, weekNumber consecutivo da 1, name, phase, days, notes opzionali; trainingMaxes opzionale e congelato per quella settimana dopo i checkpoint.
- TrainingDay: campi esistenti + targetDurationMinutes opzionale. Ogni settimana ha da 1 a 14 giornate indipendenti.
- TrainingPhase: loading (esistente), accumulation, strength, deload, peak, taper, test, returning (esistente). Nessuna fase inventa percentuali o incrementi di peso.
- TrainingExercise: stessa identità e stessi campi legacy; aggiunti prescribedSets, trainingMaxKey, tempo, movementPauseSeconds/Position e progressionRule, tutti opzionali. Le ripetizioni autorevoli di V2 sono nelle singole serie, non nel riepilogo legacy reps.
- TrainingSetPrescription: id UUID univoco nella programmazione, kind (warmup/working/backoff/superset/dropSet/testAttempt), targetReps e targetRepMax opzionali, targetDurationSeconds opzionale, targetLoadKg OPPURE targetPercentOfTrainingMax (entrambi assenti = non prescritto), trainingMaxKey opzionale con ereditarietà dall'esercizio, targetRPE OPPURE targetRIR, restSeconds, tempo, movementPauseSeconds/Position, dropSetParentSetID, sequenceGroupID, roundNumber, sequenceOrder, loadChangeBefore, side left/right opzionale e attemptRole.
- TrainingTempo: eccentricSeconds, pauseBottomSeconds, concentricSeconds, pauseTopSeconds opzionali; concentricExplosive=true rappresenta esplicitamente X. Omissione non significa X. 3-1-X-0 richiede quindi concentricExplosive=true. Una pausa nel movimento è separata dal recupero tra le serie.
- TrainingSet: restano i dati effettivi precedenti. Aggiunti prescription (copia della prescrizione), prescribedLoadKg (risolto quando si crea la sessione), actualRPE/actualRIR, leftLoadKg/leftReps/rightLoadKg/rightReps, attemptOutcome.
- TrainingSession: aggiunti programID, programWeekID, programWeekNumber, trainingMaxSnapshot, loadIncrementKg, programName, tutti opzionali. Il nome e il TM del report provengono dalla sessione, non dalla versione corrente del programma.
- TrainingLibrary: loadIncrementKg opzionale (default operativo 2,5 kg). Le strutture persistite precedenti rimangono leggibili senza nuovi campi obbligatori.
- TrainingPlanRevision: aggiunti program e selectedWeekID opzionali; conserva la versione precedente completa. TrainingMaxRevision conserva data, checkpoint, vecchi/nuovi TM e settimane effettivamente cambiate.

## Regole operative

Una percentuale è in unità percentuali: 75 significa 75%, non 0,75. Carico = TM × percentuale / 100, arrotondato al passo utente; a metà passo si arrotonda verso l'alto. I carichi fissi non vengono arrotondati automaticamente. Durante la sessione kg e prescrizione restano distinti e il valore effettivo può essere modificato manualmente. I tentativi test non precompilano il carico effettivo: l'utente deve confermarlo.

Il checkpoint presenta il TM corrente, le ultime dodici osservazioni completate entro la settimana scelta, l’e1RM Epley delle serie idonee e gli RPE/RIR disponibili. La proposta richiede almeno tre sedute distinte e usa il migliore e1RM di ciascuna delle ultime dodici sedute idonee. Propone il 90% della mediana, al passo di carico scelto e con un aumento massimo del 5% rispetto al TM corrente. Per applicarla serve una conferma esplicita sul programma ancora corrispondente a quello mostrato.

Un aggiornamento TM modifica solo le mappe dei TM delle settimane con numero maggiore del checkpoint e senza alcuna sessione già avviata. Le percentuali si risolvono su quelle mappe; carichi fissi e non prescritti restano tali. Tutte le sessioni sono conservate byte-per-byte nel modello, incluse quelle in corso. Se anche una sola giornata della settimana è iniziata, viene protetta l'intera settimana. Le modifiche del programma sono atomiche su copia validata; non si salvano risultati parziali. Un'anteprima d'allenamento divenuta obsoleta richiede la riapertura prima di iniziare.

Per collegare uno storico preesistente, il produttore del V2 deve conservare gli ID esercizio già usati: non vengono indovinati dal nome. L’editor riutilizza esplicitamente i movimenti del programma, mantenendo l’ID e generando soltanto nuove identità per le serie; i carichi della vecchia settimana non vengono copiati nelle nuove prescrizioni. In caso di più varianti nello stesso catalogo chiede di scegliere il movimento esistente invece di indovinare.

Gli ID degli esercizi possono ricorrere fra giornate e settimane: rappresentano lo stesso movimento. Gli ID di settimane/giornate/serie prescritte non possono essere duplicati nel rispettivo ambito. Uno stesso ID esercizio non può essere assegnato a movimenti diversi. Catalogo, foto, suggerimenti e storico riusano l'identità esistente e sono consultabili anche per esercizi di settimane non selezionate.

Heavy destra, heavy sinistra, cambio carico, slow drop sinistra e slow drop destra si rappresentano con quattro serie nello stesso gruppo/round, ordini 1,2,3,4 e loadChangeBefore=true prima del primo drop. Ogni drop punta alla heavy dello stesso lato. Il cambio carico è una transizione, non una falsa serie. Il completamento fuori ordine è rifiutato; il timer principale parte soltanto quando è risolto l'intero round. App e Live Activity condividono la regola. Nessun peso viene modificato dal collegamento parent/drop.

Le serie dinamiche monolaterali registrano kg e reps separatamente. Un lato può essere copiato sull'altro con azione esplicita. Nessun carico SX+DX viene scritto in kg; il miglior carico rimane quello di un solo lato. Il volume kg·ripetizioni somma il lavoro dei lati e viene etichettato come tale. Nessuna stima bilaterale di 1RM viene ricavata da queste serie. Le isometrie legacy e la loro migrazione sono preservate; la migrazione non si applica alle nuove serie V2.

Double progression è opzionale: repMin/repMax, targetRIR/targetRIRMax, loadIncrement. Solo quando tutte le serie principali richieste sono completate al limite superiore e con RIR registrato nel range compare il suggerimento. Il suggerimento non modifica pesi o TM: la decisione resta manuale.

Test: kind=testAttempt e attemptRole opener, secondAttempt, thirdAttempt. Stato success/failed/notAttempted registrato separatamente. Fallito usa reps=0, riuscito reps=1. Solo il terzo può essere non effettuato senza inventare carico o ripetizioni. I tentativi devono rispettare l'ordine; i falliti non alimentano PR, e1RM o miglior carico riuscito.

## Budget della giornata

La previsione è una stima di programmazione separata dal predittore storico esistente: 5 minuti di preparazione generale, 90 secondi di transizione per esercizio, 30 secondi di posizionamento/cambio carico per serie; tempo di lavoro derivato da reps/durata, ritmo dichiarato e pause, minimo prudente 4 secondi/ripetizione. I recuperi dei round si contano una sola volta, alla fine. Non sono durate misurate sul singolo utente. Se mancano reps o durata, la stima non viene inventata ed è dichiarata indisponibile. Superare targetDurationMinutes produce un avviso, mai rimozione automatica di esercizi.

## Formato PDF V2 e validazione

Il JSON UTF-8 è Base64 tra PIVOT-WORKOUT-V2 e END-PIVOT-WORKOUT. Decoder distinto da V1. Limiti: testo estratto 8 MiB, Base64 6 MiB, 52 settimane, 400 giornate totali, 4.000 occorrenze di esercizi, 20.000 serie prescritte, 1–30 serie/esercizio. I PDF V2 hanno al massimo 500 pagine; V1 mantiene 100 pagine e i limiti precedenti.

TM 0,1–2.000 kg, carichi effettivi/fissi 0–2.000 kg, percentuali 1–150% con risultato entro 2.000 kg, RPE 1–10, RIR 0–10, reps 1–1.000 (zero solo nell'esito fallito/non svolto), recuperi 0–3.600 s. Tempo/pausa 0–60 s. Sono verificati anche ID, settimane ordinate, movimenti ripetuti coerenti, riferimenti parent precedenti nello stesso round/lato, ordini consecutivi e contiguità del round. Le versioni non supportate e i marker V2 duplicati/misti sono rifiutati.

L'import prepara soltanto un candidato con copia del PDF. L'installazione richiede revisione e conferma; non cancella né modifica lo storico. Il riepilogo mostra TM, settimane/fasi/sedute e tutte le prescrizioni in una sezione espandibile. Assenza di carico o di sforzo resta un'assenza.

L'esportazione nativa produce riepilogo leggibile e pagine di dati prive di intestazioni/piè di pagina intercalati nel Base64. Prima di consegnare un PDF programma, l'app lo rilegge con PDFKit e verifica che il programma reimportato sia identico. Il report delle sessioni riusa il renderer e mostra prescrizioni congelate e valori effettivi.

## Esempi JSON completi

- minimal.json: una settimana, una seduta, carico non prescritto.
- tm-paused-heavy-slow-drop.json: TM iniziali 85/100/110 kg, panca paused e round heavy + slow drop monolaterale.
- 12-weeks-synthetic.json: 12 settimane, blocchi, checkpoint W3/W7, fasi deload/peak/taper/test, 5/3 sedute, warm-up, tentativi e isometrie. È un esempio tecnico inventato, non una scheda personale.

## Collaudo

25 nuove prove Core PREPARATE, NON ANCORA ESEGUITE, in TrainingProgramTests coprono V1 (anche chiavi sconosciute), V2, arrotondamento, checkpoint/immutabilità/stale confirmation, round drop, lati, isometrie, fasi/test, encode/decode, import senza mutazioni, aggiornamenti atomici, report di revisione e backup AppData con pagamenti/crediti sintetici. Totale Core atteso: 1.114, preservando le 1.089 prove precedenti.

3 nuove prove native PREPARATE, NON ANCORA ESEGUITE, in TrainingProgramPDFTests verificano round-trip di PDF multipagina, report legacy e prescrizione/sforzo/pausa/settimana. Si sommano alle 28 native precedenti.

2 nuove prove UI PREPARATE, NON ANCORA ESEGUITE, verificano import/revisione/conferma/ripartenza e apertura checkpoint senza mutare TM o creare sessioni. Totale UI atteso 111 (24 finanze, 37 palestra, 23 profilo, 27 pairing), preservando tutte le 109 precedenti. I test usano una cartella sintetica univoca nel simulatore.

workout-v2-preflight.yml conserva Core, gate documenti/AI, Node, Python, tutte le UI, build iPhone, native e vero round-trip Calendario sintetico con cleanup del workflow esistente. Aggiunge gate esatti per le nuove suite. Il job release crea l’IPA candidata soltanto dopo il completamento di tutti i job sullo stesso commit.

Stato dei risultati effettivi e SHA dei file nel dossier esterno, non in questa specifica. I log inventati dei test Python verificano il verificatore, non dimostrano il passaggio di Swift o iOS.

## Limiti da tenere espliciti

- Serve compilazione Swift, esecuzione dei nuovi test e verifica visiva dei PDF/interfaccia su iOS prima della consegna come funzione pronta. Windows locale non dispone di Swift/Xcode.
- Il budget è una stima prudente, l'e1RM è teorico e la proposta TM è soltanto un aiuto alla revisione.
- La Live Activity non modifica i campi dinamici SX/DX: rimanda all'app; il completamento e la regola del timer sono condivisi.
- La compatibilità è la lettura dei vecchi dati nella nuova app, non il downgrade di nuovi programmi V2 su app precedenti.
- Sono state aggiunte sette voci di mobilità/attivazione con immagini vuote. Bodyweight Squat, Farmer Walk, Back Extension e Preacher Curl riusano il catalogo. Scapula Push Ups è la sola nuova voce scapolare, con Scapular Push-Up come alias. Un’identità personale già presente con quel nome viene preferita durante il matching.

## Integrazione: identità canonica e variante

TrainingExercise.id resta l’ID della voce nella giornata, così due varianti possono convivere senza collisioni. exerciseID opzionale è l’ID canonico del movimento; senza questo campo i dati legacy continuano a usare id. Il matching usa prima gli ID esistenti, poi alias esatti, ignorando maiuscole e spazi. Non usa somiglianza fuzzy. In presenza di più identità canoniche esistenti mantiene distinto e segnala l’ambiguità. Lat Machine, Assisted Pull Up, Romanian Deadlift e Chest-Supported Row non vengono uniti automaticamente.

TrainingVariant contiene barPosition, pauseEnabled, pauseSeconds, pausePosition, laterality, grip, stance, tempo, externalLoadKg, executionNotes e originalImportName opzionali. Una parola “paused” non inventa un secondo di pausa, “slow” non inventa il tempo e “weighted” non inventa un carico. I secondi, il tempo e i lati espliciti alimentano i campi operativi già presenti. TrainingSet.externalLoadKg è la zavorra effettiva separata; kg legacy resta leggibile.

La review V2 permette di correggere il matching scegliendo un’identità esistente o mantenendo distinto. Nessuna sessione viene mutata all’import. Dalla cronologia si può aprire “Ricollega nomi e varianti allo storico”, controllare la specifica seduta, quindi confermare. La migrazione cambia solo i metadata dell’esercizio, non gli ID delle voci, le serie, carichi, ripetizioni, durate, recuperi, note, date o ID evento. È idempotente, atomica e rifiuta una conferma obsoleta; le sessioni in corso sono escluse. Non è stata eseguita sui dati reali del telefono: le prove usano una seduta sintetica del 30 novembre.

TrainingActivityRole distingue warmup, mobility, activation e strength. Le attività del catalogo possono essere aggiunte con il normale editor ed eseguite come le altre; reps/durate/lati restano registrabili. e1RM e PR di forza sono esclusi e il volume di forza è zero per le attività preparatorie. Il report presenta il nome canonico con la variante sotto; la vista predefinita aggrega il movimento. Un filtro grafico dedicato alla variante non è ancora esposto.

Alias esatti definiti in Core/TrainingIdentity.swift: High Bar Squat e Paused High Bar Squat → Barbell Squat; Paused Bench Press → Bench Press; Conventional Deadlift e Paused Conventional Deadlift → Deadlift; Single-Leg Leg Extension e Single-Leg Leg Extension - Heavy + Slow Drop → Leg Extensions; Calf Raise → Calf Raises; Weighted Plank → Plank; Incline Dumbbell Press → Dumbbell Incline Press; Hammer Curl → Hammer Curls; Cable Tricep Pushdown → Cable Tricep Pushdown (Rope); Farmer Carry/Farmer’s Walk → Farmer Walk; Thoracic Rotation Stretch/Thoracic Rotation in Lunge → Thoracic Rotation Stretch (Lunge); Scapular Push-Up/Scapular Push Up → Scapula Push Ups; Paused Bodyweight Squat → Bodyweight Squat.

Sono aggiunte tredici prove Core sull’identità, incluse conservazione byte-per-byte delle serie, idempotenza, ID noti, ambiguità, matching manuale, aggregazione, metriche warm-up e round-trip. La prova PDF nativa verifica anche nome canonico e variante. Il gate richiede 1127 Core totali, compresi i 38 nuovi casi esatti, oltre a tutti i gate preesistenti.

Chest-Supported Row non aveva una corrispondenza esatta affidabile: aggiunta una singola voce Pivot_Chest_Supported_Row, senza attrezzatura presunta e senza foto. Sono quindi otto le aggiunte al catalogo (sette preparatorie e questa voce di forza); tutte le 876 voci iniziali restano immutate. Il matching riusa anche un catalogID esistente quando porta a una sola identità; più identità restano ambigue e distinte.
