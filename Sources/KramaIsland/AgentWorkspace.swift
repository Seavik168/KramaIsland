import AppKit
import Combine
import CryptoKit
import SwiftUI

enum IslandAgent: String, CaseIterable, Identifiable {
    case codex, claude, gemini

    var id: String { rawValue }

    var name: String {
        switch self {
        case .codex: return "Codex"
        case .claude: return "Claude Code"
        case .gemini: return "Gemini CLI"
        }
    }

    var shortName: String {
        switch self {
        case .codex: return "Codex"
        case .claude: return "Claude"
        case .gemini: return "Gemini"
        }
    }

    var symbol: String {
        switch self {
        case .codex: return "terminal.fill"
        case .claude: return "sparkles"
        case .gemini: return "sparkle"
        }
    }

    var tint: Color {
        switch self {
        case .codex: return Color(red: 0.36, green: 0.88, blue: 0.68)
        case .claude: return Color(red: 0.98, green: 0.58, blue: 0.34)
        case .gemini: return Color(red: 0.42, green: 0.72, blue: 1.00)
        }
    }

    var config: String {
        "~/" + configRelativePath
    }

    var configRelativePath: String {
        switch self {
        case .codex: return ".codex/hooks.json"
        case .claude: return ".claude/settings.json"
        case .gemini: return ".gemini/settings.json"
        }
    }

    var directoryRelativePath: String {
        switch self {
        case .codex: return ".codex"
        case .claude: return ".claude"
        case .gemini: return ".gemini"
        }
    }

    var binaryNames: [String] {
        switch self {
        case .codex: return ["codex"]
        case .claude: return ["claude"]
        case .gemini: return ["gemini"]
        }
    }

    var supportsPermissionReview: Bool {
        self == .codex || self == .claude
    }

    func hookEventName(for stage: AgentStage) -> String {
        guard self == .gemini else { return stage.rawValue }
        switch stage {
        case .working: return "BeforeAgent"
        case .usingTool: return "BeforeTool"
        case .finishedTool: return "AfterTool"
        case .stopped: return "AfterAgent"
        }
    }

    func commandString(executable: String, stage: AgentStage, sessions: Bool) -> String {
        let path = "'" + executable.replacingOccurrences(of: "'", with: "'\\''") + "'"
        let flag = sessions ? "--agent-session" : "--agent-status"
        return "\(path) \(flag) \(rawValue) \(stage.rawValue)"
    }

    func reviewCommandString(executable: String) -> String {
        let path = "'" + executable.replacingOccurrences(of: "'", with: "'\\''") + "'"
        return "\(path) --agent-review \(rawValue)"
    }

    /// Keep existing status-only hooks valid. Session hooks also send a digest of the session id
    /// plus sanitized tool name and project folder basename.
    func configuration(executable: String, sessions: Bool = false, reviews: Bool = false) throws -> String {
        var hooks: [String: Any] = [:]
        for stage in AgentStage.allCases {
            let command = commandString(executable: executable, stage: stage, sessions: sessions)
            hooks[hookEventName(for: stage)] = [["hooks": [["type": "command", "command": command]]]]
        }
        if reviews && supportsPermissionReview {
            let review: [String: Any] = ["type": "command", "command": reviewCommandString(executable: executable), "timeout": 60]
            hooks["PermissionRequest"] = [["hooks": [review]]]
        }
        let data = try JSONSerialization.data(withJSONObject: ["hooks": hooks],
                                              options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        return String(decoding: data, as: UTF8.self)
    }
}

enum AgentStage: String, CaseIterable {
    case working = "UserPromptSubmit"
    case usingTool = "PreToolUse"
    case finishedTool = "PostToolUse"
    case stopped = "Stop"

    var label: String {
        switch self {
        case .working: return "Thinking"
        case .usingTool: return "Running tool"
        case .finishedTool: return "Tool finished"
        case .stopped: return "Turn finished"
        }
    }

    var isActive: Bool {
        self != .stopped
    }
}

struct AgentProgress: Equatable {
    var stage: AgentStage
    var tools: Int
    var date: Date
    var lastTool: String? = nil
    var project: String? = nil

    func updating(_ event: AgentStage, tool: String? = nil, project: String? = nil, now: Date) -> Self {
        let reset = event == .working || stage == .stopped
        let resolvedTool: String? = {
            if event == .working || event == .stopped { return nil }
            return tool ?? (reset ? nil : lastTool)
        }()
        return Self(
            stage: event,
            tools: (reset ? 0 : tools) + (event == .finishedTool ? 1 : 0),
            date: now,
            lastTool: resolvedTool,
            project: project ?? (reset ? nil : self.project)
        )
    }

    var statusSummary: String {
        switch stage {
        case .usingTool:
            if let lastTool, !lastTool.isEmpty { return "Running \(lastTool)" }
            return stage.label
        case .finishedTool:
            if let lastTool, !lastTool.isEmpty { return "Ran \(lastTool)" }
            return stage.label
        default:
            return stage.label
        }
    }
}

// MARK: - Safe Automatic Agent Discovery & Hook Merger

enum AgentConnectionStatus: Equatable {
    case connected(reviewsEnabled: Bool)
    case needsUpdate
    case detected
    case notInstalled
    case malformedConfig(String)

    var isConnected: Bool {
        if case .connected = self { return true }
        return false
    }

    var hasInstalledHooks: Bool {
        switch self {
        case .connected, .needsUpdate: return true
        default: return false
        }
    }

    var badgeText: String {
        switch self {
        case .connected: return "Connected"
        case .needsUpdate: return "Update Hook"
        case .detected: return "Detected"
        case .notInstalled: return "Not Found"
        case .malformedConfig: return "Config Error"
        }
    }
}

struct AgentProviderSnapshot: Equatable {
    var status: AgentConnectionStatus = .notInstalled
    var isProcessRunning: Bool = false
    var configExists: Bool = false
    var directoryExists: Bool = false
}

enum AgentHookInstallerError: LocalizedError, Equatable {
    case malformedConfig(String)
    case writeFailed(String)

    var errorDescription: String? {
        switch self {
        case .malformedConfig(let path): return "Existing JSON in \(path) could not be parsed. No changes were written."
        case .writeFailed(let detail): return detail
        }
    }
}

/// Safely discovers installed coding agents on this Mac and merges/removes only KramaIsland's
/// hook entries in each provider's JSON configuration while preserving all other user settings
/// and third-party hooks (e.g. NotchNook, Notchy, plugins, MCP servers, permissions).
struct AgentHookInstaller {
    let homeDirectory: URL
    let fileManager: FileManager

    init(homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser, fileManager: FileManager = .default) {
        self.homeDirectory = homeDirectory
        self.fileManager = fileManager
    }

    func configURL(for provider: IslandAgent) -> URL {
        homeDirectory.appendingPathComponent(provider.configRelativePath, isDirectory: false)
    }

    func directoryURL(for provider: IslandAgent) -> URL {
        homeDirectory.appendingPathComponent(provider.directoryRelativePath, isDirectory: true)
    }

    func isInstalled(_ provider: IslandAgent) -> Bool {
        if fileManager.fileExists(atPath: directoryURL(for: provider).path) { return true }
        let searchBins = [
            homeDirectory.appendingPathComponent(".local/bin"),
            homeDirectory.appendingPathComponent(".npm-global/bin"),
            URL(fileURLWithPath: "/opt/homebrew/bin", isDirectory: true),
            URL(fileURLWithPath: "/usr/local/bin", isDirectory: true),
        ]
        for binDir in searchBins {
            for name in provider.binaryNames {
                let candidate = binDir.appendingPathComponent(name).path
                if fileManager.isExecutableFile(atPath: candidate) { return true }
            }
        }
        return false
    }

    /// Inspects a provider's local installation and hook state without mutating disk.
    func inspect(provider: IslandAgent, executable: String, sessions: Bool, reviews: Bool) -> AgentProviderSnapshot {
        let dirExists = fileManager.fileExists(atPath: directoryURL(for: provider).path)
        let url = configURL(for: provider)
        let cfgExists = fileManager.fileExists(atPath: url.path)
        let installed = dirExists || cfgExists || isInstalled(provider)

        guard cfgExists else {
            return AgentProviderSnapshot(
                status: installed ? .detected : .notInstalled,
                isProcessRunning: false,
                configExists: false,
                directoryExists: dirExists
            )
        }

        guard let data = try? Data(contentsOf: url) else {
            return AgentProviderSnapshot(
                status: .malformedConfig("Could not read \(provider.config)"),
                isProcessRunning: false,
                configExists: true,
                directoryExists: dirExists
            )
        }

        if data.trimmingWhitespace.isEmpty {
            return AgentProviderSnapshot(
                status: .detected,
                isProcessRunning: false,
                configExists: true,
                directoryExists: dirExists
            )
        }

        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            return AgentProviderSnapshot(
                status: .malformedConfig("Invalid JSON in \(provider.config)"),
                isProcessRunning: false,
                configExists: true,
                directoryExists: dirExists
            )
        }

