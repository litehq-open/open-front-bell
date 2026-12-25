// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "FrontBellCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [.library(name: "FrontBellCore", targets: ["FrontBellCore"])],
    targets: [
        .target(name: "FrontBellCore"),
        .testTarget(name: "FrontBellCoreTests", dependencies: ["FrontBellCore"]),
    ]
)
