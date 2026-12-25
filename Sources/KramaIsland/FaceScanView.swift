import AppKit
import Combine
import SwiftUI

/// Compact Dynamic Island biometric capsule sharing state and artwork with Settings and Privacy Shield.
struct FaceScanView: View {
    @ObservedObject var engine: FaceScanEngine
    @ObservedObject private var settings = AppSettings.shared

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let readout = FaceScanReadout(
            phase: engine.phase, reason: engine.activeReason, attempt: engine.scanAttempt,
            progress: engine.enrollmentScene == nil ? engine.scanProgress : engine.enrollProgress,
            enrollment: engine.enrollmentScene, instruction: engine.enrollStatusText
        )
        VStack(spacing: 9) {
            FaceScanBanner(readout: readout, expanded: settings.faceScanExpanded) {
                FaceScanGlyph(engine: engine, size: 28)
            }
            if engine.phase == .permissionNeeded || engine.showTouchIDFallback {
                HStack(spacing: 6) {
                    if engine.phase == .permissionNeeded {
                        PillButton(title: "Camera Settings", symbol: "camera.fill", prominent: true, small: true) {
                            engine.cancelScan(immediate: true)
                            PrivacyPane.open(PrivacyPane.camera)
                        }
                    }
                    if engine.showTouchIDFallback {
                        PillButton(title: "Touch ID or password", symbol: "touchid", small: true) {
                            engine.authenticateWithTouchID()
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 4)
        .padding(.bottom, 12)
        .animation(reduceMotion || Motion.reduce ? nil : Motion.quick, value: engine.showTouchIDFallback)
    }
}

enum FaceScanStatusTone {
    case neutral
    case active
    case positive
    case warning
    case critical

    var textColor: Color {
        switch self {
        case .neutral: return UI.primaryText
        case .active: return UI.primaryText
        case .positive: return UI.semanticPositive
        case .warning: return UI.semanticWarning
        case .critical: return UI.semanticCritical
        }
    }

    var accentColor: Color {
        switch self {
        case .neutral: return Color.white.opacity(0.42)
        case .active: return FaceScanArtwork.scanTint
        case .positive: return UI.semanticPositive
        case .warning: return UI.semanticWarning
        case .critical: return UI.semanticCritical
        }
    }
}

// MARK: - Full-Screen Sleep & Lid-Close Privacy Shield

/// Borderless fullscreen window capable of becoming key so keyboard shortcuts (`Return` to scan)
/// work cleanly on the Privacy Shield without standard macOS window chrome.
private final class PrivacyShieldWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

/// Covers all connected displays with a calm, Apple-native frosted obsidian lock surface on sleep,
/// lid close, away lock, or `⌃⌥L` — positioned just below KramaIsland's Dynamic Island so the notch
/// biometric scanner stays unobstructed at top center.
final class FacePrivacyShieldController {
    static let shared = FacePrivacyShieldController()
    private var windows: [(displayID: CGDirectDisplayID, window: PrivacyShieldWindow)] = []

    func show(engine: FaceScanEngine) {
        let screens = NSScreen.screens
        guard !screens.isEmpty else { return }

        let primaryID = screens.first(where: { CGDisplayIsBuiltin($0.displayID) != 0 })?.displayID
            ?? screens.first?.displayID

        // Reuse existing windows when display geometry is unchanged so wake/lid-open never flashes.
        let sameLayout = windows.count == screens.count && zip(windows, screens).allSatisfy { pair, screen in
            pair.displayID == screen.displayID && pair.window.frame == screen.frame
        }
        if sameLayout {
            for (displayID, w) in windows {
                w.orderFrontRegardless()
                if displayID == primaryID {
                    w.makeKeyAndOrderFront(nil)
                    NSApp.activate(ignoringOtherApps: true)
                }
            }
            NotificationCenter.default.post(name: .notchRecoverPanels, object: nil)
            return
        }

        for (_, w) in windows {
            w.orderOut(nil)
            w.close()
        }
        windows.removeAll()

        for screen in screens {
            let w = PrivacyShieldWindow(
                contentRect: screen.frame,
                styleMask: [.borderless, .fullSizeContentView],
                backing: .buffered,
                defer: false
            )
            // Sit just below NotchPanel (.statusWindow + 1) so the Dynamic Island Face Scan renders above it.
            w.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.statusWindow)))
            w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
            w.isOpaque = false
            w.backgroundColor = .clear
            w.hasShadow = false
            w.appearance = NSAppearance(named: .darkAqua)
            w.isReleasedWhenClosed = false
            w.contentView = NSHostingView(
                rootView: PrivacyShieldOverlayView(engine: engine, showControls: screen.displayID == primaryID)
            )
            w.orderFrontRegardless()
            if screen.displayID == primaryID {
                w.makeKeyAndOrderFront(nil)
                NSApp.activate(ignoringOtherApps: true)
            }
            windows.append((screen.displayID, w))
        }
        NotificationCenter.default.post(name: .notchRecoverPanels, object: nil)
    }

