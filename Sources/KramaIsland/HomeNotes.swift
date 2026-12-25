import SwiftUI

struct HomeNotes: View {
    @ObservedObject var notes: QuickNotesStore
    let locked: Bool
    let preview: Bool
    let open: () -> Void
    let activate: () -> Void
    @State private var editor = NoteSelection()
    @State private var formatted = false
    @State private var copied = false

    // Keep a tab in the same slot while edits change the modification order in the full list.
    private var tabs: [QuickNote] {
        var recent = Array(notes.notes.prefix(3))
        if let selected = notes.selected, !recent.contains(selected) {
            recent = Array(recent.prefix(2)) + [selected]
        }
        return recent.sorted { $0.createdAt < $1.createdAt }
    }

    var body: some View {
        if locked {
            Button(action: open) {
                Label("Unlock notes", systemImage: "lock.fill")
                    .font(UI.title(12)).frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(UI.cardGlassGradient, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(UI.cardEdge, lineWidth: 0.75))
            }.buttonStyle(.plain)
        } else {
            let noteShape = RoundedRectangle(cornerRadius: 13, style: .continuous)
            HStack(spacing: 5) {
                VStack(spacing: 4) {
                    entry
                    toolbar
                }
                .padding(6)
                .background {
                    ZStack {
                        noteShape.fill(UI.insetSurfaceFill)
                        noteShape.fill(
                            LinearGradient(
                                colors: [.white.opacity(0.085), .white.opacity(0.03)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                    }
                }
                .overlay(noteShape.strokeBorder(UI.cardEdge, lineWidth: 0.75))
                VStack(spacing: 4) {
                    ForEach(Array(tabs.enumerated()), id: \.element.id) { index, note in
                        let selected = note.id == notes.selectedID
                        action(["circle.fill", "triangle.fill", "diamond.fill"][index],
                               note.displayTitle, selected: selected, tint: UI.info) {
                            notes.select(note)
                            if preview { activate() }
                        }
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                    Spacer(minLength: 0)
                    action("plus", "New note") {
                        if preview { activate() }
                        formatted = false
                        notes.create()
                        if !preview { editor.focus() }
                    }
                }
            }
            .onChange(of: notes.selectedID) { _ in
                formatted = false
                copied = false
            }
        }
    }

    @ViewBuilder private var entry: some View {
        let body = notes.selected?.body ?? ""
        let title = notes.selected?.title ?? ""
        let placeholder = title.isEmpty ? "New note…" : title
        ZStack(alignment: .topLeading) {
            if preview || formatted {
                Button {
                    if preview { activate() } else { formatted = false }
                } label: {
                    Text(QuickNotesWorkspace.markdownPreview(String(body.prefix(500)), inline: true))
                        .font(.system(size: 12)).lineLimit(4)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        .padding(.horizontal, 4).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Edit note")
            } else {
                InlineNoteEditor(store: notes, note: notes.selected, selection: editor)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            if body.isEmpty {
                Text(placeholder).font(UI.body(12)).foregroundStyle(UI.secondaryText)
                    .lineLimit(2).padding(.leading, 5).allowsHitTesting(false)
            }
        }.clipped()
    }

    private var toolbar: some View {
        HStack(spacing: 3) {
            action("arrow.up.left.and.arrow.down.right", "Open Quick Notes", handler: open)
            action(copied ? "checkmark" : "doc.on.doc", "Copy note") {
                guard let note = notes.selected else { return }
                NSPasteboard.general.clearContents()
                copied = NSPasteboard.general.setString(note.body, forType: .string)
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { copied = false }
            }.disabled(notes.selected?.body.isEmpty != false)
            Spacer(minLength: 0)
            action("textformat", "Preview Markdown", selected: formatted) {
                if preview { activate() } else { formatted.toggle() }
            }
            Group {
                action("bold", "Bold") { editor.wrap("**") }
                action("italic", "Italic") { editor.wrap("_") }
                action("strikethrough", "Strikethrough") { editor.wrap("~~") }
            }
            .disabled(preview || formatted)
            .opacity(preview || formatted ? 0.5 : 1)
        }
    }

    private func action(_ symbol: String, _ label: String, selected: Bool = false,
                        tint: Color = UI.primaryText, handler: @escaping () -> Void) -> some View {
        let shape = RoundedRectangle(cornerRadius: 6.5, style: .continuous)
        return Button(action: handler) {
            Image(systemName: symbol)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(tint.opacity(selected ? 1 : 0.85))
                .frame(width: 20, height: 20)
                .background(
                    selected
                        ? LinearGradient(colors: [UI.info.opacity(0.34), UI.info.opacity(0.16)], startPoint: .top, endPoint: .bottom)
                        : UI.glassControlGradient(hovering: false),
                    in: shape
                )
                .overlay(
                    shape.strokeBorder(
                        selected
                            ? LinearGradient(colors: [UI.info.opacity(0.62), UI.info.opacity(0.20)], startPoint: .top, endPoint: .bottom)
                            : UI.controlEdge,
                        lineWidth: 0.65
                    )
                )
        }.buttonStyle(MonoPressableButtonStyle()).help(label).accessibilityLabel(label)
    }
}

/// Use the actual field's selection and undo manager, without changing the system clipboard.
final class NoteSelection {
    weak var field: NSTextView?

    func focus() {
        if let field { field.window?.makeFirstResponder(field) }
    }

    func wrap(_ marker: String) {
        guard let field else { return }
        focus()
        let range = field.selectedRange()
        let text = (field.string as NSString).substring(with: range)
        field.insertText(marker + text + marker, replacementRange: range)
        field.setSelectedRange(NSRange(location: range.location + marker.utf16.count, length: range.length))
    }
}

private struct InlineNoteEditor: NSViewRepresentable {
    let store: QuickNotesStore
    // Pass a value snapshot so SwiftUI updates the AppKit field even when the store is unchanged.
    let note: QuickNote?
    let selection: NoteSelection

    final class Coordinator: NSObject, NSTextViewDelegate {
        let store: QuickNotesStore
        var id: UUID?

        init(store: QuickNotesStore) {
            self.store = store
            id = store.selectedID
        }

        func textDidChange(_ notification: Notification) {
            guard let field = notification.object as? NSTextView, id == store.selectedID else { return }
            if let id {
                store.update(id: id, body: field.string)
            } else if !field.string.isEmpty {
                id = store.create(initialText: field.string).id
            }
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(store: store) }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSTextView.scrollableTextView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = false
        guard let field = scroll.documentView as? NSTextView else { return scroll }
        field.drawsBackground = false
        field.isRichText = false
        field.font = .systemFont(ofSize: 12)
        field.textColor = .white
        field.insertionPointColor = .white
        field.allowsUndo = true
        field.setAccessibilityLabel("Quick note")
        field.delegate = context.coordinator
        selection.field = field
        return scroll
    }

    func updateNSView(_ view: NSScrollView, context: Context) {
        guard let field = view.documentView as? NSTextView else { return }
        let text = note?.body ?? ""
        if context.coordinator.id != note?.id || field.string != text {
            context.coordinator.id = note?.id
            field.string = text
            field.undoManager?.removeAllActions(withTarget: field)
            field.setSelectedRange(NSRange(location: 0, length: 0))
            field.scrollRangeToVisible(field.selectedRange())
        }
    }
}
