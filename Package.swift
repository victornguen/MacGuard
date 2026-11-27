// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "MacGuard",
    platforms: [.macOS(.v13)],
    products: [
        .library(name: "MacGuardCore", targets: ["MacGuardCore"]),
        .executable(name: "MacGuard", targets: ["MacGuard"])
    ],
    targets: [
        .target(name: "MacGuardCore"),
        .executableTarget(name: "MacGuard", dependencies: ["MacGuardCore"]),
        .testTarget(name: "MacGuardCoreTests", dependencies: ["MacGuardCore"])
    ]
)
