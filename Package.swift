// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Switchyard",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "Switchyard", targets: ["Switchyard"]),
    ],
    targets: [
        .target(name: "SwitchyardCore"),
        .executableTarget(name: "Switchyard", dependencies: ["SwitchyardCore"]),
        .testTarget(name: "SwitchyardCoreTests", dependencies: ["SwitchyardCore"]),
    ]
)
