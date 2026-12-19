// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "AIM",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "AIMCore", targets: ["AIMCore"]),
        .executable(name: "AIMApp", targets: ["AIMApp"])
    ],
    targets: [
        .target(
            name: "AIMCore",
            linkerSettings: [
                .linkedLibrary("sqlite3")
            ]
        ),
        .executableTarget(
            name: "AIMApp",
            dependencies: ["AIMCore"]
        ),
        .testTarget(
            name: "AIMCoreTests",
            dependencies: ["AIMCore"]
        )
    ]
)
