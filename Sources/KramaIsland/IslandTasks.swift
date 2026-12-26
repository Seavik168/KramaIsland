import Foundation
import SwiftUI

struct IslandTask: Identifiable, Codable, Equatable {
    let id: UUID
    var title: String
    var done: Bool = false
}

/// A small local checklist. Commit each explicit action atomically before dismissing the draft.
/// A damaged file is preserved until the user explicitly chooses to clear local data.
final class IslandTaskStore: ObservableObject {
    @Published private(set) var items: [IslandTask] = []
    @Published private(set) var errorMessage: String?
    private let file: URL
    private var unreadable = false

    init(file: URL = URL.applicationSupportDirectory.appending(path: "KramaIsland/tasks.json")) {
        self.file = file
        do {
            let saved = try JSONDecoder().decode([IslandTask].self, from: Data(contentsOf: file))
            guard Set(saved.map(\.id)).count == saved.count else { throw CocoaError(.fileReadCorruptFile) }
            items = saved
        } catch CocoaError.fileReadNoSuchFile {
            // First use.
        } catch {
            unreadable = true
            errorMessage = "Couldn’t read tasks.json. The original file is unchanged."
        }
    }

    var pending: [IslandTask] { items.filter { !$0.done } }

    @discardableResult
    func add(_ text: String) -> Bool {
        guard let title = clean(text) else { return false }
        guard items.count < 250 else {
            errorMessage = "Remove a task to make room for more."
            return false
        }
        return save([IslandTask(id: UUID(), title: title)] + items)
    }

    @discardableResult
    func rename(_ id: UUID, to text: String) -> Bool {
        guard let title = clean(text), let index = items.firstIndex(where: { $0.id == id }) else { return false }
        var copy = items
        copy[index].title = title
        return save(copy)
    }

    func toggle(_ id: UUID) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        var copy = items
        copy[index].done.toggle()
        save(copy)
    }

    func remove(_ id: UUID) { save(items.filter { $0.id != id }) }

    @discardableResult
    func clear() -> Bool {
        do {
            // A path occupied by a folder is a storage error, never a recursive delete.
            var directory: ObjCBool = false
            if FileManager.default.fileExists(atPath: file.path, isDirectory: &directory), directory.boolValue {
                throw CocoaError(.fileWriteUnknown)
            }
            try FileManager.default.removeItem(at: file)
        } catch CocoaError.fileNoSuchFile {
            // Already empty.
        } catch {
            errorMessage = "Couldn’t clear tasks. Check file permissions."
            return false
        }
        items = []
        unreadable = false
        errorMessage = nil
        return true
    }

    private func clean(_ text: String) -> String? {
        guard !unreadable else { return nil }
        let title = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, title.count <= 240 else {
            errorMessage = "Use between 1 and 240 characters."
            return nil
        }
        return title
    }

    @discardableResult
    private func save(_ snapshot: [IslandTask]) -> Bool {
        guard !unreadable else { return false }
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(snapshot).write(to: file, options: .atomic)
            items = snapshot
            errorMessage = nil
            return true
        } catch {
            errorMessage = "Couldn’t save tasks. Check available space and file permissions."
            return false
        }
    }
}

struct TasksWorkspace: View {
    @ObservedObject var store: IslandTaskStore
    @State private var draft = ""
    @State private var editing: UUID?
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                TextField(editing == nil ? "Add a task" : "Rename task", text: $draft)
                    .textFieldStyle(.plain)
                    .font(UI.body(13))
                    .focused($focused)
                    .onSubmit(save)
                if editing != nil {
                    IconButton(symbol: "xmark", help: "Cancel edit") { resetDraft() }
                }
                PillButton(title: editing == nil ? "Add" : "Save", symbol: editing == nil ? "plus" : "checkmark",
                           prominent: true, action: save)
                    .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .islandCard(padding: 9)
            if let error = store.errorMessage {
                Text(error).font(UI.body(11)).foregroundStyle(UI.semanticWarning)
            } else if store.items.isEmpty {
                Label("Your tasks are saved on this Mac.", systemImage: "internaldrive")
                    .font(UI.body(11)).foregroundStyle(UI.secondaryText).padding(.horizontal, 6)
            }
            ForEach(store.pending + store.items.filter(\.done)) { item in
                TaskItemRow(
                    store: store,
                    item: item,
                    isEditing: editing == item.id,
                    onEdit: {
                        editing = item.id
                        draft = item.title
                        focused = true
                    },
                    onDelete: {
                        store.remove(item.id)
                        if editing == item.id { resetDraft() }
                    }
                )
            }
        }
        .onAppear { focused = true }
    }

    private func save() {
        let saved = editing.map { store.rename($0, to: draft) } ?? store.add(draft)
        if saved { resetDraft() }
    }

    private func resetDraft() {
        editing = nil
        draft = ""
        focused = true
    }
}

struct TaskCheckmark: View {
    @ObservedObject var store: IslandTaskStore
    let item: IslandTask

    var body: some View {
        Button { store.toggle(item.id) } label: {
            Image(systemName: item.done ? "checkmark.circle.fill" : "circle")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(item.done ? UI.success : UI.secondaryText)
                .frame(width: 22, height: 22)
                .contentShape(Rectangle())
        }
        .buttonStyle(MonoPressableButtonStyle())
        .accessibilityLabel("\(item.done ? "Reopen" : "Complete") \(item.title)")
    }
}

private struct TaskItemRow: View {
    @ObservedObject var store: IslandTaskStore
    let item: IslandTask
    let isEditing: Bool
    let onEdit: () -> Void
    let onDelete: () -> Void
    @Environment(\.islandTheme) private var islandTheme
    @State private var hovering = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: UI.tileRadius, style: .continuous)
        HStack(spacing: 9) {
            TaskCheckmark(store: store, item: item)
            Button(action: onEdit) {
                Text(item.title)
                    .font(UI.body(12))
                    .strikethrough(item.done)
                    .foregroundStyle(item.done ? UI.secondaryText : UI.primaryText)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Edit task")
            IconButton(symbol: "trash", help: "Delete task", action: onDelete)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background {
            if hovering || isEditing {
                shape.fill(UI.glassTileGradient(active: isEditing, hovering: hovering, theme: islandTheme))
            } else {
                shape.fill(UI.tileFill.opacity(0.65))
            }
        }
        .overlay(shape.strokeBorder(isEditing ? UI.tileActiveEdge(theme: islandTheme) : (hovering ? UI.tileHoverEdge(theme: islandTheme) : UI.tileEdge(theme: islandTheme)), lineWidth: 0.6))
        .onHover { hovering = $0 }
        .animation(UI.smoothTransition, value: hovering)
    }
}
