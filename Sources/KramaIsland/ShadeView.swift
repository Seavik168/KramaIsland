import Combine
import SwiftUI

/// Shared navigation and scroll budget for the click-open island.
struct ShadeContent: View {
    @ObservedObject var state: IslandState
    @ObservedObject var settings = AppSettings.shared
    @ObservedObject var updater = Updater.shared
    @ObservedObject var shelf: ShelfStore
    @ObservedObject var notes: QuickNotesStore
    @ObservedObject var clipboard: ClipboardHistory
    @ObservedObject var calendar: CalendarModule
    @ObservedObject var status: SystemStatus
    @ObservedObject var notificationWatcher: NotificationWatcher
    @ObservedObject private var brightness = DisplayBrightnessController.shared
    @ObservedObject private var keyboardLight = KeyboardBacklightController.shared
    @ObservedObject private var bluetooth = BluetoothControlManager.shared
    @ObservedObject private var networkVPN = NetworkAndVPNMonitor.shared
    @ObservedObject private var quickFiles = QuickFilesStore.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @Environment(\.christmasAccent) private var christmasAccent
    @State private var now = Date()
    @State private var copied: String?
    @State private var resizeHovering = false
    @State private var resizeStartSize: CGSize?
    @State private var measuredHeights: [String: CGFloat] = [:]
    @State private var showWidgets = false
    @State private var showBatteryDetails = false
    @State private var showMoreControls = false
    @State private var showBluetoothDevices = false
    @State private var showMessageComposer = false
    private let clock = Timer.publish(every: 30, on: .main, in: .common).autoconnect()

    let displayID: CGDirectDisplayID
    // A departing workspace keeps its original dimensions while the shell closes over it.
    let activeLayout: IslandLayout
    private var preview: Bool { activeLayout.mode == .expanded }

    init(state: IslandState, displayID: CGDirectDisplayID, layout: IslandLayout) {
        self.displayID = displayID
        self.activeLayout = layout
        self.state = state
        self.shelf = state.shelf
        self.notes = state.notes
        self.clipboard = state.clipboard
        self.calendar = state.calendar
        self.status = state.status
        self.notificationWatcher = state.notificationWatcher
    }

    private var availableTabs: [ShadeTab] { settings.availableTabs }

    private var minimalHeader: Bool {
        effectiveTab == .home || effectiveTab == .calendar || effectiveTab == .music ||
        effectiveTab == .terminal || effectiveTab == .agents || effectiveTab == .notifications ||
        (effectiveTab == .shelf && settings.compactDock && settings.shelfEnabled)
    }

    private var effectiveTab: ShadeTab {
        !preview && availableTabs.contains(state.shadeTab) ? state.shadeTab : .home
    }

    private var transitionAnimation: Animation {
        (reduceMotion || Motion.reduce) ? Motion.reducedQuick : Motion.quick
    }

    private func estimatedInitialHeight(for tab: ShadeTab, scrollH: CGFloat, editing: Bool) -> CGFloat {
        switch tab {
        case .terminal: return scrollH
        case .home: return editing ? min(scrollH, 240) : 120
        case .music: return min(scrollH, 184)
        case .calendar: return min(scrollH, 244)
        case .controls: return min(scrollH, 270)
        case .notifications: return min(scrollH, 228)
        case .shelf: return min(scrollH, 196)
        case .agents: return min(scrollH, 360)
        case .notes: return min(scrollH, 230)
        case .tasks: return min(scrollH, 216)
        }
    }

    var body: some View {
        let activeDisplayID = displayID
        let activeGeo = state.geometry(for: activeDisplayID)
        let activeSize = settings.sizeProfile(forDisplayID: activeDisplayID)
        let bodyW = activeLayout.bodyWidth(activeGeo)
        let isHorizontal = bodyW >= 500
        let widgets = settings.visibleWidgets
        let columns = HomeLayout.columns(width: bodyW, count: widgets.count)
        let gridVisible = effectiveTab == .home && (preview || !state.editingWidgets) && !widgets.isEmpty
        let rows = (widgets.count + columns - 1) / columns
        let gridHeight = HomeLayout.height(rows: rows) + 1
        var budget = activeLayout
        // A stock-size island can grow to fit the four defaults when a small display wraps them.
        if gridVisible && budget.customHeight == IslandLayout.defaultShadeHeight {
            budget.customHeight = max(budget.customHeight, HomeLayout.height(rows: min(4, rows)) + 1)
        }
        if effectiveTab == .notes && bodyW < 560 && budget.customHeight == IslandLayout.defaultShadeHeight {
            budget.customHeight = 364
        }
        if [.music, .agents, .terminal, .notifications].contains(effectiveTab) && budget.customHeight == IslandLayout.defaultShadeHeight {
            budget.customHeight = 384
        }
        let scrollH = budget.shadeScrollHeight(activeGeo)
        let isTallerThanDefault = activeSize.clampedHeight > IslandLayout.defaultShadeHeight + 1
        let tabKey = effectiveTab.rawValue + (state.editingWidgets ? "-edit" : "")
        let measured = measuredHeights[tabKey] ?? estimatedInitialHeight(for: effectiveTab, scrollH: scrollH, editing: state.editingWidgets)
        let fittedHeight = gridVisible ? gridHeight : max(100, measured)
        let compact = settings.compactDock
        let height = isTallerThanDefault && !minimalHeader ? scrollH : min(scrollH, fittedHeight)
        let topPadding: CGFloat = compact ? (activeGeo.floatsBelowMenu ? 14 : 0) : 5
        let effectiveReduceMotion = reduceMotion || Motion.reduce
        let heightAnim: Animation? = state.isResizingIsland
            ? nil
            : (effectiveReduceMotion ? Motion.reducedOpacity : Motion.workspaceSwitch)

        return VStack(spacing: 0) {
            if !minimalHeader { headerBar.padding(.bottom, 9) }
            ScrollView {
                Group {
                    switch effectiveTab {
                    case .home:
                        if !preview && state.editingWidgets {
                            WidgetEditor(wide: isHorizontal) {
                                withAnimation(Motion.workspaceSwitch) { state.editingWidgets = false }
                            }
                        } else if settings.visibleWidgets.isEmpty {
                            VStack(spacing: 9) {
                                Text("Choose what appears on Home").font(UI.title(13))
                                PillButton(title: "Edit widgets", symbol: "square.grid.2x2", prominent: true) {
                                    withAnimation(Motion.workspaceSwitch) { state.editingWidgets = true }
                                }
                            }.frame(maxWidth: .infinity, minHeight: 112)
                        } else {
                            HomeGrid(state: state, widgets: widgets, preview: preview, columns: columns, now: now)
                        }
                    case .music:
                        MusicWorkspace(
                            media: state.media,
                            controller: state.mediaController,
                            subtitles: state.subtitles,
                            showSubtitles: $state.musicSubtitlesOpen,
                            expandedSubtitles: $state.musicSubtitlesExpanded
                        )
                    case .terminal:
                        TerminalWorkspace(height: scrollH)
                    case .agents:
                        AgentWorkspace(feed: state.agentFeed)
                    case .tasks:
                        TasksWorkspace(store: state.tasks)
                    case .controls:
                        controlsWorkspace(isHorizontal: isHorizontal)
                    case .calendar:
                        CalendarWorkspace(module: calendar, isHorizontal: bodyW >= 510)
                    case .shelf:
                        if compact && settings.shelfEnabled {
                            FileTray(shelf: shelf, close: state.closeShade) {
                                shelfAndClipboardWorkspace(isHorizontal: false, includeShelf: false)
                                    .onAppear { quickFiles.refresh() }
                            }
                        } else {
                            shelfAndClipboardWorkspace(isHorizontal: bodyW >= 560)
                        }
                    case .notes:
                        QuickNotesWorkspace(store: notes, isHorizontal: bodyW >= 560)
                    case .notifications:
                        notificationsWorkspace(isHorizontal: isHorizontal)
                    }
                }
                .padding(.bottom, 1)
                .background(
                    GeometryReader { proxy in
                        Color.clear
                            .onAppear { recordTabHeight(proxy.size.height, for: tabKey, animation: heightAnim) }
                            .onChange(of: proxy.size.height) { recordTabHeight($0, for: tabKey, animation: heightAnim) }
                    }
                )
            }
            .scrollIndicators(.automatic)
            .id(tabKey)
            .transition(.islandContent(reduceMotion: effectiveReduceMotion))
            .frame(height: height)
            .animation(heightAnim, value: height)
            Color.clear.frame(height: compact ? 11 : 14)
        }
        .padding(.horizontal, bodyW > 650 ? 20 : 16)
        .padding(.top, topPadding)
        .overlay(alignment: .topTrailing) {
            if compact {
                ShadeWorkspaceMenu(state: state, displayID: displayID)
                    .padding(.trailing, 20)
                    .offset(y: -activeGeo.contentInset + (activeGeo.floatsBelowMenu ? 0 : 3))
            }
        }
        .frame(maxWidth: .infinity)
        .foregroundStyle(UI.primaryText)
        .overlay(alignment: .bottomTrailing) {
            if !preview && (!compact || effectiveTab.preferredWidth == nil) {
                resizeGrip
            }
        }
        .onReceive(clock) { now = $0 }
        .onAppear { refreshVisibleTab(effectiveTab) }
        .onChange(of: effectiveTab) { tab in refreshVisibleTab(tab) }
        .onChange(of: showMoreControls) { expanded in
            if expanded {
                brightness.refresh()
                keyboardLight.refresh()
                bluetooth.refresh()
                networkVPN.startLive()
            } else {
                networkVPN.stopLive()
            }
        }
        .onDisappear {
            networkVPN.stopLive()
        }
    }

