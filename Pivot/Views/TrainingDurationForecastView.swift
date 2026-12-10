import SwiftUI

struct TrainingDurationForecastView: View {
    @EnvironmentObject private var store: PivotStore
    let session: TrainingSession
    let event: CalendarItem?
    @State private var estimate: TrainingDurationForecast.Estimate?
    @State private var quality = TrainingPredictionQuality.make([])
    @State private var workloadRevision = UUID()
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let estimate {
                Label("Durata prevista · \(estimate.minutes) min", systemImage: "clock")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(PivotTheme.accent)
                    .accessibilityIdentifier("training-duration-prediction")
                Text("Fascia stimata \(estimate.lowerMinutes)–\(estimate.upperMinutes) min · \(estimate.stepsUsingHistory) di \(estimate.stepCount) gruppi con storico")
                    .font(.caption).foregroundStyle(PivotTheme.muted).accessibilityIdentifier("training-duration-band")
                DisclosureGroup("Dettagli della stima") {
                    Text("Preparazione, esecuzione e registrazione fanno parte della stima. Il tragitto non è incluso.")
                    if estimate.stepsUsingHistory == 0 { Text("Stima prudente: nessun gruppo ha ancora abbastanza campioni confrontabili.") }
                    if let error = quality.meanAbsoluteErrorMinutes {
                        Text("\(quality.evaluatedCount) riscontri · errore medio \(Int(ceil(error))) min")
                            .accessibilityIdentifier("training-duration-quality")
                    } else { Text("Il confronto previsto/reale inizierà con le prossime sedute.") }
                }.font(.caption).foregroundStyle(PivotTheme.muted)
            } else {
                Label("Durata da conoscere", systemImage: "clock.badge.questionmark").font(.subheadline)
                Text("La giornata non contiene ancora esercizi da stimare.")
                    .font(.caption).foregroundStyle(PivotTheme.muted).accessibilityIdentifier("training-duration-insufficient")
            }
        }.task(id: refreshKey) { await refresh() }
            .onChange(of: session.exercises.map(\.exercise)) { _, _ in workloadRevision = UUID() }
    }
    private var refreshKey: String {
        "\(store.data.updatedAt.timeIntervalSinceReferenceDate)|\(workloadRevision)|\(session.id)|\(session.phase?.rawValue ?? "unknown")|\(event?.start.timeIntervalSinceReferenceDate ?? 0)|\(event?.durationMinutes ?? 0)"
    }
    private func refresh() async {
        let library = store.data.training ?? TrainingLibrary(), snapshot = session
        let result = await Task.detached(priority: .userInitiated) {
            let planned = TrainingDurationForecast.planned(session: snapshot, evidence: .init(sessions: library.sessions))
            let estimate = planned.flatMap { $0.isValidForSession ? $0 : nil }
            let samples = TrainingHistory.sessions(planID: snapshot.planID, dayID: snapshot.dayID, dayName: snapshot.dayName, library: library)
            return (estimate, TrainingPredictionQuality.make(samples))
        }.value
        guard !Task.isCancelled else { return }
        estimate = result.0; quality = result.1
    }
}

struct SavedTrainingDurationView: View {
    let session: TrainingSession
    var body: some View {
        if let prediction = session.durationPrediction {
            DisclosureGroup("Previsione all’avvio · \(prediction.expectedMinutes) min") {
                if let actual = prediction.actualMinutes(for: session) {
                    Text("Durata reale \(Int(ceil(actual))) min · scarto \(Int(ceil(abs(actual - Double(prediction.expectedMinutes))))) min")
                        .accessibilityIdentifier("training-duration-feedback")
                } else if session.end != nil {
                    Text("Confronto non disponibile: verifica esclusione, orari e programmazione della seduta.")
                }
                if let lower = prediction.lowerMinutes, let upper = prediction.upperMinutes {
                    Text("\(prediction.exerciseForecast == nil ? "Fascia osservata" : "Fascia stimata") all’avvio: \(lower)–\(upper) min")
                }
                Text("La previsione originale resta conservata: non viene ricalcolata dopo l’allenamento.")
            }.font(.caption).foregroundStyle(PivotTheme.muted).accessibilityIdentifier("training-duration-saved")
        }
    }
}
