import CoreGraphics

/// What the island is showing.
/// Precedence: launcher > shade > banner > expanded (hover / drag) > hello > volume > activity > compact > collapsed.
enum IslandMode: Equatable {
    case collapsed   // matches the physical notch (or compact idle pill on non-notch screens)
    case compact     // notch + sleek balanced ears (or full compact Dynamic Island pill on non-notch screens)
    case hello       // iconic iOS/macOS cursive "hello" startup greeting on Mac start or restart
    case volume      // dedicated flagship interactive volume HUD (replaces native macOS volume OSD)
    case activity    // a short live-activity HUD: charger, download, AirPods, timer done…
    case securityAlert // file threat scan result, unauthorized persistence, or active intrusion alert
    case banner      // a notification dropped in
    case expanded    // hover: status, timer, next event, media card
    case smartTiling // dragging a window onto the island: interactive layout picker & multi-window session
    case shade       // click: iOS/Android-style media + notification shade
    case launcher    // hotkey: Spotlight-style search

    /// Relative physical expansion tier used to select directional spring physics.
    var expansionRank: Int {
        switch self {
        case .collapsed: return 0
        case .compact: return 1
        case .activity, .volume, .hello: return 2
        case .banner, .securityAlert: return 3
        case .expanded: return 4
        case .smartTiling, .launcher, .shade: return 5
        }
    }
}

/// Stable content branch identity inside `IslandSurfaceLayout`.
/// Hover-expanded widget preview and click-open Shade share `.workspace` so promoting hover to
/// Shade keeps the exact same SwiftUI subtree without flickering or re-animating content.
enum IslandBranchID: Equatable {
    case collapsed
    case compact
    case hello
    case volume
    case activity
    case securityAlert
    case banner
    case hoverCard
    case smartTiling
    case workspace
    case launcher
}

/// Directional motion class computed between two consecutive `IslandLayout` snapshots.
enum IslandTransitionKind: Equatable {
    case expand
    case collapse
    case compactResize
    case liveActivity
    case workspaceSwitch

    static func classify(from previous: IslandLayout?, to next: IslandLayout) -> IslandTransitionKind {
        guard let previous else {
            return next.effectiveExpansionRank <= 1 ? .compactResize : .expand
        }
        let prevRank = previous.effectiveExpansionRank
        let nextRank = next.effectiveExpansionRank

        if prevRank <= 1 && nextRank <= 1 {
            return .compactResize
        }
        if nextRank > prevRank {
            return nextRank <= 3 ? .liveActivity : .expand
        }
        if nextRank < prevRank {
            return .collapse
        }
        if next.mode == .shade || next.mode == .expanded || next.mode == .launcher || next.mode == .smartTiling {
            return .workspaceSwitch
        }
        return .liveActivity
    }
}

/// Pure description of the island's shape, shared by the SwiftUI view and the NSPanel.
///
/// Everything is one black surface flush with the top of the screen with liquid concave top
/// shoulders and rounded bottom corners, so the notch and whatever drops down read as one object.
struct IslandLayout: Equatable {
    var mode: IslandMode = .collapsed
    var showsMedia = false     // expanded content includes the Now Playing card
    var previewWidgets = false
    var isBatteryAlert = false
    var showsFooter = false    // expanded content includes the recent-notification / hint line
    var compactEars = false    // compact state has something to show beside the notch

    // User-configurable horizontal & vertical island dimensions (Settings ▸ General ▸ Dynamic Island Size).
    var customWidth: CGFloat = IslandLayout.defaultShadeWidth
    var customHeight: CGFloat = IslandLayout.defaultShadeHeight
    var compactWidthOffset: CGFloat = 0
    var compactHeightOffset: CGFloat = 0
    var smartTilingWidth: CGFloat = 668

    static let earWidth: CGFloat = 34
    static let nonNotchCompactWidth: CGFloat = 236
    static let defaultShadeWidth: CGFloat = 1024
    var workspace: ShadeTab?
    var musicSubtitlesOpen = false
    var dockHidden = false
    var dockSpacing: CGFloat { workspace == nil ? Self.dockGap : 12 }
    var dockBarHeight: CGFloat { workspace == nil ? Self.dockHeight : 32 }
    static let dockHeight: CGFloat = 34
    static let dockGap: CGFloat = 7
    var hasDock: Bool { mode == .shade || (mode == .expanded && previewWidgets) }
    var dockInset: CGFloat { hasDock && !dockHidden ? dockBarHeight + dockSpacing : 0 }

    /// Let clicks beside the detached dock pass through to the desktop.
    func hitWidth(_ width: CGFloat, height: CGFloat, distanceFromTop: CGFloat, dockWidth: CGFloat? = nil) -> CGFloat {
        guard hasDock, height > dockInset, distanceFromTop > height - dockInset else { return width }
        return min(width, dockWidth ?? 310)
    }
    static let defaultShadeHeight: CGFloat = 244
    static let launcherWidth: CGFloat = 540

    // Max heights of the open content below the notch; the black surface hugs the real content.
    static let activityMaxHeight: CGFloat = 68
    static let expandedMaxHeight: CGFloat = 400
    static let bannerMaxHeight: CGFloat = 88
    static let shadeMaxHeight: CGFloat = 760
    static let launcherMaxHeight: CGFloat = 520

