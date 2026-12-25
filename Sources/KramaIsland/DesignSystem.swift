import AppKit
import SwiftUI

/// Centralized Apple Native Liquid Glass Design System for KramaIsland.
///
/// Defines smoked optical-glass surfaces, top-lit specular hairline rims, restrained monochrome
/// typography, spacing/dimension tokens, tactile interactive states, and reusable controls so the
/// Dynamic Island shell, floating dock, Control Center, Home strip, Shelf, Inbox, Security Guard,
/// Face Scan, and Launcher share one cohesive macOS Liquid Glass language.
enum UI {
    // MARK: - Corner Radii
    static let cardRadius: CGFloat = 14
    static let tileRadius: CGFloat = 10
    static let pillRadius: CGFloat = 7.5

    // MARK: - Spacing & Density
    static let cardPadding: CGFloat = 11
    static let stack: CGFloat = 8           // vertical spacing between grouped surfaces
    static let columnGap: CGFloat = 10      // horizontal spacing between columns
    static let gridGap: CGFloat = 7         // spacing between controls inside a shared surface

    // MARK: - Component Dimensions
    static let headerButtonSize: CGFloat = 22
    static let compactButtonSize: CGFloat = 19
    static let toggleHeight: CGFloat = 36
    static let presetHeight: CGFloat = 26

    // MARK: - Icon Sizes
    static let iconSmall: CGFloat = 9.5
    static let iconRegular: CGFloat = 10.5
    static let iconMedium: CGFloat = 12

    // MARK: - Smoked Obsidian Liquid Glass Palette
    /// Neutral optical obsidian stops (cool graphite crystal, free of muddy color cast).
    static let glassObsidianTop = Color(red: 0.042, green: 0.046, blue: 0.060)
    static let glassObsidianMid = Color(red: 0.064, green: 0.070, blue: 0.090)
    static let glassObsidianBottom = Color(red: 0.088, green: 0.096, blue: 0.122)

    static var cardFill: Color { .white.opacity(AppSettings.shared.translucentShade ? 0.072 : 0.055) }
    static let cardHoverFill = Color.white.opacity(0.105)
    static let cardStroke = Color.white.opacity(0.11)

