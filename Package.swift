// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "PhotoIntelligence",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "PhotoIntelligence"),
        .executableTarget(name: "AppleVisionWorker")
    ]
)
