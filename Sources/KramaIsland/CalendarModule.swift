import EventKit
import SwiftUI

/// Next calendar event (within 24 h) and its meeting link, via EventKit.
final class CalendarModule: ObservableObject {
    struct AgendaEvent: Identifiable, Equatable {
        let id: String
        let title: String
        let start: Date
        let end: Date
        let location: String?
        let joinURL: URL?
        let color: Color
        let isAllDay: Bool
    }

    struct NextEvent: Equatable {
        let title: String
        let start: Date
        let end: Date
        let location: String?
        let joinURL: URL?
        let color: Color

        var isNow: Bool { start <= Date() && end > Date() }
        var relative: String {
            let now = Date()
            if isNow { return "Now · ends \(Self.clock(end))" }
            let minutes = Int(start.timeIntervalSince(now) / 60)
            if minutes < 1 { return "Starting now" }
            if minutes < 60 { return "in \(minutes) min · \(Self.clock(start))" }
            if minutes < 24 * 60 { return "\(Self.clock(start))" + (Calendar.current.isDateInToday(start) ? "" : " tomorrow") }
            return Self.clock(start)
        }
        private static let clockFormatter: DateFormatter = {
            let f = DateFormatter(); f.timeStyle = .short; f.dateStyle = .none
            return f
        }()
        static func clock(_ d: Date) -> String { clockFormatter.string(from: d) }
        static func == (a: NextEvent, b: NextEvent) -> Bool {
            a.title == b.title && a.start == b.start && a.end == b.end && a.joinURL == b.joinURL
        }
    }

    @Published private(set) var next: NextEvent?
    @Published private(set) var monthEvents: [AgendaEvent] = []
    @Published private(set) var status = EKEventStore.authorizationStatus(for: .event)

    private let store = EKEventStore()
    private var timer: Timer?
    private var observer: Any?
    private var resetObserver: Any?
    private var loadedMonth: Date?
    private var isDemoMode: Bool { ProcessInfo.processInfo.environment["KRAMAISLAND_DEMO"] == "1" }

    init() {
        // After `tccutil reset` the status goes back to "not determined" and the shade shows Allow again.
        resetObserver = NotificationCenter.default.addObserver(forName: .notchPermissionsReset, object: nil, queue: .main) { [weak self] _ in
            self?.status = EKEventStore.authorizationStatus(for: .event)
        }
    }

    var isAuthorized: Bool {
        if #available(macOS 14, *) { return status == .fullAccess }
        return status == .authorized
    }
    var canAsk: Bool { status == .notDetermined }

