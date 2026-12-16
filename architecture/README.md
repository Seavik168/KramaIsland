# KramaIsland architecture

KramaIsland runs as a macOS accessory app. One shared `IslandState` coordinates features and user interactions. Each managed display has its own AppKit panel hosting a SwiftUI island. This lets a battery reading be shared across displays while Controls opens on the display where the user clicked.

| If you are working on… | Start here |
| --- | --- |
| Startup, screen selection, or how an event reaches the island | [Runtime and display ownership](runtime.md) |
| A feature, animation, preference, or macOS integration | [Feature and source map](source-map.md) |
| What Face Scan records and how its history compares with DynamicNotch | [Face Scan audit](face-scan-audit.md) |

## Build boundaries

The [Swift package](../Package.swift) builds the app, its embedded metadata, and the media adapter. The [packaging script](../scripts/make-dmg.sh) also builds a separate extension when the macOS 27.3 SDK is available.

| Target | Responsibility |
| --- | --- |
| [KramaIsland](../Sources/KramaIsland) | AppKit lifecycle and panels, SwiftUI surfaces, feature models and system integrations. |
| [KramaIslandInfoPlist](../Sources/KramaIslandInfoPlist/info.c) | C target linked into the executable. Embeds app identity and privacy usage descriptions for a bare SwiftPM launch. The packaged app also has a [bundle plist](../Resources/Info.plist). |
| [MediaRemoteAdapter](../Sources/MediaRemoteAdapter/adapter.m) | Objective-C dynamic library for system Now Playing. The build packages it into the app’s Frameworks directory. A helper process loads it at runtime and streams updates to the [Swift bridge](../Sources/KramaIsland/MediaRemoteBridge.swift). |
| [KramaTimerWidget](../Sources/KramaTimerWidget) | Sandboxed WidgetKit extension in `Contents/PlugIns`. The app and widget compile the same [timer attributes](../Sources/KramaIsland/TimerActivityAttributes.swift). The [ActivityKit bridge](../Sources/KramaIsland/TimerLiveActivity.swift) sends a time interval or a paused snapshot at state changes. |
| [KramaIslandTests](../Tests/KramaIslandTests) | XCTest coverage includes display geometry, permission states, timer transitions, battery, Face Scan, notes and weather. Run `swift test` from the repository root. |
