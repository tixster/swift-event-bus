// swift-tools-version: 6.4

import PackageDescription

let package = Package(
    name: "ServiceTracing",
    // The support library is also linked by the SwiftUI demo.
    platforms: [.macOS(.v14), .iOS(.v17)],
    products: [.library(name: "ServiceTracingSupport", targets: ["ServiceTracingSupport"])],
    dependencies: [
        .package(name: "swift-event-bus", path: "../..", traits: ["OpenTelemetrySDK"]),
        .package(url: "https://github.com/apple/swift-distributed-tracing.git", from: "1.7.4"),
        .package(url: "https://github.com/apple/swift-log.git", from: "1.6.0"),
        .package(url: "https://github.com/hummingbird-project/hummingbird.git", from: "2.29.0"),
        .package(url: "https://github.com/open-telemetry/opentelemetry-swift.git", from: "3.0.0"),
    ],
    targets: [
        .executableTarget(
            name: "ServiceTracing",
            dependencies: [
                .product(name: "EventBus", package: "swift-event-bus"),
                .product(name: "Hummingbird", package: "hummingbird"),
                .product(name: "Logging", package: "swift-log"),
                "OrderProcessing",
                "ServiceTracingSupport",
            ]
        ),
        .target(
            name: "OrderProcessing",
            dependencies: [.product(name: "EventBus", package: "swift-event-bus")]
        ),
        .target(
            name: "ServiceTracingSupport",
            dependencies: [
                .product(name: "EventBus", package: "swift-event-bus"),
                .product(name: "OpenTelemetryApi", package: "opentelemetry-swift"),
                .product(name: "OpenTelemetrySdk", package: "opentelemetry-swift"),
                .product(name: "Tracing", package: "swift-distributed-tracing"),
            ]
        ),
    ]
)
