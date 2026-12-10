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

- [Ultimo collaudo cumulativo](https://github.com/amurru2006-byte/pivot-ios/actions/runs/48382825376): 1.226 test Core, compilazione, 8/9 UI. La nona prova si era fermata prima della seduta su Home. Il successivo [collaudo mirato](https://github.com/amurru2006-byte/pivot-ios/actions/runs/48400503126) ha superato quel percorso e 1.227 test Core, incluso il ripristino cifrato sintetico di una seduta sospesa, una retroattiva e una chiusa senza completarla; password errata rifiutata. Nessun cambio al codice dell’app fra queste prove.

- [Collaudo cumulativo del 9 dicembre](https://github.com/amurru2006-byte/pivot-ios/actions/runs/48411918197): 1.227 Core, compilazione, 8/9 UI. Anche la chiusura senza perdita è passata. Il test campi adattivi ha attivato il corpo libero, ma dopo il tocco l’interruttore dell’isometria risultava ancora spento; lo screenshot lo mostra visibile. Non è confermata la causa. Si ripete quel percorso con il tocco esplicito sul controllo e l’attesa del valore, senza modifiche al codice applicativo.

### Verifiche ancora aperte

1. I nove percorsi risultano superati su due run dello stesso codice applicativo: 8/9 nello stesso collaudo, più [campi adattivi nella ripetizione mirata](https://github.com/amurru2006-byte/pivot-ios/actions/runs/48428070579). In quest’ultima i log confermano 1.227 Core, compilazione, isometria e zavorra; la run risulta rossa per il timeout del caricamento dell’artefatto. Nessun artefatto del test mirato disponibile; non è un 9/9 in una sola run.
2. Su iPhone, usando una build privata solo se autorizzata: aprire una seduta sintetica, registrare una serie, bloccare e riaprire lo schermo. Controllare Live Activity e Dynamic Island, avanzamento prima della scadenza nominale, stop del suono senza alterare la misurazione, sospensione e chiusura senza allarmi residui.
3. Nella stessa build, separatamente e con soli dati sintetici, esportare un backup cifrato. Verificare che una password errata non sostituisca i dati, poi ripristinare con quella corretta e riaprire l’app. Controllare carichi, reps, sessione sospesa e retroattiva, note, prescrizione originale e assenza di timer inventati. Il test Core prova il formato, non l’intera interazione con Files e Keychain.
4. Le indicazioni esplicite di recupero interno possono comparire come note di componente; non sono convertite in un countdown interno automatico. I recuperi nominali di riga non avviano un timer prima della conferma del round.

Nessun pacchetto da installare; questi risultati non autorizzano merge o distribuzione.

Previsioni/calendario, Coach, sonno e PDF restano nei blocchi successivi. Non aggiungere servizi o dipendenze in rete.