        let hooks = root["hooks"] as? [String: Any] ?? [:]
        var exactMatches = 0
        var anyKramaHook = false

        for stage in AgentStage.allCases {
            let eventName = provider.hookEventName(for: stage)
            let expected = provider.commandString(executable: executable, stage: stage, sessions: sessions)
            let commands = Self.extractCommands(from: hooks[eventName])
            if commands.contains(expected) {
                exactMatches += 1
                anyKramaHook = true
            } else if commands.contains(where: { Self.isKramaHookCommand($0, provider: provider) }) {
                anyKramaHook = true
            }
        }

        let reviewCommands = Self.extractCommands(from: hooks["PermissionRequest"])
        let expectedReview = provider.reviewCommandString(executable: executable)
        let hasExactReview = reviewCommands.contains(expectedReview)
        let hasAnyReview = reviewCommands.contains(where: { Self.isKramaHookCommand($0, provider: provider) })
        if hasAnyReview { anyKramaHook = true }

        let wantsReview = reviews && provider.supportsPermissionReview
        let reviewMatches = wantsReview ? hasExactReview : !hasAnyReview

        let status: AgentConnectionStatus
        if exactMatches == AgentStage.allCases.count && reviewMatches {
            status = .connected(reviewsEnabled: hasExactReview)
        } else if anyKramaHook {
            status = .needsUpdate
        } else {
            status = installed ? .detected : .notInstalled
        }

        return AgentProviderSnapshot(
            status: status,
            isProcessRunning: false,
            configExists: true,
            directoryExists: dirExists
        )
    }

    /// Surgically merges KramaIsland hooks into the provider's JSON config, preserving every
    /// unrelated top-level setting and every third-party hook entry.
    @discardableResult
    func connect(provider: IslandAgent, executable: String, sessions: Bool, reviews: Bool) throws -> AgentConnectionStatus {
        let url = configURL(for: provider)
        var root = try loadRootObject(at: url, displayPath: provider.config)

        var hooks = (root["hooks"] as? [String: Any]) ?? [:]

        // Strip any prior KramaIsland entries first so path changes or flag changes stay clean and idempotent.
        hooks = Self.removingKramaEntries(from: hooks, provider: provider)

        for stage in AgentStage.allCases {
            let eventName = provider.hookEventName(for: stage)
            let command = provider.commandString(executable: executable, stage: stage, sessions: sessions)
            var entries = (hooks[eventName] as? [[String: Any]]) ?? []
            entries.append(["hooks": [["type": "command", "command": command]]])
            hooks[eventName] = entries
        }

        let installReview = reviews && provider.supportsPermissionReview
        if installReview {
            let reviewEntry: [String: Any] = [
                "type": "command",
                "command": provider.reviewCommandString(executable: executable),
                "timeout": 60,
            ]
            var entries = (hooks["PermissionRequest"] as? [[String: Any]]) ?? []
            entries.append(["hooks": [reviewEntry]])
            hooks["PermissionRequest"] = entries
        }

        root["hooks"] = hooks
        try writeRootObject(root, to: url)
        return .connected(reviewsEnabled: installReview)
    }

    /// Removes ONLY KramaIsland's hook entries from the provider's JSON config, keeping all
    /// other user settings and third-party hooks intact.
    func disconnect(provider: IslandAgent) throws {
        let url = configURL(for: provider)
        guard fileManager.fileExists(atPath: url.path) else { return }
        var root = try loadRootObject(at: url, displayPath: provider.config)
        guard let existingHooks = root["hooks"] as? [String: Any] else { return }

        let cleaned = Self.removingKramaEntries(from: existingHooks, provider: provider)
        if cleaned.isEmpty {
            root.removeValue(forKey: "hooks")
        } else {
            root["hooks"] = cleaned
        }
        try writeRootObject(root, to: url)
    }

    // MARK: - JSON Helpers

    private func loadRootObject(at url: URL, displayPath: String) throws -> [String: Any] {
        guard fileManager.fileExists(atPath: url.path) else { return [:] }
        let data = try Data(contentsOf: url)
        if data.trimmingWhitespace.isEmpty { return [:] }
        guard let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            throw AgentHookInstallerError.malformedConfig(displayPath)
        }
        return object
    }

    private func writeRootObject(_ root: [String: Any], to url: URL) throws {
        do {
            let dir = url.deletingLastPathComponent()
            try fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
            // Keep a one-time backup of the user's pre-KramaIsland config if one does not already exist.
            if fileManager.fileExists(atPath: url.path) {
                let backup = url.appendingPathExtension("kramaisland.bak")
                if !fileManager.fileExists(atPath: backup.path) {
                    try? fileManager.copyItem(at: url, to: backup)
                }
            }
            let data = try JSONSerialization.data(
                withJSONObject: root,
                options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
            )
            var output = data
            output.append(0x0A) // trailing newline
            try output.write(to: url, options: .atomic)
        } catch {
            throw AgentHookInstallerError.writeFailed(error.localizedDescription)
        }
    }

    static func isKramaHookCommand(_ command: String, provider: IslandAgent) -> Bool {
        let markers = [
            "--agent-status \(provider.rawValue)",
            "--agent-session \(provider.rawValue)",
            "--agent-review \(provider.rawValue)",
        ]
        return markers.contains(where: { command.contains($0) })
    }

    private static func extractCommands(from eventValue: Any?) -> [String] {
        guard let groups = eventValue as? [[String: Any]] else { return [] }
        var out: [String] = []
        for group in groups {
            guard let inner = group["hooks"] as? [[String: Any]] else { continue }
            for hook in inner {
                if let cmd = hook["command"] as? String { out.append(cmd) }
            }
        }
        return out
    }

    private static func removingKramaEntries(from hooks: [String: Any], provider: IslandAgent) -> [String: Any] {
        var result = hooks
        for (eventName, rawValue) in hooks {
            guard let groups = rawValue as? [[String: Any]] else { continue }
            var keptGroups: [[String: Any]] = []
            for var group in groups {
                guard let inner = group["hooks"] as? [[String: Any]] else {
                    keptGroups.append(group)
                    continue
                }
                let keptInner = inner.filter { hook in
                    guard let cmd = hook["command"] as? String else { return true }
                    return !isKramaHookCommand(cmd, provider: provider)
                }
                if !keptInner.isEmpty {
                    group["hooks"] = keptInner
                    keptGroups.append(group)
                }
            }
            if keptGroups.isEmpty {
                result.removeValue(forKey: eventName)
            } else {
                result[eventName] = keptGroups
            }
        }
        return result
    }
}

private extension Data {
    var trimmingWhitespace: Data {
        guard let text = String(data: self, encoding: .utf8) else { return self }
        return Data(text.trimmingCharacters(in: .whitespacesAndNewlines).utf8)
    }
}

// MARK: - Live Agent Feed & Auto-Connect Coordinator

/// Ephemeral, informational events + automatic local hook synchronization for installed coding agents.
final class AgentFeed: ObservableObject {
    static let notification = Notification.Name("com.kramaisland.agent.progress")
    private static let autoConnectKey = "agentAutoConnect"
    private static let separateSessionsKey = "agentSeparateSessions"
    private static let reviewEnabledKey = "agentReviewEnabled"
    private static let disconnectedKey = "agentDisconnectedProviders"

    @Published private(set) var progress: [IslandAgent: AgentProgress] = [:]
    @Published private(set) var sessions: [AgentSession] = []
    @Published private(set) var usage: [Date: AgentDay] = [:]
    @Published private(set) var snapshots: [IslandAgent: AgentProviderSnapshot] = [:]
    @Published private(set) var telemetry: [IslandAgent: AgentUsageSnapshot] = [:]
    @Published private(set) var lastTelemetryRefresh: Date?
    @Published private(set) var lastSyncMessage: String?
    @Published private(set) var isSyncing = false