    var isBanner: Bool { mode == .banner }
    var isOpen: Bool { mode == .shade || mode == .launcher }

    /// Effective physical expansion tier accounting for full-width widget previews on hover.
    var effectiveExpansionRank: Int {
        if mode == .expanded && previewWidgets { return 5 }
        return mode.expansionRank
    }

    /// Stable branch key shared between `.expanded` widget previews and `.shade`.
    var branchID: IslandBranchID {
        switch mode {
        case .collapsed: return .collapsed
        case .compact: return .compact
        case .hello: return .hello
        case .volume: return .volume
        case .activity: return .activity
        case .securityAlert: return .securityAlert
        case .banner: return .banner
        case .expanded: return previewWidgets ? .workspace : .hoverCard
        case .smartTiling: return .smartTiling
        case .shade: return .workspace
        case .launcher: return .launcher
        }
    }

    /// Resting/compact vertical height of the Dynamic Island bar.
    func compactHeight(_ geo: NotchGeometry) -> CGFloat {
        geo.notchHeight + max(0, compactHeightOffset)
    }

    /// Horizontal ear width on notched MacBooks, incorporating any user compact-width adjustment.
    func effectiveEarWidth(_ geo: NotchGeometry) -> CGFloat {
        max(24, Self.earWidth + compactWidthOffset / 2)
    }

    /// Clamped vertical height budget for the Shade's scrollable content area on the active display.
    func shadeScrollHeight(_ geo: NotchGeometry) -> CGFloat {
        let maxOnScreen = max(200, geo.visibleFrame.intersection(geo.islandFrame).height - geo.notchHeight - 116)
        return max(200, min(customHeight, maxOnScreen))
    }

    /// Clamped vertical height for the Launcher results list.
    func launcherListHeight(_ geo: NotchGeometry) -> CGFloat {
        let scaled = max(360, customHeight * 0.85)
        let maxOnScreen = max(220, geo.visibleFrame.intersection(geo.islandFrame).height - geo.notchHeight - 180)
        return max(220, min(scaled, maxOnScreen))
    }

    /// Outward concave fillet where the island meets the top bezel.
    var shoulderRadius: CGFloat {
        if workspace != nil { return 18 }
        switch mode {
        case .collapsed, .compact: return 6
        case .volume, .activity, .banner: return 8
        case .hello: return 11
        default: return 10
        }
    }

    var cornerRadius: CGFloat {
        if workspace != nil { return 36 }
        switch mode {
        case .collapsed, .compact: return compactHeightOffset > 6 ? 15 : 11
        case .hello: return 30
        case .volume: return 20
        case .activity: return 18
        case .banner: return 22
        case .securityAlert: return 20
        case .smartTiling: return 22
        default: return 22
        }
    }

    /// Usable inner body width of the island (excluding top bezel shoulder flares).
    func bodyWidth(_ geo: NotchGeometry) -> CGFloat {
        let w = geo.notchWidth
        let maxScreenBody = max(360, geo.frame.width - 48)
        let targetOpen = min(maxScreenBody, max(360, customWidth))
        // Keep transient HUDs, notification banners, and hover readouts focused & sleek even when
        // the Shade Control Center opens wide in landscape mode.
        let compactOpen = min(maxScreenBody, min(max(396, targetOpen * 0.60), 456))

        switch mode {
        case .collapsed:
            return min(maxScreenBody, max(w, w + max(0, compactWidthOffset)))
        case .compact:
            guard compactEars else {
                return min(maxScreenBody, max(w, w + max(0, compactWidthOffset)))
            }
            if geo.hasNotch {
                return min(maxScreenBody, w + 2 * effectiveEarWidth(geo))
            } else {
                return min(maxScreenBody, max(200, Self.nonNotchCompactWidth + compactWidthOffset))
            }
        case .hello:
            return min(maxScreenBody, max(w + 136, 336))
        case .volume:
            return min(compactOpen, max(w + 180, 384))
        case .activity:
            if isBatteryAlert { return min(maxScreenBody, max(w, 236)) }
            return min(compactOpen, max(w + 200, 384))
        case .securityAlert:
            return min(maxScreenBody, max(w + 236, 444))
        case .banner:
            return min(maxScreenBody, max(w + 172, 376))
        case .expanded:
            if previewWidgets { return targetOpen }
            return min(maxScreenBody, showsMedia ? 412 : 368)
        case .smartTiling:
            return min(maxScreenBody, smartTilingWidth)
        case .shade:
            if workspace == .music && musicSubtitlesOpen {
                return min(maxScreenBody, 700)
            }
            return min(targetOpen, workspace?.preferredWidth ?? targetOpen)
        case .launcher:
            return min(maxScreenBody, max(Self.launcherWidth, min(targetOpen, 720)))
        }
    }

    /// Total width including the concave top-bezel shoulders on each side.
    func surfaceWidth(_ geo: NotchGeometry) -> CGFloat {
        bodyWidth(geo) + (geo.floatsBelowMenu ? 0 : shoulderRadius * 2)
    }
}
