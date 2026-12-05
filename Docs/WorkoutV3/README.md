# Pivot Workout V3: guide tecniche offline

Specifiche del ramo guide. La 0.8.17 già distribuita non riconosce V3.
L'esempio verifica il formato e l'estrazione indipendente del payload; il suo
collaudo dentro l'app va fatto sulla build del ramo guide.

## File da importare

Importare [example.pdf](example.pdf) dalla stessa schermata Palestra usata per
le schede. Il PDF contiene una scheda con uno squat, una guida, un PNG e una GIF
a due fotogrammi. Le illustrazioni sono schemi originali sintetici, non foto
di un atleta. La scheda non è un programma personale.

[example.json](example.json) è il JSON UTF-8 prima della codifica.
[example-payload.txt](example-payload.txt) è il blocco testuale già pronto.
[generate_example.py](generate_example.py) rigenera tutti e tre i file con Pillow
e ReportLab. Un produttore di PDF deve conservare il blocco come **testo
selezionabile**, in quest'ordine, una volta per PDF:

```text
PIVOT-WORKOUT-V3
BASE64_DEL_JSON_UTF8
END-PIVOT-WORKOUT
```

Spezzare il Base64, ad esempio in righe di 100 caratteri: il lettore ignora lo
spazio bianco interno. Non usare il prefisso `data:...`, non fornire il blocco
come screenshot e non usare URL per i media. Foto o diagrammi disegnati sulle
pagine leggibili del PDF non diventano automaticamente media della guida.
Non includere contemporaneamente blocchi V1/V2 e V3.

L'oggetto radice contiene `formatVersion: 3`, `program` e, facoltativamente,
`guideChanges`. `program` è il JSON [Workout V2](../WorkoutV2/README.md) non
modificato: la sua `formatVersion` interna è **2**. Non inserire guide,
riferimenti o byte delle immagini dentro alle prescrizioni. Per le schede senza
guide si possono ancora produrre direttamente V1 e V2.

## Esercizi e varianti

`guideChanges.guides` è una lista di record. Ogni record ha `key` con
`exerciseID`: copiare **esattamente** l'identificativo canonico esistente. Per
un esercizio nel programma è `exerciseID` se presente, altrimenti `id`.
Esempio: nella scheda allegata il movimento ha `exerciseID: "barbell_squat"`
e `id: "squat"`, quindi la guida usa `barbell_squat`. Non inventare un
secondo ID per il fermo, non rinominare lo storico e non inferire gli ID dal
nome visualizzato.

Una chiave senza `variant` indica la guida generale. Per una variante usare
uno o più selettori tra `paused` (booleano), `pausePosition`, `barPosition`,
`laterality`, `grip`, `stance` (stringhe). I selettori presenti devono
corrispondere alla variante effettiva nella scheda; i valori vanno copiati
dal movimento, non tradotti. Per esempio, con
`movementPausePosition: "al petto"`, usare
`"variant": {"pausePosition": "al petto"}`. Un valore di `pausePosition`
implica `paused: true`. La guida della variante più specifica prevale sulla
generale; due regole di pari specificità che possono valere insieme sono
rifiutate. Ogni guida deve trovare un movimento corrispondente.

| Campo facoltativo | Tipo |
|---|---|
| `objective`, `startingPosition`, `muscularSensations`, `jointSensations` | stringa non vuota, massimo 4.000 caratteri |
| `steps`, `commonErrors` | lista ordinata, massimo 24 stringhe fino a 1.200 caratteri ciascuna |
| `media` | lista ordinata di massimo 12 riferimenti distinti: `{"assetID": "<sha256>", "caption": "Didascalia"}` |

Non c'è un singolo campo guida obbligatorio oltre alla chiave, ma un record
deve contenere almeno un elemento consultabile. Omettere i campi non usati.
La didascalia è testo non vuoto di massimo 500 caratteri. Non inserire coach
notes o promemoria personali in questi campi.

## Byte incorporati

In `guideChanges.assets`, ogni risorsa è un oggetto con tre campi:

- `id`: SHA-256 esadecimale minuscolo dei **byte originali** del file.
- `kind`: esattamente `png`, `jpeg` o `gif`.
- `bytes`: Base64 dei byte del file, senza prefissi.

Un solo oggetto per hash, anche se il media compare in più guide, giorni o
settimane. Elencare solo risorse referenziate. Un PDF V3 autonomo deve
includere ogni media a cui si riferisce. Non usare immagini di movimenti
diversi, né materiale di cui non si dispone dei diritti.
PNG/JPEG: massimo 512 KiB e 1.600 px per lato; GIF animate: massimo 1 MiB,
720 px per lato e 2–48 fotogrammi. Limite cumulativo per risorsa: 12 milioni
di pixel decodificati. Massimo 2 MiB di media, 64 risorse e 256 modifiche
guida per importazione; massimo 8 MiB di testo estratto e 6 MiB di Base64
esterno. L'estensione, la dimensione, la decodifica e l'hash non sono
intercambiabili: vengono verificati separatamente.

## Patch delle guide

Usare un PDF con il blocco testuale seguente nella schermata di importazione
patch. Il JSON interno ha solo `formatVersion: 1` e `changes`.

```text
PIVOT-GUIDES-PATCH-V1
BASE64_DEL_JSON_UTF8
END-PIVOT-GUIDES-PATCH
```

`changes.guides` contiene le guide nuove o sostitutive (anche lista vuota
per sole rimozioni). Ogni record sostituisce **l'intera guida per quella
chiave**: ripetere i campi da conservare. `changes.assets` contiene i nuovi
file referenziati, senza ricopiare i byte di file con lo stesso hash già
presenti. `changes.remove`, facoltativo, è una lista di chiavi di guide
esistenti da rimuovere; non comparire con la stessa chiave in `guides`.
Non mescolare patch delle guide e patch delle prescrizioni nello stesso
blocco. L'app non deve modificare programma, storico, serie o promemoria
per applicare una patch delle guide.

Esempio minimo di sostituzione di una guida già nota, senza media:

```json
{
  "formatVersion": 1,
  "changes": {
    "guides": [{
      "key": {"exerciseID": "barbell_squat"},
      "startingPosition": "Prima della serie stabilizza l'appoggio di entrambi i piedi."
    }]
  }
}
```

Per sostituire solo quel testo e tenere i media, ripetere la lista `media`
con gli stessi hash. Non includere nuovamente i byte nella patch.

## Controllo dell'esempio

Verificato indipendentemente: dal testo selezionabile del PDF si estrae lo
stesso JSON di `example.json`; entrambi gli SHA-256 coincidono con i byte
ricostruiti, Pillow decodifica il PNG e i due fotogrammi della GIF.
Questo non è un collaudo di import, riproduzione, ripristino o timer su iOS.
