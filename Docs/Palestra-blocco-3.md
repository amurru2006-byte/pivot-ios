# Palestra — blocco 3: durata e calendario

Avvio del 10 dicembre 2026. Base congelata del blocco 2: `e645aa30ba3d9010350c70c5617a5f571c696968`. Le prove iPhone del blocco 2 sono rinviate, non eliminate. Nessun pacchetto da installare, merge o modifica ai rami dei blocchi precedenti. Perimetro §14–15 del mandato, privacy e collaudo trasversali. Il Coach è fuori da questo blocco.

## 1. Previsione locale per esercizio

- Non usare l'identità della scheda come chiave di apprendimento. Usare il movimento canonico, poi variante e struttura della serie (normale, isometria, monolaterale, round), ripetizioni o secondi, e tempo di esecuzione se prescritto. La difficoltà si riflette nei parametri disponibili e nei campioni confrontabili; nessun moltiplicatore universale inventato da carico, RIR o RPE.
- Partire con un intervallo conservativo anche senza campioni. Con pochi dati usare un confronto meno specifico, indicando il ripiego; usare stime robuste solo su campioni attendibili e non confondere preparazione, esecuzione e registrazione con tempo sotto tensione misurato.
- Sommare riscaldamento, serie o round, recuperi tra le serie, transizioni e margine esplicito, senza contare due volte recuperi, interruzioni o avvicendamenti. I dati tardivi, retroattivi e le interruzioni estranee non addestrano il modello. Nessun campione inventato.
- Salvare stima pre-seduta e risultato effettivo separatamente per misura dello scarto, con fonte, numerosità, validità e attendibilità. Le sedute strutturalmente cambiate, incomplete o retroattive non aggiornano la calibrazione ordinaria.

## 2. Collegamento locale al calendario

- Risolvere data, programma attivo, settimana e giornata; collegare automaticamente solo in caso univoco. In caso ambiguo chiedere la giornata prima di procedere.
- Collegamento strutturato, non per titolo; mostrare separatamente seduta, preparazione, tragitto e margine. Non sostituire i flussi di calendario esistenti o creare/modificare eventi senza le conferme già previste.
- Nessun provider esterno, spesa o invio di dati e derivati. Fixture sintetiche. Nessuna modifica alle prescrizioni, alle sedute salvate o alle preferenze sportive.

## Collaudo minimo

Stessa alzata in schede diverse; fallback senza dati; pausa o tempo lento distinti; serie a durata, monolaterali e round; recuperi e transizioni non duplicati; esclusione di ritardi/retroattivo/interruzioni; serializzazione di previsione e risultato; calendario univoco/ambiguo con titolo modificato, rifiuto della conferma e nessuna scrittura indesiderata. Core, build iOS e percorso simulatore, distinti dal collaudo sul dispositivo e da una release.

## Evidenza e limiti del calendario

- La run [48617340990](https://github.com/amurru2006-byte/pivot-ios/actions/runs/48617340990) ha superato 42 test mirati, compilazione iOS e due percorsi: previsione conservata all'avvio, scelta della giornata con annullamento e conferma della sola associazione locale. Questo collaudo usa un evento sintetico, non EventKit sul dispositivo.
- Il percorso applicativo è dettaglio evento allenamento → Scheda e diario palestra. Non si presume una giornata dal nome dell'evento o da testo libero. Il programma non ha una regola settimanale strutturata che permetta di dedurre una giornata quando ce n'è più di una.
- Preparazione esterna e margine vengono confermati nel collegamento locale, separati dal tempo della seduta e dal tragitto già confermato. Nessun valore mancante viene trattato come 0. Nessuna modifica dell'orario di Calendario da questo collegamento.
- Collaudo EventKit da fare su calendario temporaneo: due ricorrenze con lo stesso titolo e giornate diverse, ritorno al dettaglio e salvataggio di un campo non temporale, refresh e spostamento di una singola occorrenza. Con chiave e ancora confermate il collegamento deve restare; con identità non verificabile si richiede una nuova scelta, senza trasferire il link del vicino. Non contare il collegamento come una sessione svolta. Non usare dati reali nel test.

- Run [48631041549](https://github.com/amurru2006-byte/pivot-ios/actions/runs/48631041549): 43 Core mirati, compilazione iOS, due percorsi iPhone simulato superati. Il test Core conferma salvataggio e round-trip di preparazione pari esplicitamente a zero e margine di 15 minuti, senza creare una sessione né modificare la finestra dell’evento. Collaudo finale: suite Core completa e modifica del margine attraverso l'interfaccia.

- Run [48636896288](https://github.com/amurru2006-byte/pivot-ios/actions/runs/48636896288): 1.238 test Core senza errori, compilazione iOS, percorso calendario con impostazione del margine passato. Il primo avvio della prova previsione si è bloccato sulla chiusura dell'app dopo il test precedente; la prova previsione ha poi passato dentro il recupero del runner, ma il job nel complesso è rimasto rosso. Il collaudo finale isola i due lanci sullo stesso codice applicativo, con riavvio del simulatore tra loro e senza deroga alle asserzioni.
