// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "DockNest",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .executable(name: "DockNest", targets: ["DockNest"])
    ],
    targets: [
        .executableTarget(
            name: "DockNest",
            path: "Sources/DockNest"
        )
    ]
)