    var onTurnFinished: ((IslandAgent, Int) -> Void)?
    private var observer: NSObjectProtocol?
    private let installer: AgentHookInstaller
    private let telemetryScanner: AgentTelemetryScanner
    private let defaults: UserDefaults
    private let ioQueue = DispatchQueue(label: "KramaIsland.agentConnector", qos: .utility)
    private var pendingTelemetryRefresh: DispatchWorkItem?

    init(
        installer: AgentHookInstaller = AgentHookInstaller(),
        telemetryScanner: AgentTelemetryScanner = AgentTelemetryScanner(),
        defaults: UserDefaults = .standard
    ) {
        self.installer = installer
        self.telemetryScanner = telemetryScanner
        self.defaults = defaults
    }

    var isAutoConnectEnabled: Bool {
        get { defaults.object(forKey: Self.autoConnectKey) as? Bool ?? true }
        set {
            defaults.set(newValue, forKey: Self.autoConnectKey)
            objectWillChange.send()
            if newValue { autoConnectDetectedProviders() }
        }
    }

    var isSeparateSessionsEnabled: Bool {
        get { defaults.object(forKey: Self.separateSessionsKey) as? Bool ?? true }
        set {
            defaults.set(newValue, forKey: Self.separateSessionsKey)
            objectWillChange.send()
            syncConnectedHooks()
        }
    }

    var isReviewEnabled: Bool {
        get { defaults.bool(forKey: Self.reviewEnabledKey) }
        set {
            defaults.set(newValue, forKey: Self.reviewEnabledKey)
            objectWillChange.send()
            syncConnectedHooks()
        }
    }

    private var disconnectedProviders: Set<String> {
        get { Set(defaults.stringArray(forKey: Self.disconnectedKey) ?? []) }
        set { defaults.set(Array(newValue).sorted(), forKey: Self.disconnectedKey) }
    }

    var connectedCount: Int {
        snapshots.values.filter { $0.status.isConnected }.count
    }

    var activeSessionCount: Int {
        sessions.filter { $0.progress.stage.isActive }.count
    }

    var detectedUnconnectedProviders: [IslandAgent] {
        IslandAgent.allCases.filter { provider in
            guard let snap = snapshots[provider] else { return false }
            return snap.status == .detected || snap.status == .needsUpdate
        }
    }

    var totalTodayTokens: Int {
        telemetry.values.reduce(0) { $0 + $1.todayTokens.total }
    }

    var totalWeekTokens: Int {
        telemetry.values.reduce(0) { $0 + $1.weekTokens.total }
    }

    var combinedWeekBreakdown: AgentTokenCounts {
        telemetry.values.reduce(AgentTokenCounts()) { $0 + $1.weekTokens }
    }

    var combinedDailyTokens: [Date: Int] {
        var totals: [Date: Int] = [:]
        for snap in telemetry.values {
            for (day, count) in snap.dailyTokens {
                totals[day, default: 0] += count
            }
        }
        return totals
    }

    func soonestActiveReset(now: Date = Date()) -> (provider: IslandAgent, quota: AgentQuotaWindow)? {
        var candidates: [(IslandAgent, AgentQuotaWindow, Date)] = []
        for provider in IslandAgent.allCases {
            guard let usage = telemetry[provider], let quota = usage.primaryQuota, let resetsAt = quota.resetsAt, resetsAt > now else {
                continue
            }
            // Prefer quotas backed by exact provider limits or active window/today usage.
            let hasUsage = quota.isExactFromProvider || !usage.windowTokens.isEmpty || !usage.todayTokens.isEmpty
            guard hasUsage else { continue }
            candidates.append((provider, quota, resetsAt))
        }
        guard let earliest = candidates.min(by: { $0.2 < $1.2 }) else { return nil }
        return (earliest.0, earliest.1)
    }

    var resolvedExecutablePath: String? {
        guard let path = Bundle.main.executableURL?.path, !path.isEmpty else { return nil }
        return path
    }

    private var canAutoMutateUserConfigs: Bool {
        let env = ProcessInfo.processInfo.environment
        if env["KRAMAISLAND_DEMO"] == "1" || env["XCTestConfigurationFilePath"] != nil { return false }
        guard let path = resolvedExecutablePath else { return false }
        // Only auto-write user configs when running a real packaged .app bundle (never transient .build/ debug runs).
        return path.contains(".app/Contents/MacOS/")
    }

    // MARK: - CLI Hook Event Sender

    static func post(arguments: [String]) {
        guard arguments.count == 4, let provider = IslandAgent(rawValue: arguments[2]),
              let stage = AgentStage(rawValue: arguments[3]) else { return }
        var info: [String: String] = ["stage": stage.rawValue]
        if arguments[1] == "--agent-session", isatty(STDIN_FILENO) == 0,
           let data = readEvent(from: .standardInput, maximum: 8_388_608) {
            if let token = sessionToken(from: data) { info["session"] = token }
            let meta = eventMetadata(from: data)
            if let tool = meta.tool { info["tool"] = tool }
            if let project = meta.project { info["project"] = project }
        }
        DistributedNotificationCenter.default().postNotificationName(
            notification,
            object: provider.rawValue,
            userInfo: info,
            deliverImmediately: true
        )
        if provider == .gemini {
            FileHandle.standardOutput.write(Data("{}\n".utf8))
        }
    }

    // Pipe reads can be shorter than the complete event. Bound memory and wait for EOF.
    static func readEvent(from stream: FileHandle, maximum: Int) -> Data? {
        var data = Data()
        do {
            while let chunk = try stream.read(upToCount: min(64 * 1024, maximum - data.count + 1)), !chunk.isEmpty {
                data.append(chunk)
                if data.count > maximum { return nil }
            }
            return data
        } catch { return nil }
    }

    static func sessionToken(from data: Data) -> String? {
        struct Input: Decodable { let session_id: String }
        guard data.count <= 8_388_608, let id = try? JSONDecoder().decode(Input.self, from: data).session_id,
              !id.isEmpty, id.utf8.count < 1024 else { return nil }
        return SHA256.hash(data: Data(id.utf8)).prefix(8).map { String(format: "%02x", $0) }.joined()
    }

