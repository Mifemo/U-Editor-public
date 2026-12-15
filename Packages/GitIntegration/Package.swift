// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "GitIntegration",
    platforms: [
        .macOS(.v13),
        .iOS(.v15)
    ],
    products: [
        .library(name: "GitIntegration", targets: ["GitIntegration"]),
    ],
    dependencies: [],
    targets: [
        .target(
            name: "GitIntegration",
            dependencies: []
        ),
        .testTarget(
            name: "GitIntegrationTests",
            dependencies: ["GitIntegration"]
        )
    ]
)
