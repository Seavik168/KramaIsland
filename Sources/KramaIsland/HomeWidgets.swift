import SwiftUI

extension HomeWidget {
    var tint: Color {
        switch self {
        case .media: return Color(red: 0.79, green: 0.64, blue: 1)
        case .timer: return UI.timer
        case .system: return .mint
        case .calendar: return UI.info
        case .tasks: return UI.timer
        case .weather: return .cyan
        case .notes: return .blue
        case .shelf: return .indigo
        case .sound: return UI.secondaryText
        case .shortcuts: return .indigo
        case .mirror: return .cyan
        case .clipboard: return .orange
        case .messages: return UI.success
        }
    }
}

/// Both the passive hover preview and the click-open Home use the same live controls.
/// Text entry stays in the key panel, so hovering never takes the keyboard away from another app.
struct HomeGrid: View {
    @ObservedObject var state: IslandState
    let widgets: [HomeWidget]
    let preview: Bool
    let columns: Int
    let now: Date

    var body: some View {
        let rows = stride(from: 0, to: widgets.count, by: columns).map {
            Array(widgets[$0..<min($0 + columns, widgets.count)])
        }
        VStack(spacing: HomeLayout.rowGap) {
            ForEach(rows.indices, id: \.self) { index in
                if index > 0 { Rectangle().fill(.white.opacity(0.12)).frame(height: HomeLayout.line) }
                widgetRow(rows[index])
            }
        }
    }

    private func widgetRow(_ row: [HomeWidget]) -> some View {
        GeometryReader { proxy in
            let gap: CGFloat = proxy.size.width > 620 ? 13 : 9
            let available = proxy.size.width - CGFloat(row.count - 1) * (gap * 2 + 1)
            let weights = row.reduce(0) { $0 + weight($1) }
            HStack(spacing: gap) {
                ForEach(row) { widget in
                    if widget != row.first {
                        Rectangle().fill(.white.opacity(0.14)).frame(width: 1).padding(.vertical, 2)
                    }
                    content(widget)
                        .frame(maxWidth: 360, maxHeight: .infinity)
                        .frame(width: max(0, available * weight(widget) / weights))
                }
            }
        }
        .frame(height: HomeLayout.rowHeight)
    }

    private func weight(_ widget: HomeWidget) -> CGFloat {
        switch widget {
        case .media: return 1.12
        case .timer: return 1.24
        case .tasks: return 0.96
        case .system: return 0.82
        default: return 1
        }
    }

    private func open(_ tab: ShadeTab) {
        state.openShade(on: state.activeDisplayID, tab: tab)
    }

    @ViewBuilder private func content(_ widget: HomeWidget) -> some View {
        switch widget {
        case .media:
            HomePlayer(media: state.media, controller: state.mediaController)
        case .timer:
            HomeTimer(engine: state.timer)
        case .system:
            HomeSystem()
        case .calendar:
            HomeAgenda(calendar: state.calendar, now: now) { open(.calendar) }
        case .tasks:
            HomeTasks(store: state.tasks, locked: state.isPrivateContentLocked) { open(.tasks) }
        case .weather:
            HomeWeather(module: state.weather)
        case .notes:
            HomeNotes(notes: state.notes, locked: state.isPrivateContentLocked, preview: preview,
                      open: { open(.notes) }, activate: { open(.home) })
        case .shelf:
            HomeShelf(shelf: state.shelf) { open(.shelf) }
        case .shortcuts:
            HomeShortcuts(locked: state.isPrivateContentLocked, unlock: { open(.tasks) })
        case .mirror:
            HomeMirror()
        case .clipboard:
            HomeClipboard(clipboard: state.clipboard, locked: state.isPrivateContentLocked) { open(.shelf) }
        case .messages:
            HomeMessages(state: state) {
                state.selectedNotificationCategory = .message
                open(.notifications)
            }
        case .sound:
            HomeSound(volume: state.volume) { open(.controls) }
        }
    }
}

