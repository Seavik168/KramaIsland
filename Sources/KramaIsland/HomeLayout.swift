import CoreTransferable
import Foundation
import UniformTypeIdentifiers

enum HomeWidget: String, CaseIterable, Identifiable, Codable, Transferable {
    case media, timer, system, notes, calendar, tasks, weather, shelf, sound, shortcuts, mirror, clipboard, messages

    var id: String { rawValue }
    static let defaults: [HomeWidget] = [.media, .system, .timer, .tasks]

    // Using a distinct type keeps widget reordering separate from Shelf file and image drops.
    static var transferRepresentation: some TransferRepresentation {
        CodableRepresentation(contentType: UTType(exportedAs: "com.kramaisland.home-widget"))
    }

    var title: String {
        switch self {
        case .media: return "Now Playing"
        case .timer: return "Focus Timer"
        case .system: return "System Monitor"
        case .calendar: return "Calendar"
        case .tasks: return "Tasks"
        case .weather: return "Weather"
        case .notes: return "Quick Notes"
        case .shelf: return "File Shelf"
        case .sound: return "Sound"
        case .shortcuts: return "Shortcuts"
        case .mirror: return "Camera Mirror"
        case .clipboard: return "Clipboard"
        case .messages: return "Messages"
        }
    }

    var symbol: String {
        switch self {
        case .media: return "music.note"
        case .timer: return "timer"
        case .system: return "cpu"
        case .calendar: return "calendar"
        case .tasks: return "checklist"
        case .weather: return "cloud.sun.fill"
        case .notes: return "note.text"
        case .shelf: return "tray.full.fill"
        case .sound: return "speaker.wave.2.fill"
        case .shortcuts: return "square.stack.3d.up.fill"
        case .mirror: return "video.fill"
        case .clipboard: return "doc.on.clipboard.fill"
        case .messages: return "message.fill"
        }
    }

    func isAvailable(in settings: AppSettings) -> Bool {
        switch self {
        case .media: return settings.mediaEnabled
        case .timer: return settings.timerEnabled
        case .calendar: return settings.calendarEnabled
        case .weather: return settings.weatherEnabled
        case .shelf: return settings.shelfEnabled
        case .sound: return settings.volumeHUDEnabled
        case .shortcuts, .mirror, .tasks, .notes, .system: return true
        case .clipboard: return settings.clipboardEnabled
        case .messages: return settings.notificationsEnabled
        }
    }
}

struct HomeLayout: Equatable {
    private(set) var widgets: [HomeWidget]

    init(saved: [String]) {
        var seen = Set<HomeWidget>()
        widgets = saved.compactMap(HomeWidget.init(rawValue:)).filter { seen.insert($0).inserted }
    }

    /// A disabled module keeps its place so enabling it again restores the user's order.
    func visible(where available: (HomeWidget) -> Bool) -> [HomeWidget] {
        widgets.filter(available)
    }

    mutating func toggle(_ widget: HomeWidget) {
        if widgets.contains(widget) {
            widgets.removeAll { $0 == widget }
        } else {
            widgets.append(widget)
        }
    }

    mutating func move(_ widget: HomeWidget, to target: HomeWidget) {
        guard let from = widgets.firstIndex(of: widget), let to = widgets.firstIndex(of: target),
              from != to else { return }
        widgets.insert(widgets.remove(at: from), at: to)
    }

    static let rowHeight: CGFloat = 125
    static let rowGap: CGFloat = 10
    static let line: CGFloat = 0.5

    static func height(rows: Int) -> CGFloat {
        CGFloat(rows) * rowHeight + CGFloat(max(0, rows - 1)) * (rowGap * 2 + line)
    }

    /// Divide four widgets into two balanced rows until there is room for one strip.
    static func columns(width: CGFloat, count: Int) -> Int {
        let capacity = min(4, max(1, Int((width - 16) / 210)))
        if capacity == 3, count == 4 { return 2 }
        return max(1, min(capacity, count))
    }
}

extension AppSettings {
    var homeLayout: HomeLayout {
        get { HomeLayout(saved: homeWidgetOrder) }
        set { homeWidgetOrder = newValue.widgets.map(\.rawValue) }
    }

    var visibleWidgets: [HomeWidget] { homeLayout.visible { $0.isAvailable(in: self) } }

    var openingTab: ShadeTab {
        guard let tab = ShadeTab(rawValue: shadeStartTab), tab.isAvailable(in: self) else { return .home }
        return tab
    }
}
