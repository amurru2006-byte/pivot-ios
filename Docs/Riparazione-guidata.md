# Riparazione guidata

Il percorso di collaudo (solo DEBUG) si trova in **Impostazioni → Riparazione guidata**.
L’unica correzione supportata annulla un anticipo registrato per errore. L’invio di un
backup completo in chat non fa parte del flusso. Il backup cifrato di emergenza
resta privato e separato.

## Ricetta v1

Copiare soltanto il contenuto della riga, senza marcatori Markdown:

```text
PIVOT-REPAIR/1 cancel-mistaken-advance
```

La grammatica è una riga di massimo 96 byte, con un unico spazio fra versione e
operazione; è ammesso un solo terminatore LF o CRLF finale. L’unica operazione
riconosciuta è `cancel-mistaken-advance`. Non esistono campi di dati, ID,
importi, URL, comandi, script, sostituzioni o operazioni in sequenza. Non
incollare password o dati personali. L’input della schermata non viene salvato,
registrato nei log o inviato in rete.

## Uso locale

1. Incollare la ricetta e toccare **Verifica ricetta** oppure **Fine** sulla
   tastiera. La ricetta non sceglie persone, lezioni, importi o ricevute.
2. Scegliere dentro Pivot un singolo anticipo realmente mai ricevuto. Un rimborso
   reale non è una correzione di registrazione.
3. Controllare l'anticipo, l'incassato e il credito prima/dopo, e le lezioni
   eventualmente interessate. **Annulla anteprima** non modifica dati.
4. **Conferma correzione** ripete la transazione Entrate sui dati attuali e
   conserva la traccia locale. Se il registro è cambiato, non modifica nulla e
   serve una nuova anteprima. I risultati della convalida su copia non
   sostituiscono il database.

Non c’è un undo automatico: prima di una correzione incerta, conservare il backup
cifrato in **Impostazioni → Backup e privacy** e verificare la selezione. Il
ripristino integrale resta una funzione separata; può sostituire le modifiche
successive al backup e non va usato automaticamente per una singola correzione.
Il formato e il ricalcolo si verificano solo con dati sintetici. Nessun dato del
registro è esportato, non c’è un comando generico e la schermata resta DEBUG.
