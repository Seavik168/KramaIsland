import Foundation

/// Shared with the WidgetKit extension. A running timer has a fixed interval, so
/// the system can animate the countdown without half-second updates from the app.
enum TimerActivityState: Codable, Hashable {
    case running(ClosedRange<Date>)
    case paused(seconds: Int, progress: Double)

    init?(total: TimeInterval, remaining: TimeInterval, deadline: Date?) {
        guard total > 0, remaining > 0 else { return nil }
        if let deadline {
            self = .running(deadline.addingTimeInterval(-total)...deadline)
        } else {
            self = .paused(seconds: Int(remaining.rounded(.up)), progress: max(0, 1 - remaining / total))
        }
    }

    static func timeString(_ seconds: Int) -> String {
        let s = max(0, seconds)
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60)
                         : String(format: "%d:%02d", s / 60, s % 60)
    }
}

/// Shared state for mirroring active `~/Downloads` transfers into the macOS 27.3+
/// system Dynamic Island and menu bar Live Activities.
struct DownloadActivityState: Codable, Hashable {
    let fileName: String
    let subtitle: String
    let progress: Double?
    let completed: Bool

    init(fileName: String, subtitle: String, progress: Double?, completed: Bool = false) {
        self.fileName = fileName
        self.subtitle = subtitle
        if let progress {
            self.progress = max(0, min(1, progress))
        } else {
            self.progress = nil
        }
        self.completed = completed
    }

    var percentLabel: String {
        if completed { return "Done" }
        guard let progress else { return "…" }
        return "\(Int((progress * 100).rounded()))%"
    }
}

/// Lightweight command bridge shared between the host app and `KramaTimerWidget.appex`.
/// `LiveActivityIntent` runs inside the host process when available and falls back to
/// `DistributedNotificationCenter` if invoked from the extension process.
enum KramaLiveActivityCommand {
    static let timerToggleNotification = Notification.Name("com.kramaisland.app.liveActivity.timerToggle")
    static let timerStopNotification = Notification.Name("com.kramaisland.app.liveActivity.timerStop")

    @MainActor static var onTimerToggle: (() -> Void)?
    @MainActor static var onTimerStop: (() -> Void)?

    @MainActor static func dispatchTimerToggle() {
        if let handler = onTimerToggle {
            handler()
        } else {
            DistributedNotificationCenter.default().postNotificationName(
                timerToggleNotification,
                object: nil,
                userInfo: nil,
                deliverImmediately: true
            )
        }
    }

    @MainActor static func dispatchTimerStop() {
        if let handler = onTimerStop {
            handler()
        } else {
            DistributedNotificationCenter.default().postNotificationName(
                timerStopNotification,
                object: nil,
                userInfo: nil,
                deliverImmediately: true
            )
        }
    }
}

#if compiler(>=6.4) && canImport(ActivityKit)
import ActivityKit

@available(macOS 27.3, *)
struct KramaTimerAttributes: ActivityAttributes {
    typealias ContentState = TimerActivityState
}

@available(macOS 27.3, *)
struct KramaDownloadAttributes: ActivityAttributes {
    typealias ContentState = DownloadActivityState
}
#endif

#if compiler(>=6.4) && canImport(AppIntents) && canImport(ActivityKit)
import AppIntents

@available(macOS 27.3, *)
struct ToggleTimerLiveActivityIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Pause or Resume KramaIsland Timer"
    static var description = IntentDescription("Pauses or resumes the active countdown timer in KramaIsland.")

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult {
        KramaLiveActivityCommand.dispatchTimerToggle()
        return .result()
    }
}

@available(macOS 27.3, *)
struct StopTimerLiveActivityIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Stop KramaIsland Timer"
    static var description = IntentDescription("Stops and clears the active countdown timer in KramaIsland.")

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult {
        KramaLiveActivityCommand.dispatchTimerStop()
        return .result()
    }
}
#endif
