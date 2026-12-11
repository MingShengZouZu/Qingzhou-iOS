// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "QingzhouIndex",
    platforms: [
        .iOS(.v17),
        .macOS(.v14),
    ],
    products: [
        .library(name: "QingzhouIndex", targets: ["QingzhouIndex"]),
    ],
    dependencies: [
        .package(path: "../QingzhouCore"),
        .package(path: "../QingzhouSMB"),
    ],
    targets: [
        .target(
            name: "QingzhouIndex",
            dependencies: [
                "QingzhouCore",
                .product(name: "QingzhouSMB", package: "QingzhouSMB", condition: .when(platforms: [.iOS])),
            ],
            path: "Sources/QingzhouIndex",
            linkerSettings: [
                .linkedLibrary("sqlite3"),
            ]
        ),
        .testTarget(
            name: "QingzhouIndexTests",
            dependencies: ["QingzhouIndex", "QingzhouCore"],
            path: "Tests/QingzhouIndexTests"
        ),
    ]
)
