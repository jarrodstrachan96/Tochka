// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Tochka",
    platforms: [.macOS("26.0")],
    products: [
        .executable(name: "Tochka", targets: ["Tochka"]),
    ],
    targets: [
        // Pure logic (geometry, layout, gestures, settings) with no AppKit dependency, so it can be unit tested.
        .target(name: "TochkaCore"),
        .executableTarget(
            name: "Tochka",
            dependencies: ["TochkaCore"]
        ),
        .testTarget(
            name: "TochkaCoreTests",
            dependencies: ["TochkaCore"]
        ),
    ]
)
