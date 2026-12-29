// swift-tools-version: 6.0
import PackageDescription

// Apple ships SQLite as a module. Linux, used for fast tests, needs a small stand-in.
#if os(Linux)
let sqlite: [Target] = [.systemLibrary(name: "CSQLite", providers: [.apt(["libsqlite3-dev"])])]
let sqliteDependency: [Target.Dependency] = ["CSQLite"]
#else
let sqlite: [Target] = []
let sqliteDependency: [Target.Dependency] = []
#endif

let package = Package(
    name: "DarkroomKit",
    platforms: [.iOS("26.0"), .macOS(.v15)],
    products: [.library(name: "DarkroomKit", targets: ["Core", "Ingest"])],
    targets: sqlite + [
        .target(name: "Core", dependencies: sqliteDependency),
        .target(name: "Ingest", dependencies: ["Core"]),
        .testTarget(name: "DarkroomKitTests", dependencies: ["Core", "Ingest"]),
    ]
)
