// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Reflex",
    defaultLocalization: "en",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "Reflex",
            path: "Sources/Reflex",
            resources: [.process("Resources")],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(
            name: "ReflexTests",
            dependencies: ["Reflex"],
            resources: [.copy("Fixtures")],
            swiftSettings: [.swiftLanguageMode(.v5)]
        )
    ]
)
