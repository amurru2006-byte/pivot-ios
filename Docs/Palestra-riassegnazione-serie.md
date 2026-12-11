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
