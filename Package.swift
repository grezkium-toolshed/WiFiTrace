// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "WiFiTrace",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "WiFiTrace", targets: ["WiFiTrace"])],
    targets: [
        .executableTarget(name: "WiFiTrace"),
        .testTarget(name: "WiFiTraceTests", dependencies: ["WiFiTrace"])
    ]
)
