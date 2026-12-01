// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "Nische",
    platforms: [.macOS("26.0")],
    targets: [
        .executableTarget(
            name: "Nische",
            path: "Sources/Nische",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("CoreAudio"),
                .linkedFramework("AudioToolbox"),
                .linkedFramework("ServiceManagement"),
                .linkedFramework("ApplicationServices"),
            ]
        )
    ]
)
