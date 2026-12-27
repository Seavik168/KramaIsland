import AppKit
import SwiftUI

/// Settings ▸ Agents — Live discovery, safe automatic hook management, privacy controls,
/// and 7-day activity chart preferences for Codex, Claude Code, and Gemini CLI.
struct AgentsSettingsView: View {
    @ObservedObject var feed: AgentFeed
    @AppStorage("agentPlotStyle") private var plotStyle: AgentPlotStyle = .area
    @AppStorage("agentPlotParticles") private var plotParticles = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var copied: IslandAgent?

    init(feed: AgentFeed? = nil) {
        self.feed = feed ?? IslandState.shared?.agentFeed ?? AgentFeed()
    }

    private var totalProviders: Int { IslandAgent.allCases.count }
    private var connectedCount: Int { feed.connectedCount }
    private var runningCount: Int { feed.snapshots.values.filter(\.isProcessRunning).count }
    private var unconnectedDetected: [IslandAgent] { feed.detectedUnconnectedProviders }

    private var todayStats: AgentDay {
        feed.usage[Calendar.current.startOfDay(for: Date())] ?? AgentDay()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            heroStatusCard

            if let message = feed.lastSyncMessage {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.green)
                    Text(message)
                        .font(.system(size: 11.5, weight: .medium))
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 13)
                .padding(.vertical, 9)
                .background(Color.green.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.green.opacity(0.22), lineWidth: 0.85))
            }

            providersSection
            telemetrySection
            automationSection
            activityDisplaySection
        }
        .onAppear {
            feed.refreshConnections(allowAutoConnect: false)
        }
    }

    // MARK: - Hero Status Card

    private var heroStatusCard: some View {
        let accent: Color = {
            if connectedCount > 0 { return Color(red: 0.19, green: 0.82, blue: 0.35) }
            if !unconnectedDetected.isEmpty { return .blue }
            return .secondary
        }()
        let badgeText: String = {
            if connectedCount > 0 { return "\(connectedCount) of \(totalProviders) Connected" }
            if !unconnectedDetected.isEmpty { return "\(unconnectedDetected.count) Ready to Connect" }
            return "Ready"
        }()
        let subtitle: String = {
            if runningCount > 0 {
                return "\(runningCount) local coding \(runningCount == 1 ? "agent" : "agents") running · Existing settings and third-party hooks stay intact."
            }
            return "Automatically discovers Codex, Claude Code, and Gemini CLI and merges only KramaIsland hooks with one-time backups."
        }()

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
                Image(systemName: "sparkles")
                    .font(.system(size: 22, weight: .medium))
                    .foregroundStyle(accent)
            }

            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Text("Local Agents")
                        .font(.system(size: 14.5, weight: .semibold))
                        .lineLimit(1)
                    statusBadge(badgeText, tint: accent)
                }
                Text(subtitle)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 8) {
                    if !unconnectedDetected.isEmpty {
                        Button(feed.isSyncing ? "Connecting…" : "Connect All") {
                            feed.connectAllDetected()
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .disabled(feed.isSyncing)
                    }

                    Button("Open Agents") {
                        IslandState.shared?.openShade(tab: .agents)
                    }
                    .controlSize(.small)
                    .help("Open the Agents workspace inside KramaIsland")

                    Button {
                        feed.refreshConnections(allowAutoConnect: false)
                    } label: {
                        Label("Refresh", systemImage: "arrow.clockwise")
                            .font(.system(size: 11.5, weight: .medium))
                    }
                    .controlSize(.small)
                    .help("Re-scan local agent configs and running processes")
                }
                .padding(.top, 2)
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
        )
    }

    // MARK: - Providers Section

    private var providersSection: some View {
        SettingSection("Installed Providers") {
            ForEach(Array(IslandAgent.allCases.enumerated()), id: \.element.id) { idx, provider in
                if idx > 0 { SettingDivider() }
                providerRow(provider)
            }
        }
    }

    private func providerRow(_ provider: IslandAgent) -> some View {
        let snap = feed.snapshots[provider] ?? AgentProviderSnapshot()
        let connected = snap.status.isConnected
        let badge: (String, Color) = {
            switch snap.status {
            case .connected:
                return (snap.isProcessRunning ? "Running" : "Connected", Color(red: 0.19, green: 0.82, blue: 0.35))
            case .needsUpdate:
                return ("Update Hook", .orange)
            case .detected:
                return ("Detected", .blue)
            case .notInstalled:
                return ("Not Found", .secondary)
            case .malformedConfig:
                return ("Config Error", .red)
            }
        }()

        let detail: String = {
            switch snap.status {
            case .connected(let reviews):
                let mode = reviews ? "Session + Permission Review hooks" : "Session hooks synced"
                return "\(provider.config) · \(mode)"
            case .needsUpdate:
                return "\(provider.config) · App path or hook options changed"
            case .detected:
                return "\(provider.config) · Ready for automatic hook merge"
            case .notInstalled:
                return "\(provider.config) · Install \(provider.name) or copy JSON manually"
            case .malformedConfig(let message):
                return message
            }
        }()

        return HStack(spacing: 12) {
            Image(systemName: provider.symbol)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(provider.tint)
                .frame(width: 28, height: 28)
                .background(provider.tint.opacity(0.14), in: RoundedRectangle(cornerRadius: 7, style: .continuous))

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 8) {
                    Text(provider.name)
                        .font(.system(size: 13, weight: .medium))
                    statusBadge(badge.0, tint: badge.1)
                }
                Text(detail)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .layoutPriority(1)

            Spacer(minLength: 8)

            HStack(spacing: 6) {
                Button {
                    copyHooks(for: provider)
                } label: {
                    Image(systemName: copied == provider ? "checkmark" : "doc.on.doc")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(copied == provider ? .green : .secondary)
                }
                .controlSize(.small)
                .help("Copy hook JSON for \(provider.name)")
                .accessibilityLabel("Copy hook JSON for \(provider.name)")

                if snap.configExists {
                    Button {
                        feed.revealConfig(for: provider)
                    } label: {
                        Image(systemName: "folder")
                            .font(.system(size: 10.5, weight: .semibold))
                    }
                    .controlSize(.small)
                    .help("Reveal \(provider.config) in Finder")
                    .accessibilityLabel("Reveal \(provider.name) config in Finder")
                }

                if connected {
                    Button("Disconnect") {
                        feed.disconnect(provider)
                    }
                    .controlSize(.small)
                    .disabled(feed.isSyncing)
                    .help("Remove only KramaIsland hooks from \(provider.config)")
                } else {
                    if snap.status == .detected || snap.status == .needsUpdate {
                        Button(snap.status == .needsUpdate ? "Update" : "Connect") {
                            feed.connect(provider)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .disabled(feed.isSyncing)
                    } else {
                        Button("Connect") {
                            feed.connect(provider)
                        }
                        .controlSize(.small)
                        .disabled(feed.isSyncing)
                    }
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
    }

    // MARK: - AI Models, Token Usage & Quota Resets

    private var telemetrySection: some View {
        let now = Date()
        return SettingSection("Models, Token Usage & Quota Resets") {
            ForEach(Array(IslandAgent.allCases.enumerated()), id: \.element.id) { idx, provider in
                if idx > 0 { SettingDivider() }
                telemetryRow(provider, now: now)
            }
            SettingDivider()
            HStack(spacing: 8) {
                Image(systemName: "lock.shield")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                Text("Reads only local token counts, active model names, and rate-limit reset timestamps—never credentials or prompts.")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
        }
    }

    private func telemetryRow(_ provider: IslandAgent, now: Date) -> some View {
        let usage = feed.telemetry[provider]
        let modelLabel = usage?.displayModel ?? "Not yet detected"
        let todayCount = usage?.todayTokens.total ?? 0
        let weekCount = usage?.weekTokens.total ?? 0
        let quota = usage?.primaryQuota
        let usedPct = quota?.effectiveUsedPercent(now: now)
        let countdown = quota?.countdownText(now: now)
        let clock = quota?.resetClockLabel(now: now)

        let subtitle: String = {
            var parts: [String] = []
            if let plan = usage?.planLabel { parts.append(plan) }
            if todayCount > 0 { parts.append("\(AgentTokenFormatter.compact(todayCount)) today") }
            if weekCount > 0 { parts.append("\(AgentTokenFormatter.compact(weekCount)) 7d") }
            if let quota, let usedPct {
                parts.append("\(quota.label) \(Int(usedPct.rounded()))%")
            }
            if let sec = usage?.secondaryQuota, let secPct = sec.effectiveUsedPercent(now: now) {
                parts.append("\(sec.label) \(Int(secPct.rounded()))%")
            }
            return parts.isEmpty ? "No recent local session telemetry found" : parts.joined(separator: " · ")
        }()

        return HStack(spacing: 12) {
            Image(systemName: provider.symbol)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(provider.tint)
                .frame(width: 28, height: 28)
                .background(provider.tint.opacity(0.14), in: RoundedRectangle(cornerRadius: 7, style: .continuous))

            VStack(alignment: .leading, spacing: 2.5) {
                HStack(spacing: 7) {
                    Text(provider.name)
                        .font(.system(size: 13, weight: .medium))
                    Text(modelLabel)
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Color.primary.opacity(0.06), in: Capsule())
                }
                Text(subtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .layoutPriority(1)

            Spacer(minLength: 8)

            if let countdown {
                VStack(alignment: .trailing, spacing: 1.5) {
                    Text(countdown)
                        .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(usedPct.map { $0 >= 85 ? Color.red : ($0 >= 65 ? Color.orange : Color.primary) } ?? Color.primary)
                        .lineLimit(1)
                    if let clock {
                        Text(clock)
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                .fixedSize(horizontal: true, vertical: false)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    // MARK: - Automation & Privacy

    private var automationSection: some View {
        SettingSection("Automation & Privacy") {
            SettingToggleRow(
                symbol: "bolt.horizontal.circle.fill", tint: .blue,
                title: "Auto-connect installed agents",
                subtitle: "Merges KramaIsland hooks on launch while keeping existing settings, third-party hooks, and .kramaisland.bak backups intact",
                isOn: Binding(
                    get: { feed.isAutoConnectEnabled },
                    set: { feed.isAutoConnectEnabled = $0 }
                )
            )
            SettingDivider()
            SettingToggleRow(
                symbol: "square.stack.3d.up.fill", tint: .indigo,
                title: "Separate concurrent sessions",
                subtitle: "Tracks per-session status with a local SHA-256 digest plus sanitized tool name and folder basename only",
                isOn: Binding(
                    get: { feed.isSeparateSessionsEnabled },
                    set: { feed.isSeparateSessionsEnabled = $0; copied = nil }
                )
            )
            SettingDivider()
            SettingToggleRow(
                symbol: "hand.raised.fill", tint: .orange,
                title: "Review permission requests",
                subtitle: "Adds Touch ID / Mac password–gated tool approvals for Codex and Claude Code (50s timeout falls back to the CLI)",
                isOn: Binding(
                    get: { feed.isReviewEnabled },
                    set: { feed.isReviewEnabled = $0; copied = nil }
                )
            )
        }
    }

    // MARK: - Activity Display

    private var activityDisplaySection: some View {
        SettingSection("Activity Chart & Session Data") {
            SettingRow(
                symbol: "chart.xyaxis.line", tint: .cyan,
                title: "7-day chart style",
                subtitle: "Visualization used in the Agents ▸ Activity tab"
            ) {
                Picker("", selection: $plotStyle) {
                    ForEach(AgentPlotStyle.allCases, id: \.self) { style in
                        Text(style.rawValue).tag(style)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(width: 176)
            }
            SettingDivider()
            SettingToggleRow(
                symbol: "sparkles", tint: .purple,
                title: "Particle reveal animation",
                subtitle: "Sweep-in dots when opening Area or Line charts (respects Reduce Motion)",
                isOn: $plotParticles
            )
            .disabled(reduceMotion || plotStyle == .bars)
            .opacity((reduceMotion || plotStyle == .bars) ? 0.55 : 1)
            SettingDivider()
            SettingRow(
                symbol: "clock.arrow.circlepath", tint: .secondary,
                title: "In-memory session activity",
                subtitle: "Today: \(todayStats.tools) \(todayStats.tools == 1 ? "tool" : "tools") · \(todayStats.turns) \(todayStats.turns == 1 ? "turn" : "turns") · \(feed.sessions.count) tracked \(feed.sessions.count == 1 ? "session" : "sessions")"
            ) {
                Button("Clear Activity") {
                    feed.clear()
                }
                .controlSize(.small)
                .disabled(feed.sessions.isEmpty && feed.usage.isEmpty)
            }
        }
    }

    // MARK: - Helpers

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

    private func copyHooks(for provider: IslandAgent) {
        let path = feed.resolvedExecutablePath ?? "/Applications/KramaIsland.app/Contents/MacOS/KramaIsland"
        guard let json = try? provider.configuration(
            executable: path,
            sessions: feed.isSeparateSessionsEnabled,
            reviews: feed.isReviewEnabled
        ) else { return }
        NSPasteboard.general.clearContents()
        if NSPasteboard.general.setString(json, forType: .string) {
            copied = provider
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                if copied == provider { copied = nil }
            }
        }
    }
}
