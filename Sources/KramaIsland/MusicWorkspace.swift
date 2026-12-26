import SwiftUI
import UniformTypeIdentifiers

// MARK: - Inline "L" Lyrics / Subtitles Badge Button

/// Crisp square-rounded "L" badge placed directly beside music & video titles. Clicking it opens
/// or closes the live synced lyrics / on-device video subtitles split view.
struct SubtitleBadgeButton: View {
    let active: Bool
    var compact: Bool = false
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        let side: CGFloat = compact ? 14.5 : 17
        let radius: CGFloat = compact ? 3.8 : 4.5
        Button {
            Feedback.tap()
            action()
        } label: {
            Text("L")
                .font(.system(size: compact ? 8.5 : 10, weight: .heavy, design: .rounded))
                .foregroundStyle(Color(white: 0.06))
                .frame(width: side, height: side)
                .background(
                    Color.white.opacity(active ? 1.0 : (hovering ? 0.94 : 0.80)),
                    in: RoundedRectangle(cornerRadius: radius, style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .strokeBorder(
                            active ? Color.white.opacity(0.65) : Color.white.opacity(hovering ? 0.45 : 0.20),
                            lineWidth: active ? 0.85 : 0.5
                        )
                )
                .shadow(color: active ? .white.opacity(0.28) : .clear, radius: 4)
                .scaleEffect(hovering && !Motion.reduce ? 1.07 : 1)
                .contentShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        }
        .buttonStyle(MonoPressableButtonStyle())
        .onHover { hovering = $0 }
        .animation(UI.smoothTransition, value: hovering)
        .animation(UI.smoothTransition, value: active)
        .help(active ? "Hide lyrics & subtitles" : "Show lyrics & subtitles")
        .accessibilityLabel(active ? "Hide lyrics and subtitles" : "Show lyrics and subtitles")
    }
}

// MARK: - Music & Video Workspace

struct MusicWorkspace: View {
    let media: NowPlaying?
    @ObservedObject var controller: MediaController
    @ObservedObject var subtitles: MediaSubtitleEngine
    @Binding var showSubtitles: Bool
    @Binding var expandedSubtitles: Bool
    @ObservedObject private var volume = VolumeController.shared
    @State private var showTools = false

    var body: some View {
        Group {
            if let media {
                if showSubtitles {
                    splitSubtitleLayout(media)
                } else {
                    compactPlayerLayout(media)
                }
            } else {
                MediaLaunchers().frame(maxWidth: .infinity, minHeight: 136)
            }
        }
        .onAppear {
            volume.refreshAudioDevices()
            subtitles.sync(media: media, controller: controller, isOpen: showSubtitles)
        }
        .onChange(of: showSubtitles) { open in
            subtitles.sync(media: media, controller: controller, isOpen: open)
        }
        .onChange(of: media?.lyricKey) { _ in
            subtitles.sync(media: media, controller: controller, isOpen: showSubtitles)
        }
        .onChange(of: controller.lyrics) { _ in
            subtitles.sync(media: media, controller: controller, isOpen: showSubtitles)
        }
        .onDisappear {
            subtitles.deactivate()
        }
    }

    // MARK: - Compact Player (L Off)

