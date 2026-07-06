// swift-tools-version: 6.1

import PackageDescription

let package = Package(
    name: "CVAssistant",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .executable(name: "CVAssistant", targets: ["CVAssistant"]),
        .library(name: "CVAssistantCore", targets: ["CVAssistantCore"])
    ],
    targets: [
        .target(
            name: "CVAssistantCore",
            linkerSettings: [
                .linkedLibrary("sqlite3")
            ]
        ),
        .executableTarget(
            name: "CVAssistant",
            dependencies: ["CVAssistantCore"],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("Carbon"),
                .linkedFramework("ServiceManagement"),
                .linkedFramework("UniformTypeIdentifiers")
            ]
        ),
        .testTarget(
            name: "CVAssistantCoreTests",
            dependencies: ["CVAssistantCore"]
        )
    ]
)
