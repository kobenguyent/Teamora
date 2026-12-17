// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "Teamora",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "TeamoraCore",
            targets: ["TeamoraCore"]
        ),
        .executable(
            name: "Teamora",
            targets: ["Teamora"]
        )
    ],
    targets: [
        .target(
            name: "TeamoraCore",
            path: "Sources/TeamoraCore"
        ),
        .executableTarget(
            name: "Teamora",
            dependencies: ["TeamoraCore"],
            path: "Sources/Teamora"
        ),
        .testTarget(
            name: "TeamoraCoreTests",
            dependencies: ["TeamoraCore"],
            path: "Tests/TeamoraCoreTests"
        )
    ]
)
