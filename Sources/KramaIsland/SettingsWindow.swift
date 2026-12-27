import AppKit
import ApplicationServices
import EventKit
import SwiftUI

extension Notification.Name {
    static let notchHotkeyChanged = Notification.Name("KramaIsland.hotkeyChanged")
    static let notchModulesChanged = Notification.Name("KramaIsland.modulesChanged")
    static let notchRecoverPanels = Notification.Name("KramaIsland.recoverPanels")
}

/// Which Settings pane is showing; shared so the menu bar, the island and the updater can pick one.
final class SettingsRouter: ObservableObject {
    static let shared = SettingsRouter()
    @Published var tab = ProcessInfo.processInfo.environment["KRAMAISLAND_SETTINGS_TAB"] ?? "general"
}

enum BrandIcon {
    /// Loads AppIcon.icns directly from the bundle so Settings, Updates, About, and alerts always
    /// display the latest icon rather than a stale LaunchServices cache.
    static let image: NSImage = {
        if let url = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"),
           let img = NSImage(contentsOf: url) {
            return img
        }
        return NSApp.applicationIconImage
    }()
}

final class SettingsWindowController {
    static let shared = SettingsWindowController()
    private var window: NSWindow?

    func show(tab: String? = nil) {
        if let tab { SettingsRouter.shared.tab = tab }
        if window == nil {
            let w = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 880, height: 660),
                styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                backing: .buffered,
                defer: false
            )
            w.minSize = NSSize(width: 760, height: 560)
            w.title = "KramaIsland Settings"
            w.titleVisibility = .hidden
            w.titlebarAppearsTransparent = true
            w.isMovableByWindowBackground = true
            w.contentView = NSHostingView(rootView: SettingsView())
            w.isReleasedWhenClosed = false
            w.center()
            NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: w, queue: .main) { _ in
                IslandState.shared?.setSizePreview(false)
            }
            window = w
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}

// MARK: - Sidebar model

enum SettingsGroup: String, CaseIterable, Identifiable {
    case island = "Island"
    case protection = "Protection"
    case system = "Audio & System"

    var id: String { rawValue }
}

enum SettingsPane: String, CaseIterable, Identifiable {
    case general, notifications, modules, agents, visibility, security, permissions, mouseSound, updates, about

    var id: String { rawValue }

    var group: SettingsGroup {
        switch self {
        case .general, .notifications, .modules, .agents, .visibility: return .island
        case .security, .permissions: return .protection
        case .mouseSound, .updates, .about: return .system
        }
    }

    var sidebarTitle: String {
        switch self {
        case .modules: return "Modules"
        case .mouseSound: return "Mouse Sound"
        case .security: return "Security"
        case .permissions: return "Privacy"
        default: return title
        }
    }

    var title: String {
        switch self {
        case .general: return "General"
        case .notifications: return "Notifications"
        case .modules: return "Modules & Workspaces"
        case .agents: return "Agents"
        case .visibility: return "Visibility"
        case .security: return "Security Guard"
        case .permissions: return "Privacy & Permissions"
        case .mouseSound: return "Mouse Click Sounds"
        case .updates: return "Updates"
        case .about: return "About"
        }
    }

    var subtitle: String {
        switch self {
        case .general: return "Island sizing, Liquid Glass or Normal theme, startup shortcuts, dock navigation, and tiling."
        case .notifications: return "Live banner mirroring, native banner takeover, iPhone Mirroring alerts, OTP copy, and muted apps."
        case .modules: return "Volume & battery alerts, media spectrum, Shelf Pocket, Focus Timer, and Terminal."
        case .agents: return "Automatic hook connection and activity display for Codex, Claude Code, and Gemini CLI."
        case .visibility: return "Multi-display placement, island position, Quiet Mode, and full-screen auto-hide."
        case .security: return "On-device file threat scanning, persistence guard, remote intrusion monitor, and macOS posture."
        case .permissions: return "On-device privacy controls, macOS permission grants, browser bridges, and local data."
        case .mouseSound: return "Studio-crafted acoustic feedback for left and right clicks with independent tone control."
        case .updates: return "Check GitHub Releases and install signed updates in place."
        case .about: return "Version details, signing certificate, and open-source licenses."
        }
    }

    var symbol: String {
        switch self {
        case .general: return "gearshape.fill"
        case .notifications: return "bell.badge.fill"
        case .modules: return "square.grid.2x2.fill"
        case .agents: return "sparkles"
        case .visibility: return "eye.fill"
        case .security: return "checkmark.shield.fill"
        case .permissions: return "lock.shield.fill"
        case .mouseSound: return "computermouse.fill"
        case .updates: return "arrow.down.circle.fill"
        case .about: return "info.circle.fill"
        }
    }

    var tint: Color {
        switch self {
        case .general: return Color(red: 0.45, green: 0.52, blue: 0.62)
        case .notifications: return Color(red: 0.96, green: 0.34, blue: 0.36)
        case .modules: return Color(red: 0.38, green: 0.48, blue: 0.98)
        case .agents: return Color(red: 0.24, green: 0.78, blue: 0.64)
        case .visibility: return Color(red: 0.68, green: 0.44, blue: 0.98)
        case .security: return Color(red: 0.92, green: 0.30, blue: 0.32)
        case .permissions: return Color(red: 0.22, green: 0.78, blue: 0.46)
        case .mouseSound: return Color(red: 0.18, green: 0.66, blue: 0.88)
        case .updates: return Color(red: 0.16, green: 0.60, blue: 1.00)
        case .about: return Color(red: 0.95, green: 0.56, blue: 0.18)
        }
    }

    var searchKeywords: [String] {
        switch self {
        case .general:
            return ["size", "width", "height", "theme", "liquid", "normal", "matte", "black", "appearance", "startup", "login", "hello", "shortcut", "hotkey", "launcher", "dock", "swipe", "hover", "widgets", "tiling", "snap", "grid", "gap", "accent", "glass", "translucent", "christmas", "haptics", "sound"]
        case .notifications:
            return ["notification", "notifications", "inbox", "banner", "otp", "2fa", "iphone", "mirroring", "continuity", "mute", "muted", "chime", "unread", "history", "preview", "replace"]
        case .modules:
            return ["volume", "brightness", "battery", "chime", "music", "now playing", "spectrum", "airpods", "bluetooth", "downloads", "calendar", "weather", "timer", "pomodoro", "focus", "break", "clipboard", "airdrop", "shelf", "pocket", "convert", "terminal", "zsh", "swiftterm", "live activity"]
        case .agents:
            return ["agent", "codex", "claude", "gemini", "hooks", "connect", "auto", "permission", "review", "chart", "activity", "sessions"]
        case .visibility:
            return ["display", "monitor", "screen", "notch", "position", "quiet", "focus", "fullscreen", "video", "hide", "breakthrough"]
        case .security:
            return ["virus", "malware", "hidden", "scan", "patched", "firewall", "posture", "rat", "intrusion", "persistence", "downloads"]
        case .permissions:
            return ["privacy", "accessibility", "full disk", "calendar", "camera", "microphone", "speech", "dictation", "teleprompter", "audio", "bluetooth", "automation", "offline", "clipboard", "reset", "clear", "data"]
        case .mouseSound:
            return ["mouse", "click", "tone", "pebble", "pitch", "left", "right", "acoustic"]
        case .updates:
            return ["update", "version", "release", "github", "dmg", "download", "relaunch"]
        case .about:
            return ["version", "author", "seavik", "license", "mit", "swiftterm", "signing", "certificate", "github"]
        }
    }

    static func matching(_ query: String) -> [SettingsPane] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !trimmed.isEmpty else { return allCases }
        let terms = trimmed.split(whereSeparator: \.isWhitespace).map(String.init)
        return allCases.filter { pane in
            let haystack = ([pane.title, pane.sidebarTitle, pane.subtitle, pane.group.rawValue] + pane.searchKeywords)
                .joined(separator: " ")
                .lowercased()
            return terms.allSatisfy { haystack.contains($0) }
        }
    }
}

// MARK: - Root Settings view

struct SettingsView: View {
    @ObservedObject private var settings = AppSettings.shared
    @ObservedObject private var router = SettingsRouter.shared
    @ObservedObject private var updater = Updater.shared
    @ObservedObject private var volume = VolumeController.shared
    @ObservedObject private var security = SecurityShieldEngine.shared
    @AppStorage("homeFocusMinutes") private var homeFocusMinutes = 10
    @AppStorage("homeBreakMinutes") private var homeBreakMinutes = 5
    @State private var searchQuery = ""
    @State private var launchAtLogin = LaunchAtLogin.isEnabled
    @State private var recording = false
    @State private var accent: Color = Theme.accent
    @State private var perms: [Permission: Permissions.Status] = [:]
    @State private var notificationEngine: NotificationWatcher.EngineStatus = .needsPermission
    @State private var permissionNote: String?
    @State private var copiedShortcutsPath = false
    @State private var clearedLocalData = false
    @State private var showAdvancedIntegrations = false
    @State private var liveSizePreview = false
    @State private var selectedSizeDisplayKey: String = AppSettings.allDisplaysSizeKey
    @State private var screenRefreshTick: Int = 0

    private static let accentSwatches: [(name: String, hex: String, color: Color)] = [
        ("White", "#FFFFFF", .white),
        ("Sky", "#5AC8FA", Color(hex: "#5AC8FA") ?? .cyan),
        ("Blue", "#0A84FF", Color(hex: "#0A84FF") ?? .blue),
        ("Indigo", "#6E7BFF", Color(hex: "#6E7BFF") ?? .indigo),
        ("Purple", "#B591FF", Color(hex: "#B591FF") ?? .purple),
        ("Pink", "#FF6482", Color(hex: "#FF6482") ?? .pink),
        ("Orange", "#FF9F0A", Color(hex: "#FF9F0A") ?? .orange),
        ("Green", "#30D158", Color(hex: "#30D158") ?? .green),
    ]

    private var activePane: SettingsPane {
        SettingsPane(rawValue: router.tab) ?? .general
    }