    /// Extracts strictly non-sensitive metadata (sanitized tool name & workspace folder basename).
    /// Never retains tool arguments, prompts, file contents, or full filesystem paths.
    static func eventMetadata(from data: Data) -> (tool: String?, project: String?) {
        struct Input: Decodable {
            let tool_name: String?
            let cwd: String?
        }
        guard data.count <= 8_388_608, let decoded = try? JSONDecoder().decode(Input.self, from: data) else {
            return (nil, nil)
        }
        let tool = sanitizeLabel(decoded.tool_name, limit: 28)
        let folderName = decoded.cwd.flatMap { raw -> String? in
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return nil }
            let name = URL(fileURLWithPath: trimmed).lastPathComponent
            return (name.isEmpty || name == "/") ? nil : name
        }
        let project = sanitizeLabel(folderName, limit: 36)
        return (tool, project)
    }

    private static func sanitizeLabel(_ raw: String?, limit: Int) -> String? {
        guard let raw else { return nil }
        let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty,
              !cleaned.unicodeScalars.contains(where: { $0.properties.isBidiControl || $0.properties.isDefaultIgnorableCodePoint || CharacterSet.controlCharacters.contains($0) })
        else { return nil }
        let safe = String(cleaned.prefix(limit))
        return safe.isEmpty ? nil : safe
    }

    // MARK: - Lifecycle & Discovery

    func start() {
        if observer == nil {
            observer = DistributedNotificationCenter.default().addObserver(
                forName: Self.notification,
                object: nil,
                queue: .main
            ) { [weak self] event in
                guard let name = event.object as? String, let provider = IslandAgent(rawValue: name),
                      let raw = event.userInfo?["stage"] as? String, let stage = AgentStage(rawValue: raw) else { return }
                let value = event.userInfo?["session"] as? String
                let token = value.flatMap { $0.utf8.count == 16 && $0.allSatisfy(\.isHexDigit) ? $0 : nil }
                let tool = Self.sanitizeLabel(event.userInfo?["tool"] as? String, limit: 28)
                let project = Self.sanitizeLabel(event.userInfo?["project"] as? String, limit: 36)
                self?.receive(provider, stage: stage, session: token, tool: tool, project: project)
            }
        }
        refreshConnections(allowAutoConnect: true)
    }

    func refreshConnections(allowAutoConnect: Bool = false) {
        let demo = ProcessInfo.processInfo.environment["KRAMAISLAND_DEMO"] == "1"
        if demo {
            snapshots = [
                .codex: AgentProviderSnapshot(status: .connected(reviewsEnabled: false), isProcessRunning: true, configExists: true, directoryExists: true),
                .claude: AgentProviderSnapshot(status: .connected(reviewsEnabled: false), isProcessRunning: false, configExists: true, directoryExists: true),
                .gemini: AgentProviderSnapshot(status: .detected, isProcessRunning: false, configExists: true, directoryExists: true),
            ]
            telemetry = AgentTelemetryScanner.demoSnapshots()
            lastTelemetryRefresh = Date()
            return
        }

        let executable = resolvedExecutablePath ?? "/Applications/KramaIsland.app/Contents/MacOS/KramaIsland"
        let sessionsEnabled = isSeparateSessionsEnabled
        let reviewsEnabled = isReviewEnabled
        let autoEnabled = allowAutoConnect && isAutoConnectEnabled && canAutoMutateUserConfigs
        let optedOut = disconnectedProviders
        let installer = self.installer
        let scanner = self.telemetryScanner

        ioQueue.async { [weak self] in
            let running = Self.detectRunningAgents()
            let scannedTelemetry = scanner.scanAll()
            var next: [IslandAgent: AgentProviderSnapshot] = [:]
            var autoConnectedNames: [String] = []

            for provider in IslandAgent.allCases {
                var snap = installer.inspect(
                    provider: provider,
                    executable: executable,
                    sessions: sessionsEnabled,
                    reviews: reviewsEnabled
                )
                snap.isProcessRunning = running.contains(provider)

                if autoEnabled,
                   !optedOut.contains(provider.rawValue),
                   (snap.status == .detected || snap.status == .needsUpdate) {
                    if let updated = try? installer.connect(
                        provider: provider,
                        executable: executable,
                        sessions: sessionsEnabled,
                        reviews: reviewsEnabled
                    ) {
                        snap.status = updated
                        snap.configExists = true
                        snap.directoryExists = true
                        autoConnectedNames.append(provider.name)
                    }
                }
                next[provider] = snap
            }

            DispatchQueue.main.async {
                guard let self else { return }
                self.snapshots = next
                self.telemetry = scannedTelemetry
                self.lastTelemetryRefresh = Date()
                if !autoConnectedNames.isEmpty {
                    self.flashStatus("Auto-connected \(autoConnectedNames.joined(separator: ", "))")
                }
            }
        }
    }

    func refreshTelemetry() {
        let demo = ProcessInfo.processInfo.environment["KRAMAISLAND_DEMO"] == "1"
        if demo {
            telemetry = AgentTelemetryScanner.demoSnapshots()
            lastTelemetryRefresh = Date()
            return
        }
        let scanner = self.telemetryScanner
        ioQueue.async { [weak self] in
            let scanned = scanner.scanAll()
            DispatchQueue.main.async {
                guard let self else { return }
                self.telemetry = scanned
                self.lastTelemetryRefresh = Date()
            }
        }
    }

    private func scheduleDebouncedTelemetryRefresh() {
        guard ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil else { return }
        pendingTelemetryRefresh?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.refreshTelemetry()
        }
        pendingTelemetryRefresh = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5, execute: work)
    }

    func autoConnectDetectedProviders() {
        refreshConnections(allowAutoConnect: true)
    }

    func connectAllDetected() {
        let executable = resolvedExecutablePath ?? "/Applications/KramaIsland.app/Contents/MacOS/KramaIsland"
        let sessionsEnabled = isSeparateSessionsEnabled
        let reviewsEnabled = isReviewEnabled
        let installer = self.installer
        isSyncing = true

        // Clear explicit opt-outs when the user triggers Connect All.
        disconnectedProviders = []

        ioQueue.async { [weak self] in
            let running = Self.detectRunningAgents()
            var next: [IslandAgent: AgentProviderSnapshot] = [:]
            var connected: [String] = []
            var firstError: String?

            for provider in IslandAgent.allCases {
                var snap = installer.inspect(
                    provider: provider,
                    executable: executable,
                    sessions: sessionsEnabled,
                    reviews: reviewsEnabled
                )
                snap.isProcessRunning = running.contains(provider)
                if snap.status == .detected || snap.status == .needsUpdate {
                    do {
                        snap.status = try installer.connect(
                            provider: provider,
                            executable: executable,
                            sessions: sessionsEnabled,
                            reviews: reviewsEnabled
                        )
                        snap.configExists = true
                        snap.directoryExists = true
                        connected.append(provider.name)
                    } catch {
                        firstError = error.localizedDescription
                    }
                }
                next[provider] = snap
            }

            DispatchQueue.main.async {
                guard let self else { return }
                self.isSyncing = false
                self.snapshots = next
                if let firstError {
                    self.flashStatus(firstError)
                } else if !connected.isEmpty {
                    Feedback.tap()
                    self.flashStatus("Connected \(connected.joined(separator: ", "))")
                }
            }
        }
    }

    func connect(_ provider: IslandAgent) {
        let executable = resolvedExecutablePath ?? "/Applications/KramaIsland.app/Contents/MacOS/KramaIsland"
        let sessionsEnabled = isSeparateSessionsEnabled
        let reviewsEnabled = isReviewEnabled
        let installer = self.installer

        var optedOut = disconnectedProviders
        optedOut.remove(provider.rawValue)
        disconnectedProviders = optedOut
        isSyncing = true

        ioQueue.async { [weak self] in
            do {
                let status = try installer.connect(
                    provider: provider,
                    executable: executable,
                    sessions: sessionsEnabled,
                    reviews: reviewsEnabled
                )
                let running = Self.detectRunningAgents().contains(provider)
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.isSyncing = false
                    self.snapshots[provider] = AgentProviderSnapshot(
                        status: status,
                        isProcessRunning: running,
                        configExists: true,
                        directoryExists: true
                    )
                    Feedback.tap()
                    self.flashStatus("\(provider.name) connected")
                }
            } catch {
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.isSyncing = false
                    self.flashStatus(error.localizedDescription)
                }
            }
        }
    }

    func disconnect(_ provider: IslandAgent) {
        let executable = resolvedExecutablePath ?? "/Applications/KramaIsland.app/Contents/MacOS/KramaIsland"
        let sessionsEnabled = isSeparateSessionsEnabled
        let reviewsEnabled = isReviewEnabled
        let installer = self.installer

        var optedOut = disconnectedProviders
        optedOut.insert(provider.rawValue)
        disconnectedProviders = optedOut
        isSyncing = true

        ioQueue.async { [weak self] in
            do {
                try installer.disconnect(provider: provider)
                var snap = installer.inspect(
                    provider: provider,
                    executable: executable,
                    sessions: sessionsEnabled,
                    reviews: reviewsEnabled
                )
                snap.isProcessRunning = Self.detectRunningAgents().contains(provider)
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.isSyncing = false
                    self.snapshots[provider] = snap
                    Feedback.tap()
                    self.flashStatus("\(provider.name) disconnected")
                }
            } catch {
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.isSyncing = false
                    self.flashStatus(error.localizedDescription)
                }
            }
        }
    }

    /// Re-syncs already-connected hooks whenever session or permission-review options change.
    func syncConnectedHooks() {
        guard canAutoMutateUserConfigs else {
            refreshConnections(allowAutoConnect: false)
            return
        }
        let executable = resolvedExecutablePath ?? "/Applications/KramaIsland.app/Contents/MacOS/KramaIsland"
        let sessionsEnabled = isSeparateSessionsEnabled
        let reviewsEnabled = isReviewEnabled
        let installer = self.installer

        ioQueue.async { [weak self] in
            let running = Self.detectRunningAgents()
            var next: [IslandAgent: AgentProviderSnapshot] = [:]
            for provider in IslandAgent.allCases {
                var snap = installer.inspect(
                    provider: provider,
                    executable: executable,
                    sessions: sessionsEnabled,
                    reviews: reviewsEnabled
                )
                snap.isProcessRunning = running.contains(provider)
                if snap.status.hasInstalledHooks {
                    if let updated = try? installer.connect(
                        provider: provider,
                        executable: executable,
                        sessions: sessionsEnabled,
                        reviews: reviewsEnabled
                    ) {
                        snap.status = updated
                    }
                }
                next[provider] = snap
            }
            DispatchQueue.main.async { self?.snapshots = next }
        }
    }

    func revealConfig(for provider: IslandAgent) {
        let url = installer.configURL(for: provider)
        if FileManager.default.fileExists(atPath: url.path) {
            NSWorkspace.shared.activateFileViewerSelecting([url])
        } else {
            let dir = installer.directoryURL(for: provider)
            if FileManager.default.fileExists(atPath: dir.path) {
                NSWorkspace.shared.open(dir)
            }
        }
    }

    private func flashStatus(_ message: String) {
        lastSyncMessage = message
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.2) { [weak self] in
            if self?.lastSyncMessage == message { self?.lastSyncMessage = nil }
        }
    }

    /// Lightweight process scan off the main thread to badge running local coding agents.
    private static func detectRunningAgents() -> Set<IslandAgent> {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/bin/ps")
        proc.arguments = ["-axo", "comm,args"]
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = FileHandle.nullDevice
        do {
            try proc.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            proc.waitUntilExit()
            guard let text = String(data: data, encoding: .utf8) else { return [] }
            let lower = text.lowercased()
            var found = Set<IslandAgent>()
            if lower.contains("/codex") || lower.contains("codex ") { found.insert(.codex) }
            if lower.contains("/claude") || lower.contains("claude-code") { found.insert(.claude) }
            if lower.contains("/gemini") || lower.contains("gemini-cli") { found.insert(.gemini) }
            return found
        } catch {
            return []
        }
    }

    // MARK: - Live Event Handling

    func receive(
        _ provider: IslandAgent,
        stage: AgentStage,
        session: String? = nil,
        tool: String? = nil,
        project: String? = nil,
        now: Date = Date()
    ) {
        let key = provider.rawValue + "-" + (session ?? "default")
        let previous = sessions.first { $0.id == key }
        if previous?.progress.stage == .stopped && stage == .stopped { return }
        let current = (previous?.progress ?? AgentProgress(stage: .working, tools: 0, date: now))
            .updating(stage, tool: tool, project: project, now: now)
        let start = stage == .working || previous?.progress.stage == .stopped ? now : previous?.started ?? now
        let row = AgentSession(id: key, provider: provider, token: session, started: start, progress: current)
        sessions = [row] + sessions.filter { $0.id != key }.prefix(31)
        progress[provider] = current
        let today = Calendar.current.startOfDay(for: now)
        let cutoff = Calendar.current.date(byAdding: .day, value: -6, to: today) ?? today
        usage = usage.filter { $0.key >= cutoff }
        if stage == .finishedTool {
            usage[today, default: AgentDay()].tools += 1
            scheduleDebouncedTelemetryRefresh()
        }
        if stage == .stopped {
            usage[today, default: AgentDay()].turns += 1
            onTurnFinished?(provider, current.tools)
            scheduleDebouncedTelemetryRefresh()
        }
    }

    func archive(_ id: String) {
        guard let row = sessions.first(where: { $0.id == id }), row.progress.stage == .stopped else { return }
        sessions.removeAll { $0.id == id }
        progress[row.provider] = sessions.first { $0.provider == row.provider }?.progress
    }

    func clear() { progress = [:]; sessions = []; usage = [:] }

    deinit {
        pendingTelemetryRefresh?.cancel()
        if let observer { DistributedNotificationCenter.default().removeObserver(observer) }
    }
}

