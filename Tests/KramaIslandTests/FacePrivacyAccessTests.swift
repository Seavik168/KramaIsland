import XCTest
@testable import KramaIsland

final class FacePrivacyAccessTests: XCTestCase {
    func testCameraMatchOpensOnlyTheRequestedSurfaceWithoutAPassword() {
        var access = FacePrivacyAccess()
        XCTAssertEqual(access.finishCameraMatch(for: .unlockShield, sessionAvailable: true,
                                                 shieldActive: true, shadePresented: false), .unlockShield)
        XCTAssertFalse(access.shadeUnlocked)
        XCTAssertEqual(access.finishCameraMatch(for: .unlockPrivacy, sessionAvailable: true,
                                                 shieldActive: false, shadePresented: true), .unlockPrivacy)
        XCTAssertTrue(access.shadeUnlocked)
        XCTAssertNil(access.context)
        access.hideShade()
        XCTAssertFalse(access.shadeUnlocked)
    }

    func testCameraCannotGrantAccessAfterSessionOrTargetChanges() {
        for reason in [FaceScanReason.unlockPrivacy, .unlockShield, .manual, .wakeUnlock] {
            for shield in [false, true] {
                for presented in [false, true] {
                    for available in [false, true] {
                        var access = FacePrivacyAccess()
                        let result = access.finishCameraMatch(for: reason, sessionAvailable: available,
                                                              shieldActive: shield, shadePresented: presented)
                        let openShade = available && reason == .unlockPrivacy && !shield && presented
                        let openShield = available && reason == .unlockShield && shield
                        XCTAssertEqual(access.shadeUnlocked, openShade)
                        XCTAssertEqual(result, openShade || openShield ? reason : nil)
                    }
                }
            }
        }
    }

    func testCameraCannotOverridePendingMacOSVerification() throws {
        var access = FacePrivacyAccess()
        let request = try XCTUnwrap(access.begin(for: .unlockShield))
        XCTAssertNil(access.finishCameraMatch(for: .unlockShield, sessionAvailable: true,
                                              shieldActive: true, shadePresented: false))
        XCTAssertNil(access.finishCameraMatch(for: .unlockPrivacy, sessionAvailable: true,
                                              shieldActive: false, shadePresented: true))
        XCTAssertFalse(access.shadeUnlocked)
        XCTAssertEqual(access.finish(request, approved: true, sessionAvailable: true, shadePresented: false), .unlockShield)
    }

    func testApprovalAppliesOnlyToRequestedSurface() throws {
        for scope in [FaceScanReason.manual, .wakeUnlock, .unlockShield, .unlockPrivacy] {
            var access = FacePrivacyAccess()
            let request = try XCTUnwrap(access.begin(for: scope))
            XCTAssertFalse(access.shadeUnlocked)
            XCTAssertEqual(access.finish(request, approved: true, sessionAvailable: true, shadePresented: true), scope)
            XCTAssertEqual(access.shadeUnlocked, scope == .unlockPrivacy)
            XCTAssertNil(access.finish(request, approved: true, sessionAvailable: true, shadePresented: true))
            access.lock()
            XCTAssertFalse(access.shadeUnlocked)
        }
    }

    func testFailedOrUnavailableAuthenticationKeepsContentLocked() throws {
        for (approved, available) in [(false, true), (true, false), (false, false)] {
            var access = FacePrivacyAccess()
            let request = try XCTUnwrap(access.begin(for: .unlockPrivacy))
            XCTAssertNil(access.finish(request, approved: approved, sessionAvailable: available, shadePresented: true))
            XCTAssertFalse(access.shadeUnlocked)
        }
    }

    func testShadeApprovalRequiresTheRequestingViewToReturn() throws {
        var access = FacePrivacyAccess()
        let request = try XCTUnwrap(access.begin(for: .unlockPrivacy))
        XCTAssertNil(access.finish(request, approved: true, sessionAvailable: true, shadePresented: false))
        XCTAssertFalse(access.shadeUnlocked)
        XCTAssertNil(access.finish(request, approved: true, sessionAvailable: true, shadePresented: true))
    }