    func hide() {
        for (_, w) in windows {
            w.orderOut(nil)
            w.close()
        }
        windows.removeAll()
        NotificationCenter.default.post(name: .notchRecoverPanels, object: nil)
    }
}

private struct PrivacyShieldOverlayView: View {
    @ObservedObject var engine: FaceScanEngine
    @ObservedObject private var settings = AppSettings.shared
    let showControls: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var now = Date()
    @State private var appeared = false
    private let clock = Timer.publish(every: 15, on: .main, in: .common).autoconnect()

    private var canUseFaceScan: Bool {
        settings.faceScanEnabled && engine.isEnrolled && !engine.cameraPermissionDenied
    }

    private var isActivelyScanning: Bool {
        switch engine.phase {
        case .searching, .scanning, .cameraMatched: return true
        default: return false
        }
    }

    private var isVerified: Bool {
        if case .verified = engine.phase { return true }
        return false
    }

    private var activeProgress: Double? {
        if case .scanning = engine.phase { return engine.scanProgress }
        return nil
    }

    private var phaseTone: FaceScanStatusTone {
        switch engine.phase {
        case .searching, .scanning, .ownerConfirmation:
            return .active
        case .cameraMatched, .verified:
            return .positive
        case .notRecognized:
            return .critical
        case .multipleFaces, .permissionNeeded:
            return .warning
        case .noFace, .idle:
            return .neutral
        }
    }

    private var topBadgeTitle: String {
        switch engine.phase {
        case .verified: return "Unlocked"
        case .cameraMatched: return "Matched"
        case .searching, .scanning: return "Scanning"
        case .ownerConfirmation: return "Confirm Identity"
        case .notRecognized: return "Not Recognized"
        case .multipleFaces: return "Multiple Faces"
        case .permissionNeeded: return "Camera Off"
        default: return "Privacy Shield"
        }
    }

    private var statusLabel: String {
        switch engine.phase {
        case .searching(let t), .scanning(let t):
            return t
        case .ownerConfirmation:
            return "Confirm with Touch ID or Mac password"
        case .cameraMatched:
            return "Profile matched"
        case .verified(let detail, _):
            return "\(detail) · Unlocking"
        case .notRecognized(let detail, _):
            return detail
        case .noFace:
            return engine.scanAttempt < FaceScanEngine.maxScanAttempts
                ? "Face not found (\(engine.scanAttempt)/\(FaceScanEngine.maxScanAttempts)) · Retrying…"
                : "Face not found · Try again or use Touch ID"
        case .multipleFaces(let count):
            return "\(count) faces in view · Only owner allowed"
        case .permissionNeeded:
            return "Camera access is off. Use Touch ID or your Mac password."
        default:
            if canUseFaceScan {
                return "Ready to scan · Press Return or click Scan Face"
            }
            if settings.faceScanEnabled && engine.isEnrolled && engine.cameraPermissionDenied {
                return "Camera access is off · Unlock with Touch ID or your Mac password"
            }
            return "Unlock with Touch ID or your Mac password"
        }
    }

