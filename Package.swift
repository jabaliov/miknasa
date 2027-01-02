// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Miknasa",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "Miknasa", dependencies: ["Sparkle"]),
        .testTarget(name: "MiknasaTests", dependencies: ["Miknasa"]),
        // Updates of the app itself. The checksum is the one GitHub shows for the official release.
        .binaryTarget(
            name: "Sparkle",
            url: "https://github.com/sparkle-project/Sparkle/releases/download/2.11.2/Sparkle-for-Swift-Package-Manager.zip",
            checksum: "0510ce38ba0f7404ea1898c90eb6126990f995fca74e6d0e6145651e5896fa68")
    ]
)
