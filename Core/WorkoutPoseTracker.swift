import Foundation

struct WorkoutPosePoint: Equatable {
    let x: Double
    let y: Double
    let confidence: Double

    var isVisible: Bool {
        x.isFinite && y.isFinite && confidence.isFinite
            && (0.03...0.97).contains(x) && (0.03...0.97).contains(y) && (0.45...1).contains(confidence)
    }
}

/// Three joints around the selected angle, ordered consistently on both sides.
struct WorkoutPoseFrame {
    let people: Int
    let aspectRatio: Double
    let left: [WorkoutPosePoint]
    let right: [WorkoutPosePoint]
}

struct WorkoutPoseTracker {
    enum Issue: Equatable {
        case noPerson, multiplePeople, uncertain, outsideFrame, moved, interrupted
    }

    struct Sample {
        let repetitions: Int
        let tracking: WorkoutRepCounter.Tracking
        let issue: Issue?
        let points: [WorkoutPosePoint]
        let aspectRatio: Double
    }

    private var counter: WorkoutRepCounter
    private var selectedSide: Int?
    private var previousCenter: WorkoutPosePoint?
    private var previousLength: Double?
    private var previousTime: Double?

    init(movement: WorkoutCameraExercise) { counter = WorkoutRepCounter(movement: movement) }

    mutating func observe(_ frame: WorkoutPoseFrame?, at time: Double) -> Sample {
        guard time.isFinite else { return lose(.interrupted) }
        let interrupted = previousTime.map { time <= $0 || time - $0 > 0.45 } ?? false
        if interrupted { _ = lose(.interrupted) }
        previousTime = time
        guard let frame, frame.people > 0 else { return lose(.noPerson) }
        guard frame.people == 1 else { return lose(.multiplePeople) }
        let aspect = frame.aspectRatio
        guard aspect.isFinite, aspect > 0, aspect <= 4 else { return lose(.uncertain) }
        let legs = [frame.left, frame.right]
        if selectedSide == nil {
            let candidates = legs.indices.filter { legs[$0].count == 3 && legs[$0].allSatisfy(\.isVisible) }
            selectedSide = candidates.max { quality(legs[$0]) < quality(legs[$1]) }
        }
        guard let side = selectedSide, legs[side].count == 3 else {
            let all = legs.flatMap { $0 }
            let outside = all.contains { $0.confidence >= 0.45
                && (!(0.03...0.97).contains($0.x) || !(0.03...0.97).contains($0.y)) }
            return lose(outside ? .outsideFrame : .uncertain)
        }
        let points = legs[side]
        guard points.allSatisfy(\.isVisible) else {
            let outside = points.contains { !$0.x.isFinite || !$0.y.isFinite
                || !(0.03...0.97).contains($0.x) || !(0.03...0.97).contains($0.y) }
            return lose(outside ? .outsideFrame : .uncertain)
        }
        let first = points[0], center = points[1], last = points[2]
        let ax = (first.x - center.x) * aspect, ay = first.y - center.y
        let bx = (last.x - center.x) * aspect, by = last.y - center.y
        let thigh = hypot(ax, ay), shin = hypot(bx, by)
        guard thigh >= 0.06, shin >= 0.06, thigh * shin > 0.003 else { return lose(.uncertain) }
        let length = thigh + shin
        if let previousCenter, let previousLength {
            let shift = hypot((center.x - previousCenter.x) * aspect, center.y - previousCenter.y)
            guard shift <= 0.23, (0.6...1.67).contains(length / previousLength) else {
                return lose(.moved)
            }
        }
        self.previousCenter = center
        previousLength = length
        let cosine = max(-1, min(1, (ax * bx + ay * by) / (thigh * shin)))
        counter.observe(angle: acos(cosine) * 180 / .pi, at: time)
        return Sample(repetitions: counter.repetitions, tracking: counter.tracking,
                      issue: interrupted ? .interrupted : nil, points: points, aspectRatio: aspect)
    }

    mutating func interrupt() -> Sample { lose(.interrupted) }

    private func quality(_ points: [WorkoutPosePoint]) -> Double {
        points.map(\.confidence).min() ?? 0
    }

    private mutating func lose(_ issue: Issue) -> Sample {
        selectedSide = nil
        previousCenter = nil
        previousLength = nil
        previousTime = nil
        counter.loseTracking()
        return Sample(repetitions: counter.repetitions, tracking: .reposition,
                      issue: issue, points: [], aspectRatio: 0.75)
    }
}
