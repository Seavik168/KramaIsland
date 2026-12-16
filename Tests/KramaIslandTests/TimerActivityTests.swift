import XCTest
@testable import KramaIsland

final class TimerActivityTests: XCTestCase {
    private let end = Date(timeIntervalSince1970: 1_800_000_000)

    func testRunningTimerDoesNotChangeEveryTick() throws {
        let state = try XCTUnwrap(TimerActivityState(total: 1500, remaining: 1200, deadline: end))
        XCTAssertEqual(state, .running(end.addingTimeInterval(-1500)...end))
        XCTAssertEqual(state, TimerActivityState(total: 1500, remaining: 1199.5, deadline: end))
        XCTAssertEqual(try JSONDecoder().decode(TimerActivityState.self, from: JSONEncoder().encode(state)), state)
    }

    func testPauseFreezesDisplayAndResetRemovesIt() {
        XCTAssertEqual(TimerActivityState(total: 600, remaining: 210, deadline: nil),
                       .paused(seconds: 210, progress: 0.65))
        XCTAssertEqual(TimerActivityState.timeString(3661), "1:01:01")
        XCTAssertEqual(TimerActivityState.timeString(3), "0:03")
        XCTAssertNil(TimerActivityState(total: 0, remaining: 0, deadline: nil))
        XCTAssertNil(TimerActivityState(total: 600, remaining: 0, deadline: end))
    }

    @MainActor func testActivityUpdatesAreOrderedAndDismissalRespected() async {
        var states: [TimerActivityState?] = []
        var mayStart: [Bool] = []
        let bridge = TimerLiveActivity { state, start in
            await Task.yield()
            states.append(state)
            mayStart.append(start)
        }
        let running = TimerActivityState.running(end.addingTimeInterval(-300)...end)
        let paused = TimerActivityState.paused(seconds: 240, progress: 0.2)
        bridge.sync(nil, enabled: true)
        bridge.sync(running, enabled: true, newTimer: true)
        bridge.sync(running, enabled: true)
        bridge.sync(paused, enabled: true)
        bridge.sync(running, enabled: true)
        bridge.sync(running, enabled: false)
        bridge.sync(paused, enabled: false)
        bridge.sync(running, enabled: true, newTimer: true)
        await bridge.finish()
        XCTAssertEqual(states, [nil, running, paused, running, nil, running, nil])
        XCTAssertEqual(mayStart, [false, true, false, false, false, true, false])
    }

    @MainActor func testDeferredStartUsesLatestStateAndNeverStealsFocus() async {
        var states: [TimerActivityState?] = []
        let bridge = TimerLiveActivity { state, _ in states.append(state) }
        let running = TimerActivityState.running(end.addingTimeInterval(-300)...end)
        let paused = TimerActivityState.paused(seconds: 275, progress: 0.08)
        bridge.sync(running, enabled: true, newTimer: true, foreground: false)
        bridge.sync(paused, enabled: true, foreground: false)
        bridge.sync(paused, enabled: true, foreground: true)
        bridge.sync(running, enabled: true, foreground: false)
        await bridge.finish()
        XCTAssertEqual(states, [paused, running, nil])
    }

    @MainActor func testEngineStartsPausesResumesAndResets() {
        let timer = TimerEngine()
        var newTimers: [Bool] = []
        timer.onActivityChange = { newTimers.append($0) }
        timer.start(minutes: 0)
        XCTAssertFalse(timer.isActive)
        timer.start(minutes: 25, alreadyElapsed: 600)
        guard case .running(let interval) = timer.activityState else { return XCTFail("Expected a running timer") }
        XCTAssertEqual(interval.upperBound.timeIntervalSince(interval.lowerBound), 1500, accuracy: 0.001)
        timer.pause()
        guard case .paused(let seconds, _) = timer.activityState else { return XCTFail("Expected a paused timer") }
        XCTAssertEqual(timer.display, TimerActivityState.timeString(seconds))
        timer.resume()
        XCTAssertTrue(timer.isRunning)
        timer.reset()
        XCTAssertNil(timer.activityState)
        XCTAssertEqual(newTimers, [true, false, false, false])
    }

    @MainActor func testWakeAfterDeadlineEndsTimerOnlyOnce() {
        let timer = TimerEngine()
        var finished = 0
        var changes = 0
        timer.onFinished = { finished += 1 }
        timer.onActivityChange = { _ in changes += 1 }
        timer.start(minutes: 1)
        timer.tick(at: Date().addingTimeInterval(15))
        XCTAssertEqual(changes, 1)
        timer.tick(at: Date().addingTimeInterval(61))
        timer.tick(at: Date().addingTimeInterval(62))
        XCTAssertEqual(changes, 2)
        XCTAssertEqual(finished, 1)
        XCTAssertFalse(timer.isActive)
        XCTAssertFalse(timer.isRunning)
        XCTAssertNil(timer.activityState)
    }
}
