import SwiftUI
import WidgetKit

/// Shared with visual QA. Adapt to rest/work instead of fitting every control
/// into tiny buttons; the default layout stays below the 160-point system cap.
struct WorkoutLiveView: View {
    let sessionID: String
    let state: WorkoutAttributes.ContentState
    var isStale: Bool = false
    var body: some View {
        // Keep evaluating phase boundaries after the finite transition dates.
        // A rounded/deferred last explicit tick must not freeze the pre-delay
        // branch. The system still controls Live Activity rendering cadence;
        // native timer text counts seconds without application background work.
        TimelineView(.periodic(from: Date(timeIntervalSince1970: 0), by: 1)) { clock in
            content(at: clock.date)
        }
    }
    private func content(at now: Date) -> some View {
        let resting = state.pausedSeconds != nil || (state.deadline.map { $0 > now && !isStale } ?? false)
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(resting ? "Recupero · " + (state.restExercise ?? state.exercise) : state.isDone ? "Serie registrate" : state.exercise)
                        .font(.system(size: 20, weight: .semibold)).lineLimit(1)
                    Text(resting ? (state.isDone ? "Ultimo recupero" : "Prossima · " + state.exercise) : state.status.isEmpty ? prescription : state.status)
                        .font(.system(size: 14, weight: .medium)).foregroundStyle(.white.opacity(0.8)).lineLimit(1)
                }
                Spacer(minLength: 0)
                if !resting && !state.isDone, let late = state.lateAt, now >= late {
                    // Keep the new clock inside the existing 44pt header. A
                    // separate row would exceed the Lock Screen height for
                    // weighted bilateral holds; all controls stay 44pt.
                    VStack(spacing: 2) {
                        Text("Ritardo stimato").font(.system(size: 9, weight: .semibold))
                        HStack(spacing: 2) {
                            Text("+")
                            Text(timerInterval: late...late.addingTimeInterval(172800), countsDown: false, showsHours: false)
                                .monospacedDigit().frame(width: 65)
                        }.font(.system(size: 13, weight: .bold))
                    }.frame(width: 78).foregroundStyle(.red)
                        .accessibilityElement(children: .combine).accessibilityIdentifier("live-effort-delay")
                }
                if !resting && !state.isDone { action("checkmark", label: state.roundNumber == nil ? "Conferma serie" : "Completa round", value: "done") }
            }.frame(minHeight: 44)
            if resting {
                HStack(spacing: 6) {
                    if let end = state.deadline {
                        Text(timerInterval: now...max(now, end), countsDown: true, showsHours: false)
                            .font(.system(size: 30, weight: .bold, design: .rounded)).monospacedDigit()
                            .foregroundStyle(.yellow).frame(maxWidth: .infinity, alignment: .leading)
                    } else {
                        Text(duration(state.pausedSeconds ?? 0))
                            .font(.system(size: 30, weight: .bold, design: .rounded)).monospacedDigit()
                            .foregroundStyle(.yellow).frame(maxWidth: .infinity, alignment: .leading)
                    }
                    action(state.deadline == nil ? "play.fill" : "pause.fill", label: state.deadline == nil ? "Riprendi recupero" : "Pausa recupero", value: "pause")
                    action("arrow.counterclockwise", label: "Reset recupero", value: "reset")
                    action("forward.end.fill", label: state.isDone ? "Chiudi recupero" : "Inizia prossima serie", value: "next")
                }.frame(height: 44)
                if state.isDone {
                    Text("Poi termina l’allenamento nell’app").font(.system(size: 14, weight: .medium)).lineLimit(1)
                } else {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(nextValues).font(.system(size: 16, weight: .semibold)).monospacedDigit()
                            .lineLimit(1).minimumScaleFactor(0.85).accessibilityIdentifier("live-rest-next-values")
                        Text((state.deadline == nil ? "In pausa · " : "") + prescription)
                            .font(.system(size: 12, weight: .medium)).foregroundStyle(.white.opacity(0.8)).lineLimit(1)
                            .accessibilityIdentifier("live-rest-next-prescription")
                    }
                }
            } else if !state.isDone {
                HStack(spacing: 8) {
                    // Bilateral holds: adjust the two sides. Optional weight
                    // stays readable below and can be edited in the app.
                    if let round = state.roundNumber {
                        Text("Heavy + Slow Drop · Round \(round) · completa i dati nell’app").font(.caption)
                    } else if state.isometric && state.separateSides {
                        metric("Sinistra", value: state.left.map { "\($0) s" } ?? "— s", minus: "left-", plus: "left+")
                        metric("Destra", value: state.right.map { "\($0) s" } ?? "— s", minus: "right-", plus: "right+")
                    } else {
                        if !state.isometric || state.weighted {
                            metric(state.isometric ? "Zavorra" : "Carico", value: state.kg.map { $0.formatted() + " kg" } ?? "— kg", minus: "kg-", plus: "kg+")
                        }
                        if state.isometric {
                            metric("Durata", value: state.seconds.map { "\($0) s" } ?? "— s", minus: "seconds-", plus: "seconds+")
                        } else { metric("Reps", value: state.reps.map(String.init) ?? "—", minus: "reps-", plus: "reps+") }
                    }
                }
                if state.isometric && state.separateSides && state.weighted {
                    Text("Zavorra \(state.kg.map { $0.formatted() + " kg" } ?? "— kg") · modifica nell’app")
                        .font(.system(size: 14, weight: .medium)).foregroundStyle(.white.opacity(0.8)).lineLimit(1)
                }
            } else {
                Text("Apri Pivot per terminare e salvare l’allenamento")
                    .font(.system(size: 14, weight: .medium)).foregroundStyle(.white.opacity(0.8)).lineLimit(1)
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 10).foregroundStyle(.white)
        .widgetURL(URL(string: "pivot://workout/\(sessionID)?set=\(state.setID)"))
    }
    private var prescription: String {
        let current = state.kind == "Warm-up" ? "Warm-up \(state.number)" : "Serie \(state.workingNumber ?? state.number)"
        if state.kind == "Warm-up" { return current }
        guard let sets = state.targetSets, let reps = state.targetReps else { return current }
        return "\(current) di \(sets) · \(reps)\(state.isometric ? "" : " reps")"
    }
    private var nextValues: String {
        let load = state.kg.map { $0.formatted() + " kg" } ?? "— kg"
        if state.isometric {
            let hold = state.separateSides
                ? "SX \(state.left.map(String.init) ?? "—") s · DX \(state.right.map(String.init) ?? "—") s"
                : (state.seconds.map { "\($0) s" } ?? state.targetReps ?? "— s")
            return state.weighted ? load + " · " + hold : hold
        }
        let reps = state.reps.flatMap { $0 > 0 ? String($0) : nil } ?? state.targetReps ?? "—"
        return load + " · " + reps + " reps"
    }
    private func duration(_ seconds: Int) -> String { String(format: "%d:%02d", seconds / 60, seconds % 60) }
    private func metric(_ title: String, value: String, minus: String, plus: String) -> some View {
        VStack(alignment: .center, spacing: 2) {
            Text(title).font(.system(size: 12, weight: .medium)).foregroundStyle(.white.opacity(0.8))
            HStack(spacing: 0) {
                action("minus", label: "Riduci \(title)", value: minus)
                Text(value).font(.system(size: 22, weight: .semibold)).monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.75).frame(maxWidth: .infinity)
                action("plus", label: "Aumenta \(title)", value: plus)
            }
        }.frame(maxWidth: .infinity)
    }
    private func action(_ icon: String, label: String, value: String) -> some View {
        Button(intent: WorkoutActionIntent(sessionID: sessionID, setID: state.setID, action: value)) {
            Image(systemName: icon).font(.system(size: 19, weight: .semibold))
                .frame(width: 44, height: 44)
                .background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
        }.buttonStyle(.plain).foregroundStyle(.mint).accessibilityLabel(label)
    }
}