    func start() {
        guard !isDemoMode else { return }
        status = EKEventStore.authorizationStatus(for: .event)
        guard isAuthorized else { return }
        refresh()
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in self?.refresh() }
        observer = NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { [weak self] _ in
            self?.refresh()
        }
    }

    func stop() {
        timer?.invalidate(); timer = nil
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
    }

    func requestAccess() {
        guard !isDemoMode else { return }
        let finish: (Bool) -> Void = { [weak self] granted in
            DispatchQueue.main.async {
                guard let self else { return }
                self.status = EKEventStore.authorizationStatus(for: .event)
                if granted { self.start() }
            }
        }
        if #available(macOS 14, *) {
            store.requestFullAccessToEvents { granted, _ in finish(granted) }
        } else {
            store.requestAccess(to: .event) { granted, _ in finish(granted) }
        }
    }

    /// Demo mode: show a sample event without touching EventKit.
    func seed(_ event: NextEvent) {
        stop()
        next = event
    }

    func seedAgenda(_ events: [AgendaEvent]) {
        monthEvents = events
    }

    func refresh() {
        guard !isDemoMode else { return }
        if let loadedMonth { loadMonth(containing: loadedMonth) }
        let now = Date()
        let predicate = store.predicateForEvents(withStart: now.addingTimeInterval(-15 * 60),
                                                 end: now.addingTimeInterval(24 * 3600), calendars: nil)
        let events = store.events(matching: predicate)
            .filter { !$0.isAllDay && $0.endDate > now }
            .sorted { $0.startDate < $1.startDate }
        guard let e = events.first else {
            if next != nil { next = nil }
            return
        }
        let join = Self.joinLink(in: [e.url?.absoluteString, e.location, e.notes])
        let color = e.calendar.cgColor.map { Color(cgColor: $0) } ?? Theme.accent
        let candidate = NextEvent(title: e.title ?? "Event", start: e.startDate, end: e.endDate,
                                  location: e.location, joinURL: join, color: color)
        if candidate != next { next = candidate }
    }

    /// Loads the selected calendar month on demand. The app asks for Calendar permission only
    /// when the user opens the Calendar page; events remain in EventKit and are never copied to disk.
    func loadMonth(containing date: Date) {
        guard !isDemoMode else { return }
        status = EKEventStore.authorizationStatus(for: .event)
        guard isAuthorized,
              let interval = Calendar.current.dateInterval(of: .month, for: date) else {
            monthEvents = []
            loadedMonth = nil
            return
        }
        loadedMonth = interval.start
        let predicate = store.predicateForEvents(withStart: interval.start, end: interval.end, calendars: nil)
        monthEvents = store.events(matching: predicate)
            .sorted { $0.startDate < $1.startDate }
            .map { event in
                AgendaEvent(
                    id: (event.eventIdentifier ?? event.title ?? "event") + "-\(event.startDate.timeIntervalSince1970)",
                    title: event.title ?? "Event",
                    start: event.startDate,
                    end: event.endDate,
                    location: event.location,
                    joinURL: Self.joinLink(in: [event.url?.absoluteString, event.location, event.notes]),
                    color: event.calendar.cgColor.map { Color(cgColor: $0) } ?? Theme.accent,
                    isAllDay: event.isAllDay
                )
            }
    }

    func events(on date: Date) -> [AgendaEvent] {
        guard let day = Calendar.current.dateInterval(of: .day, for: date) else { return [] }
        return monthEvents.filter { $0.start < day.end && ($0.end > day.start || $0.start >= day.start) }
    }

    func addEvent(title: String, start: Date, minutes: Int, location: String) throws {
        guard !isDemoMode, isAuthorized, let calendar = store.defaultCalendarForNewEvents,
              calendar.allowsContentModifications, minutes > 0, !title.isEmpty else {
            throw CocoaError(.fileWriteNoPermission)
        }
        let event = EKEvent(eventStore: store)
        event.calendar = calendar
        event.title = title
        event.startDate = start
        event.endDate = start.addingTimeInterval(Double(minutes) * 60)
        if !location.isEmpty { event.location = location }
        try store.save(event, span: .thisEvent)
        loadMonth(containing: start)
        refresh()
    }

    private static let linkPattern = try! NSRegularExpression(
        pattern: #"https?://[^\s<>"')\]]+"#, options: .caseInsensitive)
    private static let meetingHosts = ["zoom.us", "meet.google.com", "teams.microsoft.com", "teams.live.com",
                                       "webex.com", "whereby.com", "gotomeeting.com", "facetime.apple.com",
                                       "around.co", "meet.jit.si"]

    static func joinLink(in texts: [String?]) -> URL? {
        for text in texts.compactMap({ $0 }) {
            let ns = text as NSString
            for m in linkPattern.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
                let s = ns.substring(with: m.range)
                guard let url = URL(string: s), let host = url.host?.lowercased(), url.user == nil else { continue }
                if meetingHosts.contains(where: { host == $0 || host.hasSuffix("." + $0) }) { return url }
                if (host == "slack.com" || host.hasSuffix(".slack.com")) && url.path.hasPrefix("/huddle") { return url }
            }
        }
        return nil
    }
}

/// Compact macOS Calendar-style monochrome date badge: subtle graphite header over day numeral.
struct CalendarDateBadge: View {
    let date: Date
    let tint: Color
    var size: CGFloat = 32

    private static let monthFormatter: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "MMM"; return f
    }()

    private var month: String { Self.monthFormatter.string(from: date).uppercased() }
    private var day: String {
        String(Calendar.current.component(.day, from: date))
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)
        VStack(spacing: 0) {
            Text(month)
                .font(.system(size: max(6, size * 0.23), weight: .bold))
                .tracking(0.25)
                .foregroundStyle(UI.onActiveSurface)
                .frame(maxWidth: .infinity)
                .frame(height: size * 0.34)
                .background(UI.activeSurface)
            Text(day)
                .font(.system(size: max(10, size * 0.42), weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(UI.primaryText)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(UI.tileFill)
        }
        .frame(width: size, height: size)
        .clipShape(shape)
        .overlay(shape.strokeBorder(UI.tileStroke, lineWidth: 0.7))
    }
}

/// Row for the shade / hover island.
struct CalendarRow: View {
    @ObservedObject var calendar: CalendarModule

