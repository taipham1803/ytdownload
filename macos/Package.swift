// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ClipSave",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "ClipSaveCore"),
        .executableTarget(name: "ClipSave", dependencies: ["ClipSaveCore"]),
        .testTarget(name: "ClipSaveCoreTests", dependencies: ["ClipSaveCore"]),
    ],
    swiftLanguageModes: [.v5]
)
