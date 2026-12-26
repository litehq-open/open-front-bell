// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "FrontBellCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "FrontBellCore", targets: ["FrontBellCore"]),
        .executable(name: "front-bell-ring", targets: ["FrontBellRing"]),
    ],
    targets: [
        .target(name: "FrontBellCore"),
        .executableTarget(
            name: "FrontBellRing",
            dependencies: ["FrontBellCore"],
            path: "Sources/front-bell-ring"
        ),
        .testTarget(name: "FrontBellCoreTests", dependencies: ["FrontBellCore"]),
    ]
)