    /// Subtle top-lit frosted glass card fill.
    static var cardGlassGradient: LinearGradient {
        let translucent = AppSettings.shared.translucentShade
        return LinearGradient(
            stops: [
                .init(color: .white.opacity(translucent ? 0.105 : 0.072), location: 0.0),
                .init(color: .white.opacity(translucent ? 0.058 : 0.048), location: 0.42),
                .init(color: .white.opacity(translucent ? 0.038 : 0.036), location: 1.0),
            ],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    /// Crisp top-lit Liquid Glass specular hairline rim for cards.
    static let cardEdge = LinearGradient(
        stops: [
            .init(color: .white.opacity(0.24), location: 0.0),
            .init(color: .white.opacity(0.095), location: 0.42),
            .init(color: .white.opacity(0.048), location: 1.0),
        ],
        startPoint: .top,
        endPoint: .bottom
    )

    /// High-clarity specular glass rim for outer shells, floating docks, and modal capsules.
    static let glassRim = LinearGradient(
        stops: [
            .init(color: .white.opacity(0.32), location: 0.0),
            .init(color: .white.opacity(0.13), location: 0.45),
            .init(color: .white.opacity(0.075), location: 1.0),
        ],
        startPoint: .top,
        endPoint: .bottom
    )

    static let tileFill = Color.white.opacity(0.055)
    static let tileHoverFill = Color.white.opacity(0.105)
    static let tileActiveFill = Color.white.opacity(0.145)
    static let tileActiveHoverFill = Color.white.opacity(0.195)
    static let tileStroke = Color.white.opacity(0.095)
    static let tileActiveStroke = Color.white.opacity(0.24)

    static let tileEdge = LinearGradient(
        colors: [.white.opacity(0.17), .white.opacity(0.055)],
        startPoint: .top,
        endPoint: .bottom
    )
    static let tileHoverEdge = LinearGradient(
        colors: [.white.opacity(0.26), .white.opacity(0.09)],
        startPoint: .top,
        endPoint: .bottom
    )
    static let tileActiveEdge = LinearGradient(
        colors: [.white.opacity(0.34), .white.opacity(0.12)],
        startPoint: .top,
        endPoint: .bottom
    )

    /// Recessed smoked glass fill for text editors, search fields, and instrument gauges.
    static let insetSurfaceFill = Color.black.opacity(0.28)
    static let insetSurfaceEdge = LinearGradient(
        colors: [.white.opacity(0.13), .white.opacity(0.05)],
        startPoint: .top,
        endPoint: .bottom
    )

    static let controlFill = Color.white.opacity(0.10)
    static let controlHoverFill = Color.white.opacity(0.17)
    static let controlPressedFill = Color.white.opacity(0.07)
    static let controlEdge = LinearGradient(
        colors: [.white.opacity(0.22), .white.opacity(0.065)],
        startPoint: .top,
        endPoint: .bottom
    )
    static let controlHoverEdge = LinearGradient(
        colors: [.white.opacity(0.34), .white.opacity(0.12)],
        startPoint: .top,
        endPoint: .bottom
    )

    static let activeSurface = Color.white.opacity(0.93)
    static let activeSurfaceHover = Color.white.opacity(0.99)
    static let activeSurfaceGradient = LinearGradient(
        colors: [.white.opacity(0.98), .white.opacity(0.88)],
        startPoint: .top,
        endPoint: .bottom
    )
    static let onActiveSurface = Color(white: 0.08)

    static let track = Color.white.opacity(0.15)
    static let trackFill = Color.white.opacity(0.92)
    static let divider = Color.white.opacity(0.085)

    // MARK: - Monochrome Text Hierarchy
    static let primaryText = Color.white.opacity(0.96)
    static let secondaryText = Color.white.opacity(0.68)
    static let tertiaryText = Color.white.opacity(0.50)
    static let muted = Color.white.opacity(0.50)

    // MARK: - Minimal Semantic Status Colors
    // Used strictly for meaningful states (errors, warnings, critical battery, active hardware indicators).
    static let semanticCritical = Color(red: 0.96, green: 0.38, blue: 0.36)
    static let semanticWarning = Color(red: 0.96, green: 0.76, blue: 0.28)
    static let semanticPositive = Color(red: 0.36, green: 0.82, blue: 0.48)

    // Legacy semantic aliases preserved for compact LiveActivity / Launcher / Battery status badges.
    static let focus = Color(red: 0.71, green: 0.57, blue: 1.00)
    static let mic = Color(red: 1.00, green: 0.63, blue: 0.24)
    static let camera = Color(red: 0.33, green: 0.86, blue: 0.47)
    static let success = semanticPositive
    static let warning = semanticWarning
    static let danger = semanticCritical
    static let info = Color(red: 0.42, green: 0.70, blue: 1.00)
    static let timer = Color(red: 1.00, green: 0.62, blue: 0.04)

    // MARK: - Typography Scale
    static let windowTitle: Font = .system(size: 13, weight: .semibold, design: .rounded)
    static let sectionTitle: Font = .system(size: 10, weight: .semibold)
    static let controlLabel: Font = .system(size: 11.5, weight: .medium)
    static let controlSubLabel: Font = .system(size: 10, weight: .regular)
    static let metaFont: Font = .system(size: 9.5, weight: .medium)

    static func title(_ size: CGFloat = 11.5) -> Font { .system(size: size, weight: .semibold) }
    static func body(_ size: CGFloat = 10.5) -> Font { .system(size: size, weight: .regular) }
    static func caption(_ size: CGFloat = 9) -> Font { .system(size: size, weight: .medium) }
    static func numeral(_ size: CGFloat) -> Font { .system(size: size, weight: .semibold, design: .rounded) }
    static let eyebrow: Font = sectionTitle

    // MARK: - Reduced-Motion Safe Transitions
    static var smoothTransition: Animation {
        Motion.reduce ? .easeInOut(duration: 0.10) : .easeOut(duration: 0.16)
    }

    /// Glass vertical sheen gradient for tiles and subtle surfaces.
    static func glassTileGradient(active: Bool, hovering: Bool) -> LinearGradient {
        if active {
            let top = hovering ? 0.24 : 0.18
            let bottom = hovering ? 0.14 : 0.10
            return LinearGradient(
                colors: [.white.opacity(top), .white.opacity(bottom)],
                startPoint: .top,
                endPoint: .bottom
            )
        }
        let top = hovering ? 0.14 : 0.08
        let bottom = hovering ? 0.075 : 0.036
        return LinearGradient(
            colors: [.white.opacity(top), .white.opacity(bottom)],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    /// Glass vertical sheen gradient for circular and capsule controls.
    static func glassControlGradient(hovering: Bool, tint: Color? = nil) -> LinearGradient {
        if let tint {
            return LinearGradient(
                colors: [tint.opacity(hovering ? 0.30 : 0.20), tint.opacity(hovering ? 0.16 : 0.10)],
                startPoint: .top,
                endPoint: .bottom
            )
        }
        return LinearGradient(
            colors: [.white.opacity(hovering ? 0.22 : 0.135), .white.opacity(hovering ? 0.11 : 0.068)],
            startPoint: .top,
            endPoint: .bottom
        )
    }
}

// MARK: - Behind-Window Frosted Glass Backdrop

/// Real macOS frosted dark glass backdrop shared by the Dynamic Island surface, floating dock,
/// and Privacy Shield verification card. Respects darkAqua vibrancy cleanly across macOS 13–27.
struct IslandGlassBackdrop: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .hudWindow

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = .behindWindow
        view.state = .active
        view.appearance = NSAppearance(named: .darkAqua)
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        if nsView.material != material { nsView.material = material }
        nsView.state = .active
        nsView.appearance = NSAppearance(named: .darkAqua)
    }
}

/// Applies a smoked Liquid Glass behind-window frosted backdrop with top-lit optical sheen and
/// specular rim to floating capsules (such as the detached navigation dock and Privacy Shield status
/// pill). Uses `NSVisualEffectView` so borderless non-activating panels and offscreen snapshots
/// render with identical fidelity across macOS 13–27 while honoring Reduce Transparency.
struct NativeGlassCapsuleBackground: ViewModifier {
    var tint: Color = UI.glassObsidianMid.opacity(0.68)
    var interactive: Bool = true
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @ObservedObject private var settings = AppSettings.shared

    func body(content: Content) -> some View {
        let translucent = settings.translucentShade && !reduceTransparency
        content
            .background {
                ZStack {
                    if translucent {
                        IslandGlassBackdrop(material: .hudWindow)
                    }
                    Capsule().fill(
                        LinearGradient(
                            stops: [
                                .init(color: UI.glassObsidianBottom.opacity(translucent ? 0.78 : 0.96), location: 0.0),
                                .init(color: UI.glassObsidianMid.opacity(translucent ? 0.72 : 0.97), location: 0.48),
                                .init(color: UI.glassObsidianTop.opacity(translucent ? 0.84 : 0.99), location: 1.0),
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    if translucent {
                        Capsule().fill(
                            LinearGradient(
                                colors: [tint.opacity(0.28), .clear],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        RadialGradient(
                            colors: [.white.opacity(0.12), .white.opacity(0.02), .clear],
                            center: .top,
                            startRadius: 0,
                            endRadius: 120
                        )
                    }
                }
                .clipShape(Capsule())
            }
            .overlay(Capsule().strokeBorder(UI.glassRim, lineWidth: 0.85))
            .clipShape(Capsule())
    }
}

// MARK: - Interactive Button Style (Subtle Press Without Bouncing)

/// Native macOS subtle tactile press style: crisp opacity feedback on press with micro scale.
struct MonoPressableButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.86 : 1.0)
            .scaleEffect(configuration.isPressed && !Motion.reduce ? 0.985 : 1)
            .animation(Motion.reduce ? .easeOut(duration: 0.10) : .easeOut(duration: 0.13), value: configuration.isPressed)
    }
}

// MARK: - Surfaces

/// Unified smoked Liquid Glass card container with top-lit specular sheen, frosted hairline rim,
/// continuous corners, and subtle ambient depth. Optional `tint` adds a delicate semantic wash.
struct IslandCard: ViewModifier {
    var padding: CGFloat = UI.cardPadding
    var tint: Color? = nil
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @ObservedObject private var settings = AppSettings.shared

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: UI.cardRadius, style: .continuous)
        let translucent = settings.translucentShade && !reduceTransparency
        content
            .padding(padding)
            .background {
                ZStack {
                    if translucent {
                        shape.fill(UI.cardGlassGradient)
                    } else {
                        shape.fill(Color.white.opacity(0.06))
                    }
                    if let tint {
                        shape.fill(
                            LinearGradient(
                                colors: [tint.opacity(0.20), tint.opacity(0.04)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .transition(.opacity)
                    }
                }
                .animation(.easeInOut(duration: Motion.reduce ? 0.12 : 0.26), value: tint)
            }
            .overlay(
                shape.strokeBorder(
                    tint.map { t in
                        LinearGradient(
                            colors: [t.opacity(0.36), Color.white.opacity(0.07)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    } ?? UI.cardEdge,
                    lineWidth: 0.75
                )
            )
            .shadow(color: .black.opacity(translucent ? 0.18 : 0.10), radius: 6, y: 2)
    }
}

extension View {
    func islandCard(padding: CGFloat = UI.cardPadding, tint: Color? = nil) -> some View {
        modifier(IslandCard(padding: padding, tint: tint))
    }

    func liquidGlassCapsule(tint: Color = UI.glassObsidianMid.opacity(0.66), interactive: Bool = true) -> some View {
        modifier(NativeGlassCapsuleBackground(tint: tint, interactive: interactive))
    }
}

struct HairlineDivider: View {
    var body: some View {
        Rectangle()
            .fill(
                LinearGradient(
                    colors: [.white.opacity(0.03), .white.opacity(0.11), .white.opacity(0.03)],
                    startPoint: .leading,
                    endPoint: .trailing
                )
            )
            .frame(height: 0.75)
    }
}

// MARK: - Icons & Buttons

/// Compact glyph badge on a top-lit frosted glass squircle well.
struct IconBadge: View {
    let symbol: String
    var tint: Color = .white
    var size: CGFloat = 28
    var filled = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
        Image(systemName: symbol)
            .font(.system(size: size * 0.44, weight: .semibold))
            .foregroundStyle(filled ? Theme.on(tint) : tint)
            .frame(width: size, height: size)
            .background {
                if filled {
                    shape.fill(
                        LinearGradient(
                            colors: [tint, tint.opacity(0.84)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                } else {
                    shape.fill(
                        LinearGradient(
                            colors: [tint.opacity(0.22), tint.opacity(0.10)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                }
            }
            .overlay(
                shape.strokeBorder(
                    LinearGradient(
                        colors: [(filled ? Color.white : tint).opacity(0.32), (filled ? Color.white : tint).opacity(0.08)],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 0.65
                )
            )
    }
}

/// Circular Liquid Glass icon button with top-lit specular ring, hover lift, and accessibility label.
struct IconButton: View {
    let symbol: String
    var size: CGFloat = UI.headerButtonSize
    var tint: Color? = nil
    var active: Bool = false
    var help = ""
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size * 0.42, weight: .semibold))
                .foregroundStyle(foreground)
                .frame(width: size, height: size)
                .background {
                    if active {
                        Circle().fill(hovering ? AnyShapeStyle(UI.activeSurfaceHover) : AnyShapeStyle(UI.activeSurfaceGradient))
                    } else {
                        Circle().fill(UI.glassControlGradient(hovering: hovering, tint: tint))
                    }
                }
                .overlay(
                    Circle().strokeBorder(borderStyle, lineWidth: 0.65)
                )
                .contentShape(Circle())
        }
        .buttonStyle(MonoPressableButtonStyle())
        .onHover { hovering = $0 }
        .animation(UI.smoothTransition, value: hovering)
        .help(help)
        .accessibilityLabel(help.isEmpty ? symbol : help)
    }

    private var foreground: Color {
        if active { return UI.onActiveSurface }
        if let tint { return tint }
        return hovering ? UI.primaryText : Color.white.opacity(0.86)
    }

    private var borderStyle: LinearGradient {
        if active {
            return LinearGradient(colors: [.white.opacity(0.55), .clear], startPoint: .top, endPoint: .bottom)
        }
        if let tint {
            return LinearGradient(
                colors: [tint.opacity(hovering ? 0.48 : 0.30), tint.opacity(0.08)],
                startPoint: .top,
                endPoint: .bottom
            )
        }
        return hovering ? UI.controlHoverEdge : UI.controlEdge
    }
}

/// Compact Liquid Glass capsule button:
/// - `prominent` (without tint): satin white glass pill with dark obsidian ink.
/// - `prominent` (with semantic `tint`): luminous tinted glass pill with white ink & top specular rim.
/// - default: frosted obsidian glass pill with top-lit specular hairline rim and crisp hover lift.
struct PillButton: View {
    let title: String
    var symbol: String? = nil
    var prominent = false
    var tint: Color? = nil
    var small = false
    var help = ""
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4.5) {
                if let symbol {
                    Image(systemName: symbol)
                        .font(.system(size: small ? 9 : 10, weight: .semibold))
                }
                Text(title)
                    .font(.system(size: small ? 10 : 11, weight: .semibold))
                    .lineLimit(1)
                    .fixedSize()
            }
            .foregroundStyle(foreground)
            .padding(.horizontal, small ? 8.5 : 11)
            .frame(height: small ? 22 : 26)
            .background { backgroundStyle }
            .overlay(Capsule().strokeBorder(borderStyle, lineWidth: 0.65))
            .shadow(color: prominent ? .black.opacity(0.22) : .clear, radius: 4, y: 1.5)
            .contentShape(Capsule())
        }
        .buttonStyle(MonoPressableButtonStyle())
        .onHover { hovering = $0 }
        .animation(UI.smoothTransition, value: hovering)
        .help(help.isEmpty ? title : help)
        .accessibilityLabel(help.isEmpty ? title : help)
    }

    private var foreground: Color {
        if prominent {
            if tint != nil { return .white }
            return UI.onActiveSurface
        }
        if let tint { return tint }
        return hovering ? UI.primaryText : Color.white.opacity(0.88)
    }

    @ViewBuilder
    private var backgroundStyle: some View {
        if prominent {
            if let tint {
                Capsule().fill(
                    LinearGradient(
                        colors: [tint.opacity(hovering ? 1.0 : 0.94), tint.opacity(hovering ? 0.86 : 0.78)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
            } else {
                Capsule().fill(hovering ? AnyShapeStyle(UI.activeSurfaceHover) : AnyShapeStyle(UI.activeSurfaceGradient))
            }
        } else {
            Capsule().fill(UI.glassControlGradient(hovering: hovering, tint: tint))
        }
    }

    private var borderStyle: LinearGradient {
        if prominent {
            if tint != nil {
                return LinearGradient(colors: [.white.opacity(0.36), .white.opacity(0.08)], startPoint: .top, endPoint: .bottom)
            }
            return LinearGradient(colors: [.white.opacity(0.50), .clear], startPoint: .top, endPoint: .bottom)
        }
        if let tint {
            return LinearGradient(
                colors: [tint.opacity(hovering ? 0.50 : 0.34), tint.opacity(0.10)],
                startPoint: .top,
                endPoint: .bottom
            )
        }
        return hovering ? UI.controlHoverEdge : UI.controlEdge
    }
}

/// Frosted glass keyboard shortcut badge (`⌥ Space`, `↩`).
struct KeyCap: View {
    let text: String

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 5.5, style: .continuous)
        Text(text)
            .font(.system(size: 10, weight: .medium, design: .rounded))
            .foregroundStyle(UI.secondaryText)
            .padding(.horizontal, 6)
            .padding(.vertical, 2.5)
            .background(UI.glassControlGradient(hovering: false), in: shape)
            .overlay(shape.strokeBorder(UI.controlEdge, lineWidth: 0.6))
    }
}

/// Compact frosted status chip used in hover / live status readouts.
struct StatusPill: View {
    let symbol: String
    let text: String
    let tint: Color
    var iconOnly = false

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: symbol).font(.system(size: 9, weight: .bold))
            if !iconOnly {
                Text(text).font(.system(size: 9.5, weight: .semibold)).lineLimit(1).fixedSize()
            }
        }
        .foregroundStyle(tint)
        .padding(.horizontal, iconOnly ? 7 : 8)
        .frame(height: 22)
        .background(
            LinearGradient(colors: [tint.opacity(0.22), tint.opacity(0.12)], startPoint: .top, endPoint: .bottom),
            in: Capsule()
        )
        .overlay(
            Capsule().strokeBorder(
                LinearGradient(colors: [tint.opacity(0.36), tint.opacity(0.10)], startPoint: .top, endPoint: .bottom),
                lineWidth: 0.6
            )
        )
        .help(text)
    }
}

/// Compact frosted glass status indicator pill with optional dot (defaults to monochrome; semantic tint
/// only when expressing warning/error/active connection status).
struct CompactStatusPill: View {
    var symbol: String? = nil
    let text: String
    var dotColor: Color? = nil
    var emphasized: Bool = false

    var body: some View {
        HStack(spacing: 3.5) {
            if let dotColor {
                Circle()
                    .fill(dotColor)
                    .frame(width: 4.5, height: 4.5)
            }
            if let symbol {
                Image(systemName: symbol)
                    .font(.system(size: 8.5, weight: .semibold))
            }
            Text(text)
                .font(.system(size: 9, weight: .semibold))
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
        }
        .foregroundStyle(emphasized ? UI.primaryText : UI.secondaryText)
        .padding(.horizontal, 6.5)
        .frame(height: 18)
        .background(UI.glassTileGradient(active: emphasized, hovering: false), in: Capsule())
        .overlay(
            Capsule().strokeBorder(emphasized ? UI.tileActiveEdge : UI.controlEdge, lineWidth: 0.6)
        )
    }
}

/// Consistent section header row: 14 pt mark, tracked uppercase label, optional count badge, and trailing actions.
struct Eyebrow<Trailing: View>: View {
    enum Mark { case symbol(String), image(NSImage) }

    let mark: Mark
    let title: String
    var count: Int? = nil
    @ViewBuilder let trailing: () -> Trailing

    init(symbol: String, _ title: String, count: Int? = nil, @ViewBuilder trailing: @escaping () -> Trailing) {
        self.mark = .symbol(symbol); self.title = title; self.count = count; self.trailing = trailing
    }
    init(image: NSImage, _ title: String, count: Int? = nil, @ViewBuilder trailing: @escaping () -> Trailing) {
        self.mark = .image(image); self.title = title; self.count = count; self.trailing = trailing
    }

    var body: some View {
        HStack(spacing: 5) {
            switch mark {
            case .symbol(let s):
                Image(systemName: s)
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(UI.secondaryText)
                    .frame(width: 12, height: 12)
            case .image(let i):
                Image(nsImage: i)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 13, height: 13)
            }
            Text(title.uppercased())
                .font(UI.sectionTitle)
                .tracking(0.6)
                .foregroundStyle(UI.secondaryText)
                .lineLimit(1)
            if let count, count > 1 {
                Text("\(count)")
                    .font(.system(size: 9, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(UI.secondaryText)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(UI.glassControlGradient(hovering: false), in: Capsule())
                    .overlay(Capsule().strokeBorder(UI.controlEdge, lineWidth: 0.5))
            }
            Spacer(minLength: 4)
            HStack(spacing: 5) { trailing() }
        }
    }
}

extension Eyebrow where Trailing == EmptyView {
    init(symbol: String, _ title: String, count: Int? = nil) {
        self.init(symbol: symbol, title, count: count) { EmptyView() }
    }
}

// MARK: - Reusable Expandable Disclosure Trigger

/// Clean native glass disclosure trigger row for revealing secondary controls or detailed views inside a
/// shared frosted surface.
struct ExpandableDisclosureRow: View {
    let symbol: String
    let title: String
    var summary: String? = nil
    let isExpanded: Bool
    var help: String = ""
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: UI.pillRadius, style: .continuous)
        Button {
            Feedback.tap()
            action()
        } label: {
            HStack(spacing: 5) {
                Image(systemName: symbol)
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(isExpanded ? UI.primaryText : UI.secondaryText)
                    .frame(width: 12)
                Text(title)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(isExpanded ? UI.primaryText : Color.white.opacity(0.80))
                    .lineLimit(1)
                if let summary, !summary.isEmpty, !isExpanded {
                    Text("· \(summary)")
                        .font(.system(size: 9.5, weight: .regular))
                        .foregroundStyle(UI.tertiaryText)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                Spacer(minLength: 4)
                Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(isExpanded ? UI.primaryText : UI.secondaryText)
            }
            .padding(.horizontal, 6.5)
            .padding(.vertical, 4)
            .background {
                if hovering || isExpanded {
                    shape.fill(UI.glassTileGradient(active: false, hovering: hovering))
                }
            }
            .overlay(
                shape.strokeBorder(
                    hovering || isExpanded ? UI.tileEdge : LinearGradient(colors: [.clear], startPoint: .top, endPoint: .bottom),
                    lineWidth: 0.6
                )
            )
            .contentShape(shape)
        }
        .buttonStyle(MonoPressableButtonStyle())
        .onHover { hovering = $0 }
        .animation(UI.smoothTransition, value: hovering)
        .help(help.isEmpty ? title : help)
        .accessibilityLabel(title)
        .accessibilityValue(isExpanded ? "Expanded" : "Collapsed")
    }
}

// MARK: - Controls

/// Horizontal frosted glass progress track shared by scrubbers, battery bar, and HUD bars.
struct TrackBar: View {
    let fraction: Double
    var tint: Color = UI.trackFill
    var height: CGFloat = 4

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(UI.track)
                    .overlay(Capsule().strokeBorder(.white.opacity(0.08), lineWidth: 0.5))
                Capsule()
                    .fill(tint)
                    .frame(width: geo.size.width * CGFloat(max(0, min(1, fraction))))
            }
        }
        .frame(height: height)
    }
}

/// Dense Apple Native Liquid Glass slider with hover/drag thumb reveal, smooth scrubbing, and numeric readout.
struct MonoSliderRow: View {
    let lowSymbol: String
    let highSymbol: String
    let title: String
    let value: Double
    var disabled: Bool = false
    let onChange: (Double) -> Void
    @State private var hovering = false
    @State private var dragging = false

