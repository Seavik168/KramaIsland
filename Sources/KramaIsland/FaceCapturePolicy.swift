import Foundation

/// A match needs both measurements from the same frame, including during setup.
enum FaceSamplePolicy {
    static func valid(_ vector: [Float]) -> Bool {
        vector.count == 6 && vector.allSatisfy { $0.isFinite && $0 > 0 }
    }

    static func matches(_ live: [Float], stored: [Float], featureDistance: Float,
                        revision: Int, strictness: FaceMatchStrictness) -> Bool {
        guard valid(live), valid(stored), featureDistance.isFinite, featureDistance >= 0,
              featureDistance <= strictness.featureThreshold(isRevision2: revision == 2) else { return false }
        let sum = zip(live, stored).reduce(Float.zero) { sum, pair in
            let d = pair.0 - pair.1
            return sum + d * d
        }
        return sqrt(sum) <= strictness.geometryThreshold
    }

    static func continuous(from previous: CGRect, to box: CGRect, interval: TimeInterval) -> Bool {
        let overlap = previous.intersection(box)
        guard interval > 0, interval <= 0.65, !overlap.isEmpty else { return false }
        let area = overlap.width * overlap.height
        let union = previous.width * previous.height + box.width * box.height - area
        return area >= union * 0.5
    }
}

/// One source of truth for the three poses in the capture loop and the setup guide.
enum FaceSetupPose: Int, CaseIterable {
    case straight, turn, center

    static let total = 8

    static func sampleCount(progress: Double) -> Int {
        guard progress.isFinite else { return 0 }
        return Int((min(1, max(0, progress)) * Double(total)).rounded())
    }

    static func current(after count: Int) -> Self? {
        switch count {
        case 0...2: return .straight
        case 3...4: return .turn
        case 5..<total: return .center
        default: return nil
        }
    }

    var prompt: String {
        switch self {
        case .straight: return "Look straight at the camera"
        case .turn: return "Turn slightly to either side"
        case .center: return "Look straight ahead again"
        }
    }
}

/// Collect samples in order. Keep the actual samples here so a reset also drops the anchor.
struct FaceSetupSequence<Sample> {
    static var requiredCount: Int { FaceSetupPose.total }
    private(set) var samples: [Sample] = []
    private var lastBox: CGRect?
    private var lastTime: TimeInterval?
    private var baseline = 0.0
    private var direction = 0.0

    var complete: Bool { samples.count == Self.requiredCount }
    var progress: Double { Double(samples.count) / Double(Self.requiredCount) }
    var prompt: String {
        FaceSetupPose.current(after: samples.count)?.prompt ?? "Capture complete"
    }

    mutating func reset() { self = Self() }

    mutating func observe(faceCount: Int, box: CGRect, yaw: Double?, at time: TimeInterval,
                          sample: () -> Sample?, matches: (Sample, Sample) -> Bool) -> String {
        guard faceCount == 1 else {
            reset()
            return faceCount > 1 ? "Only one person should be in view" : "Center your face in the circle"
        }
        guard let yaw, yaw.isFinite, time.isFinite, box.width >= 0.20, box.height >= 0.20,
              box.width <= 0.85, box.height <= 0.85, abs(box.midX - 0.5) <= 0.20,
              abs(box.midY - 0.5) <= 0.22, CGRect(x: 0, y: 0, width: 1, height: 1).contains(box) else {
            reset()
            if min(box.width, box.height) < 0.20 { return "Move a little closer" }
            if max(box.width, box.height) > 0.85 { return "Move a little farther back" }
            return "Center your face in good light"
        }
        if let lastBox, let lastTime,
           !FaceSamplePolicy.continuous(from: lastBox, to: box, interval: time - lastTime) {
            reset()
        }
        lastBox = box
        lastTime = time
        guard let pose = FaceSetupPose.current(after: samples.count) else { return prompt }
        let delta = yaw - baseline
        switch pose {
        case .straight:
            guard abs(yaw) <= 0.18 else { return prompt }
        case .turn:
            guard abs(delta) >= 0.14, abs(yaw) <= 0.48,
                  direction == 0 || delta * direction > 0 else { return prompt }
        case .center:
            guard abs(delta) <= 0.10, abs(yaw) <= 0.18 else { return prompt }
        }
        guard let candidate = sample() else { return "Hold still in good light" }
        if let anchor = samples.first, !matches(anchor, candidate) {
            reset()
            return "Face changed. Look straight ahead to restart."
        }
        if pose == .straight {
            baseline += (yaw - baseline) / Double(samples.count + 1)
        } else if pose == .turn && direction == 0 {
            direction = delta
        }
        samples.append(candidate)
        return prompt
    }
}

/// Normal scans require a short continuous series of paired matches. An optional
/// expression challenge precedes this check. The engine scopes access to the requesting view.
struct FaceScanSequence {
    private var gesture: FaceGestureChallenge?
    private var first: TimeInterval?
    private var last: (box: CGRect, time: TimeInterval)?
    private var count = 0

    init(requireGesture: Bool) {
        if requireGesture { gesture = FaceGestureChallenge(repetitions: 1) }
    }

    var prompt: String {
        if let gesture, gesture.step != .complete { return gesture.prompt }
        return count == 0 ? "Checking face…" : "Hold still…"
    }

    var progress: Double {
        let base = gesture == nil ? 0.2 : 0.2 + 0.5 * (gesture?.progress ?? 0)
        return base + (0.95 - base) * min(1, Double(count) / 4)
    }

    mutating func reset() {
        gesture?.reset()
        first = nil
        last = nil
        count = 0
    }

    mutating func observeMatch(box: CGRect, openness: CGFloat?, at time: TimeInterval) -> Bool {
        guard time.isFinite, !box.isEmpty else { reset(); return false }
        if let last, !FaceSamplePolicy.continuous(from: last.box, to: box, interval: time - last.time) {
            reset()
        }
        last = (box, time)
        if gesture != nil {
            gesture?.observe(openness: openness, box: box, at: time)
            guard gesture?.step == .complete else { count = 0; first = nil; return false }
        }
        if first == nil { first = time }
        count += 1
        return count >= 4 && time - (first ?? time) >= 0.30
    }
}
