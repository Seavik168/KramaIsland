import Foundation
import XCTest
@testable import KramaIsland

final class AgentTelemetryTests: XCTestCase {
    func testFormattersCoverTokensDurationsAndModelNames() {
        XCTAssertEqual(AgentTokenFormatter.compact(450), "450")
        XCTAssertEqual(AgentTokenFormatter.compact(12_480), "12.5K")
        XCTAssertEqual(AgentTokenFormatter.compact(354_504), "355K")
        XCTAssertEqual(AgentTokenFormatter.compact(1_840_000), "1.84M")
        XCTAssertEqual(AgentTokenFormatter.compact(12_400_000), "12.4M")
        XCTAssertEqual(AgentTokenFormatter.compact(2_566_155_497), "2.57B")

        XCTAssertEqual(AgentTokenFormatter.duration(25), "< 1m")
        XCTAssertEqual(AgentTokenFormatter.duration(42 * 60), "42m")
        XCTAssertEqual(AgentTokenFormatter.duration(2 * 3600 + 48 * 60), "2h 48m")
        XCTAssertEqual(AgentTokenFormatter.duration(5 * 86_400 + 6 * 3600), "5d 6h")

        XCTAssertEqual(AgentTokenFormatter.displayModelName("gpt-6.3-astra"), "GPT-6.3 Astra")
        XCTAssertEqual(AgentTokenFormatter.displayModelName("claude-sonnet-5"), "Claude Sonnet 5")
        XCTAssertEqual(AgentTokenFormatter.displayModelName("claude-opus-4-6-20260301"), "Claude Opus 4.6")
        XCTAssertEqual(AgentTokenFormatter.displayModelName("gemini-2.5-pro"), "Gemini 2.5 Pro")
        XCTAssertEqual(AgentTokenFormatter.displayModelName("codex-auto-review"), "Codex Review")
    }

    func testCodexScannerParsesModelTokensContextAndExactQuotaResets() throws {
        let fm = FileManager.default
        let home = fm.temporaryDirectory.appending(path: "KramaTelemetryCodex.\(UUID())", directoryHint: .isDirectory)
        defer { try? fm.removeItem(at: home) }

        let fixedNow = Date(timeIntervalSince1970: 1_798_360_000)
        let primaryReset = fixedNow.addingTimeInterval(2 * 3600 + 35 * 60)
        let weeklyReset = fixedNow.addingTimeInterval(6 * 86_400)

        let codexDir = home.appending(path: ".codex", directoryHint: .isDirectory)
        let sessionDir = codexDir.appending(path: "sessions/2026/12/27", directoryHint: .isDirectory)
        try fm.createDirectory(at: sessionDir, withIntermediateDirectories: true)

        try """
        model = "gpt-6.3-astra"
        model_reasoning_effort = "xhigh"
        """.write(to: codexDir.appending(path: "config.toml"), atomically: true, encoding: .utf8)

        let iso = ISO8601DateFormatter()
        let ts = iso.string(from: fixedNow.addingTimeInterval(-120))
        let rolloutLines = [
            #"{"timestamp":"\#(ts)","type":"turn_context","payload":{"model":"gpt-6.3-astra","effort":"xhigh"}}"#,
            #"{"timestamp":"\#(ts)","type":"event_msg","payload":{"type":"token_count","info":{"total_token_usage":{"input_tokens":353815,"cached_input_tokens":305506,"output_tokens":689,"reasoning_output_tokens":509,"total_tokens":354504},"last_token_usage":{"total_tokens":54200},"model_context_window":258400},"rate_limits":{"plan_type":"team","primary":{"used_percent":25.0,"window_minutes":300,"resets_at":\#(Int(primaryReset.timeIntervalSince1970))},"secondary":{"used_percent":4.0,"window_minutes":10080,"resets_at":\#(Int(weeklyReset.timeIntervalSince1970))}}}}"#,
        ].joined(separator: "\n")
        let rolloutURL = sessionDir.appending(path: "rollout-main.jsonl")
        try rolloutLines.write(to: rolloutURL, atomically: true, encoding: .utf8)
        try fm.setAttributes([.modificationDate: fixedNow.addingTimeInterval(-60)], ofItemAtPath: rolloutURL.path)

        let scanner = AgentTelemetryScanner(homeDirectory: home, fileManager: fm, now: { fixedNow })
        let snap = scanner.scanCodex()

        XCTAssertEqual(snap.model, "gpt-6.3-astra")
        XCTAssertEqual(snap.displayModel, "GPT-6.3 Astra")
        XCTAssertEqual(snap.planLabel, "Team")
        XCTAssertEqual(snap.reasoningEffort, "xhigh")
        XCTAssertEqual(snap.sessionTokens.input, 353_815)
        XCTAssertEqual(snap.sessionTokens.output, 689)
        XCTAssertEqual(snap.sessionTokens.cached, 305_506)
        XCTAssertEqual(snap.sessionTokens.reasoning, 509)
        XCTAssertEqual(snap.sessionTokens.total, 354_504)
        XCTAssertEqual(snap.contextUsedTokens, 54_200)
        XCTAssertEqual(snap.contextWindowTokens, 258_400)
        XCTAssertEqual(try XCTUnwrap(snap.contextFillFraction), 54_200.0 / 258_400.0, accuracy: 0.0001)

        let primary = try XCTUnwrap(snap.primaryQuota)
        XCTAssertEqual(primary.label, "5h Limit")
        XCTAssertEqual(primary.effectiveUsedPercent(now: fixedNow), 25.0)
        XCTAssertEqual(primary.countdownText(now: fixedNow), "Resets in 2h 35m")
        XCTAssertTrue(primary.isExactFromProvider)

        // Past reset timestamp must automatically read as reset (0%, Reset · Ready).
        let afterReset = primaryReset.addingTimeInterval(60)
        XCTAssertTrue(primary.isReset(now: afterReset))
        XCTAssertEqual(primary.effectiveUsedPercent(now: afterReset), 0)
        XCTAssertEqual(primary.countdownText(now: afterReset), "Reset · Ready")

        let secondary = try XCTUnwrap(snap.secondaryQuota)
        XCTAssertEqual(secondary.label, "Weekly")
        XCTAssertEqual(secondary.effectiveUsedPercent(now: fixedNow), 4.0)
    }

