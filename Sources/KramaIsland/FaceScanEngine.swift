import AppKit
import AVFoundation
import Combine
import CoreGraphics
import Foundation
import IOKit
import LocalAuthentication
import Security
import VideoToolbox
import Vision

// MARK: - MacBook Face Security Models

enum FaceEnrollmentScene: Equatable {
    case introduction, capture, review, saving, ready, failed(String)
}

enum FaceScanPhase: Equatable {
    case idle
    case searching(statusText: String)
    case scanning(statusText: String)
    case cameraMatched
    case ownerConfirmation
    case verified(detail: String, confidence: Int?)
    case notRecognized(detail: String, lockingMac: Bool)
    case multipleFaces(count: Int)
    case noFace
    case permissionNeeded

    var isEvaluating: Bool {
        switch self {
        case .searching, .scanning: return true
        default: return false
        }
    }
}

enum FaceScanReason: Equatable {
    case wakeUnlock
    case manual
    case unlockPrivacy
    case unlockShield

    var label: String {
        switch self {
        case .wakeUnlock:    return "Wake Unlock"
        case .manual:        return "Security Scan"
        case .unlockPrivacy: return "Shade Privacy"
        case .unlockShield:  return "Privacy Shield"
        }
    }
}

enum FaceMatchStrictness: String, CaseIterable, Identifiable {
    case relaxed
    case balanced
    case strict

    var id: String { rawValue }

    var title: String {
        switch self {
        case .relaxed:  return "Standard"
        case .balanced: return "High"
        case .strict:   return "Maximum"
        }
    }

    /// Distance threshold for VNFeaturePrintObservation comparison.
    /// Revision 2 (macOS 14+) uses cosine distance (0...2); Revision 1 (macOS 13) uses L2 (~0...40).
    func featureThreshold(isRevision2: Bool) -> Float {
        if isRevision2 {
            switch self {
            case .relaxed:  return 0.84
            case .balanced: return 0.70
            case .strict:   return 0.56
            }
        } else {
            switch self {
            case .relaxed:  return 20.5
            case .balanced: return 17.0
            case .strict:   return 13.8
            }
        }
    }

    /// Maximum allowed craniofacial geometry L2 error (scale-invariant normalized landmark ratios).
    var geometryThreshold: Float {
        switch self {
        case .relaxed:  return 0.34
        case .balanced: return 0.25
        case .strict:   return 0.19
        }
    }

    static func resolve(_ raw: String) -> FaceMatchStrictness {
        FaceMatchStrictness(rawValue: raw) ?? .balanced
    }
}

struct FaceSecurityEvent: Identifiable, Codable, Equatable {
    enum Outcome: String, Codable {
        case verified
        case touchID
        case denied
        case intruderLocked
        case shoulderAlert
        case awayLocked
    }

    let id: UUID
    let date: Date
    let outcome: Outcome
    let reason: String
    let detail: String

    init(outcome: Outcome, reason: String, detail: String) {
        self.id = UUID()
        self.date = Date()
        self.outcome = outcome
        self.reason = reason
        self.detail = detail
    }
}

// MARK: - 48 kHz Studio Security Chimes

enum FaceScanChimeKind {
    case verified
    case denied
    case warning
}

/// Delicate Apple Pay / Face ID-inspired 48 kHz stereo harmonic chimes with automatic audio sleep.
final class FaceScanSound {
    static let shared = FaceScanSound()
    private static let sampleRate: Double = 48_000

    private let queue = DispatchQueue(label: "com.kramaisland.facesound", qos: .userInitiated)
    private var engine = AVAudioEngine()
    private var player = AVAudioPlayerNode()
    private var engineReady = false
    private var buffers: [FaceScanChimeKind: AVAudioPCMBuffer] = [:]
    private var idleWork: DispatchWorkItem?
    private let pcmFormat = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 2)!

    private init() {
        buffers[.verified] = Self.makeVerifiedBuffer(format: pcmFormat)
        buffers[.denied] = Self.makeDeniedBuffer(format: pcmFormat)
        buffers[.warning] = Self.makeWarningBuffer(format: pcmFormat)
        NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange,
            object: nil,
            queue: nil
        ) { [weak self] _ in
            self?.queue.async { self?.rebuildGraph() }
        }
    }

    func play(_ kind: FaceScanChimeKind) {
        guard AppSettings.shared.faceScanSoundEnabled else { return }
        guard !VolumeController.shared.isMuted else { return }
        guard let buffer = buffers[kind] else { return }

        queue.async { [weak self] in
            guard let self else { return }
            if !self.engineReady { self.rebuildGraph() }
            if !self.engine.isRunning {
                do { try self.engine.start() } catch {
                    self.rebuildGraph()
                    try? self.engine.start()
                }
            }
            guard self.engine.isRunning else { return }
            self.player.volume = 0.68
            self.player.scheduleBuffer(buffer, at: nil, options: .interrupts)
            if !self.player.isPlaying { self.player.play() }

            self.idleWork?.cancel()
            let w = DispatchWorkItem { [weak self] in
                guard let self, self.engine.isRunning else { return }
                self.engine.pause()
            }
            self.idleWork = w
            self.queue.asyncAfter(deadline: .now() + 2.0, execute: w)
        }
    }

    private func rebuildGraph() {
        idleWork?.cancel()
        idleWork = nil
        if engine.isRunning { engine.stop() }
        engine.reset()
        player = AVAudioPlayerNode()
        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: pcmFormat)
        engine.prepare()
        engineReady = true
    }

    private static func makeVerifiedBuffer(format: AVAudioFormat) -> AVAudioPCMBuffer? {
        // Silky crystalline Apple Pay / Face ID rising double-ping: F5 -> C6
        let dur = 0.62
        let count = Int(sampleRate * dur)
        var left = [Float](repeating: 0, count: count)
        var right = [Float](repeating: 0, count: count)
        let notes: [(f: Double, start: Double, decay: Double, amp: Double, pan: Double)] = [
            (698.46, 0.000, 0.16, 0.54, -0.14),
            (1046.50, 0.082, 0.28, 0.68, 0.14),
            (2093.00, 0.088, 0.14, 0.16, 0.08),
        ]
        for n in notes {
            let s0 = Int(n.start * sampleRate)
            let pAngle = (n.pan + 1) * 0.25 * .pi
            let gL = cos(pAngle), gR = sin(pAngle)
            for i in s0..<count {
                let dt = Double(i - s0) / sampleRate
                let atk = dt < 0.005 ? pow(0.5 - 0.5 * cos(.pi * dt / 0.005), 2) : 1.0
                let w = 2.0 * .pi * n.f * dt
                let v = (sin(w) * exp(-dt / n.decay) + 0.14 * sin(2 * w) * exp(-dt / (n.decay * 0.45))) * atk * n.amp
                left[i] += Float(v * gL)
                right[i] += Float(v * gR)
            }
        }
        return finishStereo(&left, &right, targetPeak: 0.62, format: format)
    }

    private static func makeDeniedBuffer(format: AVAudioFormat) -> AVAudioPCMBuffer? {
        // Firm muted security double-thud (~0.38 s)
        let dur = 0.38
        let count = Int(sampleRate * dur)
        var left = [Float](repeating: 0, count: count)
        var right = [Float](repeating: 0, count: count)
        let notes: [(f: Double, start: Double, decay: Double, amp: Double)] = [
            (220.0, 0.000, 0.065, 0.62),
            (164.8, 0.115, 0.095, 0.72),
        ]
        for n in notes {
            let s0 = Int(n.start * sampleRate)
            for i in s0..<count {
                let dt = Double(i - s0) / sampleRate
                let atk = dt < 0.004 ? pow(0.5 - 0.5 * cos(.pi * dt / 0.004), 2) : 1.0
                let w = 2.0 * .pi * n.f * dt
                let v = (sin(w) * exp(-dt / n.decay) + 0.16 * sin(2 * w) * exp(-dt / (n.decay * 0.5))) * atk * n.amp
                left[i] += Float(v)
                right[i] += Float(v)
            }
        }
        return finishStereo(&left, &right, targetPeak: 0.60, format: format)
    }

    private static func makeWarningBuffer(format: AVAudioFormat) -> AVAudioPCMBuffer? {
        // Subtle two-tone amber caution ping (~0.48 s)
        let dur = 0.48
        let count = Int(sampleRate * dur)
        var left = [Float](repeating: 0, count: count)
        var right = [Float](repeating: 0, count: count)
        let notes: [(f: Double, start: Double, decay: Double, amp: Double)] = [
            (523.25, 0.000, 0.10, 0.52),
            (466.16, 0.140, 0.16, 0.56),
        ]
        for n in notes {
            let s0 = Int(n.start * sampleRate)
            for i in s0..<count {
                let dt = Double(i - s0) / sampleRate
                let atk = dt < 0.005 ? pow(0.5 - 0.5 * cos(.pi * dt / 0.005), 2) : 1.0
                let w = 2.0 * .pi * n.f * dt
                let v = (sin(w) * exp(-dt / n.decay) + 0.12 * sin(2 * w) * exp(-dt / (n.decay * 0.5))) * atk * n.amp
                left[i] += Float(v)
                right[i] += Float(v)
            }
        }
        return finishStereo(&left, &right, targetPeak: 0.56, format: format)
    }

    private static func finishStereo(_ left: inout [Float], _ right: inout [Float], targetPeak: Float, format: AVAudioFormat) -> AVAudioPCMBuffer? {
        guard !left.isEmpty else { return nil }
        let mL = left.reduce(0, +) / Float(left.count)
        let mR = right.reduce(0, +) / Float(right.count)
        var peak: Float = 0
        for i in left.indices {
            left[i] -= mL; right[i] -= mR
            peak = max(peak, max(abs(left[i]), abs(right[i])))
        }
        if peak > 0.0001 {
            let g = targetPeak / peak
            for i in left.indices { left[i] *= g; right[i] *= g }
        }
        let fIn = min(left.count / 8, Int(sampleRate * 0.0015))
        for j in 0..<fIn {
            let w = Float(0.5 * (1.0 - cos(.pi * Double(j) / Double(max(1, fIn - 1)))))
            left[j] *= w; right[j] *= w
        }
        left[0] = 0; right[0] = 0
        let fOut = min(left.count / 4, Int(sampleRate * 0.018))
        let start = left.count - fOut
        for j in 0..<fOut {
            let w = Float(0.5 * (1.0 + cos(.pi * Double(j) / Double(max(1, fOut - 1)))))
            left[start + j] *= w; right[start + j] *= w
        }
        left[left.count - 1] = 0; right[right.count - 1] = 0

        let count = AVAudioFrameCount(left.count)
        guard let buf = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: count),
              let ch = buf.floatChannelData, format.channelCount >= 2 else { return nil }
        buf.frameLength = count
        left.withUnsafeBufferPointer { if let p = $0.baseAddress { ch[0].update(from: p, count: left.count) } }
        right.withUnsafeBufferPointer { if let p = $0.baseAddress { ch[1].update(from: p, count: right.count) } }
        return buf
    }
}

// MARK: - Keychain-Encrypted Biometric Profile (Zero Photos Saved)

@objc(KramaStoredFaceProfile)
final class StoredFaceProfile: NSObject, NSSecureCoding {
    static var supportsSecureCoding: Bool { true }

    let setupVersion: Int
    let revision: Int
    let observations: [VNFeaturePrintObservation]
    let geometryVectors: [[NSNumber]]
    let enrolledAt: Date

    init(revision: Int, observations: [VNFeaturePrintObservation], geometryVectors: [[Float]], enrolledAt: Date = Date()) {
        self.setupVersion = 1
        self.revision = revision
        self.observations = observations
        self.geometryVectors = geometryVectors.map { $0.map { NSNumber(value: $0) } }
        self.enrolledAt = enrolledAt
    }

    required init?(coder: NSCoder) {
        setupVersion = coder.containsValue(forKey: "setupVersion") ? coder.decodeInteger(forKey: "setupVersion") : 0
        self.revision = coder.decodeInteger(forKey: "revision")
        let obsClasses: [AnyClass] = [NSArray.self, VNFeaturePrintObservation.self]
        guard let obs = coder.decodeObject(of: obsClasses, forKey: "observations") as? [VNFeaturePrintObservation],
              !obs.isEmpty else { return nil }
        self.observations = obs
        let geoClasses: [AnyClass] = [NSArray.self, NSNumber.self]
        self.geometryVectors = (coder.decodeObject(of: geoClasses, forKey: "geometryVectors") as? [[NSNumber]]) ?? []
        self.enrolledAt = (coder.decodeObject(of: NSDate.self, forKey: "enrolledAt") as Date?) ?? Date()
    }

