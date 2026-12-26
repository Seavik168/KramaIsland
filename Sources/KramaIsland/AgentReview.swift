import SwiftUI
import LocalAuthentication

/// Permission requests remain within the requesting CLI helper. No shared notification,
/// socket, guessed session ID or URL can supply an approval decision.
struct AgentRequest {
    let provider: IslandAgent
    let payload: String
    let command: String?

    init?(provider: IslandAgent, input: Data) {
        guard input.count <= 64 * 1024,
              let object = try? JSONSerialization.jsonObject(with: input) as? [String: Any],
              object["hook_event_name"] as? String == "PermissionRequest",
              let name = object["tool_name"] as? String, !name.isEmpty,
              let tool = object["tool_input"] as? [String: Any], !tool.isEmpty,
              let cwd = object["cwd"] as? String, !cwd.isEmpty else { return nil }
        let fields: [String: Any] = ["tool": name, "directory": cwd, "input": tool]
        guard let json = try? JSONSerialization.data(withJSONObject: fields,
                                                     options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]),
              let text = String(data: json, encoding: .utf8),
              !text.unicodeScalars.contains(where: { $0.properties.isBidiControl || $0.properties.isDefaultIgnorableCodePoint })
        else { return nil }
        self.provider = provider
        payload = text
        command = tool["command"] as? String
    }

    enum Result { case delegate, deny, allowOnce }

    /// No output hands the request to the provider's usual prompt.
    static func output(for decision: Result) -> Data? {
        guard decision != .delegate else { return nil }
        let result = ["hookSpecificOutput": [
            "hookEventName": "PermissionRequest",
            "decision": ["behavior": decision == .allowOnce ? "allow" : "deny"]
        ] as [String: Any]]
        return try? JSONSerialization.data(withJSONObject: result)
    }
}

@MainActor
final class AgentReview: ObservableObject {
    private class ReviewPanel: NSPanel {
        override var canBecomeKey: Bool { true }
    }

    @Published private(set) var unlocked = false
    @Published private(set) var checking = false
    let request: AgentRequest
    private var finished = false
    private let auth = LAContext()
    private var deadline = Date.distantPast
    private weak var panel: NSPanel?
    private var expandedFrame: NSRect = .zero

    init(request: AgentRequest) { self.request = request }

    static func run(arguments: [String]) {
        guard arguments.count == 3, let provider = IslandAgent(rawValue: arguments[2]),
              UserDefaults.standard.bool(forKey: "agentReviewEnabled"),
              isatty(STDIN_FILENO) == 0,
              let input = AgentFeed.readEvent(from: .standardInput, maximum: 65_536),
              let request = AgentRequest(provider: provider, input: input) else { return }
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let review = AgentReview(request: request)
        review.present(app)
    }

    private func present(_ app: NSApplication) {
        guard let screen = NSScreen.main else { return }
        let width = min(610, screen.visibleFrame.width - 20)
        let height = min(366, screen.visibleFrame.height - 20)
        guard width >= 360, height >= 240 else { return }
        let frame = NSRect(x: screen.visibleFrame.midX - width / 2, y: screen.visibleFrame.maxY - height - 4,
                           width: width, height: height)
        expandedFrame = frame
        var initial = frame
        initial.origin.y = initial.maxY - 168
        initial.size.height = 168
        let window = ReviewPanel(contentRect: initial, styleMask: [.borderless], backing: .buffered, defer: false)
        panel = window
        window.isOpaque = false
        window.backgroundColor = .clear
        window.appearance = NSAppearance(named: .darkAqua)
        window.isReleasedWhenClosed = false
        window.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 2)
        window.contentView = NSHostingView(rootView: AgentReviewCard(review: self))
        window.setFrame(initial, display: true)
        deadline = Date().addingTimeInterval(50)
        let timer = Timer(timeInterval: 50, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.answer(.delegate) }
        }
        RunLoop.main.add(timer, forMode: .common)
        let observer = DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("com.apple.screenIsLocked"), object: nil, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.answer(.delegate) } }
        defer {
            timer.invalidate()
            DistributedNotificationCenter.default().removeObserver(observer)
            auth.invalidate()
            window.orderOut(nil)
        }
        window.orderFrontRegardless()
        app.run()
    }

    func verify() {
        guard !finished, !checking, !unlocked else { return }
        checking = true
        auth.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Review one \(request.provider.name) tool request") {
            [weak self] success, _ in
            Task { @MainActor in
                guard let self, !self.finished else { return }
                guard success, Date() < self.deadline else { self.answer(.delegate); return }
                self.checking = false
                self.panel?.setFrame(self.expandedFrame, display: true, animate: !Motion.reduce)
                self.unlocked = true
                NSApp.activate(ignoringOtherApps: true)
                self.panel?.makeKeyAndOrderFront(nil)
            }
        }
    }

    func answer(_ decision: AgentRequest.Result) {
        guard !finished else { return }
        finished = true
        if unlocked, Date() < deadline, UserDefaults.standard.bool(forKey: "agentReviewEnabled"),
           let data = AgentRequest.output(for: decision) {
            FileHandle.standardOutput.write(data)
        }
        NSApp.stop(nil)
        // Wake the event loop when stop was called from a timer or an auth callback.
        if let event = NSEvent.otherEvent(with: .applicationDefined, location: .zero, modifierFlags: [],
                                          timestamp: 0, windowNumber: 0, context: nil, subtype: 0, data1: 0, data2: 0) {
            NSApp.postEvent(event, atStart: true)
        }
    }
}

