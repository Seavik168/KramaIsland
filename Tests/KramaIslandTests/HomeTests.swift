import XCTest
@testable import KramaIsland

final class HomeTests: XCTestCase {
    func testWidgetOrderSurvivesDisabledModulesAndStaleValues() {
        var layout = HomeLayout(saved: ["media", "missing", "timer", "tasks", "timer"])
        XCTAssertEqual(layout.widgets, [.media, .timer, .tasks])
        XCTAssertEqual(layout.visible { $0 != .timer }, [.media, .tasks])
        layout.move(.media, to: .tasks)
        XCTAssertEqual(layout.widgets, [.timer, .tasks, .media])
        layout.move(.media, to: .timer)
        layout.move(.shelf, to: .tasks)
        layout.toggle(.tasks)
        layout.toggle(.notes)
        XCTAssertEqual(layout.widgets, [.media, .timer, .notes])
        XCTAssertEqual(HomeLayout(saved: layout.widgets.map(\.rawValue)), layout)
    }

    func testEmptyLayoutIsRestorable() {
        var layout = HomeLayout(saved: [])
        XCTAssertTrue(layout.widgets.isEmpty)
        layout.toggle(.tasks)
        XCTAssertEqual(layout.widgets, [.tasks])
        layout.toggle(.tasks)
        XCTAssertEqual(layout, HomeLayout(saved: []))
    }

    func testResponsiveGridAcrossDisplayWidths() {
        XCTAssertEqual(HomeLayout.columns(width: 360, count: 4), 1)
        XCTAssertEqual(HomeLayout.columns(width: 532, count: 4), 2)
        XCTAssertEqual(HomeLayout.columns(width: 720, count: 4), 2)
        XCTAssertEqual(HomeLayout.columns(width: 720, count: 5), 3)
        XCTAssertEqual(HomeLayout.columns(width: 920, count: 4), 4)
        for width in 360...920 {
            for count in 1...HomeWidget.allCases.count {
                let columns = HomeLayout.columns(width: CGFloat(width), count: count)
                XCTAssertTrue((1...min(4, count)).contains(columns))
                XCTAssertGreaterThanOrEqual((width - 24 - (columns - 1) * 8) / columns, 202)
            }
        }
    }

    func testExpandedWidthOnlyChangesForWidgetPreview() {
        let display = CGRect(x: 0, y: 0, width: 800, height: 600)
        let geo = NotchGeometry(displayID: 1, frame: display, visibleFrame: display, safeTop: 0,
                                cameraWidth: nil, builtInTouch: false, placement: "edge")
        var layout = IslandLayout(mode: .expanded, showsMedia: true, customWidth: 920)
        XCTAssertEqual(layout.bodyWidth(geo), 412)
        layout.previewWidgets = true
        XCTAssertEqual(layout.bodyWidth(geo), 752)
        layout.mode = .compact
        XCTAssertEqual(layout.bodyWidth(geo), geo.notchWidth)
    }

    func testMinuteSelectionBounds() {
        XCTAssertEqual(TimerRuler.selection(from: 5, offset: -110, width: 220), 1)
        XCTAssertEqual(TimerRuler.selection(from: 25, offset: 0, width: 220), 25)
        XCTAssertEqual(TimerRuler.selection(from: 25, offset: 50, width: 220), 30)
        XCTAssertEqual(TimerRuler.selection(from: 58, offset: 45, width: 220), 60)
        XCTAssertEqual(TimerRuler.selection(from: 1, offset: 0, width: 0), 1)
    }

    func testMonitorHistoryCountsBusyTicksAndCapsSamples() throws {
        var history = SystemHistory()
        for i in 0...60 {
            let tick = UInt32(i)
            history.append(SystemReading(ticks: .init(user: tick, system: tick, idle: tick * 6, nice: 0), memory: 0.8))
            if i == 0 { XCTAssertTrue(history.cpu.isEmpty) }
        }
        XCTAssertEqual(history.memory.count, SystemHistory.limit)
        XCTAssertEqual(history.cpu.count, SystemHistory.limit)
        XCTAssertEqual(history.cpu.last, 0.25)
        let old = SystemReading.Ticks(user: .max, system: 0, idle: 0, nice: 0)
        let new = SystemReading.Ticks(user: 0, system: 0, idle: 1, nice: 0)
        XCTAssertEqual(new.busy(since: old), 0.5)
        XCTAssertNil(new.busy(since: new))
    }