    private func recordTabHeight(_ value: CGFloat, for key: String, animation: Animation?) {
        guard value > 1 else { return }
        if abs((measuredHeights[key] ?? 0) - value) > 0.5 {
            withAnimation(animation) {
                measuredHeights[key] = value
            }
        }
    }

    private func refreshVisibleTab(_ tab: ShadeTab) {
        if tab != .controls { networkVPN.stopLive() }
        switch tab {
        case .controls:
            brightness.refresh()
            keyboardLight.refresh()
            bluetooth.refresh()
            state.volume.refreshAudioDevices()
            if showMoreControls { networkVPN.startLive() }
        case .shelf: if !settings.compactDock || !settings.shelfEnabled { quickFiles.refresh() }
        case .notifications: state.refreshNotifications()
        case .home, .music, .agents, .calendar, .notes, .tasks, .terminal: break
        }
    }

    // MARK: - Compact Native Header

    private var headerBar: some View {
        HStack(spacing: 8) {
            Button { state.closeShade() } label: {
                Text(effectiveTab.title)
                    .font(.system(size: 17, weight: .semibold))
            }
            .buttonStyle(MonoPressableButtonStyle())
            .help("Collapse the island")
            Spacer()
            Text(now, format: .dateTime.hour().minute())
                .font(UI.caption(11))
                .monospacedDigit()
                .fixedSize()
                .foregroundStyle(UI.secondaryText)
            HStack(spacing: 5) {
                if let release = updater.available {
                    PillButton(
                        title: "Update",
                        symbol: "arrow.down.circle.fill",
                        prominent: true,
                        small: true,
                        help: "KramaIsland \(release.version) is available — view release notes"
                    ) {
                        state.closeShade()
                        UpdateAlertWindowController.shared.show(release: release, isPreview: false)
                    }
                }
                IconButton(
                    symbol: "magnifyingglass",
                    size: UI.headerButtonSize,
                    help: "Search (\(settings.hotkeyDescription))"
                ) {
                    state.openLauncherFromShade()
                }
                powerMenuButton
                IconButton(
                    symbol: "gearshape.fill",
                    size: UI.headerButtonSize,
                    help: "Settings"
                ) {
                    SettingsWindowController.shared.show()
                }
            }
        }
        .padding(.horizontal, 2)
    }

    @ViewBuilder private var powerActions: some View {
        Button {
            state.closeShade()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { QuickSystem.lockScreen() }
        } label: {
            Label("Lock Screen (⌃⌥L)", systemImage: "lock.fill")
        }
        Button {
            state.closeShade()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { QuickSystem.sleepMac() }
        } label: {
            Label("Sleep Mac", systemImage: "moon.zzz.fill")
        }
    }

