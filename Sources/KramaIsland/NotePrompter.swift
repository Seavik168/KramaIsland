import SwiftUI

/// Script travel in points. Changing speed rebases the clock at the current line.
struct PrompterPlayback {
    private(set) var position: CGFloat = 0
    private(set) var speed: CGFloat = 1
    private var started: TimeInterval?
    var playing: Bool { started != nil }

    func offset(at time: TimeInterval, limit: CGFloat) -> CGFloat {
        let elapsed = max(0, time - (started ?? time))
        return min(max(0, limit), position + elapsed * 22 * speed)
    }

    mutating func toggle(at time: TimeInterval, limit: CGFloat) {
        position = offset(at: time, limit: limit)
        if playing {
            started = nil
        } else if limit > 0 {
            if position >= limit { position = 0 }
            started = time
        }
    }

    mutating func seek(to value: CGFloat, at time: TimeInterval, limit: CGFloat) {
        position = min(max(0, value), max(0, limit))
        if playing { started = position < limit ? time : nil }
    }

    mutating func setSpeed(_ value: CGFloat, at time: TimeInterval, limit: CGFloat) {
        seek(to: offset(at: time, limit: limit), at: time, limit: limit)
        speed = min(2, max(0.5, value))
    }
}

/// Manual start only. The timeline stops while paused or when the final line reaches the guide.
struct NotePrompter: View {
    let script: String
    let close: () -> Void
    @State private var playback = PrompterPlayback()
    @State private var textHeight: CGFloat = 0
    private var limit: CGFloat { max(0, textHeight - 24) }
    private var time: TimeInterval { ProcessInfo.processInfo.systemUptime }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !playback.playing)) { _ in
            let offset = playback.offset(at: time, limit: limit)
            VStack(spacing: 9) {
                ZStack(alignment: .topLeading) {
                    RoundedRectangle(cornerRadius: 9)
                        .fill(UI.controlFill)
                        .frame(height: 30)
                        .offset(y: 54)
                    Text(verbatim: script)
                        .font(.system(size: 19, weight: .medium, design: .rounded))
                        .lineSpacing(6)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .background(GeometryReader { proxy in
                            Color.clear
                                .onAppear { textHeight = proxy.size.height }
                                .onChange(of: proxy.size.height) { textHeight = $0 }
                        })
                        .padding(.horizontal, 14)
                        .offset(y: 57 - offset)
                }
                .frame(height: 138, alignment: .top)
                .clipped()
                .mask(LinearGradient(colors: [.clear, .white, .white, .white, .clear], startPoint: .top, endPoint: .bottom))
                .onChange(of: offset >= limit) { finished in
                    if finished && playback.playing { playback.seek(to: limit, at: time, limit: limit) }
                }

                HStack(spacing: 8) {
                    IconButton(symbol: "chevron.left", size: 26, help: "Back to note", action: close)
                    IconButton(symbol: "backward.end.fill", size: 26, help: "Return to start") {
                        playback.seek(to: 0, at: time, limit: limit)
                    }
                    IconButton(symbol: playback.playing ? "pause.fill" : "play.fill", size: 30, active: true,
                               help: playback.playing ? "Pause scrolling" : "Start scrolling") {
                        playback.toggle(at: time, limit: limit)
                    }
                    .disabled(limit == 0)
                    Slider(value: Binding(get: { offset }, set: { playback.seek(to: $0, at: time, limit: limit) }),
                           in: 0...max(1, limit))
                        .controlSize(.small).accessibilityLabel("Script position")
                        .disabled(limit == 0)
                    Picker("Scroll speed", selection: Binding(
                        get: { playback.speed }, set: { playback.setSpeed($0, at: time, limit: limit) }
                    )) {
                        ForEach([0.5, 0.75, 1, 1.25, 1.5, 2] as [CGFloat], id: \.self) { speed in
                            Text("\(speed.formatted())×").tag(speed)
                        }
                    }
                    .labelsHidden().controlSize(.small).frame(width: 68)
                }
            }
        }
        .islandCard(padding: 10)
    }
}
