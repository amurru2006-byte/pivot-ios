# Blocco 2 Palestra — sessioni, serie e tempi

Base congelata: `134f907b505831df5585422d9d51ada99af53c15`, collaudo #13. Nessun aggiornamento privato o pubblico in questa fase. Niente version bump, merge o release. Ambito: mandato §6, §8–13 e §16, con privacy e collaudo trasversali. Tutte le fixture sono sintetiche.

1. **Nucleo temporale locale.** Modellare le due finestre senza inventare l'inizio della serie, con pesi iniziali ed esclusioni. Prima tranche: calcolo puro e test, non ancora collegati all'app.
2. **Sessione e persistenza.** Collegare un registro di interruzioni, pausa della seduta e ripresa, separati dal timer di recupero. Salvare ora effettiva e ora di registrazione separatamente nel retroattivo, senza orologi fittizi. Chiusura, ripresa, abbandono e nuova sessione espliciti; preservare serie già registrate e compatibilità di backup.
3. **Serie e round.** Prescrizione e prestazione distinte; campi adattivi, RIR opzionale (mancante non equivale a centrato), conversione soltanto per RPE compatibile. Heavy + Slow Drop conserva ordine e dati delle singole componenti, con conferma finale e recupero dopo il round, salvo diversa prescrizione. Le informazioni avanzate vanno nel menu.
4. **Timer e apprendimento.** Riutilizzare TrainingCompletion, TrainingRecovery, TrainingEffortTiming e Runtime/Live Activity. Distinguere modifica esplicita, reset, pausa del timer, ritardo e stop del suono; l'anticipo non sposta la scadenza nominale. Separare transizioni e round, conservare timestamp e misure escluse, apprendere da campioni comparabili con stima robusta e confidenza dichiarata.
5. **Collaudo.** Compatibilità e round-trip di storico/backup, test Core e UI su sessione aperta, riavvio, ritardi, interruzioni, registrazione retroattiva, campi per lato e durata, sequenze da prescrizione, tastiera e timer. Verificare su iPhone reale gli aspetti di notifiche/Dynamic Island che il simulatore non copre. Nessun dato di sessione inviato fuori dal dispositivo.

Previsioni/calendario, Coach, sonno e PDF restano nei blocchi successivi. Non aggiungere servizi o dipendenze in rete.