    private var powerMenuButton: some View {
        Menu {
            powerActions
        } label: {
            Image(systemName: "power")
                .font(.system(size: 9.5, weight: .semibold))
                .foregroundStyle(Color.white.opacity(0.86))
                .frame(width: UI.headerButtonSize, height: UI.headerButtonSize)
                .contentShape(Circle())
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .frame(width: UI.headerButtonSize, height: UI.headerButtonSize)
        .background(UI.glassControlGradient(hovering: false, theme: settings.islandTheme), in: Circle())
        .overlay(Circle().strokeBorder(UI.controlEdge(theme: settings.islandTheme), lineWidth: 0.65))
        .help("Power: Lock Screen or Sleep Mac")
        .accessibilityLabel("Power options")
    }

    // MARK: - Tab 1: Horizontal Controls (2 Balanced Monochrome Columns)

    @ViewBuilder
    private func controlsWorkspace(isHorizontal: Bool) -> some View {
        if isHorizontal {
            HStack(alignment: .top, spacing: UI.columnGap) {
                leftControlColumn
                    .frame(maxWidth: .infinity)
                rightControlColumn
                    .frame(maxWidth: .infinity)
            }
        } else {
            VStack(spacing: UI.stack) {
                leftControlColumn
                rightControlColumn
            }
        }
    }

    private var leftControlColumn: some View {
        VStack(spacing: UI.stack) {
            if settings.quickTogglesEnabled {
                QuickControlsSurface(
                    state: state,
                    status: status,
                    bluetooth: bluetooth,
                    networkVPN: networkVPN,
                    volume: state.volume,
                    showMoreControls: $showMoreControls,
                    showBluetoothDevices: $showBluetoothDevices,
                    transitionAnimation: transitionAnimation
                )
            }
            if state.showMirror {
                CameraMirrorView()
                    .frame(height: 148)
                    .clipShape(RoundedRectangle(cornerRadius: UI.cardRadius, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: UI.cardRadius, style: .continuous)
                            .strokeBorder(UI.cardEdge, lineWidth: 0.85)
                    )
                    .transition(.opacity)
            }
            if settings.batteryAlertsEnabled, status.battery.hasInternalBattery {
                shadeBatteryCard
            }
        }
    }

    private var rightControlColumn: some View {
        VStack(spacing: UI.stack) {
            if brightness.isSupported || keyboardLight.isSupported {
                BrightnessSurface(brightness: brightness, keyboard: keyboardLight)
            }
            if let media = state.media {
                ShadeMediaCard(media: media, controller: state.mediaController)
                    .transition(.opacity)
            } else if settings.volumeHUDEnabled {
                ShadeVolumeCard(volume: state.volume)
            }
            if settings.timerEnabled && state.timer.isActive {
                TimerCard(engine: state.timer)
            }
            if settings.weatherEnabled || settings.timerEnabled || settings.calendarEnabled {
                VStack(spacing: 8) {
                    ExpandableDisclosureRow(symbol: "square.grid.2x2", title: "Widgets",
                                            isExpanded: showWidgets, help: "Timer, calendar and weather") {
                        withAnimation(transitionAnimation) { showWidgets.toggle() }
                    }
                    if showWidgets {
                        if settings.timerEnabled && !state.timer.isActive { TimerCard(engine: state.timer) }
                        if settings.calendarEnabled, calendar.next != nil || calendar.canAsk { CalendarRow(calendar: calendar) }
                        if settings.weatherEnabled {
                            WeatherCard(module: state.weather, now: now, style: .controls).islandCard()
                        }
                    }
                }
            }
        }
    }

    // MARK: - Tab 2: Shelf & Productivity Hub

    @ViewBuilder
    private func shelfAndClipboardWorkspace(isHorizontal: Bool, includeShelf: Bool = true) -> some View {
        let showShelf = includeShelf && (settings.airDropEnabled || settings.shelfEnabled)
        let showClips = settings.clipboardEnabled

        if isHorizontal {
            HStack(alignment: .top, spacing: UI.columnGap) {
                VStack(spacing: UI.stack) {
                    if showShelf {
                        ShelfStrip(shelf: shelf) { state.closeShade() }
                    }
                    QuickFilesCard(store: quickFiles, shelf: shelf) { state.closeShade() }
                }
                .frame(maxWidth: .infinity)

                VStack(spacing: UI.stack) {
                    QuickAppsLauncherStrip(state: state)
                    if showClips {
                        clipboardSection
                    }
                }
                .frame(maxWidth: .infinity)
            }
        } else {
            VStack(spacing: UI.stack) {
                QuickAppsLauncherStrip(state: state)
                if showShelf {
                    ShelfStrip(shelf: shelf) { state.closeShade() }
                }
                QuickFilesCard(store: quickFiles, shelf: shelf) { state.closeShade() }
                if showClips {
                    clipboardSection
                }
            }
        }
    }

    // MARK: - Tab 3: Notifications Inbox

    @ViewBuilder
    private func notificationsWorkspace(isHorizontal: Bool) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            inboxHeader(compact: !isHorizontal)

            if showMessageComposer {
                MessageComposer()
                    .transition(.opacity)
            }

            if state.hasNotifications {
                NotificationHubSection(state: state, isCompact: !isHorizontal)
            } else {
                notificationsEmptyCard
            }
        }
        .animation(UI.smoothTransition, value: showMessageComposer)
    }

    private func inboxHeader(compact: Bool) -> some View {
        HStack(spacing: 8) {
            Text("Inbox")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(UI.primaryText)

            if state.unreadCount > 0 {
                Text("\(state.unreadCount)")
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(UI.primaryText.opacity(0.92))
                    .padding(.horizontal, 6.5)
                    .frame(height: 18)
                    .background(UI.glassControlGradient(hovering: false), in: Capsule())
                    .overlay(Capsule().strokeBorder(UI.controlEdge, lineWidth: 0.6))
            }

            Spacer(minLength: 4)

            HStack(spacing: 5) {
                IconButton(
                    symbol: "square.and.pencil",
                    size: 22,
                    active: showMessageComposer,
                    help: showMessageComposer ? "Hide quick message composer" : "New quick message"
                ) {
                    Feedback.tap()
                    withAnimation(UI.smoothTransition) { showMessageComposer.toggle() }
                }
                IconButton(
                    symbol: "arrow.clockwise",
                    size: 22,
                    help: "Check macOS Notification Center for new alerts"
                ) {
                    Feedback.tap()
                    state.refreshNotifications(resetDismissed: false)
                }
                IconButton(
                    symbol: "gearshape",
                    size: 22,
                    help: "Notification settings"
                ) {
                    SettingsWindowController.shared.show(tab: "notifications")
                }
                if state.hasNotifications {
                    PillButton(
                        title: compact ? "Clear" : "Clear All",
                        small: true,
                        help: "Clear all notifications from Inbox"
                    ) {
                        state.clearAll()
                    }
                }
            }
        }
        .padding(.horizontal, 2)
        .padding(.top, 2)
    }

    // MARK: - Battery Status Surface (Monochrome + Minimal Semantic Critical/Charging)

    private var shadeBatteryCard: some View {
        let info = status.battery
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 9) {
                BatteryGauge(percent: info.percent, state: info.powerState, tint: info.gaugeTint(), width: 31)
                Text(info.powerState.rawValue)
                    .font(UI.controlLabel)
                    .lineLimit(1)

                Spacer(minLength: 3)

                Text("\(info.percent)%")
                    .font(UI.numeral(13))
                    .monospacedDigit()

                IconButton(
                    symbol: showBatteryDetails ? "chevron.up" : "chevron.down",
                    size: UI.compactButtonSize,
                    help: showBatteryDetails ? "Hide battery details" : "Show detailed battery health & power actions"
                ) {
                    Feedback.tap()
                    withAnimation(transitionAnimation) { showBatteryDetails.toggle() }
                }
            }

            if showBatteryDetails {
                VStack(alignment: .leading, spacing: 7) {
                    HairlineDivider()
                    if !info.detailText.isEmpty {
                        Text(info.detailText).font(UI.metaFont).foregroundStyle(UI.secondaryText)
                    }
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], alignment: .leading, spacing: 6) {
                        if let capacity = info.maxCapacityPercent {
                            batteryDetail(label: "Maximum capacity", value: "\(capacity)%")
                        }
                        if let cycles = info.cycleCount {
                            batteryDetail(label: "Cycle count", value: "\(cycles)")
                        }
                        batteryDetail(label: "Condition", value: info.condition)
                        batteryDetail(label: "Power source", value: info.onAC ? "Power adapter" : "Battery")
                        batteryDetail(label: "Low Power Mode", value: info.isLowPowerMode ? "On" : "Off")
                    }
                    HStack(spacing: 5) {
                        PillButton(title: "Lock", symbol: "lock.fill", small: true, help: "Lock MacBook screen") {
                            state.closeShade()
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { QuickSystem.lockScreen() }
                        }
                        PillButton(title: "Sleep", symbol: "moon.zzz.fill", small: true, help: "Put MacBook to sleep") {
                            state.closeShade()
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { QuickSystem.sleepMac() }
                        }
                        Spacer(minLength: 4)
                        PillButton(title: "Settings", symbol: "gearshape", small: true, help: "Open macOS Battery Settings") {
                            PrivacyPane.open(PrivacyPane.battery)
                        }
                    }
                }
                .padding(.top, 1)
                .transition(.opacity)
            }
        }
        .islandCard(padding: UI.cardPadding)
    }

    private func batteryDetail(label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(UI.metaFont).foregroundStyle(UI.secondaryText)
            Text(value).font(UI.controlLabel)
        }
    }

    /// Subtle bottom-right drag grip for direct horizontal & vertical resizing of the Dynamic Island.
    private var resizeGrip: some View {
        ZStack {
            Path { p in
                p.move(to: CGPoint(x: 10, y: 4))
                p.addLine(to: CGPoint(x: 4, y: 10))
                p.move(to: CGPoint(x: 10, y: 7.5))
                p.addLine(to: CGPoint(x: 7.5, y: 10))
            }
            .stroke(
                Color.white.opacity(resizeHovering || resizeStartSize != nil ? 0.55 : (settings.compactDock ? 0 : 0.14)),
                style: StrokeStyle(lineWidth: 1.2, lineCap: .round)
            )
            .frame(width: 12, height: 12)
        }
        .frame(width: 18, height: 18)
        .contentShape(Rectangle())
        .padding(.trailing, 5)
        .padding(.bottom, 5)
        .onHover { resizeHovering = $0 }
        .gesture(
            DragGesture(minimumDistance: 1, coordinateSpace: .global)
                .onChanged { value in
                    guard let screen = NSScreen.screens.first(where: { $0.displayID == state.activeDisplayID }) else { return }
                    let targetKey = NSScreen.screens.count > 1 ? screen.localizedName : AppSettings.allDisplaysSizeKey
                    if resizeStartSize == nil {
                        let current = settings.sizeProfile(forSelection: targetKey)
                        resizeStartSize = CGSize(width: current.clampedWidth, height: current.clampedHeight)
                        state.isResizingIsland = true
                    }
                    guard let start = resizeStartSize else { return }
                    let nextW = min(max(start.width + value.translation.width * 2, 360), IslandLayout.defaultShadeWidth)
                    let nextH = min(max(start.height + value.translation.height, 220), 860)
                    var updated = settings.sizeProfile(forSelection: targetKey)
                    updated.width = Double((nextW / 2).rounded() * 2)
                    updated.height = Double((nextH / 2).rounded() * 2)
                    settings.setSizeProfile(updated, forSelection: targetKey)
                }
                .onEnded { _ in
                    resizeStartSize = nil
                    state.isResizingIsland = false
                }
        )
        .animation(UI.smoothTransition, value: resizeHovering)
        .help("Drag to resize Control Center horizontally & vertically")
    }

    private var clipboardSection: some View {
        let items = state.showAllClipboard ? clipboard.items : Array(clipboard.items.prefix(5))
        return VStack(alignment: .leading, spacing: 0) {
            Eyebrow(
                symbol: "doc.on.clipboard.fill",
                "Clipboard",
                count: clipboard.items.isEmpty ? nil : clipboard.items.count
            ) {
                if settings.clearClipboardOnShutdown {
                    CompactStatusPill(symbol: "power", text: "Session")
                        .help("Clears automatically when your Mac shuts down or restarts")
                }
                if clipboard.items.count > 5 {
                    PillButton(title: state.showAllClipboard ? "Less" : "More", small: true, help: state.showAllClipboard ? "Show fewer clipboard items" : "Show all \(clipboard.items.count) clipboard items") {
                        withAnimation(transitionAnimation) { state.showAllClipboard.toggle() }
                    }
                }
                if !clipboard.items.isEmpty {
                    IconButton(symbol: "xmark", size: UI.compactButtonSize, help: "Clear clipboard history") {
                        clipboard.clear()
                    }
                }
            }
            .padding(.bottom, items.isEmpty ? 6 : 7)

            if items.isEmpty {
                HStack(spacing: 7) {
                    Image(systemName: "doc.on.doc")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(UI.tertiaryText)
                    Text(settings.clearClipboardOnShutdown
                         ? "Nothing copied yet — session history clears on shutdown."
                         : "Copy text anywhere to collect it here.")
                        .font(UI.body(10.5))
                        .foregroundStyle(UI.secondaryText)
                }
                .padding(.vertical, 3)
            } else {
                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                    if index > 0 { HairlineDivider() }
                    ClipboardItemRow(
                        item: item,
                        isCopied: copied == item.text,
                        onCopy: {
                            clipboard.copy(item)
                            withAnimation(transitionAnimation) { copied = item.text }
                            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                                withAnimation(transitionAnimation) { if copied == item.text { copied = nil } }
                            }
                        },
                        onRemove: { clipboard.remove(item) }
                    )
                }
            }
        }
        .islandCard(padding: UI.cardPadding)
    }

    private var notificationsEmptyCard: some View {
        let engine = notificationWatcher.engineStatus
        let symbol: String = {
            switch engine {
            case .needsPermission: return "bell.badge.slash.fill"
            case .liveOnly: return "bell.badge.fill"
            case .fullAndLive, .fullOnly: return "tray.fill"
            }
        }()
        let title: String = {
            switch engine {
            case .needsPermission: return "Enable Notification Sync"
            case .liveOnly: return "Listening for Live Alerts"
            case .fullAndLive, .fullOnly: return "All Caught Up"
            }
        }()
        let subtitle: String = {
            switch engine {
            case .needsPermission: return "Allow notification access in Settings to mirror macOS and iPhone alerts here."
            case .liveOnly: return "Live banners appear automatically. Enable History in Settings for past notifications."
            case .fullAndLive, .fullOnly:
                return state.notificationsClearedBefore > 0
                    ? "Earlier alerts were cleared. New notifications will appear here automatically."
                    : "Synced with macOS Notification Center. New alerts will appear here automatically."
            }
        }()

        return VStack(spacing: 10) {
            IconBadge(
                symbol: symbol,
                tint: engine == .needsPermission ? UI.semanticWarning : UI.secondaryText,
                size: 36
            )

            VStack(spacing: 3) {
                Text(title)
                    .font(UI.title(13))
                    .foregroundStyle(UI.primaryText)
                Text(subtitle)
                    .font(UI.body(11))
                    .foregroundStyle(UI.secondaryText)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: 320)
            }

            HStack(spacing: 7) {
                if engine == .needsPermission || engine == .liveOnly {
                    PillButton(
                        title: engine == .needsPermission ? "Enable in Settings" : "Notification Settings",
                        symbol: "bell.badge",
                        prominent: engine == .needsPermission,
                        small: true
                    ) {
                        SettingsWindowController.shared.show(tab: "notifications")
                    }
                } else if state.notificationsClearedBefore > 0 || !state.dismissed.isEmpty {
                    PillButton(
                        title: "Restore Recent",
                        symbol: "arrow.uturn.backward",
                        small: true,
                        help: "Restore recent notifications from macOS Notification Center"
                    ) {
                        Feedback.tap()
                        state.refreshNotifications(resetDismissed: true)
                    }
                }
            }
            .padding(.top, 2)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 22)
        .padding(.horizontal, 16)
        .islandCard(padding: 0)
    }
}

// MARK: - Shared Quick Controls Surface + Expandable More Controls

