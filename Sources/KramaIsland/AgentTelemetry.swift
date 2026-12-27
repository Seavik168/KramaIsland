import Foundation
import SwiftUI

// MARK: - Token Usage & Quota Reset Models

struct AgentTokenCounts: Equatable {
    var input: Int = 0
    var output: Int = 0
    var cached: Int = 0
    var reasoning: Int = 0

    /// Primary billed/active token count (non-cached input + output, or total input + output when cache is folded into input).
    var total: Int { input + output }
    var totalIncludingCache: Int { input + output + cached }
    var isEmpty: Bool { input == 0 && output == 0 && cached == 0 && reasoning == 0 }

    static func + (lhs: Self, rhs: Self) -> Self {
        Self(
            input: lhs.input + rhs.input,
            output: lhs.output + rhs.output,
            cached: lhs.cached + rhs.cached,
            reasoning: lhs.reasoning + rhs.reasoning
        )
    }
}

struct AgentQuotaWindow: Equatable {
    let label: String               // e.g. "5h Limit", "Weekly", "Daily"
    let usedPercent: Double?        // 0...100 when provider emits exact quota usage
    let resetsAt: Date?             // Exact reset timestamp
    let windowMinutes: Int          // 300 (5h), 1440 (24h), 10080 (7d)
    let isExactFromProvider: Bool   // true when emitted directly by provider rate_limits

    func isReset(now: Date = Date()) -> Bool {
        guard let resetsAt else { return false }
        return resetsAt <= now
    }

    func effectiveUsedPercent(now: Date = Date()) -> Double? {
        guard let usedPercent else { return nil }
        if isReset(now: now) { return 0 }
        return min(100, max(0, usedPercent))
    }

    func remainingSeconds(now: Date = Date()) -> TimeInterval? {
        guard let resetsAt else { return nil }
        return max(0, resetsAt.timeIntervalSince(now))
    }

    func shortRemaining(now: Date = Date()) -> String? {
        guard let remaining = remainingSeconds(now: now) else { return nil }
        if remaining <= 0 { return "Reset" }
        return AgentTokenFormatter.duration(remaining)
    }

    func countdownText(now: Date = Date()) -> String? {
        guard let remaining = remainingSeconds(now: now) else { return nil }
        if remaining <= 0 { return "Reset · Ready" }
        return "Resets in \(AgentTokenFormatter.duration(remaining))"
    }

    func resetClockLabel(now: Date = Date()) -> String? {
        guard let resetsAt, resetsAt > now else { return nil }
        if Calendar.current.isDate(resetsAt, inSameDayAs: now) {
            return resetsAt.formatted(date: .omitted, time: .shortened)
        }
        return resetsAt.formatted(.dateTime.weekday(.abbreviated).hour().minute())
    }
}

struct AgentUsageSnapshot: Equatable {
    let provider: IslandAgent
    var model: String?
    var planLabel: String?
    var reasoningEffort: String?
    var sessionTokens: AgentTokenCounts = .init()
    var windowTokens: AgentTokenCounts = .init()
    var todayTokens: AgentTokenCounts = .init()
    var weekTokens: AgentTokenCounts = .init()
    var contextUsedTokens: Int?
    var contextWindowTokens: Int?
    var primaryQuota: AgentQuotaWindow?
    var secondaryQuota: AgentQuotaWindow?
    var lastActivityAt: Date?
    var dailyTokens: [Date: Int] = [:]

    var displayModel: String? {
        model.map(AgentTokenFormatter.displayModelName)
    }

    var contextFillFraction: Double? {
        guard let used = contextUsedTokens, let maxCtx = contextWindowTokens, maxCtx > 0 else { return nil }
        return min(1.0, max(0.0, Double(used) / Double(maxCtx)))
    }

    var hasAnyData: Bool {
        model != nil
            || !sessionTokens.isEmpty
            || !todayTokens.isEmpty
            || !weekTokens.isEmpty
            || primaryQuota != nil
            || secondaryQuota != nil
    }
}

// MARK: - Compact Formatters

enum AgentTokenFormatter {
    static func compact(_ count: Int) -> String {
        let absCount = abs(count)
        let sign = count < 0 ? "-" : ""
        switch absCount {
        case 1_000_000_000...:
            return String(format: "%@%.2fB", sign, Double(absCount) / 1_000_000_000.0)
        case 10_000_000...:
            return String(format: "%@%.1fM", sign, Double(absCount) / 1_000_000.0)
        case 1_000_000...:
            return String(format: "%@%.2fM", sign, Double(absCount) / 1_000_000.0)
        case 100_000...:
            return String(format: "%@%.0fK", sign, Double(absCount) / 1_000.0)
        case 1_000...:
            return String(format: "%@%.1fK", sign, Double(absCount) / 1_000.0)
        default:
            return "\(count)"
        }
    }

