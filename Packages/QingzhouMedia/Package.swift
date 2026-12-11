// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "QingzhouMedia",
    platforms: [
        .iOS(.v17),
        .macOS(.v14),
    ],
    products: [
        .library(name: "QingzhouMedia", targets: ["QingzhouMedia"]),
    ],
    dependencies: [
        .package(path: "../QingzhouCore"),
        .package(path: "../QingzhouSMB"),
    ],
    targets: [
        .target(
            name: "QingzhouMedia",
            dependencies: [
                "QingzhouCore",
                .product(name: "QingzhouSMB", package: "QingzhouSMB", condition: .when(platforms: [.iOS])),
            ],
            path: "Sources/QingzhouMedia"
        ),
        .testTarget(
            name: "QingzhouMediaTests",
            dependencies: ["QingzhouMedia", "QingzhouCore"],
            path: "Tests/QingzhouMediaTests"
        ),
    ]
)
