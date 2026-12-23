// swift-tools-version:5.9
import PackageDescription

#if os(Linux)
let sqliteTargets: [Target] = [.systemLibrary(name: "CSQLite", path: "Sources/CSQLite", pkgConfig: "sqlite3")]
let coreDeps: [Target.Dependency] = ["CSQLite"]
#else
let sqliteTargets: [Target] = []
let coreDeps: [Target.Dependency] = []
#endif

let package = Package(
    name: "AlekCore",
    platforms: [.iOS(.v17), .macOS(.v13)],
    products: [.library(name: "AlekCore", targets: ["AlekCore"])],
    targets: sqliteTargets + [
        .target(name: "AlekCore", dependencies: coreDeps),
        .testTarget(name: "AlekCoreTests", dependencies: ["AlekCore"])
    ]
)
