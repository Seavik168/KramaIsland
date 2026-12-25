import SwiftUI
import XCTest
@testable import KramaIsland

final class FaceScanPresentationTests: XCTestCase {
    func testSetupGuideTracksActualPoseAndRestarts() {
        var setup = FaceSetupSequence<Int>()
        let expected: [FaceSetupPose?] = [.straight, .straight, .straight, .turn, .turn, .center, .center, .center, nil]
        let yaw = [0, 0, 0, 0.20, 0.21, 0.03, 0, 0]
        for index in 0...8 {
            let count = FaceSetupPose.sampleCount(progress: setup.progress)
            XCTAssertEqual(count, index)
            XCTAssertEqual(FaceSetupPose.current(after: count), expected[index])
            XCTAssertEqual(setup.prompt, expected[index]?.prompt ?? "Capture complete")
            if index < 8 {
                _ = setup.observe(faceCount: 1, box: CGRect(x: 0.3, y: 0.3, width: 0.4, height: 0.4),
                                  yaw: yaw[index], at: Double(index) / 6, sample: { 1 }, matches: ==)
            }
        }
        setup.reset()
        XCTAssertEqual(FaceSetupPose.current(after: FaceSetupPose.sampleCount(progress: setup.progress)), .straight)
        XCTAssertEqual(FaceSetupPose.sampleCount(progress: .nan), 0)
        XCTAssertEqual(FaceSetupPose.sampleCount(progress: 2), 8)
    }

    func testScanActionRequiresEnrollmentAndCameraAccess() {
        XCTAssertEqual(FaceUnlockAvailability(enabled: true, enrolled: true, cameraDenied: false), .ready)
        XCTAssertEqual(FaceUnlockAvailability(enabled: true, enrolled: false, cameraDenied: false), .needsProfile)
        XCTAssertEqual(FaceUnlockAvailability(enabled: true, enrolled: true, cameraDenied: true), .needsCamera)
        XCTAssertEqual(FaceUnlockAvailability(enabled: false, enrolled: true, cameraDenied: false), .disabled)
        XCTAssertEqual(FaceUnlockAvailability.ready.explanation(relockMinutes: 0), "Access ends when you close the island.")
        XCTAssertEqual(FaceUnlockAvailability.ready.explanation(relockMinutes: 15), "Stays unlocked for 15 min or until your Mac locks.")
        XCTAssertEqual(FaceUnlockAvailability.ready.explanation(relockMinutes: -1), "Stays unlocked until your Mac sleeps or locks.")
    }

    func testSuccessfulCheckOnlyShowsUnlockForProtectedSurfaces() {
        for reason in [FaceScanReason.manual, .wakeUnlock] {
            let result = FaceScanReadout(phase: .cameraMatched, reason: reason)
            XCTAssertEqual(result.symbol, "checkmark")
            XCTAssertNil(result.meter)
            XCTAssertNil(result.counter)
            XCTAssertEqual(result.tone, .positive)
            XCTAssertEqual(FaceScanReadout(phase: .verified(detail: "Verified", confidence: nil),
                                          reason: reason).symbol, "checkmark")
        }
        for reason in [FaceScanReason.unlockShield, .unlockPrivacy] {
            XCTAssertEqual(FaceScanReadout(phase: .verified(detail: "Verified", confidence: nil),
                                          reason: reason).symbol, "lock.open.fill")
        }
    }

    func testReadoutDoesNotConfuseEnrollmentWithAttempts() {
        var readout = FaceScanReadout(phase: .scanning(statusText: "Hold still"), reason: .manual,
                                      attempt: 2, progress: 0.5)
        XCTAssertEqual(readout.counter, "2/3")
        readout.enrollment = .capture
        readout.instruction = "Look ahead"
        XCTAssertEqual(readout.counter, "4/8")
        XCTAssertEqual(readout.message, "Look ahead")
        readout.enrollment = .review
        XCTAssertNil(readout.counter)
        XCTAssertNil(readout.meter)

        let locking = FaceScanReadout(phase: .notRecognized(detail: "Mismatch", lockingMac: true), reason: .wakeUnlock)
        XCTAssertEqual(locking.message, "Locking Mac…")
        XCTAssertEqual(locking.tone, .critical)

        let confirm = FaceScanReadout(phase: .ownerConfirmation, reason: .unlockPrivacy)
        XCTAssertEqual(confirm.symbol, "touchid")
        XCTAssertEqual(confirm.tone, .active)
    }

