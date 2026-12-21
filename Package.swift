// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "Kumo",
    platforms: [.macOS(.v13)],
    targets: [
        .target(name: "AtlasCore"),
        .target(name: "AtlasHardware", dependencies: ["AtlasCore"]),
        .binaryTarget(
            name: "Sparkle",
            url: "https://github.com/sparkle-project/Sparkle/releases/download/2.11.0/Sparkle-for-Swift-Package-Manager.zip",
            checksum: "f5328479d1cc4474e22ee872b4bba05f1db736490aedf9edfa50cf07f98a6c15"),
        .executableTarget(
            name: "Kumo", dependencies: ["AtlasHardware", "AtlasCore", "Sparkle"],
            resources: [.copy("Mice"), .copy("KeySounds")]),
        .testTarget(name: "KumoTests", dependencies: ["AtlasHardware", "AtlasCore"]),
    ]
)