    static func duration(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.rounded()))
        if total < 60 { return "< 1m" }
        let days = total / 86_400
        let hours = (total % 86_400) / 3_600
        let minutes = (total % 3_600) / 60
        if days > 0 {
            return hours > 0 ? "\(days)d \(hours)h" : "\(days)d"
        }
        if hours > 0 {
            return minutes > 0 ? "\(hours)h \(minutes)m" : "\(hours)h"
        }
        return "\(minutes)m"
    }

    static func displayModelName(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return raw }
        let lower = trimmed.lowercased()
        if lower == "codex-auto-review" { return "Codex Review" }
        if lower.hasPrefix("gpt-") {
            let parts = trimmed.split(separator: "-").map(String.init)
            if parts.count >= 2 {
                let head = "GPT-" + parts[1]
                let tail = parts.dropFirst(2).map { word -> String in
                    let lw = word.lowercased()
                    if lw == "codex" { return "Codex" }
                    if lw == "mini" { return "Mini" }
                    if lw == "nano" { return "Nano" }
                    if lw == "pro" { return "Pro" }
                    if lw == "max" { return "Max" }
                    return word.prefix(1).uppercased() + word.dropFirst()
                }
                return ([head] + tail).joined(separator: " ")
            }
        }
        if lower.hasPrefix("claude-") {
            // Strip trailing 8-digit date stamp (e.g. -20250929) when present.
            var parts = trimmed.split(separator: "-").map(String.init)
            if let last = parts.last, last.count == 8, last.allSatisfy(\.isNumber) {
                parts.removeLast()
            }
            // Join adjacent single-digit version parts like ["4", "6"] -> "4.6"
            var formatted: [String] = []
            var i = 0
            while i < parts.count {
                let p = parts[i]
                if i + 1 < parts.count,
                   p.allSatisfy(\.isNumber),
                   parts[i + 1].allSatisfy(\.isNumber),
                   p.count <= 2, parts[i + 1].count <= 2 {
                    formatted.append("\(p).\(parts[i + 1])")
                    i += 2
                } else {
                    formatted.append(p.prefix(1).uppercased() + p.dropFirst())
                    i += 1
                }
            }
            return formatted.joined(separator: " ")
        }
        if lower.hasPrefix("gemini-") {
            let parts = trimmed.split(separator: "-").map(String.init)
            return parts.map { word -> String in
                let lw = word.lowercased()
                if lw == "preview" || lw == "exp" { return word.capitalized }
                return word.prefix(1).uppercased() + word.dropFirst()
            }.joined(separator: " ")
        }
        return trimmed
    }

    static func quotaTint(for usedPercent: Double?, providerTint: Color) -> Color {
        guard let usedPercent else { return providerTint }
        if usedPercent >= 85 { return UI.semanticCritical }
        if usedPercent >= 65 { return UI.semanticWarning }
        return providerTint
    }
}

// MARK: - Local AI Telemetry Scanner (Read-Only, Zero Credentials, Zero Prompt Storage)

/// Reads non-sensitive numeric token usage, active model identifiers, context window size, and
/// quota reset timestamps from local CLI session telemetry on this Mac (`~/.codex`, `~/.claude`,
/// `~/.gemini`). Never reads auth/OAuth/API key files or retains user prompt text.
struct AgentTelemetryScanner {
    let homeDirectory: URL
    let fileManager: FileManager
    let nowProvider: () -> Date

    init(
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        fileManager: FileManager = .default,
        now: @escaping () -> Date = Date.init
    ) {
        self.homeDirectory = homeDirectory
        self.fileManager = fileManager
        self.nowProvider = now
    }

    func scanAll() -> [IslandAgent: AgentUsageSnapshot] {
        [
            .codex: scanCodex(),
            .claude: scanClaude(),
            .gemini: scanGemini(),
        ]
    }

