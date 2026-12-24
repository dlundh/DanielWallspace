// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "DanielWallspace",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "DanielWallspace", path: "Sources/DanielWallspace")
    ],
    swiftLanguageVersions: [.v5]
)