    /// Static inputs exercise the production views without requesting the camera or loading an owner profile.
    @MainActor
    func testFaceScanScreens() throws {
        guard let path = ProcessInfo.processInfo.environment["ISLAND_REVIEW_PATH"],
              ProcessInfo.processInfo.environment["KRAMAISLAND_DEMO"] == "1" else {
            throw XCTSkip("Enable the opt-in AppKit render check to review Face Scan.")
        }
        _ = NSApplication.shared
        let directory = URL(fileURLWithPath: path, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        func capture<V: View>(_ view: V, width: CGFloat, name: String, light: Bool = false) throws {
            let host = NSHostingView(rootView: view.frame(width: width).fixedSize(horizontal: false, vertical: true)
                .environment(\.colorScheme, light ? .light : .dark))
            host.appearance = NSAppearance(named: light ? .aqua : .darkAqua)
            let size = host.fittingSize
            XCTAssertEqual(size.width, width, accuracy: 1)
            XCTAssertTrue((25...700).contains(size.height))
            let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless],
                                  backing: .buffered, defer: false)
            window.isOpaque = false
            window.backgroundColor = .clear
            window.ignoresMouseEvents = true
            window.setFrameOrigin(NSPoint(x: -40000, y: -40000))
            window.alphaValue = 0.01
            window.contentView = host
            window.orderFrontRegardless()
            defer { window.orderOut(nil) }
            RunLoop.main.run(until: Date().addingTimeInterval(0.16))
            host.layoutSubtreeIfNeeded()
            let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: rep)
            let png = try XCTUnwrap(rep.representation(using: .png, properties: [:]))
            try png.write(to: directory.appending(path: "face-\(name).png"), options: .atomic)
        }

        func glyph(_ phase: FaceScanPhase, size: CGFloat) -> some View {
            FaceScanArtwork(phase: phase, elapsed: 0.7, progress: 0.5, still: true).frame(width: size, height: size)
        }
        func panel(enrolled: Bool, denied: Bool = false) -> some View {
            FaceProfilePanel(enabled: .constant(true), enrolled: enrolled, legacy: false, cameraDenied: denied,
                             sampleCount: enrolled ? 8 : 0, busy: false, notice: "",
                             setup: {}, test: {}, camera: {}, reset: {}) { glyph(.idle, size: 40) }
        }
        try capture(panel(enrolled: false), width: 487, name: "initial", light: true)
        try capture(panel(enrolled: true), width: 607, name: "profile")
        try capture(panel(enrolled: true, denied: true), width: 487, name: "camera")
        let scanning = FaceScanPhase.scanning(statusText: "Hold still…")
        let states = [
            FaceScanReadout(phase: scanning, reason: .unlockPrivacy, progress: 0.68),
            FaceScanReadout(phase: .cameraMatched, reason: .manual),
            FaceScanReadout(phase: .permissionNeeded, reason: .unlockPrivacy),
            FaceScanReadout(phase: .multipleFaces(count: 2), reason: .unlockShield),
            FaceScanReadout(phase: .verified(detail: "Unlocked with Face Scan", confidence: nil), reason: .unlockShield),
            FaceScanReadout(phase: .noFace, reason: .wakeUnlock, attempt: 2)
        ]
        try capture(VStack(spacing: 10) {
            ForEach(states.indices, id: \.self) { i in
                FaceScanBanner(readout: states[i], expanded: i != 5) { glyph(states[i].phase, size: 28) }
                    .padding(14)
                    .background(LinearGradient(colors: [.black, Color(red: 0.11, green: 0.10, blue: 0.17)],
                                               startPoint: .top, endPoint: .bottom),
                                in: RoundedRectangle(cornerRadius: 22))
            }
        }, width: 306, name: "states")
        try capture(VStack(spacing: 16) {
            FaceSampleDial(count: 4, diameter: 168) {
                Color.black
                glyph(scanning, size: 80)
                Circle().strokeBorder(Color.mint.opacity(0.65), lineWidth: 1.25)
            }
            Text(FaceSetupPose.turn.prompt).font(UI.title(13.5))
            FacePoseGuide(count: 4)
        }.padding(18).background(Color(nsColor: .controlBackgroundColor)), width: 487, name: "guide")

        func gate(_ availability: FaceUnlockAvailability, compact: Bool) -> some View {
            FacePrivacyGate(availability: availability, compact: compact, scan: {}, verify: {}, configure: {}) {
                glyph(.idle, size: 28)
            }.foregroundStyle(.white)
        }
        try capture(VStack(spacing: 10) {
            gate(.ready, compact: false)
            gate(.needsCamera, compact: false)
            gate(.needsProfile, compact: false)
        }.padding(10).background(.black), width: 532, name: "private")
        try capture(VStack(spacing: 10) {
            gate(.ready, compact: true)
            gate(.needsCamera, compact: true)
        }.background(.black), width: 261, name: "compact")
    }
}
