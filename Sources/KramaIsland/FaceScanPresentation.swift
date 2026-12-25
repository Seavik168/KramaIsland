import SwiftUI

/// Presentation only. Access decisions stay in FacePrivacyAccess and FaceScanEngine.
enum FaceUnlockAvailability: Equatable {
    case disabled, needsProfile, needsCamera, ready

    init(enabled: Bool, enrolled: Bool, cameraDenied: Bool) {
        if !enabled { self = .disabled }
        else if !enrolled { self = .needsProfile }
        else if cameraDenied { self = .needsCamera }
        else { self = .ready }
    }

    var explanation: String {
        explanation(relockMinutes: 0)
    }

    func explanation(relockMinutes: Int) -> String {
        switch self {
        case .disabled: return "Use Touch ID or your Mac password."
        case .needsProfile: return "Verify with macOS or set up Face Scan."
        case .needsCamera: return "Allow camera access or verify with macOS."
        case .ready:
            if relockMinutes < 0 { return "Stays unlocked until your Mac sleeps or locks." }
            if relockMinutes > 0 { return "Stays unlocked for \(relockMinutes) min or until your Mac locks." }
            return "Access ends when you close the island."
        }
    }
}

struct FaceScanReadout {
    let phase: FaceScanPhase
    let reason: FaceScanReason
    var attempt: Int = 1
    var progress: Double = 0
    var enrollment: FaceEnrollmentScene?
    var instruction: String = ""

    var title: String {
        if enrollment != nil { return "Face Scan setup" }
        switch reason {
        case .manual: return "Test scan"
        case .wakeUnlock: return "Wake check"
        case .unlockPrivacy: return "Private items"
        case .unlockShield: return "Privacy Shield"
        }
    }

    var message: String {
        if let enrollment {
            switch enrollment {
            case .introduction: return "Continue in Settings"
            case .capture: return instruction.isEmpty ? "Look at the camera" : instruction
            case .review: return "Review in Settings"
            case .saving: return "Saving profile…"
            case .ready: return "Your profile is ready"
            case .failed: return "Setup incomplete"
            }
        }
        switch phase {
        case .searching(let text), .scanning(let text): return text
        case .cameraMatched: return "Face matched"
        case .ownerConfirmation: return "Confirm with macOS"
        case .verified(let detail, _): return detail
        case .notRecognized(let text, let locking): return locking ? "Locking Mac…" : text
        case .multipleFaces(let count): return "\(count) faces in view. Scan alone."
        case .noFace: return attempt < FaceScanEngine.maxScanAttempts ? "No face found. Retrying…" : "No face found"
        case .permissionNeeded: return "Camera access needed"
        case .idle: return "Face Scan"
        }
    }

    var tone: FaceScanStatusTone {
        if let enrollment {
            switch enrollment {
            case .ready: return .positive
            case .failed: return .warning
            case .capture, .saving: return .active
            case .introduction, .review: return .neutral
            }
        }
        switch phase {
        case .searching, .scanning, .ownerConfirmation: return .active
        case .cameraMatched, .verified: return .positive
        case .notRecognized: return .critical
        case .multipleFaces, .permissionNeeded, .noFace: return .warning
        case .idle: return .neutral
        }
    }

    var symbol: String {
        if let enrollment {
            switch enrollment {
            case .ready: return "checkmark"
            case .failed: return "exclamationmark"
            default: return "person.crop.circle"
            }
        }
        switch phase {
        case .verified where reason == .unlockPrivacy || reason == .unlockShield: return "lock.open.fill"
        case .cameraMatched, .verified: return "checkmark"
        case .permissionNeeded: return "camera.fill"
        case .ownerConfirmation: return "touchid"
        case .notRecognized, .multipleFaces, .noFace: return "exclamationmark"
        default: return "viewfinder"
        }
    }

    var meter: Double? {
        guard enrollment == .capture || (enrollment == nil && phase.isEvaluating) else { return nil }
        return progress.isFinite ? min(1, max(0, progress)) : 0
    }

    var counter: String? {
        if enrollment == .capture {
            let count = FaceSetupPose.sampleCount(progress: progress)
            return "\(count)/\(FaceSetupPose.total)"
        }
        guard enrollment == nil, phase.isEvaluating else { return nil }
        return "\(attempt)/\(FaceScanEngine.maxScanAttempts)"
    }
}

