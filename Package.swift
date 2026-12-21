// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "GoogleMessages",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(
            name: "GoogleMessages",
            path: "Sources/GoogleMessages"
        ),
        // Unit tests for the parts that don't need a live page: link rules, backup encryption, parsing.
        .testTarget(
            name: "GoogleMessagesTests",
            dependencies: ["GoogleMessages"],
            path: "Tests/GoogleMessagesTests"
        ),
    ]
)
