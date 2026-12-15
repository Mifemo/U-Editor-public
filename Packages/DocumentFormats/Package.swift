// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "DocumentFormats",
    platforms: [
        .macOS(.v13),
        .iOS(.v15)
    ],
    products: [
        .library(name: "DocumentFormats", targets: ["DocumentFormatsLib"]),
    ],
    dependencies: [],
    targets: [
        .target(
            name: "DocumentFormatsLib",
            dependencies: []
        ),
        .testTarget(
            name: "DocumentFormatsTests",
            dependencies: ["DocumentFormatsLib"]
        )
    ]
)
