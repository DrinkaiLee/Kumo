// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "Kumo",
    platforms: [.macOS(.v13)],
    targets: [
        .target(name: "AtlasCore"),
        .target(name: "AtlasHardware", dependencies: ["AtlasCore"]),
        .executableTarget(
            name: "Kumo", dependencies: ["AtlasHardware", "AtlasCore"],
            resources: [.copy("Mice"), .copy("KeySounds")]),
        .testTarget(name: "KumoTests", dependencies: ["AtlasHardware", "AtlasCore"]),
    ]
)
