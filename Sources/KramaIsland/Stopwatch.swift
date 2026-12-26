import SwiftUI

/// No background ticker. Compute elapsed time only while the stopwatch is visible.
struct IslandStopwatch: Equatable {
    private(set) var start: TimeInterval?
    private var accumulated: TimeInterval = 0
    private(set) var laps: [TimeInterval] = []
    var isRunning: Bool { start != nil }

    func elapsed(at now: TimeInterval) -> TimeInterval {
        accumulated + max(0, now - (start ?? now))
    }

    mutating func toggle(at now: TimeInterval) {
        accumulated = elapsed(at: now)
        start = isRunning ? nil : now
    }

    mutating func lap(at now: TimeInterval) {
        guard isRunning else { return }
        laps.append(elapsed(at: now))
        if laps.count > 100 { laps.removeFirst() }
    }

    static func formatted(_ seconds: TimeInterval) -> String {
        let hundredths = Int(max(0, seconds) * 100)
        return String(format: "%02d:%02d.%02d", hundredths / 6000, hundredths / 100 % 60, hundredths % 100)
    }
}

struct StopwatchView: View {
    @ObservedObject var engine: TimerEngine
    private var watch: IslandStopwatch { engine.stopwatch }
    private var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    var body: some View {
        VStack(spacing: 9) {
            HStack {
                Label("Stopwatch", systemImage: "stopwatch.fill").font(UI.title(12)).foregroundStyle(UI.timer)
                Spacer()
                if let last = watch.laps.last {
                    Text("Lap  " + IslandStopwatch.formatted(last))
                        .font(UI.caption(10)).monospacedDigit().foregroundStyle(UI.secondaryText)
                }
            }
            TimelineView(.animation(minimumInterval: Motion.reduce ? 0.25 : 1.0 / 30, paused: !watch.isRunning)) { _ in
                Text(IslandStopwatch.formatted(watch.elapsed(at: now)))
                    .font(UI.numeral(30)).monospacedDigit().foregroundStyle(UI.timer)
            }
            HStack(spacing: 7) {
                if watch.isRunning {
                    PillButton(title: "Lap", small: true) { engine.stopwatch.lap(at: now) }
                } else {
                    PillButton(title: "Reset", small: true) { engine.stopwatch = IslandStopwatch() }
                }
                PillButton(title: watch.isRunning ? "Pause" : "Resume", prominent: true, small: true) {
                    engine.stopwatch.toggle(at: now)
                }
                IconButton(symbol: "timer", size: 24, help: "Back to timer") { engine.showStopwatch = false }
            }
        }
        .contextMenu {
            if watch.laps.isEmpty { Text("No laps yet") }
            ForEach(watch.laps.indices.reversed(), id: \.self) { i in
                Text("Lap \(i + 1) · \(IslandStopwatch.formatted(watch.laps[i]))")
            }
        }
    }
}
