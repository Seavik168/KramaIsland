import AppKit
import AVFoundation
import CoreAudio
import Foundation
import Speech

// MARK: - Subtitle & Lyrics Models

enum SubtitleMode: String, CaseIterable, Identifiable, Equatable {
    case auto
    case lyrics
    case liveSpeech

    var id: String { rawValue }

    var title: String {
        switch self {
        case .auto: return "Auto"
        case .lyrics: return "Lyrics"
        case .liveSpeech: return "Live Subtitles"
        }
    }

    var symbol: String {
        switch self {
        case .auto: return "sparkles"
        case .lyrics: return "music.note.list"
        case .liveSpeech: return "captions.bubble"
        }
    }
}

enum SubtitleSource: Equatable {
    case localLRC
    case syncedLyrics
    case plainLyrics
    case liveAudioCaptions
    case demo

    var badge: String {
        switch self {
        case .localLRC: return "Local LRC"
        case .syncedLyrics: return "Synced Lyrics"
        case .plainLyrics: return "Lyrics"
        case .liveAudioCaptions: return "Live Subtitles"
        case .demo: return "Synced Lyrics"
        }
    }
}

enum SubtitleState: Equatable {
    case idle
    case loading(String)
    case synced(LyricSheet, source: SubtitleSource)
    case plain([String], source: SubtitleSource)
    case liveCaptions(previous: String, current: String, status: String?, history: [String])
    case unavailable(reason: String, canStartLiveCaptions: Bool, privacyPane: String?, permissionTitle: String?)
}

// MARK: - Media Query Cleaning & Video Heuristic

enum MediaQueryCleaner {
    private static let bracketPatterns: [String] = [
        #"\s*[\(\[](?:official\s+)?(?:music\s+)?(?:video|audio|lyric(?:s)?(?:\s+video)?|visualizer|hd|4k|8k|remaster(?:ed)?(?:\s+\d{4})?|explicit|clean|live|mv|m/v|full\s+song|hq|sped\s+up|slowed(?:\s*\+\s*reverb)?)[\)\]]"#,
        #"\s*[-–—|]\s*youtube\s*$"#,
        #"\s*[-–—|]\s*spotify\s*$"#,
    ]

    private static let videoBundleKeywords: [String] = [
        "vlc", "iina", "quicktime", "infuse", "movist", "elmedia", "tv", "plex", "mpv",
    ]

    private static let videoPlatforms: Set<String> = [
        "VLC", "Netflix", "Disney+", "Prime Video", "Twitch", "Vimeo", "Bilibili",
        "TikTok", "Kick", "Dailymotion", "Plex", "Podcasts", "QuickTime Player", "TV",
    ]

    private static let nonSongTitleHints: [String] = [
        "tutorial", "podcast", "episode", "ep.", "ep ", "vlog", "lecture", "keynote",
        "interview", "trailer", "gameplay", "highlights", "documentary", "course",
        "explained", "how to", "review", "unboxing", "livestream", "live stream",
        "full movie", "conference", "webinar", "talk ", "panel ", "news",
    ]

    /// Strips YouTube / streaming clutter (`(Official Video)`, `[Lyrics]`, `- Topic`, etc.)
    /// and splits `"Artist - Track"` titles when the player did not provide a separate artist.
    static func clean(title rawTitle: String, artist rawArtist: String) -> (track: String, artist: String) {
        var track = rawTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        var artist = rawArtist.trimmingCharacters(in: .whitespacesAndNewlines)

        for pattern in bracketPatterns {
            if let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) {
                let range = NSRange(track.startIndex..<track.endIndex, in: track)
                track = regex.stringByReplacingMatches(in: track, options: [], range: range, withTemplate: "")
            }
        }

        // Remove trailing "| Channel Name" noise when present
        if let pipe = track.range(of: " | ") {
            track = String(track[..<pipe.lowerBound])
        }

        // Clean YouTube auto-generated artist channel suffixes
        for suffix in [" - Topic", " – Topic", " VEVO", "VEVO", " Official"] {
            if artist.lowercased().hasSuffix(suffix.lowercased()), artist.count > suffix.count + 1 {
                artist = String(artist.dropLast(suffix.count))
            }
        }