// MARK: - Smoked Liquid Glass Agents Workspace UI

struct AgentWorkspace: View {
    @ObservedObject var feed: AgentFeed

    enum Page: String, CaseIterable {
        case live = "Live"
        case activity = "Activity"
        case connect = "Connect"
    }

    @State private var page: Page
    @State private var copied: IslandAgent?
    @State private var now = Date()
    @Namespace private var tabMotion
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let resetClock = Timer.publish(every: 30, on: .main, in: .common).autoconnect()

    init(feed: AgentFeed, initialPage: Page = .live) {
        self.feed = feed
        _page = State(initialValue: initialPage)
    }

    private var todayStats: AgentDay {
        feed.usage[Calendar.current.startOfDay(for: Date())] ?? AgentDay()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            headerBar

            if let message = feed.lastSyncMessage {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(UI.semanticPositive)
                    Text(message)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(UI.primaryText.opacity(0.90))
                        .lineLimit(1)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(UI.glassTileGradient(active: false, hovering: false), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(UI.tileEdge, lineWidth: 0.6))
                .transition(.opacity)
            }

            switch page {
            case .live:
                liveOverview
            case .activity:
                AgentActivity(feed: feed)
            case .connect:
                connectWorkspace
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 4)
        .animation(reduceMotion || Motion.reduce ? nil : Motion.quick, value: page)
        .animation(reduceMotion || Motion.reduce ? nil : Motion.quick, value: feed.lastSyncMessage)
        .onReceive(resetClock) { now = $0 }
        .onAppear {
            now = Date()
            feed.refreshConnections(allowAutoConnect: true)
        }
    }

    // MARK: - Header & Frosted Segmented Tabs

