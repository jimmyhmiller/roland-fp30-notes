// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "Keylight",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(
            name: "Keylight",
            linkerSettings: [
                .linkedFramework("CoreMIDI"),
                .linkedFramework("CoreAudioKit")
            ]
        )
    ]
)
