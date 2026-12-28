// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "match-spike",
    platforms: [.macOS(.v15)],
    targets: [
        .target(name: "MatchCore"),
        .executableTarget(name: "match-spike", dependencies: ["MatchCore"]),
        .testTarget(name: "MatchCoreTests", dependencies: ["MatchCore"]),
    ]
)