struct WidgetHeading: View {
    let widget: HomeWidget
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack(spacing: 6) {
                Image(systemName: widget.symbol).foregroundStyle(widget.tint)
                Text(widget.title).font(UI.title(12))
                Spacer(minLength: 2)
                Image(systemName: "chevron.right").font(UI.caption(10)).foregroundStyle(UI.secondaryText)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(MonoPressableButtonStyle())
        .help("Open \(widget.title)")
    }
}

private struct HomePlayer: View {
    let media: NowPlaying?
    let controller: MediaController

    var body: some View {
        GeometryReader { proxy in
            let size = min(111, max(54, proxy.size.width * 0.4))
            HStack(spacing: 11) {
                if let media {
                    Button(action: controller.openPlayer) {
                        ArtworkView(image: media.artwork, size: size, radius: 13, fallbackIcon: media.icon)
                            .overlay(alignment: .bottomTrailing) {
                                if AppSettings.shared.realSpectrum && media.isPlaying {
                                    LevelMeter(playing: true).padding(4).background(.black.opacity(0.65), in: Capsule()).padding(4)
                                }
                            }
                            .overlay(RoundedRectangle(cornerRadius: 13).strokeBorder(.white.opacity(0.14), lineWidth: 0.6))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Open \(media.platformCaption)")
                    VStack(spacing: 0) {
                        Text(media.title.isEmpty ? media.platformName : media.title).font(UI.title(13))
                        Text(media.artist.isEmpty ? media.platformCaption : media.artist)
                            .font(UI.body(11.5)).foregroundStyle(UI.secondaryText)
                            .padding(.top, 2)
                        HStack(spacing: 7) {
                            TransportButton(symbol: "backward.fill", glyph: 14, size: 29, action: controller.previous)
                                .accessibilityLabel("Previous track")
                            TransportButton(symbol: media.isPlaying ? "pause.fill" : "play.fill",
                                            glyph: 17, size: 31, action: controller.togglePlayPause)
                                .accessibilityLabel(media.isPlaying ? "Pause" : "Play")
                            TransportButton(symbol: "forward.fill", glyph: 14, size: 29, action: controller.next)
                                .accessibilityLabel("Next track")
                        }.padding(.vertical, 5)
                        if media.duration > 0 {
                            ProgressStrip(media: media, onSeek: controller.seek, compact: true)
                        }
                    }
                    .lineLimit(1)
                    .frame(maxWidth: .infinity)
                } else {
                    MediaLaunchers()
                }
            }.frame(maxHeight: .infinity)
        }
    }
}

private struct HomeTimer: View {
    @ObservedObject var engine: TimerEngine
    @AppStorage("homeFocusMinutes") private var focusMinutes = 10
    @AppStorage("homeBreakMinutes") private var breakMinutes = 5
    @AppStorage("homeBreakSelected") private var isBreak = false

    private var minutes: Int {
        get { min(60, max(1, isBreak ? breakMinutes : focusMinutes)) }
        nonmutating set {
            if isBreak { breakMinutes = newValue } else { focusMinutes = newValue }
        }
    }

