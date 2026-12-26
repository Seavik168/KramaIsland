import SwiftUI

/// Stable shortcuts apply to both the five-icon dock and the full list of workspaces.
enum ShadeTab: String, CaseIterable, Identifiable {
    case home, music, calendar, shelf, agents, notifications, controls, notes, tasks, terminal

    var id: String { rawValue }

    var title: String {
        switch self {
        case .home: return "Home"
        case .music: return "Music"
        case .calendar: return "Calendar"
        case .shelf: return "Shelf"
        case .agents: return "Agents"
        case .controls: return "Controls"
        case .notes: return "Notes"
        case .tasks: return "Tasks"
        case .notifications: return "Inbox"
        case .terminal: return "Terminal"
        }
    }

    var symbol: String {
        switch self {
        case .home: return "square.grid.2x2.fill"
        case .music: return "play.fill"
        case .calendar: return "calendar"
        case .shelf: return "tray.fill"
        case .agents: return "sparkles"
        case .controls: return "slider.horizontal.3"
        case .notes: return "note.text"
        case .tasks: return "checklist"
        case .notifications: return "bell.fill"
        case .terminal: return "terminal.fill"
        }
    }

    var shortcut: Character {
        switch self {
        case .home: return "0"
        case .controls: return "1"
        case .shelf: return "2"
        case .notes: return "3"
        case .notifications: return "4"
        case .calendar: return "5"
        case .tasks: return "6"
        case .music: return "7"
        case .agents: return "8"
        case .terminal: return "9"
        }
    }

    static func globalTab(for code: Int64, in tabs: [Self]) -> Self? {
        let keys: [Int64] = [29, 18, 19, 20, 21, 23, 22, 26, 28, 25]
        guard let digit = keys.firstIndex(of: code) else { return nil }
        return tabs.first { String($0.shortcut) == String(digit) }
    }

    var isPrimary: Bool {
        switch self {
        case .home, .music, .calendar, .shelf, .agents, .notifications: return true
        default: return false
        }
    }

    func isAvailable(in settings: AppSettings) -> Bool {
        switch self {
        case .music: return settings.mediaEnabled
        case .calendar: return settings.calendarEnabled
        case .notifications: return settings.notificationsEnabled
        default: return true
        }
    }

    /// Individual workspaces fit their contents without changing the user's display profile.
    var preferredWidth: CGFloat? {
        switch self {
        case .music: return 396
        case .shelf: return 532
        case .calendar: return 588
        case .agents: return 560
        case .tasks: return 444
        case .notifications: return 544
        case .terminal: return 720
        default: return nil
        }
    }

    static func dockTabs(available: [Self], compact: Bool, selected: Self) -> [Self] {
        available.filter { !compact || $0.isPrimary || $0 == selected }
    }

    func neighbor(step: Int, in tabs: [Self]) -> Self? {
        guard let i = tabs.firstIndex(of: self), tabs.indices.contains(i + step) else { return nil }
        return tabs[i + step]
    }
}

extension AppSettings {
    var availableTabs: [ShadeTab] { ShadeTab.allCases.filter { $0.isAvailable(in: self) } }
}

/// One action per horizontal two-finger gesture. Reject diagonal scrolling and inertia.
struct WorkspaceSwipe {
    private var dx: CGFloat = 0
    private var dy: CGFloat = 0
    private var finished = false

    mutating func update(x: CGFloat, y: CGFloat, phase: NSEvent.Phase, momentum: NSEvent.Phase) -> Int? {
        guard momentum.isEmpty, !phase.isEmpty else { return nil }
        if phase.contains(.began) { self = Self() }
        if !phase.intersection([.ended, .cancelled]).isEmpty {
            self = Self()
            return nil
        }
        guard !finished else { return nil }
        dx += x
        dy += y
        if abs(dy) > 12 && abs(dy) > abs(dx) { finished = true }
        guard !finished, abs(dx) >= 36, abs(dx) > abs(dy) * 2 else { return nil }
        finished = true
        return dx < 0 ? 1 : -1
    }
}

/// Keep the blur on the entering content only. The shell and dock keep sharp edges.
struct WorkspaceReveal: ViewModifier {
    let hidden: Bool
    func body(content: Content) -> some View {
        content
            .opacity(hidden ? 0 : 1)
            .scaleEffect(hidden ? 0.94 : 1, anchor: .top)
            .blur(radius: hidden ? 5 : 0)
    }
}

extension AnyTransition {
    static var workspaceReveal: AnyTransition {
        guard !Motion.reduce else { return .opacity }
        let appear = AnyTransition.modifier(active: WorkspaceReveal(hidden: true), identity: WorkspaceReveal(hidden: false))
        return .asymmetric(insertion: appear.animation(.easeOut(duration: 0.24).delay(0.045)),
                           removal: .opacity.animation(.easeOut(duration: 0.085)))
    }
}