    private func compactPlayerLayout(_ media: NowPlaying) -> some View {
        VStack(spacing: 10) {
            HStack(spacing: 13) {
                Button(action: controller.openPlayer) {
                    ArtworkView(image: media.artwork, size: 68, radius: 14, fallbackIcon: media.icon)
                        .shadow(color: (ArtworkPalette.color(for: media.artwork) ?? .clear).opacity(0.38), radius: 14)
                        .scaleEffect(media.isPlaying || Motion.reduce ? 1 : 0.93)
                        .animation(Motion.spring, value: media.isPlaying)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Open \(media.platformCaption)")

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(media.title.isEmpty ? media.platformName : media.title)
                            .font(UI.title(15.5))
                            .lineLimit(1)
                            .help(media.title)
                        SubtitleBadgeButton(active: false) {
                            withAnimation(Motion.reduce ? .easeOut(duration: 0.14) : Motion.spring) {
                                showSubtitles = true
                            }
                        }
                    }
                    Text(media.subtitle.isEmpty ? media.platformCaption : media.subtitle)
                        .font(UI.body(12.5))
                        .foregroundStyle(UI.secondaryText)
                        .lineLimit(1)
                    HStack(spacing: 5) {
                        LevelMeter(playing: media.isPlaying, tint: ArtworkPalette.color(for: media.artwork) ?? .white)
                            .scaleEffect(0.72)
                        Text(media.platformCaption)
                            .font(UI.caption(10))
                            .foregroundStyle(UI.tertiaryText)
                            .lineLimit(1)
                    }
                    .padding(.top, 1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            if media.duration > 0 {
                ProgressStrip(media: media, onSeek: controller.seek)
            }

            HStack(spacing: 0) {
                IconButton(
                    symbol: "slider.horizontal.3",
                    size: 26,
                    active: showTools,
                    help: showTools ? "Hide audio tools" : "Volume, queue & LRC tools"
                ) {
                    Feedback.tap()
                    withAnimation(Motion.quick) { showTools.toggle() }
                }

                Spacer(minLength: 8)

                HStack(spacing: 18) {
                    TransportButton(symbol: "backward.fill", glyph: 17, size: 34, action: controller.previous)
                        .accessibilityLabel("Previous track")
                    TransportButton(
                        symbol: media.isPlaying ? "pause.fill" : "play.fill",
                        glyph: 20,
                        size: 42,
                        filled: true,
                        action: controller.togglePlayPause
                    )
                    .accessibilityLabel(media.isPlaying ? "Pause" : "Play")
                    TransportButton(symbol: "forward.fill", glyph: 17, size: 34, action: controller.next)
                        .accessibilityLabel("Next track")
                }

                Spacer(minLength: 8)

                outputDeviceMenu
            }

            if showTools {
                PlayerTools(media: media, controller: controller, volume: volume)
                    .transition(.workspaceReveal)
            }

            if controller.sources.count > 1 {
                SourcePicker(sources: controller.sources, current: media, select: controller.select)
            }
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 4)
    }

    // MARK: - Split Player + Live Synced Lyrics / Video Subtitles (L On)

    private func splitSubtitleLayout(_ media: NowPlaying) -> some View {
        VStack(spacing: 8) {
            HStack(alignment: .center, spacing: 0) {
                // Left: compact media controls
                VStack(alignment: .leading, spacing: 11) {
                    HStack(spacing: 11) {
                        Button(action: controller.openPlayer) {
                            ArtworkView(image: media.artwork, size: 54, radius: 12, fallbackIcon: media.icon)
                                .shadow(color: (ArtworkPalette.color(for: media.artwork) ?? .clear).opacity(0.34), radius: 10)
                                .scaleEffect(media.isPlaying || Motion.reduce ? 1 : 0.93)
                                .animation(Motion.spring, value: media.isPlaying)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Open \(media.platformCaption)")

                        VStack(alignment: .leading, spacing: 2.5) {
                            HStack(spacing: 5.5) {
                                Text(media.title.isEmpty ? media.platformName : media.title)
                                    .font(UI.title(14))
                                    .lineLimit(1)
                                    .help(media.title)
                                SubtitleBadgeButton(active: true) {
                                    withAnimation(Motion.reduce ? .easeOut(duration: 0.14) : Motion.spring) {
                                        showSubtitles = false
                                    }
                                }
                            }
                            Text(media.artist.isEmpty ? media.platformCaption : media.artist)
                                .font(UI.body(11.5))
                                .foregroundStyle(UI.secondaryText)
                                .lineLimit(1)
                            Text(media.platformCaption)
                                .font(UI.caption(9.5))
                                .foregroundStyle(UI.tertiaryText)
                                .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    if media.duration > 0 {
                        ProgressStrip(media: media, onSeek: controller.seek, compact: true)
                    }

                    HStack(spacing: 16) {
                        TransportButton(symbol: "backward.fill", glyph: 15.5, size: 32, action: controller.previous)
                            .accessibilityLabel("Previous track")
                        TransportButton(
                            symbol: media.isPlaying ? "pause.fill" : "play.fill",
                            glyph: 18.5,
                            size: 38,
                            filled: true,
                            action: controller.togglePlayPause
                        )
                        .accessibilityLabel(media.isPlaying ? "Pause" : "Play")
                        TransportButton(symbol: "forward.fill", glyph: 15.5, size: 32, action: controller.next)
                            .accessibilityLabel("Next track")
                    }
                    .frame(maxWidth: .infinity)
                }
                .frame(width: 248)
                .padding(.trailing, 14)

                // Subtle vertical divider separating player & live subtitle stage
                Rectangle()
                    .fill(Color.white.opacity(0.11))
                    .frame(width: 1)
                    .padding(.vertical, 6)

                // Right: synced lyrics / live video subtitles stage
                SubtitleStageView(
                    media: media,
                    controller: controller,
                    subtitles: subtitles,
                    expanded: $expandedSubtitles
                )
                .frame(maxWidth: .infinity)
                .padding(.leading, 14)
            }
            .frame(minHeight: expandedSubtitles ? 290 : 148)

            if controller.sources.count > 1 {
                SourcePicker(sources: controller.sources, current: media, select: controller.select)
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 4)
        .animation(Motion.reduce ? .easeOut(duration: 0.14) : Motion.spring, value: expandedSubtitles)
    }

    private var outputDeviceMenu: some View {
        Menu {
            ForEach(volume.outputDevices) { device in
                Button { volume.selectOutputDevice(device.id) } label: {
                    Label(device.name, systemImage: device.isDefault ? "checkmark" : device.symbol)
                }
            }
            if volume.outputDevices.isEmpty { Text("No outputs available") }
        } label: {
            Image(systemName: "airplayaudio")
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(UI.secondaryText)
                .frame(width: 26, height: 26)
                .contentShape(Circle())
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Audio output · \(volume.deviceName)")
        .accessibilityLabel("Choose audio output")
    }
}

// MARK: - Live Synced Lyrics & Video Subtitle Stage

private struct SubtitleStageView: View {
    let media: NowPlaying
    @ObservedObject var controller: MediaController
    @ObservedObject var subtitles: MediaSubtitleEngine
    @Binding var expanded: Bool

    var body: some View {
        ZStack(alignment: .topTrailing) {
            VStack(spacing: 0) {
                stageContent
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                if expanded {
                    expandedFooter
                        .padding(.top, 8)
                }
            }
            .padding(.trailing, expanded ? 0 : 22)

            // Top-right controls: source/language options + expand/collapse button (matching reference)
            HStack(spacing: 5) {
                subtitleOptionsMenu
                IconButton(
                    symbol: expanded ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right",
                    size: 23,
                    help: expanded ? "Compact subtitle view" : "Expand full lyrics & subtitles"
                ) {
                    Feedback.tap()
                    withAnimation(Motion.reduce ? .easeOut(duration: 0.14) : Motion.spring) {
                        expanded.toggle()
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private var stageContent: some View {
        switch subtitles.state {
        case .idle:
            Text("Click L to load lyrics or live subtitles")
                .font(UI.body(12.5))
                .foregroundStyle(UI.secondaryText)
                .multilineTextAlignment(.center)

        case .loading(let message):
            VStack(spacing: 8) {
                ProgressView()
                    .controlSize(.small)
                Text(message)
                    .font(UI.body(12))
                    .foregroundStyle(UI.secondaryText)
            }

        case .synced(let sheet, _):
            if expanded {
                expandedSyncedView(sheet)
            } else {
                compactSyncedView(sheet)
            }

        case .plain(let lines, _):
            ScrollView(showsIndicators: false) {
                VStack(spacing: 7) {
                    ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                        Text(verbatim: line)
                            .font(.system(size: expanded ? 14 : 13.5, weight: .medium))
                            .foregroundStyle(UI.primaryText.opacity(0.90))
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: .infinity)
                    }
                }
                .padding(.vertical, 6)
                .padding(.trailing, expanded ? 48 : 0)
            }
            .frame(maxHeight: expanded ? 248 : 138)

        case .liveCaptions(let previous, let current, let status, let history):
            if expanded {
                expandedLiveCaptionsView(history: history, status: status)
            } else {
                compactLiveCaptionsView(previous: previous, current: current, status: status)
            }

        case .unavailable(let reason, let canStartLiveCaptions, let privacyPane, let permissionTitle):
            VStack(spacing: 9) {
                Text(reason)
                    .font(UI.body(12))
                    .foregroundStyle(UI.secondaryText)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 10)

                HStack(spacing: 7) {
                    if let privacyPane, let permissionTitle {
                        PillButton(title: permissionTitle, symbol: "lock.shield", prominent: true, small: true) {
                            PrivacyPane.open(privacyPane)
                        }
                        PillButton(title: "Retry", symbol: "arrow.clockwise", small: true) {
                            subtitles.retry(media: media, controller: controller)
                        }
                    } else if canStartLiveCaptions {
                        PillButton(title: "Live Subtitles", symbol: "captions.bubble.fill", prominent: true, small: true) {
                            subtitles.startLiveCaptionsNow(for: media)
                        }
                    }
                    PillButton(title: "Import .lrc", symbol: "doc.text", small: true) {
                        importLocalLRC()
                    }
                }
            }
            .padding(.top, 14)
        }
    }

    // MARK: - Compact 3-Line Synced Lyrics Focus Stage (Matching Reference)

    private func compactSyncedView(_ sheet: LyricSheet) -> some View {
        TimelineView(.animation(minimumInterval: 0.12, paused: !media.isPlaying)) { _ in
            let active = sheet.index(at: media.liveElapsed) ?? 0
            let prevLine = active > 0 ? sheet.lines[active - 1] : nil
            let currLine = sheet.lines.indices.contains(active) ? sheet.lines[active] : nil
            let nextLine = active + 1 < sheet.lines.count ? sheet.lines[active + 1] : nil

            VStack(spacing: 7) {
                if let prevLine {
                    lyricLineButton(prevLine, active: false)
                } else {
                    Color.clear.frame(height: 18)
                }

                if let currLine {
                    lyricLineButton(currLine, active: true)
                }

                if let nextLine {
                    lyricLineButton(nextLine, active: false)
                } else {
                    Color.clear.frame(height: 18)
                }
            }
            .frame(maxWidth: .infinity)
            .animation(Motion.reduce ? nil : .easeOut(duration: 0.22), value: active)
        }
    }

    private func lyricLineButton(_ line: LyricSheet.Line, active: Bool) -> some View {
        Button {
            Feedback.tap()
            controller.seek(to: line.at)
        } label: {
            Text(verbatim: line.text)
                .font(.system(size: active ? 16 : 13.5, weight: active ? .bold : .semibold))
                .foregroundStyle(active ? Color.white.opacity(0.98) : Color.white.opacity(0.34))
                .shadow(color: active ? .black.opacity(0.55) : .clear, radius: 5, y: 1)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Jump to \(ProgressStrip.clock(line.at))")
    }

    // MARK: - Expanded Full-Sheet Synced Lyrics

    private func expandedSyncedView(_ sheet: LyricSheet) -> some View {
        TimelineView(.animation(minimumInterval: 0.16, paused: !media.isPlaying)) { _ in
            let active = sheet.index(at: media.liveElapsed) ?? 0
            ScrollViewReader { proxy in
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 9) {
                        ForEach(Array(sheet.lines.enumerated()), id: \.offset) { idx, line in
                            let isCurrent = idx == active
                            Button {
                                Feedback.tap()
                                controller.seek(to: line.at)
                            } label: {
                                Text(verbatim: line.text)
                                    .font(.system(size: isCurrent ? 15.5 : 13, weight: isCurrent ? .bold : .medium))
                                    .foregroundStyle(isCurrent ? Color.white.opacity(0.98) : Color.white.opacity(idx < active ? 0.34 : 0.48))
                                    .shadow(color: isCurrent ? .black.opacity(0.50) : .clear, radius: 4, y: 1)
                                    .multilineTextAlignment(.center)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 2)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .id(idx)
                        }
                    }
                    .padding(.vertical, 14)
                    .padding(.trailing, 52)
                }
                .onAppear { proxy.scrollTo(active, anchor: .center) }
                .onChange(of: active) { target in
                    if Motion.reduce {
                        proxy.scrollTo(target, anchor: .center)
                    } else {
                        withAnimation(.easeOut(duration: 0.28)) {
                            proxy.scrollTo(target, anchor: .center)
                        }
                    }
                }
            }
            .frame(maxHeight: 248)
        }
    }

    // MARK: - Live On-Device Video / Audio Subtitles Stage

    private func compactLiveCaptionsView(previous: String, current: String, status: String?) -> some View {
        VStack(spacing: 7) {
            if !previous.isEmpty {
                Text(verbatim: previous)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.36))
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity)
            }

            if !current.isEmpty {
                Text(verbatim: current)
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(Color.white.opacity(0.98))
                    .shadow(color: .black.opacity(0.55), radius: 5, y: 1)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity)
            } else if let status {
                HStack(spacing: 6) {
                    Circle()
                        .fill(UI.semanticPositive)
                        .frame(width: 6, height: 6)
                    Text(status)
                        .font(UI.body(12.5))
                        .foregroundStyle(UI.secondaryText)
                }
            }

            HStack(spacing: 5) {
                Circle()
                    .fill(UI.semanticPositive)
                    .frame(width: 5, height: 5)
                Text("Live On-Device Subtitles")
                    .font(UI.caption(9.5))
                    .foregroundStyle(UI.tertiaryText)
            }
            .padding(.top, 2)
        }
        .frame(maxWidth: .infinity)
        .animation(Motion.reduce ? nil : .easeOut(duration: 0.18), value: current)
    }

    private func expandedLiveCaptionsView(history: [String], status: String?) -> some View {
        ScrollViewReader { proxy in
            ScrollView(showsIndicators: false) {
                VStack(spacing: 8) {
                    if history.isEmpty {
                        Text(status ?? "Listening to playback audio…")
                            .font(UI.body(12.5))
                            .foregroundStyle(UI.secondaryText)
                            .padding(.top, 36)
                    } else {
                        ForEach(Array(history.enumerated()), id: \.offset) { idx, line in
                            let isLatest = idx == history.count - 1
                            Text(verbatim: line)
                                .font(.system(size: isLatest ? 15.5 : 13, weight: isLatest ? .bold : .medium))
                                .foregroundStyle(isLatest ? Color.white.opacity(0.98) : Color.white.opacity(0.42))
                                .shadow(color: isLatest ? .black.opacity(0.50) : .clear, radius: 4, y: 1)
                                .multilineTextAlignment(.center)
                                .frame(maxWidth: .infinity)
                                .id(idx)
                        }
                    }
                }
                .padding(.vertical, 10)
                .padding(.trailing, 52)
            }
            .onChange(of: history.count) { count in
                guard count > 0 else { return }
                if Motion.reduce {
                    proxy.scrollTo(count - 1, anchor: .bottom)
                } else {
                    withAnimation(.easeOut(duration: 0.22)) {
                        proxy.scrollTo(count - 1, anchor: .bottom)
                    }
                }
            }
        }
        .frame(maxHeight: 248)
    }

    // MARK: - Options Menu & Expanded Footer

    private var subtitleOptionsMenu: some View {
        Menu {
            Section("Subtitle Source") {
                ForEach(SubtitleMode.allCases) { option in
                    Button {
                        Feedback.tap()
                        subtitles.setMode(option, media: media, controller: controller, isOpen: true)
                    } label: {
                        if subtitles.mode == option {
                            Label(option.title, systemImage: "checkmark")
                        } else {
                            Label(option.title, systemImage: option.symbol)
                        }
                    }
                }
            }

            let locales = MediaSubtitleEngine.supportedOnDeviceLocales()
            if !locales.isEmpty {
                Menu("Live Subtitle Language") {
                    Button {
                        subtitles.setLocale("", media: media, controller: controller, isOpen: true)
                    } label: {
                        if subtitles.localeIdentifier.isEmpty {
                            Label("Auto (\(Locale.current.localizedString(forIdentifier: subtitles.activeLocale.identifier) ?? subtitles.activeLocale.identifier))", systemImage: "checkmark")
                        } else {
                            Text("Auto")
                        }
                    }
                    Divider()
                    ForEach(locales.prefix(18), id: \.identifier) { loc in
                        let name = Locale.current.localizedString(forIdentifier: loc.identifier) ?? loc.identifier
                        Button {
                            subtitles.setLocale(loc.identifier, media: media, controller: controller, isOpen: true)
                        } label: {
                            if subtitles.localeIdentifier == loc.identifier {
                                Label(name, systemImage: "checkmark")
                            } else {
                                Text(name)
                            }
                        }
                    }
                }
            }

            Divider()
            Button {
                subtitles.retry(media: media, controller: controller)
            } label: {
                Label("Refresh Lyrics / Subtitles", systemImage: "arrow.clockwise")
            }
            Button {
                importLocalLRC()
            } label: {
                Label("Import Local .lrc File…", systemImage: "doc.badge.plus")
            }
            if controller.lyrics[media.lyricKey] != nil {
                Button(role: .destructive) {
                    controller.lyrics.removeValue(forKey: media.lyricKey)
                } label: {
                    Label("Remove Local .lrc", systemImage: "trash")
                }
            }
        } label: {
            Image(systemName: "captions.bubble")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(UI.secondaryText)
                .frame(width: 23, height: 23)
                .contentShape(Circle())
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .frame(width: 23, height: 23)
        .background(UI.glassControlGradient(hovering: false), in: Circle())
        .overlay(Circle().strokeBorder(UI.controlEdge, lineWidth: 0.65))
        .help("Lyrics & live subtitle source options")
        .accessibilityLabel("Subtitle options")
    }

    private var expandedFooter: some View {
        HStack(spacing: 6) {
            CompactStatusPill(
                text: sourceCaption,
                dotColor: isLiveCaptionsActive ? UI.semanticPositive : nil,
                emphasized: isLiveCaptionsActive
            )
            Spacer()
            ForEach(SubtitleMode.allCases) { option in
                Button {
                    Feedback.tap()
                    subtitles.setMode(option, media: media, controller: controller, isOpen: true)
                } label: {
                    Text(option.title)
                        .font(.system(size: 9.5, weight: subtitles.mode == option ? .semibold : .medium))
                        .foregroundStyle(subtitles.mode == option ? UI.primaryText : UI.secondaryText)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(
                            subtitles.mode == option ? Color.white.opacity(0.16) : Color.clear,
                            in: Capsule()
                        )
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var isLiveCaptionsActive: Bool {
        if case .liveCaptions = subtitles.state { return true }
        return false
    }

    private var sourceCaption: String {
        switch subtitles.state {
        case .synced(_, let source), .plain(_, let source): return source.badge
        case .liveCaptions: return "Live Subtitles"
        case .loading: return "Loading…"
        default: return subtitles.mode.title
        }
    }

    private func importLocalLRC() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "lrc") ?? .plainText, .plainText]
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            Task {
                let sheet = await Task.detached(priority: .userInitiated) { () -> LyricSheet? in
                    guard let file = try? FileHandle(forReadingFrom: url) else { return nil }
                    defer { try? file.close() }
                    guard let data = try? file.read(upToCount: 1_000_001), data.count <= 1_000_000,
                          let text = String(data: data, encoding: .utf8) else { return nil }
                    return LyricSheet(text)
                }.value
                if let sheet, !sheet.lines.isEmpty {
                    controller.lyrics[media.lyricKey] = sheet
                }
                IslandState.shared?.openShade(tab: .music)
            }
        }
    }
}

/// Use the installed application's icon if available. Web destinations remain explicit.
struct MediaLaunchers: View {
    private struct Destination: Identifiable {
        let id: String
        let symbol: String
        let tint: Color
        let application: URL?
        let fallback: URL?

        init(_ name: String, _ player: NowPlaying.Player?, _ symbol: String, _ tint: Color, _ link: String) {
            id = name
            self.tint = tint
            self.symbol = symbol
            application = player.flatMap { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0.bundleID) }
            fallback = URL(string: link)
        }

        func open() {
            if let application {
                NSWorkspace.shared.openApplication(at: application, configuration: .init())
            } else if let fallback {
                NSWorkspace.shared.open(fallback)
            }
        }
    }

    private static let options = [
        Destination("Music", .music, "music.note", .pink, "https://music.apple.com/"),
        Destination("Spotify", .spotify, "waveform", .green, "https://open.spotify.com/"),
        Destination("VLC", .vlc, "play.square.stack.fill", .orange, "https://www.videolan.org/vlc/"),
        Destination("YouTube", nil, "play.rectangle.fill", .red, "https://www.youtube.com/")
    ]
    @State private var hovered: String?

    var body: some View {
        VStack(spacing: 3) {
            Text("Nothing playing").font(UI.body(12)).foregroundStyle(UI.secondaryText)
            Text("Choose a player").font(UI.title(14))
            HStack(spacing: 10) {
                ForEach(Self.options) { option in
                    Button(action: option.open) {
                        Group {
                            if let url = option.application {
                                Image(nsImage: AppIconCache.fileIcon(for: url.path)).resizable().interpolation(.high)
                            } else {
                                Image(systemName: option.symbol).font(.system(size: 22, weight: .medium))
                                    .foregroundStyle(option.tint)
                                    .frame(width: 32, height: 32)
                                    .background(.white.opacity(0.09), in: RoundedRectangle(cornerRadius: 8))
                            }
                        }
                        .frame(width: 36, height: 36)
                        .scaleEffect(hovered == option.id && !Motion.reduce ? 1.12 : 1)
                        .shadow(color: option.tint.opacity(hovered == option.id ? 0.38 : 0), radius: 8)
                    }
                    .buttonStyle(MonoPressableButtonStyle())
                    .onHover { hovered = $0 ? option.id : nil }
                    .help(option.application == nil ? "Open \(option.id) website" : "Open \(option.id)")
                    .accessibilityLabel(option.id)
                }
            }
            .padding(.top, 6)
            .animation(UI.smoothTransition, value: hovered)
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Scroll long titles only while the pointer rests on the artwork.
struct TrackCaption: View {
    let media: NowPlaying
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var textWidth: CGFloat = 0
    @State private var start = Date()

    private var label: String {
        [media.title, media.artist].filter { !$0.isEmpty }.joined(separator: "  ·  ")
    }

    var body: some View {
        GeometryReader { proxy in
            let travel = max(0, textWidth - proxy.size.width)
            TimelineView(.animation(minimumInterval: 1 / 30, paused: travel == 0 || reduceMotion)) { time in
                let duration = travel / 32
                let phase = time.date.timeIntervalSince(start).truncatingRemainder(dividingBy: duration * 2 + 2)
                let distance = max(0, min(duration, phase - 1, 2 * duration + 2 - phase)) * 32
                Text(label).font(UI.title(11)).foregroundStyle(.white).lineLimit(1)
                    .fixedSize(horizontal: !reduceMotion, vertical: false)
                    .background(GeometryReader { text in
                        Color.clear.onAppear { textWidth = text.size.width }
                            .onChange(of: text.size.width) { textWidth = $0 }
                    })
                    .offset(x: reduceMotion ? 0 : -distance)
                    .frame(width: proxy.size.width, alignment: travel > 0 ? .leading : .center)
            }
            .clipped()
        }
        .frame(height: 15)
        .onChange(of: label) { _ in start = Date() }
    }
}
