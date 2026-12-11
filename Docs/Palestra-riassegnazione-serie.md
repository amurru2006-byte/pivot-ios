# Riassegnazione locale di una prestazione

Base di collaudo: 9775ce7b0da4755dfe6b49ac2d1de977df534bd8. Questa tranche è solo Core. Nessun upload di salvataggi reali. Nessun cambio a programma, calendario o configurazione di backup.

- Il menu prepara una copia con TrainingSetReassignment.preview: sorgente, destinazione, risultato, avviso sui lati non noti e riga prescritta conservata. Nessun accesso di rete.
- Solo dopo conferma esplicita, il proprietario locale della persistenza chiama TrainingSetReassignment.applying con i dati correnti. Una sessione concorrente modificata o mancante richiede una nuova anteprima. La transazione non salva sul calendario e non avvia timer.
- La prestazione conserva un solo UUID. Le righe di prescrizione, incluso il posto originale dentro un round concluso, non cambiano. La riga sorgente non completata non contribuisce allo storico. Il risultato spostato è aggiuntivo nella destinazione: una correzione non fa risultare svolta una prescrizione diversa.
- Lati ignoti restano ignoti anche se i valori complessivi sono disponibili. Si possono aggiungere misure esplicite per lato senza sovrascrivere valori già registrati. I totali non contano due volte la misura complessiva e il dettaglio manuale; niente PR, stima di carico o volume presentati come certi per un dettaglio mancante.
- L'operazione non elimina misure temporali, note o timestamp; esclude i campioni interessati dall'apprendimento e la seduta dalla calibrazione della sua previsione se la struttura non è più confrontabile.
- Non si staccano componenti di un round vivo, non si cancella un recupero in corso e non si convertono risultati con unità incompatibili. I tentativi massimali strutturati richiedono un editor dedicato, non ancora incluso.
- UI nel ramo di correzione quando concordato, con conferma, prove in corso/dopo, persistenza e relazione con Coach offline. Riepiloghi Coach derivati da invalidare o ricostruire usando i risultati corretti, senza modificare la prescrizione.

## Traccia di integrazione UI

Il Core è passato nella [run 48763514458](https://github.com/amurru2006-byte/pivot-ios/actions/runs/48763514458): 1.242 test, inclusi i quattro casi sintetici iniziali. La vista autonoma TrainingSetReassignmentSheet non tocca TrainingView: va aperta dopo aver salvato le modifiche della sessione e ricevuti gli identificativi della prestazione. Dopo la conferma il callback deve sostituire la copia locale con quella già salvata, senza completare una serie o aggiornare orari EventKit. Il percorso utente resta da connettere e verificare insieme al ramo delle altre correzioni.

## Percorso integrato

Opzioni di una serie svolta → Sposta in un altro esercizio → scelta/anteprima → conferma. La finestra autonoma si apre solo dopo il completamento della chiusura del menu; lo stato della seduta si aggiorna dalla transazione già salvata senza riaprire recuperi, Live Activity o orari. Il workflow già esistente del ramo correzioni verifica con avvii isolati: annullamento e conferma in seduta attiva; correzione di una seduta conclusa; riapertura dello storico dopo lo spegnimento del simulatore, nello stesso archivio sintetico e senza riscriverlo. Il controllo automatico esegue questi soli percorsi sullo stesso build del simulatore. I collaudi V3 (aggiunta e ripristino in processi separati) e dei due round restano selezionabili singolarmente con il parametro workflow `ui_scope` (`v3-extra`, `rounds`) quando il workflow è nella branch di default. In alternativa si può lanciare il commit verificato da un ref QA isolato `codex/pivot-palestra-workout-fixes-ci-v3` o `codex/pivot-palestra-workout-fixes-ci-rounds`, solo su scelta esplicita. Nessun ref QA è richiesto per il controllo ordinario della riassegnazione.
