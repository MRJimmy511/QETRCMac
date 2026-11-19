// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "QETRCMac",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "QETRCMac", targets: ["QETRCMac"])],
    targets: [
        .executableTarget(name: "QETRCMac"),
        .testTarget(name: "QETRCMacTests", dependencies: ["QETRCMac"])
    ]
)
