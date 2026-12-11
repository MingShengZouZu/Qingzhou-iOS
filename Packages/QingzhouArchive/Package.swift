// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "QingzhouArchive",
    platforms: [
        .iOS(.v17),
        .macOS(.v14),
    ],
    products: [
        .library(name: "QingzhouArchive", targets: ["QingzhouArchive"]),
    ],
    dependencies: [
        .package(path: "../QingzhouCore"),
        .package(path: "../QingzhouSMB"),
    ],
    targets: [
        .target(
            name: "QingzhouArchive",
            dependencies: [
                "QingzhouCore",
                .product(name: "QingzhouSMB", package: "QingzhouSMB", condition: .when(platforms: [.iOS])),
            ],
            path: "Sources/QingzhouArchive"
        ),
        .testTarget(
            name: "QingzhouArchiveTests",
            dependencies: ["QingzhouArchive", "QingzhouCore"],
            path: "Tests/QingzhouArchiveTests"
        ),
    ]
)
