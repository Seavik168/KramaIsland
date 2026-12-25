import AppKit
import Foundation
import SwiftUI

/// Platform-independent action descriptors & dispatchers backing KramaIsland's native
/// macOS 27.3+ App Intents, Apple Shortcuts, and Siri AI App Skills.
enum KramaWindowLayoutChoice: String, CaseIterable, Sendable {
    case leftHalf
    case rightHalf
    case fillScreen
    case center
    case splitTwo
    case threeColumns
    case gridFour

    var label: String {
        switch self {
        case .leftHalf: return "Left Half"
        case .rightHalf: return "Right Half"
        case .fillScreen: return "Fill Screen"
        case .center: return "Centered"
        case .splitTwo: return "Two Split (50/50)"
        case .threeColumns: return "Three Columns"
        case .gridFour: return "2×2 Four Grid"
        }
    }
}

enum KramaSecurityScanChoice: String, CaseIterable, Sendable {
    case deepMacCheck
    case hiddenFiles

    var label: String {
        switch self {
        case .deepMacCheck: return "Deep Mac Security Check"
        case .hiddenFiles: return "Hidden Files Scan"
        }
    }
}

@MainActor
enum KramaIntentDispatcher {
    static func startTimer(minutes: Int, on state: IslandState? = IslandState.shared) -> String {
        let clamped = max(1, min(180, minutes))
        guard let state else { return "KramaIsland is not running." }
        state.timer.start(minutes: clamped)
        state.closeLauncher()
        return "Started a \(clamped)-minute timer in KramaIsland."
    }

    static func toggleTimer(on state: IslandState? = IslandState.shared) -> String {
        guard let state else { return "KramaIsland is not running." }
        guard state.timer.isActive else { return "No active timer is running in KramaIsland." }
        let wasRunning = state.timer.isRunning
        state.timer.toggle()
        return wasRunning ? "Paused the KramaIsland timer." : "Resumed the KramaIsland timer."
    }

    static func stopTimer(on state: IslandState? = IslandState.shared) -> String {
        guard let state else { return "KramaIsland is not running." }
        guard state.timer.isActive else { return "No active timer to stop." }
        state.timer.reset()
        return "Stopped the KramaIsland timer."
    }

    static func setQuietMode(enabled: Bool?, durationMinutes: Int? = nil, on state: IslandState? = IslandState.shared) -> String {
        let settings = AppSettings.shared
        let target = enabled ?? !settings.quietManualOn
        if target, let minutes = durationMinutes, minutes > 0 {
            let clamped = max(1, min(480, minutes))
            settings.setQuiet(true, for: TimeInterval(clamped) * 60)
            state?.refreshQuiet()
            return "Enabled Quiet Mode for \(clamped) minutes."
        }
        settings.setQuiet(target)
        state?.refreshQuiet()
        return target ? "Enabled Quiet Mode in KramaIsland." : "Disabled Quiet Mode in KramaIsland."
    }

    static func setKeepAwake(enabled: Bool?, on state: IslandState? = IslandState.shared) -> String {
        let caffeine = state?.caffeine ?? Caffeine.shared
        let target = enabled ?? !caffeine.isOn
        caffeine.set(target)
        return target ? "Keep Awake is now active." : "Keep Awake is now off."
    }

    static func lockWithPrivacyShield(on state: IslandState? = IslandState.shared) -> String {
        let engine = state?.faceScan ?? FaceScanEngine.shared
        engine.activatePrivacyShield()
        return "Activated KramaIsland Privacy Shield."
    }

    static func runSecurityScan(_ kind: KramaSecurityScanChoice, on state: IslandState? = IslandState.shared) -> String {
        let engine = state?.security ?? SecurityShieldEngine.shared
        switch kind {
        case .deepMacCheck:
            engine.runFullMacSecurityCheck(showResultInIsland: true)
            return "Started a Deep Mac Security Check in KramaIsland."
        case .hiddenFiles:
            engine.runDeepHiddenFilesScan(showResultInIsland: true)
            return "Started a Hidden Files Scan in KramaIsland."
        }
    }