    var body: some View {
        if let e = calendar.next {
            HStack(spacing: 8) {
                CalendarDateBadge(date: e.start, tint: e.color, size: 26)
                VStack(alignment: .leading, spacing: 0.5) {
                    Text(e.title)
                        .font(UI.title(11))
                        .foregroundStyle(UI.primaryText)
                        .lineLimit(1)
                        .help(e.title)
                    HStack(spacing: 4) {
                        if e.isNow {
                            Circle().fill(UI.semanticPositive).frame(width: 5, height: 5)
                        }
                        Text(e.relative)
                            .font(UI.body(9.5))
                            .foregroundStyle(e.isNow ? UI.semanticPositive : UI.secondaryText)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 4)
                if let url = e.joinURL {
                    PillButton(title: "Join", symbol: "video.fill", prominent: true, small: true, help: url.host ?? "Join call") {
                        NSWorkspace.shared.open(url)
                    }
                }
            }
            .foregroundStyle(UI.primaryText)
            .islandCard(padding: UI.cardPadding)
        } else if calendar.canAsk {
            HStack(spacing: 8) {
                IconBadge(symbol: "calendar.badge.plus", tint: UI.primaryText, size: 26)
                VStack(alignment: .leading, spacing: 0.5) {
                    Text("Next event").font(UI.title(11))
                    Text("Upcoming events & meeting links")
                        .font(UI.body(9.5))
                        .foregroundStyle(UI.secondaryText)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                PillButton(title: "Allow", small: true, help: "Allow calendar access") { calendar.requestAccess() }
            }
            .foregroundStyle(UI.primaryText)
            .islandCard(padding: UI.cardPadding)
        }
    }
}

/// Wide, date-led calendar page for the Dynamic Island shade. The month grid and agenda are both
/// backed by EventKit; selecting a date never fabricates or copies event data.
struct CalendarWorkspace: View {
    @ObservedObject var module: CalendarModule
    let isHorizontal: Bool
    @Namespace private var daySelection
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var displayedMonth = Calendar.current.startOfDay(for: Date())
    @State private var selectedDate = Calendar.current.startOfDay(for: Date())
    @State private var showsWeek: Bool
    @State private var addingEvent = false

    init(module: CalendarModule, isHorizontal: Bool) {
        self.module = module
        self.isHorizontal = isHorizontal
        _showsWeek = State(initialValue: !isHorizontal)
    }

    @Environment(\.christmasAccent) private var christmasAccent
    private var blue: Color { christmasAccent ?? Color(red: 0.08, green: 0.52, blue: 1.0) }
    private let weekdays = Array(Calendar.current.shortStandaloneWeekdaySymbols
        .rotated(startingAt: Calendar.current.firstWeekday - 1))

    private var selectedTitle: String { selectedDate.formatted(.dateTime.weekday(.wide).month(.wide).day()) }
    private var selectedEvents: [CalendarModule.AgendaEvent] { module.events(on: selectedDate) }
    private var isDemoMode: Bool { ProcessInfo.processInfo.environment["KRAMAISLAND_DEMO"] == "1" }

    private var monthDays: [Date?] {
        let calendar = Calendar.current
        guard let range = calendar.range(of: .day, in: .month, for: displayedMonth),
              let interval = calendar.dateInterval(of: .month, for: displayedMonth) else { return [] }
        let leading = (calendar.component(.weekday, from: interval.start) - calendar.firstWeekday + 7) % 7
        let start = calendar.startOfDay(for: interval.start)
        let dates = range.compactMap { calendar.date(byAdding: .day, value: $0 - 1, to: start) }
        return Array(repeating: nil, count: leading) + dates.map(Optional.some)
    }

    private var visibleDays: [Date?] {
        guard showsWeek else { return monthDays }
        let calendar = Calendar.current
        let day = calendar.startOfDay(for: selectedDate)
        let offset = (calendar.component(.weekday, from: day) - calendar.firstWeekday + 7) % 7
        guard let weekStart = calendar.date(byAdding: .day, value: -offset, to: day) else { return [day] }
        return (0..<7).map { calendar.date(byAdding: .day, value: $0, to: weekStart) }
    }

    private var dayColumns: [GridItem] {
        Array(repeating: GridItem(.flexible(minimum: 18), spacing: 2), count: 7)
    }

    var body: some View {
        Group {
            if addingEvent {
                CalendarDraft(date: selectedDate, module: module) { date in
                    if let date {
                        selectedDate = date
                        displayedMonth = date
                    }
                    addingEvent = false
                }
            } else if isHorizontal {
                HStack(alignment: .top, spacing: 20) {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 5) {
                            Text(selectedDate, format: .dateTime.weekday(.abbreviated))
                                .foregroundStyle(UI.semanticCritical).textCase(.uppercase)
                            Text(selectedDate, format: .dateTime.day())
                            Text("W\(Calendar.current.component(.weekOfYear, from: selectedDate))")
                                .foregroundStyle(UI.semanticCritical.opacity(0.8))
                            Spacer()
                            addButton
                            toolButton("arrow.up.forward.app", help: "Open Calendar", action: openCalendar)
                                .contextMenu { Button("Calendar permissions") { PrivacyPane.open(PrivacyPane.calendars) } }
                        }.font(UI.title(13)).monospacedDigit()
                        agenda
                    }.frame(maxWidth: .infinity, alignment: .leading)
                    VStack(spacing: 2) {
                        HStack(spacing: 1) {
                            toolButton("chevron.left", help: showsWeek ? "Previous week" : "Previous month") { move(by: -1) }
                            toolButton("chevron.right", help: showsWeek ? "Next week" : "Next month") { move(by: 1) }
                            toolButton(showsWeek ? "calendar" : "calendar.day.timeline.left",
                                       help: showsWeek ? "Show full month" : "Show week") { showsWeek.toggle() }
                            Spacer(minLength: 0)
                            Button(action: jumpToToday) {
                                Text(displayedMonth, format: .dateTime.month(.abbreviated).year())
                                    .textCase(.uppercase).font(UI.title(13)).foregroundStyle(UI.semanticCritical)
                            }.buttonStyle(.plain).help("Go to today")
                        }
                        datePanel
                    }
                    .frame(maxWidth: .infinity)
                }
            } else {
                VStack(spacing: 8) {
                    toolbar
                    datePanel
                    agenda
                }
            }
        }
        .padding(.horizontal, isHorizontal ? 12 : 5)
        .padding(.vertical, 5)
        .onAppear {
            if !isDemoMode {
                module.loadMonth(containing: displayedMonth)
            }
        }
        .onChange(of: module.status) { _ in
            if !isDemoMode {
                module.loadMonth(containing: displayedMonth)
            }
        }
        .animation(reduceMotion ? nil : Motion.spring, value: selectedDate)
        .animation(Motion.spring, value: displayedMonth)
        .animation(Motion.quick, value: showsWeek)
    }

