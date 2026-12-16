import ActivityKit
import SwiftUI
import WidgetKit

@main
struct KramaTimerWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: KramaTimerAttributes.self) { context in
            TimerSummary(state: context.state)
                .padding()
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.bottom) {
                    TimerSummary(state: context.state)
                        .padding(.horizontal, 6)
                }
            } compactLeading: {
                TimerGlyph(state: context.state)
            } compactTrailing: {
                Countdown(state: context.state)
                    .font(.system(.caption, design: .rounded, weight: .semibold))
                    .frame(width: 54, alignment: .trailing)
            } minimal: {
                TimerGlyph(state: context.state)
            }
            .keylineTint(.orange)
        }
    }
}

private struct TimerGlyph: View {
    let state: TimerActivityState

    var body: some View {
        Group {
            switch state {
            case .running: Image(systemName: "timer").accessibilityLabel("Timer")
            case .paused: Image(systemName: "pause.fill").accessibilityLabel("Paused")
            }
        }
        .foregroundStyle(.orange)
    }
}

private struct Countdown: View {
    let state: TimerActivityState

    var body: some View {
        Group {
            switch state {
            case .running(let interval):
                Text(timerInterval: interval, countsDown: true)
            case .paused(let seconds, _):
                Text(TimerActivityState.timeString(seconds))
            }
        }
        .monospacedDigit()
        .multilineTextAlignment(.trailing)
        .lineLimit(1)
        .minimumScaleFactor(0.72)
        .foregroundStyle(.orange)
    }
}

private struct TimerSummary: View {
    let state: TimerActivityState

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                TimerGlyph(state: state)
                switch state {
                case .running: Text("Timer")
                case .paused: Text("Paused")
                }
                Spacer(minLength: 4)
                Countdown(state: state)
                    .font(.system(.title2, design: .rounded, weight: .semibold))
            }
            .font(.headline)
            Group {
                switch state {
                case .running(let interval):
                    ProgressView(timerInterval: interval, countsDown: false)
                case .paused(_, let progress):
                    ProgressView(value: progress)
                }
            }
            .progressViewStyle(.linear)
            .labelsHidden()
            .tint(.orange)
        }
    }
}