    var body: some View {
        if engine.showStopwatch {
            StopwatchView(engine: engine)
        } else if engine.isActive {
            HStack(spacing: 10) {
                ZStack {
                    TimerRing(progress: engine.progress, size: 46, lineWidth: 4)
                    Image(systemName: "timer").foregroundStyle(UI.timer)
                }
                VStack(alignment: .leading, spacing: 5) {
                    Text(engine.display).monospacedDigit().font(UI.numeral(23))
                        .foregroundStyle(UI.timer).lineLimit(1).minimumScaleFactor(0.65)
                    Text(engine.isRunning ? "Running" : "Paused").font(UI.caption(11)).foregroundStyle(UI.secondaryText)
                }
                Spacer(minLength: 0)
                VStack(spacing: 6) {
                    IconButton(symbol: engine.isRunning ? "pause.fill" : "play.fill", size: 28, tint: UI.timer,
                               help: engine.isRunning ? "Pause timer" : "Resume timer", action: engine.toggle)
                    IconButton(symbol: "stop.fill", size: 28, help: "Stop timer", action: engine.reset)
                }
            }
        } else {
            VStack(spacing: 6) {
                HStack(spacing: 4) {
                    modeButton("Focus", breakMode: false)
                    modeButton("Break", breakMode: true)
                    Spacer(minLength: 0)
                    Text(String(format: "%02d:00", minutes))
                        .font(.system(size: 32, weight: .medium, design: .rounded))
                        .monospacedDigit().foregroundStyle(UI.timer)
                        .minimumScaleFactor(0.60)
                        .overlay {
                            Menu {
                                ForEach(engine.presets, id: \.self) { value in
                                    Button("\(value) minutes") { minutes = value }
                                }
                                Divider()
                                Button("One minute less") { minutes -= 1 }.disabled(minutes == 1)
                                Button("One minute more") { minutes += 1 }.disabled(minutes == 60)
                            } label: { Color.clear.contentShape(Rectangle()) }
                            .menuStyle(.borderlessButton).menuIndicator(.hidden)
                            .accessibilityLabel("Timer presets")
                        }.help("Timer presets")
                }
                .lineLimit(1).minimumScaleFactor(0.78)
                TimerRuler(minutes: Binding(get: { minutes }, set: { minutes = $0 }))
                HStack(spacing: 7) {
                    Button { engine.start(minutes: minutes) } label: {
                        Text("Start Timer")
                            .font(UI.title(12))
                            .frame(maxWidth: 124, minHeight: 35)
                            .foregroundStyle(UI.timer)
                            .background(
                                LinearGradient(
                                    colors: [UI.timer.opacity(0.24), UI.timer.opacity(0.14)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                ),
                                in: Capsule()
                            )
                            .overlay(
                                Capsule().strokeBorder(
                                    LinearGradient(
                                        colors: [UI.timer.opacity(0.42), UI.timer.opacity(0.12)],
                                        startPoint: .top,
                                        endPoint: .bottom
                                    ),
                                    lineWidth: 0.65
                                )
                            )
                    }
                    .buttonStyle(MonoPressableButtonStyle())
                    .accessibilityLabel("Start \(minutes) minute timer")
                    Button { engine.chimeEnabled.toggle() } label: {
                        Image(systemName: engine.chimeEnabled ? "speaker.wave.2.fill" : "speaker.slash.fill")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(engine.chimeEnabled ? UI.timer : UI.secondaryText)
                            .frame(width: 34, height: 34)
                            .background(
                                engine.chimeEnabled
                                    ? LinearGradient(colors: [UI.timer.opacity(0.24), UI.timer.opacity(0.13)], startPoint: .top, endPoint: .bottom)
                                    : UI.glassControlGradient(hovering: false),
                                in: Circle()
                            )
                            .overlay(
                                Circle().strokeBorder(
                                    engine.chimeEnabled
                                        ? LinearGradient(colors: [UI.timer.opacity(0.42), UI.timer.opacity(0.12)], startPoint: .top, endPoint: .bottom)
                                        : UI.controlEdge,
                                    lineWidth: 0.65
                                )
                            )
                    }.buttonStyle(MonoPressableButtonStyle())
                    .help(engine.chimeEnabled ? "Mute timer chime" : "Turn on timer chime")
                    .accessibilityLabel("Timer chime")
                    .accessibilityValue(engine.chimeEnabled ? "On" : "Off")
                    IconButton(symbol: "stopwatch.fill", size: 34,
                               tint: engine.stopwatch.isRunning ? UI.timer : UI.secondaryText,
                               help: "Open stopwatch", action: engine.openStopwatch)
                    Spacer(minLength: 0)
                }
            }
        }
    }

    private func modeButton(_ label: String, breakMode: Bool) -> some View {
        let selected = isBreak == breakMode
        return Button { isBreak = breakMode } label: {
            Text(label).font(UI.title(12)).padding(.horizontal, 10).frame(height: 27)
                .foregroundStyle(selected ? UI.timer : UI.secondaryText)
                .background(
                    selected
                        ? LinearGradient(colors: [UI.timer.opacity(0.25), UI.timer.opacity(0.13)], startPoint: .top, endPoint: .bottom)
                        : UI.glassControlGradient(hovering: false),
                    in: Capsule()
                )
                .overlay(
                    Capsule().strokeBorder(
                        selected
                            ? LinearGradient(colors: [UI.timer.opacity(0.42), UI.timer.opacity(0.12)], startPoint: .top, endPoint: .bottom)
                            : UI.controlEdge,
                        lineWidth: 0.6
                    )
                )
        }
        .buttonStyle(MonoPressableButtonStyle())
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct TimerRuler: View {
    @Binding var minutes: Int
    @State private var origin: Int?

    static func selection(from origin: Int, offset: CGFloat, width: CGFloat) -> Int {
        let interval = max(1, width / 22)
        return min(60, max(1, origin + Int((offset / interval).rounded())))
    }

    var body: some View {
        GeometryReader { proxy in
            Canvas { context, size in
                let middle = size.width * 0.5
                for delta in -10...10 {
                    let tick = minutes + delta
                    guard (1...60).contains(tick) else { continue }
                    let x = middle + CGFloat(delta) * size.width / 22
                    let major = tick.isMultiple(of: 5)
                    let color = delta == 0 ? Color.white : UI.timer.opacity(0.79 - 0.038 * Double(abs(delta)))
                    if delta == 0 || (major && abs(delta) >= 2) {
                        let label = Text(String(tick)).font(UI.caption(11)).foregroundColor(color)
                        context.draw(label, at: CGPoint(x: x, y: 5))
                    }
                    let bar = CGRect(x: x - 0.7, y: 14, width: 1.6, height: major || delta == 0 ? 21 : 18)
                    context.fill(Path(roundedRect: bar, cornerRadius: 0.7), with: .color(color))
                }
                var marker = Path()
                marker.move(to: CGPoint(x: middle, y: 36))
                marker.addLine(to: CGPoint(x: middle - 4, y: 41))
                marker.addLine(to: CGPoint(x: middle + 4, y: 41))
                marker.closeSubpath()
                context.fill(marker, with: .color(UI.timer))
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { drag in
                    let start = origin ?? minutes
                    origin = start
                    minutes = Self.selection(from: start, offset: -drag.translation.width, width: proxy.size.width)
                }
                .onEnded { drag in
                    if abs(drag.translation.width) < 3 {
                        minutes = Self.selection(from: origin ?? minutes, offset: drag.location.x - proxy.size.width / 2,
                                                 width: proxy.size.width)
                    }
                    origin = nil
                })
        }
        .frame(height: 42)
        .help("Drag the scale or click a tick to set minutes")
        .accessibilityElement()
        .accessibilityLabel("Timer duration")
        .accessibilityValue("\(minutes) minutes")
        .accessibilityAdjustableAction { direction in
            minutes = min(60, max(1, minutes + (direction == .increment ? 1 : -1)))
        }
    }
}

private struct HomeAgenda: View {
    @ObservedObject var calendar: CalendarModule
    let now: Date
    let open: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button(action: open) {
                HStack(spacing: 6) {
                    Text(now, format: .dateTime.weekday(.wide).month(.abbreviated).day())
                        .font(UI.title(12)).foregroundStyle(UI.info)
                    Spacer()
                    Image(systemName: "chevron.right").font(UI.caption(10)).foregroundStyle(UI.secondaryText)
                }.contentShape(Rectangle())
            }
            .buttonStyle(MonoPressableButtonStyle())
            .help("Open Calendar")
            if let event = calendar.next {
                HStack(spacing: 7) {
                    Capsule().fill(event.color).frame(width: 3, height: 35)
                    Button(action: open) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(event.title).font(UI.title(13))
                            Text(event.relative).font(UI.body(11)).foregroundStyle(UI.secondaryText)
                        }.lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                    }.buttonStyle(.plain)
                    if let url = event.joinURL {
                        PillButton(title: "Join", symbol: "video.fill", small: true, help: "Join meeting") {
                            NSWorkspace.shared.open(url)
                        }
                    }
                }.frame(height: 46)
            } else {
                Button(action: open) {
                    Label(calendar.isAuthorized ? "No upcoming events" : "Connect Calendar", systemImage: "calendar")
                        .font(UI.body(12)).foregroundStyle(UI.secondaryText)
                        .frame(maxWidth: .infinity, minHeight: 46, alignment: .leading)
                }.buttonStyle(.plain)
            }
        }
    }
}