    var body: some View {
        ZStack {
            ShieldBackdrop()

            // Calm, layered obsidian atmospheric veil — crisp contrast without muddy gray edges.
            LinearGradient(
                stops: [
                    .init(color: Color.black.opacity(0.68), location: 0.0),
                    .init(color: Color.black.opacity(0.50), location: 0.44),
                    .init(color: Color.black.opacity(0.76), location: 1.0),
                ],
                startPoint: .top,
                endPoint: .bottom
            )

            if showControls {
                primaryShieldLayout
            } else {
                secondaryDisplayLayout
            }
        }
        .opacity(appeared ? 1 : 0)
        .ignoresSafeArea()
        .onAppear {
            engine.refreshCameraPermission()
            if reduceMotion || Motion.reduce {
                appeared = true
            } else {
                withAnimation(.easeOut(duration: 0.22)) { appeared = true }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            engine.refreshCameraPermission()
        }
        .onReceive(clock) { now = $0 }
    }

    // MARK: - Primary Display Layout (Clock + Minimal Verification Card)

    private var primaryShieldLayout: some View {
        VStack(spacing: 0) {
            // Upper third: clean macOS Lock Screen clock composition
            VStack(spacing: 10) {
                statusEyebrowPill

                VStack(spacing: 2) {
                    Text(now, format: .dateTime.weekday(.wide).month(.wide).day())
                        .font(.system(size: 17, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.66))
                        .tracking(0.15)
                    Text(now, format: .dateTime.hour().minute())
                        .font(.system(size: 84, weight: .medium, design: .rounded))
                        .tracking(-2.4)
                        .monospacedDigit()
                        .foregroundStyle(Color.white.opacity(0.95))
                        .shadow(color: .black.opacity(0.28), radius: 22, y: 6)
                }
            }
            .padding(.top, 84)

            Spacer(minLength: 32)

            // Lower third: refined frosted monochrome verification surface
            VStack(spacing: 10) {
                verificationCard

                Text("On-device verification · KramaIsland")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.32))
                    .tracking(0.2)
            }
            .padding(.bottom, 58)
            .animation(reduceMotion ? nil : UI.smoothTransition, value: engine.phase)
        }
        .padding(.horizontal, 24)
    }

    private var statusEyebrowPill: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(phaseTone.accentColor)
                .frame(width: 5.5, height: 5.5)
            Image(systemName: isVerified ? "lock.open.fill" : "lock.fill")
                .font(.system(size: 9.5, weight: .semibold))
                .foregroundStyle(isVerified ? UI.semanticPositive : Color.white.opacity(0.80))
            Text(topBadgeTitle)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Color.white.opacity(0.86))
                .lineLimit(1)
        }
        .padding(.horizontal, 12)
        .frame(height: 26)
        .liquidGlassCapsule(
            tint: isVerified ? UI.semanticPositive.opacity(0.28) : UI.glassObsidianMid.opacity(0.56),
            interactive: false
        )
    }

    private var verificationCard: some View {
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        return VStack(spacing: 12) {
            // Identity & live biometric status row
            HStack(spacing: 12) {
                FaceScanGlyph(engine: engine, size: 28)
                    .frame(width: 44, height: 44)
                    .background(
                        UI.insetSurfaceFill,
                        in: RoundedRectangle(cornerRadius: 12.5, style: .continuous)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 12.5, style: .continuous)
                            .strokeBorder(
                                LinearGradient(
                                    colors: [emblemBorderColor, emblemBorderColor.opacity(0.32)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                ),
                                lineWidth: 0.85
                            )
                    )

                VStack(alignment: .leading, spacing: 3) {
                    Text(engine.ownerDisplayName)
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(UI.primaryText)
                        .lineLimit(1)

                    Text(statusLabel)
                        .font(.system(size: 11.5, weight: .regular))
                        .foregroundStyle(statusTextColor)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)

                    if let progress = activeProgress {
                        GeometryReader { proxy in
                            Capsule()
                                .fill(Color.white.opacity(0.12))
                                .overlay(alignment: .leading) {
                                    Capsule()
                                        .fill(FaceScanArtwork.scanTint)
                                        .frame(width: max(6, proxy.size.width * min(1, max(0, progress))))
                                }
                        }
                        .frame(height: 2.5)
                        .padding(.top, 2)
                        .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: progress)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            HairlineDivider()

            // Crisp, balanced action row with subtle hover/press states
            HStack(spacing: 7) {
                if canUseFaceScan {
                    ShieldActionButton(
                        title: isActivelyScanning ? "Scanning…" : "Scan Face",
                        symbol: "faceid",
                        prominent: true,
                        disabled: isActivelyScanning || isVerified,
                        help: "Start Face Scan verification (Return)"
                    ) {
                        engine.startScan(reason: .unlockShield)
                    }
                    .keyboardShortcut(.defaultAction)
                }

                ShieldActionButton(
                    title: "Touch ID or password",
                    symbol: "touchid",
                    prominent: !canUseFaceScan,
                    disabled: isVerified,
                    help: "Unlock with Touch ID or your Mac password"
                ) {
                    engine.authenticateWithTouchID(for: .unlockShield)
                }
                .modifier(ConditionalDefaultAction(enabled: !canUseFaceScan))

                ShieldCircleButton(
                    symbol: "lock.fill",
                    help: "Lock Mac (native macOS Lock Screen)"
                ) {
                    QuickSystem.lockScreen()
                }
            }
        }
        .padding(14)
        .frame(width: 392)
        .background {
            ZStack {
                IslandGlassBackdrop(material: .hudWindow)
                LinearGradient(
                    stops: [
                        .init(color: UI.glassObsidianTop.opacity(0.72), location: 0.0),
                        .init(color: UI.glassObsidianMid.opacity(0.64), location: 0.55),
                        .init(color: UI.glassObsidianBottom.opacity(0.58), location: 1.0),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                RadialGradient(
                    colors: [.white.opacity(0.08), .clear],
                    center: .top,
                    startRadius: 0,
                    endRadius: 210
                )
            }
            .clipShape(shape)
        }
        .overlay(shape.strokeBorder(UI.glassRim, lineWidth: 0.85))
        .shadow(color: .black.opacity(0.46), radius: 30, y: 14)
    }

    private var emblemBorderColor: Color {
        switch phaseTone {
        case .active: return FaceScanArtwork.scanTint.opacity(0.45)
        case .positive: return UI.semanticPositive.opacity(0.55)
        case .warning: return UI.semanticWarning.opacity(0.45)
        case .critical: return UI.semanticCritical.opacity(0.50)
        case .neutral: return Color.white.opacity(0.12)
        }
    }

    private var statusTextColor: Color {
        switch phaseTone {
        case .positive: return UI.semanticPositive
        case .warning: return UI.semanticWarning
        case .critical: return UI.semanticCritical
        case .active: return Color.white.opacity(0.78)
        case .neutral: return Color.white.opacity(0.54)
        }
    }

    // MARK: - Secondary Display Treatment (Serene Minimal Emblem)

    private var secondaryDisplayLayout: some View {
        VStack(spacing: 8) {
            Image(systemName: isVerified ? "lock.open.fill" : "lock.fill")
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(isVerified ? UI.semanticPositive.opacity(0.75) : Color.white.opacity(0.28))
            Text("Privacy Shield")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Color.white.opacity(0.26))
                .tracking(0.3)
        }
    }
}

private struct ConditionalDefaultAction: ViewModifier {
    let enabled: Bool
    func body(content: Content) -> some View {
        if enabled {
            content.keyboardShortcut(.defaultAction)
        } else {
            content
        }
    }
}

private struct ShieldActionButton: View {
    let title: String
    let symbol: String
    let prominent: Bool
    var disabled: Bool = false
    var help: String = ""
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button {
            Feedback.tap()
            action()
        } label: {
            HStack(spacing: 6) {
                Image(systemName: symbol)
                    .font(.system(size: 11, weight: .semibold))
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(1).minimumScaleFactor(0.85)
            }
            .foregroundStyle(foreground)
            .frame(maxWidth: .infinity)
            .frame(height: 32)
            .background {
                if prominent {
                    Capsule().fill(hovering ? AnyShapeStyle(UI.activeSurfaceHover) : AnyShapeStyle(UI.activeSurfaceGradient))
                } else {
                    Capsule().fill(UI.glassControlGradient(hovering: hovering))
                }
            }
            .overlay(
                Capsule().strokeBorder(
                    prominent
                        ? LinearGradient(colors: [.white.opacity(0.55), .clear], startPoint: .top, endPoint: .bottom)
                        : (hovering ? UI.controlHoverEdge : UI.controlEdge),
                    lineWidth: 0.7
                )
            )
            .shadow(color: prominent ? .black.opacity(0.24) : .clear, radius: 6, y: 2)
            .contentShape(Capsule())
        }
        .buttonStyle(MonoPressableButtonStyle())
        .disabled(disabled)
        .opacity(disabled ? 0.52 : 1)
        .onHover { hovering = $0 }
        .animation(UI.smoothTransition, value: hovering)
        .help(help.isEmpty ? title : help)
        .accessibilityLabel(help.isEmpty ? title : help)
    }

    private var foreground: Color {
        if prominent { return UI.onActiveSurface }
        return hovering ? UI.primaryText : Color.white.opacity(0.88)
    }
}

private struct ShieldCircleButton: View {
    let symbol: String
    let help: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button {
            Feedback.tap()
            action()
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(hovering ? UI.primaryText : Color.white.opacity(0.80))
                .frame(width: 32, height: 32)
                .background(UI.glassControlGradient(hovering: hovering), in: Circle())
                .overlay(
                    Circle().strokeBorder(
                        hovering ? UI.controlHoverEdge : UI.controlEdge,
                        lineWidth: 0.7
                    )
                )
                .contentShape(Circle())
        }
        .buttonStyle(MonoPressableButtonStyle())
        .onHover { hovering = $0 }
        .animation(UI.smoothTransition, value: hovering)
        .help(help)
        .accessibilityLabel(help)
    }
}

private struct ShieldBackdrop: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = .fullScreenUI
        v.blendingMode = .behindWindow
        v.state = .active
        return v
    }
    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}
