import XCTest
@testable import KramaIsland

final class MacCompatibilityTests: XCTestCase {
    private func geometry(placement: String = "auto", touch: Bool = false,
                          safeTop: CGFloat = 32, bar: CGFloat = 33) -> NotchGeometry {
        let screen = CGRect(x: -201, y: 982, width: 1920, height: 1080)
        return NotchGeometry(displayID: 7, frame: screen,
                             visibleFrame: CGRect(x: -201, y: 982, width: 1920, height: 1080 - bar),
                             safeTop: safeTop, cameraWidth: 185, builtInTouch: touch, placement: placement)
    }

    func testAutoPlacementPreservesClassicNotchAndExternalBar() {
        let notch = geometry()
        XCTAssertTrue(notch.hasNotch)
        XCTAssertEqual(notch.notchWidth, 185)
        XCTAssertEqual(notch.notchHeight, 32)
        XCTAssertEqual(notch.islandFrame, notch.frame)

        let external = geometry(safeTop: 0, bar: 30)
        XCTAssertFalse(external.hasNotch)
        XCTAssertEqual(external.notchHeight, 30)
        XCTAssertEqual(external.notchWidth, 126)
        XCTAssertEqual(geometry(safeTop: 0, bar: 0).notchHeight, 28)
        XCTAssertNotEqual(external, geometry(safeTop: 0, bar: 33))
    }

    func testBuiltInTouchReservesSystemAreaAndHonorsPositionOverride() {
        let automatic = geometry(touch: true)
        XCTAssertEqual(automatic, geometry(placement: "below"))
        XCTAssertFalse(automatic.hasNotch)
        XCTAssertEqual(automatic.islandFrame.maxY, automatic.visibleFrame.maxY - 6)
        XCTAssertEqual(automatic.islandFrame.midX, automatic.frame.midX)
        XCTAssertEqual(geometry(placement: "edge", touch: true), geometry())
        XCTAssertEqual(geometry(touch: true, safeTop: 40, bar: 0).islandFrame.maxY, automatic.frame.maxY - 46)
    }

    func testFloatingDragTargetLeavesMenuAndGapClickable() {
        let g = geometry(placement: "below")
        let layout = IslandLayout(mode: .compact, compactEars: true)
        func hit(_ y: CGFloat) -> Bool {
            g.containsIslandPoint(CGPoint(x: g.frame.midX, y: y), width: layout.surfaceWidth(g),
                                  height: layout.compactHeight(g), horizontalPad: 56, bottomPad: 56)
        }
        XCTAssertEqual(layout.surfaceWidth(g), IslandLayout.nonNotchCompactWidth)
        XCTAssertTrue(hit(g.islandFrame.maxY - 1))
        XCTAssertFalse(hit(g.islandFrame.maxY + 1))
        XCTAssertFalse(hit(g.frame.maxY - 12))
        XCTAssertFalse(hit(g.frame.minY))
    }

    func testLimitedGrantsDoNotImplyGlobalKeyOrWindowControl() {
        XCTAssertEqual(Permissions.controlGrant(allApps: false, anyApp: false, keys: false), .denied)
        XCTAssertEqual(Permissions.controlGrant(allApps: false, anyApp: true, keys: false), .limited)
        XCTAssertEqual(Permissions.controlGrant(allApps: true, anyApp: true, keys: false), .limited)
        XCTAssertEqual(Permissions.controlGrant(allApps: false, anyApp: true, keys: true), .limited)
        XCTAssertEqual(Permissions.controlGrant(allApps: true, anyApp: true, keys: true), .granted)
    }

    func testNotificationSourcesAreIndependent() {
        typealias Status = NotificationWatcher.EngineStatus
        XCTAssertEqual(Status.resolve(history: false, live: false), .needsPermission)
        XCTAssertEqual(Status.resolve(history: true, live: false), .fullOnly)
        XCTAssertEqual(Status.resolve(history: false, live: true), .liveOnly)
        XCTAssertEqual(Status.resolve(history: true, live: true), .fullAndLive)
    }
}