    static func demoSnapshots(now: Date = Date()) -> [IslandAgent: AgentUsageSnapshot] {
        let cal = Calendar.current
        let today = cal.startOfDay(for: now)
        func day(_ offset: Int) -> Date { cal.date(byAdding: .day, value: offset, to: today) ?? today }

        let codex = AgentUsageSnapshot(
            provider: .codex,
            model: "gpt-6.3-astra",
            planLabel: "Team",
            reasoningEffort: "xhigh",
            sessionTokens: AgentTokenCounts(input: 353_815, output: 689, cached: 305_506, reasoning: 509),
            windowTokens: AgentTokenCounts(input: 412_400, output: 18_600, cached: 342_000, reasoning: 6_200),
            todayTokens: AgentTokenCounts(input: 486_200, output: 24_300, cached: 398_100, reasoning: 8_400),
            weekTokens: AgentTokenCounts(input: 2_380_000, output: 142_000, cached: 1_910_000, reasoning: 48_000),
            contextUsedTokens: 54_200,
            contextWindowTokens: 258_400,
            primaryQuota: AgentQuotaWindow(
                label: "5h Limit",
                usedPercent: 25,
                resetsAt: now.addingTimeInterval(2 * 3600 + 48 * 60),
                windowMinutes: 300,
                isExactFromProvider: true
            ),
            secondaryQuota: AgentQuotaWindow(
                label: "Weekly",
                usedPercent: 4,
                resetsAt: now.addingTimeInterval(5 * 86400 + 6 * 3600),
                windowMinutes: 10_080,
                isExactFromProvider: true
            ),
            lastActivityAt: now.addingTimeInterval(-90),
            dailyTokens: [
                day(-6): 180_000, day(-5): 240_000, day(-4): 310_000,
                day(-3): 420_000, day(-2): 390_000, day(-1): 470_000, day(0): 510_500,
            ]
        )

        let claude = AgentUsageSnapshot(
            provider: .claude,
            model: "claude-sonnet-5",
            planLabel: nil,
            reasoningEffort: nil,
            sessionTokens: AgentTokenCounts(input: 96_200, output: 11_400, cached: 64_000, reasoning: 2_800),
            windowTokens: AgentTokenCounts(input: 114_800, output: 13_600, cached: 78_200, reasoning: 3_100),
            todayTokens: AgentTokenCounts(input: 114_800, output: 13_600, cached: 78_200, reasoning: 3_100),
            weekTokens: AgentTokenCounts(input: 890_000, output: 94_000, cached: 612_000, reasoning: 18_500),
            contextUsedTokens: 48_600,
            contextWindowTokens: 200_000,
            primaryQuota: AgentQuotaWindow(
                label: "5h Window",
                usedPercent: nil,
                resetsAt: now.addingTimeInterval(3 * 3600 + 15 * 60),
                windowMinutes: 300,
                isExactFromProvider: false
            ),
            secondaryQuota: nil,
            lastActivityAt: now.addingTimeInterval(-600),
            dailyTokens: [
                day(-6): 95_000, day(-5): 130_000, day(-4): 88_000,
                day(-3): 190_000, day(-2): 210_000, day(-1): 142_600, day(0): 128_400,
            ]
        )

        let gemini = AgentUsageSnapshot(
            provider: .gemini,
            model: "gemini-2.5-pro",
            planLabel: nil,
            reasoningEffort: nil,
            sessionTokens: AgentTokenCounts(input: 36_400, output: 5_700, cached: 14_200, reasoning: 1_900),
            windowTokens: AgentTokenCounts(input: 36_400, output: 5_700, cached: 14_200, reasoning: 1_900),
            todayTokens: AgentTokenCounts(input: 36_400, output: 5_700, cached: 14_200, reasoning: 1_900),
            weekTokens: AgentTokenCounts(input: 215_000, output: 31_000, cached: 82_000, reasoning: 9_400),
            contextUsedTokens: 28_900,
            contextWindowTokens: 1_000_000,
            primaryQuota: AgentQuotaWindow(
                label: "Daily",
                usedPercent: nil,
                resetsAt: Self.nextPacificMidnight(after: now),
                windowMinutes: 1_440,
                isExactFromProvider: false
            ),
            secondaryQuota: nil,
            lastActivityAt: now.addingTimeInterval(-3600),
            dailyTokens: [
                day(-5): 45_000, day(-3): 78_000, day(-1): 80_900, day(0): 42_100,
            ]
        )

        return [.codex: codex, .claude: claude, .gemini: gemini]
    }

    // MARK: - Codex Scanner (~/.codex/sessions & ~/.codex/config.toml)

    func scanCodex() -> AgentUsageSnapshot {
        let now = nowProvider()
        var snapshot = AgentUsageSnapshot(provider: .codex)

        let configMeta = parseCodexConfig()
        snapshot.model = configMeta.model
        snapshot.reasoningEffort = configMeta.effort

        let sessionsRoot = homeDirectory.appendingPathComponent(".codex/sessions", isDirectory: true)
        let files = recentFiles(under: sessionsRoot, matching: { $0.pathExtension == "jsonl" }, maxAgeDays: 7, limit: 40)
        guard !files.isEmpty else { return snapshot }

        let cal = Calendar.current
        let startOfToday = cal.startOfDay(for: now)
        let fiveHoursAgo = now.addingTimeInterval(-5 * 3600)

        var latestSessionDate: Date?
        var latestRateLimitDate: Date?
        var preferredModel: String?
        var fallbackModel: String?

        for (url, modDate) in files {
            let parsed = parseCodexSessionFile(url: url, fallbackDate: modDate)
            let eventDate = parsed.lastTimestamp ?? modDate
            let day = cal.startOfDay(for: eventDate)

            if let m = parsed.model {
                if !m.lowercased().contains("auto-review"), preferredModel == nil {
                    preferredModel = m
                } else if fallbackModel == nil {
                    fallbackModel = m
                }
            }

            if !parsed.totalTokens.isEmpty {
                snapshot.weekTokens = snapshot.weekTokens + parsed.totalTokens
                snapshot.dailyTokens[day, default: 0] += parsed.totalTokens.total
                if eventDate >= startOfToday {
                    snapshot.todayTokens = snapshot.todayTokens + parsed.totalTokens
                }
                if eventDate >= fiveHoursAgo {
                    snapshot.windowTokens = snapshot.windowTokens + parsed.totalTokens
                }
                if latestSessionDate == nil || eventDate > latestSessionDate! {
                    latestSessionDate = eventDate
                    snapshot.sessionTokens = parsed.totalTokens
                    snapshot.contextUsedTokens = parsed.contextUsed
                    snapshot.contextWindowTokens = parsed.contextWindow
                    snapshot.lastActivityAt = eventDate
                }
            } else if snapshot.lastActivityAt == nil || eventDate > snapshot.lastActivityAt! {
                snapshot.lastActivityAt = eventDate
            }

            if let rl = parsed.rateLimits {
                let rlDate = parsed.rateLimitTimestamp ?? eventDate
                if latestRateLimitDate == nil || rlDate > latestRateLimitDate! {
                    latestRateLimitDate = rlDate
                    snapshot.primaryQuota = rl.primary
                    snapshot.secondaryQuota = rl.secondary
                    if let plan = rl.planLabel { snapshot.planLabel = plan }
                }
            }
        }

        if let preferredModel {
            snapshot.model = preferredModel
        } else if snapshot.model == nil, let fallbackModel {
            snapshot.model = fallbackModel
        }

        return snapshot
    }

