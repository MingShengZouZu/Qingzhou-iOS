// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "QingzhouSMB",
    platforms: [
        .iOS(.v17),
        .macOS(.v14),
    ],
    products: [
        .library(name: "QingzhouSMB", targets: ["QingzhouSMB"]),
    ],
    dependencies: [
        .package(path: "../QingzhouCore"),
        .package(url: "https://github.com/amosavian/AMSMB2.git", from: "4.0.3"),
    ],
    targets: [
        .target(
            name: "QingzhouSMB",
            dependencies: [
                "QingzhouCore",
                .product(name: "AMSMB2", package: "AMSMB2"),
            ],
            path: "Sources/QingzhouSMB"
        ),
    ]
)
