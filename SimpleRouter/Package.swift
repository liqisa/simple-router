// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "SimpleRouter",
    platforms: [
        .iOS(.v15),
        .macOS(.v12)
    ],
    products: [
        .library(
            name: "SimpleRouter",
            targets: ["SimpleRouter"]
        )
    ],
    dependencies: [],
    targets: [
        .target(
            name: "SimpleRouter",
            dependencies: [],
            linkerSettings: [
                .linkedFramework("CryptoKit")
            ]
        ),
        .testTarget(
            name: "SimpleRouterTests",
            dependencies: ["SimpleRouter"]
        )
    ]
)
