import SwiftUI

/// Only presented from the workout screen; no Coach transport or provider.
struct TrainingLocalReviewCard: View {
    let review: TrainingLocalReview

    var body: some View {
        PivotCard {
            Label("Riepilogo allenamento", systemImage: "chart.bar.xaxis")
                .font(.headline).accessibilityIdentifier("workout-local-review")
            Text("Serie registrate: \(review.completedSets) · saltate: \(review.skippedSets) · non registrate: \(review.unloggedSets)")
                .accessibilityIdentifier("workout-local-review-counts")
            Text("RIR effettivo registrato in \(review.setsWithRecordedRIR) serie. Un campo vuoto non è una misura.")
                .font(.caption)
            if review.lateOrRetroactiveSets > 0 {
                Text("Serie registrate fuori tempo: \(review.lateOrRetroactiveSets).")
                    .font(.caption)
            }
            if review.hasInterruption {
                Text("Sono state dichiarate interruzioni. Non sono tempo di esercizio.")
                    .font(.caption)
            }
            if review.repComparisons.isEmpty {
                Text("Nessun confronto a pari carico e variante per questa seduta.")
                    .font(.caption)
            } else {
                ForEach(review.repComparisons) { row in
                    Text("\(row.name): \(row.currentReps) ripetizioni contro \(row.previousReps) in \(row.setsCompared) serie confrontabili.")
                        .font(.caption)
                }
                Text("Confronto descrittivo, non una diagnosi né un cambio di scheda.")
                    .font(.caption).foregroundStyle(PivotTheme.muted)
            }
        }
    }
}