    static func tileWindows(_ choice: KramaWindowLayoutChoice, on state: IslandState? = IslandState.shared) -> String {
        let manager = state?.windowManager ?? WindowManager.shared
        let ok: Bool
        switch choice {
        case .leftHalf: ok = manager.snap(.leftHalf)
        case .rightHalf: ok = manager.snap(.rightHalf)
        case .fillScreen: ok = manager.snap(.maximize)
        case .center: ok = manager.snap(.center)
        case .splitTwo: ok = manager.tile(.splitTwo)
        case .threeColumns: ok = manager.tile(.threeColumns)
        case .gridFour: ok = manager.tile(.gridFour)
        }
        return ok
            ? "Arranged windows using \(choice.label)."
            : "Could not arrange windows. Check \(Permission.accessibility.title) access for the target app."
    }

    static func postCustomActivity(
        title: String,
        subtitle: String = "",
        symbol: String = "sparkles",
        durationSeconds: Double = 6.0,
        on state: IslandState? = IslandState.shared
    ) -> String {
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanTitle.isEmpty else { return "Provide a title for the Dynamic Island activity." }
        let cleanSymbol = symbol.trimmingCharacters(in: .whitespacesAndNewlines)
        let clampedDuration = max(2.0, min(60.0, durationSeconds))
        let activity = LiveActivity(
            id: "intent.\(UUID().uuidString)",
            kind: .custom,
            symbol: cleanSymbol.isEmpty ? "sparkles" : cleanSymbol,
            title: cleanTitle,
            subtitle: subtitle.trimmingCharacters(in: .whitespacesAndNewlines),
            progress: nil,
            tint: UI.info,
            duration: clampedDuration
        )
        (state?.activities ?? ActivityCenter.shared).show(activity)
        return "Displayed \"\(cleanTitle)\" in KramaIsland."
    }
}

#if compiler(>=6.4) && canImport(AppIntents)
import AppIntents

@available(macOS 27.3, *)
enum KramaWindowLayoutAppEnum: String, AppEnum {
    case leftHalf
    case rightHalf
    case fillScreen
    case center
    case splitTwo
    case threeColumns
    case gridFour

    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Window Layout"
    static var caseDisplayRepresentations: [KramaWindowLayoutAppEnum: DisplayRepresentation] = [
        .leftHalf: "Left Half",
        .rightHalf: "Right Half",
        .fillScreen: "Fill Screen",
        .center: "Centered",
        .splitTwo: "Two Split (50/50)",
        .threeColumns: "Three Columns",
        .gridFour: "2×2 Four Grid",
    ]

    var choice: KramaWindowLayoutChoice {
        KramaWindowLayoutChoice(rawValue: rawValue) ?? .fillScreen
    }
}

@available(macOS 27.3, *)
enum KramaSecurityScanAppEnum: String, AppEnum {
    case deepMacCheck
    case hiddenFiles

    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Security Scan Type"
    static var caseDisplayRepresentations: [KramaSecurityScanAppEnum: DisplayRepresentation] = [
        .deepMacCheck: "Deep Mac Security Check",
        .hiddenFiles: "Hidden Files Scan",
    ]

    var choice: KramaSecurityScanChoice {
        KramaSecurityScanChoice(rawValue: rawValue) ?? .deepMacCheck
    }
}

@available(macOS 27.3, *)
@AppIntent(.tool)
struct StartTimerIntent: AppIntent {
    static var title: LocalizedStringResource = "Start KramaIsland Timer"
    static var description = IntentDescription(
        "Starts a countdown or Pomodoro timer in KramaIsland and mirrors it to the macOS Live Activity.",
        categoryName: "Focus"
    )
    static var openAppWhenRun: Bool = false

