// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "CoreMeter",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "coremeter-cli", targets: ["coremeter-cli"]),
        .executable(name: "CoreMeterApp", targets: ["CoreMeterApp"]),
    ],
    targets: [
        .target(
            name: "CTelemetry",
            path: "Sources/CTelemetry",
            publicHeadersPath: "include",
            cSettings: [
                .define("_DARWIN_C_SOURCE"),
                .unsafeFlags(["-Wall", "-Wextra"]),
            ],
            linkerSettings: [
                .linkedFramework("CoreFoundation"),
                .linkedFramework("IOKit"),
            ]
        ),
        .executableTarget(
            name: "coremeter-cli",
            dependencies: ["CTelemetry"],
            path: "Sources/CoreMeterCLI"
        ),
        .executableTarget(
            name: "CoreMeterApp",
            dependencies: ["CTelemetry"],
            path: "Sources/CoreMeterApp",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("Carbon"),
            ]
        ),
        .testTarget(
            name: "CTelemetryTests",
            dependencies: ["CTelemetry"],
            path: "Tests/CTelemetryTests"
        ),
    ],
    cLanguageStandard: .c99
)
