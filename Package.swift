// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "Unhinged",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "Unhinged",
            path: "Sources/Unhinged",
            linkerSettings: [.linkedFramework("IOKit")]
        )
    ]
)
