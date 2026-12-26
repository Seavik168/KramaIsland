import AppKit
import SwiftUI

/// Clean, Apple-grade Dynamic Island notification banner:
/// - Balanced 376 pt surface inheriting the active Liquid Glass or Normal theme seamlessly
/// - Crisp 36×36 app icon with contextual micro-badge (iPhone / OTP / Meeting / Private)
/// - Clear two-tier typography (13 pt headline, 11.5 pt body, quiet metadata + hover actions)
/// - One-click `Copy OTP` and `Join / Open Link` action pills
/// - Subtle monochrome auto-dismiss hairline that pauses while hovering
struct NotificationBannerView: View {
    let note: NotchNotification
    let queueCount: Int
    let isHovered: Bool
    let duration: TimeInterval
    let onOpen: () -> Void
    let onDismiss: () -> Void
    let onOpenShade: () -> Void
    let onMuteApp: () -> Void
    let onCopyOTP: (String) -> Void
    let onOpenURL: (URL) -> Void

    @ObservedObject private var settings = AppSettings.shared
    @Environment(\.islandTheme) private var islandTheme
    @State private var copiedCode = false
    @State private var copiedText = false
    @State private var remainingFraction: CGFloat = 1.0

    private var hideBody: Bool { settings.privacyHideNotificationBody }
    private var showsSubtitle: Bool {
        !hideBody && !note.title.isEmpty && !note.subtitle.isEmpty && note.subtitle != note.sourceLabel
    }
    private var activeOTP: String? { (!hideBody && settings.notificationDetectOTP) ? note.otpCode : nil }
    private var activeURL: URL? { hideBody ? nil : note.actionURL }

    private var showsSourcePrefix: Bool {
        !note.sourceLabel.isEmpty && note.sourceLabel.caseInsensitiveCompare(note.headline) != .orderedSame
    }

