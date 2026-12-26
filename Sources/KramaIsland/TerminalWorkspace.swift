import SwiftUI
import SwiftTerm

/// One local PTY, explicitly started by the user. The terminal can outlive a Shade view,
/// so switching tabs does not restart the shell or discard an interactive command.
@MainActor
final class IslandTerminal: ObservableObject, LocalProcessTerminalViewDelegate {
    static let shared = IslandTerminal()
    @Published private(set) var view: LocalProcessTerminalView?
    @Published private(set) var status = "Start a local zsh session in your home folder."
    @Published private(set) var running = false

    func start(login: Bool = true) {
        guard !running else { return }
        let terminal = LocalProcessTerminalView(frame: NSRect(x: 0, y: 0, width: 660, height: 260))
        terminal.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        terminal.nativeBackgroundColor = .black
        terminal.nativeForegroundColor = .white
        terminal.processDelegate = self
        view = terminal
        status = "Local shell"
        running = true
        terminal.startProcess(executable: "/bin/zsh", args: login ? ["-l"] : ["-f"],
                              currentDirectory: FileManager.default.homeDirectoryForCurrentUser.path)
    }

    func close() {
        view?.processDelegate = nil
        if running { view?.terminate() }
        view = nil
        running = false
        status = "Start a local zsh session in your home folder."
    }

    func sizeChanged(source: LocalProcessTerminalView, newCols: Int, newRows: Int) {}
    func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {}
    func setTerminalTitle(source: LocalProcessTerminalView, title: String) {
        if source === view { status = title.isEmpty ? "Local shell" : String(title.prefix(120)) }
    }
    func processFailedToStart(source: TerminalView, error: LocalProcessError) {
        guard source === view else { return }
        status = "Unable to start zsh"
        running = false
    }
    func processTerminated(source: TerminalView, exitCode: Int32?) {
        guard source === view else { return }
        status = exitCode.map { "Exited · \($0)" } ?? "Shell ended"
        running = false
    }
}

private struct TerminalHost: NSViewRepresentable {
    let terminal: LocalProcessTerminalView

    func makeNSView(context: Context) -> LocalProcessTerminalView {
        DispatchQueue.main.async { [weak terminal] in
            guard let terminal, let panel = terminal.window as? NotchPanel else { return }
            panel.makeFirstResponder(terminal)
        }
        return terminal
    }
    func updateNSView(_ nsView: LocalProcessTerminalView, context: Context) {}
    func sizeThatFits(_ proposal: ProposedViewSize, nsView: LocalProcessTerminalView, context: Context) -> CGSize? {
        proposal.replacingUnspecifiedDimensions(by: CGSize(width: 320, height: 220))
    }
}

@MainActor
struct TerminalWorkspace: View {
    @ObservedObject private var terminal = IslandTerminal.shared
    @State private var confirmClose = false
    let height: CGFloat

    var body: some View {
        VStack(spacing: 9) {
            HStack(spacing: 9) {
                IconBadge(symbol: "terminal.fill", tint: .mint, size: 26)
                Text("Terminal").font(UI.title(14))
                if terminal.view != nil {
                    Text(terminal.status).lineLimit(1).truncationMode(.middle).font(UI.caption(11)).foregroundStyle(UI.secondaryText)
                }
                Spacer(minLength: 0)
                if !terminal.running {
                    PillButton(title: "Start", symbol: "play.fill", small: true) { terminal.start() }
                }
                if terminal.view != nil {
                    IconButton(symbol: "xmark", size: 24, help: "Close session") {
                        if terminal.running { confirmClose = true } else { terminal.close() }
                    }
                }
            }
            if let view = terminal.view {
                if confirmClose && terminal.running {
                    HStack {
                        Text("End this shell and its running jobs?").font(UI.body(11))
                        Spacer()
                        Button("Cancel") { confirmClose = false }
                        Button("End") { terminal.close(); confirmClose = false }
                    }.controlSize(.small)
                }
                TerminalHost(terminal: view).id(ObjectIdentifier(view))
                    .frame(maxWidth: .infinity).frame(height: max(110, height - (confirmClose ? 88 : 52)))
                    .padding(.horizontal, 6).padding(.vertical, 4)
                    .background(Color.black, in: RoundedRectangle(cornerRadius: 10))
                    .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(UI.controlEdge, lineWidth: 0.6))
            } else {
                VStack(spacing: 5) {
                    Text(terminal.status).font(UI.title(12))
                    Text("Switch tabs freely. The shell stays open until you end it or quit KramaIsland.")
                        .font(UI.body(11)).foregroundStyle(UI.secondaryText)
                }.multilineTextAlignment(.center).frame(maxWidth: .infinity, minHeight: 86)
            }
        }.padding(.horizontal, 6)
        .onChange(of: terminal.running) { _ in confirmClose = false }
    }
}
