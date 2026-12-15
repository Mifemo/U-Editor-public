// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "ArchitectureSupport",
    platforms: [
        .macOS(.v13),
        .iOS(.v15)
    ],
    products: [
        .library(name: "ArchitectureSupport", targets: ["ArchitectureSupport"]),
    ],
    dependencies: [],
    targets: [
        .target(
            name: "ArchitectureSupport",
            dependencies: []
        ),
        .testTarget(
            name: "ArchitectureSupportTests",
            dependencies: ["ArchitectureSupport"]
        )
    ]
)
