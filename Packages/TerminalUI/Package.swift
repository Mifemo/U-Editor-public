// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "TerminalUI",
    platforms: [
        .macOS(.v13),
        .iOS(.v15)
    ],
    products: [
        .library(name: "TerminalUI", targets: ["TerminalUI"]),
    ],
    dependencies: [],
    targets: [
        .target(
            name: "TerminalUI",
            dependencies: []
        ),
        .testTarget(
            name: "TerminalUITests",
            dependencies: ["TerminalUI"]
        )
    ]
)
