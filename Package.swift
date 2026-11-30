// swift-tools-version: 6.0
import PackageDescription

let strictSettings: [SwiftSetting] = [
    .enableUpcomingFeature("ExistentialAny"),
    .enableUpcomingFeature("InternalImportsByDefault"),
]

let package = Package(
    name: "cc-unibrow",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "Unibrow", targets: ["Unibrow"]),
        .executable(name: "unibrow-hook", targets: ["UnibrowHook"]),
        // For other apps that show the same notch (pin a commit or tag).
        .library(name: "UnibrowCore", targets: ["UnibrowCore"]),
        .library(name: "UnibrowNotchUI", targets: ["UnibrowNotchUI"]),
        // The whole app as a library, for a build that adds to it through `AppExtension`.
        .library(name: "UnibrowApp", targets: ["UnibrowApp"]),
    ],
    targets: [
        // Pure, UI-free logic shared by the app and the hook relay: wire protocol,
        // Claude Code hook payloads, the pending-request queue and tool summaries.
        .target(
            name: "UnibrowCore",
            swiftSettings: strictSettings
        ),
        // The notch's SwiftUI views: the island, its cards and notices. They
        // read and act through `NotchHost`, never through the app itself.
        .target(
            name: "UnibrowNotchUI",
            dependencies: ["UnibrowCore"],
            swiftSettings: strictSettings
        ),
        // The notch app (SwiftUI + AppKit): socket server, panel, menu bar. A
        // library, so another build can start the same app with an `AppExtension`.
        .target(
            name: "UnibrowApp",
            dependencies: ["UnibrowCore", "UnibrowNotchUI"],
            swiftSettings: strictSettings
        ),
        // The app's entry point and its drawings (`Art`): starts `UnibrowApp`
        // with no extension.
        .executableTarget(
            name: "Unibrow",
            dependencies: ["UnibrowApp", "UnibrowNotchUI"],
            swiftSettings: strictSettings
        ),
        // The tiny relay Claude Code runs as a hook. Must stay fast and must never
        // break a session: on any failure it exits 0 without output.
        .executableTarget(
            name: "UnibrowHook",
            dependencies: ["UnibrowCore"],
            swiftSettings: strictSettings
        ),
        .testTarget(
            name: "UnibrowCoreTests",
            dependencies: ["UnibrowCore"],
            swiftSettings: strictSettings
        ),
        .testTarget(
            name: "UnibrowAppTests",
            dependencies: ["UnibrowApp", "UnibrowCore", "UnibrowNotchUI"],
            swiftSettings: strictSettings
        ),
        .testTarget(
            name: "UnibrowNotchUITests",
            dependencies: ["UnibrowNotchUI", "UnibrowCore"],
            swiftSettings: strictSettings
        ),
    ],
    swiftLanguageModes: [.v6]
)
