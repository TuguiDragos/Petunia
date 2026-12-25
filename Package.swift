// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Petunia",
    platforms: [.macOS(.v26)],
    dependencies: [.package(url: "https://github.com/sparkle-project/Sparkle", exact: "2.11.1")],
    targets: [
        .executableTarget(
            name: "Petunia", dependencies: ["Sparkle"],
            linkerSettings: [.unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])]   // where build.sh puts Sparkle
        ),
        .testTarget(name: "PetuniaTests", dependencies: ["Petunia"], exclude: ["youtube.json"]),
    ]
)
