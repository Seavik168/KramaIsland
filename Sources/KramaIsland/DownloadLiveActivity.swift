import Foundation
#if compiler(>=6.4) && canImport(ActivityKit)
import ActivityKit
#endif

/// Serializes active `~/Downloads` transfer updates into a native macOS 27.3+ Live Activity
/// shown in the system Dynamic Island or menu bar. Deduplicates unchanged states and ends
/// cleanly when downloads finish, Quiet Mode activates, or KramaIsland quits.
final class DownloadLiveActivity {
    typealias Publish = @MainActor (DownloadActivityState?, Bool) async -> Void
    private let publish: Publish
    private var previous: DownloadActivityState?
    private var pending: Task<Void, Never>?

    static var supported: Bool { TimerLiveActivity.supported }

    static func make() -> DownloadLiveActivity? {
        #if compiler(>=6.4) && canImport(ActivityKit)
        let env = ProcessInfo.processInfo.environment
        if #available(macOS 27.3, *), supported, env["KRAMAISLAND_PREVIEW"] == nil, env["KRAMAISLAND_DEMO"] != "1" {
            return DownloadLiveActivity(publish: publishToSystem)
        }
        #endif
        return nil
    }

    init(publish: @escaping Publish) {
        self.publish = publish
    }

    func sync(_ state: DownloadActivityState?, enabled: Bool, foreground: Bool = true) {
        let next = enabled ? state : nil
        if next != nil && previous == nil && !foreground { return }
        guard pending == nil || previous != next else { return }
        let mayStart = next != nil && previous == nil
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
    @MainActor private static func publishToSystem(_ state: DownloadActivityState?, mayStart: Bool) async {
        typealias DownloadActivity = Activity<KramaDownloadAttributes>
        let activities = DownloadActivity.activities
        guard let state, ActivityAuthorizationInfo().areActivitiesEnabled else {
            for activity in activities { await activity.end(nil, dismissalPolicy: .immediate) }
            return
        }
        let staleDate = Date().addingTimeInterval(state.completed ? 6 : 180)
        let content = ActivityContent(state: state, staleDate: staleDate)
        if let current = activities.first {
            if state.completed {
                await current.end(content, dismissalPolicy: .after(Date().addingTimeInterval(4)))
            } else {
                await current.update(content)
            }
        } else if mayStart, !state.completed {
            do {
                _ = try DownloadActivity.request(attributes: KramaDownloadAttributes(), content: content)
            } catch {
                NSLog("KramaIsland: download Live Activity unavailable (%@)", error.localizedDescription)
            }
        }
    }
    #endif
}
