// swift-tools-version:5.9
// Lets the study engine (Foundation only) be built and unit-tested without Xcode:
//   cd study && swift test
// The iOS app itself is generated from project.yml by XcodeGen.
import PackageDescription

let package = Package(
    name: "RecallCore",
    platforms: [.macOS(.v13), .iOS(.v17)],
    targets: [
        .target(name: "RecallCore", path: "Sources/Core"),
        .testTarget(name: "CoreTests", dependencies: ["RecallCore"], path: "Tests/CoreTests",
                    resources: [.copy("Fixtures")]),
    ]
)