/// Unified monochrome Quick Controls container holding the 6 primary macOS toggles in a crisp 2×3
/// grid (Dark Mode, Wi-Fi, Keep Awake, Quiet, Mirror, Focus) plus an expandable `More Controls`
/// section housing secondary hardware & system utilities (Bluetooth & Connected Devices, Mic Mute,
/// Screenshot/Record/AirDrop/Displays tools, and live Network/VPN).
private struct QuickControlsSurface: View {
    @ObservedObject var state: IslandState
    @ObservedObject var status: SystemStatus
    @ObservedObject var bluetooth: BluetoothControlManager
    @ObservedObject var networkVPN: NetworkAndVPNMonitor
    @ObservedObject var volume: VolumeController
    @Binding var showMoreControls: Bool
    @Binding var showBluetoothDevices: Bool
    let transitionAnimation: Animation

    @ObservedObject private var caffeine = Caffeine.shared
    @ObservedObject private var security = SecurityShieldEngine.shared
    @State private var dark = QuickSystem.isDarkMode
    @State private var wifi: Bool?
    @State private var isMirroringDisplay = QuickSystem.isScreenMirroringActive

    private static let twoColumns = Array(repeating: GridItem(.flexible(), spacing: UI.gridGap), count: 2)

    private var secondarySummary: String? {
        let alerts = security.unacknowledgedThreatCount
        if alerts > 0 { return "\(alerts) \(alerts == 1 ? "alert" : "alerts")" }
        return volume.isMicMuted ? "Mic muted" : nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            LazyVGrid(columns: Self.twoColumns, spacing: UI.gridGap) {
                ControlModule(
                    symbol: dark ? "moon.stars.fill" : "sun.max.fill",
                    title: "Dark Mode",
                    status: dark ? "On" : "Off",
                    on: dark,
                    help: "Toggle macOS Dark Mode"
                ) {
                    dark.toggle()
                    QuickSystem.toggleDarkMode()
                }

                ControlModule(
                    symbol: wifi == false ? "wifi.slash" : "wifi",
                    title: "Wi-Fi",
                    status: wifi == true ? "On" : (wifi == false ? "Off" : "…"),
                    on: wifi ?? false,
                    disabled: wifi == nil,
                    help: "Toggle Wi-Fi power"
                ) {
                    guard let current = wifi else { return }
                    wifi = !current
                    DispatchQueue.global(qos: .userInitiated).async { QuickSystem.setWifi(!current) }
                }

                ControlModule(
                    symbol: "cup.and.saucer.fill",
                    title: "Awake",
                    status: caffeine.isOn ? "On" : "Off",
                    on: caffeine.isOn,
                    help: "Prevent Mac display from sleeping"
                ) {
                    caffeine.toggle()
                }

                ControlModule(
                    symbol: state.isQuiet ? "bell.slash.fill" : "bell.fill",
                    title: "Quiet",
                    status: state.isQuiet ? "On" : "Off",
                    on: state.isQuiet,
                    help: state.quietReason ?? "Quiet Mode: suppress notch pop-ups"
                ) {
                    if state.isQuiet, !state.settings.quietManualOn {
                        SettingsWindowController.shared.show(tab: "visibility")
                    } else {
                        state.toggleQuiet()
                    }
                }
            }

            HairlineDivider()

            ExpandableDisclosureRow(
                symbol: "ellipsis.circle",
                title: "More Controls",
                summary: secondarySummary,
                isExpanded: showMoreControls,
                help: showMoreControls ? "Hide secondary system controls" : "Show Bluetooth, Microphone, Capture, AirDrop & Network"
            ) {
                withAnimation(transitionAnimation) { showMoreControls.toggle() }
            }

            if showMoreControls {
                secondaryControlsBody
                    .transition(.opacity)
            }
        }
        .islandCard(padding: UI.cardPadding)
        .onAppear {
            dark = QuickSystem.isDarkMode
            isMirroringDisplay = QuickSystem.isScreenMirroringActive
            DispatchQueue.global(qos: .utility).async {
                let on = QuickSystem.wifiIsOn()
                DispatchQueue.main.async { wifi = on }
            }
        }
    }

    // MARK: - Secondary Controls (Inside Shared Surface — Zero Redundant Cards)

    private var secondaryControlsBody: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: UI.gridGap) {
                ControlModule(
                    symbol: "camera.fill",
                    title: "Mirror",
                    status: state.showMirror ? "On" : "Off",
                    on: state.showMirror,
                    help: "Toggle inline live camera mirror preview"
                ) {
                    withAnimation(transitionAnimation) { state.showMirror.toggle() }
                }

                ControlModule(
                    symbol: "moon.fill",
                    title: "Focus",
                    status: status.focusName ?? "Off",
                    on: status.focusName != nil,
                    help: status.focusName.map { "\($0) is active · Manage Focus" } ?? "Open macOS Focus settings"
                ) {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.Focus-Settings.extension") {
                        NSWorkspace.shared.open(url)
                    }
                }
            }

            // Row 1: Bluetooth (power + device drawer chevron) & Hardware Microphone Mute
            HStack(spacing: UI.gridGap) {
                bluetoothInlineTile
                ControlModule(
                    symbol: volume.isMicMuted ? "mic.slash.fill" : "mic.fill",
                    title: "Mic",
                    status: volume.isMicMuteSupported
                        ? (volume.isMicMuted ? "Muted" : "Live")
                        : "N/A",
                    on: volume.isMicMuted,
                    semanticTint: volume.isMicMuted ? UI.semanticCritical : nil,
                    disabled: !volume.isMicMuteSupported,
                    help: volume.isMicMuteSupported
                        ? "Toggle mute for \(volume.inputDeviceName)"
                        : "Microphone mute not supported by current input device"
                ) {
                    volume.toggleMicMute()
                }
            }

            if showBluetoothDevices {
                bluetoothDevicesList
                    .transition(.opacity)
            }

            // Row 2: Quick System Utilities (Capture, Record, AirDrop, Screen/Displays)
            HStack(spacing: 4) {
                secondaryActionButton(
                    symbol: "camera.viewfinder",
                    label: "Capture",
                    active: false,
                    help: "Interactive area screenshot (saves to Desktop)"
                ) {
                    state.closeShade()
                    QuickSystem.captureInteractiveScreenshot()
                }
                secondaryActionButton(
                    symbol: "record.circle",
                    label: "Record",
                    active: false,
                    help: "Open macOS Screen Recording toolbar"
                ) {
                    state.closeShade()
                    QuickSystem.openScreenRecordingToolbar()
                }
                secondaryActionButton(
                    symbol: "dot.radiowaves.left.and.right",
                    label: "AirDrop",
                    active: false,
                    help: "Send files via AirDrop"
                ) {
                    state.closeShade()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                        AirDropManager.shared.pickAndSendFiles()
                    }
                }
                secondaryActionButton(
                    symbol: "airplayvideo",
                    label: "Screen",
                    active: isMirroringDisplay,
                    help: "Screen Mirroring & Displays Settings"
                ) {
                    QuickSystem.openScreenMirroringSettings()
                }
            }

            // Row 4: Live Network Speed & VPN Status (polls only while expanded)
            HStack(spacing: 8) {
                HStack(spacing: 3.5) {
                    Image(systemName: "arrow.down")
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundStyle(UI.secondaryText)
                    Text(networkVPN.downloadLabel)
                        .font(.system(size: 10, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(UI.primaryText.opacity(0.88))
                }
                .help("Live network download rate")

                HStack(spacing: 3.5) {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundStyle(UI.secondaryText)
                    Text(networkVPN.uploadLabel)
                        .font(.system(size: 10, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(UI.primaryText.opacity(0.88))
                }
                .help("Live network upload rate")

                Spacer(minLength: 4)

                Button {
                    Feedback.tap()
                    QuickSystem.openVPNSettings()
                } label: {
                    CompactStatusPill(
                        symbol: "lock.shield.fill",
                        text: networkVPN.vpnConnected ? (networkVPN.vpnServiceName ?? "VPN On") : "VPN Off",
                        dotColor: networkVPN.vpnConnected ? UI.semanticPositive : UI.tertiaryText,
                        emphasized: networkVPN.vpnConnected
                    )
                }
                .buttonStyle(MonoPressableButtonStyle())
                .help("Open macOS VPN & Network Settings")
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5.5)
            .background(UI.glassTileGradient(active: false, hovering: false), in: RoundedRectangle(cornerRadius: UI.pillRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: UI.pillRadius, style: .continuous)
                    .strokeBorder(UI.tileEdge, lineWidth: 0.65)
            )

            // Row 5: On-Device Security Guard (File Threat Scanner + Mac Intrusion Check)
            securityGuardRow
        }
        .padding(.top, 1)
    }

    private var securityGuardRow: some View {
        let threatCount = security.unacknowledgedThreatCount
        let statusColor: Color = threatCount > 0 ? security.highestActiveSeverity.tint : UI.semanticPositive
        let statusText: String = {
            if security.isScanning { return "Scanning…" }
            if threatCount > 0 { return "\(threatCount) Alert\(threatCount == 1 ? "" : "s")" }
            guard AppSettings.shared.securityGuardEnabled else { return "Shield Off" }
            switch SecurityProtectionLevel.current {
            case .veryHigh: return "Shield Max"
            case .high: return "Shield High"
            case .standard: return "Shield On"
            }
        }()

        return HStack(spacing: 5) {
            Button {
                Feedback.tap()
                state.closeShade()
                SettingsWindowController.shared.show(tab: "security")
            } label: {
                HStack(spacing: 4.5) {
                    Circle()
                        .fill(AppSettings.shared.securityGuardEnabled ? statusColor : UI.tertiaryText)
                        .frame(width: 5.5, height: 5.5)
                    Text(statusText)
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(threatCount > 0 ? statusColor : UI.primaryText.opacity(0.88))
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }
            }
            .buttonStyle(MonoPressableButtonStyle())
            .help("Open Security Guard dashboard (file scanner & intrusion monitor)")

            Spacer(minLength: 4)

            Button {
                Feedback.tap()
                state.closeShade()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                    SecurityShieldEngine.shared.pickAndScanFile()
                }
            } label: {
                HStack(spacing: 3) {
                    Image(systemName: "doc.badge.gearshape")
                        .font(.system(size: 8.5, weight: .semibold))
                    Text("Scan File")
                        .font(.system(size: 9, weight: .medium))
                        .lineLimit(1)
                        .fixedSize()
                }
                .foregroundStyle(UI.primaryText.opacity(0.92))
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(UI.glassControlGradient(hovering: false), in: Capsule())
                .overlay(Capsule().strokeBorder(UI.controlEdge, lineWidth: 0.6))
            }
            .buttonStyle(MonoPressableButtonStyle())
            .help("Scan any file, app, DMG, or script for malware & spoofing")

            Button {
                Feedback.tap()
                state.closeShade()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                    SecurityShieldEngine.shared.runFullMacSecurityCheck(showResultInIsland: true)
                }
            } label: {
                HStack(spacing: 3) {
                    Image(systemName: "checkmark.shield")
                        .font(.system(size: 8.5, weight: .semibold))
                    Text("Audit")
                        .font(.system(size: 9, weight: .medium))
                        .lineLimit(1)
                        .fixedSize()
                }
                .foregroundStyle(UI.primaryText.opacity(0.92))
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(UI.glassControlGradient(hovering: false), in: Capsule())
                .overlay(Capsule().strokeBorder(UI.controlEdge, lineWidth: 0.6))
            }
            .buttonStyle(MonoPressableButtonStyle())
            .help("Run Mac security check (intrusions, LaunchAgents, Firewall & hidden files)")
        }
        .padding(.horizontal, 7.5)
        .padding(.vertical, 5)
        .background(UI.glassTileGradient(active: false, hovering: false), in: RoundedRectangle(cornerRadius: UI.pillRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: UI.pillRadius, style: .continuous)
                .strokeBorder(
                    threatCount > 0
                        ? LinearGradient(colors: [statusColor.opacity(0.45), statusColor.opacity(0.14)], startPoint: .top, endPoint: .bottom)
                        : UI.tileEdge,
                    lineWidth: 0.65
                )
        )
    }

    private var bluetoothInlineTile: some View {
        let on = bluetooth.isPoweredOn
        return HStack(spacing: 0) {
            Button {
                Feedback.tap()
                bluetooth.togglePower()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: on ? "dot.radiowaves.left.and.right" : "bolt.horizontal.circle")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(on ? UI.onActiveSurface : Color.white.opacity(0.78))
                        .frame(width: 20, height: 20)
                        .background(on ? UI.activeSurface : UI.controlFill, in: Circle())
                    Text("Bluetooth")
                        .font(UI.controlLabel)
                        .foregroundStyle(on ? UI.primaryText : Color.white.opacity(0.80))
                        .lineLimit(1)
                        .minimumScaleFactor(0.86)
                        .layoutPriority(1)
                    if bluetooth.connectedCount > 0 {
                        Text("\(bluetooth.connectedCount)")
                            .font(UI.controlSubLabel)
                            .monospacedDigit()
                            .foregroundStyle(UI.secondaryText)
                            .fixedSize()
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(MonoPressableButtonStyle())
            .help("Toggle Bluetooth power (\(bluetooth.statusText))")

            Button {
                Feedback.tap()
                bluetooth.refresh()
                withAnimation(transitionAnimation) { showBluetoothDevices.toggle() }
            } label: {
                Image(systemName: showBluetoothDevices ? "chevron.up" : "chevron.down")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(showBluetoothDevices ? UI.primaryText : UI.secondaryText)
                    .frame(width: 18, height: 26)
                    .contentShape(Rectangle())
            }
            .buttonStyle(MonoPressableButtonStyle())
            .help("Show paired & connected Bluetooth devices")
            .accessibilityLabel("Show Bluetooth devices")
        }
        .padding(.leading, 6.5)
        .padding(.trailing, 2)
        .frame(maxWidth: .infinity)
        .frame(height: UI.toggleHeight)
        .background(UI.glassTileGradient(active: on, hovering: false), in: RoundedRectangle(cornerRadius: UI.tileRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: UI.tileRadius, style: .continuous)
                .strokeBorder(on ? UI.tileActiveEdge : UI.tileEdge, lineWidth: 0.65)
        )
    }

    private var bluetoothDevicesList: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 5) {
                Text("PAIRED DEVICES")
                    .font(.system(size: 8.5, weight: .semibold))
                    .tracking(0.6)
                    .foregroundStyle(UI.tertiaryText)
                Spacer()
                IconButton(symbol: "arrow.clockwise", size: 18, help: "Refresh Bluetooth devices") {
                    bluetooth.refresh()
                }
                IconButton(symbol: "gearshape", size: 18, help: "Open Bluetooth Settings") {
                    PrivacyPane.open(PrivacyPane.bluetooth)
                }
            }

            if !bluetooth.isPoweredOn {
                Text("Bluetooth is turned off.")
                    .font(UI.body(10.5))
                    .foregroundStyle(UI.secondaryText)
            } else if bluetooth.devices.isEmpty {
                Text("No paired Bluetooth devices found.")
                    .font(UI.body(10.5))
                    .foregroundStyle(UI.secondaryText)
            } else {
                ForEach(bluetooth.devices.prefix(5)) { dev in
                    BluetoothDeviceRowView(
                        device: dev,
                        isBusy: bluetooth.busyDeviceID == dev.id
                    ) {
                        bluetooth.toggleConnection(for: dev)
                    }
                }
            }
        }
        .padding(8)
        .background(UI.insetSurfaceFill, in: RoundedRectangle(cornerRadius: UI.tileRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: UI.tileRadius, style: .continuous)
                .strokeBorder(UI.insetSurfaceEdge, lineWidth: 0.65)
        )
    }

    private func secondaryActionButton(
        symbol: String,
        label: String,
        active: Bool,
        help: String,
        action: @escaping () -> Void
    ) -> some View {
        SecondaryToolButton(symbol: symbol, label: label, active: active, help: help, action: action)
    }
}

