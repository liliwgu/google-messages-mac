// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "GoogleMessages",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(
            name: "GoogleMessages",
            path: "Sources/GoogleMessages"
        )
    ]
)