    func testClaudeScannerDeduplicatesStreamingChunksAndComputesFiveHourResetBlock() throws {
        let fm = FileManager.default
        let home = fm.temporaryDirectory.appending(path: "KramaTelemetryClaude.\(UUID())", directoryHint: .isDirectory)
        defer { try? fm.removeItem(at: home) }

        let fixedNow = Date(timeIntervalSince1970: 1_798_360_000)
        let projectDir = home.appending(path: ".claude/projects/-Users-test", directoryHint: .isDirectory)
        try fm.createDirectory(at: projectDir, withIntermediateDirectories: true)

        try #"{"model":"claude-sonnet-5"}"#.write(
            to: home.appending(path: ".claude/settings.json"),
            atomically: true,
            encoding: .utf8
        )

        let iso = ISO8601DateFormatter()
        // Old block 8h ago (should NOT anchor the active 5h block!)
        let oldTs = iso.string(from: fixedNow.addingTimeInterval(-8 * 3600))
        // Active block started 1h 45m ago -> resets in 3h 15m!
        let blockStart = fixedNow.addingTimeInterval(-(1 * 3600 + 45 * 60))
        let ts1 = iso.string(from: blockStart)
        let ts2 = iso.string(from: fixedNow.addingTimeInterval(-300))

        let lines = [
            #"{"timestamp":"\#(oldTs)","message":{"id":"msg_old","model":"claude-sonnet-5","usage":{"input_tokens":5000,"output_tokens":500}}}"#,
            #"{"timestamp":"\#(ts1)","message":{"id":"msg_1","model":"claude-sonnet-5","usage":{"input_tokens":20000,"cache_creation_input_tokens":4000,"cache_read_input_tokens":12000,"output_tokens":1500,"output_tokens_details":{"thinking_tokens":400}}}}"#,
            // Duplicate streaming chunk with identical message.id must be ignored!
            #"{"timestamp":"\#(ts1)","message":{"id":"msg_1","model":"claude-sonnet-5","usage":{"input_tokens":20000,"cache_creation_input_tokens":4000,"cache_read_input_tokens":12000,"output_tokens":1500}}}"#,
            #"{"timestamp":"\#(ts2)","message":{"id":"msg_2","model":"claude-sonnet-5","usage":{"input_tokens":10000,"cache_creation_input_tokens":0,"cache_read_input_tokens":8000,"output_tokens":900}}}"#,
        ].joined(separator: "\n")
        let sessionURL = projectDir.appending(path: "session.jsonl")
        try lines.write(to: sessionURL, atomically: true, encoding: .utf8)
        try fm.setAttributes([.modificationDate: fixedNow], ofItemAtPath: sessionURL.path)

