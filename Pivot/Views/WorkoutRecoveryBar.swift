import SwiftUI
import UIKit

/// The timer consumes the bottom inset, directly above the system keyboard.
/// The dismissal button extends above it without a hit-testing backdrop.
struct WorkoutKeyboardDock<Content: View>: View {
    let showDone: Bool
    @ViewBuilder var content: Content
    private let doneHeight: CGFloat = 44

    var body: some View {
        VStack(spacing: 0) {
            if showDone {
                HStack(spacing: 0) {
                    Spacer(minLength: 0).allowsHitTesting(false)
                    Button {
                        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                    } label: {
                        Text("Fine").font(.body.weight(.semibold))
                            .frame(minWidth: 56, minHeight: doneHeight)
                            .foregroundStyle(PivotTheme.accent)
                            .background(PivotTheme.surface, in: RoundedRectangle(cornerRadius: 12))
                            .contentShape(Rectangle())
                    }.buttonStyle(.plain)
                        .accessibilityIdentifier("pivot-keyboard-done")
                }.padding(.trailing, 16)
            }
            content
        }.padding(.top, showDone ? -doneHeight : 0)
    }

    static func keyboardIsDocked(_ notification: Notification) -> Bool {
        guard let frame = notification.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect,
              let window = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
                .filter({ $0.activationState == .foregroundActive })
                .flatMap(\.windows).first(where: \.isKeyWindow) else { return false }
        let local = window.convert(frame, from: window.screen.coordinateSpace)
        let overlap = window.bounds.intersection(local)
        return !overlap.isNull && overlap.height > 1 && overlap.width >= window.bounds.width * 0.75
    }
}

