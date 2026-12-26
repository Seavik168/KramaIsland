import AppKit

if CommandLine.arguments.dropFirst().first == "--agent-status" {
    AgentFeed.post(arguments: CommandLine.arguments)
    exit(0)
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)   // no Dock icon, no menu bar item
app.run()