struct FaceScanBanner<Glyph: View>: View {
    let readout: FaceScanReadout
    let expanded: Bool
    @ViewBuilder var glyph: Glyph
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let tint = readout.tone.accentColor
        HStack(spacing: 11) {
            if expanded {
                glyph
                    .frame(width: 42, height: 42)
                    .background(
                        LinearGradient(colors: [tint.opacity(0.20), tint.opacity(0.08)], startPoint: .top, endPoint: .bottom),
                        in: Circle()
                    )
                    .overlay(
                        Circle().strokeBorder(
                            LinearGradient(colors: [tint.opacity(0.45), tint.opacity(0.14)], startPoint: .top, endPoint: .bottom),
                            lineWidth: 0.85
                        )
                    )
            }
            VStack(alignment: .leading, spacing: 4) {
                if expanded {
                    Text(readout.title)
                        .font(UI.caption(10.5)).foregroundStyle(UI.secondaryText)
                }
                Text(readout.message)
                    .font(UI.title(expanded ? 13 : 12))
                    .foregroundStyle(readout.tone.textColor)
                    .lineLimit(2).minimumScaleFactor(0.89)
                    .fixedSize(horizontal: false, vertical: true)
                if let value = readout.meter {
                    GeometryReader { proxy in
                        Capsule().fill(.white.opacity(0.13))
                        Capsule().fill(LinearGradient(colors: [tint.opacity(0.52), tint],
                                                      startPoint: .leading, endPoint: .trailing))
                            .frame(width: proxy.size.width * value)
                    }
                    .frame(height: 3)
                    .padding(.top, 1)
                    .animation(reduceMotion || Motion.reduce ? nil : .easeOut(duration: 0.15), value: value)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Group {
                if let counter = readout.counter {
                    Text(counter).font(UI.caption(11)).monospacedDigit().padding(.horizontal, 9)
                } else {
                    Image(systemName: readout.symbol).font(.system(size: 12, weight: .semibold)).frame(width: 26)
                }
            }
            .frame(height: 26)
            .foregroundStyle(tint)
            .background(
                LinearGradient(colors: [tint.opacity(0.20), tint.opacity(0.09)], startPoint: .top, endPoint: .bottom),
                in: Capsule()
            )
            .overlay(
                Capsule().strokeBorder(
                    LinearGradient(colors: [tint.opacity(0.38), tint.opacity(0.12)], startPoint: .top, endPoint: .bottom),
                    lineWidth: 0.6
                )
            )
        }
        .frame(minHeight: expanded ? 45 : 29)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(readout.title). \(readout.message)")
        .accessibilityValue(readout.counter ?? "")
    }
}

struct FacePrivacyGate<Glyph: View>: View {
    let availability: FaceUnlockAvailability
    let compact: Bool
    var relockMinutes: Int = 0
    let scan: () -> Void
    let verify: () -> Void
    let configure: () -> Void
    @ViewBuilder var glyph: Glyph

    var body: some View {
        ViewThatFits(in: .horizontal) {
            if !compact {
                HStack(spacing: 15) {
                    label.frame(minWidth: 210)
                    actions.fixedSize()
                }
            }
            VStack(alignment: .leading, spacing: 12) {
                label
                actions
            }
        }
        .padding(compact ? 12 : 15)
        .background {
            let shape = RoundedRectangle(cornerRadius: UI.cardRadius, style: .continuous)
            ZStack {
                shape.fill(UI.cardGlassGradient)
                RadialGradient(
                    colors: [FaceScanArtwork.scanTint.opacity(0.14), FaceScanArtwork.scanTint.opacity(0.02), .clear],
                    center: .topLeading,
                    startRadius: 0,
                    endRadius: 210
                )
                .clipShape(shape)
            }
        }
        .overlay(
            RoundedRectangle(cornerRadius: UI.cardRadius, style: .continuous)
                .strokeBorder(UI.cardEdge, lineWidth: 0.75)
        )
        .shadow(color: .black.opacity(0.18), radius: 6, y: 2)
    }

    private var label: some View {
        HStack(spacing: 11) {
            glyph
                .frame(width: 42, height: 42)
                .background(UI.insetSurfaceFill, in: Circle())
                .overlay(
                    Circle().strokeBorder(
                        LinearGradient(
                            colors: [FaceScanArtwork.scanTint.opacity(0.46), FaceScanArtwork.scanTint.opacity(0.14)],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: 0.8
                    )
                )
            VStack(alignment: .leading, spacing: 4) {
                Text("Private items locked").font(UI.title(13))
                Text(availability.explanation(relockMinutes: relockMinutes)).font(UI.body(11)).foregroundStyle(UI.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }.frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var actions: some View {
        HStack(spacing: 7) {
            if availability == .ready {
                PillButton(title: "Scan Face", symbol: "faceid", prominent: true, small: compact, action: scan)
            }
            PillButton(title: "Touch ID or password", symbol: "touchid",
                       prominent: availability != .ready, small: compact, action: verify)
            if availability == .needsCamera || availability == .needsProfile {
                PillButton(title: availability == .needsCamera ? (compact ? "Camera" : "Camera Settings") : "Set Up",
                           small: compact, help: availability == .needsCamera ? "Open Camera Settings" : "Set up Face Scan",
                           action: configure)
            }
        }
    }
}
