# Riparazione guidata

La verifica ha una schermata di collaudo in **Impostazioni → Riparazione guidata**.
Non esporta dati e non consente ancora di applicare la correzione. L’invio di un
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

## Collegamento alla mutazione finanziaria

1. Integrare solo dopo il collaudo di `IncomeEdits.cancelMistakenAdvance` dal
   ramo Entrate, senza duplicare la logica o modificare lo storico per inferenza.
2. Far scegliere nell’app il singolo anticipo realmente mai ricevuto. La
   ricetta non sceglie persone, lezioni, importi o ricevute.
3. Preparare i cambiamenti su una copia locale, mostrando l’incasso annullato,
   le eventuali lezioni che tornano da saldare e il credito prima/dopo. Non
   confondere un errore di registrazione con un rimborso.
4. Richiedere conferma esplicita sullo snapshot del record e delle modifiche
   mostrate. Se nel frattempo cambia il registro, annullare, ricalcolare e
   mostrare una nuova anteprima. Convalidare il backup round-trip prima del
   salvataggio atomico; mantenere traccia locale e una via di recupero.
5. Verificare insieme con dati sintetici: rifiuto di input sconosciuti,
   annullamento della conferma, salvataggio, persistenza dopo riavvio, backup,
   ripristino e sicurezza del percorso. La versione di verifica non sostituisce
   mai l’intero stato dell’app.
