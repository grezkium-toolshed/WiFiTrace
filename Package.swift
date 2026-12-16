// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "WiFiTrace",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "WiFiTrace", targets: ["WiFiTrace"])],
    targets: [
        .binaryTarget(
            name: "Sparkle",
            url: "https://github.com/sparkle-project/Sparkle/releases/download/2.11.0/Sparkle-for-Swift-Package-Manager.zip",
            checksum: "f5328479d1cc4474e22ee872b4bba05f1db736490aedf9edfa50cf07f98a6c15"
        ),
        .executableTarget(
            name: "WiFiTrace",
            dependencies: ["Sparkle"],
            linkerSettings: [.unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])]
        ),
        .testTarget(name: "WiFiTraceTests", dependencies: ["WiFiTrace"])
    ]
)
