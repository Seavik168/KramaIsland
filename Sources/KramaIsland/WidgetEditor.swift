import SwiftUI

struct WidgetEditor: View {
    @ObservedObject private var settings = AppSettings.shared
    let wide: Bool
    let done: () -> Void

    private var selected: [HomeWidget] { settings.homeLayout.widgets }
    private var remaining: [HomeWidget] { HomeWidget.allCases.filter { !selected.contains($0) } }
    @State private var target: HomeWidget?

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text("Edit widgets").font(UI.title(15))
                Spacer()
                PillButton(title: "Reset", small: true, help: "Restore default widgets") {
                    settings.homeWidgetOrder = HomeWidget.defaults.map(\.rawValue)
                }
                PillButton(title: "Done", prominent: true, small: true, action: done)
            }
            let layout = wide ? AnyLayout(HStackLayout(alignment: .top, spacing: 12))
                              : AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
            layout {
                VStack(alignment: .leading, spacing: 4) {
                    Text("On Home · Drag to reorder").font(UI.caption(11)).foregroundStyle(UI.secondaryText)
                    ForEach(selected) { widget in
                        row(widget, onHome: true)
                            .draggable(widget)
                            .dropDestination(for: HomeWidget.self) { dropped, _ in
                                guard let source = dropped.first, selected.contains(source) else { return false }
                                settings.homeLayout.move(source, to: widget)
                                return true
                            } isTargeted: { hovering in
                                if hovering { target = widget } else if target == widget { target = nil }
                            }
                    }
                    if selected.isEmpty { Text("Add a widget to get started.").font(UI.body(11)) }
                }.frame(maxWidth: .infinity, alignment: .leading)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Available").font(UI.caption(11)).foregroundStyle(UI.secondaryText)
                    ForEach(remaining) { row($0, onHome: false) }
                    if remaining.isEmpty { Text("All widgets added").font(UI.body(11)) }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
            if HomeWidget.allCases.contains(where: { !$0.isAvailable(in: settings) }) {
                Button("Manage disabled widgets in Settings › Modules") {
                    SettingsWindowController.shared.show(tab: "modules")
                }.buttonStyle(.plain).font(UI.caption(11)).foregroundStyle(UI.info)
            }
        }
        .padding(.horizontal, 3)
    }

    private func row(_ widget: HomeWidget, onHome: Bool) -> some View {
        let available = widget.isAvailable(in: settings)
        return HStack(spacing: 5) {
            if onHome {
                Image(systemName: "line.3.horizontal").font(UI.caption(10)).foregroundStyle(UI.secondaryText)
            }
            IconBadge(symbol: widget.symbol, tint: widget.tint, size: 23)
            Text(widget.title).font(UI.title(11)).lineLimit(1).minimumScaleFactor(0.85)
                .foregroundStyle(available ? UI.primaryText : UI.tertiaryText)
            Spacer(minLength: 0)
            if onHome, let i = selected.firstIndex(of: widget) {
                if i > 0 {
                    IconButton(symbol: "arrow.up", help: "Move \(widget.title) earlier") {
                        settings.homeLayout.move(widget, to: selected[i - 1])
                    }
                }
                if i + 1 < selected.count {
                    IconButton(symbol: "arrow.down", help: "Move \(widget.title) later") {
                        settings.homeLayout.move(widget, to: selected[i + 1])
                    }
                }
            }
            IconButton(symbol: onHome ? "minus" : "plus", tint: onHome ? UI.secondaryText : UI.info,
                       help: onHome ? "Remove \(widget.title)" : "Add \(widget.title)") {
                settings.homeLayout.toggle(widget)
            }.disabled(!available && !onHome)
        }
        .padding(.horizontal, 7).frame(height: 32)
        .background {
            let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
            if target == widget {
                shape.fill(LinearGradient(colors: [UI.info.opacity(0.28), UI.info.opacity(0.14)], startPoint: .top, endPoint: .bottom))
            } else {
                shape.fill(UI.glassTileGradient(active: false, hovering: false))
            }
        }
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(
                    target == widget
                        ? LinearGradient(colors: [UI.info.opacity(0.55), UI.info.opacity(0.18)], startPoint: .top, endPoint: .bottom)
                        : UI.tileEdge,
                    lineWidth: 0.65
                )
        )
        .contentShape(Rectangle())
        .help(available ? widget.title : "Disabled in Settings › Modules")
    }
}
