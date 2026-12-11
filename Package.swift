// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "Nische",
    platforms: [.macOS("26.0")],
    targets: [
        // Sprach-Engine für das Diktat (transcribe.cpp, dieselbe wie in der App Handy). Fertig gebaute
        // statische Bibliotheken liegen in Vendor/transcribe/lib, siehe Vendor/transcribe/bauen.sh.
        .systemLibrary(name: "CTranscribe", path: "Vendor/transcribe"),
        // Fängt Objective-C-Ausnahmen der System-Frameworks ab (Swift kann das nicht), siehe Ausnahme.h
        .target(name: "Ausnahme", path: "Sources/Ausnahme"),
        .executableTarget(
            name: "Nische",
            dependencies: ["CTranscribe", "Ausnahme"],
            path: "Sources/Nische",
            linkerSettings: [
                .unsafeFlags(["-LVendor/transcribe/lib"]),
                .linkedLibrary("transcribe"),
                .linkedLibrary("ggml"),
                .linkedLibrary("ggml-base"),
                .linkedLibrary("ggml-cpu"),
                .linkedLibrary("ggml-metal"),
                .linkedLibrary("c++"),
                .linkedFramework("Metal"),
                .linkedFramework("MetalKit"),
                .linkedFramework("Accelerate"),
                .linkedFramework("AVFoundation"),
                .linkedFramework("JavaScriptCore"),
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
