import Foundation
#if compiler(>=6.4) && canImport(ActivityKit)
import ActivityKit
#endif

/// Serializes lifecycle events from the main run loop. Never recreate a dismissed
/// activity on pause or resume. A new timer can start a new activity.
final class TimerLiveActivity {
    typealias Publish = @MainActor (TimerActivityState?, Bool) async -> Void
    private let publish: Publish
    private var previous: TimerActivityState?
    private var pending: Task<Void, Never>?

    static let supported: Bool = {
        #if compiler(>=6.4) && canImport(ActivityKit)
        guard #available(macOS 27.3, *),
              let plugins = Bundle.main.builtInPlugInsURL,
              Bundle.main.object(forInfoDictionaryKey: "NSSupportsLiveActivities") as? Bool == true
        else { return false }
        return Bundle(url: plugins.appendingPathComponent("KramaTimerWidget.appex")) != nil
        #else
        return false
        #endif
    }()

    static func make() -> TimerLiveActivity? {
        #if compiler(>=6.4) && canImport(ActivityKit)
        let env = ProcessInfo.processInfo.environment
        if #available(macOS 27.3, *), supported, env["KRAMAISLAND_PREVIEW"] == nil, env["KRAMAISLAND_DEMO"] != "1" {
            return TimerLiveActivity(publish: publishToSystem)
        }
        #endif
        return nil
    }

    init(publish: @escaping Publish) {
        self.publish = publish
    }

    func sync(_ state: TimerActivityState?, enabled: Bool, newTimer: Bool = false, foreground: Bool = true) {
        let next = enabled ? state : nil
        // ActivityKit requires the host in front to start. The app delegate
        // resyncs on activation, without moving focus away from another app.
        if next != nil && previous == nil && !foreground { return }
        // The first sync also clears a timer left behind by an unexpected exit.
        guard pending == nil || previous != next || (newTimer && next != nil) else { return }
        let mayStart = next != nil && (newTimer || previous == nil)
        previous = next
        pending = Task { @MainActor [pending, publish] in
            await pending?.value
            await publish(next, mayStart)
        }
    }

    @MainActor func finish() async {
        sync(nil, enabled: false)
        await pending?.value
    }

    #if compiler(>=6.4) && canImport(ActivityKit)
    @available(macOS 27.3, *)
    @MainActor private static func publishToSystem(_ state: TimerActivityState?, mayStart: Bool) async {
        typealias TimerActivity = Activity<KramaTimerAttributes>
        let activities = TimerActivity.activities
        guard let state, ActivityAuthorizationInfo().areActivitiesEnabled else {
            for activity in activities { await activity.end(nil, dismissalPolicy: .immediate) }
            return
        }
        let deadline: Date?
        if case .running(let interval) = state { deadline = interval.upperBound } else { deadline = nil }
        let content = ActivityContent(state: state, staleDate: deadline)
        if let current = activities.first {
            await current.update(content)
        } else if mayStart {
            do {
                _ = try TimerActivity.request(attributes: KramaTimerAttributes(), content: content)
            } catch {
                // The local countdown, controls and finish alert remain independent.
                NSLog("KramaIsland: timer Live Activity unavailable (%@)", error.localizedDescription)
            }
        }
    }
    #endif
}
