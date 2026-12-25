// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "macdow",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "MacdowCore"),
        .executableTarget(name: "macdow", dependencies: ["MacdowCore"]),
        .testTarget(name: "MacdowCoreTests", dependencies: ["MacdowCore"]),
    ],
    swiftLanguageVersions: [.v5]
)
