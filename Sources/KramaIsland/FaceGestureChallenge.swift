import Foundation

/// Optional movement check during Face Scan.
struct FaceGestureChallenge {
    enum Step { case neutral, open, close, complete }

    private(set) var step: Step = .neutral
    private(set) var revision: UInt64 = 0
    private let repetitions: Int
    private var completed = 0
    private var holdStart: TimeInterval?
    private var lastTime: TimeInterval?
    private var lastBox: CGRect?

    init(repetitions: Int = Int.random(in: 1...2)) {
        self.repetitions = repetitions
    }

    var progress: Double {
        let steps = 1 + 2 * repetitions
        switch step {
        case .neutral: return 0
        case .open: return Double(1 + 2 * completed) / Double(steps)
        case .close: return Double(2 + 2 * completed) / Double(steps)
        case .complete: return 1
        }
    }

    var prompt: String {
        switch step {
        case .neutral: return "Face forward, lips closed"
        case .open: return completed == 0 ? "Open your mouth" : "Open your mouth again"
        case .close: return "Close your mouth"
        case .complete: return "Comparing profile…"
        }
    }

    mutating func reset() {
        revision &+= 1
        step = .neutral
        completed = 0
        holdStart = nil
        lastTime = nil
        lastBox = nil
    }

    mutating func observe(openness: CGFloat?, box: CGRect, at time: TimeInterval) {
        guard let openness, openness.isFinite, !box.isEmpty else { reset(); return }
        if let lastTime, let lastBox {
            let overlap = box.intersection(lastBox)
            let area = overlap.isNull ? 0 : overlap.width * overlap.height
            let union = box.width * box.height + lastBox.width * lastBox.height - area
            if time <= lastTime || time - lastTime > 0.5 || area < union * 0.55 { reset() }
        }
        lastTime = time
        lastBox = box
        let closed = openness <= 0.12
        if step == .complete {
            if !closed { reset() }
            return
        }
        let holdingPose = step == .open ? openness >= 0.35 : closed
        guard holdingPose else { holdStart = nil; return }
        guard let start = holdStart else { holdStart = time; return }
        guard time - start >= 0.18 else { return }
        holdStart = nil
        switch step {
        case .neutral: step = .open
        case .open: step = .close
        case .close:
            completed += 1
            step = completed == repetitions ? .complete : .open
        case .complete: break
        }
    }

    /// Measure the lip opening along the axis perpendicular to the eyes in image pixels.
    static func openness(inner: [CGPoint], outer: [CGPoint], leftEye: CGPoint, rightEye: CGPoint) -> CGFloat? {
        guard inner.count >= 4, outer.count >= 4 else { return nil }
        let dx = rightEye.x - leftEye.x, dy = rightEye.y - leftEye.y
        let distance = hypot(dx, dy)
        guard distance.isFinite, distance >= 12 else { return nil }
        let x = dx / distance, y = dy / distance
        func span(_ points: [CGPoint], alongX: CGFloat, alongY: CGFloat) -> CGFloat? {
            let projections = points.map { $0.x * alongX + $0.y * alongY }
            guard projections.allSatisfy(\.isFinite), let high = projections.max(), let low = projections.min() else { return nil }
            return high - low
        }
        guard let width = span(outer, alongX: x, alongY: y), width >= 8,
              let height = span(inner, alongX: -y, alongY: x) else { return nil }
        return height / width
    }
}
