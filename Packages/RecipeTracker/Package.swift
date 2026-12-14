// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "RecipeTracker",
    platforms: [.iOS(.v18), .macOS(.v15)],
    products: [
        .library(name: "RecipeTracker", targets: ["RecipeTracker"])
    ],
    dependencies: [
        .package(path: "../Core")
    ],
    targets: [
        .target(name: "RecipeTracker", dependencies: ["Core"]),
        .testTarget(name: "RecipeTrackerTests", dependencies: ["RecipeTracker"])
    ]
)
