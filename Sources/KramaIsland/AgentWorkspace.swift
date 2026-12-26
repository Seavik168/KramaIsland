import SwiftUI

enum IslandAgent: String, CaseIterable, Identifiable {
    case codex, claude
    var id: String { rawValue }
    var name: String { self == .codex ? "Codex" : "Claude Code" }
    var config: String { self == .codex ? "~/.codex/hooks.json" : "~/.claude/settings.json" }

    /// Each hook sends only two constant enum values. No tool input or output reaches the UI.
    func configuration(executable: String) throws -> String {
        let path = "'" + executable.replacingOccurrences(of: "'", with: "'\\''") + "'"
        var hooks: [String: [[String: [[String: String]]]]] = [:]
        for stage in AgentStage.allCases {
            let command = "\(path) --agent-status \(rawValue) \(stage.rawValue)"
            hooks[stage.rawValue] = [["hooks": [["type": "command", "command": command]]]]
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
        case .working: return "Working"
        case .usingTool: return "Using a tool"
        case .finishedTool: return "Tool finished"
        case .stopped: return "Turn finished"
        }
    }
}

struct AgentProgress: Equatable {
    var stage: AgentStage
    var tools: Int
    var date: Date

    func updating(_ event: AgentStage, now: Date) -> Self {
        let reset = event == .working || stage == .stopped
        return Self(stage: event, tools: (reset ? 0 : tools) + (event == .finishedTool ? 1 : 0), date: now)
    }
}

/// Ephemeral, informational events. No permissions, tool execution or access to provider data.
final class AgentFeed: ObservableObject {
    static let notification = Notification.Name("com.kramaisland.agent.progress")
    @Published private(set) var progress: [IslandAgent: AgentProgress] = [:]
    var onTurnFinished: ((IslandAgent, Int) -> Void)?
    private var observer: NSObjectProtocol?

    static func post(arguments: [String]) {
        guard arguments.count == 4, let provider = IslandAgent(rawValue: arguments[2]),
              let stage = AgentStage(rawValue: arguments[3]) else { return }
        DistributedNotificationCenter.default().postNotificationName(notification,
            object: provider.rawValue, userInfo: ["stage": stage.rawValue], deliverImmediately: true)
    }

    func start() {
        guard observer == nil else { return }
        observer = DistributedNotificationCenter.default().addObserver(forName: Self.notification, object: nil,
                                                                        queue: .main) { [weak self] event in
            guard let name = event.object as? String, let provider = IslandAgent(rawValue: name),
                  let raw = event.userInfo?["stage"] as? String, let stage = AgentStage(rawValue: raw) else { return }
            self?.receive(provider, stage: stage)
        }
    }

    func receive(_ provider: IslandAgent, stage: AgentStage, now: Date = Date()) {
        let previous = progress[provider] ?? AgentProgress(stage: .working, tools: 0, date: now)
        let current = previous.updating(stage, now: now)
        progress[provider] = current
        if stage == .stopped { onTurnFinished?(provider, current.tools) }
    }

    func clear() { progress = [:] }

    deinit {
        if let observer { DistributedNotificationCenter.default().removeObserver(observer) }
    }
}

struct AgentWorkspace: View {
    @ObservedObject var feed: AgentFeed
    @State private var setup = false
    @State private var copied: IslandAgent?

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Text("Agents").font(UI.title(16))
                Spacer()
                Picker("Agents", selection: $setup) {
                    Text("Progress").tag(false)
                    Text("Providers").tag(true)
                }.pickerStyle(.segmented).labelsHidden().frame(width: 174)
            }
            if setup {
                Text("Merge the copied hooks into your provider configuration. Only activity status is shown. Approvals stay in your terminal.")
                    .font(UI.body(12)).foregroundStyle(UI.secondaryText).fixedSize(horizontal: false, vertical: true)
            }
            ForEach(IslandAgent.allCases) { provider in
                HStack(spacing: 10) {
                    IconBadge(symbol: provider == .codex ? "terminal.fill" : "sparkles",
                              tint: provider == .codex ? .mint : .orange, size: 28)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(provider.name).font(UI.title(13))
                        if setup {
                            Text(provider.config).font(UI.caption(11)).foregroundStyle(UI.secondaryText)
                        } else if let current = feed.progress[provider] {
                            HStack(spacing: 5) {
                                Text(current.stage.label)
                                Text(current.tools == 1 ? "· 1 tool ·" : "· \(current.tools) tools ·")
                                Text(current.date, style: .time)
                            }.font(UI.caption(11)).foregroundStyle(UI.secondaryText)
                        } else {
                            Text("Waiting for activity").font(UI.caption(11)).foregroundStyle(UI.secondaryText)
                        }
                    }
                    Spacer(minLength: 2)
                    if setup {
                        PillButton(
                            title: copied == provider ? "Copied" : "Copy hooks",
                            symbol: copied == provider ? "checkmark" : "doc.on.doc",
                            small: true
                        ) {
                            guard let path = Bundle.main.executableURL?.path,
                                  let json = try? provider.configuration(executable: path) else { return }
                            NSPasteboard.general.clearContents()
                            if NSPasteboard.general.setString(json, forType: .string) {
                                copied = provider
                                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                                    if copied == provider { copied = nil }
                                }
                            }
                        }
                    } else if let current = feed.progress[provider] {
                        Image(systemName: current.stage == .stopped ? "checkmark.circle.fill" : "waveform")
                            .foregroundStyle(current.stage == .stopped ? UI.success : UI.info)
                    } else {
                        PillButton(title: "Set up", small: true) { setup = true }
                    }
                }.islandCard(padding: 10)
            }
            if !setup && !feed.progress.isEmpty {
                Button("Clear activity", action: feed.clear).buttonStyle(.plain)
                    .font(UI.caption(11)).foregroundStyle(UI.secondaryText)
            }
        }
        .padding(.horizontal, 6).padding(.vertical, 4)
        .animation(Motion.quick, value: setup)
    }
}
