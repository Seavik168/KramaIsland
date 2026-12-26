// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "KramaIsland",
    platforms: [.macOS(.v13)],
    products: [
        // Loaded by /usr/bin/perl, not by the app: see Sources/MediaRemoteAdapter/adapter.m.
        .library(name: "MediaRemoteAdapter", type: .dynamic, targets: ["MediaRemoteAdapter"]),
    ],
    dependencies: [
        .package(url: "https://github.com/migueldeicaza/SwiftTerm.git", exact: "1.99.6"),
    ],
    targets: [
        .target(
            name: "MediaRemoteAdapter",
            path: "Sources/MediaRemoteAdapter",
            cSettings: [.unsafeFlags(["-fobjc-arc"])],
            linkerSettings: [.linkedFramework("Foundation")]
        ),
        // Embeds an Info.plist into the executable (see Sources/KramaIslandInfoPlist/info.c).
        .target(
            name: "KramaIslandInfoPlist",
            path: "Sources/KramaIslandInfoPlist"
        ),
        .executableTarget(
            name: "KramaIsland",
            dependencies: ["KramaIslandInfoPlist", .product(name: "SwiftTerm", package: "SwiftTerm")],
            path: "Sources/KramaIsland",
            linkerSettings: [
                .linkedFramework("AudioToolbox"),
                .linkedFramework("EventKit"),
                .linkedFramework("AVFoundation"),
                .linkedFramework("CoreImage"),
                .linkedFramework("Vision"),
                .linkedFramework("LocalAuthentication"),
                .linkedFramework("Security"),
                .linkedFramework("IOBluetooth"),
                .linkedFramework("CoreBluetooth"),
                .linkedFramework("CoreAudio"),
                .linkedFramework("IOKit"),
                .linkedFramework("SystemConfiguration"),
                .linkedFramework("CoreLocation"),
                .linkedFramework("UniformTypeIdentifiers"),
            ]
        ),
        .testTarget(
            name: "KramaIslandTests",
            dependencies: ["KramaIsland"],
            path: "Tests/KramaIslandTests"
        ),
    ]
)
