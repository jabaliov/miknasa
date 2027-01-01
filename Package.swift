// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Miknasa",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "Miknasa"),
        .testTarget(name: "MiknasaTests", dependencies: ["Miknasa"])
    ]
)
