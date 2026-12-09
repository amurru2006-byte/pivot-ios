# Blocco 2 Palestra — sessioni, serie e tempi

Base congelata: `134f907b505831df5585422d9d51ada99af53c15`, collaudo #13. Nessun aggiornamento privato o pubblico in questa fase. Niente version bump, merge o release. Ambito: mandato §6, §8–13 e §16, con privacy e collaudo trasversali. Tutte le fixture sono sintetiche.

1. **Nucleo temporale locale.** Modellare le due finestre senza inventare l'inizio della serie, con pesi iniziali ed esclusioni. Il calcolo puro è collegato a conferma, recupero e Runtime.
2. **Sessione e persistenza.** Collegare un registro di interruzioni, pausa della seduta e ripresa, separati dal timer di recupero. Salvare ora effettiva e ora di registrazione separatamente nel retroattivo, senza orologi fittizi. Chiusura, ripresa, abbandono e nuova sessione espliciti; preservare serie già registrate e compatibilità di backup.
3. **Serie e round.** Prescrizione e prestazione distinte; campi adattivi, RIR opzionale (mancante non equivale a centrato), conversione soltanto per RPE compatibile. Heavy + Slow Drop conserva ordine e dati delle singole componenti, con conferma finale e recupero dopo il round, salvo diversa prescrizione. Le informazioni avanzate vanno nel menu.
4. **Timer e apprendimento.** Riutilizzare TrainingCompletion, TrainingRecovery, TrainingEffortTiming e Runtime/Live Activity. Distinguere modifica esplicita, reset, pausa del timer, ritardo e stop del suono; l'anticipo non sposta la scadenza nominale. Separare transizioni e round, conservare timestamp e misure escluse, apprendere da campioni comparabili con stima robusta e confidenza dichiarata.
5. **Collaudo.** Compatibilità e round-trip di storico/backup, test Core e UI su sessione aperta, riavvio, ritardi, interruzioni, registrazione retroattiva, campi per lato e durata, sequenze da prescrizione, tastiera e timer. Verificare su iPhone reale gli aspetti di notifiche/Dynamic Island che il simulatore non copre. Nessun dato di sessione inviato fuori dal dispositivo.

## Stato verificato al 9 dicembre 2026

- [29 test Core e build iPhone senza firma](https://github.com/amurru2006-byte/pivot-ios/actions/runs/48304164462), inclusi campioni temporali, sospensione, recupero, RIR, round e registrazioni retroattive.
- [Tastiera, scadenza nominale, ritardo e sospensione](https://github.com/amurru2006-byte/pivot-ios/actions/runs/48249919285): due percorsi iPhone simulato superati.
- [Chiusura della seduta senza perdere serie](https://github.com/amurru2006-byte/pivot-ios/actions/runs/48268092004): carico e reps riaperti dallo storico; timer chiuso e nuovo allenamento avviato.
- [Registrazione retroattiva di una seduta](https://github.com/amurru2006-byte/pivot-ios/actions/runs/48309458910): Fine, salvataggio, storico, assenza di timer. La fixture precompila date sintetiche; non è un test del selettore date né dell’aggiunta retroattiva di una sola serie dall’interfaccia.
- [Heavy + Slow Drop](https://github.com/amurru2006-byte/pivot-ios/actions/runs/48315234815): quattro componenti registrate con una conferma, recupero solo alla fine. Non vengono inferite pause interne da recuperi nominali presenti nelle singole componenti.
- [Campi adattivi e RIR](https://github.com/amurru2006-byte/pivot-ios/actions/runs/48320843636): corpo libero, isometria con/senza zavorra e registrazione senza RIR effettivo.

- [Conflitto tra giornate](https://github.com/amurru2006-byte/pivot-ios/actions/runs/48345930612): la seconda non parte finché la prima, anche sospesa, non viene chiusa.

- [Aggiunta di una serie allo storico](https://github.com/amurru2006-byte/pivot-ios/actions/runs/48352183239): seconda serie nella stessa seduta chiusa, prima serie intatta, nessun timer.

Ancora da verificare: collaudo cumulativo, Live Activity/AlarmKit/Dynamic Island su dispositivo fisico e prova end-to-end di backup cifrato. Nessun pacchetto da installare; questi risultati non autorizzano merge o distribuzione.

Previsioni/calendario, Coach, sonno e PDF restano nei blocchi successivi. Non aggiungere servizi o dipendenze in rete.
