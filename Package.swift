// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Doris",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(
            name: "Doris",
            path: "Sources/Doris"
        )
    ]
)
