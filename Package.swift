// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ZenWriter",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "ZenWriter", targets: ["ZenWriter"])],
    targets: [
        .target(name: "ZenCore"),
        .target(name: "ZenLayout"),
        .executableTarget(name: "ZenWriter", dependencies: ["ZenCore", "ZenLayout"]),
        .testTarget(name: "ZenCoreTests", dependencies: ["ZenCore"]),
        .testTarget(name: "ZenLayoutTests", dependencies: ["ZenLayout"])
    ],
    swiftLanguageModes: [.v5]
)