struct AgentReviewCard: View {
    @ObservedObject var review: AgentReview
    @State private var confirming = false
    @State private var copiedCommand = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                IconBadge(symbol: "hand.raised.fill", tint: UI.semanticWarning, size: 30)
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(review.request.provider.name) needs permission")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(UI.primaryText)
                    Text("Local tool authorization · 50s timeout")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(UI.secondaryText)
                }
                Spacer()
                IconButton(symbol: "xmark", size: 22, help: "Use the provider prompt") { review.answer(.delegate) }
            }

            if review.unlocked {
                ScrollView {
                    Text(verbatim: review.request.payload)
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(UI.primaryText.opacity(0.92))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                }
                .background(UI.insetSurfaceFill, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(UI.insetSurfaceEdge, lineWidth: 0.7))

                HairlineDivider()

                HStack(spacing: 7) {
                    if let command = review.request.command {
                        IconButton(
                            symbol: copiedCommand ? "checkmark" : "doc.on.doc",
                            size: 24,
                            tint: copiedCommand ? UI.semanticPositive : nil,
                            help: "Copy command"
                        ) {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(command, forType: .string)
                            copiedCommand = true
                            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { copiedCommand = false }
                        }
                    }
                    PillButton(title: "Decide in app", small: true) { review.answer(.delegate) }
                    Spacer()
                    PillButton(title: "Deny", symbol: "xmark", prominent: true, tint: UI.semanticCritical, small: true) {
                        review.answer(.deny)
                    }
                    PillButton(
                        title: confirming ? "Confirm allow" : "Allow once",
                        symbol: confirming ? "checkmark.shield.fill" : "checkmark",
                        prominent: true,
                        small: true
                    ) {
                        if confirming { review.answer(.allowOnce) } else { confirming = true }
                    }
                }
            } else {
                Text("Verify with Touch ID or your Mac password to inspect the tool payload. Skipping hands control back to \(review.request.provider.name).")
                    .font(.system(size: 11.5, weight: .regular))
                    .foregroundStyle(UI.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)

                HairlineDivider()

                HStack(spacing: 7) {
                    PillButton(title: "Decide in app", small: true) { review.answer(.delegate) }
                    Spacer()
                    PillButton(
                        title: review.checking ? "Verifying…" : "Inspect Request",
                        symbol: "touchid",
                        prominent: true,
                        small: true,
                        action: review.verify
                    )
                    .disabled(review.checking)
                }
            }
        }
        .padding(16)
        .foregroundStyle(UI.primaryText)
        .background {
            ZStack {
                IslandGlassBackdrop(material: .hudWindow)
                LinearGradient(
                    stops: [
                        .init(color: UI.glassObsidianTop.opacity(0.84), location: 0.0),
                        .init(color: UI.glassObsidianMid.opacity(0.76), location: 0.55),
                        .init(color: UI.glassObsidianBottom.opacity(0.70), location: 1.0),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                RadialGradient(
                    colors: [UI.semanticWarning.opacity(0.11), .clear],
                    center: .topLeading,
                    startRadius: 0,
                    endRadius: 220
                )
            }
            .clipShape(shape)
        }
        .overlay(shape.strokeBorder(UI.glassRim, lineWidth: 0.85))
        .shadow(color: .black.opacity(0.45), radius: 22, y: 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}
