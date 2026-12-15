// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "UEditorTesting",
    platforms: [
        .macOS(.v13),
        .iOS(.v15)
    ],
    products: [
        .library(name: "UEditorTesting", targets: ["UEditorTesting"]),
    ],
    dependencies: [],
    targets: [
        .target(
            name: "UEditorTesting",
            dependencies: []
        ),
        .testTarget(
            name: "UEditorTestingTests",
            dependencies: ["UEditorTesting"]
        )
    ]
)