        track = track.trimmingCharacters(in: .whitespacesAndNewlines)
        artist = artist.trimmingCharacters(in: .whitespacesAndNewlines)

        // When browser / YouTube passes "Artist - Track" in title with empty or generic artist
        let splitSeparators = [" - ", " – ", " — "]
        if artist.isEmpty || artist.lowercased() == "youtube" {
            for sep in splitSeparators {
                if let range = track.range(of: sep) {
                    let left = String(track[..<range.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
                    let right = String(track[range.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
                    if !left.isEmpty && !right.isEmpty {
                        artist = left
                        track = right
                        break
                    }
                }
            }
        }

        // Strip enclosing quotes around track title
        if track.count >= 2,
           (track.hasPrefix("\"") && track.hasSuffix("\"")) ||
           (track.hasPrefix("“") && track.hasSuffix("”")) {
            track = String(track.dropFirst().dropLast()).trimmingCharacters(in: .whitespacesAndNewlines)
        }

        return (track, artist)
    }

    /// Infers whether the currently playing stream is primarily spoken video content (where live
    /// on-device audio captions should activate directly) vs music (where synced lyrics come first).
    static func isLikelyVideo(_ media: NowPlaying) -> Bool {
        if videoPlatforms.contains(media.platformName) { return true }
        let bundle = media.player.bundleID.lowercased()
        if videoBundleKeywords.contains(where: { bundle.contains($0) }) { return true }

        // Dedicated music apps are never classified as video
        if [.music, .spotify].contains(media.player.kind) { return false }
        if ["YouTube Music", "Spotify Web", "Apple Music", "SoundCloud", "TIDAL", "Deezer"].contains(media.platformName) {
            return false
        }

        // Long browser/YouTube streams (> 9 min) or clearly spoken-video titles default to live subtitles
        if media.duration > 540 { return true }
        let lowerTitle = media.title.lowercased()
        if nonSongTitleHints.contains(where: { lowerTitle.contains($0) }) { return true }
        return false
    }
}

// MARK: - Rolling Live Subtitle Line Buffer

/// Segments a continuous speech-to-text stream into balanced subtitle lines suitable for the
/// compact 3-line Dynamic Island focus stage and the expanded scrollable transcript view.
struct SubtitleLineBuffer: Equatable {
    private(set) var committed: [String] = []
    private(set) var active: [String] = []
    let maxLineChars: Int
    let maxHistory: Int

    init(maxLineChars: Int = 44, maxHistory: Int = 80) {
        self.maxLineChars = max(20, maxLineChars)
        self.maxHistory = max(10, maxHistory)
    }

    var allLines: [String] { committed + active }

    var current: String { allLines.last ?? "" }

    var previous: String {
        let lines = allLines
        guard lines.count >= 2 else { return "" }
        return lines[lines.count - 2]
    }

    mutating func updateActive(transcript: String) {
        active = Self.segment(transcript, maxChars: maxLineChars)
    }

    mutating func commitActive() {
        guard !active.isEmpty else { return }
        committed.append(contentsOf: active)
        if committed.count > maxHistory {
            committed.removeFirst(committed.count - maxHistory)
        }
        active = []
    }

    mutating func reset() {
        committed = []
        active = []
    }

    static func segment(_ raw: String, maxChars: Int = 44) -> [String] {
        let normalized = raw
            .replacingOccurrences(of: "\n", with: " ")
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalized.isEmpty else { return [] }

        var result: [String] = []
        var line = ""

        for wordSub in normalized.split(separator: " ") {
            let word = String(wordSub)
            if line.isEmpty {
                line = word
            } else if line.count + 1 + word.count <= maxChars {
                line += " " + word
            } else {
                result.append(line)
                line = word
            }

            // Prefer ending a subtitle cue cleanly at sentence punctuation once reasonably filled
            if let last = word.last, ".!?。！？".contains(last), line.count >= max(16, maxChars / 2) {
                result.append(line)
                line = ""
            }
        }
        if !line.isEmpty { result.append(line) }
        return result
    }
}

// MARK: - CoreAudio System Playback Tap for Live Video Subtitles

@available(macOS 14.2, *)
private final class SystemAudioCaptionTap {
    private var tap = AudioObjectID(kAudioObjectUnknown)
    private var aggregate = AudioObjectID(kAudioObjectUnknown)
    private var io: AudioDeviceIOProcID?
    private let audioQueue = DispatchQueue(label: "KramaIsland.subtitles.audio", qos: .userInitiated)
    private let handlerLock = NSLock()
    private var onBuffer: ((AVAudioPCMBuffer) -> Void)?

    func setBufferHandler(_ handler: ((AVAudioPCMBuffer) -> Void)?) {
        handlerLock.lock()
        onBuffer = handler
        handlerLock.unlock()
    }

    func start() -> Bool {
        let description = CATapDescription(monoGlobalTapButExcludeProcesses: [])
        description.name = "KramaIsland live subtitles"
        description.isPrivate = true
        description.muteBehavior = .unmuted
        guard AudioHardwareCreateProcessTap(description, &tap) == noErr else { return false }

        var started = false
        defer { if !started { stop() } }

        var property = AudioObjectPropertyAddress(
            mSelector: kAudioTapPropertyFormat,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var asbd = AudioStreamBasicDescription()
        var size = UInt32(MemoryLayout.size(ofValue: asbd))
        guard AudioObjectGetPropertyData(tap, &property, 0, nil, &size, &asbd) == noErr,
              asbd.mFormatID == kAudioFormatLinearPCM,
              asbd.mFormatFlags & kAudioFormatFlagIsFloat != 0,
              asbd.mBitsPerChannel == 32,
              asbd.mSampleRate > 0,
              let pcmFormat = AVAudioFormat(
                commonFormat: .pcmFormatFloat32,
                sampleRate: asbd.mSampleRate,
                channels: 1,
                interleaved: false
              )
        else { return false }

        let descriptor: [String: Any] = [
            kAudioAggregateDeviceNameKey: description.name,
            kAudioAggregateDeviceUIDKey: "com.kramaisland.subtitles." + UUID().uuidString,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceTapListKey: [[
                kAudioSubTapUIDKey: description.uuid.uuidString,
                kAudioSubTapDriftCompensationKey: true,
            ] as [String: Any]],
        ]
        guard AudioHardwareCreateAggregateDevice(descriptor as CFDictionary, &aggregate) == noErr else { return false }

        let result = AudioDeviceCreateIOProcIDWithBlock(&io, aggregate, audioQueue) { [weak self] _, input, _, _, _ in
            guard let self, input.pointee.mNumberBuffers > 0 else { return }
            let buf = input.pointee.mBuffers
            guard let rawPtr = buf.mData, buf.mNumberChannels == 1 else { return }
            let frameCount = Int(buf.mDataByteSize) / MemoryLayout<Float>.size
            guard frameCount > 0 else { return }

            self.handlerLock.lock()
            let callback = self.onBuffer
            self.handlerLock.unlock()
            guard let callback else { return }

            guard let pcm = AVAudioPCMBuffer(pcmFormat: pcmFormat, frameCapacity: AVAudioFrameCount(frameCount)),
                  let dst = pcm.floatChannelData?[0] else { return }
            memcpy(dst, rawPtr, frameCount * MemoryLayout<Float>.size)
            pcm.frameLength = AVAudioFrameCount(frameCount)
            callback(pcm)
        }
        guard result == noErr, let io, AudioDeviceStart(aggregate, io) == noErr else { return false }
        started = true
        return true
    }

    func stop() {
        setBufferHandler(nil)
        if let io {
            AudioDeviceStop(aggregate, io)
            AudioDeviceDestroyIOProcID(aggregate, io)
            self.io = nil
        }
        if aggregate != kAudioObjectUnknown {
            AudioHardwareDestroyAggregateDevice(aggregate)
            aggregate = kAudioObjectUnknown
        }
        if tap != kAudioObjectUnknown {
            AudioHardwareDestroyProcessTap(tap)
            tap = kAudioObjectUnknown
        }
    }
}

// MARK: - LRCLIB API Response

private struct LRCLIBRecord: Decodable {
    let trackName: String?
    let artistName: String?
    let duration: Double?
    let syncedLyrics: String?
    let plainLyrics: String?
}

// MARK: - Media Subtitle & Synced Lyrics Engine

final class MediaSubtitleEngine: ObservableObject {
    @Published private(set) var state: SubtitleState = .idle
    @Published var mode: SubtitleMode = .auto
    @Published var localeIdentifier: String = ""

    private enum CachedLyrics {
        case synced(LyricSheet)
        case plain([String])
        case miss
    }

    private var cache: [String: CachedLyrics] = [:]
    private var activeTrackKey: String?
    private var fetchTask: Task<Void, Never>?
    private var rolloverTask: Task<Void, Never>?
    private var sessionToken = UUID()
    private var isActivated = false

    // On-device live speech caption state
    private var lineBuffer = SubtitleLineBuffer()
    private var stopTap: (() -> Void)?
    private var setTapHandler: ((((AVAudioPCMBuffer) -> Void)?) -> Void)?
    private var recognizer: SFSpeechRecognizer?
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?
    private var sleepObserver: Any?

    init() {
        sleepObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.willSleepNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.stopLiveCaptionsOnly() }
        }
    }

    deinit {
        if let sleepObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(sleepObserver)
        }
    }

    /// Supported on-device speech recognition locales for live video captions.
    static func supportedOnDeviceLocales() -> [Locale] {
        let supported = SFSpeechRecognizer.supportedLocales().filter { locale in
            guard let rec = SFSpeechRecognizer(locale: locale) else { return false }
            return rec.supportsOnDeviceRecognition
        }
        let currentID = Locale.current.identifier.lowercased()
        return supported.sorted { a, b in
            let aCurrent = a.identifier.lowercased() == currentID
            let bCurrent = b.identifier.lowercased() == currentID
            if aCurrent != bCurrent { return aCurrent }
            let aEn = a.identifier.lowercased().hasPrefix("en")
            let bEn = b.identifier.lowercased().hasPrefix("en")
            if aEn != bEn { return aEn }
            let nameA = Locale.current.localizedString(forIdentifier: a.identifier) ?? a.identifier
            let nameB = Locale.current.localizedString(forIdentifier: b.identifier) ?? b.identifier
            return nameA.localizedCaseInsensitiveCompare(nameB) == .orderedAscending
        }
    }

    var activeLocale: Locale {
        if !localeIdentifier.isEmpty {
            let chosen = Locale(identifier: localeIdentifier)
            if SFSpeechRecognizer(locale: chosen)?.supportsOnDeviceRecognition == true {
                return chosen
            }
        }
        if SFSpeechRecognizer(locale: .current)?.supportsOnDeviceRecognition == true {
            return .current
        }
        return Locale(identifier: "en-US")
    }

    /// Activates or updates subtitles for the current playing media when the `L` panel is open.
    func sync(media: NowPlaying?, controller: MediaController, isOpen: Bool) {
        guard isOpen, let media else {
            deactivate()
            return
        }

        // Local imported LRC file always wins in Auto and Lyrics modes
        if mode != .liveSpeech, let local = controller.lyrics[media.lyricKey], !local.lines.isEmpty {
            stopLiveCaptionsOnly()
            fetchTask?.cancel()
            activeTrackKey = media.lyricKey
            isActivated = true
            state = .synced(local, source: .localLRC)
            return
        }

        let trackChanged = (activeTrackKey != media.lyricKey) || !isActivated
        guard trackChanged else { return }

        activeTrackKey = media.lyricKey
        isActivated = true
        resolve(media: media, controller: controller)
    }

    func setMode(_ newMode: SubtitleMode, media: NowPlaying?, controller: MediaController, isOpen: Bool) {
        guard mode != newMode else { return }
        mode = newMode
        guard isOpen, let media else { return }
        activeTrackKey = media.lyricKey
        isActivated = true
        resolve(media: media, controller: controller)
    }

    func setLocale(_ identifier: String, media: NowPlaying?, controller: MediaController, isOpen: Bool) {
        localeIdentifier = identifier
        if isOpen, let media, case .liveCaptions = state {
            startLiveCaptions(for: media)
        } else if isOpen, let media, mode == .liveSpeech {
            startLiveCaptions(for: media)
        }
    }

    func retry(media: NowPlaying?, controller: MediaController) {
        guard let media else { return }
        cache.removeValue(forKey: Self.cacheKey(for: media))
        activeTrackKey = media.lyricKey
        isActivated = true
        resolve(media: media, controller: controller)
    }

    func startLiveCaptionsNow(for media: NowPlaying?) {
        guard let media else { return }
        mode = .liveSpeech
        activeTrackKey = media.lyricKey
        isActivated = true
        startLiveCaptions(for: media)
    }

    func deactivate() {
        isActivated = false
        activeTrackKey = nil
        fetchTask?.cancel()
        fetchTask = nil
        stopLiveCaptionsOnly()
        state = .idle
    }

    func clearCache() {
        cache.removeAll()
    }

    // MARK: - Resolution Pipeline

    private func resolve(media: NowPlaying, controller: MediaController) {
        fetchTask?.cancel()
        stopLiveCaptionsOnly()

        if ProcessInfo.processInfo.environment["KRAMAISLAND_DEMO"] == "1" {
            state = .synced(Self.demoLyricSheet(for: media), source: .demo)
            return
        }

        if mode != .liveSpeech, let local = controller.lyrics[media.lyricKey], !local.lines.isEmpty {
            state = .synced(local, source: .localLRC)
            return
        }

        if mode == .liveSpeech {
            startLiveCaptions(for: media)
            return
        }

        if mode == .auto, MediaQueryCleaner.isLikelyVideo(media) {
            startLiveCaptions(for: media)
            return
        }

        let key = Self.cacheKey(for: media)
        if let hit = cache[key] {
            applyCachedLyrics(hit, for: media)
            return
        }

        let cleaned = MediaQueryCleaner.clean(title: media.title, artist: media.artist)
        guard !cleaned.track.isEmpty else {
            if mode == .auto {
                startLiveCaptions(for: media)
            } else {
                state = .unavailable(reason: "No track title available to look up lyrics.", canStartLiveCaptions: true, privacyPane: nil, permissionTitle: nil)
            }
            return
        }

        let token = UUID()
        sessionToken = token
        state = .loading("Finding synced lyrics…")

        fetchTask = Task { @MainActor [weak self] in
            let lookup = await Self.fetchLRCLIB(
                track: cleaned.track,
                artist: cleaned.artist,
                album: media.album,
                duration: media.duration
            )
            guard let self, !Task.isCancelled, self.sessionToken == token, self.isActivated else { return }
            self.cache[key] = lookup
            self.applyCachedLyrics(lookup, for: media)
        }
    }

    private func applyCachedLyrics(_ cached: CachedLyrics, for media: NowPlaying) {
        switch cached {
        case .synced(let sheet):
            state = .synced(sheet, source: .syncedLyrics)
        case .plain(let lines):
            state = .plain(lines, source: .plainLyrics)
        case .miss:
            if mode == .auto {
                startLiveCaptions(for: media)
            } else {
                state = .unavailable(
                    reason: "No synced lyrics found for \"\(media.title)\".",
                    canStartLiveCaptions: true,
                    privacyPane: nil,
                    permissionTitle: nil
                )
            }
        }
    }

    // MARK: - LRCLIB Synced Lyrics Lookup

    private static func cacheKey(for media: NowPlaying) -> String {
        let cleaned = MediaQueryCleaner.clean(title: media.title, artist: media.artist)
        return "\(cleaned.artist.lowercased())|\(cleaned.track.lowercased())|\(Int(media.duration.rounded()))"
    }

    private static func fetchLRCLIB(
        track: String,
        artist: String,
        album: String,
        duration: TimeInterval
    ) async -> CachedLyrics {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 5
        config.timeoutIntervalForResource = 7
        config.httpAdditionalHeaders = ["User-Agent": "KramaIsland/\(Updater.currentVersion) (https://github.com/Seavik168/KramaIsland)"]
        let session = URLSession(configuration: config)
        defer { session.finishTasksAndInvalidate() }

        // 1. Exact track lookup when artist is known
        if !artist.isEmpty, var comps = URLComponents(string: "https://lrclib.net/api/get") {
            var items: [URLQueryItem] = [
                URLQueryItem(name: "track_name", value: track),
                URLQueryItem(name: "artist_name", value: artist),
            ]
            if !album.isEmpty { items.append(URLQueryItem(name: "album_name", value: album)) }
            if duration > 15 { items.append(URLQueryItem(name: "duration", value: String(Int(duration.rounded())))) }
            comps.queryItems = items
            if let url = comps.url, let (data, response) = try? await session.data(from: url),
               (response as? HTTPURLResponse)?.statusCode == 200,
               let record = try? JSONDecoder().decode(LRCLIBRecord.self, from: data) {
                if let parsed = decodeRecord(record) { return parsed }
            }
        }

        // 2. Fallback search lookup (handles remixes, YouTube titles, missing album/duration)
        if var comps = URLComponents(string: "https://lrclib.net/api/search") {
            let query = [artist, track].filter { !$0.isEmpty }.joined(separator: " ")
            comps.queryItems = [URLQueryItem(name: "q", value: query)]
            if let url = comps.url, let (data, response) = try? await session.data(from: url),
               (response as? HTTPURLResponse)?.statusCode == 200,
               let records = try? JSONDecoder().decode([LRCLIBRecord].self, from: data),
               !records.isEmpty {
                let best = pickBestRecord(from: records, targetTrack: track, targetArtist: artist, duration: duration)
                if let best, let parsed = decodeRecord(best) { return parsed }
            }
        }

        return .miss
    }

    private static func pickBestRecord(
        from records: [LRCLIBRecord],
        targetTrack: String,
        targetArtist: String,
        duration: TimeInterval
    ) -> LRCLIBRecord? {
        let lowerTrack = targetTrack.lowercased()
        let lowerArtist = targetArtist.lowercased()

        func score(_ rec: LRCLIBRecord) -> Double {
            var s = 0.0
            if let synced = rec.syncedLyrics, !synced.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                s += 100
            } else if let plain = rec.plainLyrics, !plain.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                s += 30
            } else {
                return -1000
            }
            if let name = rec.trackName?.lowercased() {
                if name == lowerTrack { s += 40 }
                else if name.contains(lowerTrack) || lowerTrack.contains(name) { s += 20 }
            }
            if !lowerArtist.isEmpty, let a = rec.artistName?.lowercased() {
                if a == lowerArtist { s += 35 }
                else if a.contains(lowerArtist) || lowerArtist.contains(a) { s += 18 }
            }
            if duration > 15, let d = rec.duration, d > 0 {
                let diff = abs(d - duration)
                if diff <= 3 { s += 30 }
                else if diff <= 10 { s += 15 }
                else if diff > 35 { s -= 30 }
            }
            return s
        }