    private var hasPermissionIssue: Bool {
        guard !perms.isEmpty else { return false }
        return perms[.accessibility]?.grant == .denied || (settings.notificationsEnabled && notificationEngine == .needsPermission)
    }

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Divider()
            detailCanvas
        }
        .frame(minWidth: 760, minHeight: 560)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            accent = Theme.accent
            launchAtLogin = LaunchAtLogin.isEnabled
            liveSizePreview = IslandState.shared?.isSizePreviewActive ?? false
            refreshPermissions()
        }
        .onChange(of: router.tab) { newTab in
            if newTab != "general", liveSizePreview {
                liveSizePreview = false
                IslandState.shared?.setSizePreview(false)
            }
        }
        .onReceive(Timer.publish(every: 2, on: .main, in: .common).autoconnect()) { _ in refreshPermissions() }
        .onReceive(NotificationCenter.default.publisher(for: .notchPermissionsReset)) { _ in refreshPermissions() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)) { _ in
            screenRefreshTick += 1
            if selectedSizeDisplayKey != AppSettings.allDisplaysSizeKey,
               !NSScreen.screens.contains(where: { $0.localizedName == selectedSizeDisplayKey }) {
                selectedSizeDisplayKey = AppSettings.allDisplaysSizeKey
            }
        }
    }

    // MARK: - Sidebar

    private var filteredPanes: [SettingsPane] {
        SettingsPane.matching(searchQuery)
    }

    private var sidebar: some View {
        let matches = filteredPanes
        let isSearching = !searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty

        return VStack(alignment: .leading, spacing: 0) {
            // App brand header below the traffic lights
            HStack(spacing: 10) {
                Image(nsImage: BrandIcon.image)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 34, height: 34)
                VStack(alignment: .leading, spacing: 1) {
                    Text("KramaIsland")
                        .font(.system(size: 13.5, weight: .bold))
                    Text("v\(Updater.currentVersion)")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 36)
            .padding(.bottom, 12)

            // Quick settings filter
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                TextField("Search settings…", text: $searchQuery)
                    .textFieldStyle(.plain)
                    .font(.system(size: 11.5))
                if !searchQuery.isEmpty {
                    Button {
                        searchQuery = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(.tertiary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Clear search")
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5.5)
            .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 7.5, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 7.5, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.75)
            )
            .padding(.horizontal, 10)
            .padding(.bottom, 12)

            ScrollView(showsIndicators: false) {
                if matches.isEmpty {
                    VStack(spacing: 8) {
                        Text("No matching settings")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(.secondary)
                        Button("Clear Search") { searchQuery = "" }
                            .controlSize(.small)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 24)
                } else if isSearching {
                    VStack(spacing: 2.5) {
                        ForEach(matches) { pane in
                            sidebarRow(pane)
                        }
                    }
                    .padding(.horizontal, 10)
                } else {
                    VStack(alignment: .leading, spacing: 12) {
                        ForEach(SettingsGroup.allCases) { group in
                            let items = SettingsPane.allCases.filter { $0.group == group }
                            VStack(alignment: .leading, spacing: 2.5) {
                                Text(group.rawValue.uppercased())
                                    .font(.system(size: 9.5, weight: .semibold))
                                    .tracking(0.55)
                                    .foregroundStyle(.tertiary)
                                    .padding(.horizontal, 10)
                                    .padding(.bottom, 2)
                                ForEach(items) { pane in
                                    sidebarRow(pane)
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.bottom, 10)
                }
            }

            Spacer(minLength: 0)

            Divider().padding(.horizontal, 12)

            HStack(spacing: 5) {
                SidebarFooterButton(symbol: "macwindow", title: "Open", helpText: "Open KramaIsland Shade") {
                    IslandState.shared?.openShade()
                }
                SidebarFooterButton(symbol: "arrow.clockwise", title: "Restart", helpText: "Restart KramaIsland") {
                    QuickSystem.relaunch()
                }
                SidebarFooterButton(symbol: "power", title: "Quit", helpText: "Quit KramaIsland") {
                    NSApp.terminate(nil)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
        }
        .frame(width: 224)
        .frame(maxHeight: .infinity)
        .background(SidebarBackdrop())
        .onChange(of: searchQuery) { query in
            let next = SettingsPane.matching(query)
            if !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
               let first = next.first, !next.contains(activePane) {
                router.tab = first.rawValue
            }
        }
    }

    private func sidebarRow(_ pane: SettingsPane) -> some View {
        let selected = activePane == pane
        let agentFeed = IslandState.shared?.agentFeed
        return Button {
            router.tab = pane.rawValue
        } label: {
            HStack(spacing: 9) {
                Image(systemName: pane.symbol)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(selected ? pane.tint : .secondary)
                    .frame(width: 22, height: 22)
                    .background(selected ? pane.tint.opacity(0.14) : Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                Text(pane.sidebarTitle)
                    .font(.system(size: 12.5, weight: selected ? .semibold : .medium))
                    .foregroundStyle(selected ? .primary : .secondary)
                    .lineLimit(1)
                Spacer()
                if pane == .notifications, settings.notificationsEnabled, notificationEngine == .needsPermission {
                    Circle().fill(Color.orange).frame(width: 6.5, height: 6.5)
                } else if pane == .agents, let agentFeed {
                    if agentFeed.connectedCount > 0 {
                        Circle().fill(Color(red: 0.19, green: 0.82, blue: 0.35)).frame(width: 6.5, height: 6.5)
                    } else if !agentFeed.detectedUnconnectedProviders.isEmpty {
                        Circle().fill(Color.blue).frame(width: 6.5, height: 6.5)
                    }
                } else if pane == .security, security.unacknowledgedThreatCount > 0 {
                    Circle().fill(security.highestActiveSeverity.tint).frame(width: 7, height: 7)
                } else if pane == .permissions, hasPermissionIssue {
                    Circle().fill(Color.orange).frame(width: 7, height: 7)
                } else if pane == .updates, updater.available != nil {
                    Circle().fill(Color.accentColor).frame(width: 7, height: 7)
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 5.5)
            .background(
                selected ? Color.primary.opacity(0.075) : Color.clear,
                in: RoundedRectangle(cornerRadius: 8, style: .continuous)
            )
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    // MARK: - Detail canvas

    private var detailCanvas: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack(alignment: .center, spacing: 12) {
                    Image(systemName: activePane.symbol)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(activePane.tint)
                        .frame(width: 38, height: 38)
                        .background(activePane.tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                    VStack(alignment: .leading, spacing: 3) {
                        Text(activePane.title)
                            .font(.system(size: 21, weight: .semibold))
                        Text(activePane.subtitle)
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.top, 2)

                switch activePane {
                case .general: generalPane
                case .notifications:
                    NotificationsSettingsView(
                        engineStatus: notificationEngine,
                        historyGranted: perms[.fullDiskAccess]?.isGranted == true
                    )
                case .modules: modulesPane
                case .agents: AgentsSettingsView()
                case .visibility: visibilityPane
                case .security: SecuritySettingsView()
                case .permissions: permissionsPane
                case .mouseSound: MouseSoundSettingsView()
                case .updates: UpdatesSettingsView()
                case .about: aboutPane
                }
            }
            .padding(.horizontal, 28)
            .padding(.top, 24)
            .padding(.bottom, 28)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    // MARK: - General

    private var generalPane: some View {
        VStack(alignment: .leading, spacing: 18) {
            islandSizeStudioCard
            appearanceAndFeelSection
            startupAndShortcutSection
            navigationAndHomeSection
            windowTilingSection
        }
    }

    private var startupAndShortcutSection: some View {
        SettingSection("Startup & Shortcuts") {
            SettingToggleRow(
                symbol: "arrow.up.forward.app.fill", tint: .blue,
                title: "Launch at login",
                subtitle: "Start KramaIsland automatically when your Mac starts",
                isOn: Binding(get: { launchAtLogin }, set: { launchAtLogin = $0; LaunchAtLogin.set($0) })
            )
            SettingDivider()
            SettingToggleRow(
                symbol: "menubar.rectangle", tint: .indigo,
                title: "Show menu bar icon",
                subtitle: "Quick access to Shade, AirDrop, Quiet Mode, and Settings",
                isOn: $settings.showMenuBarIcon
            )
            SettingDivider()
            SettingRow(
                symbol: "hand.wave.fill", tint: .cyan,
                title: "Startup \"hello\" greeting",
                subtitle: "Play the 120 Hz cursive greeting under the notch on launch"
            ) {
                HStack(spacing: 8) {
                    Button("Preview") {
                        IslandState.shared?.showHelloGreeting(force: true)
                    }
                    .controlSize(.small)
                    .help("Play the cursive \"hello\" greeting right under your notch")
                    Toggle("", isOn: $settings.helloGreetingEnabled)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.small)
                }
            }
            if settings.helloGreetingEnabled {
                SettingDivider()
                SettingRow(
                    symbol: "sparkles", tint: .secondary,
                    title: "Greeting frequency",
                    subtitle: "Play on every start and restart, or once per MacBook reboot"
                ) {
                    Picker("", selection: $settings.helloGreetingMode) {
                        Text("Every Start").tag("always")
                        Text("Reboot Only").tag("boot")
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .frame(width: 184)
                }
            }
            SettingDivider()
            SettingRow(
                symbol: "command", tint: .purple,
                title: "Command Launcher shortcut",
                subtitle: Permissions.canInterceptKeys
                    ? "Global shortcut access is available"
                    : "Review key access under \(Permission.accessibility.title)"
            ) {
                HStack(spacing: 8) {
                    Text(settings.hotkeyDescription.replacingOccurrences(of: "Space", with: " Space").trimmingCharacters(in: .whitespaces))
                        .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(.primary)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .strokeBorder(Color.primary.opacity(0.10), lineWidth: 0.75)
                        )
                    Button(recording ? "Press keys…" : "Change…") { recording.toggle() }
                        .controlSize(.small)
                        .background(KeyRecorder(active: $recording) { code, flags in
                            settings.hotkeyKeyCode = code
                            settings.hotkeyModifiers = Int(flags.rawValue)
                            NotificationCenter.default.post(name: .notchHotkeyChanged, object: nil)
                        })
                }
            }
            SettingDivider()
            SettingToggleRow(
                symbol: "keyboard", tint: .blue,
                title: "Global workspace keys (⌃⌘0–9)",
                subtitle: "Jump directly to any workspace from other apps when key interception is active",
                isOn: $settings.globalWorkspaceKeys
            )
        }
    }

    private var navigationAndHomeSection: some View {
        SettingSection("Navigation & Home") {
            SettingRow(
                symbol: "square.grid.2x2.fill", tint: .blue,
                title: "Open island to",
                subtitle: "Workspace displayed when opening KramaIsland"
            ) {
                Picker("Open island to", selection: $settings.shadeStartTab) {
                    ForEach(settings.availableTabs) { tab in Text(tab.title).tag(tab.rawValue) }
                }
                .labelsHidden()
                .frame(width: 128)
            }
            SettingDivider()
            SettingRow(
                symbol: "rectangle.3.group.fill", tint: .cyan,
                title: "Home widgets",
                subtitle: "\(settings.homeWidgetOrder.count) active widgets · Choose from 13 native Home modules"
            ) {
                HStack(spacing: 6) {
                    Button("Reset") {
                        settings.homeWidgetOrder = HomeWidget.defaults.map(\.rawValue)
                    }
                    .controlSize(.small)
                    .disabled(settings.homeWidgetOrder == HomeWidget.defaults.map(\.rawValue))
                    Button("Edit Widgets…") {
                        IslandState.shared?.editWidgets()
                    }
                    .controlSize(.small)
                }
            }
            SettingDivider()
            SettingToggleRow(
                symbol: "rectangle.bottomthird.inset.filled", tint: .indigo,
                title: "Compact dock",
                subtitle: "Keep 5 primary tabs in the floating dock and extra tools under the ellipsis menu",
                isOn: $settings.compactDock
            )
            if settings.compactDock {
                SettingDivider()
                SettingRow(
                    symbol: "menubar.rectangle", tint: .indigo,
                    title: "Dock style",
                    subtitle: "When hidden, switch tabs from the ellipsis menu or ⌘0–9"
                ) {
                    Picker("Dock style", selection: $settings.compactDockStyle) {
                        Text("Icons").tag("icons")
                        Text("Names").tag("labels")
                        Text("Hidden").tag("hidden")
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .frame(width: 198)
                }
            }
            SettingDivider()
            SettingToggleRow(
                symbol: "hand.draw", tint: .blue,
                title: "Trackpad swipe gestures",
                subtitle: "Swipe sideways to switch dock tabs, skip tracks on the closed player, or dismiss banners",
                isOn: $settings.workspaceSwipes
            )
            SettingDivider()
            SettingToggleRow(
                symbol: "cursorarrow.click", tint: .teal,
                title: "Open on hover",
                subtitle: "Turn off to open the island only on click or drag",
                isOn: $settings.openOnHover
            )
            if settings.openOnHover {
                SettingDivider()
                SettingToggleRow(
                    symbol: "cursorarrow", tint: .teal,
                    title: "Show widgets on hover",
                    subtitle: "Preview Home without switching apps or taking keyboard focus",
                    isOn: $settings.showWidgetsOnHover
                )
                SettingDivider()
                SettingRow(
                    symbol: "cursorarrow.motionlines", tint: .teal,
                    title: "Hover & close timing",
                    subtitle: "Open delay before expanding and grace period after leaving"
                ) {
                    HStack(spacing: 12) {
                        HStack(spacing: 5) {
                            Text("Open")
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(.secondary)
                            Slider(value: $settings.hoverDelay, in: 0...0.5, step: 0.01)
                                .controlSize(.small)
                                .frame(width: 78)
                            Text(settings.hoverDelay < 0.005 ? "0 ms" : "\(Int((settings.hoverDelay * 1000).rounded())) ms")
                                .font(.system(size: 10.5, weight: .medium, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                                .frame(width: 42, alignment: .trailing)
                        }
                        HStack(spacing: 5) {
                            Text("Close")
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(.secondary)
                            Slider(value: $settings.hoverCloseDelay, in: 0...2, step: 0.02)
                                .controlSize(.small)
                                .frame(width: 78)
                            Text("\(Int((settings.hoverCloseDelay * 1000).rounded())) ms")
                                .font(.system(size: 10.5, weight: .medium, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                                .frame(width: 46, alignment: .trailing)
                        }
                    }
                }
            }
        }
    }

    private var windowTilingSection: some View {
        SettingSection("Window Tiling & Grid") {
            SettingToggleRow(
                symbol: "rectangle.split.3x1", tint: .indigo,
                title: "Drag-to-notch Smart Tiling",
                subtitle: "Drag any window onto the Dynamic Island to snap or build multi-app layouts",
                isOn: $settings.smartTilingEnabled
            )
            SettingDivider()
            SettingToggleRow(
                symbol: "macwindow.on.rectangle", tint: .blue,
                title: "Global ⌃⌥ snap shortcuts",
                subtitle: "Arrows for halves · ⌃⌥↩ fill · ⌃⌥C center · ⌃⌥G custom grid · ⌃⌥⌫ restore",
                isOn: $settings.windowSnapShortcuts
            )
            SettingDivider()
            projectGridStudioRow
            SettingDivider()
            SettingRow(
                symbol: "square.split.2x2", tint: .secondary,
                title: "Window gap",
                subtitle: "Spacing around and between tiled windows"
            ) {
                Picker("", selection: $settings.windowSnapGap) {
                    Text("None").tag(0.0)
                    Text("6 pt").tag(6.0)
                    Text("12 pt").tag(12.0)
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(width: 168)
            }
        }
    }

    private var appearanceAndFeelSection: some View {
        SettingSection("Appearance & Theme") {
            IslandThemePickerRow(selection: Binding(
                get: { settings.islandTheme },
                set: { newTheme in
                    guard settings.islandTheme != newTheme else { return }
                    Feedback.tap()
                    if Motion.reduce {
                        settings.islandTheme = newTheme
                    } else {
                        withAnimation(.easeOut(duration: 0.16)) {
                            settings.islandTheme = newTheme
                        }
                    }
                }
            ))
            SettingDivider()
            SettingToggleRow(
                symbol: "shadow", tint: .secondary,
                title: "Drop shadow when open",
                subtitle: "Soft ambient shadow when expanded; flat while resting",
                isOn: $settings.islandShadow
            )
            SettingDivider()
            SettingRow(
                symbol: "paintpalette.fill", tint: .pink,
                title: "Accent color",
                subtitle: "Highlights, active controls, and progress rings"
            ) {
                HStack(spacing: 8) {
                    ForEach(Self.accentSwatches, id: \.hex) { swatch in
                        let isCurrent = settings.accentHex.uppercased() == swatch.hex
                        Button {
                            accent = swatch.color
                            settings.accentHex = swatch.hex
                        } label: {
                            ZStack {
                                Circle()
                                    .fill(swatch.color)
                                    .frame(width: 17, height: 17)
                                    .overlay(Circle().strokeBorder(Color.black.opacity(0.14), lineWidth: 0.75))
                                if isCurrent {
                                    Circle()
                                        .fill(swatch.hex == "#FFFFFF" ? Color.black.opacity(0.75) : Color.white)
                                        .frame(width: 6, height: 6)
                                        .shadow(color: .black.opacity(0.25), radius: 1)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                        .help(swatch.name)
                        .accessibilityLabel("\(swatch.name) accent color")
                    }
                    ColorPicker("", selection: $accent, supportsOpacity: false)
                        .labelsHidden()
                        .frame(width: 24)
                        .onChange(of: accent) { newValue in settings.accentHex = NSColor(newValue).hexString }
                }
            }
            SettingDivider()
            SettingToggleRow(
                symbol: "snowflake", tint: ChristmasPalette.silver,
                title: "Christmas theme",
                subtitle: "Snowfall and a sleigh along the top edge of the island",
                isOn: $settings.christmasThemeEnabled
            )
            SettingDivider()
            SettingToggleRow(
                symbol: "hand.tap.fill", tint: .orange,
                title: "Haptic feedback",
                subtitle: "Subtle Force Touch trackpad clicks on toggles and alerts",
                isOn: $settings.haptics
            )
            SettingDivider()
            SettingToggleRow(
                symbol: "speaker.wave.2.fill", tint: .blue,
                title: "System sound effects",
                subtitle: "Soft macOS audio cues for interactions and notifications",
                isOn: $settings.sounds
            )
        }
    }

    // MARK: - Modules

    private var modulesPane: some View {
        VStack(alignment: .leading, spacing: 18) {
            volumeAndBatterySection
            liveMonitorsSection
            shadeWidgetsSection
        }
        .onChange(of: settings.mediaEnabled) { _ in NotificationCenter.default.post(name: .notchModulesChanged, object: nil) }
        .onChange(of: settings.clipboardEnabled) { _ in NotificationCenter.default.post(name: .notchModulesChanged, object: nil) }
        .onChange(of: settings.downloadsEnabled) { _ in NotificationCenter.default.post(name: .notchModulesChanged, object: nil) }
        .onChange(of: settings.bluetoothEnabled) { _ in NotificationCenter.default.post(name: .notchModulesChanged, object: nil) }
        .onChange(of: settings.batteryAlertsEnabled) { _ in NotificationCenter.default.post(name: .notchModulesChanged, object: nil) }
        .onChange(of: settings.calendarEnabled) { _ in NotificationCenter.default.post(name: .notchModulesChanged, object: nil) }
        .onChange(of: settings.weatherEnabled) { _ in NotificationCenter.default.post(name: .notchModulesChanged, object: nil) }
        .onChange(of: settings.weatherAutoRefresh) { enabled in
            if !enabled { IslandState.shared?.weather.cancelAutomaticUpdate() }
        }
        .onChange(of: settings.timerEnabled) { _ in NotificationCenter.default.post(name: .notchModulesChanged, object: nil) }
        .onChange(of: settings.timerLiveActivityEnabled) { _ in NotificationCenter.default.post(name: .notchModulesChanged, object: nil) }
        .onChange(of: settings.downloadLiveActivityEnabled) { _ in NotificationCenter.default.post(name: .notchModulesChanged, object: nil) }
        .onChange(of: settings.indicatorsEnabled) { _ in NotificationCenter.default.post(name: .notchModulesChanged, object: nil) }
        .onDisappear { MouseSoundController.shared.clearPreviewHover() }
    }

    private var volumeAndBatterySection: some View {
        SettingSection("Volume & Battery") {
            SettingToggleRow(
                symbol: "speaker.wave.3.fill", tint: .blue,
                title: "Volume HUD",
                subtitle: "Interactive 120 fps volume bar with click-and-drag scrubbing",
                isOn: $settings.volumeHUDEnabled
            )
            if settings.volumeHUDEnabled {
                SettingDivider()
                SettingToggleRow(symbol: "slider.horizontal.3", tint: .cyan, title: "Compact indicators",
                                 subtitle: "Show only the icon, bar and value for volume and brightness",
                                 isOn: $settings.minimalIndicators)
                SettingDivider()
                SettingRow(
                    symbol: "eye.slash.fill", tint: .secondary,
                    title: "Replace native volume popup",
                    subtitle: volume.isInterceptingKeys
                        ? "Hardware volume keys show KramaIsland instead of macOS OSD"
                        : "Key interception is off. The macOS volume popup stays available."
                ) {
                    HStack(spacing: 8) {
                        if settings.replaceSystemVolumeHUD {
                            if volume.isInterceptingKeys {
                                statusIndicator("Active", tint: .green)
                            } else {
                                Button("Allow…") { Permissions.ask(.accessibility) }
                                    .controlSize(.small)
                            }
                        }
                        Toggle("", isOn: $settings.replaceSystemVolumeHUD)
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .controlSize(.small)
                    }
                }
                if settings.replaceSystemVolumeHUD {
                    SettingDivider()
                    SettingToggleRow(symbol: "sun.max.fill", tint: .orange, title: "Brightness keys",
                                     subtitle: "Use the island on supported displays. Requires key interception.",
                                     isOn: $settings.brightnessHUD)
                }
                SettingDivider()
                SettingToggleRow(
                    symbol: "waveform", tint: .secondary,
                    title: "Volume key feedback sound",
                    subtitle: "Play the soft macOS pop on volume steps (hold ⇧ to invert)",
                    isOn: $settings.volumeFeedbackSound
                )
            }
            SettingDivider()
            SettingToggleRow(
                symbol: "battery.100percent.bolt", tint: .green,
                title: "Battery & charger alerts",
                subtitle: "Full charge, low-battery, and power alerts with 48 kHz studio chimes",
                isOn: $settings.batteryAlertsEnabled
            )
            if settings.batteryAlertsEnabled {
                if let liveStatus = IslandState.shared?.status {
                    SettingDivider()
                    LiveBatteryStatusRow(status: liveStatus)
                }
                SettingDivider()
                SettingRow(
                    symbol: "checkmark.circle.fill", tint: .green,
                    title: "Full battery alert",
                    subtitle: "Harmonic completion chime when your Mac reaches target charge"
                ) {
                    HStack(spacing: 8) {
                        Picker("", selection: $settings.batteryFullThreshold) {
                            Text("100%").tag(100)
                            Text("95%").tag(95)
                            Text("90%").tag(90)
                            Text("80%").tag(80)
                        }
                        .labelsHidden()
                        .frame(width: 78)
                        .disabled(!settings.batteryFullAlertEnabled)
                        Button("Test") {
                            IslandState.shared?.previewBatteryFullAlert()
                        }
                        .controlSize(.small)
                        .onHover { MouseSoundController.shared.setPreviewHover($0) }
                        Toggle("", isOn: $settings.batteryFullAlertEnabled)
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .controlSize(.small)
                    }
                }
                SettingDivider()
                SettingRow(
                    symbol: "battery.25percent", tint: .orange,
                    title: "Low battery alert",
                    subtitle: "Warm chime at your threshold plus 10% and 5% critical warnings"
                ) {
                    HStack(spacing: 8) {
                        Picker("", selection: $settings.batteryLowThreshold) {
                            Text("30%").tag(30)
                            Text("25%").tag(25)
                            Text("20%").tag(20)
                            Text("15%").tag(15)
                        }
                        .labelsHidden()
                        .frame(width: 78)
                        .disabled(!settings.batteryLowAlertEnabled)
                        Button("Test") {
                            IslandState.shared?.previewBatteryLowAlert()
                        }
                        .controlSize(.small)
                        .onHover { MouseSoundController.shared.setPreviewHover($0) }
                        Toggle("", isOn: $settings.batteryLowAlertEnabled)
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .controlSize(.small)
                    }
                }
                SettingDivider()
                SettingRow(
                    symbol: "bolt.fill", tint: .teal,
                    title: "Charger connected chime",
                    subtitle: "Subtle rising fifth chime when connecting MagSafe or USB-C power"
                ) {
                    HStack(spacing: 8) {
                        Button("Test") {
                            IslandState.shared?.previewChargerAlert()
                        }
                        .controlSize(.small)
                        .onHover { MouseSoundController.shared.setPreviewHover($0) }
                        Toggle("", isOn: $settings.batteryChargerChimeEnabled)
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .controlSize(.small)
                    }
                }
                SettingDivider()
                SettingRow(
                    symbol: "speaker.wave.2.fill", tint: .secondary,
                    title: "Battery chime volume",
                    subtitle: "Loudness for full charge, low battery, and charger chimes"
                ) {
                    HStack(spacing: 8) {
                        Slider(value: $settings.batteryAlertVolume, in: 0.15...1.0, step: 0.05) { editing in
                            if !editing, settings.batteryAlertSoundEnabled {
                                BatteryAlertSound.shared.play(.chargerConnected)
                            }
                        }
                        .frame(width: 112)
                        .disabled(!settings.batteryAlertSoundEnabled)
                        .onHover { MouseSoundController.shared.setPreviewHover($0) }
                        Text("\(Int((settings.batteryAlertVolume * 100).rounded()))%")
                            .font(.system(size: 11, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .frame(width: 34, alignment: .trailing)
                        Toggle("", isOn: $settings.batteryAlertSoundEnabled)
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .controlSize(.small)
                    }
                }
            }
        }
    }

    private var liveMonitorsSection: some View {
        SettingSection("Media & Live Monitors") {
            SettingRow(
                symbol: "music.note", tint: .pink,
                title: "Now Playing & Music workspace",
                subtitle: "Apple Music, Spotify, VLC, YouTube, browser media, mixer, queue, and timed lyrics"
            ) {
                HStack(spacing: 8) {
                    if settings.mediaEnabled {
                        Button("Open Music") {
                            IslandState.shared?.openShade(tab: .music)
                        }
                        .controlSize(.small)
                    }
                    Toggle("", isOn: $settings.mediaEnabled)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.small)
                }
            }
            if settings.mediaEnabled {
                if #available(macOS 14.2, *) {
                    SettingDivider()
                    SettingToggleRow(symbol: "waveform", tint: .pink, title: "Real-time audio spectrum",
                                     subtitle: "Uses System Audio Recording for live 4-band bars during playback. No audio is saved.",
                                     isOn: $settings.realSpectrum)
                }
                SettingDivider()
                SettingToggleRow(symbol: "macwindow", tint: .pink, title: "Hide when player is in front",
                                 subtitle: "Keep the closed island clear while using the source app.",
                                 isOn: $settings.hidePlayerInFront)
                SettingDivider()
                SettingToggleRow(symbol: "pause.circle", tint: .pink, title: "Hide paused media",
                                 subtitle: "Resume from Home or Music.", isOn: $settings.hidePausedPlayer)
            }
            SettingDivider()
            SettingToggleRow(
                symbol: "airpodspro", tint: .cyan,
                title: "Bluetooth & AirPods",
                subtitle: "Connection alerts with left, right, and case battery levels",
                isOn: $settings.bluetoothEnabled
            )
            SettingDivider()
            SettingToggleRow(
                symbol: "arrow.down.circle.fill", tint: .indigo,
                title: "Downloads progress",
                subtitle: "Live progress ring for active downloads in ~/Downloads",
                isOn: $settings.downloadsEnabled
            )
            if settings.downloadsEnabled && DownloadLiveActivity.supported {
                SettingDivider()
                SettingToggleRow(
                    symbol: "livephoto", tint: .cyan,
                    title: "Downloads Live Activity",
                    subtitle: "Mirror active ~/Downloads progress in the macOS Dynamic Island or menu bar. Hidden in Quiet Mode.",
                    isOn: $settings.downloadLiveActivityEnabled
                )
            }
            SettingDivider()
            SettingToggleRow(
                symbol: "waveform.badge.mic", tint: .orange,
                title: "Privacy & Focus indicators",
                subtitle: "Compact badges while microphone, camera, or Focus is active",
                isOn: $settings.indicatorsEnabled
            )
        }
    }

    private var shadeWidgetsSection: some View {
        SettingSection("Workspaces & Widgets") {
            SettingToggleRow(
                symbol: "calendar", tint: .red,
                title: "Calendar & agenda",
                subtitle: "Side-by-side month, daily agenda, and one-click Join for Zoom, Meet, and Teams",
                isOn: $settings.calendarEnabled
            )
            SettingDivider()
            SettingToggleRow(
                symbol: "cloud.sun.fill", tint: .blue,
                title: "Local Weather",
                subtitle: "Open-Meteo uses your approximate location. Turning Weather off clears the saved forecast.",
                isOn: $settings.weatherEnabled
            )
            if settings.weatherEnabled {
                SettingDivider()
                SettingToggleRow(
                    symbol: "arrow.triangle.2.circlepath", tint: .cyan,
                    title: "Auto-update weather",
                    subtitle: "Send rounded coordinates to Open-Meteo every 30 minutes while Weather is open. Hover previews use saved data.",
                    isOn: $settings.weatherAutoRefresh
                )
            }
            SettingDivider()
            SettingToggleRow(
                symbol: "timer", tint: .orange,
                title: "Focus Timer, Pomodoro & Stopwatch",
                subtitle: "Countdown presets, lap stopwatch, progress ring, and completion chime",
                isOn: $settings.timerEnabled
            )
            if settings.timerEnabled {
                SettingDivider()
                SettingRow(
                    symbol: "clock.fill", tint: .orange,
                    title: "Default Focus & Break durations",
                    subtitle: "Remembered across sessions for the Home Focus Timer widget"
                ) {
                    HStack(spacing: 10) {
                        HStack(spacing: 4) {
                            Text("Focus")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(.secondary)
                            Picker("", selection: $homeFocusMinutes) {
                                ForEach([5, 10, 15, 20, 25, 30, 45, 60], id: \.self) { m in
                                    Text("\(m)m").tag(m)
                                }
                            }
                            .labelsHidden()
                            .frame(width: 68)
                        }
                        HStack(spacing: 4) {
                            Text("Break")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(.secondary)
                            Picker("", selection: $homeBreakMinutes) {
                                ForEach([3, 5, 10, 15, 20], id: \.self) { m in
                                    Text("\(m)m").tag(m)
                                }
                            }
                            .labelsHidden()
                            .frame(width: 68)
                        }
                    }
                }
                if TimerLiveActivity.supported {
                    SettingDivider()
                    SettingToggleRow(
                        symbol: "livephoto", tint: .orange,
                        title: "Timer Live Activity",
                        subtitle: "Interactive countdown with Pause & Stop in the macOS Dynamic Island or menu bar. Hidden in Quiet Mode.",
                        isOn: $settings.timerLiveActivityEnabled
                    )
                }
            }
            SettingDivider()
            SettingToggleRow(
                symbol: "doc.on.clipboard.fill", tint: .teal,
                title: "Clipboard history",
                subtitle: "Session copies with source app; automatically clears on shutdown",
                isOn: $settings.clipboardEnabled
            )
            SettingDivider()
            SettingToggleRow(
                symbol: "dot.radiowaves.left.and.right", tint: .blue,
                title: "AirDrop drop zone",
                subtitle: "Drag any file or image to the notch to AirDrop immediately",
                isOn: $settings.airDropEnabled
            )
            SettingDivider()
            SettingRow(
                symbol: "tray.full.fill", tint: .indigo,
                title: "File Shelf, Pocket & Converter",
                subtitle: "Pin files, export copies to ~/Downloads/KramaIsland Pocket, convert PNG/JPG/HEIC/PDF/MP4/M4A/ZIP"
            ) {
                HStack(spacing: 8) {
                    if settings.shelfEnabled {
                        Button("Open Pocket") {
                            let url = ShelfAction.pocket
                            if FileManager.default.fileExists(atPath: url.path) {
                                NSWorkspace.shared.open(url)
                            } else {
                                NSWorkspace.shared.open(url.deletingLastPathComponent())
                            }
                        }
                        .controlSize(.small)
                        .help("Open ~/Downloads/KramaIsland Pocket in Finder")
                    }
                    Toggle("", isOn: $settings.shelfEnabled)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.small)
                }
            }
            SettingDivider()
            SettingToggleRow(
                symbol: "switch.2", tint: .purple,
                title: "Quick toggles",
                subtitle: "Dark Mode, Keep Awake, Wi-Fi, Camera Mirror, Quiet, and Focus",
                isOn: $settings.quickTogglesEnabled
            )
            SettingDivider()
            SettingRow(
                symbol: "terminal.fill", tint: .secondary,
                title: "Embedded Terminal (⌘9)",
                subtitle: IslandTerminal.shared.running
                    ? "Local zsh session running in background (SwiftTerm)"
                    : "Start an interactive local zsh shell inside KramaIsland whenever needed"
            ) {
                HStack(spacing: 8) {
                    if IslandTerminal.shared.running {
                        statusIndicator("Running", tint: .green)
                    }
                    Button("Open Terminal") {
                        IslandState.shared?.openShade(tab: .terminal)
                    }
                    .controlSize(.small)
                }
            }
        }
    }

    // MARK: - Visibility

    private var visibilityPane: some View {
        VStack(alignment: .leading, spacing: 18) {
            displayPlacementStudioCard
            quietModeSection
            autoHideSection
        }
    }

    private var displayPlacementStudioCard: some View {
        let screens = connectedScreens
        let targets = NotchGeometry.targetScreens
        let activeModes: [(String, String, String)] = [
            ("all", "All Displays", "rectangle.on.rectangle"),
            ("cursor", "Follow Cursor", "cursorarrow.click.2"),
            ("auto", "Notch Only", "laptopcomputer"),
            ("main", "Main Only", "display"),
        ]

        return VStack(alignment: .leading, spacing: 13) {
            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 8) {
                        Text("Display Placement")
                            .font(.system(size: 14, weight: .semibold))
                        statusIndicator(
                            "\(targets.count) \(targets.count == 1 ? "Display" : "Displays") Active",
                            tint: .green
                        )
                    }
                    Text(displayStatusSummary)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .lineSpacing(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 4)
            }

            HStack(spacing: 3) {
                ForEach(activeModes, id: \.0) { tag, label, symbol in
                    let selected = settings.displayPreference == tag
                    Button {
                        settings.displayPreference = tag
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: symbol)
                                .font(.system(size: 10, weight: .medium))
                            Text(label)
                                .font(.system(size: 11, weight: selected ? .semibold : .medium))
                                .lineLimit(1)
                                .minimumScaleFactor(0.85)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 6)
                        .foregroundStyle(selected ? Color.white : Color.primary.opacity(0.80))
                        .background(
                            selected ? Color.accentColor : Color.clear,
                            in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                        )
                        .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(3)
            .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 9, style: .continuous))

            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Island position").font(.system(size: 12.5, weight: .medium))
                    Text("Automatic leaves the system Dynamic Island clear on built-in touch displays.")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 4)
                Picker("Island position", selection: $settings.islandPlacement) {
                    Text("Automatic").tag("auto")
                    Text("Top edge").tag("edge")
                    Text("Below menu bar").tag("below")
                }
                .labelsHidden()
                .frame(width: 160)
            }

            if screens.count > 1 {
                HStack(alignment: .center, spacing: 8) {
                    Text("Pin specific monitor:")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: true, vertical: false)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(screens.map(\.localizedName), id: \.self) { name in
                                let selected = settings.displayPreference == name
                                Button(name) {
                                    settings.displayPreference = name
                                }
                                .font(.system(size: 11, weight: selected ? .semibold : .medium))
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 4)
                                .foregroundStyle(selected ? Color.white : Color.primary.opacity(0.82))
                                .background(
                                    selected ? Color.accentColor : Color.primary.opacity(0.06),
                                    in: Capsule()
                                )
                                .buttonStyle(.plain)
                            }
                        }
                    }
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

    private var quietModeSection: some View {
        SettingSection("Quiet Mode") {
            SettingToggleRow(
                symbol: "bell.slash.fill", tint: .pink,
                title: "Quiet Mode",
                subtitle: settings.quietManualOn && settings.quietUntil > 0
                    ? "Active until \(Date(timeIntervalSince1970: settings.quietUntil).formatted(date: .omitted, time: .shortened))"
                    : "Suppress HUDs and notification banners while keeping hover & click active",
                isOn: Binding(get: { settings.quietManualOn }, set: { settings.setQuiet($0) })
            )
            SettingDivider()
            SettingToggleRow(
                symbol: "moon.fill", tint: .purple,
                title: "Follow macOS Focus",
                subtitle: "Enable Quiet Mode automatically whenever any Focus is active",
                isOn: $settings.quietWithFocus
            )
            SettingDivider()
            SettingToggleRow(
                symbol: "eye.slash.fill", tint: .secondary,
                title: "Hide compact ears while quiet",
                subtitle: "Keep the resting notch clean without artwork or indicators",
                isOn: $settings.quietHidesEars
            )
            SettingDivider()
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 12) {
                    Image(systemName: "bell.badge.fill")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(.orange)
                        .frame(width: 28, height: 28)
                        .background(Color.orange.opacity(0.14), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    VStack(alignment: .leading, spacing: 1.5) {
                        Text("Allow breakthroughs")
                            .font(.system(size: 12.5, weight: .medium))
                            .fixedSize(horizontal: false, vertical: true)
                        Text("Critical alerts permitted to bypass Quiet Mode")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                }

                HStack(spacing: 8) {
                    breakthroughChip(title: "Timer", symbol: "timer", isOn: $settings.quietAllowTimer)
                    breakthroughChip(title: "Low Battery", symbol: "battery.25percent", isOn: $settings.quietAllowLowBattery)
                    breakthroughChip(title: "Shortcuts", symbol: "sparkles", isOn: $settings.quietAllowCustom)
                    Spacer(minLength: 0)
                }
                .padding(.leading, 40)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
        }
    }

    private func breakthroughChip(title: String, symbol: String, isOn: Binding<Bool>) -> some View {
        Button {
            isOn.wrappedValue.toggle()
        } label: {
            HStack(spacing: 5) {
                Image(systemName: symbol)
                    .font(.system(size: 10, weight: .semibold))
                Text(title)
                    .font(.system(size: 11, weight: .medium))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .foregroundStyle(isOn.wrappedValue ? Color.accentColor : Color.secondary)
            .background(
                isOn.wrappedValue ? Color.accentColor.opacity(0.12) : Color.primary.opacity(0.04),
                in: Capsule()
            )
            .overlay(
                Capsule().strokeBorder(
                    isOn.wrappedValue ? Color.accentColor.opacity(0.28) : Color.primary.opacity(0.08),
                    lineWidth: 0.75
                )
            )
        }
        .buttonStyle(.plain)
    }

    private var autoHideSection: some View {
        SettingSection("Auto-Hide") {
            SettingToggleRow(
                symbol: "play.rectangle.fill", tint: .indigo,
                title: "Hide in full-screen videos & apps",
                subtitle: "Automatically hides the island per-display during full-screen playback",
                isOn: $settings.hideInFullscreen
            )
            if settings.hideInFullscreen {
                SettingDivider()
                SettingRow(
                    symbol: "line.3.horizontal.decrease.circle", tint: .secondary,
                    title: "Auto-hide scope",
                    subtitle: "Hide on every full-screen Space or only videos and browsers"
                ) {
                    Picker("", selection: $settings.hideInFullscreenMode) {
                        Text("All Apps").tag("all")
                        Text("Videos Only").tag("video")
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .frame(width: 196)
                }
            }
            SettingDivider()
            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 12) {
                    Image(systemName: "app.dashed")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 28, height: 28)
                        .background(Color.secondary.opacity(0.14), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    VStack(alignment: .leading, spacing: 1.5) {
                        Text("Hidden apps")
                            .font(.system(size: 12.5, weight: .medium))
                            .fixedSize(horizontal: false, vertical: true)
                        Text("Comma-separated bundle IDs where KramaIsland stays hidden")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                }
                TextField("com.apple.keynote, com.company.game", text: $settings.hiddenApps)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12))
                    .padding(.leading, 40)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
        }
    }

    private var displayStatusSummary: String {
        let screens = NSScreen.screens
        guard !screens.isEmpty else { return "No display detected" }
        let targets = NotchGeometry.targetScreens
        return targets.map { s in
            let w = Int(s.frame.width), h = Int(s.frame.height)
            let geo = NotchGeometry(screen: s)
            let kind = geo.floatsBelowMenu ? "Below menu bar" : (geo.hasNotch ? "Notch" : "Top edge")
            return "\(s.localizedName) · \(w)×\(h) · \(kind)"
        }.joined(separator: "\n")
    }

    // MARK: - Privacy & Permissions

    private var permissionsPane: some View {
        let core = Permission.coreCases.filter { $0 != .fullDiskAccess || settings.notificationsEnabled }
        let grantedCore = core.filter { perms[$0]?.isGranted == true }.count
        let allCoreReady = grantedCore == core.count
        let emerald = Color(red: 0.19, green: 0.82, blue: 0.35)

        return VStack(alignment: .leading, spacing: 18) {
            // Calm privacy readiness hero card (matching Face Scan & General studio language)
            HStack(alignment: .center, spacing: 16) {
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
                    Image(systemName: allCoreReady ? "checkmark.shield.fill" : "lock.shield.fill")
                        .font(.system(size: 23, weight: .light))
                        .foregroundStyle(allCoreReady ? emerald : Color.orange)
                }

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 10) {
                        Text("Privacy & Permissions")
                            .font(.system(size: 14.5, weight: .semibold))
                        statusIndicator(
                            allCoreReady
                                ? "All Core Ready"
                                : "\(grantedCore) of \(core.count) Core Active",
                            tint: allCoreReady ? emerald : .orange
                        )
                    }
                    Text("On-device only · Zero analytics · \(settings.updatesAutoCheck ? "Daily GitHub release check" : "Strict offline mode")")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 8)

                Button("System Privacy…") {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy") {
                        NSWorkspace.shared.open(url)
                    }
                }
                .controlSize(.small)
            }
            .padding(16)
            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
            )

            // On-device privacy controls
            SettingSection("On-Device Privacy") {
                SettingToggleRow(
                    symbol: "eye.slash.fill", tint: .purple,
                    title: "Hide notification previews",
                    subtitle: "Masks message text and OTP codes across banners, hover, and shade",
                    isOn: $settings.privacyHideNotificationBody
                )
                SettingDivider()
                SettingRow(
                    symbol: "clock.arrow.circlepath", tint: .teal,
                    title: "Clipboard retention",
                    subtitle: "Password-manager secrets are always excluded"
                ) {
                    Picker("", selection: $settings.clipboardAutoClearMinutes) {
                        Text("Session").tag(0)
                        Text("15 min").tag(15)
                        Text("1 hour").tag(60)
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .frame(width: 186)
                }
                SettingDivider()
                SettingToggleRow(
                    symbol: "power", tint: .orange,
                    title: "Clear clipboard on shutdown",
                    subtitle: "Wipes session history and pasteboard on Mac shutdown or restart",
                    isOn: $settings.clearClipboardOnShutdown
                )
                SettingDivider()
                SettingToggleRow(
                    symbol: "wifi.slash", tint: emerald,
                    title: "Strict offline mode",
                    subtitle: "Disables daily update checks for zero network requests",
                    isOn: Binding(
                        get: { !settings.updatesAutoCheck },
                        set: { settings.updatesAutoCheck = !$0 }
                    )
                )
            }

            // Unified macOS Permissions (Core + Hardware + Automation)
            SettingSection("macOS Permissions") {
                ForEach(Array(core.enumerated()), id: \.element.id) { idx, p in
                    if idx > 0 { SettingDivider() }
                    permissionRow(p)
                }
                ForEach(Permission.hardwareCases) { p in
                    SettingDivider()
                    permissionRow(p)
                }
                if #available(macOS 14.2, *) {
                    SettingDivider()
                    HStack(spacing: 12) {
                        Image(systemName: "waveform")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(.pink)
                            .frame(width: 28, height: 28)
                            .background(Color.pink.opacity(0.14), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 8) {
                                Text("System Audio Recording").font(.system(size: 12.5, weight: .medium))
                                statusIndicator(settings.realSpectrum ? "Enabled" : "Optional", tint: settings.realSpectrum ? .pink : .secondary)
                            }
                            Text("Used only when Real-time audio spectrum is on. Samples are never saved or uploaded.")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 8)
                        Button("Manage") { PrivacyPane.open(PrivacyPane.audioCapture) }
                            .controlSize(.small)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                }
                SettingDivider()
                HStack(spacing: 12) {
                    Image(systemName: "apple.terminal.on.rectangle")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(.blue)
                        .frame(width: 28, height: 28)
                        .background(Color.blue.opacity(0.14), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 8) {
                            Text("Automation").font(.system(size: 12.5, weight: .medium))
                            statusIndicator("Per-App", tint: .blue)
                        }
                        Text("Requested per app when controlling Music, Spotify, VLC, browsers, or Dark Mode")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 8)
                    Button("Manage") { PrivacyPane.open(PrivacyPane.automation) }
                        .controlSize(.small)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)

                if let permissionNote {
                    SettingDivider()
                    HStack(spacing: 8) {
                        Image(systemName: "info.circle.fill").foregroundStyle(.orange)
                        Text(permissionNote)
                            .font(.system(size: 11))
                            .foregroundStyle(.orange)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                }
            }

            if settings.notificationsEnabled && !(perms[.fullDiskAccess]?.isGranted ?? false) {
                let inApplications = Bundle.main.bundleURL.path.hasPrefix("/Applications/")
                HStack(spacing: 12) {
                    Image(systemName: "bell.badge.fill")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(.orange)
                        .frame(width: 28, height: 28)
                        .background(Color.orange.opacity(0.14), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Optional notification history")
                            .font(.system(size: 12, weight: .semibold))
                        Text(Permissions.scopedAccess
                             ? "In Full Disk Access, select KramaIsland and allow the Notification Center folder. Relaunch if needed."
                             : (inApplications
                                ? "Add KramaIsland from Applications in Full Disk Access, then relaunch."
                                : "Use Reveal to locate KramaIsland, add it in Full Disk Access, then relaunch."))
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 8)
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
                        Button("Open Settings") { Permissions.ask(.fullDiskAccess) }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)
                        Button("Relaunch") { QuickSystem.relaunch() }
                            .controlSize(.small)
                    }
                }
                .padding(14)
                .background(Color.orange.opacity(0.06), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.orange.opacity(0.20), lineWidth: 1))
            }

            // Collapsible browser JS & Shortcuts details
            VStack(alignment: .leading, spacing: 0) {
                DisclosureGroup(isExpanded: $showAdvancedIntegrations) {
                    VStack(alignment: .leading, spacing: 0) {
                        Divider().padding(.vertical, 8)
                        SettingRow(
                            symbol: "globe", tint: .blue,
                            title: "Chromium Browsers (Chrome, Brave, Edge, Arc, Vivaldi, Opera)",
                            subtitle: "View ▸ Developer ▸ Allow JavaScript from Apple Events (once per browser)"
                        ) { EmptyView() }
                        SettingDivider()
                        SettingRow(
                            symbol: "safari.fill", tint: .cyan,
                            title: "Safari",
                            subtitle: "Settings ▸ Advanced ▸ Developer features, then Develop ▸ Allow JavaScript from Apple Events"
                        ) { EmptyView() }
                        SettingDivider()
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Shortcuts Custom Activity Path")
                                        .font(.system(size: 12, weight: .medium))
                                    Text(CustomActivityWatcher.fileURL.path)
                                        .font(.system(size: 10.5, design: .monospaced))
                                        .foregroundStyle(.secondary)
                                        .textSelection(.enabled)
                                }
                                Spacer()
                                Button(copiedShortcutsPath ? "Copied" : "Copy Path") {
                                    let pb = NSPasteboard.general
                                    pb.clearContents()
                                    pb.setString(CustomActivityWatcher.fileURL.path, forType: .string)
                                    copiedShortcutsPath = true
                                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { copiedShortcutsPath = false }
                                }
                                .controlSize(.small)
                            }
                            Text(#"{"title":"Build done","subtitle":"main · 42s","symbol":"hammer.fill","progress":1,"seconds":5}"#)
                                .font(.system(size: 10.5, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .padding(8)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                                .textSelection(.enabled)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                    }
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "wrench.and.screwdriver.fill")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .frame(width: 26, height: 26)
                            .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 6.5, style: .continuous))
                        VStack(alignment: .leading, spacing: 1) {
                            Text("Browser Bridges & Shortcuts")
                                .font(.system(size: 12.5, weight: .medium))
                            Text("Optional JavaScript tab controls and activity.json path")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 2)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
            }
            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.primary.opacity(0.08), lineWidth: 1))

            // Data & Reset
            SettingSection("Data & Reset") {
                SettingRow(
                    symbol: "trash.fill", tint: .orange,
                    title: "Clear local data",
                    subtitle: "Deletes notes, tasks, clipboard history, Shelf references, recent alerts and launcher history"
                ) {
                    Button(clearedLocalData ? "Cleared ✓" : "Clear Data…") {
                        let alert = NSAlert()
                        alert.alertStyle = .warning
                        alert.messageText = "Delete notes, tasks and history?"
                        alert.informativeText = "This clears Quick Notes, tasks, clipboard history, alerts, agent activity, launcher recents, imported lyrics, pinned Shortcuts and Shelf references. It also clears the saved forecast and turns off automatic weather updates. Pocket copies and original files stay on disk."
                        alert.addButton(withTitle: "Cancel")
                        alert.addButton(withTitle: "Delete Data").hasDestructiveAction = true
                        guard alert.runModal() == .alertSecondButtonReturn else { return }
                        guard IslandState.shared?.tasks.clear() == true else {
                            permissionNote = "Couldn’t clear tasks. No other data was deleted."
                            return
                        }
                        NotificationCenter.default.post(name: .notchClearLocalData, object: nil)
                        clearedLocalData = true
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) { clearedLocalData = false }
                    }
                    .controlSize(.small)
                }
                SettingDivider()
                SettingRow(
                    symbol: "arrow.counterclockwise", tint: .red,
                    title: "Reset macOS permissions",
                    subtitle: "Clears stale TCC grants after signature changes and relaunches KramaIsland"
                ) {
                    Button("Reset All…") { confirmResetAll() }
                        .controlSize(.small)
                }
            }
        }
    }

    private var connectedScreens: [NSScreen] {
        _ = screenRefreshTick
        return NSScreen.screens
    }

    private var selectedSizeScreen: NSScreen? {
        guard selectedSizeDisplayKey != AppSettings.allDisplaysSizeKey else { return nil }
        return connectedScreens.first { $0.localizedName == selectedSizeDisplayKey }
    }

    private var activeSizeProfile: IslandSizeProfile {
        settings.sizeProfile(forSelection: selectedSizeDisplayKey)
    }

    private func sizeBinding(_ keyPath: WritableKeyPath<IslandSizeProfile, Double>) -> Binding<Double> {
        Binding(
            get: { settings.sizeProfile(forSelection: selectedSizeDisplayKey)[keyPath: keyPath] },
            set: { newVal in
                var p = settings.sizeProfile(forSelection: selectedSizeDisplayKey)
                p[keyPath: keyPath] = newVal
                settings.setSizeProfile(p, forSelection: selectedSizeDisplayKey)
            }
        )
    }

    /// Clean hero Dynamic Island Size studio card: display scope strip, miniature live screen preview,
    /// preset bar, and compact 2×2 precision sliders.
    private var islandSizeStudioCard: some View {
        let screens = connectedScreens
        let mainID = NSScreen.screens.first?.displayID
        let profile = activeSizeProfile
        let w = profile.clampedWidth
        let h = profile.clampedHeight
        let cw = profile.clampedCompactWidthOffset
        let ch = profile.clampedCompactHeightOffset
        let isSingleDisplay = selectedSizeDisplayKey != AppSettings.allDisplaysSizeKey
        let isCustomized = settings.hasCustomSize(forDisplayKey: selectedSizeDisplayKey)
        let targetScreen = selectedSizeScreen
        let refW = max(1280, targetScreen?.frame.width ?? 1512)
        let refH = max(800, targetScreen?.frame.height ?? 982)
        let showsNotchStyle = targetScreen.map { NotchGeometry(screen: $0).hasNotch } ?? true

        let presets: [(String, Double, Double, Double, Double)] = [
            ("Mini", 400, 340, 0, 0),
            ("Compact", 532, Double(IslandLayout.defaultShadeHeight), 0, 0),
            ("Balanced", 620, 340, 0, 0),
            ("Wide", 720, 410, 24, 2),
            ("Strip", Double(IslandLayout.defaultShadeWidth), Double(IslandLayout.defaultShadeHeight), 0, 0),
        ]

        let screenW: CGFloat = 122
        let screenH: CGFloat = 76
        let boxW = max(26, min(screenW - 10, (w / refW) * screenW * 1.45))
        let boxH = max(20, min(screenH - 6, (h / refH) * screenH * 0.92))
        let compactW = max(18, min(boxW - 4, (showsNotchStyle ? 30 : 36) + (cw / 160.0) * 28))
        let compactH = max(5, min(12, 5 + (ch / 24.0) * 6))

        return VStack(alignment: .leading, spacing: 14) {
            // Header strip: title + live dimensions on left, Live Preview & Reset on right
            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 8) {
                        Text("Dynamic Island Size")
                            .font(.system(size: 14, weight: .semibold))
                        Text("\(Int(w)) × \(Int(h)) pt")
                            .font(.system(size: 11.5, weight: .medium, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                    Text(isSingleDisplay
                         ? "Customizing \(selectedSizeDisplayKey) independently"
                         : "Default proportions across all connected displays")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }

                Spacer(minLength: 8)

                if isSingleDisplay && isCustomized {
                    Button("Use Default") {
                        settings.clearCustomSize(forDisplayKey: selectedSizeDisplayKey)
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.secondary)
                    .help("Remove custom override so \(selectedSizeDisplayKey) inherits All Displays")
                } else {
                    Button("Reset") {
                        settings.setSizeProfile(.defaultProfile, forSelection: selectedSizeDisplayKey)
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.secondary)
                }

                if isSingleDisplay {
                    Button("Apply All") {
                        settings.applySizeToAllDisplays(profile)
                    }
                    .controlSize(.small)
                    .help("Apply \(Int(w)) × \(Int(h)) pt to all displays")
                }

                Button(liveSizePreview ? "Stop Preview" : "Live Preview") {
                    liveSizePreview.toggle()
                    IslandState.shared?.setSizePreview(liveSizePreview, on: targetScreen?.displayID)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .help("Keep the Dynamic Island open on screen while adjusting sliders")
            }

            // Clean Display Scope Selector (only if 1+ displays)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    displayScopeTab(
                        key: AppSettings.allDisplaysSizeKey,
                        symbol: "rectangle.on.rectangle",
                        title: "All Displays",
                        isCustom: false,
                        displayID: nil
                    )
                    ForEach(Array(screens.enumerated()), id: \.offset) { idx, screen in
                        let name = screen.localizedName
                        let isNotched = screen.safeAreaInsets.top > 0
                        let isMain = (screen.displayID == mainID) || (idx == 0)
                        displayScopeTab(
                            key: name,
                            symbol: isNotched ? "laptopcomputer" : "display",
                            title: isMain ? name : "\(name) (Ext)",
                            isCustom: settings.hasCustomSize(forDisplayKey: name),
                            displayID: screen.displayID
                        )
                    }
                }
            }

            // Miniature display preview + Preset selector + 2x2 precision sliders
            HStack(alignment: .center, spacing: 16) {
                ZStack(alignment: .top) {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [Color(white: 0.16), Color(white: 0.08)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(Color.primary.opacity(0.14), lineWidth: 1)
                        )

                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(Color.black)
                        .overlay(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .strokeBorder(Color.accentColor.opacity(0.50), lineWidth: 0.9)
                        )
                        .frame(width: boxW, height: boxH)
                        .offset(y: 1)

                    RoundedRectangle(cornerRadius: showsNotchStyle ? 3 : 4, style: .continuous)
                        .fill(Color.accentColor.opacity(0.85))
                        .frame(width: compactW, height: compactH)
                        .offset(y: showsNotchStyle ? 1 : 3)
                }
                .frame(width: screenW, height: screenH)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .animation(Motion.quick, value: w)
                .animation(Motion.quick, value: h)
                .animation(Motion.quick, value: cw)
                .animation(Motion.quick, value: ch)

                VStack(alignment: .leading, spacing: 10) {
                    // Clean preset pill group
                    HStack(spacing: 4) {
                        ForEach(presets, id: \.0) { name, pw, ph, pcw, pch in
                            let selected = abs(w - pw) < 2 && abs(h - ph) < 5 && abs(cw - pcw) < 2 && abs(ch - pch) < 1
                            Button(name) {
                                settings.setSizeProfile(
                                    IslandSizeProfile(width: pw, height: ph, compactWidthOffset: pcw, compactHeightOffset: pch),
                                    forSelection: selectedSizeDisplayKey
                                )
                            }
                            .font(.system(size: 11, weight: selected ? .semibold : .medium))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 4.5)
                            .foregroundStyle(selected ? Color.white : Color.primary.opacity(0.80))
                            .background(
                                selected ? Color.accentColor : Color.clear,
                                in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                            )
                            .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(3)
                    .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8, style: .continuous))

                    // Compact 2x2 precision sliders
                    Grid(horizontalSpacing: 16, verticalSpacing: 8) {
                        GridRow {
                            compactSizeSlider(
                                label: "Width",
                                valueText: "\(Int(w)) pt",
                                binding: sizeBinding(\.width),
                                range: 360...Double(IslandLayout.defaultShadeWidth),
                                step: 4
                            )
                            compactSizeSlider(
                                label: "Height",
                                valueText: "\(Int(h)) pt",
                                binding: sizeBinding(\.height),
                                range: 220...860,
                                step: 10
                            )
                        }
                        GridRow {
                            compactSizeSlider(
                                label: "Bar Width",
                                valueText: cw >= 0 ? "+\(Int(cw)) pt" : "\(Int(cw)) pt",
                                binding: sizeBinding(\.compactWidthOffset),
                                range: -10...160,
                                step: 2
                            )
                            compactSizeSlider(
                                label: "Bar Height",
                                valueText: "+\(Int(ch)) pt",
                                binding: sizeBinding(\.compactHeightOffset),
                                range: 0...24,
                                step: 1
                            )
                        }
                    }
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

    private func compactSizeSlider(
        label: String,
        valueText: String,
        binding: Binding<Double>,
        range: ClosedRange<Double>,
        step: Double
    ) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(label)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                Spacer()
                Text(valueText)
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.primary.opacity(0.85))
            }
            Slider(value: binding, in: range, step: step)
                .controlSize(.small)
        }
    }

    private func displayScopeTab(
        key: String,
        symbol: String,
        title: String,
        isCustom: Bool,
        displayID: CGDirectDisplayID?
    ) -> some View {
        let selected = selectedSizeDisplayKey == key
        return Button {
            selectedSizeDisplayKey = key
            if liveSizePreview {
                IslandState.shared?.setSizePreview(true, on: displayID)
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: symbol)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(selected ? Color.accentColor : Color.secondary)
                Text(title)
                    .font(.system(size: 11.5, weight: selected ? .semibold : .medium))
                    .lineLimit(1)
                if isCustom {
                    Circle()
                        .fill(Color.accentColor)
                        .frame(width: 5, height: 5)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5.5)
            .foregroundStyle(selected ? Color.primary : Color.secondary)
            .background(
                selected ? Color.primary.opacity(0.10) : Color.primary.opacity(0.03),
                in: RoundedRectangle(cornerRadius: 7, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(selected ? Color.primary.opacity(0.16) : Color.primary.opacity(0.06), lineWidth: 0.75)
            )
            .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    /// Unified visual Project Grid inspector combining miniature diagram, Rows/Columns pickers,
    /// quick grid presets, and a Tile Now action in one clean row.
    private var projectGridStudioRow: some View {
        let rows = settings.clampedGridRows
        let cols = settings.clampedGridColumns
        let slots = rows * cols
        let presets: [(String, Int, Int)] = [
            ("1×2", 1, 2), ("1×3", 1, 3), ("2×2", 2, 2),
            ("2×3", 2, 3), ("3×2", 3, 2), ("3×3", 3, 3),
        ]

        return HStack(alignment: .center, spacing: 16) {
            VStack(spacing: rows >= 3 ? 3 : 4) {
                ForEach(0..<rows, id: \.self) { r in
                    HStack(spacing: cols >= 3 ? 3 : 4) {
                        ForEach(0..<cols, id: \.self) { c in
                            let index = r * cols + c + 1
                            ZStack {
                                RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                                    .fill(Color.accentColor.opacity(0.18))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                                            .strokeBorder(Color.accentColor.opacity(0.40), lineWidth: 0.75)
                                    )
                                Text("\(index)")
                                    .font(.system(size: rows >= 4 || cols >= 4 ? 8 : 9, weight: .semibold, design: .rounded))
                                    .foregroundStyle(Color.accentColor)
                            }
                        }
                    }
                }
            }
            .padding(6)
            .frame(width: 116, height: 72)
            .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.10), lineWidth: 0.75)
            )

            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .center, spacing: 8) {
                    Text("Project Grid")
                        .font(.system(size: 12.5, weight: .semibold))
                    Text("\(rows) × \(cols) · \(slots) slots")
                        .font(.system(size: 11, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 6)
                    Button("Tile Now") {
                        WindowManager.shared.tileCustomGrid()
                    }
                    .controlSize(.small)
                    .help("Tile up to \(slots) open windows into \(rows)×\(cols)")
                }

                HStack(spacing: 14) {
                    HStack(spacing: 6) {
                        Text("Rows")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.secondary)
                        Picker("", selection: $settings.windowGridRows) {
                            Text("1").tag(1)
                            Text("2").tag(2)
                            Text("3").tag(3)
                            Text("4").tag(4)
                        }
                        .labelsHidden()
                        .pickerStyle(.segmented)
                        .frame(width: 112)
                    }

                    HStack(spacing: 6) {
                        Text("Cols")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.secondary)
                        Picker("", selection: $settings.windowGridColumns) {
                            Text("1").tag(1)
                            Text("2").tag(2)
                            Text("3").tag(3)
                            Text("4").tag(4)
                        }
                        .labelsHidden()
                        .pickerStyle(.segmented)
                        .frame(width: 112)
                    }
                }

                HStack(spacing: 5) {
                    ForEach(presets, id: \.0) { label, r, c in
                        let selected = rows == r && cols == c
                        Button(label) {
                            settings.windowGridRows = r
                            settings.windowGridColumns = c
                        }
                        .font(.system(size: 10.5, weight: selected ? .semibold : .medium, design: .rounded))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .foregroundStyle(selected ? Color.white : Color.secondary)
                        .background(
                            selected ? Color.accentColor : Color.primary.opacity(0.05),
                            in: Capsule()
                        )
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
    }

    private func statusIndicator(_ text: String, tint: Color) -> some View {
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

    // MARK: - About

    private var aboutPane: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(spacing: 12) {
                Image(nsImage: BrandIcon.image)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 84, height: 84)
                    .shadow(color: .black.opacity(0.30), radius: 12, y: 5)
                VStack(spacing: 4) {
                    Text("KramaIsland")
                        .font(.system(size: 20, weight: .bold))
                    Text("Created by Mao Seavik")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(.secondary)
                    Text("Version \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "dev") (Build \(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "source"))")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.tertiary)
                }
                Text(Bundle.main.bundleIdentifier ?? "com.kramaisland.app")
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Color.primary.opacity(0.06), in: Capsule())

                HStack(spacing: 8) {
                    Button("Check for Updates") {
                        router.tab = SettingsPane.updates.rawValue
                        updater.check(manual: true)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    Button("GitHub Repository") {
                        if let u = URL(string: "https://github.com/\(Updater.repo)") { NSWorkspace.shared.open(u) }
                    }
                    .controlSize(.small)
                    Button("Releases") { updater.openReleasePage() }
                        .controlSize(.small)
                    Button("Report Issue") {
                        if let u = URL(string: "https://github.com/\(Updater.repo)/issues") { NSWorkspace.shared.open(u) }
                    }
                    .controlSize(.small)
                }
                .padding(.top, 4)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 22)
            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.primary.opacity(0.08), lineWidth: 1))

            SettingSection("Author, Build & Licenses") {
                SettingRow(
                    symbol: "person.crop.circle.fill", tint: .indigo,
                    title: "Mao Seavik",
                    subtitle: "Creator and maintainer of KramaIsland"
                ) { EmptyView() }
                SettingDivider()
                SettingRow(
                    symbol: "checkmark.seal.fill", tint: .green,
                    title: "Signing identity",
                    subtitle: Permissions.identitySummary
                ) { EmptyView() }
                SettingDivider()
                SettingRow(
                    symbol: "doc.text.fill", tint: .blue,
                    title: "Open-source licenses",
                    subtitle: "MIT License · Embedded terminal powered by SwiftTerm"
                ) {
                    if let licenseURL = Bundle.main.url(forResource: "SwiftTerm-LICENSE", withExtension: "txt") {
                        Button("SwiftTerm License") {
                            NSWorkspace.shared.open(licenseURL)
                        }
                        .controlSize(.small)
                    }
                }
                if !Permissions.isBundled {
                    SettingDivider()
                    SettingRow(
                        symbol: "terminal.fill", tint: .orange,
                        title: "Development build",
                        subtitle: "Running from source: macOS keys grants to the binary path."
                    ) { EmptyView() }
                }
            }

            Text("MIT License · © 2026 Mao Seavik")
                .font(.system(size: 11))
                .foregroundStyle(.tertiary)
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(.top, 4)
        }
    }

    // MARK: - Permission helpers

    private func refreshPermissions() {
        let engine = IslandState.shared?.notificationWatcher.engineStatus ?? .needsPermission
        if notificationEngine != engine { notificationEngine = engine }
        var next: [Permission: Permissions.Status] = [:]
        for p in Permission.allCases {
            if p == .fullDiskAccess && !settings.notificationsEnabled { continue }
            next[p] = Permissions.status(p)
        }
        if next != perms { perms = next }
    }

    private func permissionRow(_ p: Permission) -> some View {
        let s = perms[p] ?? Permissions.Status(grant: .unknown, stale: false)
        let badgeText: String
        let badgeColor: Color
        let iconTint: Color

        switch (s.grant, s.stale) {
        case (.granted, _):
            badgeText = p == .fullDiskAccess && Permissions.scopedAccess ? "Readable" : "Allowed"
            badgeColor = .green; iconTint = .green
        case (.limited, _):
            badgeText = "Limited"; badgeColor = .blue; iconTint = .blue
        case (.denied, true):
            badgeText = "Needs Reset"; badgeColor = .orange; iconTint = .orange
        case (.denied, false):
            badgeText = "Off"; badgeColor = .red; iconTint = .red
        case (.notAsked, _):
            badgeText = "Not Asked"; badgeColor = .secondary; iconTint = .blue
        case (.unknown, _):
            badgeText = "Pending"; badgeColor = .secondary; iconTint = .secondary
        }

        return HStack(spacing: 12) {
            Image(systemName: p.symbol)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(iconTint)
                .frame(width: 28, height: 28)
                .background(iconTint.opacity(0.14), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 8) {
                    Text(p.title).font(.system(size: 12.5, weight: .medium))
                    statusIndicator(badgeText, tint: badgeColor)
                }
                Text(s.stale
                     ? "Granted to an earlier build. Click Reset, then allow again."
                     : p.purpose)
                    .font(.system(size: 11))
                    .foregroundStyle(s.stale ? .orange : .secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            if s.isGranted || s.grant == .limited {
                Button("Manage") { PrivacyPane.open(p.pane) }
                    .controlSize(.small)
                    .help("Review or revoke \(p.title) in System Settings")
            } else {
                HStack(spacing: 6) {
                    Button(p.hasPrompt ? "Allow…" : "Open Settings") { Permissions.ask(p) }
                        .controlSize(.small)
                    if s.grant == .denied && !Permissions.scopedAccess {
                        Button("Reset…") { repair(p) }
                            .controlSize(.small)
                    }
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    private func repair(_ p: Permission) {
        permissionNote = nil
        Permissions.repair(p) { ok, message in
            if !ok {
                permissionNote = "Reset failed\(message.isEmpty ? "" : " (\(message))"). Remove KramaIsland from \(p.title) with − and add it again with +."
            } else if p == .fullDiskAccess {
                permissionNote = "Entry removed. In Full Disk Access click +, select KramaIsland from Applications, enable it and relaunch."
            }
            refreshPermissions()
        }
    }

    private func confirmResetAll() {
        let alert = NSAlert()
        alert.messageText = "Reset all of KramaIsland's permissions?"
        alert.informativeText = "macOS will forget all permissions granted to KramaIsland, including selected apps and folders. KramaIsland will relaunch. Review access again in Privacy & Security."
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Reset and Relaunch")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        Permissions.reset(nil) { ok, message in
            if ok { QuickSystem.relaunch() } else { permissionNote = "Reset failed\(message.isEmpty ? "" : " (\(message))")." }
        }
    }
}

// MARK: - Shared modern Settings building blocks

struct SettingSection<Content: View>: View {
    let title: String
    @ViewBuilder let content: () -> Content

    init(_ title: String, @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.content = content
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.secondary)
                .padding(.leading, 4)
            VStack(spacing: 0) {
                content()
            }
            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.primary.opacity(0.08), lineWidth: 1))
        }
    }
}