        let scanner = AgentTelemetryScanner(homeDirectory: home, fileManager: fm, now: { fixedNow })
        let snap = scanner.scanClaude()

        XCTAssertEqual(snap.model, "claude-sonnet-5")
        XCTAssertEqual(snap.displayModel, "Claude Sonnet 5")
        // Deduplicated total across 3 distinct messages: (5k+24k+10k) input = 39k, (500+1500+900) output = 2900
        XCTAssertEqual(snap.sessionTokens.input, 39_000)
        XCTAssertEqual(snap.sessionTokens.output, 2_900)
        XCTAssertEqual(snap.sessionTokens.cached, 20_000)
        XCTAssertEqual(snap.sessionTokens.reasoning, 400)

        // Active 5h window excludes msg_old: 24k + 10k input = 34k, 1500 + 900 output = 2400
        XCTAssertEqual(snap.windowTokens.total, 36_400)
        let quota = try XCTUnwrap(snap.primaryQuota)
        XCTAssertEqual(quota.label, "5h Window")
        XCTAssertFalse(quota.isExactFromProvider)
        XCTAssertEqual(quota.countdownText(now: fixedNow), "Resets in 3h 15m")
    }

    func testGeminiScannerParsesChatsAndComputesPacificMidnightReset() throws {
        let fm = FileManager.default
        let home = fm.temporaryDirectory.appending(path: "KramaTelemetryGemini.\(UUID())", directoryHint: .isDirectory)
        defer { try? fm.removeItem(at: home) }

        let fixedNow = Date(timeIntervalSince1970: 1_798_360_000)
        let chatsDir = home.appending(path: ".gemini/tmp/demo/chats", directoryHint: .isDirectory)
        try fm.createDirectory(at: chatsDir, withIntermediateDirectories: true)

        let iso = ISO8601DateFormatter()
        let ts = iso.string(from: fixedNow.addingTimeInterval(-600))
        let chatJSON = """
        {
          "sessionId": "abc",
          "lastUpdated": "\(ts)",
          "messages": [
            {"type": "gemini", "timestamp": "\(ts)", "model": "gemini-2.5-pro", "tokens": {"input": 18000, "output": 2400, "cached": 6000, "thoughts": 800}}
          ]
        }
        """
        let chatURL = chatsDir.appending(path: "session-1.json")
        try chatJSON.write(to: chatURL, atomically: true, encoding: .utf8)
        try fm.setAttributes([.modificationDate: fixedNow], ofItemAtPath: chatURL.path)

        let scanner = AgentTelemetryScanner(homeDirectory: home, fileManager: fm, now: { fixedNow })
        let snap = scanner.scanGemini()

        XCTAssertEqual(snap.model, "gemini-2.5-pro")
        XCTAssertEqual(snap.displayModel, "Gemini 2.5 Pro")
        XCTAssertEqual(snap.sessionTokens.input, 18_000)
        XCTAssertEqual(snap.sessionTokens.output, 2_400)
        XCTAssertEqual(snap.sessionTokens.cached, 6_000)
        XCTAssertEqual(snap.sessionTokens.reasoning, 800)

        let quota = try XCTUnwrap(snap.primaryQuota)
        XCTAssertEqual(quota.label, "Daily")
        let resetsAt = try XCTUnwrap(quota.resetsAt)
        XCTAssertGreaterThan(resetsAt, fixedNow)
        XCTAssertLessThanOrEqual(resetsAt.timeIntervalSince(fixedNow), 86_400)
    }
}