    var body: some View {
        VStack(alignment: .leading, spacing: 3.5) {
            HStack(spacing: 5) {
                Text(title.uppercased())
                    .font(UI.sectionTitle)
                    .tracking(0.55)
                    .foregroundStyle(UI.secondaryText)
                Spacer()
                Text("\(Int((min(max(value, 0), 1) * 100).rounded()))%")
                    .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(UI.primaryText.opacity(0.88))
            }

            HStack(spacing: 6) {
                Image(systemName: lowSymbol)
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(UI.secondaryText)
                    .frame(width: 11)

                GeometryReader { geo in
                    let w = max(1, geo.size.width)
                    let clamped = min(max(value, 0), 1)
                    let x = w * CGFloat(clamped)
                    let barH: CGFloat = (hovering || dragging) && !disabled ? 6 : 4.5
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(Color.black.opacity(0.28))
                            .overlay(Capsule().fill(Color.white.opacity(0.11)))
                            .overlay(Capsule().strokeBorder(Color.white.opacity(0.10), lineWidth: 0.5))
                            .frame(height: barH)
                        Capsule()
                            .fill(UI.activeSurfaceGradient)
                            .frame(width: max(0, x), height: barH)
                        Circle()
                            .fill(Color.white)
                            .frame(width: 11, height: 11)
                            .offset(x: min(max(0, x - 5.5), w - 11))
                            .shadow(color: .black.opacity(0.38), radius: 2.5, y: 1)
                            .opacity((hovering || dragging) && !disabled ? 1 : 0)
                    }
                    .frame(maxHeight: .infinity)
                    .contentShape(Rectangle().inset(by: -5))
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { drag in
                                guard !disabled else { return }
                                dragging = true
                                onChange(Double(drag.location.x / w))
                            }
                            .onEnded { _ in dragging = false }
                    )
                }
                .frame(height: 12)
                .onHover { hovering = $0 }
                .animation(UI.smoothTransition, value: hovering)

                Image(systemName: highSymbol)
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(UI.secondaryText)
                    .frame(width: 11)
            }
        }
        .opacity(disabled ? 0.42 : 1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue("\(Int((min(max(value, 0), 1) * 100).rounded())) percent")
    }
}

