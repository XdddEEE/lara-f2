// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "RuntimeTweakManager",
    platforms: [.iOS(.v16), .macOS(.v13)],
    products: [.library(name: "RuntimeTweakManagerCore", targets: ["RuntimeTweakManagerCore"])],
    targets: [
        .target(name: "RuntimeTweakManagerCore"),
        .testTarget(name: "RuntimeTweakManagerCoreTests", dependencies: ["RuntimeTweakManagerCore"])
    ]
)
