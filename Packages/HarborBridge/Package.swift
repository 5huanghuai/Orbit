// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "HarborBridge",
    platforms: [.iOS(.v18), .macOS(.v15)],
    products: [.library(name: "HarborBridge", targets: ["HarborBridge"])],
    targets: [
        .target(name: "HarborBridge"),
        .testTarget(name: "HarborBridgeTests", dependencies: ["HarborBridge"])
    ]
)