    func testClosingShadeEndsAccessButPreservesIndependentShieldRequest() throws {
        var access = FacePrivacyAccess()
        let shade = try XCTUnwrap(access.begin(for: .unlockPrivacy))
        XCTAssertEqual(access.finish(shade, approved: true, sessionAvailable: true, shadePresented: true), .unlockPrivacy)
        let shield = try XCTUnwrap(access.begin(for: .unlockShield))
        access.hideShade()
        XCTAssertFalse(access.shadeUnlocked)
        XCTAssertEqual(access.finish(shield, approved: true, sessionAvailable: true, shadePresented: false), .unlockShield)
        XCTAssertFalse(access.shadeUnlocked)
    }

    func testPreviousApprovalCannotCompleteANewRequestAfterRelock() throws {
        var access = FacePrivacyAccess()
        let old = try XCTUnwrap(access.begin(for: .unlockPrivacy))
        XCTAssertNil(access.begin(for: .unlockShield))
        access.lock()
        let current = try XCTUnwrap(access.begin(for: .unlockShield))
        XCTAssertNil(access.finish(old, approved: true, sessionAvailable: true, shadePresented: true))
        XCTAssertFalse(access.shadeUnlocked)
        XCTAssertEqual(access.finish(current, approved: true, sessionAvailable: true, shadePresented: true), .unlockShield)
    }

    func testTimedRelockSurvivesShadeCloseAndExpiresOrLocksImmediately() {
        var access = FacePrivacyAccess()
        XCTAssertEqual(
            access.finishCameraMatch(for: .unlockPrivacy, sessionAvailable: true, shieldActive: false,
                                     shadePresented: true, relock: .after(900), now: 100),
            .unlockPrivacy
        )
        XCTAssertTrue(access.shadeUnlocked)
        access.hideShade(now: 130)
        XCTAssertTrue(access.shadeUnlocked, "Closing the island within the grace period must not force another scan")
        access.expireIfNeeded(now: 999)
        XCTAssertTrue(access.shadeUnlocked)
        access.expireIfNeeded(now: 1000)
        XCTAssertFalse(access.shadeUnlocked)

        // Session unlock survives closes until explicit lock / sleep / screen lock
        XCTAssertEqual(
            access.finishCameraMatch(for: .unlockPrivacy, sessionAvailable: true, shieldActive: false,
                                     shadePresented: true, relock: .untilLock, now: 2000),
            .unlockPrivacy
        )
        access.hideShade(now: 99999)
        XCTAssertTrue(access.shadeUnlocked)
        access.lock()
        XCTAssertFalse(access.shadeUnlocked)
    }

    func testSwitchingPolicyToOnCloseLocksImmediatelyWhenShadeClosed() {
        var access = FacePrivacyAccess()
        _ = access.finishCameraMatch(for: .unlockPrivacy, sessionAvailable: true, shieldActive: false,
                                     shadePresented: true, relock: .after(900), now: 100)
        XCTAssertTrue(access.shadeUnlocked)
        access.applyRelockPolicy(.onClose, shadeOpen: false, now: 120)
        XCTAssertFalse(access.shadeUnlocked)
    }
}

final class FaceSettingsAuthorizationTests: XCTestCase {
    func testApprovalIsSingleUseAndCannotSurviveCancellation() throws {
        var auth = FaceSettingsAuthorization()
        let canceled = try XCTUnwrap(auth.begin())
        XCTAssertNil(auth.begin())
        auth.cancel()
        let current = try XCTUnwrap(auth.begin())
        XCTAssertNil(auth.finish(canceled, approved: true, sessionAvailable: true))
        XCTAssertEqual(auth.finish(current, approved: true, sessionAvailable: true), true)
        XCTAssertNil(auth.finish(current, approved: true, sessionAvailable: true))
    }

    func testLockedOrDeniedRequestCannotAuthorizeChanges() throws {
        var auth = FaceSettingsAuthorization()
        for (approved, available) in [(true, false), (false, true), (false, false)] {
            let request = try XCTUnwrap(auth.begin())
            XCTAssertEqual(auth.finish(request, approved: approved, sessionAvailable: available), false)
            XCTAssertNil(auth.finish(request, approved: true, sessionAvailable: true))
        }
    }
}
