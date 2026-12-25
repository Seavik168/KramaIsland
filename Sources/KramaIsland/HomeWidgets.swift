import SwiftUI

extension HomeWidget {
    var tint: Color {
        switch self {
        case .media: return Color(red: 0.79, green: 0.64, blue: 1)
        case .timer: return UI.timer
        case .system: return .mint
        case .calendar: return UI.info
        case .tasks: return .mint
        case .weather: return .cyan
        case .notes: return .blue
        case .shelf: return .indigo
        case .sound: return UI.secondaryText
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
        case .media: return 1.15
        case .system: return 0.75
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
        case .sound:
            HomeSound(volume: state.volume) { open(.controls) }
        }
    }
}

private struct WidgetHeading: View {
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
            let size = min(94, max(64, proxy.size.width * 0.39))
            HStack(spacing: 11) {
                if let media {
                    Button(action: controller.openPlayer) {
                        ArtworkView(image: media.artwork, size: size, radius: 13, fallbackIcon: media.icon)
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
                    ZStack {
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: [.white.opacity(0.12), .white.opacity(0.045)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(UI.cardEdge, lineWidth: 0.75)
                        Image(systemName: "waveform")
                            .font(.system(size: size * 0.36, weight: .medium))
                            .foregroundStyle(UI.primaryText.opacity(0.84))
                    }
                    .frame(width: size, height: size)
                    VStack(spacing: 9) {
                        Text("Nothing playing").font(UI.title(12)).lineLimit(1).minimumScaleFactor(0.85)
                        Button {
                            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Music") {
                                NSWorkspace.shared.openApplication(at: url, configuration: .init())
                            }
                        } label: {
                            Label("Open Music", systemImage: "music.note").font(UI.title(11))
                                .padding(.horizontal, 10).frame(height: 26)
                                .background(UI.glassControlGradient(hovering: false), in: Capsule())
                                .overlay(Capsule().strokeBorder(UI.controlEdge, lineWidth: 0.65))
                        }.buttonStyle(MonoPressableButtonStyle())
                    }.frame(maxWidth: .infinity)
                }
            }.frame(maxHeight: .infinity)
        }
    }
}

private struct HomeTimer: View {
    @ObservedObject var engine: TimerEngine
    @AppStorage("homeFocusMinutes") private var focusMinutes = 25
    @AppStorage("homeBreakMinutes") private var breakMinutes = 5
    @AppStorage("homeBreakSelected") private var isBreak = false

    private var minutes: Int {
        get { min(60, max(1, isBreak ? breakMinutes : focusMinutes)) }
        nonmutating set {
            if isBreak { breakMinutes = newValue } else { focusMinutes = newValue }
        }
    }

    var body: some View {
        if engine.isActive {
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
            VStack(spacing: 4) {
                HStack(spacing: 4) {
                    modeButton("Focus", breakMode: false)
                    modeButton("Break", breakMode: true)
                    Spacer(minLength: 0)
                    Text(String(format: "%02d:00", minutes))
                        .font(.system(size: 24, weight: .medium, design: .rounded))
                        .monospacedDigit().foregroundStyle(UI.timer)
                }
                .lineLimit(1).minimumScaleFactor(0.78)
                TimerRuler(minutes: Binding(get: { minutes }, set: { minutes = $0 }))
                HStack(spacing: 7) {
                    Button { engine.start(minutes: minutes) } label: {
                        Text("Start Timer")
                            .font(UI.title(12))
                            .frame(maxWidth: .infinity, minHeight: 29)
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
                            .frame(width: 29, height: 29)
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
                    Menu {
                        ForEach(engine.presets, id: \.self) { value in
                            Button("\(value) minutes") { minutes = value }
                        }
                        Divider()
                        Button("One minute less") { minutes -= 1 }.disabled(minutes == 1)
                        Button("One minute more") { minutes += 1 }.disabled(minutes == 60)
                    } label: {
                        Image(systemName: "stopwatch.fill")
                            .font(.system(size: 13, weight: .medium))
                            .frame(width: 29, height: 29)
                    }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                    .frame(width: 29, height: 29)
                    .background(UI.glassControlGradient(hovering: false), in: Circle())
                    .overlay(Circle().strokeBorder(UI.controlEdge, lineWidth: 0.65))
                    .help("Timer presets").accessibilityLabel("Timer presets")
                }
            }
        }
    }

    private func modeButton(_ label: String, breakMode: Bool) -> some View {
        let selected = isBreak == breakMode
        return Button { isBreak = breakMode } label: {
            Text(label).font(UI.title(11)).padding(.horizontal, 9).frame(height: 23)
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
                        let label = Text(String(tick)).font(UI.caption(9)).foregroundColor(color)
                        context.draw(label, at: CGPoint(x: x, y: 5))
                    }
                    let bar = CGRect(x: x - 0.7, y: 12, width: 1.4, height: major || delta == 0 ? 15 : 12)
                    context.fill(Path(roundedRect: bar, cornerRadius: 0.7), with: .color(color))
                }
                var marker = Path()
                marker.move(to: CGPoint(x: middle, y: 28))
                marker.addLine(to: CGPoint(x: middle - 3.5, y: 32))
                marker.addLine(to: CGPoint(x: middle + 3.5, y: 32))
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
        .frame(height: 33)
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
        VStack(alignment: .leading, spacing: 6) {
            WidgetHeading(widget: .tasks, open: open)
            if locked || store.pending.isEmpty || store.errorMessage != nil {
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
