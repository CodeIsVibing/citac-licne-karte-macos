// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "CitacLicneKarte",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "CitacLicneKarte",
            path: "Sources/CitacLicneKarte",
            swiftSettings: [.swiftLanguageMode(.v5)]
        )
    ]
)
