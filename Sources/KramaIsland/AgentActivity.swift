import SwiftUI

struct AgentSession: Identifiable {
    let id: String
    let provider: IslandAgent
    let token: String?
    let started: Date
    let progress: AgentProgress
}

struct AgentDay {
    var turns = 0
    var tools = 0
}

struct AgentActivity: View {
    @ObservedObject var feed: AgentFeed
    @Environment(\.islandTheme) private var islandTheme
    @State private var showCompleted = false
    @Namespace private var sessionMotion

    private func label(_ count: Int, _ noun: String) -> String {
        "\(count) \(noun)" + (count == 1 ? "" : "s")
    }

    var body: some View {
        let runningCount = feed.sessions.filter { $0.progress.stage.isActive }.count
        let completedCount = feed.sessions.filter { !$0.progress.stage.isActive }.count
        let sessions = feed.sessions.filter { ($0.progress.stage == .stopped) == showCompleted }

        let dailyTokens = feed.combinedDailyTokens
        let breakdown = feed.combinedWeekBreakdown

        VStack(alignment: .leading, spacing: 9) {
            AgentWeekChart(usage: feed.usage, dailyTokens: dailyTokens)

            if !breakdown.isEmpty {
                tokenBreakdownStrip(breakdown)
            }

            // Adaptive session filter pill
            HStack(spacing: 2) {
                sessionTabButton(title: "Running", count: runningCount, selected: !showCompleted) {
                    showCompleted = false
                }
                sessionTabButton(title: "Completed", count: completedCount, selected: showCompleted) {
                    showCompleted = true
                }
            }
            .padding(2.5)
            .background(UI.insetSurfaceFill(theme: islandTheme), in: Capsule())
            .overlay(Capsule().strokeBorder(UI.insetSurfaceEdge(theme: islandTheme), lineWidth: 0.65))

            if sessions.isEmpty {
                HStack(spacing: 8) {
                    Image(systemName: showCompleted ? "checkmark.circle" : "waveform")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(UI.tertiaryText)
                    Text(showCompleted ? "No completed sessions yet" : "No active sessions running")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(UI.secondaryText)
                    Spacer()
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 9)
                .background(UI.glassTileGradient(active: false, hovering: false), in: RoundedRectangle(cornerRadius: UI.tileRadius, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: UI.tileRadius, style: .continuous).strokeBorder(UI.tileEdge, lineWidth: 0.6))
            } else {
                VStack(spacing: 5) {
                    ForEach(sessions) { session in
                        sessionRow(session)
                    }
                }
            }

            Text("Local telemetry & hook counts · Activity stays on this Mac.")
                .font(.system(size: 9.5, weight: .medium))
                .foregroundStyle(UI.tertiaryText)
                .padding(.horizontal, 2)
        }
    }

    private func tokenBreakdownStrip(_ counts: AgentTokenCounts) -> some View {
        HStack(spacing: 6) {
            tokenMetricChip(label: "Input", value: AgentTokenFormatter.compact(counts.input))
            tokenMetricChip(label: "Output", value: AgentTokenFormatter.compact(counts.output))
            if counts.cached > 0 {
                tokenMetricChip(label: "Cached", value: AgentTokenFormatter.compact(counts.cached))
            }
            if counts.reasoning > 0 {
                tokenMetricChip(label: "Reasoning", value: AgentTokenFormatter.compact(counts.reasoning))
            }
        }
    }

    private func tokenMetricChip(label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 1.5) {
            Text(label.uppercased())
                .font(.system(size: 8, weight: .semibold))
                .tracking(0.45)
                .foregroundStyle(UI.tertiaryText)
            Text(value)
                .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(UI.primaryText)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(UI.glassTileGradient(active: false, hovering: false), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(UI.tileEdge, lineWidth: 0.6))
    }