private struct BluetoothDeviceRowView: View {
    let device: BluetoothDeviceItem
    let isBusy: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                Image(systemName: device.symbol)
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(device.isConnected ? UI.primaryText : UI.secondaryText)
                    .frame(width: 16)
                Text(device.name)
                    .font(.system(size: 10.5, weight: device.isConnected ? .semibold : .regular))
                    .foregroundStyle(device.isConnected || hovering ? UI.primaryText : Color.white.opacity(0.76))
                    .lineLimit(1)
                Spacer(minLength: 4)
                if isBusy {
                    ProgressView()
                        .controlSize(.mini)
                        .scaleEffect(0.72)
                } else {
                    Text(device.isConnected ? "Connected" : "Connect")
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(device.isConnected ? UI.primaryText : (hovering ? UI.secondaryText : UI.tertiaryText))
                }
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 5)
            .background(
                device.isConnected
                    ? (hovering ? UI.tileActiveHoverFill : UI.tileActiveFill)
                    : (hovering ? UI.tileHoverFill : Color.white.opacity(0.03)),
                in: RoundedRectangle(cornerRadius: 7, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(device.isConnected ? UI.tileActiveStroke : Color.clear, lineWidth: 0.6)
            )
            .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
        .buttonStyle(MonoPressableButtonStyle())
        .disabled(isBusy)
        .onHover { hovering = $0 }
        .animation(UI.smoothTransition, value: hovering)
        .help(device.isConnected ? "Disconnect \(device.name)" : "Connect \(device.name)")
    }
}

