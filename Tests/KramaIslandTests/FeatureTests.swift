import AVFoundation
import PDFKit
import XCTest
@testable import KramaIsland

final class FeatureTests: XCTestCase {
    @MainActor
    func testActivityChartDaySelection() {
        for index in 0..<7 {
            XCTAssertEqual(AgentWeekChart.day(at: CGFloat(index * 24 + 12), width: 168), index)
        }
        XCTAssertEqual(AgentWeekChart.day(at: 0, width: 168), 0)
        XCTAssertEqual(AgentWeekChart.day(at: 168, width: 168), 6)
        XCTAssertNil(AgentWeekChart.day(at: 0, width: 0))
        XCTAssertNil(AgentWeekChart.day(at: -1, width: 168))
        XCTAssertNil(AgentWeekChart.day(at: 170, width: 168))
    }

    func testShelfCopiesAndArchivesWithoutOverwriting() async throws {
        let tmp = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        let root = tmp.appending(path: "Pocket", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        let file = tmp.appending(path: "Test file #1.txt")
        try Data("first".utf8).write(to: file)
        let first = try await ShelfAction.keep.perform(file, in: root)
        try Data("second".utf8).write(to: file)
        let second = try await ShelfAction.keep.perform(file, in: root)
        XCTAssertEqual(try String(contentsOf: first), "first")
        XCTAssertEqual(try String(contentsOf: second), "second")
        XCTAssertNotEqual(first, second)
        let zip = try await ShelfAction.zip.perform(file, in: root)
        XCTAssertEqual(try Data(contentsOf: zip).prefix(2), Data("PK".utf8))
        do { _ = try await ShelfAction.keep.perform(tmp, in: root); XCTFail("Recursive copy") }
        catch ShelfAction.Failure.recursive {}
        do { _ = try await ShelfAction.mp4.perform(file, in: root); XCTFail("Wrong type") }
        catch ShelfAction.Failure.unsupported {}
        XCTAssertEqual(try String(contentsOf: file), "second")
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: root.path).count, 3)
    }

    func testImageAndDocumentConversions() async throws {
        let tmp = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        let file = tmp.appending(path: "sample.png")
        let context = try XCTUnwrap(CGContext(data: nil, width: 128, height: 128, bitsPerComponent: 8,
            bytesPerRow: 512, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(red: 0.5, green: 0.8, blue: 0.2, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 128, height: 128))
        let png = try XCTUnwrap(NSBitmapImageRep(cgImage: XCTUnwrap(context.makeImage())).representation(using: .png, properties: [:]))
        try png.write(to: file)
        for format in [ShelfAction.png, .jpeg, .heic] {
            let output = try await format.perform(file, in: tmp)
            XCTAssertEqual(NSBitmapImageRep(data: try Data(contentsOf: output))?.pixelsWide, 128)
        }
        let pdf = try await ShelfAction.pdf.perform(file, in: tmp)
        XCTAssertEqual(PDFDocument(url: pdf)?.pageCount, 1)
        XCTAssertEqual(try Data(contentsOf: file), png)
        let rtf = tmp.appending(path: "example.rtf")
        try Data(#"{\rtf1\ansi Hello}"#.utf8).write(to: rtf)
        let txt = try await ShelfAction.text.perform(rtf, in: tmp)
        XCTAssertEqual(try String(contentsOf: txt), "Hello")
    }

    func testAudioBandsRespondToDifferentFrequencies() {
        func levels(for hz: Double) -> SIMD4<Float> {
            let samples = (0..<4800).map { Float(0.12 * sin(2 * .pi * hz * Double($0) / 48000)) }
            var meter = BandMeter(sampleRate: 48000)
            return samples.withUnsafeBufferPointer { meter.measure($0) }
        }
        let bass = levels(for: 70), high = levels(for: 10000)
        XCTAssertGreaterThan(bass.x, bass.w)
        XCTAssertGreaterThan(high.w, high.x)
        XCTAssertEqual(levels(for: 0), .zero)
    }

    func testReviewHookRequiresExplicitChoiceAndCompleteEvent() throws {
        let raw = Data(#"{"hook_event_name":"PermissionRequest","tool_name":"Bash","tool_input":{"command":"echo sample"},"cwd":"/tmp","session_id":"omit"}"#.utf8)
        let request = try XCTUnwrap(AgentRequest(provider: .codex, input: raw))
        XCTAssertEqual(request.command, "echo sample")
        XCTAssertFalse(request.payload.contains("omit"))
        XCTAssertNil(AgentRequest(provider: .claude, input: Data("{}".utf8)))
        XCTAssertNil(AgentRequest(provider: .claude, input: Data(repeating: 0, count: 65537)))
        XCTAssertNil(AgentRequest.output(for: .delegate))
        for decision in [AgentRequest.Result.allowOnce, .deny] {
            let data = try XCTUnwrap(AgentRequest.output(for: decision))
            let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: [String: Any]])
            let output = try XCTUnwrap(object["hookSpecificOutput"])
            XCTAssertEqual(output["hookEventName"] as? String, "PermissionRequest")
            XCTAssertEqual((output["decision"] as? [String: String])?["behavior"], decision == .deny ? "deny" : "allow")
        }
        for provider in IslandAgent.allCases {
            let old = try provider.configuration(executable: "/tmp/app")
            XCTAssertFalse(old.contains("--agent-review"))
            let new = try provider.configuration(executable: "/tmp/app", sessions: true, reviews: true)
            if provider.supportsPermissionReview {
                XCTAssertTrue(new.contains("--agent-review \(provider.rawValue)"))
            } else {
                XCTAssertFalse(new.contains("--agent-review \(provider.rawValue)"))
            }
            XCTAssertTrue(new.contains("--agent-session \(provider.rawValue)"))
        }
    }

    func testHookReaderWaitsForAllChunksAndRejectsOversizedInput() throws {
        let pipe = Pipe()
        let data = Data(repeating: 0x31, count: 200_000)
        DispatchQueue.global().async {
            pipe.fileHandleForWriting.write(data)
            try? pipe.fileHandleForWriting.close()
        }
        XCTAssertEqual(AgentFeed.readEvent(from: pipe.fileHandleForReading, maximum: data.count), data)
        let short = Pipe()
        short.fileHandleForWriting.write(Data("abcd".utf8))
        try short.fileHandleForWriting.close()
        XCTAssertNil(AgentFeed.readEvent(from: short.fileHandleForReading, maximum: 3))
    }

    func testLyricsSortRepeatOffsetAndSeek() {
        let sheet = LyricSheet("[offset:250]\n[00:05.25]Later\n[00:01.25][00:03.25]Earlier\n[03:99]Invalid")
        XCTAssertEqual(sheet.lines.map(\.at), [1, 3, 5])
        XCTAssertNil(sheet.index(at: 0))
        XCTAssertEqual(sheet.index(at: 3), 1)
        XCTAssertEqual(sheet.index(at: 10), 2)
        XCTAssertEqual(sheet.index(at: 1.9), 0)
        XCTAssertNil(LyricSheet("untimed").index(at: 0))
    }

    func testVoiceMatchesNearbyPhrasesAndDoesNotRewind() {
        var reader = ScriptFollower(script: "We begin with apples, pears and ripe peaches.", fraction: 0)
        XCTAssertNil(reader.follow("begin"))
        XCTAssertNil(reader.follow("a different story"))
        XCTAssertEqual(reader.follow("WE begin with apples"), 0.5)
        XCTAssertNil(reader.follow("we begin with apples"))
        XCTAssertNil(reader.follow("we begin"))
        XCTAssertEqual(reader.follow("ripe peaches!"), 1)
        XCTAssertNil(reader.follow("ripe peaches!"))
        var far = ScriptFollower(script: String(repeating: "word ", count: 50) + "too far", fraction: 0)
        XCTAssertNil(far.follow("too far"))
    }

    func testAgentSessionsStayIndependentAndArchiveOnlyWhenDone() throws {
        let a = try XCTUnwrap(AgentFeed.sessionToken(from: Data(#"{"session_id":"first","tool_input":"private"}"#.utf8)))
        let b = try XCTUnwrap(AgentFeed.sessionToken(from: Data(#"{"session_id":"second"}"#.utf8)))
        XCTAssertEqual(a.count, 16)
        XCTAssertEqual(a, AgentFeed.sessionToken(from: Data(#"{"session_id":"first"}"#.utf8)))
        XCTAssertNotEqual(a, b)
        XCTAssertNil(AgentFeed.sessionToken(from: Data("{}".utf8)))
        let feed = AgentFeed()
        feed.receive(.codex, stage: .working, session: a)
        feed.receive(.codex, stage: .finishedTool, session: a)
        feed.receive(.codex, stage: .working, session: b)
        feed.archive(try XCTUnwrap(feed.sessions.first?.id))
        XCTAssertEqual(feed.sessions.count, 2)
        feed.receive(.codex, stage: .stopped, session: a)
        feed.receive(.codex, stage: .stopped, session: a)
        XCTAssertEqual(feed.progress[.codex]?.tools, 1)
        XCTAssertEqual(feed.usage.values.first?.turns, 1)
        XCTAssertEqual(feed.usage.values.first?.tools, 1)
        feed.archive(try XCTUnwrap(feed.sessions.first?.id))
        XCTAssertEqual(feed.sessions.first?.token, b)
        XCTAssertEqual(feed.progress[.codex]?.tools, 0)
        feed.clear()
        XCTAssertTrue(feed.usage.isEmpty && feed.sessions.isEmpty)
    }

    func testAgentEventMetadataSanitizesToolAndProjectOnly() {
        let valid = Data(#"{"session_id":"abc","tool_name":"Bash","tool_input":{"command":"secret token"},"cwd":"/Users/dev/Documents/KramaIsland"}"#.utf8)
        let meta = AgentFeed.eventMetadata(from: valid)
        XCTAssertEqual(meta.tool, "Bash")
        XCTAssertEqual(meta.project, "KramaIsland")

        let bidi = Data("{\"tool_name\":\"Bash\\u202Eevil\",\"cwd\":\"/tmp/safe\u{0007}\"}".utf8)
        let bad = AgentFeed.eventMetadata(from: bidi)
        XCTAssertNil(bad.tool)
        XCTAssertNil(bad.project)

        let empty = AgentFeed.eventMetadata(from: Data("{}".utf8))
        XCTAssertNil(empty.tool)
        XCTAssertNil(empty.project)
    }

    func testAgentHookInstallerMergesHealsAndDisconnectsSafely() throws {
        let fm = FileManager.default
        let home = fm.temporaryDirectory.appending(path: "KramaAgentHookTests.\(UUID())", directoryHint: .isDirectory)
        try fm.createDirectory(at: home, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: home) }

        // Seed realistic existing configs for Codex, Claude Code, and Gemini CLI with third-party hooks & settings.
        let codexDir = home.appending(path: ".codex", directoryHint: .isDirectory)
        let claudeDir = home.appending(path: ".claude", directoryHint: .isDirectory)
        let geminiDir = home.appending(path: ".gemini", directoryHint: .isDirectory)
        try fm.createDirectory(at: codexDir, withIntermediateDirectories: true)
        try fm.createDirectory(at: claudeDir, withIntermediateDirectories: true)
        try fm.createDirectory(at: geminiDir, withIntermediateDirectories: true)

        let codexInitial = """
        {
          "hooks": {
            "UserPromptSubmit": [
              {"hooks": [{"type": "command", "command": "'/Library/NotchNook/agent-hook' codex", "timeout": 10}]}
            ]
          }
        }
        """
        let claudeInitial = """
        {
          "theme": "dark",
          "model": "claude-sonnet-5",
          "hooks": {
            "Stop": [
              {"hooks": [{"type": "command", "command": "/Library/Notchy/agent-hook.sh Stop"}]}
            ]
          }
        }
        """
        let geminiInitial = """
        {
          "security": {"auth": {"selectedType": "oauth-personal"}},
          "mcpServers": {"Neon": {"type": "http"}}
        }
        """
        try Data(codexInitial.utf8).write(to: codexDir.appending(path: "hooks.json"))
        try Data(claudeInitial.utf8).write(to: claudeDir.appending(path: "settings.json"))
        try Data(geminiInitial.utf8).write(to: geminiDir.appending(path: "settings.json"))

        let installer = AgentHookInstaller(homeDirectory: home, fileManager: fm)
        let appV1 = "/Applications/KramaIsland.app/Contents/MacOS/KramaIsland"
        let appV2 = "/Volumes/Apps/KramaIsland.app/Contents/MacOS/KramaIsland"

        for provider in IslandAgent.allCases {
            let before = installer.inspect(provider: provider, executable: appV1, sessions: true, reviews: false)
            XCTAssertEqual(before.status, .detected, provider.rawValue)

            let status = try installer.connect(provider: provider, executable: appV1, sessions: true, reviews: false)
            XCTAssertEqual(status, .connected(reviewsEnabled: false), provider.rawValue)

            // One-time backup created
            let backupURL = installer.configURL(for: provider).appendingPathExtension("kramaisland.bak")
            XCTAssertTrue(fm.fileExists(atPath: backupURL.path), provider.rawValue)

            // Re-inspect with same path -> connected; different path -> needsUpdate
            XCTAssertEqual(installer.inspect(provider: provider, executable: appV1, sessions: true, reviews: false).status,
                           .connected(reviewsEnabled: false))
            XCTAssertEqual(installer.inspect(provider: provider, executable: appV2, sessions: true, reviews: false).status,
                           .needsUpdate)

            // Re-connect with updated path -> heals cleanly without duplicating KramaIsland entries
            _ = try installer.connect(provider: provider, executable: appV2, sessions: true, reviews: false)
            XCTAssertEqual(installer.inspect(provider: provider, executable: appV2, sessions: true, reviews: false).status,
                           .connected(reviewsEnabled: false))
        }

        // Verify third-party hooks and user keys survived merge & path update
        let codexJSON = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: installer.configURL(for: .codex))) as? [String: Any])
        let codexHooks = try XCTUnwrap(codexJSON["hooks"] as? [String: [[String: Any]]])
        let codexPromptGroups = try XCTUnwrap(codexHooks["UserPromptSubmit"])
        XCTAssertEqual(codexPromptGroups.count, 2) // NotchNook + 1 KramaIsland (no duplicate!)

        let claudeJSON = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: installer.configURL(for: .claude))) as? [String: Any])
        XCTAssertEqual(claudeJSON["theme"] as? String, "dark")
        XCTAssertEqual(claudeJSON["model"] as? String, "claude-sonnet-5")

        let geminiJSON = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: installer.configURL(for: .gemini))) as? [String: Any])
        XCTAssertNotNil(geminiJSON["mcpServers"])
        let geminiHooks = try XCTUnwrap(geminiJSON["hooks"] as? [String: Any])
        XCTAssertNotNil(geminiHooks["BeforeAgent"])
        XCTAssertNotNil(geminiHooks["BeforeTool"])
        XCTAssertNotNil(geminiHooks["AfterTool"])
        XCTAssertNotNil(geminiHooks["AfterAgent"])

        // Disconnect removes ONLY KramaIsland hooks and keeps third-party hooks & user keys intact
        for provider in IslandAgent.allCases {
            try installer.disconnect(provider: provider)
            XCTAssertEqual(installer.inspect(provider: provider, executable: appV2, sessions: true, reviews: false).status,
                           .detected, provider.rawValue)
        }
        let codexAfter = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: installer.configURL(for: .codex))) as? [String: Any])
        let codexAfterGroups = try XCTUnwrap((codexAfter["hooks"] as? [String: [[String: Any]]])?["UserPromptSubmit"])
        XCTAssertEqual(codexAfterGroups.count, 1) // NotchNook preserved

        let geminiAfter = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: installer.configURL(for: .gemini))) as? [String: Any])
        XCTAssertNil(geminiAfter["hooks"]) // Empty hooks key cleaned up
        XCTAssertNotNil(geminiAfter["mcpServers"]) // MCP servers preserved

        // Malformed JSON must never be overwritten
        let broken = Data("{ invalid json".utf8)
        let codexFile = installer.configURL(for: .codex)
        try broken.write(to: codexFile)
        if case .malformedConfig = installer.inspect(provider: .codex, executable: appV2, sessions: true, reviews: false).status {
            // expected
        } else {
            XCTFail("Expected malformedConfig status")
        }
        XCTAssertThrowsError(try installer.connect(provider: .codex, executable: appV2, sessions: true, reviews: false)) { error in
            XCTAssertEqual(error as? AgentHookInstallerError, .malformedConfig(IslandAgent.codex.config))
        }
        XCTAssertEqual(try Data(contentsOf: codexFile), broken)
    }

    func testSettingsPaneSearchMatchesFeaturesAndKeywords() {
        XCTAssertEqual(SettingsPane.matching("").count, SettingsPane.allCases.count)
        XCTAssertTrue(SettingsPane.matching("notification").contains(.notifications))
        XCTAssertTrue(SettingsPane.matching("iphone mirroring").contains(.notifications))
        XCTAssertTrue(SettingsPane.matching("otp").contains(.notifications))
        XCTAssertTrue(SettingsPane.matching("gemini").contains(.agents))
        XCTAssertTrue(SettingsPane.matching("codex hooks").contains(.agents))
        XCTAssertTrue(SettingsPane.matching("pocket").contains(.modules))
        XCTAssertTrue(SettingsPane.matching("terminal").contains(.modules))
        XCTAssertTrue(SettingsPane.matching("spectrum").contains(.modules))
        XCTAssertTrue(SettingsPane.matching("speech").contains(.permissions))
        XCTAssertTrue(SettingsPane.matching("microphone").contains(.permissions))
        XCTAssertTrue(SettingsPane.matching("tiling grid").contains(.general))
        XCTAssertTrue(SettingsPane.matching("liquid glass").contains(.general))
        XCTAssertTrue(SettingsPane.matching("normal theme").contains(.general))
        XCTAssertTrue(SettingsPane.matching("matte black").contains(.general))
        XCTAssertTrue(SettingsPane.matching("nonexistent-xyz").isEmpty)
    }

    func testIslandThemeSyncsWithTranslucentPreference() {
        let settings = AppSettings.shared
        let original = settings.translucentShade
        defer { settings.translucentShade = original }

        XCTAssertEqual(IslandTheme.allCases, [.liquidGlass, .normal])
        XCTAssertEqual(IslandTheme.liquidGlass.title, "Liquid Glass")
        XCTAssertEqual(IslandTheme.normal.title, "Normal")

        settings.islandTheme = .normal
        XCTAssertFalse(settings.translucentShade)
        XCTAssertEqual(settings.islandTheme, .normal)
        XCTAssertFalse(UI.isLiquidGlass)

        settings.islandTheme = .liquidGlass
        XCTAssertTrue(settings.translucentShade)
        XCTAssertEqual(settings.islandTheme, .liquidGlass)
        XCTAssertTrue(UI.isLiquidGlass)

        settings.translucentShade = false
        XCTAssertEqual(settings.islandTheme, .normal)
        settings.translucentShade = true
        XCTAssertEqual(settings.islandTheme, .liquidGlass)
    }

    func testMediaQueryCleanerAndVideoHeuristic() {
        let ytSong = MediaQueryCleaner.clean(title: "Eminem - Houdini (Official Music Video) [4K]", artist: "YouTube")
        XCTAssertEqual(ytSong.artist, "Eminem")
        XCTAssertEqual(ytSong.track, "Houdini")

        let topic = MediaQueryCleaner.clean(title: "Midnight City (Official Audio)", artist: "M83 - Topic")
        XCTAssertEqual(topic.artist, "M83")
        XCTAssertEqual(topic.track, "Midnight City")

        let now = Date()
        let song = NowPlaying(player: .music, title: "Houdini", artist: "Eminem", album: "", isPlaying: true,
                              elapsed: 40, duration: 227, trackID: "1", artworkHint: "", artwork: nil, sampledAt: now)
        XCTAssertFalse(MediaQueryCleaner.isLikelyVideo(song))

        let vlcMovie = NowPlaying(player: .vlc, title: "Inception.mkv", artist: "", album: "", isPlaying: true,
                                  elapsed: 120, duration: 7200, trackID: "2", artworkHint: "", artwork: nil, sampledAt: now)
        XCTAssertTrue(MediaQueryCleaner.isLikelyVideo(vlcMovie))

        var ytTalk = NowPlaying(player: .chrome, title: "SwiftUI Liquid Glass Tutorial Explained", artist: "Apple Dev",
                                album: "", isPlaying: true, elapsed: 90, duration: 1400, trackID: "3",
                                artworkHint: "", artwork: nil, sampledAt: now)
        ytTalk.sourceHost = "youtube.com"
        XCTAssertTrue(MediaQueryCleaner.isLikelyVideo(ytTalk))
    }

    func testSubtitleLineBufferSegmentsAndCommitsHistory() {
        var buffer = SubtitleLineBuffer(maxLineChars: 44, maxHistory: 10)
        buffer.updateActive(transcript: "Welcome to KramaIsland. Today we are showing live subtitles for videos and synced lyrics for music.")
        XCTAssertFalse(buffer.current.isEmpty)
        XCTAssertFalse(buffer.previous.isEmpty)
        XCTAssertTrue(buffer.allLines.allSatisfy { $0.count <= 44 })

        let priorCount = buffer.allLines.count
        buffer.commitActive()
        XCTAssertEqual(buffer.committed.count, priorCount)
        XCTAssertTrue(buffer.active.isEmpty)

        buffer.updateActive(transcript: "Next spoken sentence arrives smoothly.")
        XCTAssertEqual(buffer.current, "Next spoken sentence arrives smoothly.")
        XCTAssertEqual(buffer.allLines.count, priorCount + 1)
    }

    func testMusicSubtitlesLayoutWidensWhenOpen() {
        let frame = CGRect(x: 0, y: 0, width: 1512, height: 982)
        let geo = NotchGeometry(displayID: 1, frame: frame, visibleFrame: frame, safeTop: 32,
                                cameraWidth: 185, builtInTouch: false, placement: "edge")
        var layout = IslandLayout()
        layout.mode = .shade
        layout.workspace = .music
        layout.customWidth = 532
        layout.musicSubtitlesOpen = false
        XCTAssertEqual(layout.bodyWidth(geo), 396)

        layout.musicSubtitlesOpen = true
        XCTAssertEqual(layout.bodyWidth(geo), 700)
    }

    func testSpeechAndMicrophonePermissionsExposeValidTCCMetadata() {
        XCTAssertTrue(Permission.hardwareCases.contains(.microphone))
        XCTAssertTrue(Permission.hardwareCases.contains(.speechRecognition))
        XCTAssertEqual(Permission.microphone.tccService, "Microphone")
        XCTAssertEqual(Permission.speechRecognition.tccService, "SpeechRecognition")
        XCTAssertEqual(Permission.microphone.pane, PrivacyPane.microphone)
        XCTAssertEqual(Permission.speechRecognition.pane, PrivacyPane.speechRecognition)
        XCTAssertTrue(Permission.microphone.hasPrompt)
        XCTAssertTrue(Permission.speechRecognition.hasPrompt)
    }

    func testWorkspaceKeysRespectDisabledTabs() {
        XCTAssertEqual(ShadeTab.globalTab(for: 25, in: ShadeTab.allCases), .terminal)
        XCTAssertNil(ShadeTab.globalTab(for: 26, in: [.home, .shelf]))
        XCTAssertNil(ShadeTab.globalTab(for: 36, in: ShadeTab.allCases))
        XCTAssertEqual(ShadeTab.globalTab(for: 29, in: ShadeTab.allCases), .home)
    }

    func testDayBoundaryAndMeetingLinks() throws {
        let module = CalendarModule()
        let day = Calendar.current.startOfDay(for: Date())
        let evening = day.addingTimeInterval(-1800)
        let morning = day.addingTimeInterval(1800)
        module.seedAgenda([.init(id: "overnight", title: "Event", start: evening, end: morning, location: nil,
                                 joinURL: nil, color: .red, isAllDay: false),
                           .init(id: "ends", title: "End", start: evening, end: day, location: nil,
                                 joinURL: nil, color: .blue, isAllDay: false)])
        XCTAssertEqual(module.events(on: day).map(\.id), ["overnight"])
        XCTAssertEqual(module.events(on: evening).count, 2)
        XCTAssertEqual(CalendarModule.joinLink(in: ["Join https://example.zoom.us/j/34"])?.host, "example.zoom.us")
        XCTAssertNil(CalendarModule.joinLink(in: ["https://zoom.us.example.org/meet.google.com"]))
        XCTAssertNil(CalendarModule.joinLink(in: ["https://example.org/?url=https://meet.google.com"]))
    }

    func testAudioExportToM4A() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let input = folder.appending(path: "silence.wav")
        let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 1))
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 4410))
        buffer.frameLength = 4410
        buffer.floatChannelData?[0].initialize(repeating: 0, count: 4410)
        try autoreleasepool { try AVAudioFile(forWriting: input, settings: format.settings).write(from: buffer) }
        let output = try await ShelfAction.m4a.perform(input, in: folder)
        XCTAssertGreaterThan(try AVAudioFile(forReading: output).length, 0)
    }

    func testVideoExportToMP4() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let source = folder.appending(path: "frames.mov")
        let writer = try AVAssetWriter(outputURL: source, fileType: .mov)
        let video = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 128, AVVideoHeightKey: 128])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: video, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: 128, kCVPixelBufferHeightKey as String: 128])
        writer.add(video)
        guard writer.startWriting() else { throw try XCTUnwrap(writer.error) }
        writer.startSession(atSourceTime: .zero)
        let pool = try XCTUnwrap(adaptor.pixelBufferPool)
        for n in 0..<3 {
            var pixel: CVPixelBuffer?
            XCTAssertEqual(CVPixelBufferPoolCreatePixelBuffer(nil, pool, &pixel), kCVReturnSuccess)
            let frame = try XCTUnwrap(pixel)
            CVPixelBufferLockBaseAddress(frame, [])
            memset(CVPixelBufferGetBaseAddress(frame), Int32(n * 40), CVPixelBufferGetDataSize(frame))
            CVPixelBufferUnlockBaseAddress(frame, [])
            XCTAssertTrue(adaptor.append(frame, withPresentationTime: CMTime(value: Int64(n), timescale: 10)))
        }
        video.markAsFinished()
        await writer.finishWriting()
        XCTAssertEqual(writer.status, .completed)
        let output = try await ShelfAction.mp4.perform(source, in: folder)
        let tracks = try await AVURLAsset(url: output).loadTracks(withMediaType: .video)
        XCTAssertEqual(tracks.count, 1)
    }

    func testShortcutNameCannotAddMoreParameters() throws {
        XCTAssertNil(ShortcutCatalog.link("  "))
        let name = "Work & music?name=another#1"
        let link = try XCTUnwrap(ShortcutCatalog.link(name))
        XCTAssertEqual(link.host, "run-shortcut")
        XCTAssertEqual(URLComponents(url: link, resolvingAgainstBaseURL: false)?.queryItems, [.init(name: "name", value: name)])
    }

    @MainActor
    func testInteractiveShellExitsWithRequestedStatus() async throws {
        guard ProcessInfo.processInfo.environment["KRAMAISLAND_DEMO"] == "1" else { throw XCTSkip("Opt-in shell check") }
        _ = NSApplication.shared
        let terminal = IslandTerminal()
        terminal.start(login: false)
        defer { terminal.close() }
        let view = try XCTUnwrap(terminal.view)
        XCTAssertTrue(terminal.running)
        view.process.send(data: Array("exit 17\n".utf8)[...])
        for _ in 0..<60 where terminal.running { try await Task.sleep(nanoseconds: 50_000_000) }
        XCTAssertFalse(terminal.running)
        XCTAssertEqual(terminal.status, "Exited · 17")
    }
}