/// Dense Apple Native Liquid Glass toggle tile designed to sit cleanly inside a shared Control Center
/// surface. Enabled state uses a satin-white icon disc with obsidian glyph and elevated top-lit glass;
/// off state uses recessed smoked glass with quiet secondary typography.
struct ControlModule: View {
    let symbol: String
    let title: String
    let status: String
    let on: Bool
    var semanticTint: Color? = nil
    var disabled: Bool = false
    var help = ""
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: UI.tileRadius, style: .continuous)
        Button {
            guard !disabled else { return }
            Feedback.tap()
            action()
        } label: {
            let showTrailingDetail = status != "On" && status != "Off" && !status.isEmpty
            HStack(spacing: 6) {
                Image(systemName: symbol)
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(iconForeground)
                    .frame(width: 21, height: 21)
                    .background(iconBackground, in: Circle())
                    .overlay(
                        Circle().strokeBorder(
                            on ? Color.white.opacity(0.35) : Color.white.opacity(hovering ? 0.22 : 0.10),
                            lineWidth: 0.55
                        )
                    )
                    .shadow(color: on ? .black.opacity(0.24) : .clear, radius: 3, y: 1)
                Text(title)
                    .font(UI.controlLabel)
                    .foregroundStyle(on ? UI.primaryText : Color.white.opacity(0.82))
                    .lineLimit(1)
                    .minimumScaleFactor(0.88)
                    .layoutPriority(1)
                Spacer(minLength: 2)
                if showTrailingDetail {
                    Text(status)
                        .font(UI.controlSubLabel)
                        .foregroundStyle(statusForeground)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }
            .padding(.horizontal, 6.5)
            .frame(maxWidth: .infinity)
            .frame(height: UI.toggleHeight)
            .background(UI.glassTileGradient(active: on, hovering: hovering), in: shape)
            .overlay(shape.strokeBorder(tileBorder, lineWidth: 0.65))
            .contentShape(shape)
        }
        .buttonStyle(MonoPressableButtonStyle())
        .disabled(disabled)
        .opacity(disabled ? 0.44 : 1)
        .onHover { hovering = $0 }
        .animation(UI.smoothTransition, value: hovering)
        .animation(UI.smoothTransition, value: on)
        .help(help.isEmpty ? "\(title): \(status)" : help)
        .accessibilityLabel(title)
        .accessibilityValue(status)
    }

    private var iconBackground: Color {
        if on {
            if let semanticTint { return semanticTint }
            return UI.activeSurface
        }
        return hovering ? UI.controlHoverFill : UI.controlFill
    }

    private var iconForeground: Color {
        if on {
            if let semanticTint { return Theme.on(semanticTint) }
            return UI.onActiveSurface
        }
        return Color.white.opacity(hovering ? 0.94 : 0.80)
    }

    private var statusForeground: Color {
        if on {
            if let semanticTint { return semanticTint }
            return Color.white.opacity(0.76)
        }
        return UI.secondaryText
    }

    private var tileBorder: LinearGradient {
        if on { return UI.tileActiveEdge }
        return hovering ? UI.tileHoverEdge : UI.tileEdge
    }
}
