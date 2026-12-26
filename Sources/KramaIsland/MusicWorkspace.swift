import SwiftUI

struct MusicWorkspace: View {
    let media: NowPlaying?
    @ObservedObject var controller: MediaController

    var body: some View {
        VStack(spacing: 7) {
            player
            PlayerTools(media: media, controller: controller, volume: .shared)
                .padding(.horizontal, 8)
        }
    }

    @ViewBuilder private var player: some View {
        if let media {
            VStack(spacing: 12) {
                HStack(spacing: 16) {
                    Button(action: controller.openPlayer) {
                        ArtworkView(image: media.artwork, size: 104, radius: 18, fallbackIcon: media.icon)
                            .shadow(color: (ArtworkPalette.color(for: media.artwork) ?? .clear).opacity(0.4), radius: 15)
                            .scaleEffect(media.isPlaying || Motion.reduce ? 1 : 0.91)
                            .animation(Motion.spring, value: media.isPlaying)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Open \(media.platformCaption)")
                    VStack(spacing: 4) {
                        HStack(spacing: 6) {
                            LevelMeter(playing: media.isPlaying, tint: ArtworkPalette.color(for: media.artwork) ?? .white)
                            Text(media.platformCaption).font(UI.caption(11)).foregroundStyle(UI.secondaryText)
                        }
                        Text(media.title.isEmpty ? media.platformName : media.title)
                            .font(UI.title(16)).help(media.title)
                        Text(media.subtitle).font(UI.body(12)).foregroundStyle(UI.secondaryText)
                        HStack(spacing: 14) {
                            TransportButton(symbol: "backward.fill", action: controller.previous)
                                .accessibilityLabel("Previous track")
                            TransportButton(symbol: media.isPlaying ? "pause.fill" : "play.fill", glyph: 19, size: 39,
                                            filled: true, action: controller.togglePlayPause)
                                .accessibilityLabel(media.isPlaying ? "Pause" : "Play")
                            TransportButton(symbol: "forward.fill", action: controller.next)
                                .accessibilityLabel("Next track")
                        }.padding(.top, 4)
                    }.lineLimit(1).frame(maxWidth: .infinity)
                }
                if media.duration > 0 { ProgressStrip(media: media, onSeek: controller.seek) }
                if controller.sources.count > 1 {
                    SourcePicker(sources: controller.sources, current: media, select: controller.select)
                }
            }
            .padding(.horizontal, 7).padding(.vertical, 4)
        } else {
            MediaLaunchers().frame(maxWidth: .infinity, minHeight: 136)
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
