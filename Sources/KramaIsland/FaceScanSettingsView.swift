import AVFoundation
import SwiftUI

struct FaceScanSettingsView: View {
    @ObservedObject private var settings = AppSettings.shared
    @ObservedObject private var engine = FaceScanEngine.shared

    private let emerald = Color(red: 0.19, green: 0.82, blue: 0.35)

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            heroProfileCard
            Group {
                unlockWakeSection
                protectionSection
                recentActivitySection
            }
            .disabled(engine.enrollmentScene != nil || engine.isAuthenticatingPassword)
        }
        .animation(.spring(response: 0.32, dampingFraction: 0.86), value: engine.isEnrolling)
        .onAppear { if !engine.isEnrolled { engine.loadProfile() } }
        .onDisappear {
            engine.cancelSettingsChanges()
            MouseSoundController.shared.clearPreviewHover()
        }
        .onChange(of: settings.faceScanEnabled) { _ in engine.syncAwayGuard() }
        .onChange(of: settings.faceScanAwayAutoLock) { _ in engine.syncAwayGuard() }
        .onChange(of: settings.faceScanAwayDelay) { _ in engine.syncAwayGuard() }
    }

    // MARK: - Hero Owner Profile & Live Setup Stage

    private var heroProfileCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            if engine.isEnrolling {
                liveEnrollmentStage
                    .transition(.opacity.combined(with: .scale(scale: 0.985)))
            } else if let scene = engine.enrollmentScene {
                enrollmentCard(scene)
            } else {
                ownerSummaryCard
                    .transition(.opacity)
            }
        }
        .padding(18)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(
                    engine.isEnrolling ? emerald.opacity(0.28) : Color.primary.opacity(0.08),
                    lineWidth: 1
                )
        )
    }

    /// Require macOS verification to turn off protection even when a profile is unavailable.
    private func protectedToggleBinding(
        for keyPath: ReferenceWritableKeyPath<AppSettings, Bool>,
        disableReason: String
    ) -> Binding<Bool> {
        Binding(
            get: { settings[keyPath: keyPath] },
            set: { nextValue in
                let currentlyOn = settings[keyPath: keyPath]
                guard currentlyOn != nextValue else { return }
                if !nextValue {
                    engine.verifyMacBookPassword(reason: disableReason) { ok, _ in
                        guard ok else { return }
                        settings[keyPath: keyPath] = false
                    }
                } else {
                    settings[keyPath: keyPath] = nextValue
                }
            }
        )
    }

    private func verifiedSelection<Value: Equatable>(
        _ keyPath: ReferenceWritableKeyPath<AppSettings, Value>, reason: String
    ) -> Binding<Value> {
        Binding(get: { settings[keyPath: keyPath] }, set: { value in
            guard value != settings[keyPath: keyPath] else { return }
            engine.verifyMacBookPassword(reason: reason) { ok, _ in
                if ok { settings[keyPath: keyPath] = value }
            }
        })
    }

    private var ownerSummaryCard: some View {
        HStack(alignment: .center, spacing: 18) {
            ownerEmblem

            VStack(alignment: .leading, spacing: 7) {
                HStack(alignment: .center, spacing: 10) {
                    Text("Face Scan")
                        .font(.system(size: 15, weight: .semibold))

                    HStack(spacing: 5) {
                        Circle()
                            .fill(statusDotColor)
                            .frame(width: 6, height: 6)
                        Text(statusSummaryLabel)
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(statusTextColor)
                    }

                    Spacer(minLength: 8)

                    Toggle(
                        "",
                        isOn: protectedToggleBinding(
                            for: \.faceScanEnabled,
                            disableReason: "turn off MacBook Face Scan protection"
                        )
                    )
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .disabled(engine.isAuthenticatingPassword)
                }

                Text(ownerCaptionText)
                    .font(.system(size: 12))
                    .foregroundStyle(ownerCaptionColor)
                    .lineSpacing(1.5)
                    .fixedSize(horizontal: false, vertical: true)

                if !engine.passwordAuthNotice.isEmpty {
                    HStack(spacing: 5) {
                        Image(systemName: "lock.fill")
                            .font(.system(size: 10, weight: .semibold))
                        Text(engine.passwordAuthNotice)
                            .font(.system(size: 11, weight: .medium))
                    }
                    .foregroundStyle(.orange)
                    .transition(.opacity)
                }

                HStack(spacing: 8) {
                    Button {
                        engine.showEnrollmentIntroduction()
                    } label: {
                        HStack(spacing: 6) {
                            if engine.isAuthenticatingPassword {
                                ProgressView()
                                    .controlSize(.mini)
                                Text("Verifying…")
                            } else {
                                Image(systemName: "lock.fill")
                                    .font(.system(size: 10.5, weight: .semibold))
                                Text(engine.isEnrolled ? "Update Face" : "Set Up Face Scan")
                            }
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.regular)
                    .disabled(engine.isAuthenticatingPassword)
                    .onHover { MouseSoundController.shared.setPreviewHover($0) }
                    .help("Verify with macOS before starting Face Scan setup")

                    Button("Test Scan") {
                        engine.startScan(reason: .manual)
                    }
                    .controlSize(.regular)
                    .disabled(engine.isAuthenticatingPassword || !engine.isEnrolled)
                    .onHover { MouseSoundController.shared.setPreviewHover($0) }
                    .help("Run a live Face Scan under your notch")

                    if engine.cameraPermissionDenied {
                        Button("Camera Settings…") {
                            PrivacyPane.open(PrivacyPane.camera)
                        }
                        .controlSize(.regular)
                        .tint(.orange)
                    }

                    Spacer(minLength: 4)

                    if engine.isEnrolled || engine.hasLegacyProfile {
                        Button("Reset") {
                            engine.resetEnrolledFaceWithPasswordVerification()
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                        .disabled(engine.isAuthenticatingPassword)
                        .help("Verify with macOS to erase the saved face profile")
                    }
                }
                .padding(.top, 4)
            }
        }
    }

    private var statusDotColor: Color {
        if !settings.faceScanEnabled { return Color.secondary.opacity(0.45) }
        if engine.cameraPermissionDenied { return .orange }
        return engine.isEnrolled ? emerald : .orange
    }

    private var statusTextColor: Color {
        if !settings.faceScanEnabled { return .secondary }
        if engine.cameraPermissionDenied { return .orange }
        return engine.isEnrolled ? emerald : .secondary
    }

    private var statusSummaryLabel: String {
        if !settings.faceScanEnabled { return "Off" }
        if engine.cameraPermissionDenied { return "Camera Required" }
        if engine.isEnrolled { return "Active" }
        if engine.hasLegacyProfile { return "Setup Required" }
        return "Not Set Up"
    }

    private var ownerCaptionText: String {
        if !engine.profileStorageNotice.isEmpty { return engine.profileStorageNotice }
        if !engine.enrollStatusText.isEmpty {
            return engine.enrollStatusText
        }
        if engine.isEnrolled {
            return "\(engine.ownerDisplayName) · \(engine.enrolledSampleCount) samples · Stored in macOS Keychain"
        }
        return "Set up a camera profile for \(engine.ownerDisplayName). A match can open the Privacy Shield or reveal protected Shade items."
    }

    private var ownerCaptionColor: Color {
        if !engine.profileStorageNotice.isEmpty || engine.cameraPermissionDenied { return .orange }
        if !engine.enrollStatusText.isEmpty, engine.isEnrolled { return emerald }
        return .secondary
    }

    private var ownerEmblem: some View {
        FaceScanGlyph(engine: engine, size: 45)
            .frame(width: 72, height: 72)
            .background(Color(white: 0.075), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .opacity(settings.faceScanEnabled ? 1 : 0.55)
    }

    private func enrollmentCard(_ scene: FaceEnrollmentScene) -> some View {
        let replacing = engine.isEnrolled || engine.hasLegacyProfile
        return HStack(spacing: 18) {
            ownerEmblem
            VStack(alignment: .leading, spacing: 9) {
                switch scene {
                case .introduction:
                    Text(replacing ? "Replace your face profile" : "Set up Face Scan").font(.headline)
                    Text("Verify with macOS to start the camera. Make sure only your face is visible. Look ahead, turn slightly to either side, then look back.")
                    Text("You’ll confirm again before saving to Keychain. No photos are saved.")
                    HStack {
                        Button("Verify and Start") { engine.startEnrollmentWithPasswordVerification() }
                            .buttonStyle(.borderedProminent)
                            .disabled(engine.isAuthenticatingPassword)
                        Button("Cancel") { engine.cancelEnrollment() }
                    }
                case .capture:
                    Text(engine.enrollStatusText)
                    Button("Cancel") { engine.cancelEnrollment() }
                case .review:
                    Text(replacing ? "Replace the saved profile?" : "Save your face profile?").font(.headline)
                    Text("The camera is off. Confirm with macOS only if you were the person in the frame. Cancel to discard this capture.")
                    HStack {
                        Button(replacing ? "Verify and Replace" : "Verify and Save") { engine.confirmEnrollment() }
                            .buttonStyle(.borderedProminent)
                            .disabled(engine.isAuthenticatingPassword)
                        Button("Cancel") { engine.cancelEnrollment() }
                    }
                case .saving:
                    Text("Saving to Keychain…")
                case .ready:
                    Label("Face Scan is ready", systemImage: "checkmark.circle.fill").font(.headline)
                    Text("Look at the camera and hold still for a moment to scan.")
                    Button("Done") { engine.cancelEnrollment() }
                case .failed(let message):
                    Text("Setup incomplete").font(.headline)
                    Text(message)
                    HStack {
                        if engine.cameraPermissionDenied {
                            Button("Camera Settings…") { PrivacyPane.open(PrivacyPane.camera) }
                        }
                        Button("Try Again") {
                            engine.cancelEnrollment()
                            engine.showEnrollmentIntroduction()
                        }
                        Button("Close") { engine.cancelEnrollment() }
                    }
                }
            }
            .font(.system(size: 12))
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var liveEnrollmentStage: some View {
        let previewSize: CGFloat = 192
        let dialSize: CGFloat = 238

        return VStack(spacing: 16) {
            HStack(alignment: .center, spacing: 8) {
                Text("Set Up Face Scan")
                    .font(.system(size: 14, weight: .semibold))
                if !engine.activeCameraName.isEmpty {
                    Text("·  \(engine.activeCameraName)")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer()
                Button("Cancel") {
                    engine.cancelEnrollment()
                }
                .controlSize(.small)
            }

            ZStack {
                Circle()
                    .fill(Color.black)
                    .frame(width: previewSize, height: previewSize)

                if let session = engine.enrollPreviewSession {
                    EnrollmentCameraPreview(session: session)
                        .frame(width: previewSize, height: previewSize)
                        .clipShape(Circle())
                } else {
                    VStack(spacing: 8) {
                        ProgressView()
                            .controlSize(.small)
                        Text("Starting camera…")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.white.opacity(0.65))
                    }
                    .frame(width: previewSize, height: previewSize)
                }

                // Minimalist hairline face tracking corners inside the mirrored circle
                Canvas { ctx, size in
                    if let box = engine.enrollFaceBox {
                        let rect = CGRect(
                            x: box.minX * size.width,
                            y: box.minY * size.height,
                            width: box.width * size.width,
                            height: box.height * size.height
                        )
                        let strokeTint = engine.enrollFaceLocked ? Color.white.opacity(0.82) : Color.orange.opacity(0.85)
                        let cornerLen = max(9, min(16, min(rect.width, rect.height) * 0.22))
                        let cr: CGFloat = 5.0

                        var brackets = Path()
                        brackets.move(to: CGPoint(x: rect.minX, y: rect.minY + cornerLen))
                        brackets.addLine(to: CGPoint(x: rect.minX, y: rect.minY + cr))
                        brackets.addQuadCurve(to: CGPoint(x: rect.minX + cr, y: rect.minY), control: CGPoint(x: rect.minX, y: rect.minY))
                        brackets.addLine(to: CGPoint(x: rect.minX + cornerLen, y: rect.minY))

                        brackets.move(to: CGPoint(x: rect.maxX - cornerLen, y: rect.minY))
                        brackets.addLine(to: CGPoint(x: rect.maxX - cr, y: rect.minY))
                        brackets.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY + cr), control: CGPoint(x: rect.maxX, y: rect.minY))
                        brackets.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + cornerLen))

                        brackets.move(to: CGPoint(x: rect.maxX, y: rect.maxY - cornerLen))
                        brackets.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - cr))
                        brackets.addQuadCurve(to: CGPoint(x: rect.maxX - cr, y: rect.maxY), control: CGPoint(x: rect.maxX, y: rect.maxY))
                        brackets.addLine(to: CGPoint(x: rect.maxX - cornerLen, y: rect.maxY))

                        brackets.move(to: CGPoint(x: rect.minX + cornerLen, y: rect.maxY))
                        brackets.addLine(to: CGPoint(x: rect.minX + cr, y: rect.maxY))
                        brackets.addQuadCurve(to: CGPoint(x: rect.minX, y: rect.maxY - cr), control: CGPoint(x: rect.minX, y: rect.maxY))
                        brackets.addLine(to: CGPoint(x: rect.minX, y: rect.maxY - cornerLen))

                        ctx.stroke(
                            brackets,
                            with: .color(strokeTint),
                            style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round)
                        )
                    }
                }
                .frame(width: previewSize, height: previewSize)
                .clipShape(Circle())
                .allowsHitTesting(false)

                Circle()
                    .strokeBorder(
                        engine.enrollFaceLocked ? emerald.opacity(0.65) : Color.white.opacity(0.18),
                        lineWidth: 1.25
                    )
                    .frame(width: previewSize, height: previewSize)
                    .animation(.easeOut(duration: 0.14), value: engine.enrollFaceLocked)

                Circle()
                    .stroke(Color.primary.opacity(0.10), lineWidth: 5)
                    .frame(width: previewSize + 18, height: previewSize + 18)
                    .overlay {
                        Circle()
                            .trim(from: 0, to: engine.enrollProgress)
                            .stroke(emerald, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                            .animation(Motion.quick, value: engine.enrollProgress)
                    }
                    .accessibilityHidden(true)
            }
            .frame(width: dialSize, height: dialSize)

            VStack(spacing: 4) {
                Text(engine.enrollStatusText.isEmpty ? "Position your face in the frame" : engine.enrollStatusText)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(.primary)
                    .multilineTextAlignment(.center)

                Text("Keep only your face in view · \(Int((engine.enrollProgress * 100).rounded()))% captured")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 6)
    }

    // MARK: - Section 1: Wake & Privacy Shield

    private var unlockWakeSection: some View {
        SettingSection("Wake & Privacy Shield") {
            SettingRow(symbol: "rectangle.expand.vertical", tint: .secondary, title: "Scan presentation",
                       subtitle: "Choose how a scan appears in the island.") {
                Picker("Scan presentation", selection: $settings.faceScanExpanded) {
                    Text("Compact").tag(false)
                    Text("Expanded").tag(true)
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(width: 152)
            }
            SettingDivider()
            SettingRow(
                symbol: "lock.shield", tint: .indigo,
                title: "Privacy Shield after sleep & lid close",
                subtitle: "Covers your session on wake. A matching face opens the shield automatically."
            ) {
                HStack(spacing: 8) {
                    Button("Lock Screen Settings…") {
                        PrivacyPane.open(PrivacyPane.lockScreen)
                    }
                    .controlSize(.small)
                    .help("Review your macOS password and Touch ID lock settings")
                    Toggle(
                        "",
                        isOn: protectedToggleBinding(
                            for: \.faceScanShieldOnSleep,
                            disableReason: "turn off Sleep & Lid-Open Face Scan"
                        )
                    )
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .disabled(engine.isAuthenticatingPassword)
                }
            }
            Group {
                HStack(alignment: .top, spacing: 7) {
                    Image(systemName: "info.circle")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .padding(.top, 1.5)
                    Text("A face match opens the shield or private Shade items without an extra prompt. A photo or video may fool the camera. Use the macOS Lock Screen to protect your whole Mac.")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineSpacing(1.5)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 4)
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 10)
            }
            SettingDivider()
            SettingToggleRow(
                symbol: "lock.open.fill", tint: .blue,
                title: "Verify after macOS unlock",
                subtitle: "Runs Face Scan immediately after waking or unlocking the macOS Lock Screen",
                isOn: protectedToggleBinding(for: \.faceScanOnWake, disableReason: "disable Face Scan after unlock")
            )
            SettingDivider()
            SettingToggleRow(
                symbol: "touchid", tint: .pink,
                title: "Offer macOS authentication after a failed scan",
                subtitle: "Offers Touch ID or MacBook password after 3 failed Face Scan attempts",
                isOn: $settings.faceScanTouchIDFallback
            )
        }
    }

    // MARK: - Section 2: Protection & Privacy

    private var protectionSection: some View {
        SettingSection("Protection & Privacy") {
            SettingToggleRow(
                symbol: "figure.walk.departure", tint: .orange,
                title: "Away Auto-Lock",
                subtitle: "Locks automatically when you step away with zero camera use while typing",
                isOn: protectedToggleBinding(for: \.faceScanAwayAutoLock, disableReason: "disable Away Auto-Lock")
            )
            if settings.faceScanAwayAutoLock {
                SettingDivider()
                SettingRow(
                    symbol: "timer", tint: .secondary,
                    title: "Lock delay",
                    subtitle: "Shows a 3-second cancelable countdown in the island before locking"
                ) {
                    Picker("", selection: verifiedSelection(\.faceScanAwayDelay, reason: "change the Away Auto-Lock delay")) {
                        Text("15 seconds").tag(15.0)
                        Text("30 seconds").tag(30.0)
                        Text("1 minute").tag(60.0)
                        Text("2 minutes").tag(120.0)
                        Text("5 minutes").tag(300.0)
                    }
                    .labelsHidden()
                    .frame(width: 118)
                }
                SettingDivider()
                SettingRow(
                    symbol: "lock.shield", tint: .secondary,
                    title: "Lock action",
                    subtitle: settings.faceScanAwayLockMode == "shield"
                        ? "Uses the in-app Privacy Shield; macOS login still requires your normal authentication"
                        : "Locks macOS natively requiring Touch ID or password"
                ) {
                    Picker("", selection: verifiedSelection(\.faceScanAwayLockMode, reason: "change the Away Auto-Lock action")) {
                        Text("Privacy Shield").tag("shield")
                        Text("macOS Lock").tag("system")
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .frame(width: 196)
                }
            }
            SettingDivider()
            SettingRow(
                symbol: "lock.shield.fill", tint: emerald,
                title: "Privacy Shield (⌃⌥L)",
                subtitle: "After locking manually, choose Scan Face or use Touch ID or your password to open the shield."
            ) {
                Button("Lock Now") {
                    engine.activatePrivacyShield()
                }
                .controlSize(.small)
                .onHover { MouseSoundController.shared.setPreviewHover($0) }
            }
            SettingDivider()
            SettingRow(
                symbol: "eye.slash.fill", tint: .teal,
                title: "Protect private Shade content",
                subtitle: "Unlock Notes, Tasks, Clipboard and Notifications for this visit. Closing the Shade locks them again."
            ) {
                HStack(spacing: 8) {
                    if settings.faceScanPrivacyLock, engine.isPrivacyUnlocked {
                        Button("Lock") { engine.lockPrivacyNow() }
                            .controlSize(.small)
                    }
                    Toggle(
                        "",
                        isOn: protectedToggleBinding(
                            for: \.faceScanPrivacyLock,
                            disableReason: "turn off Shade privacy protection"
                        )
                    )
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .disabled(engine.isAuthenticatingPassword)
                }
            }
            SettingDivider()
            SettingToggleRow(
                symbol: "exclamationmark.shield.fill", tint: .red,
                title: "Auto-lock on unrecognized face",
                subtitle: engine.isEnrolled
                    ? "Requests a macOS lock after 3 failed automatic face checks"
                    : "Set up Face Scan above to enable owner matching",
                isOn: protectedToggleBinding(
                    for: \.faceScanLockOnIntruder,
                    disableReason: "turn off Intruder Auto-Lock"
                )
            )
            SettingDivider()
            SettingToggleRow(
                symbol: "faceid", tint: .indigo,
                title: "Require a mouth gesture",
                subtitle: "A steady look is enough by default. For an extra check, open and close your mouth once per scan.",
                isOn: protectedToggleBinding(for: \.faceScanRequireGesture, disableReason: "turn off the Face Scan gesture")
            )
            SettingDivider()
            SettingToggleRow(
                symbol: "person.2.fill", tint: .orange,
                title: "Shoulder-surfer alert",
                subtitle: "Alerts in the island when multiple faces are in view",
                isOn: protectedToggleBinding(for: \.faceScanShoulderAlert, disableReason: "turn off the multiple-face alert")
            )
            SettingDivider()
            SettingRow(
                symbol: "slider.horizontal.3", tint: .blue,
                title: "Match strictness",
                subtitle: "Adjust how closely each camera sample must match your profile."
            ) {
                Picker("", selection: verifiedSelection(\.faceScanStrictness, reason: "change Face Scan match strictness")) {
                    ForEach(FaceMatchStrictness.allCases) { mode in
                        Text(mode.title).tag(mode.rawValue)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(width: 196)
                .disabled(!engine.isEnrolled)
            }
            SettingDivider()
            SettingToggleRow(
                symbol: "speaker.wave.2.fill", tint: .blue,
                title: "Sound & haptics",
                subtitle: "Subtle confirmation chime and haptic feedback on verification",
                isOn: $settings.faceScanSoundEnabled
            )
        }
    }

    // MARK: - Section 3: Recent Activity

    private var recentActivitySection: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text("RECENT ACTIVITY")
                    .font(.system(size: 10.5, weight: .semibold))
                    .tracking(0.6)
                    .foregroundStyle(.secondary)
                Spacer()
                if !engine.auditLog.isEmpty {
                    Button("Clear") {
                        engine.verifyMacBookPassword(reason: "clear Face Scan activity") { ok, _ in
                            if ok { engine.clearAuditLog() }
                        }
                    }
                        .font(.system(size: 11, weight: .medium))
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 4)

            VStack(spacing: 0) {
                if engine.auditLog.isEmpty {
                    HStack(spacing: 10) {
                        Image(systemName: "checkmark.shield")
                            .font(.system(size: 13))
                            .foregroundStyle(.tertiary)
                        Text("No verification events yet.")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                        Spacer()
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 13)
                } else {
                    ForEach(Array(engine.auditLog.enumerated()), id: \.element.id) { idx, item in
                        if idx > 0 { Divider().padding(.leading, 32) }
                        activityRow(item)
                    }
                }
            }
            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
            )
        }
    }

    private func activityRow(_ item: FaceSecurityEvent) -> some View {
        let dotColor: Color = {
            switch item.outcome {
            case .verified:       return emerald
            case .touchID:        return .blue
            case .denied:         return .red
            case .intruderLocked: return .red
            case .shoulderAlert:  return .orange
            case .awayLocked:     return .orange
            }
        }()

        return HStack(spacing: 10) {
            Circle()
                .fill(dotColor)
                .frame(width: 7, height: 7)
            Text(item.detail)
                .font(.system(size: 12, weight: .medium))
                .lineLimit(1)
            Text("· \(item.reason)")
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Spacer(minLength: 8)
            Text(item.date, format: .dateTime.month(.abbreviated).day().hour().minute())
                .font(.system(size: 11, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9.5)
    }
}

/// Live mirrored circular MacBook camera view shown strictly during active Owner Face setup.
struct EnrollmentCameraPreview: NSViewRepresentable {
    let session: AVCaptureSession

    func makeNSView(context: Context) -> PreviewHost {
        let v = PreviewHost()
        v.attach(session: session)
        return v
    }

    func updateNSView(_ nsView: PreviewHost, context: Context) {
        nsView.attach(session: session)
    }

    static func dismantleNSView(_ nsView: PreviewHost, coordinator: ()) {
        nsView.detach()
    }

    final class PreviewHost: NSView {
        private var previewLayer: AVCaptureVideoPreviewLayer?
        private var startObserver: NSObjectProtocol?

        override init(frame frameRect: NSRect) {
            super.init(frame: frameRect)
            wantsLayer = true
            layer?.backgroundColor = NSColor.black.cgColor
            layer?.masksToBounds = true
        }

        required init?(coder: NSCoder) { fatalError() }

        deinit { detach() }

        func attach(session: AVCaptureSession) {
            if previewLayer?.session === session {
                syncLayerGeometry()
                applyMirroring()
                return
            }
            detach()
            wantsLayer = true
            let p = AVCaptureVideoPreviewLayer(session: session)
            p.videoGravity = .resizeAspectFill
            p.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
            p.frame = bounds
            layer?.addSublayer(p)
            previewLayer = p
            applyMirroring()
            syncLayerGeometry()

            startObserver = NotificationCenter.default.addObserver(
                forName: .AVCaptureSessionDidStartRunning,
                object: session,
                queue: .main
            ) { [weak self] _ in
                self?.syncLayerGeometry()
                self?.applyMirroring()
            }
        }

        func detach() {
            if let obs = startObserver {
                NotificationCenter.default.removeObserver(obs)
                startObserver = nil
            }
            previewLayer?.session = nil
            previewLayer?.removeFromSuperlayer()
            previewLayer = nil
        }

        private func applyMirroring() {
            guard let conn = previewLayer?.connection, conn.isVideoMirroringSupported else { return }
            conn.automaticallyAdjustsVideoMirroring = false
            conn.isVideoMirrored = true
        }

        private func syncLayerGeometry() {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            previewLayer?.frame = bounds
            layer?.masksToBounds = true
            layer?.cornerRadius = min(bounds.width, bounds.height) * 0.5
            CATransaction.commit()
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            syncLayerGeometry()
            applyMirroring()
        }

        override func setFrameSize(_ newSize: NSSize) {
            super.setFrameSize(newSize)
            syncLayerGeometry()
        }

        override func layout() {
            super.layout()
            syncLayerGeometry()
            applyMirroring()
        }
    }
}
