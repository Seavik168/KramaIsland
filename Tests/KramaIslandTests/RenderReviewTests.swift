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

        func set(_ width: Int, _ widgets: [HomeWidget] = HomeWidget.defaults, locked: Bool = false, seasonal: Bool = false) {
            defaults.setVolatileDomain(["islandWidth": width, "islandHeight": 244, "islandDisplaySizesJSON": "",
                                        "shadeStartTab": "home", "faceScanEnabled": true,
                                        "haptics": false, "faceScanPrivacyLock": locked, "christmasThemeEnabled": seasonal,
                                        "timerLiveActivityEnabled": false, "downloadLiveActivityEnabled": false,
                                        "homeWidgetOrder": widgets.map(\.rawValue)], forName: UserDefaults.argumentDomain)
        }
        set(532)
        let state = IslandState()
        state.timer.onActivityChange = { _ in }
        let id = state.activeDisplayID
        let frame = CGRect(x: 0, y: 0, width: 1512, height: 982)
        state.geometries[id] = NotchGeometry(displayID: id, frame: frame, visibleFrame: frame, safeTop: 32,
                                            cameraWidth: 185, builtInTouch: false, placement: "edge")
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1000, height: 680), styleMask: [.borderless],
                              backing: .buffered, defer: false)
        window.isOpaque = false
        window.ignoresMouseEvents = true
        window.setFrameOrigin(NSPoint(x: -40000, y: -40000))
        window.alphaValue = 0.01
        window.orderFrontRegardless()
        defer { window.orderOut(nil) }
        window.backgroundColor = .clear
        window.appearance = NSAppearance(named: .darkAqua)
        let host = NSHostingView(rootView: NotchView(state: state, displayID: id))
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
            XCTAssertEqual(size.width, state.layout(for: id).surfaceWidth(geometry), accuracy: 1, name)
            XCTAssertGreaterThan(size.height, geometry.contentInset, name)
            XCTAssertLessThan(size.height, host.bounds.height, name)
            let rect = CGRect(x: (host.bounds.width - size.width) / 2,
                              y: host.isFlipped ? 0 : host.bounds.height - size.height,
                              width: size.width, height: size.height).integral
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
        set(920)
        state.objectWillChange.send()
        try capture("strip")
        XCTAssertEqual(state.renderedSurfaceSize(for: id).height, 191, accuracy: 1)
        let dockWidth = try XCTUnwrap(state.dockWidths[id])
        XCTAssertTrue((200...310).contains(dockWidth))
        XCTAssertEqual(noteField(host)?.string, state.notes.selected?.body)
        XCTAssertLessThan(state.renderedSurfaceSize(for: id).height, homeHeight)
        state.openShade(tab: .controls)
        try capture("controls-strip")
        XCTAssertGreaterThan(try XCTUnwrap(state.dockWidths[id]), dockWidth)
        state.openShade(tab: .calendar)
        try capture("calendar-strip")
        state.openShade(tab: .notes)
        try capture("notes-strip")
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
        set(532, locked: true, seasonal: true)
        state.objectWillChange.send()
        try capture("private")
        XCTAssertNil(noteField(host))
        set(532)
        state.closeShade()
        state.isExpanded = true
        try capture("hover")
        XCTAssertEqual(state.renderedSurfaceSize(for: id).height, homeHeight, accuracy: 1)
        XCTAssertNil(noteField(host))
        state.isExpanded = false
        RunLoop.main.run(until: Date().addingTimeInterval(0.45))
        state.openShade(tab: .calendar)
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
        set(532, locked: true)
        let originalCount = state.notes.notes.count
        state.createQuickNote()
        XCTAssertEqual(state.shadeTab, .notes)
        XCTAssertEqual(state.notes.notes.count, originalCount)
        try capture("lockednotes")
        XCTAssertTrue(state.isPrivateContentLocked)
        XCTAssertEqual(state.notes.notes.count, originalCount)
        set(532)
        state.objectWillChange.send()
        RunLoop.main.run(until: Date().addingTimeInterval(0.45))
        XCTAssertEqual(state.notes.notes.count, originalCount + 1)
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
    }
}
