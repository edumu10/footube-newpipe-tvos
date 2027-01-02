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
        // Our fork of alexeichhorn/YouTubeKit: its main after 0.4.12 (90a6270), plus one failing client or an
        // unreadable watch page no longer hiding the streams of the others, and a second HLS client. See FORK.md, «Extractor».
        .package(url: "https://github.com/edumu10/YouTubeKit", revision: "098121445817a21ff0be75e8e3284f7d33b7b729"),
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
            dependencies: [
                "FooTubeCore",
                .product(name: "InnerTubeKit", package: "InnerTubeKit"),
                .product(name: "YouTubeKit", package: "YouTubeKit"),
            ],
            resources: [.copy("Fixtures")],
            swiftSettings: strict,
        ),
    ],
)
