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

#if compiler(>=6.4) && canImport(ActivityKit)
import ActivityKit

@available(macOS 27.3, *)
struct KramaTimerAttributes: ActivityAttributes {
    typealias ContentState = TimerActivityState
}
#endif