private struct SecondaryToolButton: View {
    let symbol: String
    let label: String
    let active: Bool
    let help: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button {
            Feedback.tap()
            action()
        } label: {
            HStack(spacing: 3) {
                Image(systemName: symbol)
                    .font(.system(size: 9, weight: .semibold))
                Text(label)
                    .font(.system(size: 9, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            .foregroundStyle(active ? UI.onActiveSurface : (hovering ? UI.primaryText : Color.white.opacity(0.86)))
            .padding(.horizontal, 3)
            .frame(maxWidth: .infinity)
            .frame(height: UI.presetHeight)
            .background {
                let shape = RoundedRectangle(cornerRadius: UI.pillRadius, style: .continuous)
                if active {
                    shape.fill(hovering ? AnyShapeStyle(UI.activeSurfaceHover) : AnyShapeStyle(UI.activeSurfaceGradient))
                } else {
                    shape.fill(UI.glassTileGradient(active: false, hovering: hovering))
                }
            }
            .overlay(
                RoundedRectangle(cornerRadius: UI.pillRadius, style: .continuous)
                    .strokeBorder(active ? UI.tileActiveEdge : (hovering ? UI.tileHoverEdge : UI.tileEdge), lineWidth: 0.65)
            )
            .contentShape(RoundedRectangle(cornerRadius: UI.pillRadius, style: .continuous))
        }
        .buttonStyle(MonoPressableButtonStyle())
        .onHover { hovering = $0 }
        .animation(UI.smoothTransition, value: hovering)
        .help(help)
        .accessibilityLabel(help)
    }
}

// MARK: - Display & Keyboard Backlight Surface (Right Column)

private struct BrightnessSurface: View {
    @ObservedObject var brightness: DisplayBrightnessController
    @ObservedObject var keyboard: KeyboardBacklightController

    var body: some View {
        VStack(spacing: 6) {
            if brightness.isSupported {
                MonoSliderRow(
                    lowSymbol: "sun.min.fill",
                    highSymbol: "sun.max.fill",
                    title: "Display",
                    value: brightness.brightness
                ) { brightness.setBrightness($0) }
            }
            if brightness.isSupported && keyboard.isSupported {
                HairlineDivider()
            }
            if keyboard.isSupported {
                MonoSliderRow(
                    lowSymbol: "light.min",
                    highSymbol: "light.max",
                    title: "Keyboard",
                    value: keyboard.brightness
                ) { keyboard.setBrightness($0) }
            }
        }
        .islandCard(padding: UI.cardPadding)
    }
}

// MARK: - Clipboard Item Row

private struct ClipboardItemRow: View {
    let item: ClipboardHistory.Item
    let isCopied: Bool
    let onCopy: () -> Void
    let onRemove: () -> Void
    @State private var hovering = false

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            if let icon = item.sourceIcon {
                Image(nsImage: icon)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 17, height: 17)
            } else {
                Image(systemName: item.text.hasPrefix("http") ? "link" : "doc.text")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(UI.secondaryText)
                    .frame(width: 17, height: 17)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(item.text.replacingOccurrences(of: "\n", with: " "))
                    .font(UI.body(11))
                    .foregroundStyle(UI.primaryText.opacity(0.92))
                    .lineLimit(1)
                if let app = item.sourceAppName {
                    Text("\(app) · \(NotificationBannerView.relative(item.date))")
                        .font(UI.metaFont)
                        .foregroundStyle(UI.tertiaryText)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if isCopied {
                Label("Copied", systemImage: "checkmark")
                    .font(UI.caption())
                    .foregroundStyle(UI.semanticPositive)
                    .transition(.opacity)
            } else if hovering {
                IconButton(symbol: "xmark", size: 18, help: "Remove entry", action: onRemove)
            } else if item.sourceAppName == nil {
                Text(NotificationBannerView.relative(item.date))
                    .font(UI.metaFont)
                    .foregroundStyle(UI.tertiaryText)
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 5.5)
        .background(
            hovering ? UI.tileFill : Color.clear,
            in: RoundedRectangle(cornerRadius: UI.pillRadius, style: .continuous)
        )
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture(perform: onCopy)
        .animation(UI.smoothTransition, value: hovering)
        .help("Click to copy")
    }
}

// MARK: - Quick App Launcher Strip (Shelf Tab)

private struct QuickAppsLauncherStrip: View {
    @ObservedObject var state: IslandState

    private static let fallbackNames = [
        "Safari", "Google Chrome", "Arc", "Terminal", "Visual Studio Code",
        "Notes", "Messages", "Mail", "Spotify", "System Settings", "Finder",
    ]

    private var featuredApps: [AppEntry] {
        let byPath = Dictionary(uniqueKeysWithValues: state.apps.map { ($0.url.path, $0) })
        var picked: [AppEntry] = []
        var seen = Set<String>()

        func appendIfNew(_ app: AppEntry) {
            guard picked.count < 4, !seen.contains(app.url.path) else { return }
            seen.insert(app.url.path)
            picked.append(app)
        }

        let recents = UserDefaults.standard.stringArray(forKey: "recentLaunches") ?? []
        for path in recents {
            if let app = byPath[path] { appendIfNew(app) }
        }
        let selfBundle = Bundle.main.bundleIdentifier
        for running in NSWorkspace.shared.runningApplications
            where running.activationPolicy == .regular && running.bundleIdentifier != selfBundle {
            if let path = running.bundleURL?.path, let app = byPath[path] {
                appendIfNew(app)
            }
        }
        for name in Self.fallbackNames {
            if let app = state.apps.first(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) {
                appendIfNew(app)
            }
        }
        for app in state.apps { appendIfNew(app) }
        return picked
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Eyebrow(symbol: "square.grid.2x2.fill", "Quick Launch") {
                PillButton(
                    title: "Search",
                    symbol: "magnifyingglass",
                    small: true,
                    help: "Open Quick Search launcher (\(state.settings.hotkeyDescription))"
                ) {
                    state.openLauncherFromShade()
                }
            }
            HStack(spacing: 5) {
                ForEach(featuredApps) { app in
                    QuickAppTile(app: app) {
                        Feedback.tap()
                        state.launcher.recordLaunch(app)
                        state.closeShade()
                        NSWorkspace.shared.openApplication(at: app.url, configuration: .init())
                    }
                }
            }
        }
        .islandCard(padding: UI.cardPadding)
    }
}

private struct QuickAppTile: View {
    let app: AppEntry
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 3.5) {
                Image(nsImage: app.icon)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 26, height: 26)
                Text(app.name)
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundStyle(hovering ? UI.primaryText : Color.white.opacity(0.80))
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 3)
            .padding(.vertical, 5.5)
            .background(
                UI.glassTileGradient(active: false, hovering: hovering),
                in: RoundedRectangle(cornerRadius: UI.tileRadius, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: UI.tileRadius, style: .continuous)
                    .strokeBorder(hovering ? UI.tileHoverEdge : UI.tileEdge, lineWidth: 0.65)
            )
            .contentShape(RoundedRectangle(cornerRadius: UI.tileRadius, style: .continuous))
        }
        .buttonStyle(MonoPressableButtonStyle())
        .onHover { hovering = $0 }
        .animation(UI.smoothTransition, value: hovering)
        .help("Open \(app.name)")
    }
}

// MARK: - Quick File Access Card (Shelf Tab)

private struct QuickFilesCard: View {
    @ObservedObject var store: QuickFilesStore
    @ObservedObject var shelf: ShelfStore
    var onCloseShade: () -> Void = {}

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Eyebrow(symbol: "folder.fill", "Quick Files") {
                IconButton(symbol: "arrow.clockwise", size: 20, help: "Refresh recent files") {
                    store.refresh()
                }
            }

            HStack(spacing: 3) {
                ForEach(QuickFileScope.allCases) { sc in
                    let selected = store.scope == sc
                    let label = (sc == .documents) ? "Docs" : sc.rawValue
                    Button {
                        Feedback.tap()
                        store.scope = sc
                    } label: {
                        Text(label)
                            .font(.system(size: 9, weight: selected ? .semibold : .medium))
                            .lineLimit(1)
                            .minimumScaleFactor(0.82)
                            .foregroundStyle(selected ? UI.onActiveSurface : UI.secondaryText)
                            .padding(.horizontal, 3)
                            .frame(maxWidth: .infinity)
                            .frame(height: 20)
                            .background {
                                if selected {
                                    Capsule().fill(UI.activeSurfaceGradient)
                                } else {
                                    Capsule().fill(UI.glassTileGradient(active: false, hovering: false))
                                }
                            }
                            .overlay(Capsule().strokeBorder(selected ? UI.tileActiveEdge : UI.tileEdge, lineWidth: 0.55))
                            .contentShape(Capsule())
                    }
                    .buttonStyle(MonoPressableButtonStyle())
                    .help(sc.rawValue)
                }
            }

            if store.items.isEmpty {
                Text("No recent files in \(store.scope.rawValue).")
                    .font(UI.body(10.5))
                    .foregroundStyle(UI.secondaryText)
                    .padding(.vertical, 3)
            } else {
                ForEach(Array(store.items.prefix(5).enumerated()), id: \.element.id) { idx, file in
                    if idx > 0 { HairlineDivider() }
                    QuickFileRow(
                        file: file,
                        onOpen: {
                            onCloseShade()
                            NSWorkspace.shared.open(file.url)
                        },
                        onReveal: {
                            onCloseShade()
                            NSWorkspace.shared.activateFileViewerSelecting([file.url])
                        },
                        onAirDrop: {
                            onCloseShade()
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                                shelf.airDrop([file.url])
                            }
                        }
                    )
                }
            }
        }
        .islandCard(padding: UI.cardPadding)
    }
}

private struct QuickFileRow: View {
    let file: QuickFileItem
    let onOpen: () -> Void
    let onReveal: () -> Void
    let onAirDrop: () -> Void
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 7) {
            Image(nsImage: AppIconCache.fileIcon(for: file.url.path))
                .resizable()
                .interpolation(.high)
                .frame(width: 17, height: 17)
            VStack(alignment: .leading, spacing: 1) {
                Text(file.name)
                    .font(UI.body(11))
                    .foregroundStyle(UI.primaryText.opacity(0.92))
                    .lineLimit(1)
                Text("\(file.folderName) · \(NotificationBannerView.relative(file.modified))")
                    .font(UI.metaFont)
                    .foregroundStyle(UI.tertiaryText)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if hovering {
                HStack(spacing: 4) {
                    IconButton(symbol: "dot.radiowaves.left.and.right", size: 19, help: "AirDrop \(file.name)", action: onAirDrop)
                    IconButton(symbol: "folder", size: 19, help: "Reveal in Finder", action: onReveal)
                }
                .transition(.opacity)
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 4.5)
        .background(
            hovering ? UI.tileFill : Color.clear,
            in: RoundedRectangle(cornerRadius: UI.pillRadius, style: .continuous)
        )
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture(perform: onOpen)
        .animation(UI.smoothTransition, value: hovering)
        .help("Click to open \(file.name)")
    }
}

// MARK: - Notification Hub & Collapsible App Cards (Inbox Tab)

struct NotificationHubSection: View {
    @ObservedObject var state: IslandState
    var isCompact: Bool = false
    @Environment(\.islandTheme) private var islandTheme

