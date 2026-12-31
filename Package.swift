// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Bezelet",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "BezeletCore"),
        .executableTarget(name: "Bezelet", dependencies: ["BezeletCore"]),
        .testTarget(name: "BezeletCoreTests", dependencies: ["BezeletCore"]),
        .testTarget(name: "BezeletTests", dependencies: ["Bezelet", "BezeletCore"]),
    ],
    swiftLanguageModes: [.v5]
)