    private struct CodexParsedSession {
        var model: String?
        var totalTokens = AgentTokenCounts()
        var contextUsed: Int?
        var contextWindow: Int?
        var lastTimestamp: Date?
        var rateLimitTimestamp: Date?
        var rateLimits: (primary: AgentQuotaWindow?, secondary: AgentQuotaWindow?, planLabel: String?)?
    }

    private func parseCodexConfig() -> (model: String?, effort: String?) {
        let url = homeDirectory.appendingPathComponent(".codex/config.toml", isDirectory: false)
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return (nil, nil) }
        var model: String?
        var effort: String?
        for rawLine in text.split(separator: "\n", omittingEmptySubsequences: true) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("[") { break } // stop at first TOML section header
            if model == nil, line.hasPrefix("model ") || line.hasPrefix("model=") {
                model = extractTOMLString(from: line)
            } else if effort == nil, line.hasPrefix("model_reasoning_effort") {
                effort = extractTOMLString(from: line)
            }
        }
        return (model, effort)
    }

    private func extractTOMLString(from line: String) -> String? {
        guard let eq = line.firstIndex(of: "=") else { return nil }
        let rhs = line[line.index(after: eq)...].trimmingCharacters(in: .whitespaces)
        if rhs.hasPrefix("\""), let end = rhs.dropFirst().firstIndex(of: "\"") {
            let value = String(rhs[rhs.index(after: rhs.startIndex)..<end])
            return value.isEmpty ? nil : value
        }
        return nil
    }

    private func parseCodexSessionFile(url: URL, fallbackDate: Date) -> CodexParsedSession {
        var result = CodexParsedSession()
        let lines = readBoundedHeadAndTailLines(url: url, headBytes: 32_768, tailBytes: 524_288)
        for line in lines {
            // Fast substring pre-filter avoids JSON parsing unrelated message/tool lines.
            guard line.contains("\"token_count\"") || line.contains("\"turn_context\"") || line.contains("\"rate_limits\"") else {
                continue
            }
            guard let data = line.data(using: .utf8),
                  let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
                  let type = obj["type"] as? String else { continue }

            let ts = (obj["timestamp"] as? String).flatMap(Self.parseISO8601)
            if let ts, result.lastTimestamp == nil || ts > result.lastTimestamp! {
                result.lastTimestamp = ts
            }

            guard let payload = obj["payload"] as? [String: Any] else { continue }
            if type == "turn_context" {
                if let m = payload["model"] as? String, !m.isEmpty {
                    if result.model == nil || result.model?.lowercased().contains("auto-review") == true {
                        result.model = m
                    }
                }
            } else if type == "event_msg", (payload["type"] as? String) == "token_count" {
                if let info = payload["info"] as? [String: Any] {
                    if let totalUsage = info["total_token_usage"] as? [String: Any] {
                        let input = Self.intValue(totalUsage["input_tokens"])
                        let output = Self.intValue(totalUsage["output_tokens"])
                        let cached = Self.intValue(totalUsage["cached_input_tokens"])
                        let reasoning = Self.intValue(totalUsage["reasoning_output_tokens"])
                        if input + output >= result.totalTokens.total {
                            result.totalTokens = AgentTokenCounts(input: input, output: output, cached: cached, reasoning: reasoning)
                        }
                    }
                    if let lastUsage = info["last_token_usage"] as? [String: Any] {
                        let lastTotal = Self.intValue(lastUsage["total_tokens"])
                        if lastTotal > 0 { result.contextUsed = lastTotal }
                    }
                    let ctxWin = Self.intValue(info["model_context_window"])
                    if ctxWin > 0 { result.contextWindow = ctxWin }
                }
                if let rl = payload["rate_limits"] as? [String: Any] {
                    let primary = parseCodexQuotaWindow(rl["primary"] as? [String: Any], defaultLabel: "5h Limit", defaultMinutes: 300)
                    let secondary = parseCodexQuotaWindow(rl["secondary"] as? [String: Any], defaultLabel: "Weekly", defaultMinutes: 10_080)
                    let planRaw = (rl["plan_type"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
                    let plan = planRaw.flatMap { $0.isEmpty ? nil : $0.prefix(1).uppercased() + $0.dropFirst() }
                    if primary != nil || secondary != nil || plan != nil {
                        result.rateLimits = (primary, secondary, plan)
                        result.rateLimitTimestamp = ts ?? fallbackDate
                    }
                }
            }
        }
        return result
    }

    private func parseCodexQuotaWindow(_ dict: [String: Any]?, defaultLabel: String, defaultMinutes: Int) -> AgentQuotaWindow? {
        guard let dict else { return nil }
        let used = Self.doubleValue(dict["used_percent"])
        let windowMins = Self.intValue(dict["window_minutes"])
        let resolvedMins = windowMins > 0 ? windowMins : defaultMinutes
        let resetsEpoch = Self.doubleValue(dict["resets_at"])
        let resetsAt = resetsEpoch.map { Date(timeIntervalSince1970: $0) }
        guard used != nil || resetsAt != nil else { return nil }
        let label: String = {
            if resolvedMins >= 10_000 { return "Weekly" }
            if resolvedMins >= 1_400 { return "Daily" }
            if resolvedMins % 60 == 0 { return "\(resolvedMins / 60)h Limit" }
            return defaultLabel
        }()
        return AgentQuotaWindow(
            label: label,
            usedPercent: used,
            resetsAt: resetsAt,
            windowMinutes: resolvedMins,
            isExactFromProvider: true
        )
    }

    // MARK: - Claude Code Scanner (~/.claude/projects, stats-cache.json, settings.json)

    func scanClaude() -> AgentUsageSnapshot {
        let now = nowProvider()
        var snapshot = AgentUsageSnapshot(provider: .claude)

        // 1. Configured default model from ~/.claude/settings.json
        let settingsURL = homeDirectory.appendingPathComponent(".claude/settings.json", isDirectory: false)
        if let data = try? Data(contentsOf: settingsURL),
           let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
           let model = root["model"] as? String, !model.isEmpty {
            snapshot.model = model
        }

        let cal = Calendar.current
        let startOfToday = cal.startOfDay(for: now)
        let sevenDaysAgo = cal.date(byAdding: .day, value: -6, to: startOfToday) ?? startOfToday
        let tenHoursAgo = now.addingTimeInterval(-10 * 3600)

        // 2. Live session JSONL logs under ~/.claude/projects/*/*.jsonl
        let projectsRoot = homeDirectory.appendingPathComponent(".claude/projects", isDirectory: true)
        let files = recentFiles(under: projectsRoot, matching: { $0.pathExtension == "jsonl" }, maxAgeDays: 7, limit: 40)

        var seenMessageIDs = Set<String>()
        var recentBlockTurns: [(date: Date, tokens: AgentTokenCounts)] = []
        var latestSessionDate: Date?
        var latestSessionTokens = AgentTokenCounts()
        var latestContextUsed: Int?
        var latestTurnModel: String?

        for (url, modDate) in files {
            var fileTokens = AgentTokenCounts()
            var fileLatestDate: Date?
            var fileContextUsed: Int?
            var fileModel: String?

            let lines = readBoundedTailLines(url: url, maxBytes: 1_048_576)
            for line in lines {
                guard line.contains("\"usage\"") else { continue }
                guard let data = line.data(using: .utf8),
                      let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
                      let msg = obj["message"] as? [String: Any],
                      let usage = msg["usage"] as? [String: Any] else { continue }

                // Deduplicate streaming chunks belonging to the same assistant response.
                if let msgID = msg["id"] as? String, !msgID.isEmpty {
                    guard seenMessageIDs.insert(msgID).inserted else { continue }
                } else if let reqID = obj["requestId"] as? String, !reqID.isEmpty {
                    guard seenMessageIDs.insert(reqID).inserted else { continue }
                }

                let rawModel = (msg["model"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
                if let rawModel, !rawModel.isEmpty, rawModel != "<synthetic>" {
                    fileModel = rawModel
                }

                let input = Self.intValue(usage["input_tokens"])
                let cacheCreate = Self.intValue(usage["cache_creation_input_tokens"])
                let cacheRead = Self.intValue(usage["cache_read_input_tokens"])
                let output = Self.intValue(usage["output_tokens"])
                let thinking = Self.intValue((usage["output_tokens_details"] as? [String: Any])?["thinking_tokens"])
                let turn = AgentTokenCounts(
                    input: input + cacheCreate,
                    output: output,
                    cached: cacheRead,
                    reasoning: thinking
                )
                guard !turn.isEmpty else { continue }

                let ts = (obj["timestamp"] as? String).flatMap(Self.parseISO8601) ?? modDate
                let day = cal.startOfDay(for: ts)

                fileTokens = fileTokens + turn
                fileContextUsed = input + cacheCreate + cacheRead
                if fileLatestDate == nil || ts > fileLatestDate! { fileLatestDate = ts }

                if ts >= sevenDaysAgo {
                    snapshot.weekTokens = snapshot.weekTokens + turn
                    snapshot.dailyTokens[day, default: 0] += turn.total
                }
                if ts >= startOfToday {
                    snapshot.todayTokens = snapshot.todayTokens + turn
                }
                if ts >= tenHoursAgo {
                    recentBlockTurns.append((ts, turn))
                }
            }

            if let fDate = fileLatestDate, latestSessionDate == nil || fDate > latestSessionDate! {
                latestSessionDate = fDate
                latestSessionTokens = fileTokens
                latestContextUsed = fileContextUsed
                if let fileModel { latestTurnModel = fileModel }
            }
        }

        if let latestTurnModel { snapshot.model = latestTurnModel }
        if !latestSessionTokens.isEmpty {
            snapshot.sessionTokens = latestSessionTokens
            snapshot.lastActivityAt = latestSessionDate
            snapshot.contextUsedTokens = latestContextUsed
            if let m = snapshot.model {
                snapshot.contextWindowTokens = m.lowercased().contains("1m") ? 1_000_000 : 200_000
            }
        }

        // Compute Claude's 5-hour rolling quota block reset time from active recent turns.
        if let block = computeRollingFiveHourBlock(turns: recentBlockTurns, now: now) {
            snapshot.windowTokens = block.tokens
            snapshot.primaryQuota = AgentQuotaWindow(
                label: "5h Window",
                usedPercent: nil,
                resetsAt: block.resetsAt,
                windowMinutes: 300,
                isExactFromProvider: false
            )
        }

        // 3. Backfill 7-day history from ~/.claude/stats-cache.json when recent JSONLs are absent.
        mergeClaudeStatsCache(into: &snapshot, sevenDaysAgo: sevenDaysAgo, startOfToday: startOfToday)
        return snapshot
    }

    private func computeRollingFiveHourBlock(
        turns: [(date: Date, tokens: AgentTokenCounts)],
        now: Date
    ) -> (tokens: AgentTokenCounts, resetsAt: Date)? {
        guard !turns.isEmpty else { return nil }
        let sorted = turns.sorted { $0.date < $1.date }
        let blockDuration: TimeInterval = 5 * 3600

        var blockStart = sorted[0].date
        var blockTokens = AgentTokenCounts()

        for entry in sorted {
            if entry.date.timeIntervalSince(blockStart) >= blockDuration {
                blockStart = entry.date
                blockTokens = entry.tokens
            } else {
                blockTokens = blockTokens + entry.tokens
            }
        }

        let resetsAt = blockStart.addingTimeInterval(blockDuration)
        guard resetsAt > now else { return nil }
        return (blockTokens, resetsAt)
    }

    private func mergeClaudeStatsCache(into snapshot: inout AgentUsageSnapshot, sevenDaysAgo: Date, startOfToday: Date) {
        let url = homeDirectory.appendingPathComponent(".claude/stats-cache.json", isDirectory: false)
        guard let data = try? Data(contentsOf: url),
              let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return }

        if snapshot.model == nil, let modelUsage = root["modelUsage"] as? [String: Any], let first = modelUsage.keys.sorted().first {
            snapshot.model = first
        }

        guard let dailyList = root["dailyModelTokens"] as? [[String: Any]] else { return }
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.dateFormat = "yyyy-MM-dd"
        df.timeZone = Calendar.current.timeZone

        for entry in dailyList {
            guard let dateStr = entry["date"] as? String,
                  let date = df.date(from: dateStr),
                  date >= sevenDaysAgo,
                  let byModel = entry["tokensByModel"] as? [String: Any] else { continue }
            let dayTotal = byModel.values.reduce(0) { $0 + Self.intValue($1) }
            guard dayTotal > 0 else { continue }
            let dayStart = Calendar.current.startOfDay(for: date)
            if snapshot.dailyTokens[dayStart] == nil {
                snapshot.dailyTokens[dayStart] = dayTotal
                snapshot.weekTokens.input += dayTotal
                if dayStart == startOfToday, snapshot.todayTokens.isEmpty {
                    snapshot.todayTokens.input += dayTotal
                }
            }
        }
    }

    // MARK: - Gemini CLI Scanner (~/.gemini/tmp/*/chats & ~/.gemini/settings.json)

    func scanGemini() -> AgentUsageSnapshot {
        let now = nowProvider()
        var snapshot = AgentUsageSnapshot(provider: .gemini)

        let settingsURL = homeDirectory.appendingPathComponent(".gemini/settings.json", isDirectory: false)
        if let data = try? Data(contentsOf: settingsURL),
           let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] {
            if let model = root["model"] as? String, !model.isEmpty {
                snapshot.model = model
            } else if let modelObj = root["model"] as? [String: Any], let name = modelObj["name"] as? String, !name.isEmpty {
                snapshot.model = name
            }
        }

        let tmpRoot = homeDirectory.appendingPathComponent(".gemini/tmp", isDirectory: true)
        let files = recentFiles(
            under: tmpRoot,
            matching: { url in
                let ext = url.pathExtension
                return (ext == "json" || ext == "jsonl") && url.deletingLastPathComponent().lastPathComponent == "chats"
            },
            maxAgeDays: 7,
            limit: 40
        )

        let cal = Calendar.current
        let startOfToday = cal.startOfDay(for: now)
        let pacificStartOfToday = Self.currentPacificDayStart(for: now)
        var latestDate: Date?

        for (url, modDate) in files {
            let parsed = parseGeminiChatFile(url: url, fallbackDate: modDate)
            if let m = parsed.model, snapshot.model == nil { snapshot.model = m }

            for entry in parsed.turns {
                let day = cal.startOfDay(for: entry.date)
                snapshot.weekTokens = snapshot.weekTokens + entry.tokens
                snapshot.dailyTokens[day, default: 0] += entry.tokens.total
                if entry.date >= startOfToday {
                    snapshot.todayTokens = snapshot.todayTokens + entry.tokens
                }
                if entry.date >= pacificStartOfToday {
                    snapshot.windowTokens = snapshot.windowTokens + entry.tokens
                }
            }

            if !parsed.totalTokens.isEmpty {
                let d = parsed.lastTimestamp ?? modDate
                if latestDate == nil || d > latestDate! {
                    latestDate = d
                    snapshot.sessionTokens = parsed.totalTokens
                    snapshot.lastActivityAt = d
                    if let m = parsed.model { snapshot.model = m }
                    snapshot.contextUsedTokens = parsed.lastContextTokens
                    snapshot.contextWindowTokens = 1_000_000
                }
            } else if let d = parsed.lastTimestamp, snapshot.lastActivityAt == nil || d > snapshot.lastActivityAt! {
                snapshot.lastActivityAt = d
            }
        }

        // Gemini CLI daily quotas reset at midnight Pacific Time (America/Los_Angeles).
        let dirExists = fileManager.fileExists(atPath: homeDirectory.appendingPathComponent(".gemini").path)
        if dirExists || snapshot.hasAnyData {
            snapshot.primaryQuota = AgentQuotaWindow(
                label: "Daily",
                usedPercent: nil,
                resetsAt: Self.nextPacificMidnight(after: now),
                windowMinutes: 1_440,
                isExactFromProvider: false
            )
        }

        return snapshot
    }

    private struct GeminiParsedChat {
        var model: String?
        var totalTokens = AgentTokenCounts()
        var turns: [(date: Date, tokens: AgentTokenCounts)] = []
        var lastContextTokens: Int?
        var lastTimestamp: Date?
    }

    private func parseGeminiChatFile(url: URL, fallbackDate: Date) -> GeminiParsedChat {
        var result = GeminiParsedChat()
        if url.pathExtension == "jsonl" {
            let lines = readBoundedTailLines(url: url, maxBytes: 1_048_576)
            for line in lines {
                guard line.contains("\"tokens\"") || line.contains("\"usageMetadata\"") || line.contains("\"model\"") || line.contains("\"lastUpdated\"") else {
                    continue
                }
                guard let data = line.data(using: .utf8),
                      let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { continue }
                ingestGeminiObject(obj, fallbackDate: fallbackDate, into: &result)
            }
        } else {
            guard let data = try? Data(contentsOf: url), data.count <= 8_388_608,
                  let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return result }
            if let lastStr = root["lastUpdated"] as? String, let ts = Self.parseISO8601(lastStr) {
                result.lastTimestamp = ts
            }
            if let messages = root["messages"] as? [[String: Any]] {
                for msg in messages {
                    ingestGeminiObject(msg, fallbackDate: fallbackDate, into: &result)
                }
            }
        }
        return result
    }

    private func ingestGeminiObject(_ obj: [String: Any], fallbackDate: Date, into result: inout GeminiParsedChat) {
        let ts = ((obj["timestamp"] as? String) ?? (obj["lastUpdated"] as? String)).flatMap(Self.parseISO8601)
        if let ts, result.lastTimestamp == nil || ts > result.lastTimestamp! {
            result.lastTimestamp = ts
        }
        if let model = obj["model"] as? String, !model.isEmpty {
            result.model = model
        }
        var turn = AgentTokenCounts()
        if let tokens = obj["tokens"] as? [String: Any] {
            turn = AgentTokenCounts(
                input: Self.intValue(tokens["input"]),
                output: Self.intValue(tokens["output"]) + Self.intValue(tokens["tool"]),
                cached: Self.intValue(tokens["cached"]),
                reasoning: Self.intValue(tokens["thoughts"])
            )
        } else if let meta = obj["usageMetadata"] as? [String: Any] {
            turn = AgentTokenCounts(
                input: Self.intValue(meta["promptTokenCount"]),
                output: Self.intValue(meta["candidatesTokenCount"]),
                cached: Self.intValue(meta["cachedContentTokenCount"]),
                reasoning: Self.intValue(meta["thoughtsTokenCount"])
            )
        }
        guard !turn.isEmpty else { return }
        result.totalTokens = result.totalTokens + turn
        result.turns.append((ts ?? fallbackDate, turn))
        if turn.input > 0 { result.lastContextTokens = turn.input }
    }

    // MARK: - Time & File Helpers

    static func nextPacificMidnight(after now: Date) -> Date {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "America/Los_Angeles") ?? .current
        let startOfToday = cal.startOfDay(for: now)
        return cal.date(byAdding: .day, value: 1, to: startOfToday) ?? now.addingTimeInterval(86_400)
    }

    static func currentPacificDayStart(for now: Date) -> Date {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "America/Los_Angeles") ?? .current
        return cal.startOfDay(for: now)
    }

    private func recentFiles(
        under directory: URL,
        matching predicate: (URL) -> Bool,
        maxAgeDays: Int,
        limit: Int
    ) -> [(URL, Date)] {
        guard fileManager.fileExists(atPath: directory.path) else { return [] }
        let cutoff = nowProvider().addingTimeInterval(-TimeInterval(maxAgeDays) * 86_400)
        guard let enumerator = fileManager.enumerator(
            at: directory,
            includingPropertiesForKeys: [.contentModificationDateKey, .isRegularFileKey],
            options: [.skipsHiddenFiles, .skipsPackageDescendants]
        ) else { return [] }

        var matches: [(URL, Date)] = []
        for case let url as URL in enumerator {
            guard predicate(url) else { continue }
            guard let vals = try? url.resourceValues(forKeys: [.contentModificationDateKey, .isRegularFileKey]),
                  vals.isRegularFile == true,
                  let mod = vals.contentModificationDate,
                  mod >= cutoff else { continue }
            matches.append((url, mod))
        }
        matches.sort { $0.1 > $1.1 }
        return Array(matches.prefix(limit))
    }

    private func readBoundedHeadAndTailLines(url: URL, headBytes: Int, tailBytes: Int) -> [String] {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return [] }
        defer { try? handle.close() }
        let fileSize = (try? handle.seekToEnd()) ?? 0
        if fileSize == 0 { return [] }

        if fileSize <= UInt64(headBytes + tailBytes) {
            try? handle.seek(toOffset: 0)
            let data = (try? handle.readToEnd()) ?? Data()
            return String(decoding: data, as: UTF8.self).components(separatedBy: "\n")
        }

        try? handle.seek(toOffset: 0)
        let head = (try? handle.read(upToCount: headBytes)) ?? Data()
        try? handle.seek(toOffset: fileSize - UInt64(tailBytes))
        let tail = (try? handle.readToEnd()) ?? Data()

        var lines = String(decoding: head, as: UTF8.self).components(separatedBy: "\n")
        if !lines.isEmpty { lines.removeLast() } // drop potentially truncated head line
        var tailLines = String(decoding: tail, as: UTF8.self).components(separatedBy: "\n")
        if !tailLines.isEmpty { tailLines.removeFirst() } // drop potentially truncated leading tail line
        lines.append(contentsOf: tailLines)
        return lines
    }

    private func readBoundedTailLines(url: URL, maxBytes: Int) -> [String] {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return [] }
        defer { try? handle.close() }
        let fileSize = (try? handle.seekToEnd()) ?? 0
        if fileSize == 0 { return [] }
        if fileSize <= UInt64(maxBytes) {
            try? handle.seek(toOffset: 0)
            let data = (try? handle.readToEnd()) ?? Data()
            return String(decoding: data, as: UTF8.self).components(separatedBy: "\n")
        }
        try? handle.seek(toOffset: fileSize - UInt64(maxBytes))
        let data = (try? handle.readToEnd()) ?? Data()
        var lines = String(decoding: data, as: UTF8.self).components(separatedBy: "\n")
        if !lines.isEmpty { lines.removeFirst() }
        return lines
    }

    private static let isoFractional: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    private static let isoPlain: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    private static func parseISO8601(_ string: String) -> Date? {
        isoFractional.date(from: string) ?? isoPlain.date(from: string)
    }

    private static func intValue(_ raw: Any?) -> Int {
        if let n = raw as? Int { return n }
        if let n = raw as? NSNumber { return n.intValue }
        return 0
    }

    private static func doubleValue(_ raw: Any?) -> Double? {
        if let n = raw as? Double { return n }
        if let n = raw as? NSNumber { return n.doubleValue }
        return nil
    }
}
