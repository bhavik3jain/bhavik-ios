// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "MealTracker",
    platforms: [.iOS(.v18), .macOS(.v15)],
    products: [
        .library(name: "MealTracker", targets: ["MealTracker"])
    ],
    dependencies: [
        .package(path: "../Core")
    ],
    targets: [
        .target(name: "MealTracker", dependencies: ["Core"]),
        .testTarget(name: "MealTrackerTests", dependencies: ["MealTracker"])
    ]
)
