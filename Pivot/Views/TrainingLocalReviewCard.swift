import SwiftUI

/// Only presented from the workout screen; no Coach transport or provider.
struct TrainingLocalReviewCard: View {
    let review: TrainingLocalReview
    let sleep: TrainingSleepContext?
    @State private var question: TrainingLocalReview.LocalQuestion?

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
            if review.isRetroactive {
                Text("Seduta inserita a posteriori: risultati conservati, esclusa dal confronto delle tendenze.").font(.caption)
            }
            if review.hasInterruption {
                Text("Sono state dichiarate interruzioni. Non sono tempo di esercizio.")
                    .font(.caption)
            }
            Text(review.targets.quantitySummary).font(.caption)
                .accessibilityIdentifier("workout-local-target-quantity")
            if let effort = review.targets.effortSummary {
                Text(effort).font(.caption).accessibilityIdentifier("workout-local-target-rir")
            }
            if !review.targets.quantity.isEmpty {
                Text("Solo serie semplici con target esplicito; non include il confronto dei carichi.")
                    .font(.caption).foregroundStyle(PivotTheme.muted)
            }
            Text(review.timing.summary).font(.caption)
                .accessibilityIdentifier("workout-local-timing")
            if !review.timing.samples.isEmpty {
                Text("L’intervallo include recupero, preparazione, esecuzione e registrazione. Non misura il recupero effettivo.")
                    .font(.caption).foregroundStyle(PivotTheme.muted)
            }
            if review.timing.excluded > 0 {
                Text("Timing non confrontabile: \(review.timing.excluded) campioni esclusi.").font(.caption)
            }
            if let sleep {
                Text("Sonno della notte precedente: \(sleep.sleepSeconds / 3600) h \((sleep.sleepSeconds % 3600) / 60) min.")
                    .font(.caption).accessibilityIdentifier("workout-local-sleep")
                Text("Origine: Salute (\(sleep.sources.joined(separator: ", "))). Letto il \(DisplayDate.label(sleep.readAt, format: "d MMM HH:mm")); fotografia all’avvio, non aggiornata dopo.")
                    .font(.caption)
                if let interruption = sleep.interruptionSeconds {
                    Text("Interruzioni registrate: \(interruption / 60) min.").font(.caption)
                }
                Text("È un contesto, non una causa dimostrata della prestazione.").font(.caption)
            } else {
                Text("Contesto sonno non disponibile per questa seduta.").font(.caption)
                    .accessibilityIdentifier("workout-local-sleep-unavailable")
            }
            if review.repComparisons.isEmpty {
                Text("Nessun confronto a pari carico e variante per questa seduta.")
                    .font(.caption)
            } else {
                DisclosureGroup("Confronti e tendenze") {
                    ForEach(review.repComparisons) { row in
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(row.name): \(row.currentReps) ripetizioni contro \(row.previousReps) in \(row.setsCompared) serie confrontabili.")
                            Text(trendLabel(row) + " · \(row.observations.count) sedute incluse, fino a 6 settimane.")
                                .foregroundStyle(PivotTheme.muted)
                        }.font(.caption)
                    }
                }
                Text("A pari carico, variante e prescrizione. Le differenze non dimostrano fatica o recupero.")
                    .font(.caption).foregroundStyle(PivotTheme.muted)
            }
            Text("Coach locale · solo su questo dispositivo").font(.caption.weight(.semibold))
            ForEach(TrainingLocalReview.LocalQuestion.allCases) { item in
                Button(item.title) { question = item }
                    .buttonStyle(PivotSecondaryButton())
                    .accessibilityIdentifier("workout-local-question-\(item.rawValue)")
            }
            if let question {
                Text(review.answer(question)).font(.caption)
                    .accessibilityIdentifier("workout-local-answer")
            }
        }
    }

    private func trendLabel(_ row: TrainingLocalReview.RepComparison) -> String {
        switch row.trend {
        case .insufficient: "Tendenza non valutabile"
        case .rising: "Ripetizioni in aumento"
        case .falling: "Ripetizioni in calo"
        case .stable: "Ripetizioni stabili"
        case .variable: "Andamento variabile"
        }
    }
}