    private var hasActions: Bool {
        activeOTP != nil || activeURL != nil || isHovered
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 11) {
                appIconBadge

                VStack(alignment: .leading, spacing: 2.5) {
                    // Row 1: Primary headline + quiet source/time + queue pill + controls
                    HStack(alignment: .center, spacing: 6) {
                        Text(note.headline)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(UI.primaryText)
                            .lineLimit(1)

                        Spacer(minLength: 4)

                        if queueCount > 0 {
                            Button(action: onOpenShade) {
                                Text("+\(queueCount)")
                                    .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundStyle(UI.primaryText)
                                    .padding(.horizontal, 6)
                                    .frame(height: 17)
                                    .background(UI.glassControlGradient(hovering: false, theme: islandTheme), in: Capsule())
                                    .overlay(Capsule().strokeBorder(UI.controlEdge(theme: islandTheme), lineWidth: 0.6))
                            }
                            .buttonStyle(MonoPressableButtonStyle())
                            .help("\(queueCount) more notification\(queueCount == 1 ? "" : "s") — click to open Inbox")
                        }

                        if isHovered {
                            HStack(spacing: 4) {
                                IconButton(symbol: "bell.slash.fill", size: 18, help: "Mute \(note.appName) in KramaIsland", action: onMuteApp)
                                IconButton(symbol: "xmark", size: 18, help: "Dismiss", action: onDismiss)
                            }
                            .transition(.opacity)
                        } else {
                            HStack(spacing: 3.5) {
                                if showsSourcePrefix {
                                    Text(note.sourceLabel)
                                        .lineLimit(1)
                                    Text("·")
                                        .foregroundStyle(UI.tertiaryText.opacity(0.7))
                                }
                                Text(Self.relative(note.date))
                                    .monospacedDigit()
                            }
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(UI.tertiaryText)
                        }
                    }

                    // Optional distinct subtitle (e.g. thread or account name)
                    if showsSubtitle {
                        Text(note.subtitle)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(Color.white.opacity(0.82))
                            .lineLimit(1)
                    }

                    // Body text or privacy shield
                    if hideBody {
                        HStack(spacing: 4.5) {
                            Image(systemName: "lock.fill")
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundStyle(UI.secondaryText)
                            Text("Notification preview hidden")
                                .font(.system(size: 11.5, weight: .regular))
                                .foregroundStyle(UI.secondaryText)
                        }
                    } else if !note.body.isEmpty {
                        Text(note.body)
                            .font(.system(size: 11.5, weight: .regular))
                            .foregroundStyle(Color.white.opacity(0.74))
                            .lineSpacing(1.5)
                            .lineLimit(showsSubtitle ? 1 : 2)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    // Contextual action bar (OTP copy, meeting join, hover open/copy)
                    if hasActions {
                        actionBar
                            .padding(.top, 4.5)
                            .transition(.opacity)
                    }
                }
            }
            .padding(.horizontal, 13)
            .padding(.top, 9)
            .padding(.bottom, 10)

            // Subtle monochrome auto-dismiss hairline (pauses smoothly on hover)
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.07))
                    Capsule()
                        .fill(Color.white.opacity(0.32))
                        .frame(width: geo.size.width * remainingFraction)
                }
            }
            .frame(height: 1.5)
            .padding(.horizontal, 16)
            .padding(.bottom, 5)
            .opacity(isHovered ? 0.25 : 0.72)
        }
        .foregroundStyle(UI.primaryText)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .onTapGesture(perform: onOpen)
        .animation(UI.smoothTransition, value: isHovered)
        .onAppear { startProgressBar() }
        .onChange(of: note.id) { _ in startProgressBar() }
        .onChange(of: isHovered) { hovering in
            if hovering {
                withAnimation(.easeOut(duration: 0.12)) {
                    remainingFraction = max(remainingFraction, 0.25)
                }
            } else {
                withAnimation(.linear(duration: 1.5)) {
                    remainingFraction = 0
                }
            }
        }
    }

    private var appIconBadge: some View {
        ZStack(alignment: .bottomTrailing) {
            Image(nsImage: note.icon)
                .resizable()
                .interpolation(.high)
                .frame(width: 36, height: 36)
                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .strokeBorder(UI.tileEdge(theme: islandTheme), lineWidth: 0.65)
                )
                .shadow(color: .black.opacity(0.28), radius: 5, y: 2)

            if let badge = cornerBadge {
                Image(systemName: badge.symbol)
                    .font(.system(size: 7.5, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 14, height: 14)
                    .background(badge.tint, in: Circle())
                    .overlay(Circle().strokeBorder(Color.black.opacity(0.9), lineWidth: 1.4))
                    .offset(x: 2.5, y: 2.5)
            }
        }
        .padding(.top, 1)
    }

    private var cornerBadge: (symbol: String, tint: Color)? {
        if hideBody { return ("lock.fill", UI.semanticWarning) }
        if activeOTP != nil { return ("key.fill", UI.info) }
        if activeURL != nil && note.isMeetingLink { return ("video.fill", UI.semanticPositive) }
        if note.isFromiPhone { return ("iphone", UI.info) }
        return nil
    }

    private var actionBar: some View {
        HStack(spacing: 6) {
            if let code = activeOTP {
                PillButton(
                    title: copiedCode ? "Copied \(code)" : "Copy \(code)",
                    symbol: copiedCode ? "checkmark" : "key.fill",
                    prominent: true,
                    tint: copiedCode ? UI.semanticPositive : nil,
                    small: true
                ) {
                    copiedCode = true
                    onCopyOTP(code)
                }
            }

            if let url = activeURL {
                PillButton(
                    title: note.isMeetingLink ? "Join Meeting" : "Open Link",
                    symbol: note.isMeetingLink ? "video.fill" : "arrow.up.right",
                    prominent: note.isMeetingLink,
                    tint: note.isMeetingLink ? UI.semanticPositive : nil,
                    small: true
                ) {
                    onOpenURL(url)
                }
            }

            if isHovered {
                PillButton(
                    title: note.isFromiPhone ? "iPhone" : "Open",
                    symbol: note.isFromiPhone ? "iphone" : "arrow.up.forward.app",
                    small: true,
                    action: onOpen
                )
                if !hideBody, !note.body.isEmpty || !note.title.isEmpty {
                    PillButton(
                        title: copiedText ? "Copied" : "Copy",
                        symbol: copiedText ? "checkmark" : "doc.on.doc",
                        small: true
                    ) {
                        let text = [note.title, note.subtitle, note.body].filter { !$0.isEmpty }.joined(separator: "\n")
                        let pb = NSPasteboard.general
                        pb.clearContents()
                        pb.setString(text, forType: .string)
                        Feedback.tap()
                        copiedText = true
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { copiedText = false }
                    }
                }
            }
            Spacer(minLength: 0)
        }
    }

    private func startProgressBar() {
        copiedCode = false
        copiedText = false
        remainingFraction = 1.0
        guard !isHovered, duration > 0 else { return }
        DispatchQueue.main.async {
            withAnimation(.linear(duration: duration)) {
                remainingFraction = 0.0
            }
        }
    }

    private static let shortDateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "MMM d"
        return f
    }()

    static func relative(_ date: Date) -> String {
        let s = max(0, Int(Date().timeIntervalSince(date)))
        if s < 60 { return "now" }
        if s < 3600 { return "\(s / 60)m" }
        if s < 86400 { return "\(s / 3600)h" }
        let days = s / 86400
        if days < 7 { return "\(days)d" }
        return shortDateFormatter.string(from: date)
    }
}