    func testLiveMonitorSample() throws {
        let sample = SystemReading.sample()
        XCTAssertNotNil(sample.ticks)
        let fraction = try XCTUnwrap(sample.memory)
        XCTAssertTrue((0...1).contains(fraction))
    }

    func testDockHitRegion() {
        var layout = IslandLayout(mode: .shade)
        XCTAssertEqual(layout.hitWidth(920, height: 190, distanceFromTop: 140), 920)
        XCTAssertEqual(layout.hitWidth(920, height: 190, distanceFromTop: 152), 310)
        XCTAssertEqual(layout.hitWidth(920, height: 190, distanceFromTop: 171, dockWidth: 256), 256)
        layout.mode = .expanded
        XCTAssertEqual(layout.hitWidth(920, height: 190, distanceFromTop: 152), 920)
        layout.previewWidgets = true
        XCTAssertEqual(layout.hitWidth(920, height: 190, distanceFromTop: 152), 310)
    }

    func testTaskLifecycleAndReload() throws {
        let file = try taskFile()
        let store = IslandTaskStore(file: file)
        XCTAssertNil(store.errorMessage)
        XCTAssertFalse(store.add("  \n "))
        XCTAssertFalse(store.add(String(repeating: "a", count: 241)))
        XCTAssertTrue(store.add("  Draft \n"))
        XCTAssertNil(store.errorMessage)
        let id = try XCTUnwrap(store.items.first?.id)
        XCTAssertEqual(store.pending.first?.title, "Draft")
        XCTAssertTrue(store.rename(id, to: "Revised"))
        store.toggle(id)
        XCTAssertTrue(store.pending.isEmpty)
        let reopened = IslandTaskStore(file: file)
        XCTAssertEqual(reopened.items, store.items)
        reopened.toggle(id)
        XCTAssertEqual(reopened.pending.first?.title, "Revised")
        reopened.remove(id)
        XCTAssertTrue(IslandTaskStore(file: file).items.isEmpty)
        reopened.add("Another")
        XCTAssertTrue(reopened.clear())
        XCTAssertTrue(reopened.clear())
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
    }

    func testUnreadableTaskFileIsNeverSilentlyOverwritten() throws {
        let file = try taskFile()
        let corrupt = Data("not JSON".utf8)
        try corrupt.write(to: file)
        let store = IslandTaskStore(file: file)
        XCTAssertNotNil(store.errorMessage)
        XCTAssertFalse(store.add("Don't overwrite"))
        XCTAssertEqual(try Data(contentsOf: file), corrupt)
        XCTAssertTrue(store.clear())
        XCTAssertTrue(store.add("Recovered"))
    }

    func testWriteFailureDoesNotPublishUnsavedTask() throws {
        let file = try taskFile()
        let store = IslandTaskStore(file: file)
        try FileManager.default.createDirectory(at: file, withIntermediateDirectories: false)
        XCTAssertFalse(store.add("Keep my draft"))
        XCTAssertNotNil(store.errorMessage)
        XCTAssertTrue(store.items.isEmpty)
        XCTAssertFalse(store.clear())
        XCTAssertTrue(FileManager.default.fileExists(atPath: file.path))
    }

    func testPrompterSpeedPauseScrubAndReplay() {
        var playback = PrompterPlayback()
        playback.toggle(at: 5, limit: 500)
        XCTAssertEqual(playback.offset(at: 6, limit: 500), 22)
        playback.setSpeed(2, at: 6, limit: 500)
        XCTAssertEqual(playback.offset(at: 7, limit: 500), 66)
        playback.toggle(at: 7, limit: 500)
        XCTAssertFalse(playback.playing)
        XCTAssertEqual(playback.offset(at: 200, limit: 500), 66)
        playback.seek(to: 490, at: 201, limit: 500)
        playback.toggle(at: 202, limit: 500)
        XCTAssertEqual(playback.offset(at: 203, limit: 500), 500)
        playback.seek(to: 800, at: 203, limit: 500)
        XCTAssertFalse(playback.playing)
        playback.toggle(at: 204, limit: 500)
        XCTAssertEqual(playback.offset(at: 204, limit: 500), 0)
    }

    private func taskFile() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        addTeardownBlock { try FileManager.default.removeItem(at: folder) }
        return folder.appendingPathComponent("tasks.json")
    }
}