private struct HomeTasks: View {
    @ObservedObject var store: IslandTaskStore
    let locked: Bool
    let open: () -> Void

    var body: some View {
        if !locked && store.pending.isEmpty && store.errorMessage == nil {
            VStack(spacing: 8) {
                Image(systemName: "checklist").font(.system(size: 22)).foregroundStyle(UI.timer)
                Text(store.items.isEmpty ? "No tasks yet" : "All done").font(UI.title(12)).foregroundStyle(UI.secondaryText)
                Button(action: open) {
                    Label("Add a task", systemImage: "plus").font(UI.title(12)).foregroundStyle(UI.timer)
                        .padding(.horizontal, 11).frame(height: 26)
                        .background(UI.timer.opacity(0.15), in: Capsule())
                }.buttonStyle(MonoPressableButtonStyle())
            }
        } else {
            taskList
        }
    }

    private var taskList: some View {
        VStack(alignment: .leading, spacing: 6) {
            WidgetHeading(widget: .tasks, open: open)
            if locked || store.errorMessage != nil {
                Button(action: open) {
                    Label(locked ? "Unlock tasks" : (store.errorMessage == nil ? "Add a task" : "Review tasks"),
                          systemImage: locked ? "lock.fill" : "plus.circle")
                        .font(UI.body(12))
                        .foregroundStyle(UI.secondaryText)
                        .frame(maxWidth: .infinity, minHeight: 46, alignment: .leading)
                        .contentShape(Rectangle())
                }.buttonStyle(.plain)
            } else {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(store.pending.prefix(2)) { item in
                        HStack(spacing: 4) {
                            TaskCheckmark(store: store, item: item)
                            Button(action: open) {
                                Text(item.title).font(UI.body(12)).lineLimit(1)
                            }.buttonStyle(.plain)
                        }
                    }
                }.frame(height: 46, alignment: .top)
            }
        }
    }
}

