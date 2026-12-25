# KramaIsland architecture

KramaIsland runs as a macOS accessory app. One shared `IslandState` coordinates features and user interactions. Each managed display has its own AppKit panel hosting a SwiftUI island. This lets a battery reading be shared across displays while Controls opens on the display where the user clicked.

| If you are working on… | Start here |
| --- | --- |
| Startup, screen selection, or how an event reaches the island | [Runtime and display ownership](runtime.md) |
| A feature, animation, preference, or macOS integration | [Feature and source map](source-map.md) |
| What Face Scan records and how its history compares with DynamicNotch | [Face Scan audit](face-scan-audit.md) |

## Build boundaries

The [Swift package](../Package.swift) builds the app, its embedded metadata, and the media adapter. When the macOS 27.3+ SDK is available, the [packaging script](../scripts/make-dmg.sh) also compiles the Live Activities WidgetKit extension, extracts `Metadata.appintents`, and compiles Siri AI App Skills (`Skills.skillsc`).

| Target | Responsibility |
| --- | --- |
| [KramaIsland](../Sources/KramaIsland) | AppKit lifecycle and panels, SwiftUI surfaces, feature models and system integrations. |
| [KramaIslandInfoPlist](../Sources/KramaIslandInfoPlist/info.c) | C target linked into the executable. Embeds app identity and privacy usage descriptions for a bare SwiftPM launch. The packaged app also has a [bundle plist](../Resources/Info.plist). |
| [MediaRemoteAdapter](../Sources/MediaRemoteAdapter/adapter.m) | Objective-C dynamic library for system Now Playing. The build packages it into the app’s Frameworks directory. A helper process loads it at runtime and streams updates to the [Swift bridge](../Sources/KramaIsland/MediaRemoteBridge.swift). |
| [KramaTimerWidget](../Sources/KramaTimerWidget) | Sandboxed WidgetKit extension (`KramaLiveActivitiesBundle`) in `Contents/PlugIns`. Shares [Timer & Download attributes + LiveActivityIntent commands](../Sources/KramaIsland/TimerActivityAttributes.swift) with the host app, driven by [TimerLiveActivity](../Sources/KramaIsland/TimerLiveActivity.swift) and [DownloadLiveActivity](../Sources/KramaIsland/DownloadLiveActivity.swift). |
| [KramaIsland.skillsbundle](../Resources/KramaIsland.skillsbundle) | Siri AI App Skills (`SKILL.md`) compiled via `appintentsskillsprocessor` into `Contents/Resources/Metadata.appintents/Skills.skillsc` alongside [App Intents](../Sources/KramaIsland/KramaAppIntents.swift). |
| [KramaIslandTests](../Tests/KramaIslandTests) | XCTest coverage includes display geometry, permission states, Timer & Downloads Live Activities, App Intents & Siri Skills, iPhone Mirroring continuity alerts, battery, Face Scan, notes and weather. Run `swift test` from the repository root. |
