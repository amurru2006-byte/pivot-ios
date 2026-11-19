import AVFoundation
import SwiftUI
import UIKit

struct WorkoutCameraView: View {
    private enum Effort: String, CaseIterable {
        case unspecified = "Da indicare nella serie"
        case reserve = "Avevo ancora ripetizioni"
        case failure = "Ho raggiunto il cedimento"
    }
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dismiss) private var dismiss
    @State private var camera: WorkoutCamera?
    @State private var attempt: UUID?
    @State private var count = 0
    @State private var sample: WorkoutPoseTracker.Sample?
    @State private var message: String?
    @State private var review: Int?
    @State private var effort = Effort.unspecified
    @State private var lastSampleTime = 0.0
    @State private var expectedSet: TrainingSet
    @State private var expectedExercise: TrainingExercise

    let movement: WorkoutCameraExercise
    let apply: (WorkoutCameraResult, TrainingSet, TrainingExercise) -> Bool

    init(movement: WorkoutCameraExercise, set: TrainingSet, exercise: TrainingExercise,
         apply: @escaping (WorkoutCameraResult, TrainingSet, TrainingExercise) -> Bool) {
        self.movement = movement
        _expectedSet = State(initialValue: set)
        _expectedExercise = State(initialValue: exercise)
        self.apply = apply
    }

    var body: some View {
        PivotScreen {
            Text("Posiziona l’iPhone in verticale. \(movement.framing) \(movement.initialPosition)").font(.subheadline)
            Text("Una sola persona nell’inquadratura. Le immagini sono analizzate sul dispositivo e non vengono salvate.").font(.caption)
            if let camera {
                Preview(session: camera.session)
                    .aspectRatio(CGFloat(sample?.aspectRatio ?? 0.75), contentMode: .fit)
                    .frame(maxHeight: 440)
                    .background(.black)
                    .overlay { poseOverlay }
                    .accessibilityHidden(true)
                Text("\(count) ripetizioni rilevate").font(.title2.monospacedDigit())
                Text(trackingMessage).font(.subheadline)
                    .accessibilityIdentifier("workout-camera-tracking")
                Button("Termina rilevazione") { stop(showReview: true) }.buttonStyle(PivotPrimaryButton())
            } else if let review {
                Stepper("Ripetizioni da riportare: \(review)", value: Binding(
                    get: { self.review ?? 0 }, set: { self.review = $0 }
                ), in: 0...999)
                    .accessibilityIdentifier("workout-camera-review")
                Picker("Sforzo dichiarato", selection: $effort) {
                    ForEach(Effort.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                Button("Riporta nella serie") {
                    let failure: Bool? = effort == .unspecified ? nil : effort == .failure
                    let result = WorkoutCameraResult(repetitions: review, toFailure: failure)
                    if apply(result, expectedSet, expectedExercise) { dismiss() }
                    else { message = "La serie è cambiata. Riaprila prima di aggiornare le ripetizioni." }
                }.buttonStyle(PivotPrimaryButton()).disabled(review == 0)
                    .accessibilityIdentifier("workout-camera-apply")
                Button("Nuova rilevazione") { attempt = UUID() }.buttonStyle(PivotSecondaryButton())
                    .disabled(attempt != nil)
            } else {
                Button("Avvia fotocamera") { attempt = UUID() }.buttonStyle(PivotPrimaryButton())
                    .disabled(attempt != nil)
                    .accessibilityIdentifier("workout-camera-start")
            }
            if let message { Text(message).font(.caption).foregroundStyle(PivotTheme.amber) }
        }
        .navigationTitle("Conta \(movement.title)")
        .task(id: attempt) {
            if let attempt { await run(attempt) }
        }
        .onAppear { UIDevice.current.beginGeneratingDeviceOrientationNotifications() }
        .onDisappear {
            stop(showReview: false)
            UIDevice.current.endGeneratingDeviceOrientationNotifications()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active {
                stop(showReview: true)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIDevice.orientationDidChangeNotification)) { _ in
            if UIDevice.current.orientation.isLandscape || UIDevice.current.orientation == .portraitUpsideDown {
                stop(showReview: true)
                message = "Riporta l’iPhone in verticale prima di una nuova rilevazione."
            }
        }
        .task(id: camera.map(ObjectIdentifier.init)) {
            guard let capture = camera else { return }
            while !Task.isCancelled, camera === capture {
                do { try await Task.sleep(for: .seconds(1)) } catch { return }
                if ProcessInfo.processInfo.systemUptime - lastSampleTime > 0.75 {
                    capture.interruptTracking()
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: AVCaptureSession.wasInterruptedNotification)) { notification in
            if let camera, (notification.object as? AVCaptureSession) === camera.session {
                stop(showReview: true)
                message = "Fotocamera interrotta."
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: AVCaptureSession.runtimeErrorNotification)) { notification in
            if let camera, (notification.object as? AVCaptureSession) === camera.session {
                stop(showReview: true)
                message = "Fotocamera non disponibile."
            }
        }
    }

    private var trackingMessage: String {
        switch sample?.issue {
        case .multiplePeople: return "C’è più di una persona. Libera l’inquadratura e riparti dalla posizione iniziale."
        case .outsideFrame: return "Una parte del movimento è fuori dall’inquadratura."
        case .moved: return "L’inquadratura è cambiata. Riparti dalla posizione iniziale."
        case .noPerson: return "Entra nell’inquadratura."
        case .uncertain: return "I punti del movimento devono restare ben visibili."
        case .interrupted: return "Rilevazione interrotta. Riparti dalla posizione iniziale."
        case nil: break
        }
        switch sample?.tracking ?? .reposition {
        case .reposition: return movement.framing
        case .initialPosition: return movement.initialPosition
        case .ready: return "Posizione iniziale rilevata."
        case .returning: return "Movimento in corso."
        }
    }

    private var poseOverlay: some View {
        Canvas { context, size in
            guard let sample, sample.points.count == 3 else { return }
            let points = sample.points.map { CGPoint(x: CGFloat($0.x) * size.width, y: CGFloat(1 - $0.y) * size.height) }
            var path = Path()
            path.addLines(points)
            context.stroke(path, with: .color(.mint), lineWidth: 3)
            for point in points {
                context.fill(Path(ellipseIn: CGRect(x: point.x - 5, y: point.y - 5, width: 10, height: 10)),
                             with: .color(.mint))
            }
        }.accessibilityHidden(true)
    }

    @MainActor private func run(_ id: UUID) async {
        message = nil
        let allowed: Bool
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: allowed = true
        case .notDetermined: allowed = await AVCaptureDevice.requestAccess(for: .video)
        default: allowed = false
        }
        guard !Task.isCancelled, attempt == id else { return }
        guard allowed, scenePhase == .active else {
            attempt = nil
            if !allowed { message = "Per usare il conteggio, consenti la fotocamera nelle Impostazioni di Pivot." }
            return
        }
        guard !UIDevice.current.orientation.isLandscape, UIDevice.current.orientation != .portraitUpsideDown else {
            attempt = nil
            message = "Posiziona l’iPhone in verticale."
            return
        }
        let capture = WorkoutCamera(movement: movement)
        count = 0
        sample = nil
        review = nil
        effort = .unspecified
        lastSampleTime = ProcessInfo.processInfo.systemUptime
        camera = capture
        capture.start()
        defer {
            if camera === capture { stop(showReview: true) }
        }
        for await update in capture.updates {
            guard !Task.isCancelled, camera === capture else { break }
            switch update {
            case let .sample(value):
                count = min(value.repetitions, 999)
                sample = value
                lastSampleTime = ProcessInfo.processInfo.systemUptime
            case .unavailable:
                message = "Fotocamera non disponibile."
                stop(showReview: false)
            }
        }
    }

    @MainActor private func stop(showReview: Bool) {
        // An initial permission prompt can temporarily make the scene inactive.
        guard let camera else {
            if !showReview { attempt = nil }
            return
        }
        camera.stop()
        self.camera = nil
        attempt = nil
        if showReview, count > 0 { review = count }
    }

    private struct Preview: UIViewRepresentable {
        let session: AVCaptureSession

        func makeUIView(context: Context) -> Surface {
            let view = Surface()
            view.preview.session = session
            view.preview.videoGravity = .resizeAspect
            return view
        }

        func updateUIView(_ view: Surface, context: Context) {}

        final class Surface: UIView {
            override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
            var preview: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }

            override func layoutSubviews() {
                super.layoutSubviews()
                if let connection = preview.connection, connection.isVideoRotationAngleSupported(90),
                   connection.videoRotationAngle != 90 {
                    connection.videoRotationAngle = 90
                }
            }
        }
    }
}
