import AppKit
import XCTest
@testable import KramaIsland

final class WorkspaceTests: XCTestCase {
    func testDockOrderSecondaryTabsAndShortcuts() {
        let all = ShadeTab.allCases
        XCTAssertEqual(Set(all.map(\.shortcut)).count, all.count)
        let primary = ShadeTab.dockTabs(available: all, compact: true, selected: .home)
        XCTAssertEqual(primary, [.home, .music, .calendar, .shelf, .agents, .notifications])
        XCTAssertEqual(ShadeTab.dockTabs(available: all, compact: true, selected: .notes), primary + [.notes])
        XCTAssertEqual(ShadeTab.dockTabs(available: all, compact: false, selected: .controls), all)
        let limited = primary.filter { $0 != .music }
        XCTAssertEqual(ShadeTab.home.neighbor(step: 1, in: limited), .calendar)
        XCTAssertNil(ShadeTab.home.neighbor(step: -1, in: limited))
        XCTAssertNil(ShadeTab.notifications.neighbor(step: 1, in: limited))
        XCTAssertNil(ShadeTab.music.neighbor(step: 1, in: limited))
    }

    func testWorkspaceSizingRespectsDisplayAndUserLimits() {
        let frame = CGRect(x: 0, y: 0, width: 1512, height: 982)
        let screen = NotchGeometry(displayID: 1, frame: frame, visibleFrame: frame, safeTop: 32,
                                   cameraWidth: 185, builtInTouch: false, placement: "edge")
        var layout = IslandLayout(mode: .shade)
        for tab in ShadeTab.allCases {
            layout.workspace = tab
            layout.customWidth = 1024
            XCTAssertEqual(layout.bodyWidth(screen), tab.preferredWidth ?? 1024)
            XCTAssertEqual(layout.dockInset, 44)
            XCTAssertEqual(layout.hitWidth(layout.surfaceWidth(screen), height: 213,
                                           distanceFromTop: 181, dockWidth: 196), 196)
            layout.customWidth = 360
            XCTAssertEqual(layout.bodyWidth(screen), 360)
        }
    }

    func testSwipeDoesNotFireAgainDuringMomentumOrVerticalScroll() {
        var swipe = WorkspaceSwipe()
        XCTAssertNil(swipe.update(x: -12, y: 1, phase: .began, momentum: []))
        XCTAssertEqual(swipe.update(x: -25, y: 1, phase: .changed, momentum: []), 1)
        XCTAssertNil(swipe.update(x: -70, y: 1, phase: .changed, momentum: []))
        XCTAssertNil(swipe.update(x: -90, y: 0, phase: .ended, momentum: []))
        XCTAssertNil(swipe.update(x: -90, y: 0, phase: .changed, momentum: .changed))
        XCTAssertNil(swipe.update(x: 35, y: 55, phase: .began, momentum: []))
        XCTAssertNil(swipe.update(x: 100, y: 0, phase: .changed, momentum: []))
        XCTAssertNil(swipe.update(x: 100, y: 0, phase: .cancelled, momentum: []))
        XCTAssertEqual(swipe.update(x: 60, y: 0, phase: .began, momentum: []), -1)
    }

    func testStopwatchPausesAndLapsWithoutRunningACountdown() {
        var watch = IslandStopwatch()
        watch.toggle(at: 100)
        watch.lap(at: 104)
        watch.toggle(at: 110)
        watch.lap(at: 115)
        XCTAssertEqual(watch.laps, [4])
        XCTAssertEqual(watch.elapsed(at: 150), 10)
        watch.toggle(at: 200)
        XCTAssertEqual(watch.elapsed(at: 253.25), 63.25)
        XCTAssertEqual(IslandStopwatch.formatted(watch.elapsed(at: 253.25)), "01:03.25")
        let engine = TimerEngine()
        engine.openStopwatch()
        XCTAssertTrue(engine.stopwatch.isRunning)
        XCTAssertTrue(engine.showStopwatch)
        XCTAssertNil(engine.activityState)
    }

    func testAgentStatusDoesNotContainToolTextAndResetsWithEachTurn() throws {
        let feed = AgentFeed()
        feed.receive(.codex, stage: .working)
        feed.receive(.codex, stage: .usingTool)
        feed.receive(.codex, stage: .finishedTool)
        feed.receive(.claude, stage: .finishedTool)
        feed.receive(.codex, stage: .stopped)
        XCTAssertEqual(feed.progress[.codex]?.tools, 1)
        XCTAssertEqual(feed.progress[.codex]?.stage, .stopped)
        feed.receive(.codex, stage: .working)
        XCTAssertEqual(feed.progress[.codex]?.tools, 0)
        XCTAssertEqual(feed.progress[.claude]?.tools, 1)
        feed.clear()
        XCTAssertTrue(feed.progress.isEmpty)
        for provider in IslandAgent.allCases {
            let executable = "/Volumes/John's disk/KramaIsland"
            let text = try provider.configuration(executable: executable)
            let object = try JSONDecoder().decode([String: [String: [[String: [[String: String]]]]]].self,
                                                  from: Data(text.utf8))
            let hooks = try XCTUnwrap(object["hooks"])
            XCTAssertEqual(hooks.count, AgentStage.allCases.count)
            for stage in AgentStage.allCases {
                let handler = try XCTUnwrap(hooks[provider.hookEventName(for: stage)]?.first?["hooks"]?.first)
                XCTAssertEqual(handler["type"], "command")
                XCTAssertEqual(handler["command"], "'/Volumes/John'\\''s disk/KramaIsland' --agent-status \(provider.rawValue) \(stage.rawValue)")
            }
        }
    }

    @MainActor
    func testShelfPinsReloadRelinkAndClearWithoutChangingFiles() throws {
        let name = "KramaIslandTests.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        let folder = FileManager.default.temporaryDirectory.appending(path: name)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        defer {
            defaults.removePersistentDomain(forName: name)
            try? FileManager.default.removeItem(at: folder)
        }
        let file = folder.appending(path: "file #1.txt")
        let moved = folder.appending(path: "moved.txt")
        let data = Data("original bytes".utf8)
        try data.write(to: file)
        let shelf = ShelfStore(defaults: defaults)
        shelf.add([file, file, try XCTUnwrap(URL(string: "https://example.com"))])
        XCTAssertEqual(shelf.items, [file])
        shelf.togglePin(file)
        shelf.add((0..<16).map { folder.appending(path: String($0)) })
        XCTAssertEqual(shelf.items.count, 13)
        shelf.clearTemporary()
        XCTAssertEqual(shelf.items, [file])
        try FileManager.default.moveItem(at: file, to: moved)
        let reloaded = ShelfStore(defaults: defaults)
        XCTAssertEqual(reloaded.items, [file])
        reloaded.replace(file, with: moved)
        XCTAssertEqual(ShelfStore(defaults: defaults).items, [moved])
        reloaded.remove(moved)
        XCTAssertTrue(ShelfStore(defaults: defaults).items.isEmpty)
        reloaded.add([moved])
        reloaded.togglePin(moved)
        reloaded.clear()
        XCTAssertTrue(ShelfStore(defaults: defaults).pinned.isEmpty)
        XCTAssertEqual(try Data(contentsOf: moved), data)
    }
}