    private func sessionTabButton(title: String, count: Int, selected: Bool, action: @escaping () -> Void) -> some View {
        Button {
            Feedback.tap()
            withAnimation(UI.smoothTransition) { action() }
        } label: {
            HStack(spacing: 4.5) {
                Text(title)
                    .font(.system(size: 10.5, weight: selected ? .semibold : .medium))
                if count > 0 {
                    Text("\(count)")
                        .font(.system(size: 9, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(selected ? UI.primaryText : UI.secondaryText)
                        .padding(.horizontal, 4.5)
                        .frame(height: 14)
                        .background(Color.white.opacity(selected ? 0.16 : 0.08), in: Capsule())
                }
            }
            .foregroundStyle(selected ? UI.primaryText : UI.secondaryText)
            .frame(maxWidth: .infinity)
            .frame(height: 23)
            .background {
                if selected {
                    Capsule()
                        .fill(UI.glassTileGradient(active: true, hovering: false))
                        .overlay(Capsule().strokeBorder(UI.tileActiveEdge, lineWidth: 0.6))
                        .matchedGeometryEffect(id: "agentSessionTab", in: sessionMotion)
                }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(MonoPressableButtonStyle())
    }

    private func sessionRow(_ session: AgentSession) -> some View {
        let shape = RoundedRectangle(cornerRadius: UI.tileRadius, style: .continuous)
        return HStack(spacing: 9) {
            IconBadge(
                symbol: showCompleted ? "checkmark" : session.provider.symbol,
                tint: showCompleted ? UI.semanticPositive : session.provider.tint,
                size: 26
            )
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Text(session.provider.name)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(UI.primaryText)
                    if let project = session.progress.project {
                        CompactStatusPill(symbol: "folder", text: project)
                    } else if let token = session.token {
                        Text(String(token.prefix(6)))
                            .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                            .foregroundStyle(UI.tertiaryText)
                    }
                }
                Text(session.progress.statusSummary)
                    .font(.system(size: 10, weight: .regular))
                    .foregroundStyle(UI.secondaryText)
            }
            Spacer(minLength: 4)
            Text(label(session.progress.tools, "tool"))
                .font(.system(size: 10, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(UI.primaryText.opacity(0.84))
                .padding(.horizontal, 6.5)
                .frame(height: 19)
                .background(UI.glassControlGradient(hovering: false), in: Capsule())
                .overlay(Capsule().strokeBorder(UI.controlEdge, lineWidth: 0.55))

            if showCompleted {
                Text(TimerActivityState.timeString(max(0, Int(session.progress.date.timeIntervalSince(session.started)))))
                    .font(.system(size: 10.5, weight: .medium, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(UI.secondaryText)
                IconButton(symbol: "archivebox", size: 22, help: "Archive session") { feed.archive(session.id) }
            } else {
                Text(session.started, style: .timer)
                    .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(session.provider.tint)
                    .frame(width: 48, alignment: .trailing)
            }
        }
        .lineLimit(1)
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(UI.glassTileGradient(active: false, hovering: false), in: shape)
        .overlay(shape.strokeBorder(UI.tileEdge, lineWidth: 0.6))
    }
}

enum AgentPlotStyle: String, CaseIterable {
    case bars = "Bars", line = "Line", area = "Area"
}

enum AgentChartMetric: String, CaseIterable {
    case tokens = "Tokens"
    case tools = "Tools"
}

struct AgentWeekChart: View {
    let usage: [Date: AgentDay]
    var dailyTokens: [Date: Int] = [:]
    @AppStorage("agentPlotStyle") private var style: AgentPlotStyle = .area
    @AppStorage("agentPlotParticles") private var particles = false
    @AppStorage("agentChartMetric") private var preferredMetric: AgentChartMetric = .tokens
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var selected: Int?
    @State private var reveal: CGFloat = 1

    static func day(at x: CGFloat, width: CGFloat) -> Int? {
        guard width > 0, x >= 0, x <= width else { return nil }
        return min(6, Int(x / width * 7))
    }

    @MainActor private func draw() async {
        guard !reduce, style != .bars, particles else { reveal = 1; return }
        reveal = 0
        // Let SwiftUI commit the initial state before the sweep. A style change cancels it.
        do { try await Task.sleep(nanoseconds: 16_000_000) } catch { return }
        withAnimation(.easeInOut(duration: 0.68)) { reveal = 1 }
    }

    var body: some View {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let dates = (-6...0).map { calendar.date(byAdding: .day, value: $0, to: today) ?? today }
        let week = dates.map { usage[$0] ?? AgentDay() }
        let weekTokenCounts = dates.map { dailyTokens[$0] ?? 0 }
        let hasTokens = weekTokenCounts.contains { $0 > 0 }
        let metric: AgentChartMetric = hasTokens ? preferredMetric : .tools
        let total = week.reduce(AgentDay()) { AgentDay(turns: $0.turns + $1.turns, tools: $0.tools + $1.tools) }
        let totalTokens = weekTokenCounts.reduce(0, +)
        let day = selected.map { week[$0] } ?? total
        let dayTokens = selected.map { weekTokenCounts[$0] } ?? totalTokens
        let plotValues = metric == .tokens ? weekTokenCounts : week.map(\.tools)

        VStack(spacing: 8) {
            HStack(spacing: 6) {
                Text(selected.map { dates[$0].formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()) } ?? "LAST 7 DAYS")
                    .font(UI.sectionTitle)
                    .tracking(0.55)
                    .foregroundStyle(UI.secondaryText)
                Spacer()
                if hasTokens {
                    Button {
                        Feedback.tap()
                        preferredMetric = (metric == .tokens) ? .tools : .tokens
                    } label: {
                        Text(metric.rawValue)
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(UI.primaryText.opacity(0.88))
                            .padding(.horizontal, 8)
                            .frame(height: 21)
                            .background(UI.glassControlGradient(hovering: false), in: Capsule())
                            .overlay(Capsule().strokeBorder(UI.controlEdge, lineWidth: 0.6))
                    }
                    .buttonStyle(MonoPressableButtonStyle())
                    .help("Switch between token volume and tool count")
                }
                Menu {
                    Picker("Chart", selection: $style) {
                        ForEach(AgentPlotStyle.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }.pickerStyle(.inline)
                    Divider()
                    Toggle("Particle reveal", isOn: $particles).disabled(reduce || style == .bars)
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: style == .bars ? "chart.bar.fill" : "chart.xyaxis.line")
                            .font(.system(size: 9.5, weight: .semibold))
                        Text(style.rawValue)
                            .font(.system(size: 10, weight: .semibold))
                        Image(systemName: "chevron.down")
                            .font(.system(size: 7.5, weight: .bold))
                            .foregroundStyle(UI.secondaryText)
                    }
                    .foregroundStyle(UI.primaryText.opacity(0.88))
                    .padding(.horizontal, 8.5)
                    .frame(height: 21)
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .background(UI.glassControlGradient(hovering: false), in: Capsule())
                .overlay(Capsule().strokeBorder(UI.controlEdge, lineWidth: 0.6))
            }

            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    if metric == .tokens {
                        HStack(alignment: .firstTextBaseline, spacing: 4) {
                            Text(AgentTokenFormatter.compact(dayTokens))
                                .font(.system(size: 20, weight: .semibold, design: .rounded))
                                .foregroundStyle(UI.primaryText)
                            Text("tok")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(UI.secondaryText)
                        }
                        Text("\(day.tools) " + (day.tools == 1 ? "tool" : "tools") + " · \(day.turns) " + (day.turns == 1 ? "turn" : "turns"))
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(UI.tertiaryText)
                    } else {
                        HStack(alignment: .firstTextBaseline, spacing: 4) {
                            Text("\(day.tools)")
                                .font(.system(size: 20, weight: .semibold, design: .rounded))
                                .foregroundStyle(UI.primaryText)
                            Text(day.tools == 1 ? "tool" : "tools")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(UI.secondaryText)
                        }
                        Text("\(day.turns) " + (day.turns == 1 ? "turn" : "turns"))
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(UI.tertiaryText)
                    }
                }
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .frame(width: 98, alignment: .leading)

                VStack(spacing: 3) {
                    AgentPlot(values: plotValues, style: style, selected: selected, reveal: reduce ? 1 : reveal)
                        .frame(height: 44)
                    HStack(spacing: 0) {
                        ForEach(week.indices, id: \.self) { index in
                            Text(dates[index], format: .dateTime.weekday(.narrow))
                                .font(.system(size: 9.5, weight: index == selected ? .bold : .medium))
                                .foregroundStyle(index == selected ? UI.info : UI.tertiaryText)
                                .frame(maxWidth: .infinity)
                                .accessibilityLabel(dates[index].formatted(date: .abbreviated, time: .omitted))
                                .accessibilityValue("\(AgentTokenFormatter.compact(weekTokenCounts[index])) tokens, \(week[index].tools) tools, \(week[index].turns) turns")
                        }
                    }
                }
                .overlay {
                    GeometryReader { geo in
                        Color.clear.contentShape(Rectangle()).onContinuousHover { phase in
                            switch phase {
                            case .active(let p): selected = Self.day(at: p.x, width: geo.size.width)
                            case .ended: selected = nil
                            }
                        }
                    }
                }
            }
        }
        .islandCard(padding: 12)
        .task(id: particles && !reduce ? style : .bars) { await draw() }
    }
}

/// One bounded sweep on entry. No timer or redraw loop when the chart is at rest.
private struct AgentPlot: View, Animatable {
    let values: [Int]
    let style: AgentPlotStyle
    let selected: Int?
    var reveal: CGFloat
    var animatableData: CGFloat {
        get { reveal }
        set { reveal = newValue }
    }

    var body: some View {
        Canvas { context, size in
            let column = size.width / CGFloat(values.count)
            let peak = CGFloat(max(1, values.max() ?? 0))
            let floor = size.height - 4
            let points = values.indices.map { index in
                CGPoint(x: column * (CGFloat(index) + 0.5), y: floor - (floor - 4) * CGFloat(values[index]) / peak)
            }
            if let selected {
                let columnRect = CGRect(x: column * CGFloat(selected), y: 0, width: column, height: size.height)
                context.fill(Path(roundedRect: columnRect, cornerRadius: 5), with: .color(UI.info.opacity(0.14)))
            }
            if style == .bars {
                for (i, point) in points.enumerated() {
                    let h = max(3, floor - point.y)
                    let rect = CGRect(x: point.x - 4, y: floor - h, width: 8, height: h)
                    let color: Color = i == selected ? .white : values[i] > 0 ? UI.info : .white.opacity(0.18)
                    context.fill(Path(roundedRect: rect, cornerRadius: 4), with: .color(color))
                }
                return
            }
            guard let first = points.first, let last = points.last else { return }
            var line = Path()
            line.move(to: first)
            for (a, b) in zip(points, points.dropFirst()) {
                let middle = (a.x + b.x) / 2
                line.addCurve(to: b, control1: CGPoint(x: middle, y: a.y), control2: CGPoint(x: middle, y: b.y))
            }
            let edge = size.width * reveal
            var plot = context
            plot.clip(to: Path(CGRect(x: 0, y: 0, width: edge, height: size.height)))
            if style == .area {
                var area = line
                area.addLine(to: CGPoint(x: last.x, y: size.height))
                area.addLine(to: CGPoint(x: first.x, y: size.height))
                area.closeSubpath()
                plot.fill(area, with: .linearGradient(Gradient(colors: [UI.info.opacity(0.48), UI.info.opacity(0.02)]),
                                                      startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
            }
            plot.stroke(line, with: .color(UI.info), style: StrokeStyle(lineWidth: 2, lineCap: .round))
            if let selected {
                let p = points[selected]
                var glow = plot
                glow.clip(to: Path(CGRect(x: p.x - column, y: 0, width: 2 * column, height: size.height)))
                glow.addFilter(.shadow(color: UI.info, radius: 3))
                glow.stroke(line, with: .color(.white.opacity(0.8)), lineWidth: 2)
                plot.fill(Path(ellipseIn: CGRect(x: p.x - 3, y: p.y - 3, width: 6, height: 6)), with: .color(.white))
            }
            guard reveal > 0, reveal < 1 else { return }
            // Each dot settles onto the curve as the leading edge reaches it.
            for i in 0..<(points.count - 1) * 15 {
                let a = points[i / 15], b = points[i / 15 + 1]
                let t = CGFloat(i % 15) / 15
                // Evaluate the same cubic segment as the plot without rebuilding per-dot paths.
                let x = a.x + (b.x - a.x) * t * (1.5 - 1.5 * t + t * t)
                let y = a.y + (b.y - a.y) * t * t * (3 - 2 * t)
                let target = CGPoint(x: x, y: y)
                let distance = (target.x - edge) / max(1, size.width * 0.34)
                guard distance > 0, distance < 1 else { continue }
                let offset = sin(CGFloat(i) * 6.71) * distance * 19
                let dot = CGRect(x: target.x - 1, y: target.y + offset - 1, width: 2, height: 2)
                context.fill(Path(ellipseIn: dot), with: .color(UI.info.opacity(1 - distance)))
            }
        }.clipped().accessibilityHidden(true)
    }
}
