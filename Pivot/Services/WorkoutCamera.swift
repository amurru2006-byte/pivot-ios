import AVFoundation
import CoreMedia
import CoreVideo
import Foundation
import Vision

/// Camera configuration, Vision and the counter run on one serial queue.
/// Only the count and tracking state cross into the UI.
final class WorkoutCamera: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    enum Update {
        case sample(WorkoutPoseTracker.Sample)
        case unavailable
    }

    let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "app.pivot.workout-camera")
    private let output = AVCaptureVideoDataOutput()
    private let request = VNDetectHumanBodyPoseRequest()
    private let continuation: AsyncStream<Update>.Continuation
    let updates: AsyncStream<Update>
    private var tracker: WorkoutPoseTracker
    private let movement: WorkoutCameraExercise
    private var lastFrame: Double?

    init(movement: WorkoutCameraExercise) {
        self.movement = movement
        tracker = WorkoutPoseTracker(movement: movement)
        let stream = AsyncStream<Update>.makeStream(bufferingPolicy: .bufferingNewest(1))
        updates = stream.stream
        continuation = stream.continuation
        super.init()
    }

    func start() {
        queue.async { [self] in
            guard configure() else {
                continuation.yield(.unavailable)
                continuation.finish()
                return
            }
            session.startRunning()
            if !session.isRunning {
                continuation.yield(.unavailable)
                continuation.finish()
            }
        }
    }

    func stop() {
        queue.async { [self] in
            output.setSampleBufferDelegate(nil, queue: nil)
            if session.isRunning { session.stopRunning() }
            continuation.finish()
        }
    }

    func interruptTracking() {
        queue.async { [self] in continuation.yield(.sample(tracker.interrupt())) }
    }

    private func configure() -> Bool {
        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
              let input = try? AVCaptureDeviceInput(device: device) else { return false }
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        if session.canSetSessionPreset(.vga640x480) { session.sessionPreset = .vga640x480 }
        guard session.canAddInput(input) else { return false }
        session.addInput(input)
        guard session.canAddOutput(output) else { return false }
        output.alwaysDiscardsLateVideoFrames = true
        session.addOutput(output)
        guard let connection = output.connection(with: .video),
              connection.isVideoRotationAngleSupported(90) else { return false }
        connection.videoRotationAngle = 90
        output.setSampleBufferDelegate(self, queue: queue)
        return true
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer,
                       from connection: AVCaptureConnection) {
        let time = CMSampleBufferGetPresentationTimeStamp(sampleBuffer).seconds
        guard time.isFinite,
              let buffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        if let lastFrame, time >= lastFrame, time - lastFrame < 0.09 { return }
        lastFrame = time
        let aspect = Double(CVPixelBufferGetWidth(buffer)) / Double(CVPixelBufferGetHeight(buffer))
        let handler = VNImageRequestHandler(cvPixelBuffer: buffer, orientation: .up)
        do {
            try handler.perform([request])
            let poses = request.results ?? []
            let points: [VNHumanBodyPoseObservation.JointName: VNRecognizedPoint]
            if poses.count == 1, let pose = poses.first { points = try pose.recognizedPoints(.all) }
            else { points = [:] }
            let left = joints(onLeft: true).compactMap { points[$0] }.map(point)
            let right = joints(onLeft: false).compactMap { points[$0] }.map(point)
            let frame = WorkoutPoseFrame(people: poses.count, aspectRatio: aspect, left: left, right: right)
            continuation.yield(.sample(tracker.observe(frame, at: time)))
        } catch {
            continuation.yield(.sample(tracker.observe(nil, at: time)))
        }
    }

    private func joints(onLeft: Bool) -> [VNHumanBodyPoseObservation.JointName] {
        switch movement {
        case .squat:
            return onLeft ? [.leftHip, .leftKnee, .leftAnkle] : [.rightHip, .rightKnee, .rightAnkle]
        case .benchPress:
            return onLeft ? [.leftShoulder, .leftElbow, .leftWrist] : [.rightShoulder, .rightElbow, .rightWrist]
        case .romanianDeadlift, .deadlift:
            return onLeft ? [.leftShoulder, .leftHip, .leftKnee] : [.rightShoulder, .rightHip, .rightKnee]
        }
    }

    private func point(_ source: VNRecognizedPoint) -> WorkoutPosePoint {
        WorkoutPosePoint(x: Double(source.location.x), y: Double(source.location.y), confidence: Double(source.confidence))
    }
}
