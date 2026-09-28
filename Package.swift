// swift-tools-version: 6.0
import PackageDescription

let v5: [SwiftSetting] = [.swiftLanguageMode(.v5)]

let package = Package(
    name: "Island",
    platforms: [.macOS(.v15)],
    products: [
        .executable(name: "Island", targets: ["Island"]),
    ],
    targets: [
        .target(name: "IslandCore", swiftSettings: v5),
        .executableTarget(name: "Island", dependencies: ["IslandCore"], swiftSettings: v5),
        .testTarget(name: "IslandCoreTests", dependencies: ["IslandCore"], swiftSettings: v5),
    ]
)
