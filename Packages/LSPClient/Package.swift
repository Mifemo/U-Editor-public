// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "LSPClient",
    platforms: [
        .macOS(.v13),
        .iOS(.v15)
    ],
    products: [
        .library(name: "LSPClient", targets: ["LSPClient"]),
    ],
    dependencies: [],
    targets: [
        .target(
            name: "LSPClient",
            dependencies: []
        ),
        .testTarget(
            name: "LSPClientTests",
            dependencies: ["LSPClient"]
        )
    ]
)
