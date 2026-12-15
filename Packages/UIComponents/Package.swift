// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "UIComponents",
    platforms: [
        .macOS(.v13),
        .iOS(.v15)
    ],
    products: [
        .library(name: "UIComponents", targets: ["UIComponents"]),
    ],
    dependencies: [],
    targets: [
        .target(
            name: "UIComponents",
            dependencies: []
        ),
        .testTarget(
            name: "UIComponentsTests",
            dependencies: ["UIComponents"]
        )
    ]
)
