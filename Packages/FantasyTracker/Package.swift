// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "FantasyTracker",
    platforms: [.iOS(.v18), .macOS(.v15)],
    products: [
        .library(name: "FantasyTracker", targets: ["FantasyTracker"])
    ],
    dependencies: [
        .package(path: "../Core")
    ],
    targets: [
        .target(name: "FantasyTracker", dependencies: ["Core"]),
        .testTarget(name: "FantasyTrackerTests", dependencies: ["FantasyTracker"])
    ]
)
