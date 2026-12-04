// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "CitacLicneKarte",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(
            name: "CitacLicneKarte",
            path: "Sources/CitacLicneKarte",
            swiftSettings: [.swiftLanguageMode(.v5)]
        )
    ]
)