    @ViewBuilder
    private var agenda: some View {
        if !module.isAuthorized && !isDemoMode {
            permissionCard
        } else if isHorizontal {
            ScrollView {
                agendaPanel.id(selectedDate).transition(.opacity)
            }
            .frame(height: 170)
        } else {
            agendaPanel.id(selectedDate).transition(.opacity)
        }
    }

    @ViewBuilder private var addButton: some View {
        if module.isAuthorized {
            toolButton("plus", help: "Add calendar event") { addingEvent = true }
        }
    }

    private var toolbar: some View {
        HStack(spacing: 7) {
            Text(displayedMonth.formatted(.dateTime.month(.abbreviated).year()))
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(UI.primaryText)
                .lineLimit(1)
            Button(action: jumpToToday) { Text("Today").fixedSize() }
                .font(.system(size: 11, weight: .semibold))
                .buttonStyle(MonoPressableButtonStyle())
                .foregroundStyle(UI.primaryText)
                .padding(.horizontal, 9.5)
                .frame(height: 28)
                .background(UI.glassControlGradient(hovering: false), in: Capsule())
                .overlay(Capsule().strokeBorder(UI.controlEdge, lineWidth: 0.65))
                .help("Go to today")
            Spacer(minLength: 4)
            toolButton(showsWeek ? "calendar" : "calendar.day.timeline.left",
                       help: showsWeek ? "Show full month" : "Show week") { showsWeek.toggle() }
            toolButton("chevron.left", help: showsWeek ? "Previous week" : "Previous month") { move(by: -1) }
            toolButton("chevron.right", help: showsWeek ? "Next week" : "Next month") { move(by: 1) }
            addButton
            toolButton("arrow.up.forward.app", help: "Open Calendar", action: openCalendar)
                .contextMenu {
                    Button("Calendar permissions") { PrivacyPane.open(PrivacyPane.calendars) }
                }

        }
    }

