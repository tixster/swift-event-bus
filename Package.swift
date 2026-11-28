// swift-tools-version: 6.4
// The swift-tools-version declares the minimum version of Swift required to build this package.

import PackageDescription

let defaultSettings: [SwiftSetting] = [
    .enableUpcomingFeature("ApproachableConcurrency"),
    .enableUpcomingFeature("ExistentialAny"),
    .enableUpcomingFeature("MemberImportVisibility"),
    .enableUpcomingFeature("InternalImportsByDefault"),
    .swiftLanguageMode(.v6),
]

let name = "EventBus"

let package = Package(
    name: "swift-event-bus",
    platforms: [
        .iOS(.v15),
        .macOS(.v12),
        .tvOS(.v15),
        .watchOS(.v9),
        .visionOS(.v1),
    ],
    products: [
        .library(
            name: name,
            targets: [name]
        )
    ],
    traits: [
        .trait(
            name: "Dependencies",
            description: "Point-Free Dependencies integration"
        ),
        .trait(
            name: "SwiftLog",
            description: "Swift Log integration"
        ),
        .trait(
            name: "Metrics",
            description: "SwiftMetrics integration"
        ),
        .trait(
            name: "Tracing",
            description: "Swift Distributed Tracing integration"
        ),
        .trait(
            name: "OpenTelemetry",
            description: "OpenTelemetry export via an application-provided backend and HTTP context propagation",
            enabledTraits: ["Metrics", "Tracing"]
        ),
        .trait(
            name: "OpenTelemetrySDK",
            description: "Official OpenTelemetry Swift bridges for tracing and metrics",
            enabledTraits: ["OpenTelemetry"]
        ),
        .trait(
            name: "OSSignposts",
            description: "OSSignposter intervals for Instruments on Apple platforms"
        ),
        .trait(
            name: "Observability",
            description: "Enable logging, metrics and tracing",
            enabledTraits: [
                "SwiftLog",
                "OpenTelemetry",
                "OSSignposts",
            ]
        ),
        .trait(
            name: "Full",
            description: "Enable all integration",
            enabledTraits: [
                "Dependencies",
                "Observability",
                "OpenTelemetrySDK"
            ]
        ),
        .default(enabledTraits: []),
    ],
    dependencies: [
        .package(
            url: "https://github.com/apple/swift-collections.git",
            from: "1.1.0"
        ),
        .package(
            url: "https://github.com/apple/swift-log.git",
            from: "1.6.0"
        ),
        .package(
            url: "https://github.com/apple/swift-metrics.git",
            from: "2.5.0"
        ),
        .package(
            url: "https://github.com/apple/swift-distributed-tracing.git",
            from: "1.0.0"
        ),
        .package(
            url: "https://github.com/pointfreeco/swift-dependencies.git",
            from: "1.0.0"
        ),
        .package(
            url: "https://github.com/open-telemetry/opentelemetry-swift.git",
            from: "3.0.0",
            traits: ["SwiftObservabilityAPIBridges"]
        ),
    ],
    targets: [
        .target(
            name: name,
            dependencies: [
                .product(
                    name: "DequeModule",
                    package: "swift-collections"
                ),
                .product(
                    name: "Dependencies",
                    package: "swift-dependencies",
                    condition: .when(
                        traits: ["Dependencies"]
                    )
                ),
                .product(
                    name: "Logging",
                    package: "swift-log",
                    condition: .when(
                        traits: ["SwiftLog"]
                    )
                ),
                .product(
                    name: "Metrics",
                    package: "swift-metrics",
                    condition: .when(
                        traits: ["Metrics"]
                    )
                ),
                .product(
                    name: "Tracing",
                    package: "swift-distributed-tracing",
                    condition: .when(
                        traits: ["Tracing"]
                    )
                ),
                .product(
                    name: "OpenTelemetryApi",
                    package: "opentelemetry-swift",
                    condition: .when(traits: ["OpenTelemetrySDK"])
                ),
                .product(
                    name: "OpenTelemetrySdk",
                    package: "opentelemetry-swift",
                    condition: .when(
                        platforms: [.iOS, .macOS, .macCatalyst, .tvOS, .watchOS, .visionOS],
                        traits: ["OpenTelemetrySDK"]
                    )
                ),
                .product(
                    name: "OTelSwiftTracing",
                    package: "opentelemetry-swift",
                    condition: .when(traits: ["OpenTelemetrySDK"])
                ),
                .product(
                    name: "SwiftMetricsShim",
                    package: "opentelemetry-swift",
                    condition: .when(traits: ["OpenTelemetrySDK"])
                ),
            ],
            swiftSettings: defaultSettings,
        ),
        .testTarget(
            name: "EventBusTests",
            dependencies: [
                .byName(name: name),
                .product(
                    name: "Dependencies",
                    package: "swift-dependencies",
                    condition: .when(traits: ["Dependencies"])
                ),
                .product(
                    name: "Tracing",
                    package: "swift-distributed-tracing",
                    condition: .when(traits: ["Tracing"])
                ),
                .product(
                    name: "InMemoryExporter",
                    package: "opentelemetry-swift",
                    condition: .when(traits: ["OpenTelemetrySDK"])
                ),
                .product(
                    name: "OpenTelemetryApi",
                    package: "opentelemetry-swift",
                    condition: .when(traits: ["OpenTelemetrySDK"])
                ),
                .product(
                    name: "OpenTelemetrySdk",
                    package: "opentelemetry-swift",
                    condition: .when(traits: ["OpenTelemetrySDK"])
                ),
                .product(
                    name: "OTelSwiftTracing",
                    package: "opentelemetry-swift",
                    condition: .when(traits: ["OpenTelemetrySDK"])
                ),
            ],
            swiftSettings: defaultSettings,
        ),
    ]
)