    private var categories: [NotchNotification.Category] {
        state.availableNotificationCategories
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            if categories.count >= 2 {
                if isCompact {
                    HStack {
                        Menu {
                            Button("All Notifications") { state.selectedNotificationCategory = nil }
                            ForEach(categories) { category in
                                Button { state.selectedNotificationCategory = category } label: {
                                    Label(category.rawValue, systemImage: category.symbol)
                                }
                            }
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: "line.3.horizontal.decrease")
                                    .font(.system(size: 9.5, weight: .semibold))
                                Text(state.selectedNotificationCategory?.rawValue ?? "All")
                                    .font(.system(size: 10.5, weight: .semibold))
                                    .lineLimit(1)
                                Image(systemName: "chevron.down")
                                    .font(.system(size: 8, weight: .bold))
                                    .foregroundStyle(UI.tertiaryText)
                            }
                            .foregroundStyle(UI.primaryText)
                            .padding(.horizontal, 9)
                            .frame(height: 24)
                            .contentShape(Capsule())
                        }
                        .menuStyle(.borderlessButton)
                        .menuIndicator(.hidden)
                        .fixedSize()
                        .background(UI.glassControlGradient(hovering: false, theme: islandTheme), in: Capsule())
                        .overlay(Capsule().strokeBorder(UI.controlEdge(theme: islandTheme), lineWidth: 0.6))
                        .accessibilityLabel("Filter notifications")
                        Spacer()
                    }
                } else {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 3) {
                            filterChip(title: "All", symbol: nil, selected: state.selectedNotificationCategory == nil) {
                                withAnimation(UI.smoothTransition) { state.selectedNotificationCategory = nil }
                            }
                            ForEach(categories) { cat in
                                filterChip(title: cat.rawValue, symbol: cat.symbol, selected: state.selectedNotificationCategory == cat) {
                                    withAnimation(UI.smoothTransition) {
                                        state.selectedNotificationCategory = (state.selectedNotificationCategory == cat) ? nil : cat
                                    }
                                }
                            }
                        }
                        .padding(3)
                        .background(UI.insetSurfaceFill(theme: islandTheme), in: Capsule())
                        .overlay(Capsule().strokeBorder(UI.insetSurfaceEdge(theme: islandTheme), lineWidth: 0.6))
                    }
                }
            }

            // Clean single-column executive feed so headlines, bodies, and timestamps breathe naturally
            VStack(spacing: 8) {
                ForEach(state.groups) { group in
                    NotificationGroupCard(group: group, state: state)
                }
            }
        }
    }

    private func filterChip(title: String, symbol: String?, selected: Bool, action: @escaping () -> Void) -> some View {
        Button {
            Feedback.tap()
            action()
        } label: {
            HStack(spacing: 4) {
                if let symbol {
                    Image(systemName: symbol)
                        .font(.system(size: 9, weight: .semibold))
                }
                Text(title)
                    .font(.system(size: 10.5, weight: selected ? .semibold : .medium))
                    .lineLimit(1)
                    .fixedSize()
            }
            .foregroundStyle(selected ? UI.onActiveSurface : UI.secondaryText)
            .padding(.horizontal, 9)
            .frame(height: 22)
            .background {
                if selected {
                    Capsule().fill(UI.isLiquidGlass(for: islandTheme) ? AnyShapeStyle(UI.activeSurfaceGradient) : AnyShapeStyle(UI.activeSurface))
                }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(MonoPressableButtonStyle())
    }
}

struct NotificationGroupCard: View {
    let group: NotificationGroup
    @ObservedObject var state: IslandState
    @Environment(\.islandTheme) private var islandTheme
    @State private var expanded = false
    @State private var headerHovering = false

    private static let collapsedLimit = 3

    private var visibleNotes: [NotchNotification] {
        expanded ? group.notes : Array(group.notes.prefix(Self.collapsedLimit))
    }

    private var hiddenCount: Int {
        max(0, group.notes.count - Self.collapsedLimit)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 7) {
                Image(nsImage: group.icon)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 18, height: 18)
                    .clipShape(RoundedRectangle(cornerRadius: 4.5, style: .continuous))

                Text(group.appName)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(UI.primaryText.opacity(0.92))
                    .lineLimit(1)

                if group.notes.count > 1 {
                    Text("\(group.notes.count)")
                        .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(UI.secondaryText)
                        .padding(.horizontal, 5.5)
                        .frame(height: 16)
                        .background(UI.glassControlGradient(hovering: false, theme: islandTheme), in: Capsule())
                        .overlay(Capsule().strokeBorder(UI.controlEdge(theme: islandTheme), lineWidth: 0.5))
                }

                Spacer(minLength: 4)

                if headerHovering {
                    IconButton(symbol: "bell.slash.fill", size: 19, help: "Mute \(group.appName) notifications") {
                        state.muteNotifications(for: group.bundleID, appName: group.appName)
                    }
                    .transition(.opacity)
                }
                IconButton(symbol: "xmark", size: 19, help: "Clear \(group.appName)") {
                    state.dismissGroup(group)
                }
            }
            .padding(.horizontal, 4)
            .padding(.bottom, 7)
            .onHover { headerHovering = $0 }
            .animation(UI.smoothTransition, value: headerHovering)

            HairlineDivider()
                .padding(.bottom, 5)

            ForEach(Array(visibleNotes.enumerated()), id: \.element.id) { index, note in
                if index > 0 {
                    HairlineDivider()
                        .padding(.vertical, 4)
                        .padding(.horizontal, 4)
                }
                NotificationRow(
                    note: note,
                    onOpen: { state.open(note) },
                    onDismiss: { state.dismiss(note) },
                    onMuteApp: { state.muteNotifications(for: note.bundleID, appName: note.appName) },
                    onCopyOTP: { code in state.copyOTP(code) },
                    onOpenURL: { url in state.openNotificationURL(url, note: note) }
                )
            }

            if hiddenCount > 0 {
                HairlineDivider()
                    .padding(.vertical, 5)
                Button {
                    Feedback.tap()
                    withAnimation(UI.smoothTransition) { expanded.toggle() }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: expanded ? "chevron.up" : "chevron.down")
                            .font(.system(size: 8.5, weight: .bold))
                        Text(expanded ? "Show fewer" : "Show \(hiddenCount) more")
                            .font(.system(size: 10.5, weight: .semibold))
                        Spacer()
                    }
                    .foregroundStyle(UI.secondaryText)
                    .padding(.horizontal, 4)
                    .padding(.vertical, 2)
                    .contentShape(Rectangle())
                }
                .buttonStyle(MonoPressableButtonStyle())
            }
        }
        .islandCard(padding: 11)
    }
}

struct NotificationRow: View {
    let note: NotchNotification
    let onOpen: () -> Void
    let onDismiss: () -> Void
    let onMuteApp: () -> Void
    let onCopyOTP: (String) -> Void
    let onOpenURL: (URL) -> Void

    @ObservedObject private var settings = AppSettings.shared
    @Environment(\.islandTheme) private var islandTheme
    @State private var hovering = false
    @State private var copiedCode = false
    @State private var copiedText = false

    private var hideBody: Bool { settings.privacyHideNotificationBody }
    private var showsSubtitle: Bool { !hideBody && !note.title.isEmpty && !note.subtitle.isEmpty }
    private var activeOTP: String? { (!hideBody && settings.notificationDetectOTP) ? note.otpCode : nil }
    private var activeURL: URL? { hideBody ? nil : note.actionURL }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .center, spacing: 6) {
                Text(note.headline)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(UI.primaryText)
                    .lineLimit(1)

                if note.isFromiPhone {
                    HStack(spacing: 2.5) {
                        Image(systemName: "iphone")
                            .font(.system(size: 8, weight: .semibold))
                        Text("iPhone")
                            .font(.system(size: 8.5, weight: .semibold))
                    }
                    .foregroundStyle(UI.info)
                    .padding(.horizontal, 5)
                    .frame(height: 15.5)
                    .background(UI.info.opacity(0.14), in: Capsule())
                    .help("Mirrored from iPhone")
                }

                Spacer(minLength: 6)

                if hovering {
                    HStack(spacing: 4) {
                        if !hideBody, !note.body.isEmpty || !note.title.isEmpty {
                            IconButton(
                                symbol: copiedText ? "checkmark" : "doc.on.doc",
                                size: 18,
                                tint: copiedText ? UI.semanticPositive : nil,
                                help: "Copy notification text"
                            ) {
                                let text = [note.title, note.subtitle, note.body].filter { !$0.isEmpty }.joined(separator: "\n")
                                let pb = NSPasteboard.general
                                pb.clearContents()
                                pb.setString(text, forType: .string)
                                Feedback.tap()
                                copiedText = true
                                DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { copiedText = false }
                            }
                        }
                        IconButton(symbol: "xmark", size: 18, help: "Dismiss", action: onDismiss)
                    }
                } else {
                    Text(NotificationBannerView.relative(note.date))
                        .font(.system(size: 10, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(UI.tertiaryText)
                }
            }

            if showsSubtitle {
                Text(note.subtitle)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.80))
                    .lineLimit(1)
            }

            if hideBody {
                HStack(spacing: 4.5) {
                    Image(systemName: "lock.fill")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(UI.secondaryText)
                    Text("Notification content hidden")
                }
                .font(.system(size: 11, weight: .regular))
                .foregroundStyle(UI.secondaryText)
            } else if !note.body.isEmpty {
                Text(note.body)
                    .font(.system(size: 11.5, weight: .regular))
                    .foregroundStyle(UI.secondaryText)
                    .lineSpacing(1.5)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if activeOTP != nil || activeURL != nil {
                HStack(spacing: 6) {
                    if let code = activeOTP {
                        PillButton(
                            title: copiedCode ? "Copied" : "Copy \(code)",
                            symbol: copiedCode ? "checkmark" : "key.fill",
                            prominent: true,
                            tint: copiedCode ? UI.semanticPositive : nil,
                            small: true
                        ) {
                            copiedCode = true
                            onCopyOTP(code)
                            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { copiedCode = false }
                        }
                    }
                    if let url = activeURL {
                        PillButton(
                            title: note.isMeetingLink ? "Join Meeting" : (url.host?.replacingOccurrences(of: "www.", with: "") ?? "Open Link"),
                            symbol: note.isMeetingLink ? "video.fill" : "arrow.up.right",
                            prominent: note.isMeetingLink,
                            tint: note.isMeetingLink ? UI.semanticPositive : nil,
                            small: true
                        ) {
                            onOpenURL(url)
                        }
                    }
                }
                .padding(.top, 3)
            }
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 6)
        .background(
            hovering ? UI.glassTileGradient(active: false, hovering: true, theme: islandTheme) : LinearGradient(colors: [.clear], startPoint: .top, endPoint: .bottom),
            in: RoundedRectangle(cornerRadius: 9, style: .continuous)
        )
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture(perform: onOpen)
        .animation(UI.smoothTransition, value: hovering)
        .contextMenu {
            Button("Open \(note.appName)", action: onOpen)
            if let code = activeOTP { Button("Copy Code \(code)") { onCopyOTP(code) } }
            if let url = activeURL { Button("Open Link") { onOpenURL(url) } }
            Divider()
            Button("Mute \(note.appName) Notifications", action: onMuteApp)
            Button("Dismiss", action: onDismiss)
        }
    }
}

