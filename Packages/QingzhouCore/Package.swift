// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "QingzhouCore",
    platforms: [
        .iOS(.v17),
        .macOS(.v14),
    ],
    products: [
        .library(name: "QingzhouCore", targets: ["QingzhouCore"]),
    ],
    targets: [
        .target(
            name: "QingzhouCore",
            path: "Sources/QingzhouCore"
        ),
        .testTarget(
            name: "QingzhouCoreTests",
            dependencies: ["QingzhouCore"],
            path: "Tests/QingzhouCoreTests"
        ),
    ]
)