struct SettingDivider: View {
    var body: some View {
        Divider().padding(.leading, 54)
    }
}

struct SettingRow<Trailing: View>: View {
    let symbol: String
    let tint: Color
    let title: String
    let subtitle: String
    @ViewBuilder let trailing: () -> Trailing

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 28, height: 28)
                .background(tint.opacity(0.14), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            VStack(alignment: .leading, spacing: 1.5) {
                Text(title)
                    .font(.system(size: 13, weight: .medium))
                    .fixedSize(horizontal: false, vertical: true)
                Text(subtitle)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .layoutPriority(1)
            Spacer(minLength: 10)
            trailing()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
    }
}

struct SettingToggleRow: View {
    let symbol: String
    let tint: Color
    let title: String
    let subtitle: String
    @Binding var isOn: Bool

    var body: some View {
        SettingRow(symbol: symbol, tint: tint, title: title, subtitle: subtitle) {
            Toggle("", isOn: $isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
        }
    }
}

private struct LiveBatteryStatusRow: View {
    @ObservedObject var status: SystemStatus

    var body: some View {
        let info = status.battery
        let healthSummary: String = {
            var parts: [String] = []
            parts.append(info.condition)
            if let cap = info.maxCapacityPercent { parts.append("\(cap)% Maximum Capacity") }
            if let cyc = info.cycleCount { parts.append("\(cyc) Cycles") }
            if !info.detailText.isEmpty { parts.append(info.detailText) }
            return parts.joined(separator: " · ")
        }()

        if info.hasInternalBattery {
            HStack(spacing: 12) {
                BatteryGauge(percent: info.percent, state: info.powerState, tint: info.gaugeTint(neutral: .primary), width: 33)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 7) {
                        Text("\(info.percent)%")
                            .font(UI.numeral(13))
                            .monospacedDigit()
                        Text(info.powerState.rawValue).font(UI.controlLabel)
                    }
                    Text(healthSummary)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 8)

                Button("Battery Settings…") {
                    PrivacyPane.open(PrivacyPane.battery)
                }
                .controlSize(.small)
                .help("Open macOS System Settings ▸ Battery (Optimized Charging & Low Power Mode)")
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
        }
    }
}

