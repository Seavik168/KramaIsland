import LocalAuthentication

/// Access applies only to the surface that requested the scan or macOS confirmation.
/// The engine confines all mutations to the main thread.
struct FacePrivacyAccess {
    private(set) var shadeUnlocked = false
    private(set) var context: LAContext?
    private var purpose: FaceScanReason = .manual

    mutating func begin(for purpose: FaceScanReason) -> LAContext? {
        guard context == nil else { return nil }
        let request = LAContext()
        request.touchIDAuthenticationAllowableReuseDuration = 0
        self.purpose = purpose
        context = request
        return request
    }

    mutating func finish(_ request: LAContext, approved: Bool, sessionAvailable: Bool, shadePresented: Bool) -> FaceScanReason? {
        guard context === request else { return nil }
        context = nil
        guard approved, sessionAvailable else { return nil }
        return grant(purpose, shadePresented: shadePresented)
    }

    /// Only an active shield or the original Shade visit can receive a camera grant.
    /// Test scans and post-login checks never open either surface.
    mutating func finishCameraMatch(for purpose: FaceScanReason, sessionAvailable: Bool,
                                    shieldActive: Bool, shadePresented: Bool) -> FaceScanReason? {
        guard context == nil, sessionAvailable else { return nil }
        switch purpose {
        case .unlockShield: guard shieldActive else { return nil }
        case .unlockPrivacy: guard !shieldActive else { return nil }
        case .manual, .wakeUnlock: return nil
        }
        return grant(purpose, shadePresented: shadePresented)
    }

    private mutating func grant(_ purpose: FaceScanReason, shadePresented: Bool) -> FaceScanReason? {
        if purpose == .unlockPrivacy {
            guard shadePresented else { return nil }
            shadeUnlocked = true
        }
        return purpose
    }

    mutating func cancel() {
        context?.invalidate()
        context = nil
    }

    mutating func hideShade() {
        shadeUnlocked = false
    }

    mutating func lock() {
        cancel()
        shadeUnlocked = false
    }
}

/// Settings approvals are single-use and independent of Shade or Shield access.
/// A stale callback returns nil so it cannot affect a newer request or its UI.
struct FaceSettingsAuthorization {
    private(set) var context: LAContext?

    mutating func begin() -> LAContext? {
        guard context == nil else { return nil }
        let request = LAContext()
        request.localizedCancelTitle = "Cancel"
        request.touchIDAuthenticationAllowableReuseDuration = 0
        context = request
        return request
    }

    mutating func finish(_ request: LAContext, approved: Bool, sessionAvailable: Bool) -> Bool? {
        guard context === request else { return nil }
        context = nil
        return approved && sessionAvailable
    }

    mutating func cancel() {
        context?.invalidate()
        context = nil
    }
}