    private var datePanel: some View {
        VStack(alignment: .leading, spacing: 8) {
            LazyVGrid(columns: dayColumns, spacing: 2) {
                ForEach(Array(weekdays.enumerated()), id: \.offset) { _, day in
                    Text(day.uppercased())
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(UI.secondaryText)
                        .frame(maxWidth: .infinity, minHeight: 16)
                }
                ForEach(Array(visibleDays.enumerated()), id: \.offset) { _, date in
                    if let date {
                        dayCell(date)
                    } else {
                        Color.clear.frame(height: 26)
                    }
                }
            }
        }
        .padding(.vertical, isHorizontal ? 3 : 8)
    }

    private func dayCell(_ date: Date) -> some View {
        let calendar = Calendar.current
        let selected = calendar.isDate(date, inSameDayAs: selectedDate)
        let today = calendar.isDateInToday(date)
        let hasEvents = !module.events(on: date).isEmpty
        let inMonth = calendar.isDate(date, equalTo: displayedMonth, toGranularity: .month)

        return Button {
            selectedDate = date
            if !inMonth {
                displayedMonth = date
                module.loadMonth(containing: date)
            }
        } label: {
            VStack(spacing: 1) {
                Text(date.formatted(.dateTime.day()))
                    .font(.system(size: showsWeek ? 21 : 13, weight: selected || today ? .semibold : .medium, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(selected ? Color.white : (today ? UI.semanticCritical : (inMonth ? UI.primaryText : UI.tertiaryText)))
                    .frame(maxWidth: .infinity, minHeight: 19)
                Circle()
                    .fill(hasEvents ? (selected ? .white : .secondary) : .clear)
                    .frame(width: 3.5, height: 3.5)
            }
            .frame(maxWidth: .infinity, minHeight: showsWeek ? 34 : 26)
            .background {
                if selected {
                    Circle().fill(UI.semanticCritical)
                        .matchedGeometryEffect(id: "day", in: daySelection)
                } else if today {
                    Circle().strokeBorder(UI.semanticCritical.opacity(0.7), lineWidth: 1)
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .animation(Motion.quick, value: selected)
        }
        .buttonStyle(MonoPressableButtonStyle())
        .help(date.formatted(date: .complete, time: .omitted) + (hasEvents ? ", events scheduled" : ""))
        .accessibilityLabel(date.formatted(date: .complete, time: .omitted) + (hasEvents ? ", events scheduled" : ""))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var agendaPanel: some View {
        VStack(alignment: .leading, spacing: 7) {
            if !isHorizontal {
                HStack(alignment: .firstTextBaseline) {
                    Text(selectedTitle)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(UI.primaryText)
                        .lineLimit(1)
                    Spacer(minLength: 3)
                    Text(selectedEvents.isEmpty ? "" : "\(selectedEvents.count)")
                        .font(.system(size: 9, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(UI.secondaryText)
                }
            }
            if selectedEvents.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Nothing scheduled")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(UI.secondaryText)
                    Button("Open Calendar", action: openCalendar)
                        .font(.system(size: 9, weight: .semibold))
                        .buttonStyle(.plain)
                        .foregroundStyle(blue)
                        .padding(.top, 2)
                }
                .frame(maxWidth: .infinity, minHeight: 46, alignment: .leading)
            } else {
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(selectedEvents) { event in
                        eventRow(event)
                    }
                }

            }
            if isHorizontal, selectedEvents.count < 4,
               let next = module.monthEvents.first(where: { $0.start > selectedDate && !Calendar.current.isDate($0.start, inSameDayAs: selectedDate) }) {
                Text(next.start, format: .dateTime.weekday(.abbreviated).month(.abbreviated).day())
                    .textCase(.uppercase).font(UI.caption(10)).foregroundStyle(UI.secondaryText)
                ForEach(module.events(on: next.start).prefix(4)) { event in eventRow(event) }
            }
        }
        .padding(.top, 4)
    }

    private func eventRow(_ event: CalendarModule.AgendaEvent) -> some View {
        HStack(spacing: 7) {
            Capsule().fill(event.color).frame(width: 3, height: 30)
            VStack(alignment: .leading, spacing: 2) {
                Text(event.title).font(UI.title(12.5)).foregroundStyle(event.color)
                HStack(spacing: 5) {
                    if event.isAllDay {
                        Text("All day")
                    } else {
                        Text("\(CalendarModule.NextEvent.clock(event.start)) – \(CalendarModule.NextEvent.clock(event.end))")
                            .monospacedDigit().fixedSize()
                    }
                    if let location = event.location, !location.isEmpty {
                        Text("· \(location)")
                            .foregroundStyle(UI.secondaryText)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                }.font(UI.caption(10.5)).foregroundStyle(event.color)
            }
            .lineLimit(1)
            .help([event.title, event.location].compactMap { $0 }.joined(separator: " · "))
            Spacer(minLength: 0)
            if let url = event.joinURL {
                Button { NSWorkspace.shared.open(url) } label: {
                    Image(systemName: "video.fill")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(UI.primaryText)
                        .frame(width: 22, height: 22)
                        .background(UI.glassControlGradient(hovering: false), in: Circle())
                        .overlay(Circle().strokeBorder(UI.controlEdge, lineWidth: 0.6))
                }
                .buttonStyle(MonoPressableButtonStyle())
                .help("Join meeting")
                .accessibilityLabel("Join \(event.title)")
            }

        }
        .padding(.vertical, 5).padding(.horizontal, 6)
        .background(event.color.opacity(0.15), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
        .opacity(event.end < Date() ? 0.64 : 1)
    }

    private func toolButton(_ symbol: String, help: String, active: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(active ? blue : UI.secondaryText)
                .frame(width: 28, height: 28)
                .background(active ? blue.opacity(0.14) : .clear, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(help)
    }

    @ViewBuilder
    private var permissionCard: some View {
        HStack(spacing: 9) {
            Image(systemName: "calendar.badge.clock")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(blue)
            VStack(alignment: .leading, spacing: 2) {
                Text(module.canAsk ? "Allow Calendar access" : "Calendar access is off")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(UI.primaryText)
                Text("Show your events here.")
                    .font(.system(size: 9))
                    .foregroundStyle(UI.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 4)
            PillButton(title: module.canAsk ? "Allow" : "Settings", prominent: true, small: true) {
                if module.canAsk { module.requestAccess() }
                else { PrivacyPane.open(PrivacyPane.calendars) }
            }
        }
        .islandCard(padding: 12)
    }

    private func move(by amount: Int) {
        let component: Calendar.Component = showsWeek ? .weekOfYear : .month
        guard let next = Calendar.current.date(byAdding: component, value: amount, to: selectedDate) else { return }
        selectedDate = next
        displayedMonth = next
        module.loadMonth(containing: next)
    }

    private func jumpToToday() {
        let today = Calendar.current.startOfDay(for: Date())
        selectedDate = today
        displayedMonth = today
        module.loadMonth(containing: today)
    }

    private func openCalendar() {
        NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Calendar.app"))
    }
}

private extension Array where Element == String {
    func rotated(startingAt index: Int) -> [String] {
        guard !isEmpty else { return self }
        let pivot = ((index % count) + count) % count
        return Array(self[pivot...]) + Array(self[..<pivot])
    }
}

private struct CalendarDraft: View {
    @State private var title = ""
    @State private var location = ""
    @State private var start: Date
    @State private var duration = 30
    @State private var failure: String?
    @FocusState private var typing: Bool
    let module: CalendarModule
    let close: (Date?) -> Void

    init(date: Date, module: CalendarModule, close: @escaping (Date?) -> Void) {
        self.module = module
        self.close = close
        let calendar = Calendar.current
        let morning = calendar.date(bySettingHour: 9, minute: 0, second: 0, of: date)
        let next = calendar.nextDate(after: Date(), matching: DateComponents(minute: 0), matchingPolicy: .nextTime)
        _start = State(initialValue: (calendar.isDateInToday(date) ? next : morning) ?? date)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("New event").font(UI.title(14))
                Spacer()
                PillButton(title: "Cancel", small: true) { close(nil) }
                PillButton(title: "Save", prominent: true, small: true) {
                    do {
                        try module.addEvent(title: title.trimmingCharacters(in: .whitespacesAndNewlines),
                                            start: start, minutes: duration, location: location)
                        close(start)
                    } catch { failure = error.localizedDescription }
                }.disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            TextField("Event name", text: $title).focused($typing)
            TextField("Location or meeting link", text: $location)
            HStack {
                DatePicker("Start", selection: $start).labelsHidden().datePickerStyle(.field)
                Spacer()
                Picker("Length", selection: $duration) {
                    ForEach([15, 30, 45, 60, 90, 120], id: \.self) { Text("\($0) min").tag($0) }
                }.labelsHidden().frame(width: 82)
            }.controlSize(.small)
            Text(failure ?? "Saves to your default calendar.").font(UI.caption(11))
                .foregroundStyle(failure == nil ? UI.secondaryText : UI.warning)
        }.textFieldStyle(.roundedBorder).islandCard(padding: 12).onAppear { typing = true }
    }
}
