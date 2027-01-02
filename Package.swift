// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Facemax",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "Facemax", targets: ["FacemaxApp"]),
        .executable(name: "facemax-cli", targets: ["FacemaxCLI"]),
    ],
    targets: [
        // Pure Swift: metrics, baseline, scoring, tips, trends, storage. No Apple-only frameworks.
        .target(name: "FacemaxCore"),
        // On-device analysis with Apple Vision + camera-free image helpers + timelapse export.
        .target(name: "FacemaxVision", dependencies: ["FacemaxCore"]),
        // SwiftUI views shared by the app and the preview renderer in the CLI.
        .target(name: "FacemaxUI", dependencies: ["FacemaxCore", "FacemaxVision"]),
        .executableTarget(name: "FacemaxApp", dependencies: ["FacemaxCore", "FacemaxVision", "FacemaxUI"]),
        .executableTarget(name: "FacemaxCLI", dependencies: ["FacemaxCore", "FacemaxVision", "FacemaxUI"]),
        .testTarget(name: "FacemaxCoreTests", dependencies: ["FacemaxCore"]),
        // Window and screen sizes, so a collapsed camera window fails the build.
        .testTarget(name: "FacemaxUITests", dependencies: ["FacemaxUI", "FacemaxCore"]),
        .testTarget(
            name: "FacemaxVisionTests",
            dependencies: ["FacemaxVision", "FacemaxCore"],
            resources: [.copy("Fixtures")]
        ),
    ]
)
