// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "Legroom",
    platforms: [.macOS(.v15)],
    targets: [
        // Measuring, explaining and clearing. No interface, so all of it can be tested.
        .target(name: "LegroomCore"),
        .executableTarget(name: "Legroom", dependencies: ["LegroomCore"]),
        .testTarget(name: "LegroomLayoutTests", dependencies: ["Legroom"]),
        .testTarget(name: "LegroomCoreTests", dependencies: ["LegroomCore"]),
    ],
    swiftLanguageModes: [.v6]
)
