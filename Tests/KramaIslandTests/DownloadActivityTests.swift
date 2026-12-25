import XCTest
@testable import KramaIsland

final class DownloadActivityTests: XCTestCase {
    func testDownloadStateClampsProgressAndFormatsPercent() throws {
        let active = DownloadActivityState(fileName: "Xcode.xip", subtitle: "42% · 4.2 GB", progress: 0.424)
        XCTAssertEqual(active.percentLabel, "42%")
        XCTAssertFalse(active.completed)
        XCTAssertEqual(try JSONDecoder().decode(DownloadActivityState.self, from: JSONEncoder().encode(active)), active)

        let over = DownloadActivityState(fileName: "Archive.zip", subtitle: "Done", progress: 1.5, completed: true)
        XCTAssertEqual(over.progress, 1.0)
        XCTAssertEqual(over.percentLabel, "Done")

        let indeterminate = DownloadActivityState(fileName: "Installer.dmg", subtitle: "Downloading…", progress: nil)
        XCTAssertEqual(indeterminate.percentLabel, "…")
    }

    @MainActor func testDownloadLiveActivityDeduplicatesAndRespectsQuietAndForeground() async {
        var states: [DownloadActivityState?] = []
        var mayStart: [Bool] = []
        let bridge = DownloadLiveActivity { state, start in
            await Task.yield()
            states.append(state)
            mayStart.append(start)
        }

        let start = DownloadActivityState(fileName: "Build.dmg", subtitle: "10%", progress: 0.1)
        let mid = DownloadActivityState(fileName: "Build.dmg", subtitle: "55%", progress: 0.55)
        let done = DownloadActivityState(fileName: "Build.dmg", subtitle: "Download complete", progress: 1.0, completed: true)

        // Deferred when host is backgrounded before start
        bridge.sync(start, enabled: true, foreground: false)
        // Starts when active, skips duplicate state, updates progress, ends on Quiet Mode
        bridge.sync(start, enabled: true, foreground: true)
        bridge.sync(start, enabled: true, foreground: true)
        bridge.sync(mid, enabled: true, foreground: false)
        bridge.sync(done, enabled: true, foreground: false)
        bridge.sync(done, enabled: false, foreground: true)
        await bridge.finish()

        XCTAssertEqual(states, [start, mid, done, nil])
        XCTAssertEqual(mayStart, [true, false, false, false])
    }

    @MainActor func testLiveActivityCommandBusDispatchesTimerHandlers() {
        var toggled = 0
        var stopped = 0
        let prevToggle = KramaLiveActivityCommand.onTimerToggle
        let prevStop = KramaLiveActivityCommand.onTimerStop
        defer {
            KramaLiveActivityCommand.onTimerToggle = prevToggle
            KramaLiveActivityCommand.onTimerStop = prevStop
        }
        KramaLiveActivityCommand.onTimerToggle = { toggled += 1 }
        KramaLiveActivityCommand.onTimerStop = { stopped += 1 }

        KramaLiveActivityCommand.dispatchTimerToggle()
        KramaLiveActivityCommand.dispatchTimerStop()

        XCTAssertEqual(toggled, 1)
        XCTAssertEqual(stopped, 1)
    }
}
