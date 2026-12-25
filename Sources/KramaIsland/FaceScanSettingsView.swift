import AVFoundation
import SwiftUI

struct FaceScanSettingsView: View {
    @ObservedObject private var settings = AppSettings.shared
    @ObservedObject private var engine = FaceScanEngine.shared

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var section = Section.scan
    private let emerald = Color.mint
    private enum Section: String, CaseIterable {
        case scan = "Scan options", privacy = "Protection", activity = "Activity"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let scene = engine.enrollmentScene {
                Group {
                    if engine.isEnrolling { liveEnrollmentStage }
                    else { enrollmentCard(scene) }
                }
                .padding(18)
                .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 18))
                .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(.primary.opacity(0.09)))
            } else {
                ownerSummaryCard
                Picker("Face Scan settings", selection: $section) {
                    ForEach(Section.allCases, id: \.self) { tab in Text(tab.rawValue).tag(tab) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .accessibilityLabel("Face Scan settings")
                Group {
                    switch section {
                    case .scan: unlockWakeSection
                    case .privacy: protectionSection
                    case .activity: recentActivitySection
                    }
                }
                .disabled(engine.isAuthenticatingPassword)
            }
        }
        .animation(reduceMotion || Motion.reduce ? nil : Motion.quick, value: engine.enrollmentScene)
        .onAppear {
            engine.refreshCameraPermission()
            if !engine.isEnrolled { engine.loadProfile() }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            engine.refreshCameraPermission()
        }
        .onDisappear {
            engine.cancelSettingsChanges()
            MouseSoundController.shared.clearPreviewHover()
        }
        .onChange(of: settings.faceScanEnabled) { _ in engine.syncAwayGuard() }
        .onChange(of: settings.faceScanAwayAutoLock) { _ in engine.syncAwayGuard() }
        .onChange(of: settings.faceScanAwayDelay) { _ in engine.syncAwayGuard() }
        .onChange(of: settings.faceScanPrivacyRelockMinutes) { _ in
            engine.syncShadeRelockPolicy(shadeOpen: IslandState.shared?.isShadeOpen ?? false)
        }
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
        FaceProfilePanel(
            enabled: protectedToggleBinding(for: \.faceScanEnabled, disableReason: "turn off Face Scan protection"),
            enrolled: engine.isEnrolled, legacy: engine.hasLegacyProfile,
            cameraDenied: engine.cameraPermissionDenied, sampleCount: engine.enrolledSampleCount,
            busy: engine.isAuthenticatingPassword,
            notice: engine.passwordAuthNotice.isEmpty ? engine.profileStorageNotice : engine.passwordAuthNotice,
            setup: engine.showEnrollmentIntroduction,
            test: { engine.startScan(reason: .manual) },
            camera: { PrivacyPane.open(PrivacyPane.camera) },
            reset: engine.resetEnrolledFaceWithPasswordVerification
        ) {
            FaceScanGlyph(engine: engine, size: 40)
        }
    }

    private var ownerEmblem: some View {
        FaceScanGlyph(engine: engine, size: 40)
            .frame(width: 68, height: 68)
            .background(Color(red: 0.09, green: 0.085, blue: 0.14), in: Circle())
            .overlay(Circle().strokeBorder(emerald.opacity(0.40)))
    }

    private func enrollmentCard(_ scene: FaceEnrollmentScene) -> some View {
        let replacing = engine.isEnrolled || engine.hasLegacyProfile
        return VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 16) {
                ownerEmblem
                VStack(alignment: .leading, spacing: 9) {
                    switch scene {
                    case .introduction:
                        Text(replacing ? "Replace your face profile" : "Set up Face Scan").font(.headline)
                        Text("Verify with macOS to start the camera. Keep only your face in view and follow the three steps below.")
                        Text("Confirm again to save the profile in Keychain. No photos are saved.").foregroundStyle(.secondary)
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
                        Text("The camera is off. Confirm with macOS only if you were the person in the frame. Cancel discards these samples.")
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
                        Text(settings.faceScanRequireGesture ? "Follow the mouth gesture prompt, then hold still." : "Look at the camera and hold still for a moment to scan.")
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
            if scene == .introduction || scene == .review {
                FacePoseGuide(count: scene == .review ? FaceSetupPose.total : 0)
            }
        }
    }

    private var liveEnrollmentStage: some View {
        let previewSize: CGFloat = 168
        let count = FaceSetupPose.sampleCount(progress: engine.enrollProgress)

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

            FaceSampleDial(count: count, diameter: previewSize) {
                Color.black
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
                    .animation(reduceMotion || Motion.reduce ? nil : .easeOut(duration: 0.14), value: engine.enrollFaceLocked)

            }

            VStack(spacing: 4) {
                Text(engine.enrollStatusText.isEmpty ? "Position your face in the frame" : engine.enrollStatusText)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(.primary)
                    .multilineTextAlignment(.center)

                Text("\(count) of \(FaceSetupPose.total) samples captured")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            FacePoseGuide(count: count)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 6)
    }

    // MARK: - Section 1: Wake & Privacy Shield

    private var unlockWakeSection: some View {
        SettingSection("Scanning and wake") {
            SettingRow(symbol: "rectangle.expand.vertical", tint: .secondary, title: "Scan presentation",
                       subtitle: "Expanded shows the scan purpose and live face guide.") {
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
                title: "Privacy Shield on wake",
                subtitle: "A face match opens the shield after sleep or lid close."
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
                title: "Check after macOS unlock",
                subtitle: "Check for a match after you wake or unlock your Mac.",
                isOn: protectedToggleBinding(for: \.faceScanOnWake, disableReason: "disable Face Scan after unlock")
            )
            SettingDivider()
            SettingToggleRow(
                symbol: "touchid", tint: .pink,
                title: "Offer Touch ID or password",
                subtitle: "Use macOS verification if a scan fails.",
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
                subtitle: "Check for your presence after a period of inactivity.",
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
                        ? "Covers the session with the in-app Privacy Shield."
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
                subtitle: settings.faceScanPrivacyRelockMinutes == 0
                    ? "Locks Notes, Tasks, Clipboard and Notifications every time you close the island."
                    : settings.faceScanPrivacyRelockMinutes < 0
                        ? "Unlock Notes, Tasks, Clipboard and Notifications once until your Mac sleeps or locks."
                        : "Unlock Notes, Tasks, Clipboard and Notifications for \(settings.faceScanPrivacyRelockMinutes) minutes without rescanning."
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
            if settings.faceScanPrivacyLock {
                SettingDivider()
                SettingRow(
                    symbol: "clock.arrow.circlepath", tint: .secondary,
                    title: "Re-lock Shade after",
                    subtitle: "How long private items stay unlocked after a scan (always locks on Mac sleep or screen lock)"
                ) {
                    Picker("", selection: $settings.faceScanPrivacyRelockMinutes) {
                        Text("Every close").tag(0)
                        Text("5 minutes").tag(5)
                        Text("15 minutes").tag(15)
                        Text("Until lock").tag(-1)
                    }
                    .labelsHidden()
                    .frame(width: 128)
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
