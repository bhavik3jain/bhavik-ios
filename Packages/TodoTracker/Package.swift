// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "TodoTracker",
    platforms: [.iOS(.v18), .macOS(.v15)],
    products: [
        .library(name: "TodoTracker", targets: ["TodoTracker"])
    ],
    dependencies: [
        .package(path: "../Core")
    ],
    targets: [
        .target(name: "TodoTracker", dependencies: ["Core"]),
        .testTarget(name: "TodoTrackerTests", dependencies: ["TodoTracker"])
    ]
)
