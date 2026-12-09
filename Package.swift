// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "MacDial",
    platforms: [.macOS(.v14)],
    dependencies: [
        .package(url: "https://github.com/waydabber/AppleSiliconDDC.git", revision: "67ff964ab8123d9d35fadf7d8e1a7c677d31da14")
    ],
    targets: [
        .executableTarget(
            name: "MacDial",
            dependencies: [.product(name: "AppleSiliconDDC", package: "AppleSiliconDDC")],
            path: "Sources/MacDial",
            linkerSettings: [
                .linkedFramework("IOKit"),
                .linkedFramework("CoreBluetooth"),
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("ServiceManagement"),
            ]
        )
    ]
)
