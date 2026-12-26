import SwiftUI

struct HomeMirror: View {
    @State private var showing = false

    var body: some View {
        VStack(spacing: 7) {
            WidgetHeading(widget: .mirror) { showing.toggle() }
            if showing {
                CameraMirrorView().clipShape(RoundedRectangle(cornerRadius: 14))
                    .overlay(alignment: .topTrailing) {
                        IconButton(symbol: "xmark", size: 22, help: "Stop camera") { showing = false }.padding(5)
                    }
            } else {
                Spacer()
                PillButton(title: "Start camera", symbol: "video.fill", small: true) { showing = true }
                Spacer()
            }
        }
        .onDisappear { showing = false }
    }
}

struct HomeClipboard: View {
    @ObservedObject var clipboard: ClipboardHistory
    let locked: Bool
    let open: () -> Void
    @State private var copied: UUID?

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            WidgetHeading(widget: .clipboard, open: open)
            if locked || clipboard.items.isEmpty {
                Text(locked ? "Unlock to view clipboard" : "Copied text appears here")
                    .font(UI.body(11)).foregroundStyle(UI.secondaryText)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ForEach(clipboard.items.prefix(3)) { item in
                    Button {
                        clipboard.copy(item)
                        copied = item.id
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.3) {
                            if copied == item.id { copied = nil }
                        }
                    } label: {
                        HStack(spacing: 7) {
                            if let icon = item.sourceIcon { Image(nsImage: icon).resizable().frame(width: 16, height: 16) }
                            Text(verbatim: String(item.text.prefix(160))).font(UI.body(11)).lineLimit(1)
                            Spacer(minLength: 0)
                            Image(systemName: copied == item.id ? "checkmark" : "doc.on.doc")
                                .font(UI.caption(10)).foregroundStyle(copied == item.id ? UI.success : UI.secondaryText)
                        }.frame(height: 22).contentShape(Rectangle())
                    }.buttonStyle(MonoPressableButtonStyle()).help("Copy again")
                }
                Spacer(minLength: 0)
            }
        }
    }
}

struct HomeMessages: View {
    @ObservedObject var state: IslandState
    let open: () -> Void

    var body: some View {
        let messages = state.visibleRecent.filter { $0.category == .message }
        VStack(alignment: .leading, spacing: 8) {
            WidgetHeading(widget: .messages, open: open)
            if state.isPrivateContentLocked {
                Button("Unlock to view messages", action: open).buttonStyle(.plain).font(UI.body(11))
            } else if messages.isEmpty {
                Text("No recent messages").font(UI.body(11)).foregroundStyle(UI.secondaryText)
                Spacer(minLength: 0)
                PillButton(title: "Open Messages", symbol: "message", small: true) {
                    if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.MobileSMS") {
                        state.closeShade()
                        NSWorkspace.shared.openApplication(at: url, configuration: .init())
                    }
                }
            } else {
                ForEach(messages.prefix(2)) { note in
                    Button { state.open(note) } label: {
                        HStack(spacing: 8) {
                            Image(nsImage: note.icon).resizable().frame(width: 24, height: 24)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(state.settings.privacyHideNotificationBody ? note.appName : note.title).font(UI.title(12))
                                Text(state.settings.privacyHideNotificationBody ? "New message" : note.body)
                                    .font(UI.body(11)).foregroundStyle(UI.secondaryText)
                            }
                            Spacer(minLength: 0)
                        }.lineLimit(1).frame(height: 35).contentShape(Rectangle())
                    }.buttonStyle(MonoPressableButtonStyle()).help("Open in \(note.appName)")
                }
            }
            Spacer(minLength: 0)
        }
    }
}

enum ShortcutCatalog {
    static func link(_ name: String) -> URL? {
        guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        var parts = URLComponents()
        parts.scheme = "shortcuts"
        parts.host = "run-shortcut"
        parts.queryItems = [URLQueryItem(name: "name", value: name)]
        return parts.url
    }