private struct IslandThemePickerRow: View {
    @Binding var selection: IslandTheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack(alignment: .center, spacing: 10) {
                Image(systemName: "paintpalette.fill")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(Color.blue)
                    .frame(width: 24, height: 24)
                    .background(Color.blue.opacity(0.13), in: RoundedRectangle(cornerRadius: 6.5, style: .continuous))
                VStack(alignment: .leading, spacing: 1.5) {
                    Text("Island Theme")
                        .font(.system(size: 12.5, weight: .semibold))
                    Text("Choose clear refractive Liquid Glass or a true-black matte Normal finish")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                Text(selection.title)
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color.accentColor.opacity(0.12), in: Capsule())
            }

            HStack(spacing: 12) {
                ForEach(IslandTheme.allCases) { theme in
                    IslandThemeOptionCard(
                        theme: theme,
                        isSelected: selection == theme
                    ) {
                        selection = theme
                    }
                }
            }

            if reduceTransparency && selection == .liquidGlass {
                HStack(spacing: 6) {
                    Image(systemName: "info.circle")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.secondary)
                    Text("macOS Reduce Transparency is on — Liquid Glass uses an opaque smoked obsidian fallback.")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
    }
}

private struct IslandThemeOptionCard: View {
    let theme: IslandTheme
    let isSelected: Bool
    let action: () -> Void
    @State private var hovering = false