// MARK: - Detached Floating Navigation Dock & Workspace Menu

/// Shared overflow workspace menu used in both compact header overlay and full-dock mode.
struct ShadeWorkspaceMenu: View {
    @ObservedObject var state: IslandState
    let displayID: CGDirectDisplayID
    @ObservedObject var settings = AppSettings.shared
    @ObservedObject var updater = Updater.shared

    var body: some View {
        Menu {
            ForEach(settings.availableTabs) { tab in
                Button {
                    if state.isShadeOpen { Feedback.tap() }
                    withAnimation(Motion.workspaceSwitch) {
                        state.editingWidgets = false
                        state.openShade(on: displayID, tab: tab)
                    }
                } label: {
                    Label(tab.title, systemImage: tab.symbol)
                }
                .keyboardShortcut(KeyEquivalent(tab.shortcut), modifiers: .command)
            }
            Divider()
            Menu {
                ForEach(IslandTheme.allCases) { theme in
                    Button {
                        Feedback.tap()
                        settings.islandTheme = theme
                    } label: {
                        if settings.islandTheme == theme {
                            Label(theme.title, systemImage: "checkmark")
                        } else {
                            Text(theme.title)
                        }
                    }
                }
            } label: {
                Label("Theme (\(settings.islandTheme.title))", systemImage: "paintpalette")
            }
            Button("Edit Widgets…") { state.editWidgets(on: displayID) }
            Button("Search…") { state.openLauncherFromShade() }
            Button("Settings…") { SettingsWindowController.shared.show() }
            Divider()
            Button {
                state.closeShade()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { QuickSystem.lockScreen() }
            } label: {
                Label("Lock Screen (⌃⌥L)", systemImage: "lock.fill")
            }
            Button {
                state.closeShade()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { QuickSystem.sleepMac() }
            } label: {
                Label("Sleep Mac", systemImage: "moon.zzz.fill")
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(UI.secondaryText)
                .frame(width: 26, height: 22)
                .overlay(alignment: .topTrailing) {
                    if updater.available != nil {
                        Circle().fill(UI.info).frame(width: 5, height: 5)
                    }
                }
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("All tabs, widgets, search, settings and power")
        .accessibilityLabel("Island options")
    }
}

/// Detached floating navigation dock positioned outside the shell's clip mask so macOS 26+
/// `NSGlassEffectView` refraction stays 100% unmasked while moving in lockstep with the island.
struct FloatingNavigationDock: View {
    @ObservedObject var state: IslandState
    let displayID: CGDirectDisplayID
    let preview: Bool
    let isVisible: Bool
    @ObservedObject var settings = AppSettings.shared
    @ObservedObject var shelf: ShelfStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Namespace private var navigationMotion
    @State private var hoveredTab: ShadeTab?

    init(state: IslandState, displayID: CGDirectDisplayID, preview: Bool = false, isVisible: Bool = true) {
        self.state = state
        self.displayID = displayID
        self.preview = preview
        self.isVisible = isVisible
        self.shelf = state.shelf
    }

    private var availableTabs: [ShadeTab] { settings.availableTabs }

    private var effectiveTab: ShadeTab {
        !preview && availableTabs.contains(state.shadeTab) ? state.shadeTab : .home
    }

    private var dockTabs: [ShadeTab] {
        ShadeTab.dockTabs(available: availableTabs, compact: settings.compactDock, selected: effectiveTab)
    }

    private func select(_ tab: ShadeTab) {
        if state.isShadeOpen { Feedback.tap() }
        withAnimation(Motion.workspaceSwitch) {
            state.editingWidgets = false
            state.openShade(on: displayID, tab: tab)
        }
    }

    private func badgeCount(for tab: ShadeTab) -> Int {
        if tab == .notifications && settings.notificationUnreadDot { return state.unreadCount }
        if tab == .shelf && settings.shelfEnabled { return shelf.items.count }
        return 0
    }

    var body: some View {
        let layout = state.layout(for: displayID)
        let geo = state.geometry(for: displayID)
        let width = layout.bodyWidth(geo)
        let named = settings.compactDock && settings.compactDockStyle == "labels" &&
                    width >= CGFloat(dockTabs.count * 76 + 10)
        let effectiveReduceMotion = reduceMotion || Motion.reduce
        let translucent = settings.islandTheme == .liquidGlass && !reduceTransparency

        HStack(spacing: settings.compactDock ? 0 : 1) {
            ForEach(dockTabs) { tab in tabSegmentButton(tab, named: named, reduceMotion: effectiveReduceMotion) }
            if !settings.compactDock { ShadeWorkspaceMenu(state: state, displayID: displayID) }
        }
        .padding(.horizontal, 3)
        .frame(height: layout.dockBarHeight)
        .background {
            if settings.islandTheme == .liquidGlass {
                Capsule().fill(.clear).liquidGlassCapsule(
                    tint: UI.glassObsidianMid.opacity(0.24),
                    interactive: true,
                    alpha: isVisible ? 1 : 0
                )
            } else {
                Capsule().fill(UI.normalDockSurface)
                    .overlay(Capsule().strokeBorder(Color.white.opacity(0.15), lineWidth: 0.8))
            }
        }
        .background {
            GeometryReader { proxy in
                Color.clear
                    .onAppear { recordDockWidth(proxy.size.width) }
                    .onChange(of: proxy.size.width) { recordDockWidth($0) }
            }
        }
        .background {
            if translucent {
                Capsule()
                    .fill(Color.black)
                    .shadow(color: .black.opacity(0.36), radius: 9, y: 3)
                    .clipShape(InverseCapsuleShadowMask(), style: FillStyle(eoFill: true))
                    .opacity(isVisible ? 1 : 0)
            } else {
                Capsule()
                    .fill(Color.black)
                    .shadow(color: .black.opacity(0.40), radius: 8, y: 3)
                    .opacity(isVisible ? 1 : 0)
            }
        }
        .fixedSize()
        .animation(effectiveReduceMotion ? Motion.reducedOpacity : Motion.workspaceSwitch, value: effectiveTab)
    }

    private func recordDockWidth(_ width: CGFloat) {
        guard width > 1 else { return }
        if abs((state.dockWidths[displayID] ?? 0) - width) > 0.5 {
            state.dockWidths[displayID] = width
        }
    }

    private func tabSegmentButton(_ tab: ShadeTab, named: Bool = false, reduceMotion: Bool) -> some View {
        let selected = effectiveTab == tab
        let compact = settings.compactDock
        return Button { select(tab) } label: {
            HStack(spacing: 4) {
                Image(systemName: tab.symbol)
                    .font(.system(size: compact ? 14 : 12, weight: selected ? .semibold : .medium))
                    .frame(width: 16)
                    .scaleEffect(hoveredTab == tab && !reduceMotion ? 1.13 : 1)
                if named || (selected && !compact) {
                    Text(tab.title).font(UI.title(11)).lineLimit(1)
                    if named, badgeCount(for: tab) > 0 { Color.clear.frame(width: 9, height: 1) }
                }
            }
            .padding(.horizontal, compact ? (named ? 7 : 11) : (selected ? 7 : 5))
            .frame(height: compact ? 26 : 28)
            .foregroundStyle(selected ? UI.primaryText : UI.secondaryText)
            .background {
                if selected {
                    Capsule().fill(.white.opacity(settings.islandTheme == .liquidGlass ? 0.20 : 0.17))
                        .matchedGeometryEffect(id: "tab", in: navigationMotion)
                }
                if hoveredTab == tab {
                    if settings.islandTheme == .liquidGlass {
                        Capsule().fill(UI.info.opacity(0.14))
                            .shadow(color: UI.info.opacity(0.55), radius: 7)
                    } else {
                        Capsule().fill(Color.white.opacity(0.09))
                    }
                }
            }
            .overlay(alignment: .topTrailing) {
                let count = badgeCount(for: tab)
                if count > 0 {
                    Text(count > 99 ? "99+" : String(count))
                        .font(.system(size: 8, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 3).frame(minWidth: 13, minHeight: 13)
                        .background(Color.blue, in: Capsule())
                        .offset(x: named ? -2 : 1, y: named ? 6 : -3)
                        .allowsHitTesting(false)
                }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(MonoPressableButtonStyle())
        .onHover { inside in
            if inside { hoveredTab = tab } else if hoveredTab == tab { hoveredTab = nil }
        }
        .animation(UI.smoothTransition, value: hoveredTab)
        .help("\(tab.title) (⌘\(String(tab.shortcut)))")
        .accessibilityLabel(tab.title)
        .accessibilityValue(badgeCount(for: tab) > 0 ? String(badgeCount(for: tab)) : "")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
