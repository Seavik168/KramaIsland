import LocalAuthentication

/// Access applies only to the surface that requested the scan or macOS confirmation.
/// The engine confines all mutations to the main thread.
struct FacePrivacyAccess {
    enum ShadeRelockPolicy: Equatable {
        case onClose
        case after(TimeInterval)
        case untilLock
    }

    private(set) var shadeUnlocked = false
    private(set) var shadeUnlockedUntil: TimeInterval?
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

    mutating func finish(
        _ request: LAContext,
        approved: Bool,
        sessionAvailable: Bool,
        shadePresented: Bool,
        relock: ShadeRelockPolicy = .onClose,
        now: TimeInterval = 0
    ) -> FaceScanReason? {
        guard context === request else { return nil }
        context = nil
        guard approved, sessionAvailable else { return nil }
        return grant(purpose, shadePresented: shadePresented, relock: relock, now: now)
    }

    /// Only an active shield or the original Shade visit can receive a camera grant.
    /// Test scans and post-login checks never open either surface.
    mutating func finishCameraMatch(
        for purpose: FaceScanReason,
        sessionAvailable: Bool,
        shieldActive: Bool,
        shadePresented: Bool,
        relock: ShadeRelockPolicy = .onClose,
        now: TimeInterval = 0
    ) -> FaceScanReason? {
        guard context == nil, sessionAvailable else { return nil }
        switch purpose {
        case .unlockShield: guard shieldActive else { return nil }
        case .unlockPrivacy: guard !shieldActive else { return nil }
        case .manual, .wakeUnlock: return nil
        }
        return grant(purpose, shadePresented: shadePresented, relock: relock, now: now)
    }

    private mutating func grant(
        _ purpose: FaceScanReason,
        shadePresented: Bool,
        relock: ShadeRelockPolicy,
        now: TimeInterval
    ) -> FaceScanReason? {
        if purpose == .unlockPrivacy {
            guard shadePresented else { return nil }
            shadeUnlocked = true
            switch relock {
            case .onClose:
                shadeUnlockedUntil = nil
            case .after(let duration) where duration > 0:
                shadeUnlockedUntil = now + duration
            case .after:
                shadeUnlockedUntil = nil
            case .untilLock:
                shadeUnlockedUntil = .infinity
            }
        }
        return purpose
    }

    mutating func cancel() {
        context?.invalidate()
        context = nil
    }

    mutating func hideShade(now: TimeInterval = 0) {
        guard shadeUnlocked else { return }
        guard let until = shadeUnlockedUntil else {
            shadeUnlocked = false
            return
        }
        if until.isFinite && now >= until {
            shadeUnlocked = false
            shadeUnlockedUntil = nil
        }
    }

    mutating func expireIfNeeded(now: TimeInterval) {
        guard shadeUnlocked, let until = shadeUnlockedUntil, until.isFinite, now >= until else { return }
        shadeUnlocked = false
        shadeUnlockedUntil = nil
    }

    mutating func applyRelockPolicy(_ relock: ShadeRelockPolicy, shadeOpen: Bool, now: TimeInterval) {
        guard shadeUnlocked else { return }
        switch relock {
        case .onClose:
            shadeUnlockedUntil = nil
            if !shadeOpen { shadeUnlocked = false }
        case .after(let duration) where duration > 0:
            shadeUnlockedUntil = now + duration
        case .after:
            shadeUnlockedUntil = nil
            if !shadeOpen { shadeUnlocked = false }
        case .untilLock:
            shadeUnlockedUntil = .infinity
        }
    }

    mutating func lock() {
        cancel()
        shadeUnlocked = false
        shadeUnlockedUntil = nil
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