        return records.max(by: { score($0) < score($1) }).flatMap { score($0) > 0 ? $0 : nil }
    }

    private static func decodeRecord(_ record: LRCLIBRecord) -> CachedLyrics? {
        if let synced = record.syncedLyrics, !synced.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let sheet = LyricSheet(synced)
            if !sheet.lines.isEmpty { return .synced(sheet) }
        }
        if let plain = record.plainLyrics {
            let lines = plain
                .split(whereSeparator: \.isNewline)
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
            if !lines.isEmpty { return .plain(lines) }
        }
        return nil
    }

    // MARK: - Live On-Device System Audio Subtitles

    private func startLiveCaptions(for media: NowPlaying) {
        stopLiveCaptionsOnly()
        lineBuffer.reset()

        guard #available(macOS 14.2, *) else {
            state = .unavailable(
                reason: "Live video subtitles require macOS 14.2 or later.",
                canStartLiveCaptions: false,
                privacyPane: nil,
                permissionTitle: nil
            )
            return
        }

        let locale = activeLocale
        guard let speech = SFSpeechRecognizer(locale: locale), speech.supportsOnDeviceRecognition, speech.isAvailable else {
            state = .unavailable(
                reason: "On-device speech recognition isn’t installed for \(Locale.current.localizedString(forIdentifier: locale.identifier) ?? locale.identifier).",
                canStartLiveCaptions: false,
                privacyPane: PrivacyPane.speechRecognition,
                permissionTitle: "Speech Settings…"
            )
            return
        }

        let token = UUID()
        sessionToken = token
        state = .liveCaptions(previous: "", current: "", status: "Starting live subtitles…", history: [])

        Task { @MainActor [weak self] in
            let auth: SFSpeechRecognizerAuthorizationStatus
            if SFSpeechRecognizer.authorizationStatus() == .authorized {
                auth = .authorized
            } else {
                auth = await withCheckedContinuation { continuation in
                    SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0) }
                }
            }
            guard let self, self.sessionToken == token, self.isActivated else { return }
            guard auth == .authorized else {
                self.state = .unavailable(
                    reason: "Allow Speech Recognition to caption videos on-device.",
                    canStartLiveCaptions: false,
                    privacyPane: PrivacyPane.speechRecognition,
                    permissionTitle: "Allow Speech"
                )
                return
            }

            let tap = SystemAudioCaptionTap()
            let started = await Task.detached(priority: .userInitiated) {
                tap.start()
            }.value
            guard self.sessionToken == token, self.isActivated else {
                tap.stop()
                return
            }
            guard started else {
                tap.stop()
                self.state = .unavailable(
                    reason: "Allow System Audio Recording in Privacy Settings to caption playing audio.",
                    canStartLiveCaptions: false,
                    privacyPane: PrivacyPane.audioCapture,
                    permissionTitle: "Allow System Audio"
                )
                return
            }
            self.stopTap = { tap.stop() }
            self.setTapHandler = { tap.setBufferHandler($0) }
            self.recognizer = speech
            self.beginRecognitionSegment(speech: speech, token: token)
        }
    }

    private func beginRecognitionSegment(speech: SFSpeechRecognizer, token: UUID) {
        guard sessionToken == token, isActivated else { return }
        rolloverTask?.cancel()
        recognitionTask?.cancel()
        recognitionRequest?.endAudio()

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.requiresOnDeviceRecognition = true
        request.shouldReportPartialResults = true
        request.addsPunctuation = true
        recognitionRequest = request

        setTapHandler? { buffer in
            request.append(buffer)
        }

        if lineBuffer.current.isEmpty {
            state = .liveCaptions(
                previous: lineBuffer.previous,
                current: "",
                status: "Listening to playback audio…",
                history: lineBuffer.allLines
            )
        }

        recognitionTask = speech.recognitionTask(with: request) { [weak self] result, error in
            let text = result?.bestTranscription.formattedString
            let isFinal = result?.isFinal == true
            Task { @MainActor in
                guard let self, self.sessionToken == token, self.isActivated else { return }
                if let text, !text.isEmpty {
                    self.lineBuffer.updateActive(transcript: text)
                    self.state = .liveCaptions(
                        previous: self.lineBuffer.previous,
                        current: self.lineBuffer.current,
                        status: nil,
                        history: self.lineBuffer.allLines
                    )
                }
                if isFinal || error != nil {
                    self.lineBuffer.commitActive()
                    try? await Task.sleep(nanoseconds: 250_000_000)
                    guard self.sessionToken == token, self.isActivated else { return }
                    self.beginRecognitionSegment(speech: speech, token: token)
                }
            }
        }

        // Apple's on-device recognizer caps single segments around ~60s; seamlessly rotate at 50s.
        rolloverTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 50_000_000_000)
            guard let self, !Task.isCancelled, self.sessionToken == token, self.isActivated else { return }
            self.lineBuffer.commitActive()
            self.beginRecognitionSegment(speech: speech, token: token)
        }
    }

    private func stopLiveCaptionsOnly() {
        sessionToken = UUID()
        rolloverTask?.cancel()
        rolloverTask = nil
        setTapHandler?(nil)
        setTapHandler = nil
        stopTap?()
        stopTap = nil
        recognitionRequest?.endAudio()
        recognitionRequest = nil
        recognitionTask?.cancel()
        recognitionTask = nil
        recognizer = nil
    }

    // MARK: - Demo Synced Lyrics

    static func demoLyricSheet(for media: NowPlaying) -> LyricSheet {
        let base = max(0, media.elapsed - 12)
        func stamp(_ offset: TimeInterval) -> String {
            let t = max(0, base + offset)
            let m = Int(t) / 60
            let s = t - Double(m * 60)
            return String(format: "[%02d:%05.2f]", m, s)
        }
        let raw = [
            "\(stamp(0)) Waiting in a car, waiting for a ride in the dark",
            "\(stamp(6)) The night city grows, look at the horizon glow",
            "\(stamp(11)) Waiting in a car, waiting for the right time",
            "\(stamp(17)) Waiting in a car, waiting for the night sky",
            "\(stamp(23)) Looking at the skyline glow across the midnight city",
            "\(stamp(29)) Driving through the neon haze into the open street",
        ].joined(separator: "\n")
        return LyricSheet(raw)
    }
}
