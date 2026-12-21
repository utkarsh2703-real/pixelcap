// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "PixelCap",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "PixelCapCore"),
        .target(
            name: "PixelCapBridge",
            linkerSettings: [.linkedFramework("Foundation"), .linkedFramework("IOKit")]
        ),
        .executableTarget(
            name: "PixelCapHelper",
            dependencies: ["PixelCapBridge"],
            linkerSettings: [
                .linkedFramework("CoreFoundation"),
                .linkedFramework("SystemConfiguration"),
            ]
        ),
        .executableTarget(
            name: "PixelCap",
            dependencies: ["PixelCapCore", "PixelCapBridge"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(name: "PixelCapCoreTests", dependencies: ["PixelCapCore"]),
        .testTarget(
            name: "PixelCapAppTests",
            dependencies: ["PixelCap", "PixelCapCore", "PixelCapBridge"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
    ]
)
