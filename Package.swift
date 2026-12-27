// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "TokenMeter",
    platforms: [.macOS(.v26)],
    targets: [
        // Rules and data logic with no SwiftUI, so tests run without the app.
        .target(name: "TokenMeterKit", dependencies: ["CZstd"]),
        // The official Zstandard decoder (decoding only), for Codex's compressed
        // journals. Sources/CZstd/README.md says where it comes from.
        .target(name: "CZstd", exclude: ["README.md", "LICENSE"],
                cSettings: [.unsafeFlags(["-w"])]),
        // Drawing shared by the app and the widget: the map's palette and the widget's views.
        .target(name: "TokenMeterUI", dependencies: ["TokenMeterKit"]),
        .executableTarget(
            name: "TokenMeter",
            dependencies: ["TokenMeterKit", "TokenMeterUI"],
            // App code runs on the main thread unless you say otherwise.
            swiftSettings: [.defaultIsolation(MainActor.self)]
        ),
        // The desktop widget (S-027). build.sh packs it into
        // Token Meter.app/Contents/PlugIns/TokenMeterWidget.appex.
        .executableTarget(
            name: "TokenMeterWidget",
            dependencies: ["TokenMeterKit", "TokenMeterUI"],
            swiftSettings: [.unsafeFlags(["-application-extension"])],
            // Like Xcode for app extensions: start in NSExtensionMain, not in main.
            linkerSettings: [.unsafeFlags(["-Xlinker", "-application_extension", "-Xlinker", "-e", "-Xlinker", "_NSExtensionMain"])]
        ),
        .testTarget(name: "TokenMeterKitTests", dependencies: ["TokenMeterKit"]),
    ]
)
