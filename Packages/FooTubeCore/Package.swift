// swift-tools-version: 6.2
import PackageDescription

let strict: [SwiftSetting] = [.treatAllWarnings(as: .error)]

let package = Package(
    name: "FooTubeCore",
    platforms: [.tvOS(.v18), .iOS(.v18), .macOS(.v15)],
    products: [
        .library(name: "FooTubeCore", targets: ["FooTubeCore"]),
    ],
    dependencies: [
        // main after 0.4.12: no release yet picks the player variant that matches YouTube's 8-digit
        // signature timestamps. Go back to `exact:` once one does.
        .package(url: "https://github.com/alexeichhorn/YouTubeKit", revision: "90a6270e62b6db94340e7bd4b09d1280e6ea8073"),
        .package(path: "../InnerTubeKit"),
    ],
    targets: [
        .target(
            name: "FooTubeCore",
            dependencies: [
                .product(name: "YouTubeKit", package: "YouTubeKit"),
                .product(name: "InnerTubeKit", package: "InnerTubeKit"),
            ],
            swiftSettings: strict,
        ),
        .testTarget(
            name: "FooTubeCoreTests",
            dependencies: ["FooTubeCore", .product(name: "InnerTubeKit", package: "InnerTubeKit")],
            resources: [.copy("Fixtures")],
            swiftSettings: strict,
        ),
    ],
)
