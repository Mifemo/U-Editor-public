// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "AIProviders",
    platforms: [
        .macOS(.v13),
        .iOS(.v15)
    ],
    products: [
        .library(name: "AIProviders", targets: ["AIProviders"]),
    ],
    dependencies: [],
    targets: [
        .target(
            name: "AIProviders",
            dependencies: []
        ),
        .testTarget(
            name: "AIProvidersTests",
            dependencies: ["AIProviders"]
        )
    ]
)
