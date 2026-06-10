// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "CopilotGauge",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "CopilotGauge",
            path: "Sources/CopilotGauge"
        ),
        .testTarget(
            name: "CopilotGaugeTests",
            dependencies: ["CopilotGauge"],
            path: "Tests/CopilotGaugeTests",
            resources: [.copy("Fixtures")]
        ),
    ]
)
