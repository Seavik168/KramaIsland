import AppKit
import CoreGraphics

extension NSScreen {
    /// Stable hardware display identifier (`NSScreenNumber`).
    var displayID: CGDirectDisplayID {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
    }
}

/// Snapshot the display metrics. NSScreen may change in place as the menu bar,
/// safe area or display configuration changes during wake and Space transitions.
struct NotchGeometry: Equatable {
    let displayID: CGDirectDisplayID
    let frame: CGRect
    let visibleFrame: CGRect
    let islandFrame: CGRect
    let notchWidth: CGFloat
    let notchHeight: CGFloat
    let hasNotch: Bool

    var floatsBelowMenu: Bool { islandFrame.maxY < frame.maxY }

    var contentInset: CGFloat { floatsBelowMenu ? 12 : notchHeight }

    init(screen: NSScreen) {
        var builtInTouch = false
        #if compiler(>=6.4)
        if #available(macOS 27, *) {
            builtInTouch = CGDisplayIsBuiltin(screen.displayID) != 0 && screen.touchCapabilities.contains(.multiTouch)
        }
        #endif
        let gap = screen.auxiliaryTopLeftArea.flatMap { left in
            screen.auxiliaryTopRightArea.map { $0.minX - left.maxX }
        }
        self.init(displayID: screen.displayID, frame: screen.frame, visibleFrame: screen.visibleFrame,
                  safeTop: screen.safeAreaInsets.top, cameraWidth: gap, builtInTouch: builtInTouch,
                  placement: AppSettings.shared.islandPlacement)
    }

    init(displayID: CGDirectDisplayID, frame: CGRect, visibleFrame: CGRect, safeTop: CGFloat,
         cameraWidth: CGFloat?, builtInTouch: Bool, placement: String) {
        self.displayID = displayID
        self.frame = frame
        self.visibleFrame = visibleFrame
        // Touch capability is a placement heuristic, not a hardware model check.
        let floating = placement == "below" || (placement != "edge" && builtInTouch)
        let bar = max(0, frame.maxY - visibleFrame.maxY)
        let inset = floating ? max(safeTop, bar, 28) + 6 : 0
        islandFrame = CGRect(x: frame.minX, y: frame.minY, width: frame.width, height: max(0, frame.height - inset))
        hasNotch = !floating && safeTop > 0
        notchHeight = hasNotch ? safeTop : (floating ? 28 : max(26, min(36, bar > 0 ? bar : 28)))
        notchWidth = hasNotch ? max(140, cameraWidth ?? 0) : 126
    }

    /// The system menu bar must stay clickable even during file and window drags.
    func containsIslandPoint(_ point: CGPoint, width: CGFloat, height: CGFloat,
                             horizontalPad: CGFloat, bottomPad: CGFloat) -> Bool {
        let top = islandFrame.maxY
        return point.y <= top + (floatsBelowMenu ? 0 : 4)
            && point.y >= top - height - bottomPad
            && abs(point.x - islandFrame.midX) <= width / 2 + horizontalPad
    }

    private static func cursorScreen(in screens: [NSScreen]) -> NSScreen? {
        let point = NSEvent.mouseLocation
        return screens.first { $0.frame.contains(point) } ?? screens.first { $0 == NSScreen.main } ?? screens.first
    }

    static var activeCursorDisplayID: CGDirectDisplayID {
        cursorScreen(in: NSScreen.screens)?.displayID ?? CGMainDisplayID()
    }

    /// All displays that should host a Dynamic Island according to Settings ▸ Visibility ▸ Show island on.
    ///
    /// - `"all"` (default): every connected display gets its own independent Dynamic Island.
    /// - `"cursor"`: one Dynamic Island that automatically follows the pointer across displays.
    /// - `"auto"`: notched built-in display only.
    /// - `"main"`: primary display only.
    /// - `<localizedName>`: pinned to a specific display by name.
    static var targetScreens: [NSScreen] {
        let screens = NSScreen.screens
        guard !screens.isEmpty else { return NSScreen.main.map { [$0] } ?? [] }
        let pref = AppSettings.shared.displayPreference
        switch pref {
        case "all", "":
            return screens
        case "cursor":
            return cursorScreen(in: screens).map { [$0] } ?? []
        case "main":
            return [NSScreen.main ?? screens[0]]
        case "auto":
            return [screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.main ?? screens[0]]
        default:
            if let match = screens.first(where: { $0.localizedName == pref }) {
                return [match]
            }
            return screens
        }
    }

    static var currentScreen: NSScreen? {
        cursorScreen(in: targetScreens)
    }

    /// No live screens can be reported briefly while closing the lid.
    /// The panel manager retains the last snapshot until displays return.
    static var current: NotchGeometry {
        if let screen = currentScreen { return NotchGeometry(screen: screen) }
        return NotchGeometry(displayID: CGMainDisplayID(), frame: .zero, visibleFrame: .zero,
                             safeTop: 0, cameraWidth: nil, builtInTouch: false, placement: "edge")
    }
}
