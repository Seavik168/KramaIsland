import SwiftUI
import Combine
import UniformTypeIdentifiers

/// The top of the panel stays flush with the bezel. The navigation dock floats below it.
/// It grows from the notch into the hover readout, a live-activity HUD, the banner, the shade or
/// the launcher, so the notch and whatever drops down always read as a single thing.
struct NotchView: View {
    @ObservedObject var state: IslandState
    let displayID: CGDirectDisplayID
    @ObservedObject var settings = AppSettings.shared
    @ObservedObject var updater = Updater.shared
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var now = Date()
    private let clock = Timer.publish(every: 30, on: .main, in: .common).autoconnect()

    private var geo: NotchGeometry { state.geometry(for: displayID) }

    /// A window's worth of shadow: soft, mostly below the surface, a few points at the sides. None
    /// while the island is only the notch and its ears, which sit inside the menu bar.
    private func shadowOpacity(_ layout: IslandLayout) -> Double {
        guard settings.islandShadow else { return 0 }
        switch layout.mode {
        case .collapsed, .compact: return 0
        default: return layout.hasDock ? 0.48 : 0.34
        }
    }

    var body: some View {
        surface
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .onReceive(clock) { now = $0 }
            .onChange(of: settings.openOnHover) { enabled in
                if !enabled && state.activeDisplayID == displayID { state.suppressHover(for: 0.25) }
            }
    }

    private var surface: some View {
        let g = geo
        let layout = state.layout(for: displayID)
        let effectiveReduceMotion = reduceMotion || Motion.reduce
        let transitionKind = state.transitionKind(for: displayID, layout: layout)
        let surfaceAnim: Animation? = state.isResizingIsland
            ? nil
            : Motion.surfaceAnimation(for: transitionKind, reduceMotion: effectiveReduceMotion)
        let horizontalAnim: Animation? = state.isResizingIsland
            ? nil
            : Motion.horizontalAnimation(for: transitionKind, reduceMotion: effectiveReduceMotion)

        let shoulder = g.floatsBelowMenu ? 0 : layout.shoulderRadius
        let compact = layout.mode == .collapsed || layout.mode == .compact
        let radius = g.floatsBelowMenu && compact ? layout.compactHeight(g) / 2 : layout.cornerRadius
        let bodyW = layout.bodyWidth(g)
        let shape = IslandSurfaceShape(radius: radius, shoulder: shoulder)
        let isLiquidGlass = settings.islandTheme == .liquidGlass
        let usesGlassSurface = !compact && isLiquidGlass
        let seasonal = settings.christmasThemeEnabled && layout.mode != .collapsed
        let showsTrim = seasonal && [.shade, .expanded, .launcher, .hello].contains(layout.mode)
        let translucent = isLiquidGlass && !reduceTransparency
        let showDock = layout.hasDock && !layout.dockHidden

        let shell = IslandSurfaceLayout(branch: layout.branchID) {
            content(layout, g, bodyWidth: bodyW, reduceMotion: effectiveReduceMotion)
        }
        .animation(surfaceAnim, value: layout)
        .frame(width: bodyW)
        .animation(horizontalAnim, value: layout)
        .padding(.horizontal, shoulder)
        // Always clip the morphing shell with a stable identity (zero view teardown across modes);
        // both the shell's NSGlassEffectView (in .background) and the floating dock (separate slot)
        // remain 100% unmasked on macOS 26+.
        .clipShape(shape)
        .background {
            shellBackground(
                shape: shape,
                layout: layout,
                geo: g,
                radius: radius,
                shoulder: shoulder,
                compact: compact,
                isLiquidGlass: isLiquidGlass,
                usesGlassSurface: usesGlassSurface,
                translucent: translucent,
                seasonal: seasonal,
                showsTrim: showsTrim
            )
        }
        .overlay {
            shellBorder(
                layout: layout,
                geo: g,
                radius: radius,
                shoulder: shoulder,
                compact: compact,
                isLiquidGlass: isLiquidGlass,
                usesGlassSurface: usesGlassSurface,
                translucent: translucent,
                seasonal: seasonal
            )
        }
        .background {
            shellShadow(
                shape: shape,
                layout: layout,
                radius: radius,
                shoulder: shoulder,
                compact: compact,
                translucent: translucent
            )
        }
        .contentShape(shape)
        .contextMenu {
            if [.collapsed, .compact, .expanded, .shade].contains(layout.mode) {
                ForEach(settings.availableTabs) { tab in
                    Button { state.openShade(on: displayID, tab: tab) } label: {
                        Label(tab.title, systemImage: tab.symbol)
                    }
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
                    Label("Theme", systemImage: "paintpalette")
                }
                Button("Edit Widgets…") { state.editWidgets(on: displayID) }
                Button("Island Settings…") { SettingsWindowController.shared.show() }
            }
        }
        .onTapGesture {
            switch layout.mode {
            case .banner, .volume, .securityAlert: break    // interactive HUD / banner handles its own taps & buttons
            case .hello: state.dismissHello()
            case .activity:
                if let id = state.activity?.id, id.hasPrefix("agents.") {
                    state.activities.dismiss(id: id)
                    state.openShade(on: displayID, tab: .agents)
                } else if state.activity?.kind == .update {
                    ActivityCenter.shared.dismiss(id: "update")
                    if let release = Updater.shared.activeAlertRelease {
                        UpdateAlertWindowController.shared.show(release: release, isPreview: Updater.shared.previewRelease != nil)
                    } else {
                        SettingsWindowController.shared.show(tab: "updates")
                    }
                } else {
                    state.activities.dismissByUser()
                }
            case .compact where displayID == state.activeDisplayID && state.mediaHover == .playback:
                state.mediaController.togglePlayPause()
            case .compact where displayID == state.activeDisplayID && state.mediaHover == .artwork:
                state.openShade(on: displayID, tab: .music)
            case .collapsed, .compact, .expanded:
                state.openShade(on: displayID)
            case .shade, .launcher, .smartTiling: break   // inner controls handle taps
            }
        }
        .onDrop(of: ShelfStore.acceptedDropTypes, isTargeted: Binding(
            get: { state.isDragTargeted && state.activeDisplayID == displayID },
            set: { state.setDragTargeted($0, on: displayID) }
        )) { providers in
            guard settings.airDropEnabled || settings.shelfEnabled || settings.securityGuardEnabled else { return false }
            ShelfStore.resolveDroppedURLs(from: providers) { urls, temps in
                state.setDragTargeted(false, on: displayID)
                guard !urls.isEmpty else { return }
                if !settings.airDropEnabled && !settings.shelfEnabled && settings.securityGuardEnabled {
                    for url in urls { SecurityShieldEngine.shared.scanFile(url, isManual: true) }
                } else if settings.airDropEnabled && !settings.shelfEnabled {
                    AirDropManager.shared.send(urls, temporaryURLs: temps)
                } else {
                    state.shelf.add(urls)
                    state.openShade(on: displayID, tab: .shelf)
                }
            }
            return true
        }
        // The dock has its own layout slot, outside the shell clip. Keep the slot present at
        // zero height so it follows the animated edge even on the first frame of an interruption,
        // while zIndex keeps the morphing shell cleanly above the tucking dock.
        return VStack(spacing: 0) {
            shell
                .zIndex(1)
            FloatingNavigationDock(
                state: state,
                displayID: displayID,
                preview: layout.mode == .expanded,
                isVisible: showDock
            )
            .scaleEffect(showDock || effectiveReduceMotion ? 1 : 0.94, anchor: .top)
            .opacity(showDock ? 1 : 0)
            .offset(y: showDock ? layout.dockSpacing : (effectiveReduceMotion ? layout.dockSpacing : 2))
            .disabled(!showDock)
            .allowsHitTesting(showDock)
            .accessibilityHidden(!showDock)
            .frame(width: layout.surfaceWidth(g), height: layout.dockInset, alignment: .top)
            .zIndex(0)
        }
        .environment(\.christmasAccent, seasonal ? ChristmasPalette.silver : nil)
        .environment(\.islandTheme, settings.islandTheme)
        .animation(surfaceAnim, value: layout)
        .background(
            GeometryReader { proxy in
                Color.clear
                    .onAppear { state.setRenderedSurfaceSize(proxy.size, for: displayID) }
                    .onChange(of: proxy.size) { state.setRenderedSurfaceSize($0, for: displayID) }
                    .onChange(of: layout.surfaceWidth(g)) { w in
                        if abs(state.renderedSurfaceSize(for: displayID).width - w) > 0.5 {
                            state.setRenderedSurfaceSize(CGSize(width: w, height: proxy.size.height), for: displayID)
                        }
                    }
            }
        )
    }

