// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Macutilus",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "Macutilus",
            path: "Sources/Macutilus",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(
            name: "MacutilusTests",
            dependencies: ["Macutilus"],
            path: "Tests/MacutilusTests",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
    ]
)