/// Inserted into the safe area, not the scrolling list: even the final exercise
/// has the same reachable controls, and the last rows remain unobscured.
struct WorkoutRecoveryBar: View {
    @ObservedObject private var audio = WorkoutRestAlarmService.shared
    let session: TrainingSession
    let next: TrainingWorkoutContext.Selection?
    let pause: () -> Void
    let reset: () -> Void
    var adjust: (Int) -> Void = { _ in }
    let advance: () -> Void
    @State private var minimized = false
    @State private var audioSettings = false
    @State private var editingRest = false
    @State private var requestedSeconds: Int?
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if minimized {
                HStack(spacing: 12) {
                    if let rest = session.rest {
                        TimelineView(.periodic(from: Date(), by: 1)) { context in
                            restClock(rest, at: context.date)
                                .font(.title3.bold()).monospacedDigit().accessibilityIdentifier("workout-rest-countdown")
                        }
                    } else if let window = session.effortWindow {
                        TimelineView(.periodic(from: Date(), by: 1)) { context in
                            effortClock(window, at: context.date)
                        }
                    }
                    Text(next?.exercise.name ?? (session.rest == nil ? "Serie registrate" : "Ultimo recupero"))
                        .font(.subheadline.weight(.semibold)).lineLimit(1)
                    Spacer(minLength: 0)
                    audioControl
                    control("chevron.up", label: "Espandi controlli allenamento", id: "workout-rest-expand", action: { setMinimized(false) })
                }.frame(maxWidth: .infinity, minHeight: 44)
            } else {
                expandedControls
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
        .frame(maxWidth: 680)
        .frame(maxWidth: .infinity)
        .foregroundStyle(PivotTheme.accent)
        .background(PivotTheme.surface)
        .overlay(alignment: .top) { Divider() }
        .accessibilityElement(children: .contain).accessibilityIdentifier("workout-recovery-bar")
        .sheet(isPresented: $audioSettings) { NavigationStack { WorkoutRestAudioSettingsView() } }
        .sheet(isPresented: $editingRest) {
            NavigationStack {
                Form {
                    IntegerField(title: "Secondi rimanenti", value: $requestedSeconds)
                    Text("Modifica soltanto questo timer. Il recupero effettivo conserva l'istante iniziale originale.").font(.caption)
                    Button("Applica al timer") {
                        guard let seconds = requestedSeconds, (0...3600).contains(seconds), let rest = session.rest else { return }
                        adjust(seconds - rest.remaining(at: Date())); editingRest = false
                    }.disabled(requestedSeconds.map { !(0...3600).contains($0) } ?? true)
                }.navigationTitle("Modifica recupero")
                    .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Annulla") { editingRest = false } } }
            }.presentationDetents([.medium])
        }
        .simultaneousGesture(DragGesture(minimumDistance: 24).onEnded { value in
            guard abs(value.translation.height) > abs(value.translation.width) else { return }
            if value.translation.height > 24 { setMinimized(true) }
            else if value.translation.height < -24 { setMinimized(false) }
        })
    }
    private var expandedControls: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let rest = session.rest {
                TimelineView(.periodic(from: Date(), by: 1)) { context in
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(rest.deadline == nil ? "Recupero in pausa" : rest.remaining(at: context.date) == 0 ? "Preparazione e serie" : "Recupero")
                                .font(.caption.weight(.semibold)).foregroundStyle(PivotTheme.muted)
                            restClock(rest, at: context.date)
                                .font(.system(.title, design: .rounded, weight: .bold)).monospacedDigit()
                                .accessibilityIdentifier("workout-rest-countdown")
                        }
                        Spacer(minLength: 0)
                        control(rest.deadline == nil ? "play.fill" : "pause.fill", label: rest.deadline == nil ? "Riprendi recupero" : "Pausa recupero", id: "workout-rest-pause", action: pause)
                        control("arrow.counterclockwise", label: "Reset recupero", id: "workout-rest-reset", action: reset)
                        control("chevron.down", label: "Riduci barra recupero", id: "workout-rest-collapse", action: { setMinimized(true) })
                    }
                }
                if let origin = TrainingWorkoutContext.restOrigin(in: session) {
                    Text(origin.exercise.name).font(.subheadline.weight(.semibold)).lineLimit(1)
                        .accessibilityIdentifier("workout-rest-exercise")
                }
                HStack {
                    Button("−30 s") { adjust(-30) }.frame(minHeight: 44)
                    Button("+30 s") { adjust(30) }.frame(minHeight: 44)
                    Button("Modifica timer") { requestedSeconds = session.rest?.remaining(at: Date()); editingRest = true }.frame(minHeight: 44)
                }.buttonStyle(.borderless).font(.caption.weight(.semibold))
            }
            if session.rest == nil, let window = session.effortWindow {
                TimelineView(.periodic(from: Date(), by: 1)) { context in
                    effortClock(window, at: context.date)
                }
            }
            HStack(spacing: 8) {
                Button(action: advance) {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(next.map { session.rest == nil ? $0.exercise.name : "Prossima · " + $0.exercise.name } ?? (session.rest == nil ? "Serie registrate" : "Chiudi recupero"))
                                .font(.subheadline.weight(.semibold)).lineLimit(1)
                            Text(next?.prescription ?? (session.rest == nil ? "Puoi terminare l’allenamento" : "Conserva il tempo effettivo"))
                                .font(.caption).foregroundStyle(PivotTheme.muted).lineLimit(1)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "arrow.right").font(.headline).accessibilityHidden(true)
                    }
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityIdentifier("workout-next-set")
                .disabled(next == nil && session.rest == nil)
                audioControl
                if session.rest == nil {
                    control("chevron.down", label: "Riduci controlli allenamento", id: "workout-rest-collapse", action: { setMinimized(true) })
                }
            }
        }
    }
    @ViewBuilder private func restClock(_ rest: TrainingRest, at now: Date) -> some View {
        if rest.deadline == nil || rest.remaining(at: now) > 0 {
            Text(TrainingEffortTiming.clock(rest.remaining(at: now)))
        } else if let window = session.effortWindow, window.lateSeconds(at: now) > 0 {
            Text("+" + TrainingEffortTiming.clock(window.lateSeconds(at: now)))
                .foregroundStyle(.red).accessibilityLabel("Ritardo stimato")
        } else if let window = session.effortWindow {
            effortClock(window, at: now)
        } else { Text("Recupero terminato").font(.subheadline) }
    }
    @ViewBuilder private func effortClock(_ window: TrainingEffortWindow, at now: Date) -> some View {
        if window.lateSeconds(at: now) > 0 {
            Text("Ritardo stimato +" + TrainingEffortTiming.clock(window.lateSeconds(at: now)))
                .foregroundStyle(.red).monospacedDigit().accessibilityIdentifier("workout-effort-delay")
        } else if now < window.readyAt {
            Text("Recupero nominale · " + TrainingEffortTiming.clock(Int(ceil(window.readyAt.timeIntervalSince(now)))))
                .font(.subheadline).monospacedDigit()
                .accessibilityIdentifier("workout-nominal-countdown")
        } else {
            Text("Preparazione, serie e registrazione · " + TrainingEffortTiming.clock(Int(ceil(window.lateAt.timeIntervalSince(now)))))
                .font(.subheadline).monospacedDigit()
                .accessibilityIdentifier("workout-estimated-effort")
        }
    }
    private var audioControl: some View {
        let sounding = audio.alerting.contains(WorkoutRestAlarm.id(sessionID: session.id))
        return control(sounding ? "speaker.slash.fill" : "speaker.wave.2.fill",
                       label: sounding ? "Ferma allarme recupero" : "Impostazioni audio recupero",
                       id: "workout-rest-audio", action: {
            if sounding { Task { await audio.stop(sessionID: session.id) } }
            else { audioSettings = true }
        })
    }
    private func setMinimized(_ value: Bool) { withAnimation(.easeInOut(duration: 0.18)) { minimized = value } }
    private func control(_ icon: String, label: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.title3.weight(.semibold))
                .frame(width: 48, height: 48)
                .background(PivotTheme.raised, in: RoundedRectangle(cornerRadius: 12))
        }.buttonStyle(.plain).accessibilityLabel(label).accessibilityIdentifier(id)
    }
}
