// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "RunawayKit",
    platforms: [.macOS(.v14)],
    products: [.library(name: "RunawayKit", targets: ["RunawayKit"])],
    targets: [
        .target(name: "RunawayKit"),
        .testTarget(name: "RunawayKitTests", dependencies: ["RunawayKit"]),
    ]
)
