// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Tunnels",
    platforms: [.macOS(.v15)],
    products: [.executable(name: "Tunnels", targets: ["Tunnels"])],
    targets: [
        .executableTarget(name: "Tunnels")
    ],
    swiftLanguageModes: [.v6]
)
