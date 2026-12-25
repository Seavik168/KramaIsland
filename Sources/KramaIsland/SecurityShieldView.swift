import AppKit
import SwiftUI

/// Refined Apple Liquid Glass Dynamic Island alert card shown whenever KramaIsland detects a
/// suspicious file/download, unauthorized persistence agent, active remote intrusion, or
/// manual scan result.
struct SecurityAlertIslandView: View {
    @ObservedObject var engine: SecurityShieldEngine
    let alert: SecurityAlert

    private var accentColor: Color {
        alert.severity.tint
    }

    private var severityDisplayTitle: String {
        switch alert.severity {
        case .info: return "Scanning"
        case .safe: return "Safe"
        case .warning: return "Warning"
        case .critical: return "Critical"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 11) {
                emblemWell

                VStack(alignment: .leading, spacing: 3) {
                    // Calm status eyebrow row: semantic dot + crisp glass pill + category + dismiss
                    HStack(spacing: 6) {
                        HStack(spacing: 4.5) {
                            Circle()
                                .fill(accentColor)
                                .frame(width: 5, height: 5)
                            Text(severityDisplayTitle)
                                .font(.system(size: 9.5, weight: .semibold))
                                .foregroundStyle(accentColor)
                                .lineLimit(1)
                        }
                        .padding(.horizontal, 7)
                        .frame(height: 18)
                        .background(
                            LinearGradient(
                                colors: [accentColor.opacity(0.22), accentColor.opacity(0.11)],
                                startPoint: .top,
                                endPoint: .bottom
                            ),
                            in: Capsule()
                        )
                        .overlay(
                            Capsule().strokeBorder(
                                LinearGradient(
                                    colors: [accentColor.opacity(0.42), accentColor.opacity(0.12)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                ),
                                lineWidth: 0.6
                            )
                        )

                        Text(alert.category.label)
                            .font(.system(size: 9.5, weight: .medium))
                            .foregroundStyle(UI.tertiaryText)
                            .lineLimit(1)

                        Spacer(minLength: 4)

                        IconButton(symbol: "xmark", size: 20, help: "Dismiss security alert") {
                            engine.dismissIslandAlert()
                        }
                    }

                    Text(alert.title)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(UI.primaryText)
                        .lineLimit(1)

                    if !alert.subtitle.isEmpty {
                        Text(alert.subtitle)
                            .font(.system(size: 10.5, weight: .regular))
                            .foregroundStyle(UI.secondaryText)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }

            // Detected threat / verification indicator chips
            if !alert.indicators.isEmpty {
                HStack(spacing: 5.5) {
                    ForEach(alert.indicators.prefix(3), id: \.self) { chip in
                        HStack(spacing: 4) {
                            Circle()
                                .fill(alert.severity >= .warning ? accentColor.opacity(0.85) : UI.tertiaryText)
                                .frame(width: 4, height: 4)
                            Text(chip)
                                .font(.system(size: 9.5, weight: .medium))
                                .foregroundStyle(alert.severity >= .warning ? UI.primaryText.opacity(0.90) : UI.secondaryText)
                                .lineLimit(1)
                        }
                        .padding(.horizontal, 7.5)
                        .frame(height: 20)
                        .background(UI.glassTileGradient(active: false, hovering: false), in: Capsule())
                        .overlay(Capsule().strokeBorder(UI.tileEdge, lineWidth: 0.6))
                    }
                    Spacer(minLength: 0)
                }
            }

            // Action strip (hidden while initial "Scanning…" progress state is running)
            if alert.severity != .info {
                HairlineDivider()

                HStack(spacing: 6) {
                    if alert.canTerminateProcess, let pid = alert.processPID {
                        PillButton(
                            title: "Stop Process",
                            symbol: "stop.circle.fill",
                            prominent: true,
                            tint: UI.semanticCritical,
                            small: true,
                            help: "Terminate suspicious process (PID \(pid)) immediately"
                        ) {
                            engine.terminateProcess(alert)
                        }
                    }

                    if alert.canMoveToTrash {
                        PillButton(
                            title: "Move to Trash",
                            symbol: "trash.fill",
                            prominent: true,
                            tint: UI.semanticCritical,
                            small: true,
                            help: "Move this suspicious file to Trash immediately"
                        ) {
                            engine.moveToTrash(alert)
                        }
                    }

                    if alert.canRevealInFinder {
                        PillButton(
                            title: "Reveal",
                            symbol: "folder",
                            small: true,
                            help: "Reveal item in Finder"
                        ) {
                            engine.revealInFinder(alert)
                        }
                    }

                    if let settingsURL = alert.suggestedSettingsURL, let url = URL(string: settingsURL) {
                        PillButton(
                            title: "macOS Settings",
                            symbol: "gearshape",
                            small: true,
                            help: "Open macOS System Settings for this item"
                        ) {
                            NSWorkspace.shared.open(url)
                            engine.dismissIslandAlert()
                        }
                    }

                    Spacer(minLength: 4)

                    PillButton(
                        title: "Security Guard",
                        symbol: "shield.lefthalf.filled",
                        small: true,
                        help: "Open KramaIsland Security Guard report & posture audit"
                    ) {
                        engine.dismissIslandAlert()
                        SettingsWindowController.shared.show(tab: "security")
                    }
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 8)
        .padding(.bottom, 12)
        .background(
            RadialGradient(
                colors: [accentColor.opacity(0.11), accentColor.opacity(0.02), .clear],
                center: .topLeading,
                startRadius: 0,
                endRadius: 220
            )
            .allowsHitTesting(false)
        )
        .onHover { hovering in
            engine.isAlertHovered = hovering
        }
    }

    private var emblemWell: some View {
        let shape = RoundedRectangle(cornerRadius: 10.5, style: .continuous)
        return ZStack {
            shape.fill(
                LinearGradient(
                    colors: [accentColor.opacity(0.24), accentColor.opacity(0.09)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
            shape.strokeBorder(
                LinearGradient(
                    colors: [accentColor.opacity(0.48), accentColor.opacity(0.14)],
                    startPoint: .top,
                    endPoint: .bottom
                ),
                lineWidth: 0.75
            )
            if alert.severity == .info {
                ActivityRing(progress: nil, tint: accentColor, size: 17)
            } else {
                Image(systemName: alert.severity.symbol)
                    .font(.system(size: 15.5, weight: .semibold))
                    .foregroundStyle(accentColor)
            }
        }
        .frame(width: 36, height: 36)
        .shadow(color: accentColor.opacity(0.18), radius: 8, y: 2)
    }
}
