// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Fader",
    platforms: [
        .macOS(.v15)
    ],
    products: [
        .executable(name: "Fader", targets: ["Fader"])
    ],
    targets: [
        .executableTarget(
            name: "Fader",
            path: "Sources/Fader",
            linkerSettings: [
                .linkedFramework("Accelerate"),
                .linkedFramework("CoreAudio"),
                .linkedFramework("AudioToolbox"),
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("Carbon"),
                .linkedFramework("ServiceManagement"),
                .linkedFramework("CoreMIDI"),
                .linkedFramework("Network"),
                .linkedFramework("CoreImage")
            ]
        )
    ]
)
