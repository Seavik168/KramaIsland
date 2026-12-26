import SwiftUI
import XCTest
@testable import KramaIsland

/// Opt-in integration check for the actual AppKit-hosted island. See architecture/home-audit.md.
/// Runs without starting the app delegate, global shortcut monitors or hardware watchers.
final class RenderReviewTests: XCTestCase {
    @MainActor
    func testHomeLayoutsAndPrivateNoteRouting() throws {
        guard let path = ProcessInfo.processInfo.environment["ISLAND_REVIEW_PATH"],
              ProcessInfo.processInfo.environment["KRAMAISLAND_DEMO"] == "1" else {
            throw XCTSkip("Run the opt-in demo capture described in architecture/home-audit.md")
        }
        let directory = URL(fileURLWithPath: path, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        _ = NSApplication.shared
        let defaults = UserDefaults.standard
        let original = defaults.volatileDomain(forName: UserDefaults.argumentDomain)
        defer { defaults.setVolatileDomain(original, forName: UserDefaults.argumentDomain) }

        func set(_ width: Int, _ widgets: [HomeWidget] = [.media, .timer, .system, .notes],
                 seasonal: Bool = false, compact: Bool = true, dock: String = "icons",
                 translucent: Bool = true) {
            defaults.setVolatileDomain(["islandWidth": width, "islandHeight": 244, "islandDisplaySizesJSON": "",
                                        "shadeStartTab": "home", "showWidgetsOnHover": true,
                                        "islandShadow": true, "airDropEnabled": true, "openOnHover": true,
                                        "compactDockStyle": dock, "clipboardEnabled": true, "pinnedShortcuts": [],
                                        "hidePlayerInFront": false, "hidePausedPlayer": false,
                                        "compactDock": compact, "translucentShade": translucent, "mediaEnabled": true,
                                        "calendarEnabled": true, "timerEnabled": true, "shelfEnabled": true,
                                        "notificationsEnabled": true, "homeFocusMinutes": 10, "homeBreakSelected": false,
                                        "haptics": false, "christmasThemeEnabled": seasonal,
                                        "timerLiveActivityEnabled": false, "downloadLiveActivityEnabled": false,
                                        "homeWidgetOrder": widgets.map(\.rawValue)], forName: UserDefaults.argumentDomain)
            AppSettings.shared.objectWillChange.send()
        }
        set(1024, HomeWidget.defaults)
        let state = IslandState()
        state.timer.onActivityChange = { _ in }
        let id = state.activeDisplayID
        // Only this simulated screen hosts a panel. Don't retarget it if the real
        // pointer crosses to another display while the offscreen test is running.
        state.managedDisplayIDs = [id]
        let frame = CGRect(x: 0, y: 0, width: 1512, height: 982)
        state.geometries[id] = NotchGeometry(displayID: id, frame: frame, visibleFrame: frame, safeTop: 32,
                                            cameraWidth: 185, builtInTouch: false, placement: "edge")
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1160, height: 680), styleMask: [.borderless],
                              backing: .buffered, defer: false)
        window.isOpaque = false
        window.ignoresMouseEvents = true
        window.setFrameOrigin(NSPoint(x: -40000, y: -40000))
        window.alphaValue = 0.01
        window.orderFrontRegardless()
        defer { window.orderOut(nil) }
        window.backgroundColor = .clear
        window.appearance = NSAppearance(named: .darkAqua)
        // A light desktop makes shell clipping, dock spacing and shadows visible in the review.
        let host = NSHostingView(rootView: NotchView(state: state, displayID: id)
            .background(LinearGradient(colors: [Color(red: 0.83, green: 0.89, blue: 0.96),
                                                Color(red: 0.74, green: 0.80, blue: 0.88)],
                                       startPoint: .topLeading, endPoint: .bottomTrailing)))
        host.sizingOptions = []
        window.contentView = host

