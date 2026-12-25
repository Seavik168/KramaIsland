import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

@main
struct KramaLiveActivitiesBundle: WidgetBundle {
    var body: some Widget {
        KramaTimerWidget()
        KramaDownloadWidget()
    }
}

// MARK: - Interactive Timer Live Activity

struct KramaTimerWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: KramaTimerAttributes.self) { context in
            TimerSummary(state: context.state)
                .padding()
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    HStack(spacing: 6) {
                        TimerGlyph(state: context.state)
                        Text(context.state.isRunning ? "Timer" : "Paused")
                            .font(.subheadline.weight(.semibold))
                    }
                    .padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Countdown(state: context.state)
                        .font(.system(.title3, design: .rounded, weight: .semibold))
                        .padding(.trailing, 4)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    TimerExpandedControls(state: context.state)
                        .padding(.horizontal, 6)
                        .padding(.top, 2)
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

private extension TimerActivityState {
    var isRunning: Bool {
        if case .running = self { return true }
        return false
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

private struct TimerProgressBar: View {
    let state: TimerActivityState

    var body: some View {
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

private struct TimerExpandedControls: View {
    let state: TimerActivityState

    var body: some View {
        VStack(spacing: 8) {
            TimerProgressBar(state: state)
            HStack(spacing: 8) {
                Button(intent: ToggleTimerLiveActivityIntent()) {
                    Label(state.isRunning ? "Pause" : "Resume",
                          systemImage: state.isRunning ? "pause.fill" : "play.fill")
                        .font(.caption.weight(.semibold))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(.orange)

                Button(intent: StopTimerLiveActivityIntent()) {
                    Label("Stop", systemImage: "stop.fill")
                        .font(.caption.weight(.semibold))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            }
            .controlSize(.small)
        }
    }
}

private struct TimerSummary: View {
    let state: TimerActivityState

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                TimerGlyph(state: state)
                Text(state.isRunning ? "Timer" : "Paused")
                Spacer(minLength: 4)
                Countdown(state: state)
                    .font(.system(.title2, design: .rounded, weight: .semibold))
            }
            .font(.headline)
            TimerExpandedControls(state: state)
        }
    }
}

// MARK: - Downloads Live Activity

struct KramaDownloadWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: KramaDownloadAttributes.self) { context in
            DownloadSummary(state: context.state)
                .padding()
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    DownloadGlyph(completed: context.state.completed)
                        .padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text(context.state.percentLabel)
                        .font(.system(.subheadline, design: .rounded, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(context.state.completed ? .green : .cyan)
                        .padding(.trailing, 4)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    DownloadSummary(state: context.state, compactHeader: true)
                        .padding(.horizontal, 6)
                }
            } compactLeading: {
                DownloadGlyph(completed: context.state.completed)
            } compactTrailing: {
                Text(context.state.percentLabel)
                    .font(.system(.caption, design: .rounded, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(context.state.completed ? .green : .cyan)
            } minimal: {
                DownloadGlyph(completed: context.state.completed)
            }
            .keylineTint(context.state.completed ? .green : .cyan)
        }
    }
}

private struct DownloadGlyph: View {
    let completed: Bool

    var body: some View {
        Image(systemName: completed ? "checkmark.circle.fill" : "arrow.down.circle.fill")
            .foregroundStyle(completed ? .green : .cyan)
            .accessibilityLabel(completed ? "Download Complete" : "Downloading")
    }
}

private struct DownloadSummary: View {
    let state: DownloadActivityState
    var compactHeader: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if !compactHeader {
                HStack(spacing: 8) {
                    DownloadGlyph(completed: state.completed)
                    Text(state.fileName)
                        .font(.headline)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    Text(state.percentLabel)
                        .font(.system(.subheadline, design: .rounded, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(state.completed ? .green : .cyan)
                }
            } else {
                Text(state.fileName)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
            }
            if !state.subtitle.isEmpty {
                Text(state.subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            if state.completed {
                ProgressView(value: 1.0)
                    .progressViewStyle(.linear)
                    .labelsHidden()
                    .tint(.green)
            } else if let progress = state.progress {
                ProgressView(value: progress)
                    .progressViewStyle(.linear)
                    .labelsHidden()
                    .tint(.cyan)
            } else {
                ProgressView()
                    .progressViewStyle(.linear)
                    .labelsHidden()
                    .tint(.cyan)
            }
        }
    }
}
