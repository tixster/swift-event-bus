// swift-tools-version: 6.4

import PackageDescription

let eventBus = Target.Dependency.product(name: "EventBus", package: "swift-event-bus")

let package = Package(
    name: "BookEventsModules",
    platforms: [.macOS(.v14), .iOS(.v17)],
    products: [
        .library(
            name: "BookEventsModules",
            targets: [
                "ChapterEvents", "ChapterDownloader", "IllustrationDownloader", "ChapterStorage", "ChapterTracing",
            ]
        )
    ],
    dependencies: [
        .package(name: "swift-event-bus", path: "../../.."),
        .package(url: "https://github.com/apple/swift-distributed-tracing.git", from: "1.7.4"),
        .package(
            url: "https://github.com/open-telemetry/opentelemetry-swift.git",
            from: "3.0.0",
            traits: ["SwiftObservabilityAPIBridges"]
        ),
    ],
    targets: [
        .target(name: "ChapterEvents", dependencies: [eventBus]),
        .target(name: "ChapterNetworking"),
        .target(name: "ChapterDownloader", dependencies: [eventBus, "ChapterEvents", "ChapterNetworking"]),
        .target(name: "IllustrationDownloader", dependencies: [eventBus, "ChapterEvents", "ChapterNetworking"]),
        .target(name: "ChapterStorage", dependencies: [eventBus, "ChapterEvents"]),
        .target(
            name: "ChapterTracing",
            dependencies: [
                .product(name: "OpenTelemetryApi", package: "opentelemetry-swift"),
                .product(name: "OpenTelemetrySdk", package: "opentelemetry-swift"),
                .product(name: "OTelSwiftTracing", package: "opentelemetry-swift"),
                .product(name: "Tracing", package: "swift-distributed-tracing"),
            ]
        ),
    ]
)
