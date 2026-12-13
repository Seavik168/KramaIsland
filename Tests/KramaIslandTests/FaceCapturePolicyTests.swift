import XCTest
@testable import KramaIsland

final class FaceCapturePolicyTests: XCTestCase {
    private let face = CGRect(x: 0.34, y: 0.3, width: 0.32, height: 0.4)

    func testNormalScanNeedsSeveralMatchesOverTimeWithoutMouthLandmarks() {
        var scan = FaceScanSequence(requireGesture: false)
        for time in [0.0, 0.05, 0.11, 0.17] {
            XCTAssertFalse(scan.observeMatch(box: face, openness: nil, at: time))
        }
        XCTAssertTrue(scan.observeMatch(box: face, openness: nil, at: 0.32))
    }

    func testGapJumpOrExplicitResetDropsEarlierMatches() {
        for cause in 0...2 {
            var scan = FaceScanSequence(requireGesture: false)
            for time in [0.0, 0.1, 0.2] {
                XCTAssertFalse(scan.observeMatch(box: face, openness: 0.1, at: time))
            }
            if cause == 0 { scan.reset() }
            let box = cause == 1 ? face.offsetBy(dx: 0.3, dy: 0) : face
            XCTAssertFalse(scan.observeMatch(box: box, openness: 0.1, at: cause == 2 ? 2 : 0.4))
        }
    }

    func testOptionalGestureRequiresOneOpenAndClose() {
        var scan = FaceScanSequence(requireGesture: true)
        for i in 0...10 {
            XCTAssertFalse(scan.observeMatch(box: face, openness: 0.02, at: Double(i) / 10))
        }
        for i in 11...14 {
            XCTAssertFalse(scan.observeMatch(box: face, openness: 0.5, at: Double(i) / 10))
        }
        var passed = false
        for i in 15...23 {
            passed = scan.observeMatch(box: face, openness: 0.02, at: Double(i) / 10)
        }
        XCTAssertTrue(passed)
    }

    func testEachSampleMustMatchBothMeasurements() {
        let geometry: [Float] = [0.6, 1, 0.4, 0.7, 0.5, 0.4]
        func matches(_ stored: [Float], _ distance: Float) -> Bool {
            FaceSamplePolicy.matches(geometry, stored: stored, featureDistance: distance, revision: 2, strictness: .balanced)
        }
        XCTAssertTrue(matches(geometry, 0.4))
        XCTAssertFalse(matches(geometry, 0.8))
        XCTAssertFalse(matches([1, 1, 1, 1, 1, 1], 0.1))
        XCTAssertFalse(matches([], 0.1))
        XCTAssertFalse(matches(geometry, .nan))
        XCTAssertFalse(matches(geometry, -1))
        XCTAssertFalse(matches([.nan, 1, 1, 1, 1, 1], 0.2))
    }

    private var setup = FaceSetupSequence<Int>()
    private var time = 0.0
    private func frame(_ yaw: Double?, count: Int = 1, sample: Int? = 1, box: CGRect? = nil) {
        time += 0.15
        _ = setup.observe(faceCount: count, box: box ?? face, yaw: yaw, at: time,
                          sample: { sample }, matches: { $0 == $1 })
    }

    func testSetupRequiresTurnAndReturnWithEightPairedCaptures() {
        for direction in [-0.20, 0.20] {
            setup.reset()
            for _ in 0..<20 { frame(0) }
            XCTAssertEqual(setup.samples.count, 3)
            frame(direction)
            frame(direction)
            XCTAssertEqual(setup.samples.count, 5)
            frame(0, sample: nil)
            frame(0)
            frame(0)
            XCTAssertFalse(setup.complete)
            frame(0)
            XCTAssertTrue(setup.complete)
            XCTAssertEqual(setup.samples, Array(repeating: 1, count: 8))
        }
    }

    func testSetupDiscardsPreviousSamplesAfterInterruptionOrInconsistentFace() {
        for cause in 0...6 {
            setup.reset()
            for yaw in [0, 0, 0, 0.2, 0.2] { frame(yaw) }
            switch cause {
            case 0: frame(0, count: 0)
            case 1: frame(0, count: 2)
            case 2: frame(0, sample: 2)
            case 3: frame(nil)
            case 4: frame(0, box: CGRect(x: 0.44, y: 0.44, width: 0.12, height: 0.12))
            case 5: time += 1; frame(0)
            default: frame(0, box: face.offsetBy(dx: 0.19, dy: 0))
            }
            XCTAssertLessThanOrEqual(setup.samples.count, 1)
            for _ in 0..<3 { frame(0) }
            XCTAssertFalse(setup.complete)
        }
    }
}
