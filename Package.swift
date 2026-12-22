// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "OkayFirst",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "Core"),
        .executableTarget(name: "OkayFirst", dependencies: ["Core"]),
        .testTarget(name: "CoreTests", dependencies: ["Core"]),
    ],
    swiftLanguageVersions: [.v5]
)