    func encode(with coder: NSCoder) {
        coder.encode(setupVersion, forKey: "setupVersion")
        coder.encode(revision, forKey: "revision")
        coder.encode(observations, forKey: "observations")
        coder.encode(geometryVectors, forKey: "geometryVectors")
        coder.encode(enrolledAt as NSDate, forKey: "enrolledAt")
    }

    var usable: Bool {
        setupVersion == 1 && (revision == 1 || revision == 2)
            && observations.count == FaceSetupSequence<FaceSample>.requiredCount
            && observations.allSatisfy { $0.requestRevision == revision }
            && geometryVectors.count == observations.count
            && geometryVectors.allSatisfy { FaceSamplePolicy.valid($0.map(\.floatValue)) }
    }
}

private struct FaceSample {
    let print: VNFeaturePrintObservation
    let geometry: [Float]

    func matches(_ stored: VNFeaturePrintObservation, geometry storedGeometry: [Float],
                 strictness: FaceMatchStrictness) -> Bool {
        var distance: Float = .infinity
        guard print.requestRevision == stored.requestRevision,
              (try? print.computeDistance(&distance, to: stored)) != nil else { return false }
        return FaceSamplePolicy.matches(geometry, stored: storedGeometry, featureDistance: distance,
                                        revision: print.requestRevision, strictness: strictness)
    }
}

