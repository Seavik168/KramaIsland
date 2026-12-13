import XCTest
@testable import KramaIsland

final class FaceGestureChallengeTests: XCTestCase {
    private let face = CGRect(x: 0.35, y: 0.3, width: 0.3, height: 0.4)

    func testFixedExpressionNeverCompletesWhenBoxMoves() {
        for openness in [0.02, 0.2, 0.55] {
            var challenge = FaceGestureChallenge(repetitions: 1)
            for i in 0..<120 {
                let dx = sin(Double(i) * 0.2) * 0.03
                challenge.observe(openness: openness, box: face.offsetBy(dx: dx, dy: 0), at: Double(i) * 0.05)
            }
            XCTAssertNotEqual(challenge.step, .complete)
        }
    }

    func testRequestedNumberOfCyclesAndReturnToNeutral() {
        for count in 1...2 {
            var challenge = FaceGestureChallenge(repetitions: count)
            var time = 0.0
            func hold(_ openness: CGFloat) {
                for _ in 0..<6 {
                    challenge.observe(openness: openness, box: face, at: time)
                    time += 0.05
                }
            }
            hold(0.02)
            for _ in 0..<count {
                XCTAssertEqual(challenge.step, .open)
                hold(0.5)
                XCTAssertEqual(challenge.step, .close)
                hold(0.02)
            }
            XCTAssertEqual(challenge.step, .complete)
        }
    }

    func testTrackingInterruptionsDiscardPartialGesture() {
        for (openness, box, time) in [(nil as CGFloat?, face, 0.3), (0.5, face, 2),
                                      (0.5, face.offsetBy(dx: 0.5, dy: 0), 0.3)] {
            var challenge = FaceGestureChallenge(repetitions: 1)
            challenge.observe(openness: 0.02, box: face, at: 0)
            challenge.observe(openness: 0.02, box: face, at: 0.2)
            XCTAssertEqual(challenge.step, .open)
            let revision = challenge.revision
            challenge.observe(openness: openness, box: box, at: time)
            XCTAssertEqual(challenge.step, .neutral)
            XCTAssertNotEqual(challenge.revision, revision)
        }
    }

    func testOpennessIsInvariantToRigidImageMotionAndScale() throws {
        let outer = [CGPoint(x: -20, y: 0), CGPoint(x: 0, y: 4), CGPoint(x: 20, y: 0), CGPoint(x: 0, y: -4)]
        let inner = [CGPoint(x: -16, y: 0), CGPoint(x: 0, y: 1), CGPoint(x: 16, y: 0), CGPoint(x: 0, y: -1)]
        for angle in [0.0, 0.25, -0.4] {
            let t = CGAffineTransform(translationX: 70, y: 80).rotated(by: angle).scaledBy(x: 2, y: 2)
            let ratio = FaceGestureChallenge.openness(inner: inner.map { $0.applying(t) }, outer: outer.map { $0.applying(t) },
                                                      leftEye: CGPoint(x: -28, y: 40).applying(t),
                                                      rightEye: CGPoint(x: 28, y: 40).applying(t))
            XCTAssertEqual(try XCTUnwrap(ratio), 0.05, accuracy: 0.0001)
        }
    }
}
