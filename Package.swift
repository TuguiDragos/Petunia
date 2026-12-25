// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Petunia",
    platforms: [.macOS(.v26)],
    targets: [
        .executableTarget(name: "Petunia"),
        .testTarget(name: "PetuniaTests", dependencies: ["Petunia"]),
    ]
)