    private var headerBar: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    Text("Agents")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(UI.primaryText)
                        .fixedSize(horizontal: true, vertical: false)
                    headerStatusPill
                        .fixedSize(horizontal: true, vertical: false)
                }
                Spacer(minLength: 6)
                segmentedTabs(horizontalPadding: 10)
                    .fixedSize(horizontal: true, vertical: false)
                refreshButton
            }

            HStack(spacing: 6) {
                Text("Agents")
                    .font(.system(size: 14.5, weight: .semibold))
                    .foregroundStyle(UI.primaryText)
                    .fixedSize(horizontal: true, vertical: false)
                Spacer(minLength: 4)
                segmentedTabs(horizontalPadding: 7.5)
                    .fixedSize(horizontal: true, vertical: false)
                refreshButton
            }
        }
    }

    private var refreshButton: some View {
        IconButton(
            symbol: "arrow.clockwise",
            size: 24,
            help: "Refresh AI models, token usage, and quota resets"
        ) {
            Feedback.tap()
            now = Date()
            feed.refreshConnections(allowAutoConnect: false)
        }
    }

    private var headerStatusPill: some View {
        let active = feed.activeSessionCount
        let connected = feed.connectedCount
        let dotColor: Color = active > 0 ? UI.info : (connected > 0 ? UI.semanticPositive : UI.tertiaryText)
        let text: String = {
            if active > 0 { return "\(active) Active" }
            if connected > 0 { return "\(connected) Connected" }
            let pending = feed.detectedUnconnectedProviders.count
            return pending > 0 ? "\(pending) Detected" : "Ready"
        }()

        return CompactStatusPill(text: text, dotColor: dotColor, emphasized: active > 0 || connected > 0)
    }

    private func segmentedTabs(horizontalPadding: CGFloat) -> some View {
        HStack(spacing: 2) {
            ForEach(Page.allCases, id: \.self) { tab in
                let selected = page == tab
                Button {
                    Feedback.tap()
                    page = tab
                } label: {
                    Text(tab.rawValue)
                        .font(.system(size: 10.5, weight: selected ? .semibold : .medium))
                        .foregroundStyle(selected ? UI.primaryText : UI.secondaryText)
                        .fixedSize(horizontal: true, vertical: false)
                        .padding(.horizontal, horizontalPadding)
                        .frame(height: 24)
                        .background {
                            if selected {
                                Capsule()
                                    .fill(UI.glassTileGradient(active: true, hovering: false))
                                    .overlay(Capsule().strokeBorder(UI.tileActiveEdge, lineWidth: 0.6))
                                    .matchedGeometryEffect(id: "agentPage", in: tabMotion)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(MonoPressableButtonStyle())
            }
        }
        .padding(2.5)
        .background(UI.insetSurfaceFill, in: Capsule())
        .overlay(Capsule().strokeBorder(UI.insetSurfaceEdge, lineWidth: 0.65))
    }

    // MARK: - Live Progress, Token Usage & Quota Overview

    private var liveOverview: some View {
        VStack(alignment: .leading, spacing: 8) {
            let todayTokens = feed.totalTodayTokens
            let soonestReset = feed.soonestActiveReset(now: now)
            if todayTokens > 0 || soonestReset != nil {
                telemetrySummaryStrip(todayTokens: todayTokens, soonestReset: soonestReset)
            }

            let unconnected = feed.detectedUnconnectedProviders
            if unconnected.count > 1 {
                HStack(spacing: 8) {
                    Image(systemName: "bolt.horizontal.circle.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(UI.info)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("\(unconnected.count) agents ready to connect")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(UI.primaryText)
                            .lineLimit(1)
                        Text(unconnected.map(\.name).joined(separator: " · "))
                            .font(.system(size: 9.5, weight: .medium))
                            .foregroundStyle(UI.secondaryText)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    PillButton(
                        title: feed.isSyncing ? "Connecting…" : "Connect All",
                        symbol: "link",
                        prominent: true,
                        small: true,
                        help: "Automatically add KramaIsland hooks to detected coding agents"
                    ) {
                        feed.connectAllDetected()
                    }
                    .disabled(feed.isSyncing)
                }
                .islandCard(padding: 9, tint: UI.info)
            }

            ForEach(IslandAgent.allCases) { provider in
                liveProviderCard(provider)
            }

            if !feed.sessions.isEmpty || !feed.usage.isEmpty {
                HStack(spacing: 8) {
                    Text("Session hooks · \(todayStats.tools) \(todayStats.tools == 1 ? "tool" : "tools") · \(todayStats.turns) \(todayStats.turns == 1 ? "turn" : "turns")")
                        .font(.system(size: 10, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(UI.tertiaryText)
                    Spacer()
                    Button {
                        Feedback.tap()
                        feed.clear()
                    } label: {
                        Text("Clear")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(UI.secondaryText)
                    }
                    .buttonStyle(MonoPressableButtonStyle())
                    .help("Clear in-memory agent activity for this session")
                }
                .padding(.horizontal, 4)
                .padding(.top, 1)
            }
        }
    }

    private func telemetrySummaryStrip(
        todayTokens: Int,
        soonestReset: (provider: IslandAgent, quota: AgentQuotaWindow)?
    ) -> some View {
        let weekTokens = feed.totalWeekTokens
        return ViewThatFits(in: .horizontal) {
            summaryStripRow(todayTokens: todayTokens, weekTokens: weekTokens, soonestReset: soonestReset, compact: false)
            summaryStripRow(todayTokens: todayTokens, weekTokens: weekTokens, soonestReset: soonestReset, compact: true)
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 7.5)
        .background(UI.insetSurfaceFill, in: RoundedRectangle(cornerRadius: UI.tileRadius + 2, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: UI.tileRadius + 2, style: .continuous)
                .strokeBorder(UI.insetSurfaceEdge, lineWidth: 0.65)
        )
    }

    private func summaryStripRow(
        todayTokens: Int,
        weekTokens: Int,
        soonestReset: (provider: IslandAgent, quota: AgentQuotaWindow)?,
        compact: Bool
    ) -> some View {
        HStack(spacing: compact ? 8 : 10) {
            HStack(spacing: 6) {
                Image(systemName: "gauge.with.dots.needle.33percent")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(UI.info)
                VStack(alignment: .leading, spacing: 0.5) {
                    Text("TODAY")
                        .font(.system(size: 8.5, weight: .semibold))
                        .tracking(0.55)
                        .foregroundStyle(UI.tertiaryText)
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text(todayTokens > 0 ? "\(AgentTokenFormatter.compact(todayTokens)) tok" : "0 tok")
                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(UI.primaryText)
                            .fixedSize(horizontal: true, vertical: false)
                        if !compact && weekTokens > todayTokens {
                            Text("· \(AgentTokenFormatter.compact(weekTokens)) 7d")
                                .font(.system(size: 9.5, weight: .medium, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(UI.tertiaryText)
                                .fixedSize(horizontal: true, vertical: false)
                        }
                    }
                }
            }
            .fixedSize(horizontal: true, vertical: false)

            Spacer(minLength: 6)

            if let soonestReset, let shortTime = soonestReset.quota.shortRemaining(now: now) {
                let used = soonestReset.quota.effectiveUsedPercent(now: now)
                let resetTint = AgentTokenFormatter.quotaTint(for: used, providerTint: soonestReset.provider.tint)
                HStack(spacing: 5.5) {
                    Image(systemName: "clock.arrow.circlepath")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(resetTint)
                    VStack(alignment: .trailing, spacing: 0.5) {
                        Text("NEXT RESET")
                            .font(.system(size: 8.5, weight: .semibold))
                            .tracking(0.55)
                            .foregroundStyle(UI.tertiaryText)
                        HStack(spacing: 4) {
                            Text(compact ? soonestReset.provider.shortName : soonestReset.provider.name)
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(UI.secondaryText)
                            Text("· \(shortTime)")
                                .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(UI.primaryText)
                        }
                        .fixedSize(horizontal: true, vertical: false)
                    }
                }
                .fixedSize(horizontal: true, vertical: false)
                .help(resetTooltip(for: soonestReset.provider, quota: soonestReset.quota))
            }
        }
    }

    private func liveProviderCard(_ provider: IslandAgent) -> some View {
        let current = feed.progress[provider]
        let snap = feed.snapshots[provider] ?? AgentProviderSnapshot()
        let usage = feed.telemetry[provider]
        let activeSession = feed.sessions.first { $0.provider == provider && $0.progress.stage.isActive }
        let isWorking = current?.stage.isActive == true

        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 11) {
                ZStack {
                    IconBadge(symbol: provider.symbol, tint: provider.tint, size: 34)
                    if isWorking {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(provider.tint.opacity(0.65), lineWidth: 1.1)
                            .frame(width: 34, height: 34)
                    }
                }

                VStack(alignment: .leading, spacing: 3) {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 5.5) {
                            Text(provider.name)
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(UI.primaryText)
                                .fixedSize(horizontal: true, vertical: false)

                            if let modelName = usage?.displayModel {
                                modelBadge(modelName, plan: usage?.planLabel)
                                    .fixedSize(horizontal: true, vertical: false)
                            }

                            providerStatePill(provider: provider, current: current, snap: snap)
                                .fixedSize(horizontal: true, vertical: false)

                            if let project = current?.project {
                                CompactStatusPill(symbol: "folder", text: project)
                                    .fixedSize(horizontal: true, vertical: false)
                            }
                        }

                        HStack(spacing: 5.5) {
                            Text(provider.name)
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(UI.primaryText)
                                .fixedSize(horizontal: true, vertical: false)

                            if let modelName = usage?.displayModel {
                                modelBadge(modelName, plan: nil)
                                    .fixedSize(horizontal: true, vertical: false)
                            }

                            providerStatePill(provider: provider, current: current, snap: snap)
                                .fixedSize(horizontal: true, vertical: false)
                        }

                        if let modelName = usage?.displayModel {
                            HStack(spacing: 5.5) {
                                Text(provider.name)
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .foregroundStyle(UI.primaryText)
                                    .fixedSize(horizontal: true, vertical: false)

                                modelBadge(modelName, plan: nil)
                                    .fixedSize(horizontal: true, vertical: false)
                            }

                            HStack(spacing: 5) {
                                Text(provider.shortName)
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .foregroundStyle(UI.primaryText)
                                    .fixedSize(horizontal: true, vertical: false)

                                modelBadge(modelName, plan: nil)
                                    .fixedSize(horizontal: true, vertical: false)
                            }
                        }

                        HStack(spacing: 5.5) {
                            Text(provider.name)
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(UI.primaryText)
                                .lineLimit(1)
                                .layoutPriority(2)

                            providerStatePill(provider: provider, current: current, snap: snap)
                                .fixedSize(horizontal: true, vertical: false)
                                .layoutPriority(1)
                        }
                    }

                    liveSubtitle(provider: provider, current: current, snap: snap, usage: usage)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                trailingControl(provider: provider, current: current, activeSession: activeSession, snap: snap)
            }

            if let usage, let quota = usage.primaryQuota {
                quotaFooter(provider: provider, usage: usage, primary: quota)
            }
        }
        .islandCard(padding: 10, tint: isWorking ? provider.tint : nil)
    }

    private func modelBadge(_ model: String, plan: String?) -> some View {
        HStack(spacing: 3.5) {
            Text(model)
                .font(.system(size: 9.5, weight: .semibold))
                .foregroundStyle(UI.primaryText.opacity(0.88))
            if let plan, !plan.isEmpty {
                Text("· \(plan)")
                    .font(.system(size: 9, weight: .medium))
                    .foregroundStyle(UI.tertiaryText)
            }
        }
        .padding(.horizontal, 6.5)
        .frame(height: 17)
        .background(UI.glassControlGradient(hovering: false), in: Capsule())
        .overlay(Capsule().strokeBorder(UI.controlEdge, lineWidth: 0.55))
    }

    @ViewBuilder
    private func quotaFooter(provider: IslandAgent, usage: AgentUsageSnapshot, primary: AgentQuotaWindow) -> some View {
        let usedPct = primary.effectiveUsedPercent(now: now)
        let countdown = primary.countdownText(now: now)
        let fillColor = AgentTokenFormatter.quotaTint(for: usedPct, providerTint: provider.tint)

        VStack(alignment: .leading, spacing: 5) {
            HairlineDivider()

            if let usedPct {
                // Exact provider quota bar (e.g. Codex 5h + Weekly limits with exact reset timestamp)
                GeometryReader { geo in
                    let fraction = CGFloat(min(1.0, max(0.0, usedPct / 100.0)))
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(UI.track)
                        Capsule()
                            .fill(fillColor)
                            .frame(width: max(usedPct > 0 ? 4 : 0, geo.size.width * fraction))
                    }
                }
                .frame(height: 4)
            }

            HStack(spacing: 6) {
                if let usedPct {
                    HStack(spacing: 5) {
                        Text("\(primary.label) · \(Int(usedPct.rounded()))%")
                            .font(.system(size: 10, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(usedPct >= 85 ? UI.semanticCritical : UI.primaryText.opacity(0.88))

                        if let secondary = usage.secondaryQuota,
                           let secPct = secondary.effectiveUsedPercent(now: now) {
                            Text("· \(secondary.label) \(Int(secPct.rounded()))%")
                                .font(.system(size: 9.5, weight: .medium, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(UI.tertiaryText)
                                .help(resetTooltip(for: provider, quota: secondary))
                        }
                    }
                    .lineLimit(1)
                } else {
                    let windowTotal = !usage.windowTokens.isEmpty ? usage.windowTokens.total : usage.todayTokens.total
                    HStack(spacing: 4.5) {
                        Text(primary.label)
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(UI.secondaryText)
                        if windowTotal > 0 {
                            Text("· \(AgentTokenFormatter.compact(windowTotal)) tok")
                                .font(.system(size: 10, weight: .semibold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(UI.primaryText.opacity(0.86))
                        }
                    }
                    .lineLimit(1)
                }

                Spacer(minLength: 4)

                if let countdown {
                    HStack(spacing: 3.5) {
                        Image(systemName: "clock")
                            .font(.system(size: 8.5, weight: .semibold))
                            .foregroundStyle(UI.tertiaryText)
                        Text(countdown)
                            .font(.system(size: 9.5, weight: .medium, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(UI.secondaryText)
                    }
                    .lineLimit(1)
                    .help(resetTooltip(for: provider, quota: primary))
                }
            }
        }
    }

    private func resetTooltip(for provider: IslandAgent, quota: AgentQuotaWindow) -> String {
        var parts = ["\(provider.name) \(quota.label)"]
        if let pct = quota.effectiveUsedPercent(now: now) {
            parts.append("\(Int(pct.rounded()))% used")
        }
        if let clock = quota.resetClockLabel(now: now) {
            parts.append("Resets \(clock)")
        } else if quota.isReset(now: now) {
            parts.append("Window reset and ready")
        }
        if !quota.isExactFromProvider {
            parts.append("Estimated from local session timestamps")
        }
        return parts.joined(separator: " · ")
    }

    private func tokenBreakdownTooltip(_ usage: AgentUsageSnapshot) -> String {
        let t = !usage.todayTokens.isEmpty ? usage.todayTokens : usage.sessionTokens
        var parts = [
            "Input \(AgentTokenFormatter.compact(t.input))",
            "Output \(AgentTokenFormatter.compact(t.output))",
        ]
        if t.cached > 0 { parts.append("Cached \(AgentTokenFormatter.compact(t.cached))") }
        if t.reasoning > 0 { parts.append("Reasoning \(AgentTokenFormatter.compact(t.reasoning))") }
        if let used = usage.contextUsedTokens, let maxCtx = usage.contextWindowTokens {
            parts.append("Context \(AgentTokenFormatter.compact(used)) / \(AgentTokenFormatter.compact(maxCtx))")
        }
        return parts.joined(separator: " · ")
    }

    @ViewBuilder
    private func providerStatePill(provider: IslandAgent, current: AgentProgress?, snap: AgentProviderSnapshot) -> some View {
        if let current, current.stage.isActive {
            CompactStatusPill(text: "Live", dotColor: provider.tint, emphasized: true)
        } else if snap.status.isConnected {
            CompactStatusPill(
                text: snap.isProcessRunning ? "Active" : "Connected",
                dotColor: UI.semanticPositive,
                emphasized: snap.isProcessRunning
            )
        } else if snap.status == .needsUpdate {
            CompactStatusPill(text: "Update", dotColor: UI.semanticWarning, emphasized: true)
        } else if snap.status == .detected {
            CompactStatusPill(text: "Detected", dotColor: UI.info)
        } else if case .malformedConfig = snap.status {
            CompactStatusPill(text: "Config Error", dotColor: UI.semanticCritical)
        } else {
            CompactStatusPill(text: "Not Found", dotColor: UI.tertiaryText)
        }
    }

    @ViewBuilder
    private func liveSubtitle(
        provider: IslandAgent,
        current: AgentProgress?,
        snap: AgentProviderSnapshot,
        usage: AgentUsageSnapshot?
    ) -> some View {
        if let current {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 4.5) {
                    Text(current.statusSummary)
                        .foregroundStyle(current.stage.isActive ? UI.primaryText.opacity(0.88) : UI.secondaryText)
                        .fixedSize(horizontal: true, vertical: false)
                    Text("·")
                        .foregroundStyle(UI.tertiaryText)
                    Text(current.tools == 1 ? "1 tool" : "\(current.tools) tools")
                        .monospacedDigit()
                        .foregroundStyle(UI.secondaryText)
                        .fixedSize(horizontal: true, vertical: false)
                    if let usage, !usage.sessionTokens.isEmpty {
                        Text("· \(AgentTokenFormatter.compact(usage.sessionTokens.total)) tok")
                            .monospacedDigit()
                            .foregroundStyle(UI.secondaryText)
                            .fixedSize(horizontal: true, vertical: false)
                    } else {
                        Text("·")
                            .foregroundStyle(UI.tertiaryText)
                        Text(current.date, style: .time)
                            .monospacedDigit()
                            .foregroundStyle(UI.tertiaryText)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                }

                HStack(spacing: 4.5) {
                    Text(current.statusSummary)
                        .foregroundStyle(current.stage.isActive ? UI.primaryText.opacity(0.88) : UI.secondaryText)
                        .fixedSize(horizontal: true, vertical: false)
                    if let usage, !usage.sessionTokens.isEmpty {
                        Text("· \(AgentTokenFormatter.compact(usage.sessionTokens.total)) tok")
                            .monospacedDigit()
                            .foregroundStyle(UI.secondaryText)
                            .fixedSize(horizontal: true, vertical: false)
                    } else {
                        Text("· \(current.tools == 1 ? "1 tool" : "\(current.tools) tools")")
                            .monospacedDigit()
                            .foregroundStyle(UI.secondaryText)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                }

                Text(current.statusSummary)
                    .foregroundStyle(current.stage.isActive ? UI.primaryText.opacity(0.88) : UI.secondaryText)
                    .lineLimit(1)
            }
            .font(.system(size: 10.5, weight: .medium))
        } else if let usage, !usage.sessionTokens.isEmpty || !usage.todayTokens.isEmpty || !usage.weekTokens.isEmpty {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 4.5) {
                    if !usage.sessionTokens.isEmpty {
                        Text("\(AgentTokenFormatter.compact(usage.sessionTokens.total)) session")
                            .foregroundStyle(UI.primaryText.opacity(0.84))
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    if !usage.todayTokens.isEmpty {
                        if !usage.sessionTokens.isEmpty {
                            Text("·").foregroundStyle(UI.tertiaryText)
                        }
                        Text("\(AgentTokenFormatter.compact(usage.todayTokens.total)) today")
                            .foregroundStyle(UI.secondaryText)
                            .fixedSize(horizontal: true, vertical: false)
                    } else if !usage.weekTokens.isEmpty {
                        if !usage.sessionTokens.isEmpty {
                            Text("·").foregroundStyle(UI.tertiaryText)
                        }
                        Text("\(AgentTokenFormatter.compact(usage.weekTokens.total)) 7d")
                            .foregroundStyle(UI.secondaryText)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    if let ctxFrac = usage.contextFillFraction {
                        Text("· Ctx \(Int((ctxFrac * 100).rounded()))%")
                            .foregroundStyle(ctxFrac >= 0.8 ? UI.semanticWarning : UI.tertiaryText)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                }

                HStack(spacing: 4.5) {
                    if !usage.todayTokens.isEmpty {
                        Text("\(AgentTokenFormatter.compact(usage.todayTokens.total)) today")
                            .foregroundStyle(UI.primaryText.opacity(0.84))
                            .fixedSize(horizontal: true, vertical: false)
                    } else if !usage.sessionTokens.isEmpty {
                        Text("\(AgentTokenFormatter.compact(usage.sessionTokens.total)) session")
                            .foregroundStyle(UI.primaryText.opacity(0.84))
                            .fixedSize(horizontal: true, vertical: false)
                    } else {
                        Text("\(AgentTokenFormatter.compact(usage.weekTokens.total)) 7d")
                            .foregroundStyle(UI.primaryText.opacity(0.84))
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    if let ctxFrac = usage.contextFillFraction {
                        Text("· Ctx \(Int((ctxFrac * 100).rounded()))%")
                            .foregroundStyle(ctxFrac >= 0.8 ? UI.semanticWarning : UI.tertiaryText)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                }

                Text(
                    !usage.todayTokens.isEmpty
                        ? "\(AgentTokenFormatter.compact(usage.todayTokens.total)) today"
                        : "\(AgentTokenFormatter.compact(usage.weekTokens.total)) 7d"
                )
                .foregroundStyle(UI.primaryText.opacity(0.84))
                .lineLimit(1)
            }
            .font(.system(size: 10.5, weight: .medium, design: .rounded))
            .monospacedDigit()
            .help(tokenBreakdownTooltip(usage))
        } else {
            let text: String = {
                switch snap.status {
                case .connected:
                    return snap.isProcessRunning
                        ? "Agent running · Listening for next prompt"
                        : "Hooks synced · Waiting for activity"
                case .needsUpdate:
                    return "Hook path changed · Click Update to reconnect"
                case .detected:
                    return "\(provider.config) · Ready to connect"
                case .notInstalled:
                    return "\(provider.config) · Manual or auto setup"
                case .malformedConfig(let detail):
                    return detail
                }
            }()
            Text(text)
                .font(.system(size: 10.5, weight: .regular))
                .foregroundStyle(UI.secondaryText)
                .lineLimit(1)
        }
    }

    @ViewBuilder
    private func trailingControl(
        provider: IslandAgent,
        current: AgentProgress?,
        activeSession: AgentSession?,
        snap: AgentProviderSnapshot
    ) -> some View {
        if let current, current.stage.isActive {
            HStack(spacing: 7) {
                if let activeSession {
                    Text(activeSession.started, style: .timer)
                        .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(provider.tint)
                }
                LevelMeter(playing: true, tint: provider.tint)
            }
        } else if snap.status == .detected || snap.status == .needsUpdate {
            PillButton(
                title: snap.status == .needsUpdate ? "Update" : "Connect",
                symbol: snap.status == .needsUpdate ? "arrow.triangle.2.circlepath" : "link",
                prominent: true,
                small: true,
                help: "Automatically write KramaIsland hooks into \(provider.config)"
            ) {
                feed.connect(provider)
            }
            .disabled(feed.isSyncing)
        } else if snap.status.isConnected {
            HStack(spacing: 5) {
                if current?.stage == .stopped {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(UI.semanticPositive)
                }
                providerMenu(provider: provider, connected: true)
            }
        } else {
            PillButton(title: "Connect", small: true) {
                page = .connect
            }
        }
    }

    private func providerMenu(provider: IslandAgent, connected: Bool) -> some View {
        Menu {
            if connected {
                Button("Reconnect / Update Path") { feed.connect(provider) }
                Button("Reveal Config in Finder") { feed.revealConfig(for: provider) }
                Button("Copy Hook JSON") { copyHooks(for: provider) }
                Divider()
                Button("Disconnect \(provider.name)", role: .destructive) { feed.disconnect(provider) }
            } else {
                Button("Connect \(provider.name)") { feed.connect(provider) }
                Button("Copy Hook JSON") { copyHooks(for: provider) }
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(Color.white.opacity(0.84))
                .frame(width: 22, height: 22)
                .contentShape(Circle())
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .frame(width: 22, height: 22)
        .background(UI.glassControlGradient(hovering: false), in: Circle())
        .overlay(Circle().strokeBorder(UI.controlEdge, lineWidth: 0.65))
        .help("\(provider.name) connection options")
        .accessibilityLabel("\(provider.name) connection options")
    }

    // MARK: - Automatic Connection & Providers View

    private var connectWorkspace: some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(spacing: 8) {
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 1.5) {
                        Text("Auto-connect installed agents")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(UI.primaryText)
                        Text("Automatically merges KramaIsland hooks into detected agent configs while keeping existing settings intact.")
                            .font(.system(size: 9.5, weight: .regular))
                            .foregroundStyle(UI.secondaryText)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 6)
                    Toggle("", isOn: Binding(
                        get: { feed.isAutoConnectEnabled },
                        set: { feed.isAutoConnectEnabled = $0 }
                    ))
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .labelsHidden()
                }

                HairlineDivider()

                HStack(spacing: 12) {
                    Toggle("Separate sessions", isOn: Binding(
                        get: { feed.isSeparateSessionsEnabled },
                        set: { feed.isSeparateSessionsEnabled = $0; copied = nil }
                    ))
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .font(.system(size: 10.5, weight: .medium))

                    Spacer(minLength: 4)

                    Toggle("Review permissions", isOn: Binding(
                        get: { feed.isReviewEnabled },
                        set: { feed.isReviewEnabled = $0; copied = nil }
                    ))
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .font(.system(size: 10.5, weight: .medium))
                }
            }
            .islandCard(padding: 10)

            ForEach(IslandAgent.allCases) { provider in
                providerSetupCard(provider)
            }
        }
    }

    private func providerSetupCard(_ provider: IslandAgent) -> some View {
        let snap = feed.snapshots[provider] ?? AgentProviderSnapshot()
        let connected = snap.status.isConnected

        return HStack(spacing: 10) {
            IconBadge(symbol: provider.symbol, tint: provider.tint, size: 30)

            VStack(alignment: .leading, spacing: 2.5) {
                HStack(spacing: 5.5) {
                    Text(provider.name)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(UI.primaryText)
                    CompactStatusPill(
                        text: snap.status.badgeText,
                        dotColor: statusDotColor(snap.status),
                        emphasized: connected || snap.status == .needsUpdate
                    )
                }
                Text(provider.config)
                    .font(.system(size: 10, weight: .regular, design: .monospaced))
                    .foregroundStyle(UI.secondaryText)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            HStack(spacing: 5) {
                IconButton(
                    symbol: copied == provider ? "checkmark" : "doc.on.doc",
                    size: 22,
                    tint: copied == provider ? UI.semanticPositive : nil,
                    help: "Copy hook JSON for \(provider.name)"
                ) {
                    copyHooks(for: provider)
                }

                if snap.configExists {
                    IconButton(symbol: "folder", size: 22, help: "Reveal \(provider.config) in Finder") {
                        feed.revealConfig(for: provider)
                    }
                }

                if connected {
                    PillButton(
                        title: "Disconnect",
                        small: true,
                        help: "Remove only KramaIsland hooks from \(provider.config)"
                    ) {
                        feed.disconnect(provider)
                    }
                    .disabled(feed.isSyncing)
                } else {
                    PillButton(
                        title: snap.status == .needsUpdate ? "Update" : "Connect",
                        symbol: snap.status == .needsUpdate ? "arrow.triangle.2.circlepath" : "link",
                        prominent: snap.status == .detected || snap.status == .needsUpdate,
                        small: true,
                        help: "Automatically add KramaIsland hooks to \(provider.config)"
                    ) {
                        feed.connect(provider)
                    }
                    .disabled(feed.isSyncing)
                }
            }
        }
        .islandCard(padding: 9.5)
    }

    private func statusDotColor(_ status: AgentConnectionStatus) -> Color {
        switch status {
        case .connected: return UI.semanticPositive
        case .needsUpdate: return UI.semanticWarning
        case .detected: return UI.info
        case .notInstalled: return UI.tertiaryText
        case .malformedConfig: return UI.semanticCritical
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
            Feedback.tap()
            copied = provider
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                if copied == provider { copied = nil }
            }
        }
    }
}
