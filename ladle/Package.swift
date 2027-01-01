// swift-tools-version:5.9
// Builds and tests the recipe engine (Foundation only) without Xcode:  cd ladle && swift test
// The iOS app is generated from project.yml by XcodeGen.
import PackageDescription

let package = Package(
    name: "LadleCore",
    platforms: [.macOS(.v14), .iOS(.v17)],
    targets: [
        .target(name: "LadleCore", path: "Sources/Core"),
        .testTarget(name: "CoreTests", dependencies: ["LadleCore"], path: "Tests/CoreTests"),
    ]
)