    @ViewBuilder
    private func shellBackground(
        shape: IslandSurfaceShape,
        layout: IslandLayout,
        geo g: NotchGeometry,
        radius: CGFloat,
        shoulder: CGFloat,
        compact: Bool,
        isLiquidGlass: Bool,
        usesGlassSurface: Bool,
        translucent: Bool,
        seasonal: Bool,
        showsTrim: Bool
    ) -> some View {
        ZStack(alignment: .top) {
            if seasonal {
                shape.fill(Color.black)
                RadialGradient(colors: [.white.opacity(0.068), .clear],
                               center: ChristmasPalette.lightSource, startRadius: 0,
                               endRadius: max(120, layout.bodyWidth(g) * 0.48))
                .clipShape(shape)
                .opacity(showsTrim ? 1 : 0)
            } else if isLiquidGlass {
                if translucent {
                    // Layer 1 (UNMASKED on macOS 26+): Stably mounted Apple NSGlassEffectView(.clear)
                    // with frame-synchronized corner radius, shoulder inset, and opacity so expanding
                    // from compact black into Liquid Glass never pops or flashes (and hides at 0% GPU
                    // cost when settled in compact/collapsed).
                    AnimatableGlassBackdrop(
                        cornerRadius: radius,
                        alpha: usesGlassSurface ? 1 : 0,
                        shoulder: shoulder,
                        tintColor: UI.liquidGlassShellTint
                    )

                    // Layer 2: Signature jet-black hardware notch top melting organically down into
                    // 100% pure crystal-clear refractive Liquid Glass across the lower half & bottom edge.
                    shape.fill(
                        LinearGradient(
                            stops: g.floatsBelowMenu
                                ? [
                                    .init(color: Color.black.opacity(0.68), location: 0.00),
                                    .init(color: Color.black.opacity(0.46), location: 0.36),
                                    .init(color: Color.black.opacity(0.14), location: 0.72),
                                    .init(color: Color.clear, location: 0.92),
                                ]
                                : [
                                    .init(color: Color.black, location: 0.00),
                                    .init(color: Color.black, location: 0.34),
                                    .init(color: Color.black.opacity(0.88), location: 0.50),
                                    .init(color: Color.black.opacity(0.50), location: 0.68),
                                    .init(color: Color.black.opacity(0.14), location: 0.84),
                                    .init(color: Color.clear, location: 0.95),
                                ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )

                    // Layer 3: Continuous matte-black notch veil dissolving smoothly 1 -> 0 on expand
                    // and 0 -> 1 on collapse so the compact hardware notch merges seamlessly into glass.
                    shape.fill(Color.black)
                        .opacity(usesGlassSurface ? 0 : 1)
                } else {
                    shape.fill(
                        LinearGradient(
                            colors: [UI.glassObsidianTop, UI.glassObsidianMid],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    shape.fill(Color.black)
                        .opacity(compact ? 1 : 0)
                }
            } else {
                shape.fill(Color.black)
            }
            if showsTrim {
                ChristmasTrim(notchWidth: g.hasNotch ? g.notchWidth : 0, notchHeight: g.contentInset)
                    .frame(height: g.contentInset)
                    .clipped()
                    .id(layout.mode)
                    .padding(.horizontal, shoulder)
                    .clipShape(shape)
                    .transition(.opacity)
            }
        }
    }

    @ViewBuilder
    private func shellBorder(
        layout: IslandLayout,
        geo g: NotchGeometry,
        radius: CGFloat,
        shoulder: CGFloat,
        compact: Bool,
        isLiquidGlass: Bool,
        usesGlassSurface: Bool,
        translucent: Bool,
        seasonal: Bool
    ) -> some View {
        let borderShape = IslandSurfaceBorderShape(radius: radius, shoulder: shoulder)
        let isAlert = layout.mode == .securityAlert && state.securityAlert != nil
        let nonNotchResting = compact && !g.hasNotch

        ZStack {
            if isLiquidGlass {
                borderShape
                    .stroke(
                        LinearGradient(
                            stops: translucent
                                ? [
                                    .init(color: Color.clear, location: 0.0),
                                    .init(color: Color.clear, location: g.floatsBelowMenu ? 0.0 : 0.44),
                                    .init(color: Color.white.opacity(0.14), location: 0.78),
                                    .init(color: Color.white.opacity(0.24), location: 1.0),
                                ]
                                : [
                                    .init(color: Color.white.opacity(seasonal ? 0.24 : 0.16), location: 0.0),
                                    .init(color: Color.white.opacity(0.09), location: 0.45),
                                    .init(color: Color.white.opacity(0.06), location: 1.0),
                                ],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: 0.75
                    )
                    .opacity(isAlert ? 0 : (usesGlassSurface ? 1 : (nonNotchResting ? 0.65 : 0)))
            } else {
                borderShape
                    .stroke(Color.white.opacity(seasonal ? 0.20 : 0.13), lineWidth: 0.75)
                    .opacity(isAlert ? 0 : (!compact ? 1 : (nonNotchResting ? 0.75 : 0)))
            }

            if let alert = state.securityAlert {
                borderShape
                    .stroke(
                        LinearGradient(
                            stops: [
                                .init(color: alert.severity.tint.opacity(0.62), location: 0.0),
                                .init(color: alert.severity.tint.opacity(0.28), location: 0.55),
                                .init(color: alert.severity.tint.opacity(0.18), location: 1.0),
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: 0.95
                    )
                    .opacity(isAlert ? 1 : 0)
            }
        }
        .allowsHitTesting(false)
    }

    @ViewBuilder
    private func shellShadow(
        shape: IslandSurfaceShape,
        layout: IslandLayout,
        radius: CGFloat,
        shoulder: CGFloat,
        compact: Bool,
        translucent: Bool
    ) -> some View {
        let opacity = shadowOpacity(layout)
        let blurRadius: CGFloat = compact ? 0 : (layout.hasDock ? (translucent ? 24 : 20) : 14)
        let yOffset: CGFloat = compact ? 0 : (layout.hasDock ? 10 : 6)

        // Keep the shadow layer stably mounted and animate its opacity & blur smoothly so shadows
        // never pop on expand or vanish abruptly on collapse; at opacity == 0 Core Animation skips it.
        if translucent {
            shape
                .fill(Color.black)
                .shadow(color: .black, radius: blurRadius, y: yOffset)
                .clipShape(InverseIslandShadowMask(radius: radius, shoulder: shoulder), style: FillStyle(eoFill: true))
                .opacity(opacity)
        } else {
            shape
                .fill(Color.black)
                .shadow(color: .black, radius: blurRadius, y: yOffset)
                .opacity(opacity)
        }
    }

    private func notchClearance(_ g: NotchGeometry) -> some View {
        Color.clear.frame(height: g.contentInset)
    }

    @ViewBuilder
    private func content(_ layout: IslandLayout, _ g: NotchGeometry, bodyWidth: CGFloat, reduceMotion: Bool) -> some View {
        switch layout.branchID {
        case .collapsed:
            Color.clear.frame(width: bodyWidth, height: layout.compactHeight(g))
                .islandBranch(.collapsed, targetWidth: bodyWidth, reduceMotion: reduceMotion)

        case .compact:
            VStack(spacing: 0) {
                if layout.compactEars {
                    CompactEars(state: state, timer: state.timer, status: state.status, geo: g, layout: layout)
                } else {
                    Color.clear.frame(height: layout.compactHeight(g))
                }
                if state.activeDisplayID == displayID, state.mediaHover == .artwork, let media = state.compactMedia {
                    TrackCaption(media: media)
                        .padding(.horizontal, 11).padding(.bottom, 8)
                        .transition(.islandContent(reduceMotion: reduceMotion, compact: true))
                }
            }
            .islandBranch(.compact, targetWidth: bodyWidth, reduceMotion: reduceMotion)

        case .hello:
            VStack(spacing: 0) {
                notchClearance(g)
                HelloGreetingView(startedAt: state.helloStartedAt, nonce: state.helloNonce)
            }
            .islandBranch(.hello, targetWidth: bodyWidth, reduceMotion: reduceMotion)

        case .volume:
            VStack(spacing: 0) {
                notchClearance(g)
                VolumeHUDView(volume: state.volume)
            }
            .islandBranch(.volume, targetWidth: bodyWidth, reduceMotion: reduceMotion)

        case .activity:
            VStack(spacing: 0) {
                if !layout.isBatteryAlert || g.hasNotch { notchClearance(g) }
                if let a = state.activity {
                    ActivityHUD(activity: a).id(a.id).transition(.opacity)
                }
            }
            .islandBranch(.activity, targetWidth: bodyWidth, reduceMotion: reduceMotion)

        case .securityAlert:
            VStack(spacing: 0) {
                notchClearance(g)
                if let alert = state.securityAlert {
                    SecurityAlertIslandView(engine: state.security, alert: alert)
                        .id(alert.id)
                        .transition(.opacity)
                }
            }
            .islandBranch(.securityAlert, targetWidth: bodyWidth, reduceMotion: reduceMotion)

        case .banner:
            VStack(spacing: 0) {
                notchClearance(g)
                if let note = state.visibleBanner {
                    NotificationBannerView(
                        note: note,
                        queueCount: state.bannerQueueCount,
                        isHovered: state.isBannerHovered,
                        duration: state.bannerDuration,
                        onOpen: { state.openBanner() },
                        onDismiss: { state.dismissBanner() },
                        onOpenShade: { state.openShadeFromBanner() },
                        onMuteApp: { state.muteNotifications(for: note.bundleID, appName: note.appName) },
                        onCopyOTP: { code in state.copyOTP(code, dismissBannerAfter: true) },
                        onOpenURL: { url in state.openNotificationURL(url, note: note) }
                    )
                    .id(note.id)
                    .transition(.opacity)
                }
            }
            .islandBranch(.banner, targetWidth: bodyWidth, reduceMotion: reduceMotion)

        case .hoverCard:
            VStack(spacing: 0) {
                notchClearance(g)
                expandedContent
            }
            .islandBranch(.hoverCard, targetWidth: bodyWidth, reduceMotion: reduceMotion)

        case .smartTiling:
            VStack(spacing: 0) {
                notchClearance(g)
                SmartTilingIslandView(coordinator: state.smartTiling, displayID: displayID)
            }
            .islandBranch(.smartTiling, targetWidth: bodyWidth, reduceMotion: reduceMotion)

        case .workspace:
            VStack(spacing: 0) {
                notchClearance(g)
                ShadeContent(state: state, displayID: displayID, layout: layout)
            }
            .islandBranch(.workspace, targetWidth: bodyWidth, reduceMotion: reduceMotion)

        case .launcher:
            VStack(spacing: 0) {
                notchClearance(g)
                LauncherView(state: state, engine: state.launcher)
            }
            .islandBranch(.launcher, targetWidth: bodyWidth, reduceMotion: reduceMotion)
        }
    }

    // MARK: Hover (expanded) content

    private var hasHoverCards: Bool {
        state.volumeHUDVisible
            || (settings.timerEnabled && state.timerActive)
            || (settings.calendarEnabled && state.calendar.next != nil)
            || state.media != nil
            || updater.available != nil
            || state.footerNotification != nil
            || state.hint != nil
    }

    private var expandedContent: some View {
        VStack(spacing: UI.stack) {
            if state.isDragTargeted && (settings.airDropEnabled || settings.shelfEnabled || settings.securityGuardEnabled) {
                IslandDropZonesView(state: state, displayID: displayID)
            } else {
                statusRow
                if state.volumeHUDVisible {
                    InlineVolumeRow(volume: state.volume)
                        .transition(.opacity)
                }
                if settings.timerEnabled, state.timerActive {
                    TimerCard(engine: state.timer)
                }
                if settings.calendarEnabled, state.calendar.next != nil {
                    CalendarRow(calendar: state.calendar)
                }
                if let media = state.media {
                    MediaCard(media: media, controller: state.mediaController)
                }
                if let release = updater.available {
                    updateRow(release)
                }
                if let note = state.footerNotification {
                    recentRow(note)
                } else if let hint = state.hint {
                    hintRow(hint)
                } else if !hasHoverCards {
                    HoverQuickStrip(volume: state.volume) {
                        state.openShade(on: displayID, tab: .controls)
                    }
                }
            }
        }
        .foregroundStyle(UI.primaryText)
        .padding(.horizontal, 12)
        .padding(.top, 6)
        .padding(.bottom, 10)
    }

    /// Compact, balanced Apple Native hover header: crisp time + date on the left; status badges,
    /// monochrome battery pill, Search, Inbox, and Control Center actions on the right.
    private var statusRow: some View {
        HStack(alignment: .center, spacing: 6) {
            VStack(alignment: .leading, spacing: 0.5) {
                Text(now, format: .dateTime.hour().minute())
                    .font(.system(size: 16.5, weight: .semibold, design: .rounded))
                    .tracking(-0.25)
                    .monospacedDigit()
                    .foregroundStyle(UI.primaryText)
                Text(now, format: .dateTime.weekday(.abbreviated).day().month(.abbreviated))
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(UI.secondaryText)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            if settings.indicatorsEnabled {
                IndicatorStrip(status: state.status, caffeine: state.caffeine, quiet: state.isQuiet)
            }
            BatteryBadge(status: state.status)
            IconButton(
                symbol: "magnifyingglass",
                size: 24,
                help: "Search (\(settings.hotkeyDescription))"
            ) {
                state.toggleLauncher()
            }
            if settings.notificationsEnabled { notificationsButton }
            IconButton(symbol: "square.grid.2x2.fill", size: 24, help: "Open Home") {
                state.openShade(on: displayID, tab: .home)
            }
            IconButton(
                symbol: "slider.horizontal.3",
                size: 24,
                help: "Open Control Center"
            ) {
                state.openShade(on: displayID, tab: .controls)
            }
        }
        .padding(.horizontal, 2)
    }

    private var notificationsButton: some View {
        let count = state.unreadCount
        return IconButton(
            symbol: "bell.fill",
            size: 24,
            help: count > 0 ? "Open Inbox (\(count) unread)" : "Open Inbox"
        ) {
            state.openShade(on: displayID, tab: .notifications)
        }
        .overlay(alignment: .topTrailing) {
            if count > 0 {
                Text(count > 99 ? "99+" : "\(count)")
                    .font(.system(size: 7.5, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(UI.onActiveSurface)
                    .padding(.horizontal, 3.5)
                    .frame(minWidth: 13, minHeight: 13)
                    .background(UI.activeSurface, in: Capsule())
                    .offset(x: 3.5, y: -2.5)
            }
        }
    }

    private func recentRow(_ note: NotchNotification) -> some View {
        let hide = settings.privacyHideNotificationBody
        let line = hide
            ? note.headline
            : note.headline + (note.body.isEmpty ? "" : " · " + note.body)
        return HStack(spacing: 7) {
            Image(nsImage: note.icon)
                .resizable()
                .interpolation(.high)
                .frame(width: 20, height: 20)
                .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
            VStack(alignment: .leading, spacing: 0.5) {
                Text(note.sourceLabel.uppercased())
                    .font(.system(size: 8, weight: .semibold))
                    .tracking(0.55)
                    .foregroundStyle(UI.secondaryText)
                    .lineLimit(1)
                Text(line)
                    .font(UI.body(10.5))
                    .foregroundStyle(UI.primaryText.opacity(0.92))
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            if !hide, settings.notificationDetectOTP, let code = note.otpCode {
                Button { state.copyOTP(code) } label: {
                    Text(code)
                        .font(.system(size: 9, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(UI.onActiveSurface)
                        .padding(.horizontal, 6.5)
                        .frame(height: 18)
                        .background(UI.activeSurface, in: Capsule())
                }
                .buttonStyle(MonoPressableButtonStyle())
                .help("Copy verification code \(code)")
            } else {
                Text(NotificationBannerView.relative(note.date))
                    .font(UI.metaFont)
                    .foregroundStyle(UI.tertiaryText)
            }
            IconButton(symbol: "xmark", size: 17, help: "Clear") { state.clearLatest() }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(UI.glassTileGradient(active: false, hovering: false), in: RoundedRectangle(cornerRadius: UI.tileRadius, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: UI.tileRadius, style: .continuous).strokeBorder(UI.tileEdge, lineWidth: 0.7))
        .contentShape(Rectangle())
        .onTapGesture { state.open(note) }
    }

    /// A subtle, dismissible footer banner for permissions or setup tips.
    private func hintRow(_ hint: IslandHint) -> some View {
        let isAction = hint.settingsPane != nil
        let symbol = isAction ? "exclamationmark.triangle.fill" : "info.circle.fill"
        let shape = RoundedRectangle(cornerRadius: UI.tileRadius, style: .continuous)

        return HStack(spacing: 8) {
            Image(systemName: symbol)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(isAction ? UI.semanticWarning : UI.secondaryText)
                .frame(width: 22, height: 22)
                .background(UI.controlFill, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            Text(hint.text)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(UI.secondaryText)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            if let pane = hint.settingsPane {
                PillButton(title: "Settings", small: true, help: "Open System Settings") {
                    PrivacyPane.open(pane)
                }
            }
            IconButton(symbol: "xmark", size: 19, help: "Dismiss") { state.dismissHint() }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 7)
        .background(UI.glassTileGradient(active: false, hovering: false), in: shape)
        .overlay(shape.strokeBorder(UI.tileEdge, lineWidth: 0.7))
        .contentShape(shape)
        .onTapGesture { if let pane = hint.settingsPane { PrivacyPane.open(pane) } }
        .help(isAction ? "\(hint.text) Click to open System Settings." : hint.text)
    }

    /// A newer release is out; lets the user update in one click or inspect release notes.
    private func updateRow(_ release: AppRelease) -> some View {
        let shape = RoundedRectangle(cornerRadius: UI.tileRadius, style: .continuous)
        return HStack(spacing: 8) {
            Image(systemName: "arrow.down.circle.fill")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(UI.primaryText)
                .frame(width: 22, height: 22)
                .background(UI.controlFill, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            VStack(alignment: .leading, spacing: 1) {
                Text("Update Available · v\(release.version)")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(UI.primaryText)
                    .lineLimit(1)
                Text("Click for release notes or update in place")
                    .font(UI.metaFont)
                    .foregroundStyle(UI.secondaryText)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            PillButton(title: "Update", symbol: "arrow.down.circle.fill", prominent: true, small: true,
                       help: "Download and install KramaIsland \(release.version)") {
                Updater.shared.triggerPrimaryUpdateAction()
            }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 7)
        .background(UI.glassTileGradient(active: false, hovering: false), in: shape)
        .overlay(shape.strokeBorder(UI.tileEdge, lineWidth: 0.7))
        .contentShape(shape)
        .onTapGesture { UpdateAlertWindowController.shared.show(release: release, isPreview: false) }
        .help("View what's new in KramaIsland \(release.version)")
    }
}

// MARK: - Compact ears

/// Compact notch view:
/// - On notched MacBooks: sleek balanced 34 pt ears flanking the hardware camera cutout.
/// - On non-notch Macs & external displays: a unified Dynamic Island pill using the center space
///   for the live track title, timer, or active status.
struct CompactEars: View {
    @ObservedObject var state: IslandState
    @ObservedObject var timer: TimerEngine
    @ObservedObject var status: SystemStatus
    let geo: NotchGeometry
    let layout: IslandLayout

    var body: some View {
        let h = layout.compactHeight(geo)
        let earW = layout.effectiveEarWidth(geo)
        Group {
            if geo.hasNotch {
                HStack(spacing: 0) {
                    leftEar.frame(width: earW, height: h)
                    Spacer().frame(width: geo.notchWidth)
                    rightEar.frame(width: earW, height: h)
                }
            } else {
                HStack(spacing: 8) {
                    leftEar
                    nonNotchCenter
                    Spacer(minLength: 4)
                    rightEar
                }
                .padding(.horizontal, 10)
                .frame(height: h)
            }
        }
        .foregroundStyle(.white)
    }

    @ViewBuilder private var nonNotchCenter: some View {
        if let media = state.compactMedia {
            Text(media.title.isEmpty ? media.platformName : media.title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.white.opacity(media.isPlaying ? 0.94 : 0.65))
                .lineLimit(1)
        } else if let sticky = state.stickyActivity {
            Text(sticky.title)
                .font(.system(size: 11, weight: .semibold))
                .lineLimit(1)
        } else if timer.isRunning {
            Text("Timer")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(UI.timer)
                .lineLimit(1)
        } else if let focus = status.focusName {
            Text(focus)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(UI.focus)
                .lineLimit(1)
        } else if status.micInUse {
            Text("Mic Live")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(UI.mic)
                .lineLimit(1)
        } else if status.cameraInUse {
            Text("Camera")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(UI.camera)
                .lineLimit(1)
        } else if AppSettings.shared.notificationUnreadDot, state.hasNotifications {
            Text("\(state.unreadCount) Alert\(state.unreadCount == 1 ? "" : "s")")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.white.opacity(0.88))
                .lineLimit(1)
        }
    }

    @ViewBuilder private var leftEar: some View {
        if let media = state.compactMedia {
            let artSize: CGFloat = geo.hasNotch ? 20 : 18
            ZStack(alignment: .bottomTrailing) {
                ArtworkView(image: media.artwork, size: artSize, radius: 5, fallbackIcon: media.icon)
                if media.artwork != nil {
                    Image(nsImage: media.icon)
                        .resizable()
                        .interpolation(.high)
                        .frame(width: 9, height: 9)
                        .background(Color.black, in: Circle().inset(by: -1))
                        .offset(x: 2, y: 2)
                }
            }
        } else if let sticky = state.stickyActivity {
            if let image = sticky.image {
                Image(nsImage: image).resizable().frame(width: 18, height: 18)
            } else {
                earGlyph(sticky.symbol, sticky.tint)
            }
        } else if timer.isRunning {
            TimerRing(progress: timer.progress, size: 16, lineWidth: 2.5)
        } else if status.focusName != nil {
            earGlyph("moon.fill", UI.focus)
        } else if status.micInUse {
            earGlyph("mic.fill", UI.mic)
        } else if status.cameraInUse {
            earGlyph("video.fill", UI.camera)
        } else if AppSettings.shared.notificationUnreadDot, state.hasNotifications {
            earGlyph("bell.badge.fill", UI.danger)
        }
    }

    @ViewBuilder private var rightEar: some View {
        if let media = state.compactMedia {
            if state.mediaHover == .playback && geo.displayID == state.activeDisplayID {
                Image(systemName: media.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .accessibilityLabel(media.isPlaying ? "Pause" : "Play")
                    .accessibilityAddTraits(.isButton)
                    .accessibilityAction { state.mediaController.togglePlayPause() }
            } else {
                LevelMeter(playing: media.isPlaying, tint: ArtworkPalette.color(for: media.artwork) ?? .white)
            }
        } else if let sticky = state.stickyActivity {
            ActivityRing(progress: sticky.progress, tint: sticky.tint, size: 16)
                .help(sticky.title + (sticky.subtitle.isEmpty ? "" : " · " + sticky.subtitle))
        } else if timer.isRunning {
            Text(timer.display)
                .font(UI.numeral(9.5))
                .foregroundStyle(UI.timer)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        } else if status.micInUse || status.cameraInUse || status.focusName != nil {
            HStack(spacing: 4) {
                if status.micInUse { Circle().fill(UI.mic).frame(width: 7, height: 7) }
                if status.cameraInUse { Circle().fill(UI.camera).frame(width: 7, height: 7) }
                if status.focusName != nil {
                    Image(systemName: "moon.fill").font(.system(size: 8.5, weight: .semibold)).foregroundStyle(UI.focus)
                }
            }
        } else if AppSettings.shared.notificationUnreadDot, state.hasNotifications {
            Text(state.unreadCount > 9 ? "9+" : "\(state.unreadCount)")
                .font(.system(size: 9, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.white)
                .padding(.horizontal, 5.5)
                .frame(minWidth: 16, minHeight: 16)
                .background(UI.danger, in: Capsule())
        }
    }

    private func earGlyph(_ symbol: String, _ tint: Color) -> some View {
        Image(systemName: symbol).font(.system(size: 11, weight: .semibold)).foregroundStyle(tint)
    }
}

/// Mic / Camera / Focus / Awake chips for the hover row. Full labels when there is room for them,
/// icon-only when three or more are lit, so a label like "Do Not Disturb" is never cut short.
struct IndicatorStrip: View {
    @ObservedObject var status: SystemStatus
    @ObservedObject var caffeine: Caffeine
    var quiet = false

    private struct Indicator: Identifiable {
        let id: String      // symbol
        let text: String
        let tint: Color
    }

    private var indicators: [Indicator] {
        var out: [Indicator] = []
        if status.micInUse { out.append(Indicator(id: "mic.fill", text: "Mic", tint: UI.mic)) }
        if status.cameraInUse { out.append(Indicator(id: "video.fill", text: "Camera", tint: UI.camera)) }
        if let f = status.focusName { out.append(Indicator(id: "moon.fill", text: f, tint: UI.focus)) }
        if quiet { out.append(Indicator(id: "bell.slash.fill", text: "Quiet", tint: .white)) }
        if caffeine.isOn { out.append(Indicator(id: "cup.and.saucer.fill", text: "Awake", tint: UI.mic)) }
        return out
    }

    var body: some View {
        let items = indicators
        HStack(spacing: 5) {
            ForEach(items) { item in
                // Quiet gives up its label first, so the clock beside it keeps its line.
                StatusPill(symbol: item.id, text: item.text, tint: item.tint,
                           iconOnly: items.count > 2 || (items.count > 1 && item.id == "bell.slash.fill"))
            }
        }
    }
}

// MARK: - Surface layout, continuous geometry, and transitions

/// Tags each state's content so `IslandSurfaceLayout` sizes itself to the active branch only.
private struct SurfaceBranchKey: LayoutValueKey {
    static let defaultValue: IslandBranchID? = nil
}

/// Preserves each branch's intended target width so internal content never reflows or squishes
/// while the morphing container springs between compact and expanded dimensions.
private struct SurfaceTargetWidthKey: LayoutValueKey {
    static let defaultValue: CGFloat? = nil
}

/// Stacks every state's content from the top (outgoing and incoming overlap smoothly inside the
/// clipped surface during transitions) while measuring and placing each branch at its target width.
struct IslandSurfaceLayout: Layout {
    var branch: IslandBranchID

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let current = subviews.last(where: { $0[SurfaceBranchKey.self] == branch }) ?? subviews.last else {
            return .zero
        }
        let targetWidth = current[SurfaceTargetWidthKey.self] ?? proposal.width
        let size = current.sizeThatFits(ProposedViewSize(width: targetWidth, height: proposal.height))
        return CGSize(width: proposal.width ?? size.width, height: size.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for sub in subviews {
            let targetWidth = sub[SurfaceTargetWidthKey.self] ?? bounds.width
            sub.place(
                at: CGPoint(x: bounds.midX, y: bounds.minY),
                anchor: .top,
                proposal: ProposedViewSize(width: targetWidth, height: proposal.height)
            )
        }
    }
}

/// Drives macOS 26+ `NSGlassEffectView` corner radius, shoulder padding, and opacity on every
/// SwiftUI animation tick so refractive glass stays unmasked and locked to `IslandSurfaceShape`.
private struct AnimatableGlassBackdrop: View, Animatable {
    var cornerRadius: CGFloat
    var alpha: CGFloat
    var shoulder: CGFloat
    var tintColor: NSColor?

    var animatableData: AnimatablePair<CGFloat, AnimatablePair<CGFloat, CGFloat>> {
        get { AnimatablePair(cornerRadius, AnimatablePair(alpha, shoulder)) }
        set {
            cornerRadius = newValue.first
            alpha = newValue.second.first
            shoulder = newValue.second.second
        }
    }

    var body: some View {
        let clampedRadius = max(0, cornerRadius)
        let clampedAlpha = min(1, max(0, alpha))
        let clampedShoulder = max(0, shoulder)
        if #available(macOS 26.0, *) {
            IslandGlassBackdrop(
                material: .popover,
                cornerRadius: clampedRadius,
                tintColor: tintColor,
                alpha: clampedAlpha
            )
            .padding(.horizontal, clampedShoulder)
        } else {
            IslandGlassBackdrop(
                material: .popover,
                cornerRadius: clampedRadius,
                tintColor: tintColor,
                alpha: clampedAlpha
            )
            .clipShape(IslandSurfaceShape(radius: clampedRadius, shoulder: clampedShoulder))
        }
    }
}

private extension View {
    /// Marks the root of one state's content with its stable branch identity, fixed target layout
    /// width (so internal widgets never compress or reflow while the outer shell morphs), and
    /// synchronized reveal/retreat choreography.
    func islandBranch(_ branch: IslandBranchID, targetWidth: CGFloat, reduceMotion: Bool) -> some View {
        let transition = AnyTransition.islandContent(reduceMotion: reduceMotion,
                                                     compact: branch == .collapsed || branch == .compact)
        return frame(width: targetWidth)
            .layoutValue(key: SurfaceBranchKey.self, value: branch)
            .layoutValue(key: SurfaceTargetWidthKey.self, value: targetWidth)
            .transition(transition)
    }
}

/// Shared tangent-continuous cubic Bezier geometry builder powering the island fill, content clip,
/// perimeter rim stroke, and even-odd inverse shadow cutout mask so every layer stays aligned to
/// subpixel precision through spring overshoot and morphing.
enum IslandSurfaceGeometry {
    /// Quarter-circle cubic Bezier handle factor (`4/3 * (sqrt(2) - 1)`).
    private static let circleHandle: CGFloat = 0.5522847498
    /// Continuous-corner superellipse handle factor matching Apple's curved shell optics.
    private static let continuousHandle: CGFloat = 0.625
    /// Concave top-shoulder handle tension for smooth bezel attachment.
    private static let shoulderTension: CGFloat = 0.58

    static func path(in rect: CGRect, radius: CGFloat, shoulder: CGFloat, inset: CGFloat = 0, closed: Bool = true) -> Path {
        let safeRect = rect.standardized
        guard safeRect.width > 0.25, safeRect.height > 0.25 else { return Path() }

        let safeRadius = max(0, radius)
        let safeShoulder = max(0, shoulder)

        if safeShoulder <= 0.001 {
            let clamped = min(safeRadius, min(safeRect.width, safeRect.height) / 2)
            return RoundedRectangle(cornerRadius: clamped, style: .continuous)
                .inset(by: inset)
                .path(in: safeRect)
        }

        let usableW = max(0, safeRect.width - inset * 2)
        let s = max(0, min(safeShoulder, usableW / 6, safeRect.height / 3))
        let leftEdge = safeRect.minX + inset
        let rightEdge = safeRect.maxX - inset
        let innerMinX = leftEdge + s
        let innerMaxX = rightEdge - s
        let topY = safeRect.minY
        let bottomY = safeRect.maxY - inset
        let innerWidth = max(0, innerMaxX - innerMinX)
        let verticalSpan = max(0, bottomY - (topY + s))

        let r = max(0, min(safeRadius - inset, innerWidth / 2, verticalSpan))
        // Continuous corner lead-in smoothly blends from circular arc (compact pills) to Apple-like
        // superellipse corners (expanded panels) while remaining strictly bounded during overshoot.
        let lead = min(r * 1.12, innerWidth / 2, verticalSpan)
        let blend = r > 0.001 ? min(1, max(0, (lead / r - 1.0) / 0.12)) : 0
        let cornerTension = circleHandle + (continuousHandle - circleHandle) * blend
        let cornerHandle = lead * (1 - cornerTension)
        let shoulderHandleX = s * shoulderTension
        let shoulderHandleY = s * (1 - shoulderTension)

        var p = Path()
        p.move(to: CGPoint(x: leftEdge, y: topY))
        // Top-left concave shoulder (horizontal bezel tangent -> vertical wall tangent)
        p.addCurve(
            to: CGPoint(x: innerMinX, y: topY + s),
            control1: CGPoint(x: leftEdge + shoulderHandleX, y: topY),
            control2: CGPoint(x: innerMinX, y: topY + shoulderHandleY)
        )
        // Left vertical edge
        p.addLine(to: CGPoint(x: innerMinX, y: bottomY - lead))
        // Bottom-left tangent-continuous corner
        p.addCurve(
            to: CGPoint(x: innerMinX + lead, y: bottomY),
            control1: CGPoint(x: innerMinX, y: bottomY - cornerHandle),
            control2: CGPoint(x: innerMinX + cornerHandle, y: bottomY)
        )
        // Bottom horizontal edge
        p.addLine(to: CGPoint(x: innerMaxX - lead, y: bottomY))
        // Bottom-right tangent-continuous corner (exact horizontal mirror)
        p.addCurve(
            to: CGPoint(x: innerMaxX, y: bottomY - lead),
            control1: CGPoint(x: innerMaxX - cornerHandle, y: bottomY),
            control2: CGPoint(x: innerMaxX, y: bottomY - cornerHandle)
        )
        // Right vertical edge
        p.addLine(to: CGPoint(x: innerMaxX, y: topY + s))
        // Top-right concave shoulder (exact horizontal mirror)
        p.addCurve(
            to: CGPoint(x: rightEdge, y: topY),
            control1: CGPoint(x: innerMaxX, y: topY + shoulderHandleY),
            control2: CGPoint(x: rightEdge - shoulderHandleX, y: topY)
        )
        if closed { p.closeSubpath() }
        return p
    }
}

/// The continuous island surface: flush with the top bezel with tangent-continuous concave top
/// shoulders and smooth rounded bottom corners matching the MacBook Pro notch silhouette.
struct IslandSurfaceShape: Shape {
    var radius: CGFloat
    var shoulder: CGFloat = 6

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(radius, shoulder) }
        set { radius = newValue.first; shoulder = newValue.second }
    }

    func path(in rect: CGRect) -> Path {
        IslandSurfaceGeometry.path(in: rect, radius: radius, shoulder: shoulder, inset: 0, closed: true)
    }
}

/// Even-odd outer mask synchronized via `animatableData` with `IslandSurfaceShape` so translucent
/// Liquid Glass panels cast a clean ambient drop shadow without dark backing or corner halos.
struct InverseIslandShadowMask: Shape {
    var radius: CGFloat
    var shoulder: CGFloat = 6
    var outset: CGFloat = 64

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(radius, shoulder) }
        set { radius = newValue.first; shoulder = newValue.second }
    }

    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.addRect(rect.insetBy(dx: -outset, dy: -outset))
        p.addPath(IslandSurfaceGeometry.path(in: rect, radius: radius, shoulder: shoulder, inset: 0, closed: true))
        return p
    }
}

/// Open-top perimeter path for stroking only the visible side and bottom curves without drawing
/// a seam along the top screen bezel.
struct IslandSurfaceBorderShape: Shape {
    var radius: CGFloat
    var shoulder: CGFloat = 6

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(radius, shoulder) }
        set { radius = newValue.first; shoulder = newValue.second }
    }

    func path(in rect: CGRect) -> Path {
        IslandSurfaceGeometry.path(in: rect, radius: radius, shoulder: shoulder, inset: 0.5, closed: false)
    }
}

struct BatteryBadge: View {
    @ObservedObject var status: SystemStatus

    var body: some View {
        let info = status.battery
        if info.hasInternalBattery {
            Button {
                PrivacyPane.open(PrivacyPane.battery)
            } label: {
                HStack(spacing: 5) {
                    BatteryGauge(percent: info.percent, state: info.powerState, tint: info.gaugeTint(), width: 19)
                    Text("\(info.percent)%")
                        .font(UI.numeral(10.5))
                        .monospacedDigit()
                        .foregroundStyle(UI.primaryText)
                }
                .padding(.horizontal, 8)
                .frame(height: 24)
                .background(UI.glassControlGradient(hovering: false), in: Capsule())
                .overlay(Capsule().strokeBorder(UI.controlEdge, lineWidth: 0.6))
            }
            .buttonStyle(MonoPressableButtonStyle())
            .accessibilityLabel("Battery Settings")
            .accessibilityValue("\(info.percent)%, \(info.powerState.rawValue)")
            .help(tooltip(for: info))
        }
    }

    private func tooltip(for info: Battery.Info) -> String {
        var parts = ["\(info.powerState.rawValue) · \(info.percent)%"]
        if !info.detailText.isEmpty { parts.append(info.detailText) }
        if let maxCap = info.maxCapacityPercent {
            if let cyc = info.cycleCount {
                parts.append("Health \(maxCap)% (\(cyc) cycles)")
            } else {
                parts.append("Health \(maxCap)%")
            }
        }
        return parts.joined(separator: " · ")
    }

}

/// Minimal monochrome glanceable footer shown inside the Hover Island when no media/timer/calendar
/// card is active: observes live CoreAudio state for instant mute feedback and 1-click Control Center access.
private struct HoverQuickStrip: View {
    @ObservedObject var volume: VolumeController
    let onOpenControlCenter: () -> Void
    @State private var volumeHovering = false

    var body: some View {
        VStack(spacing: 7) {
            HairlineDivider()
            HStack(spacing: 8) {
                Button {
                    Feedback.tap()
                    volume.toggleMute(showHUD: false)
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: volume.isMuted ? "speaker.slash.fill" : volume.deviceSymbol)
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(volume.isMuted ? UI.semanticCritical : UI.secondaryText)
                        Text(volume.deviceName)
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(volumeHovering ? UI.primaryText : UI.secondaryText)
                            .lineLimit(1)
                        Text("·")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(UI.tertiaryText)
                        Text(volume.isMuted ? "Muted" : "\(Int((volume.effectiveVolume * 100).rounded()))%")
                            .font(.system(size: 10, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(volume.isMuted ? UI.semanticCritical : UI.primaryText.opacity(0.88))
                    }
                    .padding(.horizontal, 8)
                    .frame(height: 22)
                    .background(UI.glassTileGradient(active: false, hovering: volumeHovering), in: Capsule())
                    .overlay(
                        Capsule().strokeBorder(
                            volumeHovering ? UI.controlHoverEdge : UI.controlEdge,
                            lineWidth: 0.6
                        )
                    )
                    .contentShape(Capsule())
                }
                .buttonStyle(MonoPressableButtonStyle())
                .onHover { volumeHovering = $0 }
                .animation(UI.smoothTransition, value: volumeHovering)
                .help(volume.isMuted ? "Unmute \(volume.deviceName)" : "Mute \(volume.deviceName)")

                Spacer(minLength: 4)

                PillButton(
                    title: "Control Center",
                    symbol: "chevron.down",
                    small: true,
                    help: "Expand full Control Center",
                    action: onOpenControlCenter
                )
            }
        }
    }
}
