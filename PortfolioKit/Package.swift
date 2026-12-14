// swift-tools-version: 6.2

import PackageDescription

// Shared code for every Portfolio app target (tvOS first; iOS and visionOS later).
// `PortfolioSharedUI` holds the views every platform can use as they are. Each app target holds the
// views specific to its platform, and links `PortfolioSharedAetherPlaybackEngine` for the player engine.
// Module dependency direction is documented in docs/ROADMAP.md §2.
let package = Package(
    name: "PortfolioKit",
    defaultLocalization: "en",
    platforms: [
        .tvOS(.v26),
        .iOS(.v26),
        .visionOS(.v26),
        .macOS(.v26),
    ],
    products: [
        .library(name: "PortfolioSharedUI", targets: ["PortfolioSharedUI"]),
        .library(name: "PortfolioSharedAetherPlaybackEngine", targets: ["PortfolioSharedAetherPlaybackEngine"]),
    ],
    dependencies: [
        .package(url: "https://github.com/jellyfin/jellyfin-sdk-swift", .upToNextMinor(from: "3.4.0")),
        // The HTTP layer under jellyfin-sdk-swift. Declared directly because its `APIError` carries
        // the status codes that `JellyfinError` classifies.
        .package(url: "https://github.com/kean/Get", from: "2.2.1"),
        // Pinned exactly: the engine moves fast and ships a prebuilt FFmpeg, so updates are deliberate.
        // All optional traits are compiled in; using each one will be a runtime setting.
        .package(
            url: "https://github.com/superuser404notfound/AetherEngine",
            exact: "7.59.0",
            traits: [
                "DualLayerDolbyVision",
                "TrueHDObjectAudio",
                "DTSXObjectAudio",
                "DolbyVisionStillReshaping",
            ]
        ),
        // libass, prebuilt with what it needs (FreeType, HarfBuzz, FriBidi, fontconfig), to draw ASS
        // subtitles as their files have them. Pinned exactly, as AetherEngine is: it ships binaries.
        .package(url: "https://github.com/mihai8804858/swift-libass", exact: "1.5.0"),
    ],
    targets: [
        .target(name: "PortfolioShared"),
        .target(
            name: "PortfolioSharedJellyfinClient",
            dependencies: [
                "PortfolioShared",
                .product(name: "JellyfinAPI", package: "jellyfin-sdk-swift"),
                .product(name: "Get", package: "Get"),
            ]
        ),
        // Seerr, for movies beyond the server and requesting them. Only Seerr's own types live here.
        .target(name: "PortfolioSharedSeerrClient", dependencies: ["PortfolioShared"]),
        .target(
            name: "PortfolioSharedPlaybackEngine",
            dependencies: ["PortfolioShared", "PortfolioSharedJellyfinClient"]
        ),
        .target(
            name: "PortfolioSharedAetherPlaybackEngine",
            dependencies: [
                "PortfolioSharedPlaybackEngine",
                .product(name: "AetherEngine", package: "AetherEngine"),
                .product(name: "SwiftLibass", package: "swift-libass"),
            ]
        ),
        .target(
            name: "PortfolioSharedUI",
            dependencies: [
                "PortfolioShared",
                "PortfolioSharedJellyfinClient",
                "PortfolioSharedSeerrClient",
                "PortfolioSharedPlaybackEngine",
            ]
        ),

        // Test doubles shared by the test targets. Never linked into the app.
        .target(
            name: "PortfolioSharedTestSupport",
            dependencies: ["PortfolioShared", "PortfolioSharedJellyfinClient", "PortfolioSharedSeerrClient"],
            path: "Tests/PortfolioSharedTestSupport"
        ),

        .testTarget(name: "PortfolioSharedTests", dependencies: ["PortfolioShared", "PortfolioSharedTestSupport"]),
        .testTarget(
            name: "PortfolioSharedJellyfinClientTests",
            dependencies: [
                "PortfolioSharedJellyfinClient",
                "PortfolioSharedTestSupport",
                .product(name: "JellyfinAPI", package: "jellyfin-sdk-swift"),
                .product(name: "Get", package: "Get"),
            ],
            resources: [.copy("Fixtures")]
        ),
        .testTarget(
            name: "PortfolioSharedSeerrClientTests",
            dependencies: ["PortfolioSharedSeerrClient", "PortfolioSharedJellyfinClient", "PortfolioSharedTestSupport"]
        ),
        .testTarget(name: "PortfolioSharedPlaybackEngineTests", dependencies: ["PortfolioSharedPlaybackEngine"]),
        .testTarget(name: "PortfolioSharedAetherPlaybackEngineTests", dependencies: ["PortfolioSharedAetherPlaybackEngine"]),
        .testTarget(
            name: "PortfolioSharedUITests",
            dependencies: ["PortfolioSharedUI", "PortfolioSharedJellyfinClient", "PortfolioSharedSeerrClient", "PortfolioSharedTestSupport"]
        ),
    ],
    swiftLanguageModes: [.v6]
)