/// On-device camera matching and macOS owner authentication:
/// - Single-face guided setup with paired image prints and landmark measurements
/// - Steady camera matching with an optional gesture
/// - Automatic MacBook wake/unlock security scan + optional Intruder Auto-Lock
/// - Multi-face shoulder-surfer warning
/// - In-app Privacy Shield with direct face unlock and macOS authentication as an alternative
/// - Optional Away Auto-Lock (Presence Guard) that only pulses the camera after 15 s of idle
final class FaceScanEngine: NSObject, ObservableObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    static let shared = FaceScanEngine()

    // Live UI state
    @Published private(set) var phase: FaceScanPhase = .idle
    @Published private(set) var phaseStartedAt = Date()
    @Published private(set) var scanStartedAt = Date()
    @Published private(set) var scanProgress: Double = 0       // 0...1 calibration dial fill
    @Published private(set) var faceOffset: CGSize = .zero     // live normalized look offset (-1...1)
    @Published private(set) var faceDetectedInFrame = false
    @Published private(set) var showTouchIDFallback = false
    @Published private(set) var scanAttempt: Int = 1
    static let maxScanAttempts = 3

    // Enrollment state
    @Published private(set) var isEnrolled = false
    @Published private(set) var profileStorageNotice = ""
    @Published private(set) var hasLegacyProfile = false
    @Published private(set) var enrolledDate: Date?
    @Published private(set) var enrolledSampleCount = 0
    @Published private(set) var enrollmentScene: FaceEnrollmentScene?
    @Published private(set) var isEnrolling = false
    @Published private(set) var enrollProgress: Double = 0
    @Published private(set) var enrollStatusText = ""
    @Published private(set) var enrollFaceLocked = false
    @Published private(set) var enrollFaceBox: CGRect?
    private var pendingProfile: StoredFaceProfile?
    private var settingsAuth = FaceSettingsAuthorization()
    @Published private(set) var cameraPermissionDenied = false
    @Published private(set) var activeCameraName = ""
    @Published private(set) var enrollPreviewSession: AVCaptureSession?
    @Published private(set) var isAuthenticatingPassword = false
    @Published private(set) var passwordAuthNotice = ""

    var ownerDisplayName: String {
        let full = NSFullUserName().trimmingCharacters(in: .whitespacesAndNewlines)
        if !full.isEmpty { return full }
        let user = NSUserName().trimmingCharacters(in: .whitespacesAndNewlines)
        return user.isEmpty ? "MacBook Owner" : user
    }

    // Privacy & Security state
    @Published private var privacyAccess = FacePrivacyAccess()
    var isPrivacyUnlocked: Bool { privacyAccess.shadeUnlocked }
    var shadeAccessChanges: AnyPublisher<Bool, Never> {
        $privacyAccess.map(\.shadeUnlocked).removeDuplicates().eraseToAnyPublisher()
    }
    @Published private(set) var isShieldActive = false
    @Published private(set) var awayCountdownSeconds: Int? = nil
    @Published private(set) var auditLog: [FaceSecurityEvent] = []

    var onScanStateChanged: ((Bool) -> Void)?
    var onTouchIDPromptWillAppear: ((FaceScanReason) -> Void)?
    var presentShadeForApproval: (() -> Bool)?
    private var shadeRelockWork: DispatchWorkItem?

    private enum CaptureMode {
        case none
        case scan(reason: FaceScanReason, profile: StoredFaceProfile, generation: UInt64)
        case enroll(runID: UInt64)
        case presenceCheck
        case shieldWatch
    }

    private let captureQueue = DispatchQueue(label: "com.kramaisland.facescan.capture", qos: .userInteractive)
    private let biometricQueue = DispatchQueue(label: "com.kramaisland.facescan.biometric", qos: .userInitiated)
    private let sessionLock = NSLock()
    private var sessionGeneration: UInt64 = 0
    private var enrollRunID: UInt64 = 0
    private var session: AVCaptureSession?
    private var captureMode: CaptureMode = .none
    private(set) var activeReason: FaceScanReason = .manual
    private var lastFrameAnalyzedAt: CFTimeInterval = 0

    private func bumpSessionGeneration() -> UInt64 {
        sessionLock.lock()
        sessionGeneration &+= 1
        let g = sessionGeneration
        sessionLock.unlock()
        return g
    }

    private func currentSessionGeneration() -> UInt64 {
        sessionLock.lock()
        let g = sessionGeneration
        sessionLock.unlock()
        return g
    }

    private func bumpEnrollRunID() -> UInt64 {
        sessionLock.lock()
        enrollRunID &+= 1
        let id = enrollRunID
        sessionLock.unlock()
        return id
    }

    private func currentEnrollRunID() -> UInt64 {
        sessionLock.lock()
        let id = enrollRunID
        sessionLock.unlock()
        return id
    }

    // Profile changes are published on main. Each capture session holds an immutable snapshot.
    private var enrolledProfile: StoredFaceProfile?
    // Only touched on captureQueue. AVCapture discards late frames during Vision processing.
    private var setupSequence = FaceSetupSequence<FaceSample>()
    private var scanSequence = FaceScanSequence(requireGesture: false)
    private var scanWarmupUntil: CFTimeInterval = 0
    private var mismatchCount = 0
    private var activeTimeoutWork: DispatchWorkItem?
    private var retryScanWork: DispatchWorkItem?
    private var cameraWakeRetryWork: DispatchWorkItem?
    private var cameraWakeRetriesRemaining: Int = 0
    private var touchIDRevealWork: DispatchWorkItem?
    private var dismissWork: DispatchWorkItem?

    // Wake / sleep / lid-open / unlock, Shield Auto-Return & Away Guard timers
    private var willSleepObserver: NSObjectProtocol?
    private var screensSleepObserver: NSObjectProtocol?
    private var wakeObserver: NSObjectProtocol?
    private var screensWakeObserver: NSObjectProtocol?
    private var sessionInactiveObserver: NSObjectProtocol?
    private var sessionActiveObserver: NSObjectProtocol?
    private var screenParamsObserver: NSObjectProtocol?
    private var cameraInterruptedObserver: NSObjectProtocol?
    private var unlockObserver: NSObjectProtocol?
    private var lockObserver: NSObjectProtocol?
    private var lidNotifyPort: IONotificationPortRef?
    private var lidInterestObject: io_object_t = IO_OBJECT_NULL
    private var lastObservedLidClosed = false
    private var pendingWakeScan = false
    private var shieldArmedForSleep = false
    private var lastSleepOrLidClosedAt: CFTimeInterval = 0
    private var lastWakeSignalAt: CFTimeInterval = 0
    private var wakeSettleWork: DispatchWorkItem?
    private var lockReleasePollTimer: Timer?
    private var lockReleasePollStartedAt: CFTimeInterval = 0
    private var lastAutoScanAt: CFTimeInterval = 0
    private var lastWakeScanStartedAt: CFTimeInterval = 0
    private var awayPollTimer: Timer?
    private var awayLastPresenceAt: CFTimeInterval?
    private var awayMissingSince: CFTimeInterval?
    private var awayLastProbeAt: CFTimeInterval = 0
    private var awayProbeInFlight = false
    private var isScreenLocked = false
    private var awayCountdownTimer: Timer?
    private var awayGlobalMonitor: Any?
    private var awayLocalMonitor: Any?
    private var shieldWatchTimer: Timer?
    private var shieldGlobalInputMonitor: Any?
    private var shieldLocalInputMonitor: Any?
    private var shieldActivatedAt: CFTimeInterval = 0
    private var lastShieldScanEndedAt: CFTimeInterval = 0
    private var shieldLastProbeAt: CFTimeInterval = 0
    private var shieldProbeInFlight = false

    private static let auditDefaultsKey = "faceScanAuditLogJSON"

    private static var legacyStorageURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("KramaIsland/faceprint.bin")
    }

    private override init() {
        super.init()
        refreshCameraPermission()
        loadAuditLog()
        loadProfile()
    }

    // MARK: - Kernel Lock, Display & Lid Hardware Ground Truth

    /// Queries WindowServer's live session dictionary directly so `isScreenLocked` can never drift
    /// out of sync if macOS drops or reorders distributed lock/unlock notifications during deep sleep.
    private static func isSystemScreenLockedNow() -> Bool {
        guard let dict = CGSessionCopyCurrentDictionary() as? [String: Any] else { return true }
        if let onConsole = dict["kCGSSessionOnConsoleKey"] as? Bool, !onConsole { return true }
        if let locked = dict["CGSSessionScreenIsLocked"] as? Bool { return locked }
        if let lockedNum = dict["CGSSessionScreenIsLocked"] as? NSNumber { return lockedNum.boolValue }
        return false
    }

    /// Reads the MacBook's physical lid sensor (`AppleClamshellState`) directly from `IOPMrootDomain`.
    private static func isLidClosedNow() -> Bool {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        guard service != IO_OBJECT_NULL else { return false }
        defer { IOObjectRelease(service) }
        guard let prop = IORegistryEntryCreateCFProperty(
            service,
            "AppleClamshellState" as CFString,
            kCFAllocatorDefault,
            0
        )?.takeRetainedValue() else {
            return false
        }
        return (prop as? Bool) ?? ((prop as? NSNumber)?.boolValue ?? false)
    }

    /// True when every connected display is currently powered off / asleep (e.g. during DarkWake / Power Nap).
    private static func areAllDisplaysAsleepNow() -> Bool {
        let screens = NSScreen.screens
        guard !screens.isEmpty else { return true }
        return screens.allSatisfy { CGDisplayIsAsleep($0.displayID) != 0 }
    }

    // MARK: - Lifecycle & System Sleep / Lid / Wake / Unlock Hooks

    func startObservers() {
        isScreenLocked = Self.isSystemScreenLockedNow()
        lastObservedLidClosed = Self.isLidClosedNow()

        let wsCenter = NSWorkspace.shared.notificationCenter
        if willSleepObserver == nil {
            willSleepObserver = wsCenter.addObserver(
                forName: NSWorkspace.willSleepNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                self?.handleSleepOrLidClose(source: .systemSleep)
            }
        }
        if screensSleepObserver == nil {
            screensSleepObserver = wsCenter.addObserver(
                forName: NSWorkspace.screensDidSleepNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                self?.handleSleepOrLidClose(source: .displaySleep)
            }
        }
        if wakeObserver == nil {
            wakeObserver = wsCenter.addObserver(
                forName: NSWorkspace.didWakeNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                self?.handleWakeOrLidOpen(source: .systemWake)
            }
        }
        if screensWakeObserver == nil {
            screensWakeObserver = wsCenter.addObserver(
                forName: NSWorkspace.screensDidWakeNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                self?.handleWakeOrLidOpen(source: .displayWake)
            }
        }
        if sessionInactiveObserver == nil {
            sessionInactiveObserver = wsCenter.addObserver(
                forName: NSWorkspace.sessionDidResignActiveNotification, object: nil, queue: .main
            ) { [weak self] _ in self?.handleScreenLocked() }
        }
        if sessionActiveObserver == nil {
            sessionActiveObserver = wsCenter.addObserver(
                forName: NSWorkspace.sessionDidBecomeActiveNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                self?.handleScreenUnlocked()
            }
        }
        if screenParamsObserver == nil {
            screenParamsObserver = NotificationCenter.default.addObserver(
                forName: NSApplication.didChangeScreenParametersNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                guard let self else { return }
                self.checkLidStateTransition()
                // Keep Privacy Shield windows fitted to newly woken / reconfigured displays.
                if self.isShieldActive && !Self.isSystemScreenLockedNow() && !NSScreen.screens.isEmpty {
                    FacePrivacyShieldController.shared.show(engine: self)
                }
            }
        }
        if cameraInterruptedObserver == nil {
            cameraInterruptedObserver = NotificationCenter.default.addObserver(
                forName: AVCaptureSession.wasInterruptedNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                self?.handleCameraSessionInterrupted()
            }
        }
        if unlockObserver == nil {
            unlockObserver = DistributedNotificationCenter.default().addObserver(
                forName: Notification.Name("com.apple.screenIsUnlocked"),
                object: nil,
                queue: .main
            ) { [weak self] _ in
                self?.handleScreenUnlocked()
            }
        }
        if lockObserver == nil {
            lockObserver = DistributedNotificationCenter.default().addObserver(
                forName: Notification.Name("com.apple.screenIsLocked"),
                object: nil,
                queue: .main
            ) { [weak self] _ in
                self?.handleScreenLocked()
            }
        }

        installLidHardwareObserver()
        syncAwayGuard()
    }

    private func installLidHardwareObserver() {
        guard lidNotifyPort == nil else { return }
        let rootDomain = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        guard rootDomain != IO_OBJECT_NULL else { return }
        defer { IOObjectRelease(rootDomain) }

        guard let port = IONotificationPortCreate(kIOMainPortDefault) else { return }
        let runLoopSource = IONotificationPortGetRunLoopSource(port).takeUnretainedValue()
        CFRunLoopAddSource(CFRunLoopGetMain(), runLoopSource, .commonModes)

        let callback: IOServiceInterestCallback = { refcon, _, _, _ in
            guard let refcon else { return }
            let engine = Unmanaged<FaceScanEngine>.fromOpaque(refcon).takeUnretainedValue()
            DispatchQueue.main.async {
                engine.checkLidStateTransition()
            }
        }

        var interest: io_object_t = IO_OBJECT_NULL
        let kr = IOServiceAddInterestNotification(
            port,
            rootDomain,
            kIOGeneralInterest,
            callback,
            Unmanaged.passUnretained(self).toOpaque(),
            &interest
        )
        if kr == KERN_SUCCESS {
            lidNotifyPort = port
            lidInterestObject = interest
        } else {
            IONotificationPortDestroy(port)
        }
    }

    private func checkLidStateTransition() {
        let closed = Self.isLidClosedNow()
        guard closed != lastObservedLidClosed else { return }
        lastObservedLidClosed = closed
        if closed {
            handleSleepOrLidClose(source: .lidClosed)
        } else {
            handleWakeOrLidOpen(source: .lidOpen)
        }
    }

    private enum SleepCloseSource {
        case systemSleep
        case displaySleep
        case lidClosed
    }

    private enum WakeOpenSource {
        case systemWake
        case displayWake
        case lidOpen

        var settleDelay: TimeInterval {
            switch self {
            case .displayWake: return 0.45
            case .systemWake:  return 0.85
            case .lidOpen:     return 0.90
            }
        }
    }

    func syncAwayGuard() {
        awayPollTimer?.invalidate()
        awayPollTimer = nil
        cancelAwayCountdown()
        awayMissingSince = nil
        awayLastPresenceAt = CACurrentMediaTime()
        awayLastProbeAt = 0
        awayProbeInFlight = false

        let s = AppSettings.shared
        guard s.faceScanEnabled, s.faceScanAwayAutoLock else { return }
        let timer = Timer(timeInterval: 2.0, repeats: true) { [weak self] _ in
            self?.evaluateAwayGuardTick()
        }
        RunLoop.main.add(timer, forMode: .common)
        awayPollTimer = timer
    }

    private func handleScreenLocked() {
        cancelSettingsChanges()
        isScreenLocked = true
        wakeSettleWork?.cancel()
        wakeSettleWork = nil
        cancelScan(immediate: true)
        cancelAwayCountdown()
        // Keep an active shield armed across a system lock.
        let s = AppSettings.shared
        if s.faceScanEnabled && (s.faceScanOnWake || s.faceScanShieldOnSleep) {
            pendingWakeScan = true
        }
        awayMissingSince = nil
        awayLastPresenceAt = nil
        awayProbeInFlight = false
        privacyAccess.lock()
    }

    private func handleScreenUnlocked() {
        guard !Self.isSystemScreenLockedNow() else { return }
        stopLockReleaseWatcher()
        isScreenLocked = false
        if !isEnrolled { loadProfile() }
        let now = CACurrentMediaTime()
        awayLastPresenceAt = now
        awayMissingSince = nil

        let s = AppSettings.shared
        // On modern macOS, turning off the display or closing the lid fires `screenIsLocked`
        // immediately even when macOS's Lock Screen password delay hasn't elapsed yet; on wake,
        // WindowServer auto-fires `screenIsUnlocked` within ~1 s without asking for a password.
        // Restore KramaIsland's full-screen Privacy Shield + Dynamic Island Face Scan in that case
        // so the in-app shield can check the returning user.
        let wokeWithoutPasswordPrompt = shieldArmedForSleep
            && lastWakeSignalAt > 0
            && (now - lastWakeSignalAt) < 1.25

        if s.faceScanEnabled && s.faceScanShieldOnSleep && wokeWithoutPasswordPrompt {
            shieldArmedForSleep = false
            pendingWakeScan = false
            if phase == .idle && (now - lastWakeScanStartedAt) > 2.2 {
                lastWakeScanStartedAt = now
                if !isShieldActive {
                    activatePrivacyShield(autoScan: true, enableAutoReturn: true)
                } else {
                    shieldActivatedAt = now
                    if !NSScreen.screens.isEmpty {
                        FacePrivacyShieldController.shared.show(engine: self)
                    }
                    startShieldAutoReturnWatchers()
                    startScan(reason: .unlockShield)
                }
            }
            return
        }

        shieldArmedForSleep = false
        let shouldScan = pendingWakeScan || s.faceScanOnWake
        pendingWakeScan = false
        guard shouldScan else { return }
        handleSystemUnlockScan(delay: 0.45)
    }

    private func handleSleepOrLidClose(source: SleepCloseSource) {
        let s = AppSettings.shared
        wakeSettleWork?.cancel()
        wakeSettleWork = nil
        cancelScan(immediate: true)
        cancelSettingsChanges()
        cancelAwayCountdown()
        stopShieldAutoReturnWatchers()

        isScreenLocked = Self.isSystemScreenLockedNow()
        lastSleepOrLidClosedAt = CACurrentMediaTime()
        guard s.faceScanEnabled else { return }
        if s.faceScanShieldOnSleep || s.faceScanOnWake {
            pendingWakeScan = true
        }
        if s.faceScanShieldOnSleep {
            shieldArmedForSleep = true
        }
        privacyAccess.lock()

        // Raise the frosted Privacy Shield ahead of sleep / lid close when macOS hasn't locked
        // the screen itself (skip lid-close pre-shield only when an external monitor stays active
        // for clamshell desk mode). Camera remains completely off while asleep.
        let allowPreShield = (source != .lidClosed || NSScreen.screens.count <= 1)
        if s.faceScanShieldOnSleep && !isScreenLocked && allowPreShield {
            if !isShieldActive {
                activatePrivacyShield(autoScan: false, enableAutoReturn: false)
            }
        }
    }

    private func handleWakeOrLidOpen(source: WakeOpenSource) {
        let s = AppSettings.shared
        guard s.faceScanEnabled else { return }

        // Reconcile ground-truth lock, lid, and display sleep state directly with macOS.
        let lockedNow = Self.isSystemScreenLockedNow()
        isScreenLocked = lockedNow
        let lidClosedNow = Self.isLidClosedNow()
        lastObservedLidClosed = lidClosedNow

        // Ignore silent DarkWake / Power Nap wakes while the lid is closed and all displays are off.
        if lidClosedNow && Self.areAllDisplaysAsleepNow() {
            if s.faceScanShieldOnSleep || s.faceScanOnWake {
                pendingWakeScan = true
            }
            if s.faceScanShieldOnSleep {
                shieldArmedForSleep = true
            }
            return
        }

        lastWakeSignalAt = CACurrentMediaTime()
        if s.faceScanShieldOnSleep || s.faceScanOnWake {
            pendingWakeScan = true
        }
        if s.faceScanShieldOnSleep {
            shieldArmedForSleep = true
        }

        // If macOS's native Lock Screen / wake curtain is currently active, stay out of its way
        // and watch for unlock (both via notifications AND kernel session polling).
        if lockedNow {
            startLockReleaseWatcher()
            return
        }

        stopLockReleaseWatcher()

        // If the lid is physically closed (clamshell desk mode with an external monitor) and there is
        // no external camera, wait until the lid actually opens before starting Face Scan.
        if lidClosedNow && !hasExternalCameraAvailable() {
            return
        }

        // Shield all awake displays immediately with zero unprotected desktop flash.
        if s.faceScanShieldOnSleep {
            shieldArmedForSleep = false
            if !isShieldActive {
                activatePrivacyShield(autoScan: false, enableAutoReturn: true)
            } else {
                shieldActivatedAt = CACurrentMediaTime()
                if !NSScreen.screens.isEmpty {
                    FacePrivacyShieldController.shared.show(engine: self)
                }
                startShieldAutoReturnWatchers()
            }
        }

        // Coalesce didWake + screensDidWake + lidOpen cleanly without dropping later wake signals.
        wakeSettleWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.runSettledWakeScan()
        }
        wakeSettleWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + source.settleDelay, execute: work)
    }

    private func runSettledWakeScan() {
        wakeSettleWork = nil
        let s = AppSettings.shared
        guard s.faceScanEnabled else { return }

        let lockedNow = Self.isSystemScreenLockedNow()
        isScreenLocked = lockedNow
        if lockedNow {
            pendingWakeScan = true
            startLockReleaseWatcher()
            return
        }

        if Self.areAllDisplaysAsleepNow() {
            return
        }
        if Self.isLidClosedNow() && !hasExternalCameraAvailable() {
            return
        }

        // Avoid restarting a scan that is already actively scanning or just started seconds ago.
        if phase != .idle {
            pendingWakeScan = false
            return
        }
        let now = CACurrentMediaTime()
        guard (now - lastWakeScanStartedAt) > 2.2 else {
            pendingWakeScan = false
            return
        }

        if isShieldActive || s.faceScanShieldOnSleep {
            pendingWakeScan = false
            lastWakeScanStartedAt = now
            if !isShieldActive {
                activatePrivacyShield(autoScan: true, enableAutoReturn: true)
            } else {
                shieldActivatedAt = now
                if !NSScreen.screens.isEmpty {
                    FacePrivacyShieldController.shared.show(engine: self)
                }
                startShieldAutoReturnWatchers()
                startScan(reason: .unlockShield)
            }
        } else if s.faceScanOnWake {
            pendingWakeScan = false
            lastWakeScanStartedAt = now
            startScan(reason: .wakeUnlock)
        }
    }

    private func startLockReleaseWatcher() {
        stopLockReleaseWatcher()
        lockReleasePollStartedAt = CACurrentMediaTime()
        let timer = Timer(timeInterval: 0.35, repeats: true) { [weak self] _ in
            guard let self else { return }
            if (CACurrentMediaTime() - self.lockReleasePollStartedAt) > 180.0 {
                self.stopLockReleaseWatcher()
                return
            }
            if !Self.isSystemScreenLockedNow() {
                self.handleScreenUnlocked()
            }
        }
        timer.tolerance = 0.1
        RunLoop.main.add(timer, forMode: .common)
        lockReleasePollTimer = timer
    }

    private func stopLockReleaseWatcher() {
        lockReleasePollTimer?.invalidate()
        lockReleasePollTimer = nil
    }

    private func hasExternalCameraAvailable() -> Bool {
        let types: [AVCaptureDevice.DeviceType]
        if #available(macOS 14.0, *) {
            types = [.external]
        } else {
            types = [.externalUnknown]
        }
        return !AVCaptureDevice.DiscoverySession(deviceTypes: types, mediaType: .video, position: .unspecified).devices.isEmpty
    }

    private func handleCameraSessionInterrupted() {
        if isEnrolling {
            failEnrollment("The camera was interrupted. Start setup again.")
            return
        }
        guard phase.isEvaluating, cameraWakeRetriesRemaining > 0 else { return }
        let reason = activeReason
        cameraWakeRetriesRemaining -= 1
        phase = .searching(statusText: "Waking Camera…")
        cameraWakeRetryWork?.cancel()
        let retry = DispatchWorkItem { [weak self] in
            guard let self, self.phase.isEvaluating, !Self.isSystemScreenLockedNow() else { return }
            self.beginCameraScan(reason: reason, resetWakeRetries: false)
        }
        cameraWakeRetryWork = retry
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.70, execute: retry)
    }

    private func handleSystemUnlockScan(delay: TimeInterval) {
        let s = AppSettings.shared
        guard s.faceScanEnabled, s.faceScanOnWake else { return }
        let now = CACurrentMediaTime()
        guard (now - lastAutoScanAt) > 2.5 else { return }
        lastAutoScanAt = now

        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self else { return }
            let lockedNow = Self.isSystemScreenLockedNow()
            self.isScreenLocked = lockedNow
            guard AppSettings.shared.faceScanEnabled, AppSettings.shared.faceScanOnWake, !lockedNow else { return }
            guard !Self.areAllDisplaysAsleepNow() else { return }
            guard self.phase == .idle else { return }
            self.lastWakeScanStartedAt = CACurrentMediaTime()
            if self.isShieldActive {
                self.startScan(reason: .unlockShield)
            } else {
                self.startScan(reason: .wakeUnlock)
            }
        }
    }

    // MARK: - Public Scan, Privacy Shield & Touch ID API

    // A manual lock must stay closed while the owner is still in front of the camera.
    // Wake and away-lock callers opt into automatic scanning explicitly.
    func activatePrivacyShield(autoScan: Bool = false, enableAutoReturn: Bool = false) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.cancelScanOnMain()
            self.privacyAccess.lock()
            self.cancelSettingsChanges()
            self.isShieldActive = true
            self.shieldActivatedAt = CACurrentMediaTime()
            self.lastShieldScanEndedAt = 0
            FacePrivacyShieldController.shared.show(engine: self)
            if enableAutoReturn {
                self.startShieldAutoReturnWatchers()
            } else {
                self.stopShieldAutoReturnWatchers()
            }
            if autoScan {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.22) { [weak self] in
                    guard let self, self.isShieldActive, !self.isScreenLocked else { return }
                    self.startScan(reason: .unlockShield)
                }
            }
        }
    }

    private func dismissPrivacyShield() {
        stopShieldAutoReturnWatchers()
        isShieldActive = false
        awayLastPresenceAt = CACurrentMediaTime()
        awayMissingSince = nil
        FacePrivacyShieldController.shared.hide()
    }

    /// Watch for input or a returning face after wake or Away Auto-Lock.
    private func startShieldAutoReturnWatchers() {
        stopShieldAutoReturnWatchers()
        shieldLastProbeAt = CACurrentMediaTime()
        shieldProbeInFlight = false

        let wakeOnInput: () -> Void = { [weak self] in
            DispatchQueue.main.async {
                guard let self, self.isShieldActive, !self.isScreenLocked, self.phase == .idle else { return }
                guard (CACurrentMediaTime() - self.shieldActivatedAt) > 1.0 else { return }
                self.startScan(reason: .unlockShield)
            }
        }
        shieldGlobalInputMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.keyDown, .leftMouseDown, .rightMouseDown]) { _ in
            wakeOnInput()
        }
        shieldLocalInputMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { event in
            wakeOnInput()
            return event
        }

        let timer = Timer(timeInterval: 2.0, repeats: true) { [weak self] _ in
            self?.evaluateShieldReturnTick()
        }
        RunLoop.main.add(timer, forMode: .common)
        shieldWatchTimer = timer
    }

    private func stopShieldAutoReturnWatchers() {
        shieldWatchTimer?.invalidate()
        shieldWatchTimer = nil
        if let m = shieldGlobalInputMonitor { NSEvent.removeMonitor(m); shieldGlobalInputMonitor = nil }
        if let m = shieldLocalInputMonitor { NSEvent.removeMonitor(m); shieldLocalInputMonitor = nil }
        shieldProbeInFlight = false
    }

    private func evaluateShieldReturnTick() {
        guard AppSettings.shared.faceScanEnabled, isEnrolled, isShieldActive, !isScreenLocked,
              phase == .idle, !isEnrolling, !shieldProbeInFlight else { return }
        guard AVCaptureDevice.authorizationStatus(for: .video) == .authorized else { return }

        let now = CACurrentMediaTime()
        // Short grace period after activation or after a previous scan ended so we don't spam loops.
        guard (now - shieldActivatedAt) >= 2.2 else { return }
        if lastShieldScanEndedAt > 0, (now - lastShieldScanEndedAt) < 2.6 { return }

        // Poll every 3 s for the first 5 min so walking back unlocks instantly, then ease to 8 s to save battery.
        let elapsedShielded = now - shieldActivatedAt
        let interval: TimeInterval = elapsedShielded < 300.0 ? 3.0 : 8.0
        guard (now - shieldLastProbeAt) >= interval else { return }

        shieldLastProbeAt = now
        shieldProbeInFlight = true
        let gen = bumpSessionGeneration()
        captureQueue.async { [weak self] in
            guard let self, self.currentSessionGeneration() == gen else {
                DispatchQueue.main.async { self?.shieldProbeInFlight = false }
                return
            }
            if case .none = self.captureMode {} else {
                DispatchQueue.main.async { self.shieldProbeInFlight = false }
                return
            }
            self.lastFrameAnalyzedAt = 0
            let (ok, _) = self.startSessionOnCaptureQueue(mode: .shieldWatch, attachPreview: false)
            guard ok else {
                self.captureMode = .none
                DispatchQueue.main.async { self.shieldProbeInFlight = false }
                return
            }
            self.captureQueue.asyncAfter(deadline: .now() + 0.95) { [weak self] in
                guard let self, self.currentSessionGeneration() == gen else {
                    DispatchQueue.main.async { self?.shieldProbeInFlight = false }
                    return
                }
                if case .shieldWatch = self.captureMode {
                    self.stopSessionOnCaptureQueue()
                    DispatchQueue.main.async { self.shieldProbeInFlight = false }
                }
            }
        }
    }

    /// Real macOS Touch ID / Apple Watch / MacBook Password fallback via LocalAuthentication.
    /// Uses `.deviceOwnerAuthentication` so clicking "Use Password…" seamlessly switches to
    /// macOS's native password input instead of aborting with `LAError.userFallback`.
    func authenticateWithTouchID(for purpose: FaceScanReason? = nil) {
        precondition(Thread.isMainThread)
        guard enrollmentScene == nil, !isAuthenticatingPassword, !isScreenLocked, !Self.isSystemScreenLockedNow(),
              let context = privacyAccess.begin(for: purpose ?? activeReason) else { return }
        let requestedPurpose = purpose ?? activeReason
        activeReason = requestedPurpose
        onTouchIDPromptWillAppear?(requestedPurpose)
        stopCameraCapture()
        retryScanWork?.cancel()
        cameraWakeRetryWork?.cancel()
        activeTimeoutWork?.cancel()
        touchIDRevealWork?.cancel()
        dismissWork?.cancel()
        showTouchIDFallback = false
        phase = .ownerConfirmation
        onScanStateChanged?(true)
        NSApp.activate(ignoringOtherApps: true)
        let reason: String
        switch requestedPurpose {
        case .unlockShield: reason = "Open the KramaIsland Privacy Shield"
        case .unlockPrivacy: reason = "Show private KramaIsland Shade items"
        default: reason = "Verify your identity in KramaIsland"
        }
        let finish: (Bool, Error?) -> Void = { [weak self] success, _ in
            DispatchQueue.main.async {
                guard let self, self.privacyAccess.context === context else { return }
                let available = !self.isScreenLocked && !Self.isSystemScreenLockedNow()
                let presentShade = success && available && requestedPurpose == .unlockPrivacy
                    && self.presentShadeForApproval?() == true
                let now = CACurrentMediaTime()
                guard let authorized = self.privacyAccess.finish(
                    context,
                    approved: success,
                    sessionAvailable: available,
                    shadePresented: presentShade,
                    relock: self.currentShadeRelockPolicy,
                    now: now
                ) else {
                    self.phase = .notRecognized(detail: "Authentication incomplete", lockingMac: false)
                    self.showTouchIDFallback = true
                    self.scheduleDismiss(after: 3)
                    return
                }
                if authorized == .unlockPrivacy { self.scheduleShadeRelockIfNeeded(now: now) }
                self.finishVerification(for: authorized, outcome: .touchID, detail: "Verified by macOS")
            }
        }
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            finish(false, error)
            return
        }
        context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason, reply: finish)
    }

    private var settingsAvailable: Bool {
        !isScreenLocked && !isShieldActive && !Self.isSystemScreenLockedNow()
    }

    func cancelSettingsChanges() {
        if enrollmentScene != nil { cancelEnrollment() } else { cancelSettingsAuthentication() }
    }

    private func cancelSettingsAuthentication() {
        settingsAuth.cancel()
        isAuthenticatingPassword = false
    }

    /// Bind the result to one settings request. Leaving Settings or locking invalidates it.
    func verifyMacBookPassword(reason: String, completion: @escaping (Bool, String?) -> Void) {
        precondition(Thread.isMainThread)
        guard settingsAvailable, privacyAccess.context == nil, let ctx = settingsAuth.begin() else {
            completion(false, "Finish the current verification and try again.")
            return
        }
        isAuthenticatingPassword = true
        passwordAuthNotice = ""
        NSApp.activate(ignoringOtherApps: true)

        let finish: (Bool, Error?) -> Void = { [weak self] ok, error in
            DispatchQueue.main.async {
                guard let self, let approved = self.settingsAuth.finish(
                    ctx, approved: ok, sessionAvailable: self.settingsAvailable
                ) else { return }
                self.isAuthenticatingPassword = false
                if approved {
                    self.passwordAuthNotice = ""
                    completion(true, nil)
                } else {
                    let msg: String
                    if let laErr = error as? LAError {
                        switch laErr.code {
                        case .userCancel, .appCancel, .systemCancel:
                            msg = "Verification canceled."
                        case .authenticationFailed:
                            msg = "Verification failed. Please try again."
                        default:
                            msg = "Verify with macOS before changing Face Scan."
                        }
                    } else {
                        msg = "Verify with macOS before changing Face Scan."
                    }
                    self.passwordAuthNotice = msg
                    completion(false, msg)
                }
            }
        }

        // Use Apple's `.devicePasscode` access-control flag so macOS directly prompts for the
        // user's MacBook login password (matching System Settings ▸ Touch ID & Password).
        if let accessControl = SecAccessControlCreateWithFlags(
            kCFAllocatorDefault,
            kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
            .devicePasscode,
            nil
        ) {
            ctx.evaluateAccessControl(accessControl, operation: .useItem, localizedReason: reason) { [weak self] ok, err in
                // Fallback to `.deviceOwnerAuthentication` only if `.devicePasscode` is unsupported on this Mac.
                if !ok, let laErr = err as? LAError,
                   laErr.code == .passcodeNotSet || laErr.code == .notInteractive {
                    DispatchQueue.main.async { [weak self] in
                        guard let self, self.settingsAuth.context === ctx else { return }
                        ctx.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason, reply: finish)
                    }
                } else {
                    finish(ok, err)
                }
            }
        } else {
            var polErr: NSError?
            if ctx.canEvaluatePolicy(.deviceOwnerAuthentication, error: &polErr) {
                ctx.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason, reply: finish)
            } else {
                finish(false, polErr)
            }
        }
    }

    func showEnrollmentIntroduction() {
        guard enrollmentScene == nil, settingsAvailable, !isAuthenticatingPassword, privacyAccess.context == nil else { return }
        cancelScanOnMain()
        privacyAccess.lock()
        cancelAwayCountdown()
        passwordAuthNotice = ""
        enrollmentScene = .introduction
    }

    /// Authorize camera access for just this setup attempt.
    func startEnrollmentWithPasswordVerification() {
        guard enrollmentScene == .introduction, !isAuthenticatingPassword else { return }
        let invitation = currentEnrollRunID()
        let action = (isEnrolled || hasLegacyProfile) ? "update your enrolled Face Scan profile" : "set up MacBook Face Scan"
        verifyMacBookPassword(reason: action) { [weak self] ok, error in
            guard let self, self.currentEnrollRunID() == invitation, self.enrollmentScene == .introduction else { return }
            guard ok else {
                self.enrollmentScene = .failed(error ?? "Setup requires macOS verification.")
                return
            }
            self.cancelScanOnMain()
            self.enrollmentScene = .capture
            self.resetEnrollmentTimeout()
            self.appendAudit(
                outcome: .touchID,
                reason: "macOS verification",
                detail: self.isEnrolled ? "Authorized Face Scan update" : "Authorized Face Scan setup"
            )
            self.startEnrollment()
        }
    }

    /// Ask macOS before erasing the profile.
    func resetEnrolledFaceWithPasswordVerification() {
        guard enrollmentScene == nil else { return }
        verifyMacBookPassword(reason: "erase your enrolled Face Scan biometrics from Keychain") { [weak self] ok, _ in
            guard let self, ok else { return }
            self.resetEnrolledFace()
        }
    }

    func startScan(reason: FaceScanReason = .manual) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            if IslandState.shared?.showMirror == true, reason == .wakeUnlock { return }
            guard self.enrollmentScene == nil, !self.isAuthenticatingPassword, self.privacyAccess.context == nil,
                  !self.isScreenLocked, !Self.isSystemScreenLockedNow() else { return }
            if reason == .unlockShield && (!self.isShieldActive || !AppSettings.shared.faceScanEnabled) { return }
            if !self.isEnrolled && (reason == .wakeUnlock || reason == .unlockShield) { return }
            self.stopCameraCapture()
            let generation = self.currentSessionGeneration()

            self.activeReason = reason
            self.scanAttempt = 1
            self.retryScanWork?.cancel()
            self.retryScanWork = nil
            self.cameraWakeRetryWork?.cancel()
            self.cameraWakeRetryWork = nil
            self.dismissWork?.cancel()
            self.activeTimeoutWork?.cancel()
            self.touchIDRevealWork?.cancel()
            self.cancelAwayCountdown()

            guard self.isEnrolled else { self.beginCameraScan(reason: reason); return }
            self.refreshCameraPermission()
            let auth = AVCaptureDevice.authorizationStatus(for: .video)
            switch auth {
            case .authorized:
                self.beginCameraScan(reason: reason)
            case .notDetermined:
                AVCaptureDevice.requestAccess(for: .video) { granted in
                    DispatchQueue.main.async {
                        guard self.currentSessionGeneration() == generation, !Self.isSystemScreenLockedNow() else { return }
                        if granted {
                            self.beginCameraScan(reason: reason)
                        } else {
                            self.showPermissionNeeded()
                        }
                    }
                }
            default:
                self.showPermissionNeeded()
            }
        }
    }

    func cancelScan(immediate: Bool = false) {
        if Thread.isMainThread {
            cancelScanOnMain()
        } else {
            DispatchQueue.main.async { [weak self] in self?.cancelScanOnMain() }
        }
    }

    private func cancelScanOnMain() {
        privacyAccess.cancel()
        retryScanWork?.cancel()
        retryScanWork = nil
        cameraWakeRetryWork?.cancel()
        cameraWakeRetryWork = nil
        activeTimeoutWork?.cancel()
        activeTimeoutWork = nil
        touchIDRevealWork?.cancel()
        touchIDRevealWork = nil
        dismissWork?.cancel()
        dismissWork = nil
        stopCameraCapture()
        scanAttempt = 1
        if phase != .idle {
            phase = .idle
            faceOffset = .zero
            faceDetectedInFrame = false
            scanProgress = 0
            showTouchIDFallback = false
            onScanStateChanged?(false)
        }
    }

    private var currentShadeRelockPolicy: FacePrivacyAccess.ShadeRelockPolicy {
        let minutes = AppSettings.shared.faceScanPrivacyRelockMinutes
        if minutes < 0 { return .untilLock }
        if minutes == 0 { return .onClose }
        return .after(TimeInterval(minutes) * 60)
    }

    private func scheduleShadeRelockIfNeeded(now: TimeInterval = CACurrentMediaTime()) {
        shadeRelockWork?.cancel()
        shadeRelockWork = nil
        guard privacyAccess.shadeUnlocked, let until = privacyAccess.shadeUnlockedUntil, until.isFinite else { return }
        let delay = max(0.1, until - now)
        let work = DispatchWorkItem { [weak self] in
            self?.privacyAccess.expireIfNeeded(now: CACurrentMediaTime())
        }
        shadeRelockWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    func syncShadeRelockPolicy(shadeOpen: Bool) {
        let now = CACurrentMediaTime()
        privacyAccess.applyRelockPolicy(currentShadeRelockPolicy, shadeOpen: shadeOpen, now: now)
        scheduleShadeRelockIfNeeded(now: now)
    }

    func shadeDidClose() {
        let now = CACurrentMediaTime()
        if privacyAccess.shadeUnlocked {
            privacyAccess.hideShade(now: now)
            if !privacyAccess.shadeUnlocked {
                shadeRelockWork?.cancel()
                shadeRelockWork = nil
            }
        }
    }

    func lockPrivacyNow() {
        shadeRelockWork?.cancel()
        shadeRelockWork = nil
        if activeReason == .unlockPrivacy && phase != .idle { cancelScanOnMain() }
        privacyAccess.lock()
        Feedback.tap()
    }

    private func startEnrollment() {
        let runOnMain = { [weak self] in
            guard let self else { return }
            let invitation = self.currentEnrollRunID()
            self.refreshCameraPermission()
            let auth = AVCaptureDevice.authorizationStatus(for: .video)
            switch auth {
            case .authorized:
                self.beginCameraEnrollment()
            case .notDetermined:
                self.enrollStatusText = "Waiting for Camera permission…"
                AVCaptureDevice.requestAccess(for: .video) { granted in
                    DispatchQueue.main.async {
                        guard self.currentEnrollRunID() == invitation, self.enrollmentScene == .capture, self.settingsAvailable else { return }
                        if granted {
                            self.cameraPermissionDenied = false
                            self.beginCameraEnrollment()
                        } else {
                            self.failEnrollment("Allow camera access in System Settings, then try again.")
                            self.cameraPermissionDenied = true
                            self.enrollStatusText = "Camera access was denied. Click Open Camera Settings to allow KramaIsland."
                        }
                    }
                }
            default:
                self.failEnrollment("Allow camera access in System Settings, then try again.")
                self.cameraPermissionDenied = true
                self.enrollStatusText = "Camera access is off for KramaIsland. Allow Camera in System Settings, then try again."
            }
        }
        if Thread.isMainThread { runOnMain() } else { DispatchQueue.main.async(execute: runOnMain) }
    }

    func cancelEnrollment() {
        precondition(Thread.isMainThread)
        guard enrollmentScene != nil else { return }
        cancelSettingsAuthentication()
        activeTimeoutWork?.cancel()
        activeTimeoutWork = nil
        _ = bumpEnrollRunID()
        stopCameraCapture()
        pendingProfile = nil
        enrollmentScene = nil
        isEnrolling = false
        enrollFaceLocked = false
        enrollFaceBox = nil
        enrollPreviewSession = nil
        activeCameraName = ""
        enrollProgress = 0
        enrollStatusText = ""
    }

    private func failEnrollment(_ message: String) {
        cancelEnrollment()
        enrollmentScene = .failed(message)
    }

    private func resetEnrolledFace() {
        cancelEnrollment()
        cancelScanOnMain()
        biometricQueue.async {
            do {
                try Self.removeLegacyFile()
                try FaceProfileKeychain.owner.delete()
                DispatchQueue.main.async {
                    self.enrolledProfile = nil
                    self.isEnrolled = false
                    self.enrolledDate = nil
                    self.enrolledSampleCount = 0
                    self.privacyAccess.lock()
                    self.hasLegacyProfile = false
                    self.profileStorageNotice = ""
                    self.appendAudit(outcome: .touchID, reason: "macOS verification", detail: "Erased Face Scan profile")
                }
            } catch {
                DispatchQueue.main.async { self.profileStorageNotice = "Could not finish erasing the profile. Check Keychain access and retry." }
            }
        }
    }

    func clearAuditLog() {
        auditLog = []
        UserDefaults.standard.removeObject(forKey: Self.auditDefaultsKey)
    }

    // MARK: - Private Camera Pipelines

    /// Query the grant without starting a session or displaying a permission prompt.
    func refreshCameraPermission() {
        let status = AVCaptureDevice.authorizationStatus(for: .video)
        let denied = status == .denied || status == .restricted
        if cameraPermissionDenied != denied { cameraPermissionDenied = denied }
    }

    private func showPermissionNeeded() {
        refreshCameraPermission()
        scanStartedAt = Date()
        phaseStartedAt = Date()
        scanProgress = 0
        showTouchIDFallback = AppSettings.shared.faceScanTouchIDFallback
        phase = .permissionNeeded
        onScanStateChanged?(true)
        scheduleDismiss(after: 4.5)
    }

    private func beginCameraScan(reason: FaceScanReason, resetWakeRetries: Bool = true) {
        let now = Date()
        guard enrollmentScene == nil, !isScreenLocked, !Self.isSystemScreenLockedNow(), privacyAccess.context == nil else { return }
        guard isEnrolled, let profile = enrolledProfile else {
            phase = .notRecognized(detail: "Face Scan profile unavailable", lockingMac: false)
            phaseStartedAt = now
            privacyAccess.lock()
            showTouchIDFallback = AppSettings.shared.faceScanTouchIDFallback
            onScanStateChanged?(true)
            scheduleDismiss(after: 4)
            return
        }
        let attempt = max(1, scanAttempt)
        let isWakeFlow = (reason == .unlockShield || reason == .wakeUnlock)
        if resetWakeRetries {
            cameraWakeRetriesRemaining = isWakeFlow ? 4 : 2
        }
        cameraWakeRetryWork?.cancel()
        cameraWakeRetryWork = nil
        scanStartedAt = now
        phaseStartedAt = now
        faceOffset = .zero
        faceDetectedInFrame = false
        scanProgress = 0.08
        showTouchIDFallback = false
        let initialText: String = {
            if attempt >= Self.maxScanAttempts {
                return "Final Scan (\(attempt)/\(Self.maxScanAttempts))…"
            } else if attempt > 1 {
                return "Retrying (\(attempt)/\(Self.maxScanAttempts))…"
            }
            return "Looking for your face…"
        }()
        phase = .searching(statusText: initialText)
        onScanStateChanged?(true)

        // Only reveal Touch ID fallback early during the 3rd (final) attempt if it takes > 2.4 s
        touchIDRevealWork?.cancel()
        touchIDRevealWork = nil
        if AppSettings.shared.faceScanTouchIDFallback, attempt >= Self.maxScanAttempts {
            let reveal = DispatchWorkItem { [weak self] in
                guard let self else { return }
                if self.phase.isEvaluating {
                    self.showTouchIDFallback = true
                }
            }
            touchIDRevealWork = reveal
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.4, execute: reveal)
        }

        let warmupDuration: TimeInterval = isWakeFlow ? 0.70 : 0.45
        let timeoutDuration: TimeInterval = 10

        let gen = bumpSessionGeneration()
        captureQueue.async { [weak self] in
            guard let self, self.currentSessionGeneration() == gen else { return }
            self.scanSequence = FaceScanSequence(requireGesture: AppSettings.shared.faceScanRequireGesture)
            // Give MacBook Pro camera time for cold ISP wake & auto-exposure before counting mismatch frames
            self.scanWarmupUntil = CACurrentMediaTime() + warmupDuration
            self.mismatchCount = 0
            self.lastFrameAnalyzedAt = 0
            let (ok, _) = self.startSessionOnCaptureQueue(mode: .scan(reason: reason, profile: profile, generation: gen), attachPreview: false)
            if !ok {
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.currentSessionGeneration() == gen else { return }
                    // Right after lid-open or sleep wake, Apple Silicon's FaceTime HD camera ISP can
                    // take 0.6–2.4 s to re-enumerate. Retry smoothly instead of aborting immediately!
                    if AVCaptureDevice.authorizationStatus(for: .video) == .authorized,
                       self.cameraWakeRetriesRemaining > 0,
                       !Self.isSystemScreenLockedNow() {
                        self.cameraWakeRetriesRemaining -= 1
                        self.phase = .searching(statusText: "Waking Camera…")
                        let retry = DispatchWorkItem { [weak self] in
                            guard let self, !self.isEnrolling, !Self.isSystemScreenLockedNow() else { return }
                            self.beginCameraScan(reason: reason, resetWakeRetries: false)
                        }
                        self.cameraWakeRetryWork = retry
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.65, execute: retry)
                        return
                    }
                    self.phase = .permissionNeeded
                    self.phaseStartedAt = Date()
                    self.scheduleDismiss(after: 3.5)
                }
                return
            }
            DispatchQueue.main.async { [weak self] in
                guard let self, self.currentSessionGeneration() == gen else { return }
                let timeout = DispatchWorkItem { [weak self] in
                    guard let self, self.currentSessionGeneration() == gen else { return }
                    self.finishScanWithNoFace()
                }
                self.activeTimeoutWork = timeout
                DispatchQueue.main.asyncAfter(deadline: .now() + timeoutDuration, execute: timeout)
            }
        }
    }

    private func beginCameraEnrollment() {
        guard settingsAvailable, enrollmentScene == .capture else { return }
        isEnrolling = true
        enrollStatusText = "Opening camera…"
        let gen = bumpSessionGeneration()
        let runID = currentEnrollRunID()
        captureQueue.async { [weak self] in
            guard let self, self.currentSessionGeneration() == gen else { return }
            self.lastFrameAnalyzedAt = 0
            let (ok, message) = self.startSessionOnCaptureQueue(mode: .enroll(runID: runID), attachPreview: true)
            if !ok {
                DispatchQueue.main.async {
                    guard self.currentEnrollRunID() == runID else { return }
                    self.failEnrollment(message ?? "Camera unavailable")
                }
            }
        }
    }

    private func resetEnrollmentTimeout() {
        activeTimeoutWork?.cancel()
        let runID = currentEnrollRunID()
        let timeout = DispatchWorkItem { [weak self] in
            guard let self, self.currentEnrollRunID() == runID else { return }
            self.failEnrollment("Setup timed out. Try again in good light.")
        }
        activeTimeoutWork = timeout
        DispatchQueue.main.asyncAfter(deadline: .now() + 60, execute: timeout)
    }

    private func startSessionOnCaptureQueue(mode: CaptureMode, attachPreview: Bool) -> (Bool, String?) {
        stopSessionOnCaptureQueue()

        let deviceTypes: [AVCaptureDevice.DeviceType]
        if #available(macOS 14.0, *) {
            deviceTypes = [.builtInWideAngleCamera, .external]
        } else {
            deviceTypes = [.builtInWideAngleCamera, .externalUnknown]
        }
        let discovery = AVCaptureDevice.DiscoverySession(
            deviceTypes: deviceTypes,
            mediaType: .video,
            position: .unspecified
        )
        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front)
            ?? discovery.devices.first(where: { $0.position == .front })
            ?? discovery.devices.first
            ?? AVCaptureDevice.default(for: .video)
        else {
            return (false, "No camera detected on this MacBook.")
        }

        let input: AVCaptureDeviceInput
        do {
            input = try AVCaptureDeviceInput(device: device)
        } catch {
            return (false, "Unable to access \(device.localizedName): \(error.localizedDescription)")
        }

        let cap = AVCaptureSession()
        cap.beginConfiguration()
        if cap.canSetSessionPreset(.vga640x480) {
            cap.sessionPreset = .vga640x480
        } else {
            cap.sessionPreset = .medium
        }
        guard cap.canAddInput(input) else {
            cap.commitConfiguration()
            return (false, "Could not attach \(device.localizedName) to capture session.")
        }
        cap.addInput(input)

        let output = AVCaptureVideoDataOutput()
        output.alwaysDiscardsLateVideoFrames = true
        output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
        output.setSampleBufferDelegate(self, queue: captureQueue)
        guard cap.canAddOutput(output) else {
            cap.commitConfiguration()
            return (false, "Could not initialize video stream for Face Scan.")
        }
        cap.addOutput(output)
        cap.commitConfiguration()

        captureMode = mode
        session = cap
        let camName = device.localizedName
        if attachPreview, case .enroll(let runID) = mode {
            DispatchQueue.main.async { [weak self] in
                guard let self, self.isEnrolling, self.currentEnrollRunID() == runID else { return }
                self.activeCameraName = camName
                self.enrollPreviewSession = cap
            }
        }
        cap.startRunning()
        guard cap.isRunning else {
            captureMode = .none
            session = nil
            return (false, "Camera is waking up…")
        }
        return (true, nil)
    }

    private func stopCameraCapture() {
        let stopGen = bumpSessionGeneration()
        captureQueue.async { [weak self] in
            guard let self, self.currentSessionGeneration() == stopGen else { return }
            self.stopSessionOnCaptureQueue()
        }
    }

    private func stopSessionOnCaptureQueue() {
        setupSequence.reset()
        captureMode = .none
        if let s = session {
            if s.isRunning { s.stopRunning() }
            session = nil
        }
    }

    // MARK: - Serial on-device Vision analysis

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        let now = CACurrentMediaTime()
        guard session?.outputs.contains(where: { $0 === output }) == true else { return }
        let minInterval: CFTimeInterval = {
            switch captureMode {
            case .enroll:        return 0.12
            case .scan:          return 0.075
            case .presenceCheck: return 0.10
            case .shieldWatch:   return 0.08
            case .none:          return 1.0
            }
        }()
        guard (now - lastFrameAnalyzedAt) >= minInterval else { return }
        lastFrameAnalyzedAt = now

        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }

        switch captureMode {
        case .none:
            return
        case .scan(let reason, let profile, let generation):
            processScanFrame(pixelBuffer: pixelBuffer, reason: reason, profile: profile, generation: generation, now: now)
        case .enroll(let runID):
            processEnrollFrame(pixelBuffer: pixelBuffer, now: now, runID: runID)
        case .presenceCheck:
            processPresenceFrame(pixelBuffer: pixelBuffer)
        case .shieldWatch:
            processShieldWatchFrame(pixelBuffer: pixelBuffer)
        }
    }

    /// Detect all face rectangles and the head pose used by guided setup.
    private func detectFaceRects(in pixelBuffer: CVPixelBuffer) -> [VNFaceObservation] {
        let req = VNDetectFaceRectanglesRequest()
        req.revision = VNDetectFaceRectanglesRequestRevision3
        let handler = VNImageRequestHandler(cvPixelBuffer: pixelBuffer, orientation: .up, options: [:])
        try? handler.perform([req])
        let faces = req.results ?? []
        return faces.sorted {
            ($0.boundingBox.width * $0.boundingBox.height) > ($1.boundingBox.width * $1.boundingBox.height)
        }
    }

    /// Convert the current camera buffer for cropping by Vision.
    private func makeCGImage(from pixelBuffer: CVPixelBuffer) -> CGImage? {
        var cg: CGImage?
        let status = VTCreateCGImageFromCVPixelBuffer(pixelBuffer, options: nil, imageOut: &cg)
        return status == noErr ? cg : nil
    }

    /// Maps Vision's normalized bottom-left unmirrored `boundingBox` into the exact `[0...1]` top-left
    /// coordinates of our horizontally mirrored `resizeAspectFill` 1:1 circular preview viewport.
    private func mirroredSquareRect(for visionBox: CGRect, pixelWidth: Int, pixelHeight: Int) -> CGRect {
        let fw = CGFloat(max(1, pixelWidth))
        let fh = CGFloat(max(1, pixelHeight))
        let mx = 1.0 - visionBox.maxX
        let my = 1.0 - visionBox.maxY
        let mw = visionBox.width
        let mh = visionBox.height
        if fw > fh {
            let scale = fw / fh
            let offsetX = (scale - 1.0) * 0.5
            return CGRect(x: mx * scale - offsetX, y: my, width: mw * scale, height: mh)
        } else if fh > fw {
            let scale = fh / fw
            let offsetY = (scale - 1.0) * 0.5
            return CGRect(x: mx, y: my * scale - offsetY, width: mw, height: mh * scale)
        }
        return CGRect(x: mx, y: my, width: mw, height: mh)
    }

    private func geometryVector(for face: VNFaceObservation) -> [Float]? {
        guard let lm = face.landmarks,
              let leftEye = lm.leftEye,
              let rightEye = lm.rightEye,
              let nose = lm.nose,
              let outerLips = lm.outerLips else { return nil }

        func centroid(_ region: VNFaceLandmarkRegion2D) -> CGPoint? {
            let pts = region.normalizedPoints
            guard !pts.isEmpty else { return nil }
            let sx = pts.reduce(0.0) { $0 + $1.x }
            let sy = pts.reduce(0.0) { $0 + $1.y }
            return CGPoint(x: sx / CGFloat(pts.count), y: sy / CGFloat(pts.count))
        }
        func spanX(_ region: VNFaceLandmarkRegion2D) -> CGFloat {
            let xs = region.normalizedPoints.map(\.x)
            guard let lo = xs.min(), let hi = xs.max() else { return 0 }
            return hi - lo
        }

        guard let le = centroid(leftEye), let re = centroid(rightEye),
              let nc = centroid(nose), let mc = centroid(outerLips) else { return nil }

        let iod = hypot(re.x - le.x, re.y - le.y)
        guard iod > 0.08 else { return nil }

        let eyeMid = CGPoint(x: (le.x + re.x) / 2, y: (le.y + re.y) / 2)
        let eyeToNose = hypot(nc.x - eyeMid.x, nc.y - eyeMid.y) / iod
        let eyeToMouth = hypot(mc.x - eyeMid.x, mc.y - eyeMid.y) / iod
        let noseToMouth = hypot(mc.x - nc.x, mc.y - nc.y) / iod
        let mouthWidth = spanX(outerLips) / iod
        let noseWidth = spanX(nose) / iod
        let eyeWidth = ((spanX(leftEye) + spanX(rightEye)) / 2) / iod
        return [Float(eyeToNose), Float(eyeToMouth), Float(noseToMouth), Float(mouthWidth), Float(noseWidth), Float(eyeWidth)]
    }

    private func mouthOpenness(of face: VNFaceObservation, imageSize: CGSize) -> CGFloat? {
        guard let landmarks = face.landmarks,
              let inner = landmarks.innerLips, let outer = landmarks.outerLips,
              let left = landmarks.leftEye, let right = landmarks.rightEye else { return nil }
        func center(_ eye: VNFaceLandmarkRegion2D) -> CGPoint? {
            let points = eye.pointsInImage(imageSize: imageSize)
            guard !points.isEmpty else { return nil }
            let count = CGFloat(points.count)
            return CGPoint(x: points.reduce(0) { $0 + $1.x } / count,
                           y: points.reduce(0) { $0 + $1.y } / count)
        }
        guard let leftEye = center(left), let rightEye = center(right) else { return nil }
        return FaceGestureChallenge.openness(inner: inner.pointsInImage(imageSize: imageSize),
                                             outer: outer.pointsInImage(imageSize: imageSize),
                                             leftEye: leftEye, rightEye: rightEye)
    }

    private func computeFaceFeaturePrint(in cgImage: CGImage, boundingBox: CGRect, preferredRevision: Int? = nil) -> VNFeaturePrintObservation? {
        let imgW = CGFloat(cgImage.width)
        let imgH = CGFloat(cgImage.height)
        let w = boundingBox.width * imgW
        let h = boundingBox.height * imgH
        let padX = w * 0.14
        let padY = h * 0.16
        let cropRect = CGRect(
            x: boundingBox.minX * imgW - padX,
            y: (1.0 - boundingBox.maxY) * imgH - padY,
            width: w + padX * 2,
            height: h + padY * 2
        ).intersection(CGRect(x: 0, y: 0, width: imgW, height: imgH)).integral
        guard cropRect.width >= 36, cropRect.height >= 36,
              let cropped = cgImage.cropping(to: cropRect) else { return nil }

        let req = VNGenerateImageFeaturePrintRequest()
        if let pref = preferredRevision {
            req.revision = pref
        } else if #available(macOS 14.0, *) {
            req.revision = VNGenerateImageFeaturePrintRequestRevision2
        } else {
            req.revision = VNGenerateImageFeaturePrintRequestRevision1
        }

        let handler = VNImageRequestHandler(cgImage: cropped, orientation: .up, options: [:])
        try? handler.perform([req])
        return req.results?.first as? VNFeaturePrintObservation
    }

    private func makeSample(_ pixelBuffer: CVPixelBuffer, face: VNFaceObservation, revision: Int? = nil) -> FaceSample? {
        guard let geometry = geometryVector(for: face), FaceSamplePolicy.valid(geometry),
              let image = makeCGImage(from: pixelBuffer),
              let print = computeFaceFeaturePrint(in: image, boundingBox: face.boundingBox,
                                                       preferredRevision: revision) else { return nil }
        return FaceSample(print: print, geometry: geometry)
    }

    private func processScanFrame(pixelBuffer: CVPixelBuffer, reason: FaceScanReason, profile: StoredFaceProfile,
                                  generation: UInt64, now: CFTimeInterval) {
        guard currentSessionGeneration() == generation else { return }
        let request = VNDetectFaceLandmarksRequest()
        let handler = VNImageRequestHandler(cvPixelBuffer: pixelBuffer, orientation: .up)
        try? handler.perform([request])
        let faces = request.results ?? []
        guard faces.count == 1, let face = faces.first, face.boundingBox.width >= 0.10,
              let sample = makeSample(pixelBuffer, face: face, revision: profile.revision) else {
            scanSequence.reset()
            mismatchCount = 0
            if faces.count > 1 && AppSettings.shared.faceScanShoulderAlert {
                stopSessionOnCaptureQueue()
                finishScanShoulderAlert(count: faces.count, generation: generation)
                return
            }
            let hint = faces.isEmpty ? "Face the camera" : (faces.count > 1 ? "Only one face, please" : "Move closer in good light")
            DispatchQueue.main.async {
                guard self.currentSessionGeneration() == generation, self.phase.isEvaluating else { return }
                self.faceDetectedInFrame = faces.count == 1
                self.faceOffset = .zero
                self.scanProgress = 0.08
                self.phase = .searching(statusText: hint)
            }
            return
        }

        let strictness = FaceMatchStrictness.resolve(AppSettings.shared.faceScanStrictness)
        let matched = zip(profile.observations, profile.geometryVectors).contains { print, vector in
            sample.matches(print, geometry: vector.map(\.floatValue), strictness: strictness)
        }
        let box = face.boundingBox
        if matched {
            mismatchCount = 0
            let size = CGSize(width: CVPixelBufferGetWidth(pixelBuffer), height: CVPixelBufferGetHeight(pixelBuffer))
            if scanSequence.observeMatch(box: box, openness: mouthOpenness(of: face, imageSize: size), at: now) {
                stopSessionOnCaptureQueue()
                finishCameraMatch(reason: reason, generation: generation)
                return
            }
        } else {
            scanSequence.reset()
            if now >= scanWarmupUntil { mismatchCount += 1 }
            if mismatchCount >= 8 {
                stopSessionOnCaptureQueue()
                finishScanNotRecognized(reason: reason, generation: generation)
                return
            }
        }

        let prompt = matched ? scanSequence.prompt : "Look straight ahead"
        let progress = scanSequence.progress
        DispatchQueue.main.async {
            guard self.currentSessionGeneration() == generation, self.phase.isEvaluating else { return }
            self.faceDetectedInFrame = true
            self.faceOffset = CGSize(width: (0.5 - box.midX) * 2, height: (0.5 - box.midY) * 2)
            self.scanProgress = progress
            self.phase = .scanning(statusText: prompt)
        }
    }

    private func processEnrollFrame(pixelBuffer: CVPixelBuffer, now: CFTimeInterval, runID: UInt64) {
        guard currentEnrollRunID() == runID else { return }
        let faces = detectFaceRects(in: pixelBuffer)
        let face = faces.count == 1 ? faces.first : nil
        let box = face.map {
            mirroredSquareRect(for: $0.boundingBox, pixelWidth: CVPixelBufferGetWidth(pixelBuffer),
                               pixelHeight: CVPixelBufferGetHeight(pixelBuffer))
        }
        let status = setupSequence.observe(faceCount: faces.count, box: box ?? .zero,
                                           yaw: face?.yaw?.doubleValue, at: now, sample: {
            guard let face else { return nil }
            let request = VNDetectFaceLandmarksRequest()
            request.inputFaceObservations = [face]
            let handler = VNImageRequestHandler(cvPixelBuffer: pixelBuffer, orientation: .up)
            guard (try? handler.perform([request])) != nil, let detected = request.results?.first else { return nil }
            return self.makeSample(pixelBuffer, face: detected)
        }, matches: { anchor, candidate in
            candidate.matches(anchor.print, geometry: anchor.geometry, strictness: .balanced)
        })
        let progress = setupSequence.progress
        if setupSequence.complete, let first = setupSequence.samples.first {
            let profile = StoredFaceProfile(revision: first.print.requestRevision,
                                            observations: setupSequence.samples.map(\.print),
                                            geometryVectors: setupSequence.samples.map(\.geometry))
            stopSessionOnCaptureQueue()
            DispatchQueue.main.async {
                guard self.currentEnrollRunID() == runID, self.isEnrolling else { return }
                guard profile.usable, self.settingsAvailable else {
                    self.failEnrollment("Could not verify the capture. Start setup again.")
                    return
                }
                self.isEnrolling = false
                self.enrollProgress = 1
                self.enrollStatusText = "Capture complete"
                self.enrollPreviewSession = nil
                self.pendingProfile = profile
                self.enrollmentScene = .review
                self.resetEnrollmentTimeout()
            }
            return
        }
        DispatchQueue.main.async {
            guard self.currentEnrollRunID() == runID, self.isEnrolling else { return }
            self.enrollFaceLocked = progress > 0
            self.enrollFaceBox = box
            self.enrollProgress = progress
            self.enrollStatusText = status
        }
    }

    func confirmEnrollment() {
        guard enrollmentScene == .review, !isAuthenticatingPassword, let profile = pendingProfile else { return }
        let runID = currentEnrollRunID()
        verifyMacBookPassword(reason: "save the new Face Scan profile in Keychain") { [weak self] ok, error in
            guard let self, self.currentEnrollRunID() == runID, self.enrollmentScene == .review else { return }
            guard ok, self.settingsAvailable else {
                self.failEnrollment(error ?? "macOS verification is required to save your face.")
                return
            }
            self.activeTimeoutWork?.cancel()
            self.pendingProfile = nil
            self.enrollmentScene = .saving
            self.biometricQueue.async { self.saveProfile(profile, runID: runID) }
        }
    }

    private func saveProfile(_ profile: StoredFaceProfile, runID: UInt64) {
        do {
            let data = try NSKeyedArchiver.archivedData(withRootObject: profile, requiringSecureCoding: true)
            guard currentEnrollRunID() == runID else { return }
            try FaceProfileKeychain.owner.save(data)
        } catch {
            DispatchQueue.main.async {
                guard self.currentEnrollRunID() == runID else { return }
                self.failEnrollment("Could not save to Keychain. Unlock your login keychain and try again.")
            }
            return
        }
        let cleanupFailed = (try? Self.removeLegacyFile()) == nil
        DispatchQueue.main.async { [self] in
            self.enrolledProfile = profile
            self.isEnrolled = true
            self.hasLegacyProfile = cleanupFailed
            self.profileStorageNotice = cleanupFailed ? "Profile saved. A legacy file could not be removed." : ""
            self.enrolledDate = profile.enrolledAt
            self.enrolledSampleCount = profile.observations.count
            self.privacyAccess.lock()
            self.appendAudit(outcome: .touchID, reason: "Face Scan", detail: "Saved profile after macOS verification")
            guard self.currentEnrollRunID() == runID else { return }
            self.enrollStatusText = ""
            self.enrollmentScene = .ready
            FaceScanSound.shared.play(.verified)
            Feedback.tap()
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
                guard let self, self.currentEnrollRunID() == runID, self.enrollmentScene == .ready else { return }
                self.cancelEnrollment()
            }
        }
    }

    // MARK: - Scan Completion Helpers

    private func finishVerification(for reason: FaceScanReason, outcome: FaceSecurityEvent.Outcome, detail: String) {
        if reason == .unlockShield { dismissPrivacyShield() }
        phaseStartedAt = Date()
        phase = .verified(detail: detail, confidence: nil)
        scanProgress = 1
        appendAudit(outcome: outcome, reason: reason.label, detail: detail)
        FaceScanSound.shared.play(.verified)
        scheduleDismiss(after: 1.15)
    }

    private func finishCameraMatch(reason: FaceScanReason, generation: UInt64) {
        DispatchQueue.main.async { [weak self] in
            guard let self, self.phase.isEvaluating, self.activeReason == reason,
                  self.currentSessionGeneration() == generation else { return }
            guard self.isEnrolled, self.enrollmentScene == nil, self.privacyAccess.context == nil,
                  !self.isScreenLocked, !Self.isSystemScreenLockedNow(), !Self.areAllDisplaysAsleepNow() else {
                self.cancelScanOnMain()
                return
            }
            self.retryScanWork?.cancel()
            self.retryScanWork = nil
            self.activeTimeoutWork?.cancel()
            self.activeTimeoutWork = nil
            self.touchIDRevealWork?.cancel()
            self.touchIDRevealWork = nil
            self.scanAttempt = 1
            self.showTouchIDFallback = false
            self.scanProgress = 1
            self.phaseStartedAt = Date()
            if reason == .manual || reason == .wakeUnlock {
                self.phase = .cameraMatched
                self.appendAudit(outcome: .verified, reason: reason.label, detail: "Camera profile matched")
                self.scheduleDismiss(after: 1.3)
                return
            }

            let settings = AppSettings.shared
            let enabled = settings.faceScanEnabled && (reason != .unlockPrivacy || settings.faceScanPrivacyLock)
            // Returning the Shade changes IslandState. Do this outside the mutating access call.
            let presented = enabled && reason == .unlockPrivacy && !self.isShieldActive
                && self.presentShadeForApproval?() == true
            let now = CACurrentMediaTime()
            guard let authorized = self.privacyAccess.finishCameraMatch(
                for: reason,
                sessionAvailable: enabled,
                shieldActive: self.isShieldActive,
                shadePresented: presented,
                relock: self.currentShadeRelockPolicy,
                now: now
            ) else {
                self.cancelScanOnMain()
                return
            }
            if authorized == .unlockPrivacy { self.scheduleShadeRelockIfNeeded(now: now) }
            self.finishVerification(for: authorized, outcome: .verified, detail: "Unlocked with Face Scan")
        }
    }

    private func finishScanNotRecognized(reason: FaceScanReason, generation: UInt64) {
        DispatchQueue.main.async { [weak self] in
            guard let self, self.currentSessionGeneration() == generation, self.phase.isEvaluating else { return }
            self.activeTimeoutWork?.cancel()
            self.activeTimeoutWork = nil
            self.touchIDRevealWork?.cancel()
            self.touchIDRevealWork = nil
            self.retryScanWork?.cancel()
            self.retryScanWork = nil

            let attempt = self.scanAttempt
            FaceScanSound.shared.play(.denied)
            if AppSettings.shared.haptics {
                NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
            }

            // Allow 3 full Face Scan attempts before switching to Touch ID / Password or locking macOS.
            if attempt < Self.maxScanAttempts {
                self.showTouchIDFallback = false
                self.phaseStartedAt = Date()
                self.phase = .notRecognized(
                    detail: "Try Again (\(attempt)/\(Self.maxScanAttempts))",
                    lockingMac: false
                )
                let retry = DispatchWorkItem { [weak self] in
                    guard let self, !self.isScreenLocked, !self.isEnrolling else { return }
                    self.scanAttempt = attempt + 1
                    self.beginCameraScan(reason: reason)
                }
                self.retryScanWork = retry
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.95, execute: retry)
                return
            }

            // All 3 Face Scan attempts failed -> escalate to macOS Lock or Touch ID / Password
            let shouldLockMac = AppSettings.shared.faceScanLockOnIntruder && self.isEnrolled && reason != .manual
            let allowTouchID = AppSettings.shared.faceScanTouchIDFallback && !shouldLockMac
            self.showTouchIDFallback = allowTouchID
            self.phaseStartedAt = Date()
            self.phase = .notRecognized(
                detail: shouldLockMac
                    ? "Not Recognized (3/3)"
                    : (allowTouchID ? "Use Touch ID / Password" : "Not Recognized (3/3)"),
                lockingMac: shouldLockMac
            )
            self.appendAudit(
                outcome: shouldLockMac ? .intruderLocked : .denied,
                reason: reason.label,
                detail: shouldLockMac
                    ? "Three failed scans. Lock scheduled."
                    : "Face did not match owner (3/3 attempts)"
            )

            if shouldLockMac {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.15) { [weak self] in
                    self?.cancelScan(immediate: true)
                    QuickSystem.lockScreen()
                }
            } else if allowTouchID && (reason == .unlockShield || reason == .unlockPrivacy) {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.55) { [weak self] in
                    guard let self, self.currentSessionGeneration() == generation, self.phase != .idle else { return }
                    self.authenticateWithTouchID(for: reason)
                }
                self.scheduleDismiss(after: 4.0)
            } else {
                self.scheduleDismiss(after: 2.8)
            }
        }
    }

    private func finishScanShoulderAlert(count: Int, generation: UInt64) {
        DispatchQueue.main.async { [weak self] in
            guard let self, self.currentSessionGeneration() == generation, self.phase.isEvaluating else { return }
            self.retryScanWork?.cancel()
            self.retryScanWork = nil
            self.activeTimeoutWork?.cancel()
            self.activeTimeoutWork = nil
            self.touchIDRevealWork?.cancel()
            self.touchIDRevealWork = nil
            self.scanAttempt = 1
            self.phaseStartedAt = Date()
            self.phase = .multipleFaces(count: count)
            self.appendAudit(outcome: .shoulderAlert, reason: self.activeReason.label, detail: "\(count) faces detected near screen")
            FaceScanSound.shared.play(.warning)
            if AppSettings.shared.haptics {
                NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
            }
            self.scheduleDismiss(after: 2.2)
        }
    }

    private func finishScanWithNoFace() {
        stopCameraCapture()
        touchIDRevealWork?.cancel()
        touchIDRevealWork = nil
        retryScanWork?.cancel()
        retryScanWork = nil
        guard phase.isEvaluating else { return }

        let attempt = scanAttempt
        let reason = activeReason
        phaseStartedAt = Date()
        if faceDetectedInFrame {
            phase = .notRecognized(detail: "Try again in good light", lockingMac: false)
            showTouchIDFallback = AppSettings.shared.faceScanTouchIDFallback
            appendAudit(outcome: .denied, reason: reason.label, detail: "Camera check incomplete")
            scheduleDismiss(after: 4)
            return
        }
        phase = .noFace

        // Retry up to 3 attempts on active unlock/manual scans before falling back to Touch ID / Password
        if attempt < Self.maxScanAttempts {
            showTouchIDFallback = false
            let retry = DispatchWorkItem { [weak self] in
                guard let self, !self.isScreenLocked, !self.isEnrolling else { return }
                self.scanAttempt = attempt + 1
                self.beginCameraScan(reason: reason)
            }
            retryScanWork = retry
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.85, execute: retry)
            return
        }

        let allowTouchID = AppSettings.shared.faceScanTouchIDFallback
        showTouchIDFallback = allowTouchID
        if allowTouchID && (isShieldActive || reason == .unlockPrivacy) {
            let generation = currentSessionGeneration()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.55) { [weak self] in
                guard let self, self.currentSessionGeneration() == generation, self.phase != .idle else { return }
                self.authenticateWithTouchID(for: reason)
            }
            scheduleDismiss(after: 3.5)
        } else {
            scheduleDismiss(after: isShieldActive ? 2.4 : 1.4)
        }
    }

    private func scheduleDismiss(after seconds: TimeInterval) {
        dismissWork?.cancel()
        let w = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.lastShieldScanEndedAt = CACurrentMediaTime()
            self.scanAttempt = 1
            self.phase = .idle
            self.faceOffset = .zero
            self.faceDetectedInFrame = false
            self.scanProgress = 0
            self.showTouchIDFallback = false
            self.onScanStateChanged?(false)
        }
        dismissWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: w)
    }

    // MARK: - Away Auto-Lock (Presence Guard)

    private func evaluateAwayGuardTick() {
        let s = AppSettings.shared
        guard s.faceScanEnabled, s.faceScanAwayAutoLock else { return }
        guard AVCaptureDevice.authorizationStatus(for: .video) == .authorized else { return }
        guard phase == .idle, enrollmentScene != .capture, enrollmentScene != .review, !isScreenLocked, !isShieldActive, IslandState.shared?.showMirror != true else { return }
        guard awayCountdownSeconds == nil, !awayProbeInFlight else { return }

        let now = CACurrentMediaTime()
        let idle = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
        let awayDelay = max(15.0, s.faceScanAwayDelay)
        let probeStartIdle = min(15.0, max(5.0, awayDelay * 0.30))
        let probeInterval: TimeInterval = awayDelay <= 35.0 ? 4.0 : 6.0

        // Active keyboard/mouse input means the owner is clearly at the MacBook — zero camera checks.
        if idle < probeStartIdle {
            awayLastPresenceAt = now
            awayMissingSince = nil
            return
        }

        // If we already confirmed the user stepped away and the target delay (minus 3s countdown) elapsed,
        // run one final quick check before triggering the cancelable countdown.
        let triggerThreshold = max(5.0, awayDelay - 3.0)
        let readyToTrigger = (awayMissingSince != nil) && ((now - (awayMissingSince ?? now)) >= triggerThreshold)
        if !readyToTrigger, (now - awayLastProbeAt) < probeInterval {
            return
        }

        awayLastProbeAt = now
        awayProbeInFlight = true
        let gen = bumpSessionGeneration()
        captureQueue.async { [weak self] in
            guard let self, self.currentSessionGeneration() == gen else {
                DispatchQueue.main.async { self?.awayProbeInFlight = false }
                return
            }
            if case .none = self.captureMode {} else {
                DispatchQueue.main.async { self.awayProbeInFlight = false }
                return
            }
            self.lastFrameAnalyzedAt = 0
            let (ok, _) = self.startSessionOnCaptureQueue(mode: .presenceCheck, attachPreview: false)
            guard ok else {
                self.captureMode = .none
                DispatchQueue.main.async { self.awayProbeInFlight = false }
                return
            }
            // Allow 1.1 s for MacBook camera auto-exposure warm-up; stops immediately (~0.25 s) if a face is seen.
            self.captureQueue.asyncAfter(deadline: .now() + 1.15) { [weak self] in
                guard let self, self.currentSessionGeneration() == gen else {
                    DispatchQueue.main.async { self?.awayProbeInFlight = false }
                    return
                }
                if case .presenceCheck = self.captureMode {
                    self.stopSessionOnCaptureQueue()
                    DispatchQueue.main.async {
                        self.awayProbeInFlight = false
                        self.recordAwayAbsence()
                    }
                }
            }
        }
    }

    private func processPresenceFrame(pixelBuffer: CVPixelBuffer) {
        if let face = detectFaceRects(in: pixelBuffer).first, face.boundingBox.width >= 0.065 {
            stopSessionOnCaptureQueue()
            DispatchQueue.main.async {
                self.awayProbeInFlight = false
                self.awayLastPresenceAt = CACurrentMediaTime()
                self.awayMissingSince = nil
            }
        }
    }

    private func processShieldWatchFrame(pixelBuffer: CVPixelBuffer) {
        if let face = detectFaceRects(in: pixelBuffer).first, face.boundingBox.width >= 0.065 {
            stopSessionOnCaptureQueue()
            DispatchQueue.main.async {
                self.shieldProbeInFlight = false
                guard self.isShieldActive, !self.isScreenLocked, self.phase == .idle else { return }
                self.startScan(reason: .unlockShield)
            }
        }
    }

    private func recordAwayAbsence() {
        let s = AppSettings.shared
        guard s.faceScanEnabled, s.faceScanAwayAutoLock else { return }
        let now = CACurrentMediaTime()
        let idle = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
        if idle < 4.0 {
            awayLastPresenceAt = now
            awayMissingSince = nil
            return
        }
        if awayMissingSince == nil {
            // Anchor absence start to when the user actually stopped using / left the MacBook
            // (never earlier than the last confirmed face presence, so hands-free reading never locks early).
            let idleStart = now - idle
            let lastSeen = awayLastPresenceAt ?? idleStart
            awayMissingSince = max(idleStart, lastSeen)
        }
        let awayDelay = max(15.0, s.faceScanAwayDelay)
        let triggerThreshold = max(5.0, awayDelay - 3.0)
        if let since = awayMissingSince, (now - since) >= triggerThreshold {
            startAwayLockCountdown()
        }
    }

    private func startAwayLockCountdown() {
        cancelAwayCountdown()
        awayCountdownSeconds = 3
        let cancelOnActivity: () -> Void = { [weak self] in
            DispatchQueue.main.async {
                self?.awayLastPresenceAt = CACurrentMediaTime()
                self?.awayMissingSince = nil
                self?.cancelAwayCountdown()
                ActivityCenter.shared.dismiss(id: "facescan.away")
            }
        }
        awayGlobalMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .keyDown, .leftMouseDown]) { _ in
            cancelOnActivity()
        }
        awayLocalMonitor = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .keyDown, .leftMouseDown]) { event in
            cancelOnActivity()
            return event
        }
        postAwayCountdownHUD(seconds: 3)
        let timer = Timer(timeInterval: 1.0, repeats: true) { [weak self] t in
            guard let self else { t.invalidate(); return }
            let recentIdle = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
            if recentIdle < 1.0 {
                t.invalidate()
                self.awayLastPresenceAt = CACurrentMediaTime()
                self.awayMissingSince = nil
                self.cancelAwayCountdown()
                ActivityCenter.shared.dismiss(id: "facescan.away")
                return
            }
            let next = (self.awayCountdownSeconds ?? 1) - 1
            if next <= 0 {
                t.invalidate()
                self.cancelAwayCountdown()
                self.awayMissingSince = nil
                ActivityCenter.shared.dismiss(id: "facescan.away")
                if AppSettings.shared.faceScanAwayLockMode == "system" {
                    self.appendAudit(outcome: .awayLocked, reason: "Presence Guard", detail: "Away. Requested macOS screen lock.")
                    QuickSystem.lockScreen()
                } else {
                    self.appendAudit(outcome: .awayLocked, reason: "Presence Guard", detail: "Stepped away — Privacy Shield active")
                    self.activatePrivacyShield(autoScan: false, enableAutoReturn: true)
                }
            } else {
                self.awayCountdownSeconds = next
                self.postAwayCountdownHUD(seconds: next)
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        awayCountdownTimer = timer
    }

    private func postAwayCountdownHUD(seconds: Int) {
        ActivityCenter.shared.show(LiveActivity(
            id: "facescan.away",
            kind: .custom,
            symbol: "lock.fill",
            title: "Stepping Away",
            subtitle: "Locking Mac in \(seconds)s · move mouse to cancel",
            progress: Double(seconds) / 3.0,
            tint: UI.warning,
            duration: 2.0
        ))
    }

    private func cancelAwayCountdown() {
        awayCountdownTimer?.invalidate()
        awayCountdownTimer = nil
        if let m = awayGlobalMonitor { NSEvent.removeMonitor(m); awayGlobalMonitor = nil }
        if let m = awayLocalMonitor { NSEvent.removeMonitor(m); awayLocalMonitor = nil }
        awayCountdownSeconds = nil
    }

    // MARK: - Keychain Persistence & Audit Log

    private static func removeLegacyFile() throws {
        // Unlink only this file, never recursively remove a directory at this path.
        if unlink(legacyStorageURL.path) != 0 && errno != ENOENT {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
        }
    }

    func loadProfile() {
        biometricQueue.async {
            var loaded: StoredFaceProfile?
            var legacy = FileManager.default.fileExists(atPath: Self.legacyStorageURL.path)
            var notice = ""
            do {
                if let data = try FaceProfileKeychain.owner.load() {
                    guard let profile = try NSKeyedUnarchiver.unarchivedObject(ofClass: StoredFaceProfile.self, from: data)
                    else { throw CocoaError(.coderReadCorrupt) }
                    if profile.usable {
                        loaded = profile
                        if legacy { notice = "An older file copy exists. Update or reset Face Scan to remove it." }
                    } else {
                        legacy = true
                        notice = "Set up Face Scan again. Your older profile is inactive until you replace or reset it."
                    }
                } else if legacy {
                    notice = "An older file was found. Set up Face Scan again or reset it."
                }
            } catch {
                notice = "Could not read the Keychain profile. Unlock your login keychain and retry."
            }
            let profile = loaded
            let hasLegacy = legacy
            let storageMessage = notice
            DispatchQueue.main.async {
                self.enrolledProfile = profile
                self.isEnrolled = profile != nil
                self.enrolledDate = profile?.enrolledAt
                self.enrolledSampleCount = profile?.observations.count ?? 0
                self.hasLegacyProfile = hasLegacy
                self.profileStorageNotice = storageMessage
                if profile == nil { self.privacyAccess.lock() }
                self.syncAwayGuard()
            }
        }
    }

    private func appendAudit(outcome: FaceSecurityEvent.Outcome, reason: String, detail: String) {
        let entry = FaceSecurityEvent(outcome: outcome, reason: reason, detail: detail)
        auditLog.insert(entry, at: 0)
        if auditLog.count > 12 { auditLog = Array(auditLog.prefix(12)) }
        if let data = try? JSONEncoder().encode(auditLog), let json = String(data: data, encoding: .utf8) {
            UserDefaults.standard.set(json, forKey: Self.auditDefaultsKey)
        }
    }

    private func loadAuditLog() {
        guard let json = UserDefaults.standard.string(forKey: Self.auditDefaultsKey),
              let data = json.data(using: .utf8),
              let items = try? JSONDecoder().decode([FaceSecurityEvent].self, from: data)
        else { return }
        auditLog = items
    }
}
