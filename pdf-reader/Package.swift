// swift-tools-version:5.9
// Builds and tests the book engine (Foundation only) without Xcode:  cd pdf-reader && swift test
// The iOS app is generated from project.yml by XcodeGen.
import PackageDescription

let package = Package(
    name: "FolioCore",
    platforms: [.macOS(.v14), .iOS(.v17)],
    targets: [
        .target(name: "FolioCore", path: "Sources/Core"),
        .testTarget(name: "CoreTests", dependencies: ["FolioCore"], path: "Tests/CoreTests",
                    resources: [.copy("Fixtures")]),
    ]
)
