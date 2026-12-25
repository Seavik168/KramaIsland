import XCTest
@testable import KramaIsland

final class ContinuityNotificationTests: XCTestCase {
    func testDetectsIPhoneMirroringAndContinuityOrigins() {
        let mirrored = NotchNotification(
            id: "1",
            bundleID: "com.apple.ScreenContinuity",
            appName: AppIconCache.name(for: "com.apple.ScreenContinuity"),
            title: "Bank Alert",
            subtitle: "",
            body: "Your verification code is 739104",
            date: Date()
        )
        XCTAssertTrue(mirrored.isFromiPhone)
        XCTAssertEqual(mirrored.appName, "iPhone Mirroring")
        XCTAssertEqual(mirrored.sourceLabel, "iPhone Mirroring")
        XCTAssertEqual(mirrored.otpCode, "739104")

        let iosApp = NotchNotification(
            id: "2",
            bundleID: "com.whatsapp.WhatsApp",
            appName: "WhatsApp",
            title: "Maya",
            subtitle: "",
            body: "On my way!",
            date: Date(),
            isFromiPhone: true
        )
        XCTAssertTrue(iosApp.isFromiPhone)
        XCTAssertEqual(iosApp.sourceLabel, "WhatsApp · iPhone")
        XCTAssertEqual(iosApp.category, .message)

        let localMac = NotchNotification(
            id: "3",
            bundleID: "com.apple.mail",
            appName: "Mail",
            title: "Release Notes",
            subtitle: "",
            body: "v1.6.25 is ready",
            date: Date()
        )
        XCTAssertFalse(localMac.isFromiPhone)
        XCTAssertEqual(localMac.sourceLabel, "Mail")
    }

    func testContinuityOriginDetectionCoversHintsAndRemoteFlags() {
        XCTAssertTrue(NotchNotification.detectiPhoneOrigin(
            bundleID: "com.example.iosapp",
            appName: "Example",
            isRemotePlist: true
        ))
        XCTAssertTrue(NotchNotification.detectiPhoneOrigin(
            bundleID: "_system_center_:com.apple.sharingd.continuity",
            appName: "Continuity"
        ))
        XCTAssertTrue(NotchNotification.detectiPhoneOrigin(
            bundleID: "app.live.bank",
            appName: "Bank",
            subtitle: "from iPhone"
        ))
        XCTAssertFalse(NotchNotification.detectiPhoneOrigin(
            bundleID: "com.apple.finder",
            appName: "Finder",
            subtitle: "AirDrop"
        ))
    }
}
