// swift-tools-version: 6.0
// FrogFirst for macOS — native SwiftUI app.
//   FrogCore   : pure logic (priority, pomodoro, reports, calendar, backup parsing) + tests
//   FrogFirst  : the SwiftUI app (SwiftData storage, views, AI CLI runner)
import PackageDescription

let package = Package(
    name: "FrogFirst",
    defaultLocalization: "vi",
    platforms: [.macOS(.v15)],
    products: [
        .executable(name: "FrogFirst", targets: ["FrogFirst"]),
    ],
    targets: [
        .target(name: "FrogCore", swiftSettings: [.swiftLanguageMode(.v5)]),
        .executableTarget(
            name: "FrogFirst",
            dependencies: ["FrogCore"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(name: "FrogCoreTests", dependencies: ["FrogCore"], swiftSettings: [.swiftLanguageMode(.v5)]),
    ]
)
