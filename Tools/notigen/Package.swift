// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "NotiGen",
    platforms: [.macOS(.v13)],
    products: [
        .library(name: "NotiGenCore", targets: ["NotiGenCore"]),
        .executable(name: "notigen", targets: ["NotiGenCLI"]),
        .executable(name: "NotiGenSender", targets: ["NotiGenSender"])
    ],
    targets: [
        .target(name: "NotiGenCore"),
        .executableTarget(name: "NotiGenCLI", dependencies: ["NotiGenCore"]),
        .executableTarget(name: "NotiGenSender", dependencies: ["NotiGenCore"]),
        .testTarget(name: "NotiGenCoreTests", dependencies: ["NotiGenCore"])
    ]
)