    @Parameter(title: "Duration (Minutes)", description: "Length of the countdown in minutes (1–180).", default: 25)
    var minutes: Int

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let message = KramaIntentDispatcher.startTimer(minutes: minutes)
        return .result(dialog: IntentDialog(stringLiteral: message))
    }
}

@available(macOS 27.3, *)
@AppIntent(.tool)
struct ToggleTimerIntent: AppIntent {
    static var title: LocalizedStringResource = "Pause or Resume KramaIsland Timer"
    static var description = IntentDescription(
        "Pauses the running countdown timer or resumes a paused timer in KramaIsland.",
        categoryName: "Focus"
    )
    static var openAppWhenRun: Bool = false

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let message = KramaIntentDispatcher.toggleTimer()
        return .result(dialog: IntentDialog(stringLiteral: message))
    }
}

@available(macOS 27.3, *)
@AppIntent(.tool)
struct StopTimerIntent: AppIntent {
    static var title: LocalizedStringResource = "Stop KramaIsland Timer"
    static var description = IntentDescription(
        "Stops and resets the active countdown timer and clears its Live Activity.",
        categoryName: "Focus"
    )
    static var openAppWhenRun: Bool = false

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let message = KramaIntentDispatcher.stopTimer()
        return .result(dialog: IntentDialog(stringLiteral: message))
    }
}

@available(macOS 27.3, *)
@AppIntent(.tool)
struct SetQuietModeIntent: AppIntent {
    static var title: LocalizedStringResource = "Set KramaIsland Quiet Mode"
    static var description = IntentDescription(
        "Turns KramaIsland Quiet Mode on or off, optionally for a specific number of minutes.",
        categoryName: "Focus"
    )
    static var openAppWhenRun: Bool = false

    @Parameter(title: "Enable Quiet Mode", description: "True to enable Quiet Mode, false to disable it, or omit to toggle.")
    var enabled: Bool?

    @Parameter(title: "Duration (Minutes)", description: "Optional duration in minutes before Quiet Mode turns off automatically.")
    var durationMinutes: Int?

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let message = KramaIntentDispatcher.setQuietMode(enabled: enabled, durationMinutes: durationMinutes)
        return .result(dialog: IntentDialog(stringLiteral: message))
    }
}

@available(macOS 27.3, *)
@AppIntent(.tool)
struct SetKeepAwakeIntent: AppIntent {
    static var title: LocalizedStringResource = "Set Keep Awake"
    static var description = IntentDescription(
        "Prevents the Mac from sleeping while working or turns Keep Awake off.",
        categoryName: "Workspace"
    )
    static var openAppWhenRun: Bool = false

    @Parameter(title: "Enable Keep Awake", description: "True to keep the Mac awake, false to allow normal sleep, or omit to toggle.")
    var enabled: Bool?

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let message = KramaIntentDispatcher.setKeepAwake(enabled: enabled)
        return .result(dialog: IntentDialog(stringLiteral: message))
    }
}

@available(macOS 27.3, *)
@AppIntent(.tool)
struct LockWithPrivacyShieldIntent: AppIntent {
    static var title: LocalizedStringResource = "Lock Mac with Privacy Shield"
    static var description = IntentDescription(
        "Locks all connected displays with KramaIsland's frosted Privacy Shield and Face Scan / Touch ID unlock.",
        categoryName: "Security"
    )
    static var openAppWhenRun: Bool = false

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let message = KramaIntentDispatcher.lockWithPrivacyShield()
        return .result(dialog: IntentDialog(stringLiteral: message))
    }
}

@available(macOS 27.3, *)
@AppIntent(.tool)
struct RunSecurityScanIntent: AppIntent {
    static var title: LocalizedStringResource = "Run KramaIsland Security Scan"
    static var description = IntentDescription(
        "Runs an on-device Deep Mac Security Check or Hidden Files Scan and displays the result in the Dynamic Island.",
        categoryName: "Security"
    )
    static var openAppWhenRun: Bool = false