    private var isGlass: Bool { theme == .liquidGlass }

    var body: some View {
        let cardShape = RoundedRectangle(cornerRadius: 11, style: .continuous)
        Button(action: action) {
            VStack(alignment: .leading, spacing: 0) {
                // Miniature macOS desktop & Dynamic Island preview
                ZStack(alignment: .top) {
                    // Rich abstract wallpaper so frosted glass vs true-black opacity reads immediately
                    LinearGradient(
                        stops: [
                            .init(color: Color(red: 0.24, green: 0.42, blue: 0.72), location: 0.0),
                            .init(color: Color(red: 0.34, green: 0.36, blue: 0.66), location: 0.48),
                            .init(color: Color(red: 0.56, green: 0.44, blue: 0.58), location: 1.0),
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                    RadialGradient(
                        colors: [Color(red: 0.45, green: 0.80, blue: 0.96).opacity(0.55), .clear],
                        center: .topTrailing,
                        startRadius: 4,
                        endRadius: 96
                    )
                    RadialGradient(
                        colors: [Color(red: 0.98, green: 0.68, blue: 0.48).opacity(0.45), .clear],
                        center: .bottomLeading,
                        startRadius: 2,
                        endRadius: 88
                    )

                    // Subtle macOS menu bar indicators at left & right of top bezel
                    HStack {
                        HStack(spacing: 4) {
                            Circle().fill(Color.white.opacity(0.62)).frame(width: 3.5, height: 3.5)
                            Capsule().fill(Color.white.opacity(0.42)).frame(width: 14, height: 2.5)
                        }
                        Spacer()
                        HStack(spacing: 4) {
                            Capsule().fill(Color.white.opacity(0.42)).frame(width: 9, height: 2.5)
                            Capsule().fill(Color.white.opacity(0.56)).frame(width: 13, height: 2.5)
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.top, 5)

                    // Miniature Dynamic Island + Floating Dock
                    VStack(spacing: 4.5) {
                        ZStack(alignment: .top) {
                            IslandSurfaceShape(radius: 10, shoulder: 6)
                                .fill(
                                    isGlass
                                        ? AnyShapeStyle(
                                            LinearGradient(
                                                stops: [
                                                    .init(color: Color.black, location: 0.0),
                                                    .init(color: Color.black.opacity(0.94), location: 0.34),
                                                    .init(color: Color.black.opacity(0.56), location: 0.62),
                                                    .init(color: Color.black.opacity(0.14), location: 0.84),
                                                    .init(color: Color.clear, location: 1.0),
                                                ],
                                                startPoint: .top,
                                                endPoint: .bottom
                                            )
                                        )
                                        : AnyShapeStyle(Color.black)
                                )
                            if isGlass {
                                IslandSurfaceShape(radius: 10, shoulder: 6)
                                    .fill(
                                        LinearGradient(
                                            colors: [.clear, .white.opacity(0.16)],
                                            startPoint: .center,
                                            endPoint: .bottom
                                        )
                                    )
                            }

                            // 3 miniature widget cards inside the island
                            HStack(spacing: 4.5) {
                                miniWidgetTile(accent: true)
                                miniWidgetTile(accent: false)
                                miniWidgetTile(accent: false)
                            }
                            .padding(.horizontal, 12)
                            .padding(.top, 12)
                            .padding(.bottom, 7)
                        }
                        .frame(width: 176, height: 50)
                        .overlay(
                            IslandSurfaceBorderShape(radius: 10, shoulder: 6)
                                .stroke(
                                    isGlass
                                        ? AnyShapeStyle(LinearGradient(
                                            stops: [
                                                .init(color: .clear, location: 0.0),
                                                .init(color: .clear, location: 0.45),
                                                .init(color: .white.opacity(0.28), location: 0.82),
                                                .init(color: .white.opacity(0.44), location: 1.0),
                                            ],
                                            startPoint: .top,
                                            endPoint: .bottom
                                        ))
                                        : AnyShapeStyle(Color.white.opacity(0.18)),
                                    lineWidth: isGlass ? 0.9 : 0.75
                                )
                        )
                        .shadow(color: .black.opacity(isGlass ? 0.24 : 0.42), radius: 6, y: 3)

                        // Floating miniature dock capsule
                        HStack(spacing: 5) {
                            Capsule()
                                .fill(Color.white.opacity(0.42))
                                .frame(width: 11, height: 5)
                            ForEach(0..<4, id: \.self) { _ in
                                Circle()
                                    .fill(Color.white.opacity(0.50))
                                    .frame(width: 4, height: 4)
                            }
                        }
                        .padding(.horizontal, 8)
                        .frame(height: 12)
                        .background {
                            if isGlass {
                                Capsule()
                                    .fill(Color.black.opacity(0.24))
                                    .overlay(
                                        Capsule().strokeBorder(
                                            LinearGradient(colors: [.white.opacity(0.42), .white.opacity(0.24)], startPoint: .top, endPoint: .bottom),
                                            lineWidth: 0.8
                                        )
                                    )
                            } else {
                                Capsule()
                                    .fill(Color(white: 0.05))
                                    .overlay(
                                        Capsule().strokeBorder(Color.white.opacity(0.20), lineWidth: 0.75)
                                    )
                            }
                        }
                        .shadow(color: .black.opacity(isGlass ? 0.22 : 0.34), radius: 4, y: 2)
                    }
                }
                .frame(height: 82)
                .clipped()

                Divider()
                    .opacity(0.45)

                // Footer label + selection indicator
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 1.5) {
                        Text(theme.title)
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(.primary)
                        Text(theme.shortCaption)
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(isSelected ? Color.accentColor : Color.secondary.opacity(0.45))
                }
                .padding(.horizontal, 11)
                .padding(.vertical, 9)
                .background {
                    ZStack {
                        Color(nsColor: .controlBackgroundColor).opacity(0.58)
                        if isSelected {
                            Color.accentColor.opacity(0.09)
                        }
                    }
                }
            }
            .clipShape(cardShape)
            .overlay(
                cardShape.strokeBorder(
                    isSelected
                        ? Color.accentColor
                        : Color.primary.opacity(hovering ? 0.22 : 0.11),
                    lineWidth: isSelected ? 1.75 : 0.9
                )
            )
            .shadow(color: isSelected ? Color.accentColor.opacity(0.14) : .black.opacity(hovering ? 0.08 : 0.03), radius: isSelected ? 6 : 3, y: 1.5)
            .contentShape(cardShape)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.14), value: hovering)
        .accessibilityLabel("\(theme.title) theme")
        .accessibilityValue(isSelected ? "Selected" : "Not selected")
    }

    private func miniWidgetTile(accent: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: 4.5, style: .continuous)
        return VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 3) {
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .fill(accent ? Color(red: 0.35, green: 0.76, blue: 0.98).opacity(0.85) : Color.white.opacity(0.24))
                    .frame(width: 9, height: 9)
                Capsule()
                    .fill(Color.white.opacity(0.55))
                    .frame(height: 2.5)
            }
            Capsule()
                .fill(Color.white.opacity(0.24))
                .frame(height: 2.5)
            Capsule()
                .fill(Color.white.opacity(0.16))
                .frame(width: 24, height: 2.5)
        }
        .padding(4.5)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background {
            if isGlass {
                shape.fill(
                    LinearGradient(
                        colors: [.white.opacity(0.18), .white.opacity(0.06)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
            } else {
                shape.fill(Color(white: 0.12))
            }
        }
        .overlay(
            shape.strokeBorder(
                isGlass
                    ? AnyShapeStyle(LinearGradient(colors: [.white.opacity(0.32), .white.opacity(0.08)], startPoint: .top, endPoint: .bottom))
                    : AnyShapeStyle(Color.white.opacity(0.12)),
                lineWidth: 0.55
            )
        )
    }
}

private struct SidebarFooterButton: View {
    let symbol: String
    let title: String
    let helpText: String
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: symbol)
                    .font(.system(size: 10.5, weight: .semibold))
                Text(title)
                    .font(.system(size: 11.5, weight: .medium))
            }
            .foregroundStyle(hovered ? .primary : .secondary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
            .background(
                Color.primary.opacity(hovered ? 0.10 : 0.045),
                in: RoundedRectangle(cornerRadius: 7, style: .continuous)
            )
            .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .help(helpText)
    }
}

private struct SidebarBackdrop: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = .sidebar
        v.blendingMode = .behindWindow
        v.state = .followsWindowActiveState
        return v
    }
    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}

/// Invisible view that grabs the next key press while `active` is true.
struct KeyRecorder: NSViewRepresentable {
    @Binding var active: Bool
    var onKey: (Int, NSEvent.ModifierFlags) -> Void

    func makeNSView(context: Context) -> NSView { NSView() }

    func updateNSView(_ nsView: NSView, context: Context) {
        if active, context.coordinator.monitor == nil {
            context.coordinator.monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
                let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
                    .intersection([.command, .option, .control, .shift])
                if event.keyCode == 53 && flags.isEmpty {   // Esc cancels
                    DispatchQueue.main.async { active = false }
                    return nil
                }
                guard !flags.isEmpty || event.keyCode >= 96 else { return event }   // need a modifier unless F-key
                onKey(Int(event.keyCode), flags)
                DispatchQueue.main.async { active = false }
                return nil
            }
        } else if !active, let m = context.coordinator.monitor {
            NSEvent.removeMonitor(m)
            context.coordinator.monitor = nil
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }
    final class Coordinator { var monitor: Any? }
}
