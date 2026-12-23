// swift-tools-version:5.9
import PackageDescription
let package = Package(name: "alek-lab", platforms: [.macOS(.v13)], dependencies: [.package(path: "../../AlekCore")],
                      targets: [.executableTarget(name: "alek-lab", dependencies: [.product(name: "AlekCore", package: "AlekCore")])])
