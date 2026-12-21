// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "GoogleMessages",
    platforms: [.macOS(.v13)],
    dependencies: [
        // Sparkle: the standard Mac self-updater. Pinned to one exact release; Sparkle's own
        // package pins the download by checksum, so a changed file is refused.
        .package(url: "https://github.com/sparkle-project/Sparkle", exact: "2.11.0"),
    ],
    targets: [
        .executableTarget(
            name: "GoogleMessages",
            dependencies: [.product(name: "Sparkle", package: "Sparkle")],
            path: "Sources/GoogleMessages",
            linkerSettings: [
                // Sparkle.framework is copied into the app's Contents/Frameworks.
                .unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"]),
            ]
        ),
        // Unit tests for the parts that don't need a live page: link rules, backup encryption, parsing.
        .testTarget(
            name: "GoogleMessagesTests",
            dependencies: ["GoogleMessages"],
            path: "Tests/GoogleMessagesTests"
        ),
    ]
)
