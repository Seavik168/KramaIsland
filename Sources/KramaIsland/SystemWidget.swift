import Darwin
import SwiftUI

struct SystemReading {
    // Mach exposes cumulative 32-bit ticks across all cores, in user, system, idle, nice order.
    struct Ticks {
        let user, system, idle, nice: UInt32

        func busy(since old: Self) -> Double? {
            let work = Double(user &- old.user) + Double(system &- old.system) + Double(nice &- old.nice)
            let total = work + Double(idle &- old.idle)
            return total > 0 ? work / total : nil
        }
    }

    let ticks: Ticks?
    let memory: Double?

    static func sample() -> Self {
        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, host) }
        var cpu = host_cpu_load_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout.size(ofValue: cpu) / MemoryLayout<integer_t>.size)
        let cpuStatus = withUnsafeMutablePointer(to: &cpu) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(host, HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        let values = cpu.cpu_ticks
        let ticks = cpuStatus == KERN_SUCCESS
            ? Ticks(user: values.0, system: values.1, idle: values.2, nice: values.3) : nil

        var vm = vm_statistics64_data_t()
        count = mach_msg_type_number_t(MemoryLayout.size(ofValue: vm) / MemoryLayout<integer_t>.size)
        let vmStatus = withUnsafeMutablePointer(to: &vm) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(host, HOST_VM_INFO64, $0, &count)
            }
        }
        let pages = Double(vm.active_count) + Double(vm.wire_count) + Double(vm.compressor_page_count)
        let ratio = pages * Double(vm_kernel_page_size) / Double(ProcessInfo.processInfo.physicalMemory)
        return Self(ticks: ticks, memory: vmStatus == KERN_SUCCESS ? min(1, ratio) : nil)
    }
}

struct SystemHistory {
    static let limit = 30
    private(set) var cpu: [Double] = []
    private(set) var memory: [Double] = []
    private var lastTicks: SystemReading.Ticks?

    mutating func append(_ reading: SystemReading) {
        if let previous = lastTicks, let ratio = reading.ticks?.busy(since: previous) {
            cpu.append(ratio)
            if cpu.count > Self.limit { cpu.removeFirst() }
        }
        lastTicks = reading.ticks
        if let ratio = reading.memory {
            memory.append(ratio)
            if memory.count > Self.limit { memory.removeFirst() }
        }
    }

    static var example: Self {
        var sample = Self()
        sample.cpu = [22, 20, 21, 33, 31, 36, 29, 41, 59, 43, 42, 38, 53, 46, 45,
                      27, 25, 30, 24, 29, 26, 22, 19, 25, 38, 44, 39, 37, 33, 36].map { $0 / 100.0 }
        sample.memory = [68, 69, 68, 68, 69, 69, 70, 70, 72, 73, 72, 73, 74, 76, 76,
                         78, 79, 77, 78, 78, 80, 79, 79, 79, 78, 78, 77, 76, 77, 77].map { $0 / 100.0 }
        return sample
    }
}

struct HomeSystem: View {
    @State private var history = SystemHistory()

    var body: some View {
        HStack(spacing: 6) {
            gauge("CPU usage", symbol: "cpu", values: history.cpu, tint: Color(red: 0.44, green: 0.91, blue: 0.73))
            gauge("Memory estimate · Active, wired and compressed", symbol: "memorychip",
                  values: history.memory, tint: Color(red: 1, green: 0.78, blue: 0.41))
        }
        .contentShape(Rectangle())
        .onTapGesture {
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.ActivityMonitor") {
                NSWorkspace.shared.openApplication(at: url, configuration: .init())
            }
        }
        .help("Open Activity Monitor")
        .task {
            if ProcessInfo.processInfo.environment["KRAMAISLAND_DEMO"] == "1" {
                history = .example
                return
            }
            // Discard the old tick baseline whenever Home returns from another tab or a collapse.
            history = SystemHistory()
            while !Task.isCancelled {
                history.append(.sample())
                do { try await Task.sleep(nanoseconds: history.cpu.isEmpty ? 300_000_000 : 1_000_000_000) }
                catch { return }
            }
        }
    }

    private func gauge(_ label: String, symbol: String, values: [Double], tint: Color) -> some View {
        let percent = values.last.map { "\(Int(($0 * 100).rounded()))%" } ?? "—"
        return VStack(spacing: 7) {
            HStack(spacing: 3) {
                Image(systemName: symbol).font(.system(size: 11, weight: .medium))
                Spacer(minLength: 0)
                Text(percent).font(UI.title(12)).monospacedDigit().foregroundStyle(tint)
            }
            .lineLimit(1).minimumScaleFactor(0.75)
            Rectangle().fill(.white.opacity(0.11)).frame(height: 0.5)
            Canvas { context, size in
                guard let latest = values.last else { return }
                let dx = size.width / CGFloat(SystemHistory.limit - 1)
                let start = size.width - dx * CGFloat(values.count - 1)
                var line = Path()
                for (i, value) in values.enumerated() {
                    let point = CGPoint(x: start + CGFloat(i) * dx, y: 2 + (size.height - 4) * (1 - value))
                    if i == 0 { line.move(to: point) } else { line.addLine(to: point) }
                }
                var area = line
                area.addLine(to: CGPoint(x: size.width, y: size.height))
                area.addLine(to: CGPoint(x: start, y: size.height))
                area.closeSubpath()
                context.fill(area, with: .linearGradient(Gradient(colors: [tint.opacity(0.45), tint.opacity(0.02)]),
                                                         startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
                context.stroke(line, with: .color(tint), style: StrokeStyle(lineWidth: 1.4, lineCap: .round, lineJoin: .round))
                context.fill(Path(ellipseIn: CGRect(x: size.width - 2, y: (size.height - 4) * (1 - latest), width: 4, height: 4)),
                             with: .color(tint))
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity)
        .background {
            let shape = RoundedRectangle(cornerRadius: 13, style: .continuous)
            ZStack {
                shape.fill(UI.insetSurfaceFill)
                shape.fill(
                    LinearGradient(
                        colors: [.white.opacity(0.08), .white.opacity(0.025)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
            }
        }
        .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(UI.cardEdge, lineWidth: 0.75))
        .help(label + " · " + percent)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue(percent)
    }
}