        func write(_ rep: NSBitmapImageRep, named name: String) throws {
            let data = try XCTUnwrap(rep.representation(using: .png, properties: [:]))
            try data.write(to: directory.appending(path: name + ".png"), options: .atomic)
        }

        func capture(_ name: String) throws {
            RunLoop.main.run(until: Date().addingTimeInterval(0.55))
            host.layoutSubtreeIfNeeded()
            let initial = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: initial)
            RunLoop.main.run(until: Date().addingTimeInterval(0.28))
            host.layoutSubtreeIfNeeded()
            let size = state.renderedSurfaceSize(for: id)
            let geometry = state.geometry(for: id)
            XCTAssertEqual(state.activeDisplayID, id, name)
            if state.isShadeOpen { XCTAssertEqual(state.layout(for: id).mode, .shade, name) }
            XCTAssertEqual(size.width, state.layout(for: id).surfaceWidth(geometry), accuracy: 1, name)
            XCTAssertGreaterThanOrEqual(size.height, geometry.contentInset, name)
            XCTAssertLessThan(size.height, host.bounds.height, name)
            let width = min(size.width + 96, host.bounds.width)
            let height = min(size.height + 32, host.bounds.height)
            let rect = CGRect(x: (host.bounds.width - width) / 2,
                              y: host.isFlipped ? 0 : host.bounds.height - height,
                              width: width, height: height).integral
            let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: rect))
            host.cacheDisplay(in: rect, to: rep)
            try write(rep, named: name)
        }
        func noteField(_ view: NSView) -> NSTextView? {
            if let field = view as? NSTextView, field.accessibilityLabel() == "Quick note" { return field }
            for child in view.subviews {
                if let match = noteField(child) { return match }
            }
            return nil
        }

        state.openShade(tab: .home)
        try capture("default")
        XCTAssertEqual(state.renderedSurfaceSize(for: id).height, 213, accuracy: 1)
        state.timer.openStopwatch()
        try capture("stopwatch")
        state.timer.showStopwatch = false
        state.timer.stopwatch = IslandStopwatch()
        state.openShade(tab: .music)
        try capture("music-empty")
        state.openShade(tab: .shelf)
        try capture("tray-empty")
        state.openShade(tab: .agents)
        try capture("agents-empty")
        state.agentFeed.receive(.codex, stage: .usingTool, session: "a1b2c3d4e5f60718", tool: "Bash", project: "KramaIsland")
        state.agentFeed.receive(.claude, stage: .finishedTool, session: "f0e1d2c3b4a59687", tool: "Read", project: "KramaIsland")
        state.agentFeed.receive(.claude, stage: .stopped, session: "f0e1d2c3b4a59687", project: "KramaIsland")
        try capture("agents-active")
        state.openShade(tab: .terminal)
        try capture("terminal")
        state.closeShade()
        state.activities.show(LiveActivity(id: "timer.done", kind: .timer, symbol: "timer", title: "Timer finished",
                                           subtitle: "10 min", progress: nil, tint: UI.timer, duration: 60))
        try capture("timer-finished")
        state.activities.dismiss(id: "timer.done")
        XCTAssertNil(IslandTerminal.shared.view)
        set(532)
        state.openShade(tab: .home)
        try capture("idle")
        XCTAssertTrue(state.notes.notes.isEmpty)
        let field = try XCTUnwrap(noteField(host))
        field.insertText("Sample", replacementRange: NSRange(location: 0, length: 0))
        XCTAssertEqual(state.notes.selected?.body, "Sample")
        field.setSelectedRange(NSRange(location: 0, length: 6))
        let selection = NoteSelection()
        selection.field = field
        selection.wrap("**")
        XCTAssertEqual(state.notes.selected?.body, "**Sample**")
        XCTAssertEqual(field.selectedRange(), NSRange(location: 2, length: 6))
        state.notes.deleteSelected()
        state.seedDemo()
        try capture("active")
        XCTAssertEqual(noteField(host)?.string, state.notes.selected?.body)
        let activeNote = try XCTUnwrap(state.notes.selected)
        state.notes.select(try XCTUnwrap(state.notes.notes.last))
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        XCTAssertEqual(noteField(host)?.string, "Weekend ideas")
        state.notes.select(activeNote)
        state.timer.reset()
        try capture("home")
        XCTAssertEqual(noteField(host)?.string, activeNote.body)
        let homeHeight = state.renderedSurfaceSize(for: id).height
        set(436)
        state.objectWillChange.send()
        try capture("minimum")
        set(1024, HomeWidget.defaults)
        state.objectWillChange.send()
        try capture("desk")
        state.openShade(tab: .music)
        try capture("music")
        state.musicSubtitlesOpen = true
        state.objectWillChange.send()
        try capture("music-subtitles")
        state.musicSubtitlesExpanded = true
        state.objectWillChange.send()
        try capture("music-subtitles-expanded")
        state.musicSubtitlesExpanded = false
        state.musicSubtitlesOpen = false
        state.objectWillChange.send()
        state.openShade(tab: .shelf)
        state.shelf.togglePin(try XCTUnwrap(state.shelf.items.first))
        try capture("tray")
        set(360)
        state.objectWillChange.send()
        try capture("tray-small")
        state.openShade(tab: .music)
        try capture("music-small")
        state.openShade(tab: .notifications)
        try capture("messages-small")
        XCTAssertEqual(state.visibleRecent.filter { $0.category == .message }.count, 2)
        XCTAssertTrue(state.visibleRecent.allSatisfy { $0.id.hasPrefix("demo.") })
        set(544)
        state.openShade(tab: .notifications)
        state.objectWillChange.send()
        try capture("inbox")
        set(544, translucent: false)
        state.objectWillChange.send()
        try capture("inbox-normal")
        set(544, translucent: true)
        state.closeShade()
        RunLoop.main.run(until: Date().addingTimeInterval(0.45))
        state.presentBannerOnly(NotchNotification(
            id: "demo.banner.otp",
            bundleID: "com.apple.MobileSMS",
            appName: "Messages",
            title: "Apple ID Verification",
            subtitle: "",
            body: "Your sign-in verification code is 482910. Never share this code.",
            date: Date()
        ))
        RunLoop.main.run(until: Date().addingTimeInterval(0.35))
        try capture("notification-banner")
        state.dismissBanner()
        RunLoop.main.run(until: Date().addingTimeInterval(0.35))
        set(360)
        state.openShade(tab: .agents)
        try capture("agents-small")
        set(1024, [.shortcuts, .clipboard, .messages, .mirror], dock: "labels")
        state.openShade(tab: .home)
        state.objectWillChange.send()
        try capture("additional-widgets")
        set(1024, HomeWidget.defaults, dock: "hidden")
        state.objectWillChange.send()
        try capture("dock-hidden")
        XCTAssertEqual(state.layout(for: id).dockInset, 0)
        set(920)
        state.openShade(tab: .home)
        state.objectWillChange.send()
        try capture("strip")
        XCTAssertEqual(state.renderedSurfaceSize(for: id).height, 213, accuracy: 1)
        let dockWidth = try XCTUnwrap(state.dockWidths[id])
        XCTAssertEqual(dockWidth, 234, accuracy: 2)
        XCTAssertEqual(noteField(host)?.string, state.notes.selected?.body)
        XCTAssertLessThan(state.renderedSurfaceSize(for: id).height, homeHeight)
        try capture("theme-liquid-glass")
        set(920, translucent: false)
        state.objectWillChange.send()
        try capture("theme-normal")
        set(532, translucent: false)
        state.openShade(tab: .controls)
        state.objectWillChange.send()
        try capture("theme-normal-controls")
        set(532, translucent: true)
        state.openShade(tab: .controls)
        state.objectWillChange.send()
        try capture("theme-liquid-glass-controls")
        set(920, translucent: true)
        state.openShade(tab: .controls)
        state.objectWillChange.send()
        try capture("controls-strip")
        XCTAssertGreaterThan(try XCTUnwrap(state.dockWidths[id]), dockWidth)
        state.openShade(tab: .calendar)
        try capture("calendar-strip")
        state.openShade(tab: .notes)
        try capture("notes-strip")
        set(532, compact: false)
        state.openShade(tab: .home)
        try capture("full-dock")
        set(532)
        state.editWidgets()
        XCTAssertTrue(state.editingWidgets)
        try capture("edit")
        state.openShade(tab: .tasks)
        XCTAssertFalse(state.editingWidgets)
        try capture("tasks")
        state.openShade(tab: .home)
        set(360)
        state.objectWillChange.send()
        try capture("narrow")
        set(920, HomeWidget.allCases)
        state.objectWillChange.send()
        try capture("wide")
        set(532, seasonal: true)
        state.objectWillChange.send()
        try capture("seasonal")
        set(532)
        state.closeShade()
        state.isExpanded = true
        try capture("hover")
        XCTAssertEqual(state.renderedSurfaceSize(for: id).height, homeHeight, accuracy: 1)
        XCTAssertNil(noteField(host))
        state.isExpanded = false
        RunLoop.main.run(until: Date().addingTimeInterval(0.45))
        XCTAssertEqual(state.layout(for: id).mode, .compact)
        state.setMediaHover(.artwork, on: id)
        try capture("artwork-hover")
        XCTAssertGreaterThan(state.renderedSurfaceSize(for: id).height, state.geometry.notchHeight)
        state.setMediaHover(.playback, on: id)
        try capture("playback-hover")
        XCTAssertEqual(state.renderedSurfaceSize(for: id).height, state.geometry.notchHeight, accuracy: 1)
        state.openShade(tab: .calendar)
        XCTAssertNil(state.mediaHover)
        try capture("calendar")
        state.openShade(tab: .controls)
        try capture("controls")
        state.createQuickNote()
        let note = try XCTUnwrap(state.notes.selected)
        let script = "Welcome to KramaIsland. Today we’ll walk through the new Home view, start a focus session and organize a few tasks.\n\nLet’s begin with the widgets you use every day."
        state.notes.update(id: note.id, title: "Walkthrough", body: script)
        try capture("notes")
        set(360)
        state.objectWillChange.send()
        try capture("notes-small")
        state.closeShade()
        RunLoop.main.run(until: Date().addingTimeInterval(0.45))
        set(532)
        state.objectWillChange.send()
        RunLoop.main.run(until: Date().addingTimeInterval(0.45))
        state.closeShade()
        state.openShade()
        XCTAssertEqual(state.shadeTab, .home)
        state.openShade(tab: .shelf)
        XCTAssertEqual(state.shadeTab, .shelf)
        state.openShade(tab: .controls)
        state.showMirror = true
        state.openShade(tab: .home)
        XCTAssertFalse(state.showMirror)
        state.closeShade()
        let prompterHost = NSHostingView(rootView: NotePrompter(script: script, close: {}).frame(width: 510).background(Color.black))
        window.contentView = prompterHost
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        let bounds = prompterHost.bounds
        let rep = try XCTUnwrap(prompterHost.bitmapImageRepForCachingDisplay(in: bounds))
        prompterHost.cacheDisplay(in: bounds, to: rep)
        try write(rep, named: "prompter")

        func captureCard<Content: View>(_ view: Content, name: String) throws {
            let panel = NSHostingView(rootView: view)
            window.contentView = panel
            RunLoop.main.run(until: Date().addingTimeInterval(0.2))
            let bitmap = try XCTUnwrap(panel.bitmapImageRepForCachingDisplay(in: panel.bounds))
            panel.cacheDisplay(in: panel.bounds, to: bitmap)
            try write(bitmap, named: name)
        }
        let sample = Data(#"{"hook_event_name":"PermissionRequest","tool_input":{"command":"echo sample"},"tool_name":"Bash","cwd":"/tmp"}"#.utf8)
        let review = AgentReview(request: try XCTUnwrap(AgentRequest(provider: .codex, input: sample)))
        try captureCard(AgentReviewCard(review: review).frame(width: 580, height: 168), name: "review-locked")
        set(532, translucent: false)
        try captureCard(AgentReviewCard(review: review).frame(width: 580, height: 168), name: "review-locked-normal")
        set(532, translucent: true)
        XCTAssertFalse(review.unlocked)
        try captureCard(AgentActivity(feed: state.agentFeed).frame(width: 320).padding(10).background(Color.black),
                        name: "session-activity")
        try captureCard(AgentWorkspace(feed: state.agentFeed, initialPage: .connect).frame(width: 508).padding(10).background(Color.black),
                        name: "agents-connect")
        var chartSettings = defaults.volatileDomain(forName: UserDefaults.argumentDomain)
        chartSettings["minimalIndicators"] = true
        chartSettings["agentPlotParticles"] = false
        let week = AgentFeed()
        for (index, count) in [2, 9, 6, 12, 1, 4, 8].enumerated() {
            let date = try XCTUnwrap(Calendar.current.date(byAdding: .day, value: index - 6, to: Date()))
            for _ in 0..<count { week.receive(.codex, stage: .finishedTool, now: date) }
            week.receive(.codex, stage: .stopped, now: date)
        }
        for style in AgentPlotStyle.allCases {
            chartSettings["agentPlotStyle"] = style.rawValue
            defaults.setVolatileDomain(chartSettings, forName: UserDefaults.argumentDomain)
            try captureCard(AgentWeekChart(usage: week.usage).frame(width: 288).padding(10).background(Color.black),
                            name: "activity-" + style.rawValue)
        }
        let brightness = LiveActivity(id: "display.brightness", kind: .volume, symbol: "sun.max.fill",
                                      title: "Brightness", subtitle: "75%", progress: 0.75, tint: .yellow, duration: 1.4)
        try captureCard(ActivityHUD(activity: brightness).frame(width: 280).background(Color.black), name: "brightness")
        set(532)
        let sampleAlert = SecurityAlert(
            id: "review-security-alert",
            timestamp: Date(),
            severity: .critical,
            category: .fileThreat,
            title: "Suspicious Installer Blocked",
            subtitle: "Unsigned script bundle attempting hidden persistence in ~/Library/LaunchAgents.",
            details: "Review sample",
            targetPath: FileManager.default.temporaryDirectory.path,
            sha256: nil,
            sourceApp: "Safari",
            indicators: ["Unsigned Binary", "LaunchAgent Hook", "Obfuscated Shell"]
        )
        let alertView = SecurityAlertIslandView(engine: state.security, alert: sampleAlert)
            .frame(width: 444)
            .background(
                LinearGradient(
                    colors: [UI.glassObsidianTop, UI.glassObsidianMid, UI.glassObsidianBottom],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(
                        LinearGradient(colors: [UI.semanticCritical.opacity(0.62), UI.semanticCritical.opacity(0.18)], startPoint: .top, endPoint: .bottom),
                        lineWidth: 0.95
                    )
            )
            .padding(10)
        let alertHost = NSHostingView(rootView: alertView)
        let alertSize = alertHost.fittingSize
        alertHost.frame = NSRect(origin: .zero, size: alertSize)
        window.contentView = alertHost
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        let alertRep = try XCTUnwrap(alertHost.bitmapImageRepForCachingDisplay(in: alertHost.bounds))
        alertHost.cacheDisplay(in: alertHost.bounds, to: alertRep)
        try write(alertRep, named: "security-alert")

        let previousTab = SettingsRouter.shared.tab
        defer { SettingsRouter.shared.tab = previousTab }
        for tab in ["general", "notifications", "agents", "modules", "permissions"] {
            SettingsRouter.shared.tab = tab
            try captureCard(SettingsView().frame(width: 880, height: 660), name: "settings-\(tab)")
        }
    }
}