    static func list() throws -> [String] {
        let process = Process(), output = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/shortcuts")
        process.arguments = ["list"]
        process.standardOutput = output
        try process.run()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw CocoaError(.fileReadUnknown) }
        return String(decoding: data, as: UTF8.self).split(whereSeparator: \.isNewline).map(String.init)
    }
}

struct HomeShortcuts: View {
    @ObservedObject private var settings = AppSettings.shared
    let locked: Bool
    let unlock: () -> Void
    @State private var catalog: [String]?
    @State private var loading = false
    @State private var error = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Label("Shortcuts", systemImage: "square.stack.3d.up.fill").font(UI.title(12))
                Spacer()
                if !locked {
                    IconButton(symbol: catalog == nil ? "plus" : "checkmark", size: 21, help: "Choose shortcuts") {
                        if catalog == nil { load() } else { catalog = nil }
                    }.disabled(loading)
                }
            }
            if locked {
                Button("Unlock private items", action: unlock).buttonStyle(.plain).font(UI.body(11))
            } else if loading {
                ProgressView().controlSize(.small)
            } else if let catalog {
                if catalog.isEmpty { Text("Create a shortcut in Shortcuts first.").font(UI.body(11)) }
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 4) {
                        ForEach(Array(Set(catalog + settings.pinnedShortcuts)).sorted(), id: \.self) { name in
                            let pinned = settings.pinnedShortcuts.contains(name)
                            Button {
                                if pinned { settings.pinnedShortcuts.removeAll { $0 == name } }
                                else { settings.pinnedShortcuts.append(name) }
                            } label: {
                                Label(name, systemImage: pinned ? "checkmark.circle.fill" : "circle")
                                    .lineLimit(1).font(UI.body(11)).frame(height: 20)
                            }.buttonStyle(.plain)
                        }
                    }
                }
            } else if settings.pinnedShortcuts.isEmpty {
                Spacer()
                PillButton(title: error ? "Try again" : "Choose shortcuts", symbol: "plus", small: true, action: load)
                    .frame(maxWidth: .infinity)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 5) {
                        ForEach(settings.pinnedShortcuts, id: \.self) { name in
                            Button {
                                guard let url = ShortcutCatalog.link(name) else { return }
                                NSWorkspace.shared.open(url)
                            } label: {
                                HStack {
                                    Image(systemName: "play.fill").foregroundStyle(UI.info)
                                    Text(verbatim: name).lineLimit(1)
                                    Spacer()
                                }.font(UI.title(11)).padding(.horizontal, 8).frame(height: 24)
                                    .background(UI.controlFill, in: Capsule())
                            }.buttonStyle(MonoPressableButtonStyle()).help("Run \(name)")
                            .contextMenu {
                                Button("Remove from Home") { settings.pinnedShortcuts.removeAll { $0 == name } }
                            }
                        }
                    }
                }
            }
            if error { Text("Couldn’t load shortcuts.").font(UI.caption(10)).foregroundStyle(UI.warning) }
            Spacer(minLength: 0)
        }
    }

    private func load() {
        guard !loading else { return }
        loading = true
        error = false
        Task {
            let names = await Task.detached(priority: .userInitiated) { try? ShortcutCatalog.list() }.value
            catalog = names
            error = names == nil
            loading = false
        }
    }
}

/// Draft locally. macOS presents the native Messages composer for addressing and sending.
struct MessageComposer: View {
    @State private var draft = ""
    @State private var unavailable = false
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: 4) {
            HStack(spacing: 8) {
                Image(systemName: "message.fill").foregroundStyle(UI.success)
                TextField("New message", text: $draft).textFieldStyle(.plain)
                    .font(UI.body(12)).focused($focused)
                PillButton(title: "In Messages", symbol: "arrow.up.forward", small: true,
                           help: "Choose recipients and review in Messages") {
                    guard let service = NSSharingService(named: .composeMessage),
                          service.canPerform(withItems: [draft]) else { unavailable = true; return }
                    focused = false
                    service.perform(withItems: [draft])
                }.disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            if unavailable { Text("Messages sharing is unavailable.").font(UI.caption(11)).foregroundStyle(UI.warning) }
        }.islandCard(padding: 9)
    }
}
