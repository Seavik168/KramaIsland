import AppKit
import SwiftUI

/// Settings ▸ Notifications — Dedicated hub for Dynamic Island notification mirroring,
/// native banner takeover, 7-day history sync, iPhone Mirroring continuity alerts,
/// smart OTP copy, privacy redaction, Inbox actions, and per-app mute filters.
struct NotificationsSettingsView: View {
    @ObservedObject private var settings = AppSettings.shared
    let engineStatus: NotificationWatcher.EngineStatus
    let historyGranted: Bool
    @State private var muteInput = ""
    @State private var syncFeedback: String?

    private var activeCount: Int {
        IslandState.shared?.unreadCount ?? 0
    }

    private var axActive: Bool {
        engineStatus == .fullAndLive || engineStatus == .liveOnly
    }

    private var enginePresentation: (label: String, tint: Color, detail: String) {
        guard settings.notificationsEnabled else {
            return ("Paused", .secondary, "Notification mirroring and Inbox capture are turned off.")
        }
        switch engineStatus {
        case .fullAndLive:
            return ("History + Live", Color(red: 0.19, green: 0.82, blue: 0.35), "Live banners, native banner takeover, and 7-day history are active.")
        case .fullOnly:
            return ("History Active", Color(red: 0.19, green: 0.82, blue: 0.35), "7-day history is active. Allow Notification Center control for instant banners.")
        case .liveOnly:
            return ("Live Banners", .blue, "Capturing live drop-in banners. 7-day history sync is optional.")
        case .needsPermission:
            return ("Setup Needed", .orange, "Allow Notification Center control or Full Disk Access below to mirror alerts.")
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            heroStatusCard

            if let syncFeedback {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.green)
                    Text(syncFeedback)
                        .font(.system(size: 11.5, weight: .medium))
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 13)
                .padding(.vertical, 9)
                .background(Color.green.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.green.opacity(0.22), lineWidth: 0.85))
            }

            if settings.notificationsEnabled {
                captureAndAccessSection
                bannersAndPrivacySection
                inboxAndFiltersSection
            }
        }
        .onChange(of: settings.notificationsEnabled) { _ in
            NotificationCenter.default.post(name: .notchModulesChanged, object: nil)
        }
    }

    // MARK: - Hero Status Card

    private var heroStatusCard: some View {
        let info = enginePresentation
        return HStack(alignment: .center, spacing: 16) {
            ZStack {
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .fill(
                        RadialGradient(
                            colors: [Color(white: 0.14), Color(white: 0.05)],
                            center: .center,
                            startRadius: 4,
                            endRadius: 34
                        )
                    )
                    .frame(width: 54, height: 54)
                    .overlay(
                        RoundedRectangle(cornerRadius: 13, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.08), lineWidth: 0.75)
                    )
                Image(systemName: settings.notificationsEnabled ? "bell.badge.fill" : "bell.slash.fill")
                    .font(.system(size: 22, weight: .medium))
                    .foregroundStyle(info.tint)
            }

            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Text("Notification Center")
                        .font(.system(size: 14.5, weight: .semibold))
                        .lineLimit(1)
                    statusBadge(info.label, tint: info.tint)
                    Spacer(minLength: 8)
                    Toggle("", isOn: $settings.notificationsEnabled)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.small)
                        .accessibilityLabel("Mirror macOS notifications")
                }

                Text(info.detail)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                if settings.notificationsEnabled {
                    HStack(spacing: 8) {
                        Button("Preview Banner") {
                            IslandState.shared?.sendTestNotification()
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .help("Preview your latest notification banner under the notch")

                        Button("Open Inbox") {
                            IslandState.shared?.openShade(tab: .notifications)
                        }
                        .controlSize(.small)
                        .help("Open the Notifications Inbox inside KramaIsland")

                        Button {
                            IslandState.shared?.refreshNotifications(resetDismissed: false)
                            flash("Checked macOS Notification Center for new alerts")
                        } label: {
                            Label("Sync Now", systemImage: "arrow.clockwise")
                                .font(.system(size: 11.5, weight: .medium))
                        }
                        .controlSize(.small)
                        .help("Check macOS Notification Center for newly arrived alerts")
                    }
                    .padding(.top, 2)
                }
            }
        }
        .padding(16)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
        )
    }

    // MARK: - Capture & Access

    private var captureAndAccessSection: some View {
        let inApplications = Bundle.main.bundleURL.path.hasPrefix("/Applications/")
        return SettingSection("Capture & Access") {
            SettingRow(
                symbol: "eye.slash.fill", tint: .purple,
                title: "Replace native banners",
                subtitle: axActive
                    ? "Dismisses macOS top-right banners automatically so only KramaIsland shows"
                    : "Allow control of Notification Center to capture instant banners and dismiss originals"
            ) {
                HStack(spacing: 8) {
                    if settings.replaceSystemNotificationBanner {
                        if axActive {
                            statusBadge("Active", tint: Color(red: 0.19, green: 0.82, blue: 0.35))
                        } else {
                            Button("Allow…") { Permissions.requestControl(of: Permissions.notificationCenterID) }
                                .controlSize(.small)
                        }
                    }
                    Toggle("", isOn: $settings.replaceSystemNotificationBanner)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.small)
                }
            }
            SettingDivider()
            SettingRow(
                symbol: "internaldrive.fill", tint: historyGranted ? .green : .orange,
                title: "7-day notification history",
                subtitle: historyGranted
                    ? "Reading macOS Notification Center locally (strictly read-only)"
                    : (Permissions.scopedAccess
                        ? "In Full Disk Access, select KramaIsland and allow the Notification Center folder."
                        : (inApplications
                            ? "Add KramaIsland from Applications in Full Disk Access, then relaunch."
                            : "Use Reveal to locate KramaIsland, add it in Full Disk Access, then relaunch."))
            ) {
                if historyGranted {
                    statusBadge("Readable", tint: Color(red: 0.19, green: 0.82, blue: 0.35))
                } else {
                    HStack(spacing: 6) {
                        if Permissions.scopedAccess {
                            Button("Folder") {
                                NSWorkspace.shared.activateFileViewerSelecting([NotificationWatcher.databaseURL.deletingLastPathComponent()])
                            }
                            .controlSize(.small)
                            .help("Reveal the Notification Center database folder")
                        }
                        Button("Reveal") {
                            NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
                        }
                        .controlSize(.small)
                        Button("Allow…") { Permissions.ask(.fullDiskAccess) }
                            .controlSize(.small)
                    }
                }
            }
            SettingDivider()
            SettingToggleRow(
                symbol: "iphone", tint: .blue,
                title: "iPhone Mirroring & Continuity alerts",
                subtitle: "Mirror iOS alerts with an iPhone source badge and one-click iPhone Mirroring launch",
                isOn: $settings.notificationsIncludeiPhone
            )
        }
    }

    // MARK: - Banners & Privacy

    private var bannersAndPrivacySection: some View {
        SettingSection("Banners & Privacy") {
            SettingRow(
                symbol: "timer", tint: .secondary,
                title: "Banner duration",
                subtitle: "Time drop-in banners stay visible before collapsing (hover pauses)"
            ) {
                Picker("", selection: $settings.notificationBannerDuration) {
                    Text("3s").tag(3.0)
                    Text("6s").tag(6.0)
                    Text("9s").tag(9.0)
                    Text("12s").tag(12.0)
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(width: 172)
            }
            SettingDivider()
            SettingToggleRow(
                symbol: "key.fill", tint: .cyan,
                title: "Smart 2FA / OTP copy",
                subtitle: "Shows a one-click Copy button when a verification code arrives",
                isOn: $settings.notificationDetectOTP
            )
            SettingDivider()
            SettingToggleRow(
                symbol: "smallcircle.filled.circle.fill", tint: .red,
                title: "Unread dot in compact notch",
                subtitle: "Subtle indicator in the notch ears while alerts wait in Inbox",
                isOn: $settings.notificationUnreadDot
            )
            SettingDivider()
            SettingToggleRow(
                symbol: "speaker.wave.2.fill", tint: .pink,
                title: "Subtle alert chime",
                subtitle: "Soft pop sound when mirrored notifications drop in",
                isOn: $settings.notificationSound
            )
            SettingDivider()
            SettingToggleRow(
                symbol: "lock.fill", tint: .purple,
                title: "Hide notification previews",
                subtitle: "Masks message text and OTP codes across banners, hover, and Inbox",
                isOn: $settings.privacyHideNotificationBody
            )
        }
    }

    // MARK: - Inbox & App Filters

    private var inboxAndFiltersSection: some View {
        let muted = Array(settings.mutedNotificationAppIDs).sorted()
        let recentUnmutedApps: [(id: String, name: String)] = {
            guard let recent = IslandState.shared?.visibleRecent else { return [] }
            var seen = Set<String>()
            var out: [(String, String)] = []
            for note in recent where !note.id.hasPrefix("demo.") {
                if seen.insert(note.bundleID).inserted && !settings.mutedNotificationAppIDs.contains(note.bundleID) {
                    out.append((note.bundleID, note.appName))
                    if out.count >= 6 { break }
                }
            }
            return out
        }()

        return SettingSection("Inbox & App Filters") {
            SettingRow(
                symbol: "tray.full.fill", tint: .indigo,
                title: "Inbox history",
                subtitle: activeCount == 0
                    ? "Inbox is clear · Cleared alerts stay dismissed across sync and relaunch"
                    : "\(activeCount) active \(activeCount == 1 ? "notification" : "notifications") in Inbox"
            ) {
                HStack(spacing: 6) {
                    Button("Restore Cleared") {
                        IslandState.shared?.refreshNotifications(resetDismissed: true)
                        flash("Restored recent macOS Notification Center alerts")
                    }
                    .controlSize(.small)
                    .help("Re-sync recent alerts from macOS Notification Center, including previously cleared items")

                    Button("Clear Inbox") {
                        IslandState.shared?.clearAll()
                        flash("Cleared Inbox notifications")
                    }
                    .controlSize(.small)
                    .disabled(activeCount == 0)
                }
            }
            SettingDivider()
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 12) {
                    Image(systemName: "bell.slash.fill")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 28, height: 28)
                        .background(Color.secondary.opacity(0.14), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    VStack(alignment: .leading, spacing: 1.5) {
                        Text("Muted apps")
                            .font(.system(size: 13, weight: .medium))
                        Text("Ignored by KramaIsland banners and Inbox (macOS notifications stay unaffected)")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 6)
                    if !muted.isEmpty {
                        Button("Unmute All") {
                            settings.mutedNotificationApps = ""
                            flash("Unmuted all apps")
                        }
                        .controlSize(.small)
                    }
                }

                HStack(spacing: 8) {
                    TextField("App name or bundle ID (e.g. com.apple.mail)", text: $muteInput)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12))
                        .onSubmit { addMutedApp() }
                    Button("Mute") { addMutedApp() }
                        .controlSize(.small)
                        .disabled(muteInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                .padding(.leading, 40)

                if !muted.isEmpty {
                    FlowLayout(spacing: 6) {
                        ForEach(muted, id: \.self) { id in
                            Button {
                                settings.setNotificationAppMuted(id, muted: false)
                            } label: {
                                HStack(spacing: 5) {
                                    Text(AppIconCache.name(for: id))
                                        .font(.system(size: 11, weight: .medium))
                                    Image(systemName: "xmark")
                                        .font(.system(size: 8.5, weight: .semibold))
                                        .foregroundStyle(.secondary)
                                }
                                .padding(.horizontal, 9)
                                .padding(.vertical, 4)
                                .background(Color.primary.opacity(0.06), in: Capsule())
                                .overlay(Capsule().strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.75))
                            }
                            .buttonStyle(.plain)
                            .help("Unmute \(AppIconCache.name(for: id))")
                        }
                    }
                    .padding(.leading, 40)
                }

                if !recentUnmutedApps.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Quick mute from recent Inbox:")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(.tertiary)
                        FlowLayout(spacing: 6) {
                            ForEach(recentUnmutedApps, id: \.id) { app in
                                Button {
                                    settings.setNotificationAppMuted(app.id, muted: true)
                                } label: {
                                    HStack(spacing: 4) {
                                        Image(systemName: "bell.slash")
                                            .font(.system(size: 9, weight: .semibold))
                                        Text(app.name)
                                            .font(.system(size: 11, weight: .medium))
                                    }
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 4)
                                    .background(Color.primary.opacity(0.04), in: Capsule())
                                    .overlay(Capsule().strokeBorder(Color.primary.opacity(0.07), lineWidth: 0.75))
                                }
                                .buttonStyle(.plain)
                                .help("Mute \(app.name) in KramaIsland")
                            }
                        }
                    }
                    .padding(.leading, 40)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
        }
    }

    // MARK: - Helpers

    private func addMutedApp() {
        let cleaned = muteInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return }
        let normalized = cleaned.contains(".") ? cleaned : cleaned.lowercased()
        settings.setNotificationAppMuted(normalized, muted: true)
        muteInput = ""
    }

    private func flash(_ message: String) {
        syncFeedback = message
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.8) {
            if syncFeedback == message { syncFeedback = nil }
        }
    }

    private func statusBadge(_ text: String, tint: Color) -> some View {
        HStack(spacing: 4.5) {
            Circle()
                .fill(tint)
                .frame(width: 6, height: 6)
            Text(text)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(tint == .secondary ? Color.secondary : tint)
                .lineLimit(1)
        }
    }
}
