// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "QingzhouDesignSystem",
    platforms: [
        .iOS(.v17),
    ],
    products: [
        .library(name: "QingzhouDesignSystem", targets: ["QingzhouDesignSystem"]),
    ],
    dependencies: [
        .package(path: "../QingzhouCore"),
    ],
    targets: [
        .target(
            name: "QingzhouDesignSystem",
            dependencies: ["QingzhouCore"],
            path: "Sources/QingzhouDesignSystem"
        ),
    ]
)