private struct HomeWeather: View {
    @ObservedObject var module: WeatherModule

    var body: some View {
        VStack(spacing: 8) {
            HStack {
                Text("Weather").font(UI.title(12))
                Spacer()
                IconButton(symbol: "arrow.clockwise", help: "Refresh local weather", action: module.refresh)
                    .disabled(module.isLoading)
            }
            if let weather = module.weather {
                HStack(spacing: 7) {
                    Image(systemName: weather.symbol).font(.system(size: 21)).symbolRenderingMode(.multicolor)
                    Text("\(Int(weather.temperature.rounded()))°").font(UI.numeral(22))
                    Text(weather.description).font(UI.body(11)).foregroundStyle(UI.secondaryText)
                    Spacer(minLength: 0)
                }
            } else {
                Button(module.message, action: module.refresh).buttonStyle(.plain)
                    .font(UI.body(11)).foregroundStyle(UI.secondaryText).disabled(module.isLoading)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

private struct HomeShelf: View {
    @ObservedObject var shelf: ShelfStore
    let open: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            WidgetHeading(widget: .shelf, open: open)
            HStack {
                if shelf.items.isEmpty {
                    Text("Drop files on the island").font(UI.body(11)).foregroundStyle(UI.secondaryText)
                } else {
                    ForEach(shelf.items.prefix(4), id: \.self) { url in
                        Image(nsImage: AppIconCache.fileIcon(for: url.path)).resizable().frame(width: 28, height: 28)
                            .help(url.lastPathComponent)
                            .onDrag { NSItemProvider(object: url as NSURL) }
                    }
                }
                Spacer(minLength: 0)
                Text("\(shelf.items.count)").font(UI.numeral(15))
            }
        }
    }
}

private struct HomeSound: View {
    @ObservedObject var volume: VolumeController
    let open: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            WidgetHeading(widget: .sound, open: open)
            Text(volume.deviceName).font(UI.body(11)).foregroundStyle(UI.secondaryText).lineLimit(1)
            VolumeSlider(volume: volume)
        }
    }
}
