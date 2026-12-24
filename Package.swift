// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "AirAMP",
    platforms: [
        .macOS("26.0")
    ],
    products: [
        .executable(name: "AirAMP", targets: ["AirAMP"])
    ],
    targets: [
        .executableTarget(
            name: "AirAMP",
            path: "Sources/AirAMP",
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ]
        ),
        .testTarget(
            name: "AirAMPTests",
            dependencies: ["AirAMP"],
            path: "Tests/AirAMPTests",
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ]
        )
    ]
)
