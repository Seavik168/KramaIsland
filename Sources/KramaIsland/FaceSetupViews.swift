import SwiftUI

/// The profile panel also renders without a camera or a real Keychain profile in visual tests.
struct FaceProfilePanel<Glyph: View>: View {
    @Binding var enabled: Bool
    let enrolled: Bool
    let legacy: Bool
    let cameraDenied: Bool
    let sampleCount: Int
    let busy: Bool
    let notice: String
    let setup: () -> Void
    let test: () -> Void
    let camera: () -> Void
    let reset: () -> Void
    @ViewBuilder var glyph: Glyph

    private var tint: Color {
        if !enabled { return .white.opacity(0.78) }
        if cameraDenied || !notice.isEmpty || (legacy && !enrolled) { return UI.semanticWarning }
        return enrolled ? .mint : FaceScanArtwork.scanTint
    }

    private var state: String {
        if !enabled { return "Off" }
        if cameraDenied { return "Camera off" }
        if !notice.isEmpty { return "Check settings" }
        if enrolled { return "Ready" }
        return legacy ? "Update needed" : "Not set up"
    }

    private var summary: String {
        if !notice.isEmpty { return notice }
        if cameraDenied { return "Allow KramaIsland to use the camera in System Settings." }
        if enrolled { return "\(sampleCount) samples saved in this Mac’s Keychain." }
        return "Set up a profile to unlock private items and the Privacy Shield with a glance."
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            HStack(spacing: 16) {
                ZStack {
                    Circle().strokeBorder(tint.opacity(0.15), lineWidth: 1)
                    Circle().fill(tint.opacity(0.09)).padding(6)
                    Circle().strokeBorder(tint.opacity(0.42), lineWidth: 1).padding(6)
                    glyph
                }
                .frame(width: 76, height: 76)
                .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 7) {
                    HStack(spacing: 9) {
                        Text("Face profile").font(UI.title(17)).lineLimit(1)
                        HStack(spacing: 5) {
                            Circle().fill(tint).frame(width: 6, height: 6)
                            Text(state).font(UI.title(10.5)).foregroundStyle(tint)
                        }
                        .padding(.horizontal, 8).frame(height: 21)
                        .background(tint.opacity(0.11), in: Capsule())
                        Spacer(minLength: 0)
                        Toggle("Enable Face Scan", isOn: $enabled)
                            .labelsHidden().toggleStyle(.switch).controlSize(.small).tint(.mint)
                            .accessibilityLabel("Enable Face Scan")
                    }
                    Text(summary).font(UI.body(12))
                        .lineSpacing(2).foregroundStyle(.white.opacity(0.75))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Rectangle().fill(.white.opacity(0.12)).frame(height: 0.5)
            HStack(spacing: 8) {
                if busy {
                    ProgressView().controlSize(.small)
                    Text("Verifying with macOS…").font(UI.body(12))
                } else {
                    if cameraDenied {
                        PillButton(title: "Camera Settings", symbol: "camera.fill", prominent: true, action: camera)
                    } else {
                        PillButton(title: enrolled || legacy ? "Update Face" : "Set Up Face Scan",
                                   symbol: "viewfinder", prominent: true, action: setup)
                        if enrolled {
                            PillButton(title: "Test Scan", symbol: "play.fill",
                                       help: "Check for a match without opening private items", action: test)
                        }
                    }
                    Spacer(minLength: 4)
                    if enrolled || legacy {
                        PillButton(title: "Reset", symbol: "arrow.counterclockwise",
                                   help: "Verify with macOS before removing this profile", action: reset)
                    } else if !cameraDenied {
                        Label("On this Mac", systemImage: "lock.fill")
                            .font(UI.caption(11)).foregroundStyle(.white.opacity(0.71))
                    }
                }
            }.frame(height: 27)
        }
        .foregroundStyle(.white)
        .padding(18)
        .background {
            ZStack {
                LinearGradient(colors: [Color(white: 0.055), Color(red: 0.15, green: 0.12, blue: 0.23)],
                               startPoint: .top, endPoint: .bottomTrailing)
                RadialGradient(colors: [tint.opacity(0.17), .clear], center: UnitPoint(x: 0.09, y: 0.35),
                               startRadius: 0, endRadius: 192)
            }
            .clipShape(RoundedRectangle(cornerRadius: 18))
        }
        .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(.white.opacity(0.13), lineWidth: 1))
        .disabled(busy)
        .environment(\.colorScheme, .dark)
    }
}

/// Eight segments mirror the samples accepted by the camera pipeline.
struct FaceSampleDial<Preview: View>: View {
    let count: Int
    let diameter: CGFloat
    @ViewBuilder var preview: Preview
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            ZStack { preview }
                .frame(width: diameter, height: diameter)
                .clipShape(Circle())
            ForEach(0..<FaceSetupPose.total, id: \.self) { index in
                let step = 1 / Double(FaceSetupPose.total)
                Circle()
                    .trim(from: Double(index) * step + 0.007, to: Double(index + 1) * step - 0.007)
                    .stroke(index < count ? Color.mint : Color.primary.opacity(0.12),
                            style: StrokeStyle(lineWidth: 5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
        }
        .frame(width: diameter + 20, height: diameter + 20)
        .animation(reduceMotion || Motion.reduce ? nil : Motion.quick, value: count)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Face samples")
        .accessibilityValue("\(count) of \(FaceSetupPose.total)")
    }
}

struct FacePoseGuide: View {
    let count: Int
    var body: some View {
        HStack(spacing: 6) {
            ForEach(FaceSetupPose.allCases, id: \.rawValue) { pose in
                let current = FaceSetupPose.current(after: count)
                let active = current == pose
                let complete = current == nil || pose.rawValue < (current?.rawValue ?? 0)
                HStack(spacing: 6) {
                    Group {
                        if complete { Image(systemName: "checkmark") }
                        else { Text(String(pose.rawValue + 1)) }
                    }
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                    .foregroundStyle(active || complete ? Color.black : Color.secondary)
                    .frame(width: 18, height: 18)
                    .background(active || complete ? Color.mint : Color.primary.opacity(0.09), in: Circle())
                    Text(pose == .straight ? "Look ahead" : pose == .turn ? "Turn slightly" : "Face forward")
                        .font(UI.title(11.5)).lineLimit(1).minimumScaleFactor(0.85)
                        .foregroundStyle(active || complete ? Color.primary : Color.secondary)
                }
                .frame(maxWidth: .infinity, minHeight: 34)
                .background(active ? Color.mint.opacity(0.13) : Color.primary.opacity(0.04),
                            in: RoundedRectangle(cornerRadius: 10))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(pose.prompt)
                .accessibilityValue(complete ? "Complete" : active ? "Current step" : "Upcoming")
            }
        }
    }
}
