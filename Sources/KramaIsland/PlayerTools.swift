import SwiftUI
import UniformTypeIdentifiers

struct LyricSheet: Equatable {
    struct Line: Equatable {
        let at: TimeInterval
        let text: String
    }
    let lines: [Line]

    init(_ body: String) {
        var result: [Line] = []
        var offset: Double = 0
        for raw in body.split(whereSeparator: \.isNewline) {
            var rest = raw[...]
            var stamps: [Double] = []
            while rest.first == "[", let end = rest.firstIndex(of: "]") {
                let stamp = rest[rest.index(after: rest.startIndex)..<end]
                let parts = stamp.split(separator: ":")
                guard parts.count == 2 else { break }
                if parts[0] == "offset", let ms = Int(parts[1]) {
                    offset = Double(ms) / 1000
                    break
                }
                guard let m = Int(parts[0]), m >= 0, let s = Double(parts[1]), (0..<60).contains(s) else { break }
                stamps.append(Double(m) * 60 + s)
                rest = rest[rest.index(after: end)...]
            }
            let text = rest.trimmingCharacters(in: .whitespaces)
            if !text.isEmpty {
                for at in stamps { result.append(Line(at: at, text: text)) }
            }
        }
        lines = result.sorted { $0.at < $1.at }.map { Line(at: max(0, $0.at - offset), text: $0.text) }
    }

    func index(at time: Double) -> Int? {
        var lo = 0, hi = lines.count
        while lo < hi {
            let mid = lo + (hi - lo) / 2
            if lines[mid].at <= time { lo = mid + 1 } else { hi = mid }
        }
        return lo > 0 ? lo - 1 : nil
    }
}

extension NowPlaying {
    var lyricKey: String { [sourceKey, trackID, title, artist].joined(separator: "\u{1f}") }
    var volumePlayer: Player? {
        [.spotify, .music, .vlc].first { $0.bundleID == player.bundleID }
    }
}

struct PlaylistEntry: Identifiable {
    let id: Int
    let title: String
    let artist: String
}

struct PlayerTools: View {
    let media: NowPlaying?
    @ObservedObject var controller: MediaController
    @ObservedObject var volume: VolumeController
    @State private var page: Page?
    @State private var entries: [PlaylistEntry]?
    @State private var level: Double?
    @State private var pending: UUID?
    @State private var lyricError = false
    enum Page { case lyrics, playlist, mixer }

    var body: some View {
        VStack(spacing: 9) {
            HStack(spacing: 9) {
                IconButton(symbol: volume.speakerSymbol, size: 24, help: volume.isMuted ? "Unmute" : "Mute") {
                    volume.toggleMute(showHUD: false)
                }.disabled(!volume.isControlSupported)
                VolumeSlider(volume: volume, compact: true).frame(maxWidth: .infinity)
                Menu {
                    ForEach(volume.outputDevices) { device in
                        Button { volume.selectOutputDevice(device.id) } label: {
                            Label(device.name, systemImage: device.isDefault ? "checkmark" : device.symbol)
                        }
                    }
                    if volume.outputDevices.isEmpty { Text("No outputs available") }
                } label: {
                    Image(systemName: "airplayaudio").font(.system(size: 14)).frame(width: 24, height: 24)
                }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                .help("Audio output · \(volume.deviceName)").accessibilityLabel("Choose audio output")
                if let media {
                    if media.volumePlayer != nil { tool(.mixer, "slider.horizontal.3", "Player volume") }
                    if media.player.bundleID == NowPlaying.Player.music.bundleID {
                        tool(.playlist, "list.bullet", "Next in Apple Music playlist")
                    }
                    tool(.lyrics, "quote.bubble", "Synced lyrics from an LRC file")
                }
            }
            if let media, let page {
                Group {
                    switch page {
                    case .lyrics: lyrics(media)
                    case .playlist: playlist
                    case .mixer: mixer(media)
                    }
                }.transition(.workspaceReveal)
            }
        }
        .animation(Motion.quick, value: page)
        .onChange(of: media?.lyricKey) { _ in
            if page == .lyrics, media != nil { lyricError = false }
            else { page = nil }
            pending = nil
        }
        .onAppear { volume.refreshAudioDevices() }
    }

