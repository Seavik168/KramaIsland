import AppKit

if CommandLine.arguments.dropFirst().first == "--agent-review" {
    MainActor.assumeIsolated { AgentReview.run(arguments: CommandLine.arguments) }
    exit(0)
}

if let mode = CommandLine.arguments.dropFirst().first, ["--agent-status", "--agent-session"].contains(mode) {
    AgentFeed.post(arguments: CommandLine.arguments)
    exit(0)
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)   // no Dock icon, no menu bar item
app.run()