    @Parameter(title: "Scan Type", description: "Choose Deep Mac Security Check or Hidden Files Scan.", default: .deepMacCheck)
    var scanType: KramaSecurityScanAppEnum

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let message = KramaIntentDispatcher.runSecurityScan(scanType.choice)
        return .result(dialog: IntentDialog(stringLiteral: message))
    }
}

@available(macOS 27.3, *)
@AppIntent(.tool)
struct TileWindowsIntent: AppIntent {
    static var title: LocalizedStringResource = "Tile Windows in KramaIsland"
    static var description = IntentDescription(
        "Snaps the frontmost app window or arranges multiple open windows into a clean desktop layout.",
        categoryName: "Workspace"
    )
    static var openAppWhenRun: Bool = false

    @Parameter(title: "Layout", description: "Window snap or multi-app tiling preset.", default: .splitTwo)
    var layout: KramaWindowLayoutAppEnum

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let message = KramaIntentDispatcher.tileWindows(layout.choice)
        return .result(dialog: IntentDialog(stringLiteral: message))
    }
}

@available(macOS 27.3, *)
@AppIntent(.tool)
struct PostCustomIslandActivityIntent: AppIntent {
    static var title: LocalizedStringResource = "Show Dynamic Island Activity"
    static var description = IntentDescription(
        "Displays a custom status banner in KramaIsland's Dynamic Island with an SF Symbol and subtitle.",
        categoryName: "Workspace"
    )
    static var openAppWhenRun: Bool = false

    @Parameter(title: "Title", description: "Primary short headline shown in the Dynamic Island.")
    var title: String

    @Parameter(title: "Subtitle", description: "Optional supporting detail line.", default: "")
    var subtitle: String

    @Parameter(title: "SF Symbol", description: "SF Symbol name such as hammer.fill, sparkles, or checkmark.circle.fill.", default: "sparkles")
    var symbol: String

    @Parameter(title: "Duration (Seconds)", description: "How long to display the alert (2–60 seconds).", default: 6.0)
    var durationSeconds: Double

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let message = KramaIntentDispatcher.postCustomActivity(
            title: title,
            subtitle: subtitle,
            symbol: symbol,
            durationSeconds: durationSeconds
        )
        return .result(dialog: IntentDialog(stringLiteral: message))
    }
}

@available(macOS 27.3, *)
struct KramaShortcutsProvider: AppShortcutsProvider {
    static var shortcutTileColor: ShortcutTileColor = .navy

    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: StartTimerIntent(),
            phrases: [
                "Start a timer in \(.applicationName)",
                "Start a Pomodoro in \(.applicationName)",
            ],
            shortTitle: "Start Timer",
            systemImageName: "timer"
        )
        AppShortcut(
            intent: SetQuietModeIntent(),
            phrases: [
                "Toggle Quiet Mode in \(.applicationName)",
                "Turn on Quiet Mode in \(.applicationName)",
            ],
            shortTitle: "Quiet Mode",
            systemImageName: "bell.slash.fill"
        )
        AppShortcut(
            intent: LockWithPrivacyShieldIntent(),
            phrases: [
                "Lock my Mac with \(.applicationName)",
                "Enable Privacy Shield in \(.applicationName)",
            ],
            shortTitle: "Privacy Shield",
            systemImageName: "lock.shield.fill"
        )
        AppShortcut(
            intent: RunSecurityScanIntent(),
            phrases: [
                "Run a security scan in \(.applicationName)",
                "Scan my Mac with \(.applicationName)",
            ],
            shortTitle: "Security Scan",
            systemImageName: "checkmark.shield.fill"
        )
        AppShortcut(
            intent: TileWindowsIntent(),
            phrases: [
                "Tile windows in \(.applicationName)",
                "Arrange my workspace with \(.applicationName)",
            ],
            shortTitle: "Tile Windows",
            systemImageName: "rectangle.split.2x1"
        )
    }
}
#endif