    private func tool(_ target: Page, _ symbol: String, _ help: String) -> some View {
        IconButton(symbol: symbol, size: 25, active: page == target, help: help) {
            page = page == target ? nil : target
            let id = UUID()
            pending = id
            if page == .mixer, let player = media?.volumePlayer {
                level = nil
                controller.playerVolume(player) { if pending == id { level = $0 } }
            } else if page == .playlist {
                entries = nil
                controller.playlist { if pending == id { entries = $0 } }
            }
        }
    }

    @ViewBuilder private var playlist: some View {
        if let entries {
            if entries.isEmpty {
                Text("No next tracks available in this playlist.").font(UI.body(12)).foregroundStyle(UI.secondaryText)
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Next in playlist").font(UI.title(12))
                    ForEach(entries) { track in
                        Button { controller.playPlaylistTrack(track.id) } label: {
                            HStack {
                                Image(systemName: "play.fill")
                                Text(track.title)
                                Spacer()
                                Text(track.artist).foregroundStyle(UI.secondaryText)
                            }.font(UI.body(11)).lineLimit(1).contentShape(Rectangle())
                        }.buttonStyle(.plain)
                    }
                }.islandCard(padding: 10)
            }
        } else { ProgressView().controlSize(.small) }
    }

    @ViewBuilder private func mixer(_ media: NowPlaying) -> some View {
        if let player = media.volumePlayer, let level {
            HStack {
                Text(player.name).font(UI.title(11))
                Slider(value: Binding(get: { self.level ?? 0 }, set: { self.level = $0 }), in: 0...1) { editing in
                    if !editing, let value = self.level { controller.setPlayerVolume(value, player: player) }
                }.controlSize(.small).accessibilityLabel("Player volume")
                Text(level, format: .percent.precision(.fractionLength(0))).font(UI.caption(11)).monospacedDigit()
            }.islandCard(padding: 8)
        } else {
            Text("Player volume needs Automation access to this app.").font(UI.body(11)).foregroundStyle(UI.secondaryText)
        }
    }

    @ViewBuilder private func lyrics(_ media: NowPlaying) -> some View {
        if let sheet = controller.lyrics[media.lyricKey] {
            HStack {
                TimelineView(.animation(minimumInterval: 0.2, paused: !media.isPlaying)) { _ in
                    let index = sheet.index(at: media.liveElapsed) ?? -1
                    VStack(alignment: .leading, spacing: 5) {
                        ForEach(max(0, index - 1)..<min(sheet.lines.count, index + 2), id: \.self) { i in
                            Button { controller.seek(to: sheet.lines[i].at) } label: {
                                Text(verbatim: sheet.lines[i].text).lineLimit(2)
                                    .font(i == index ? UI.title(14) : UI.body(12))
                                    .foregroundStyle(i == index ? UI.primaryText : UI.secondaryText)
                            }.buttonStyle(.plain)
                        }
                    }.animation(Motion.quick, value: index)
                }
                Spacer()
                IconButton(symbol: "xmark", size: 20, help: "Remove lyrics") {
                    controller.lyrics.removeValue(forKey: media.lyricKey)
                }
            }.islandCard(padding: 9)
        } else {
            HStack {
                Text(lyricError ? "Choose a timed UTF-8 LRC file under 1 MB." : "Sync a local LRC file to this track.")
                    .font(UI.body(11)).foregroundStyle(UI.secondaryText)
                Spacer()
                PillButton(title: "Choose…", small: true) {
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
                                lyricError = false
                            } else { lyricError = true }
                            IslandState.shared?.openShade(tab: .music)
                        }
                    }
                }
            }
        }
    }
}
