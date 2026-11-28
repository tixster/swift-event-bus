# Swift Event Bus

[![CI](https://github.com/tixster/swift-event-bus/actions/workflows/ci.yml/badge.svg)](https://github.com/tixster/swift-event-bus/actions/workflows/ci.yml)
[![Documentation](https://github.com/tixster/swift-event-bus/actions/workflows/docs.yml/badge.svg)](https://tixster.github.io/swift-event-bus/documentation/eventbus/)
[![Swift 6.4+](https://img.shields.io/badge/Swift-6.4%2B-F05138?logo=swift&logoColor=white)](https://swift.org)
[![Platforms](https://img.shields.io/badge/Platforms-iOS%2015%2B%20%7C%20macOS%2012%2B%20%7C%20tvOS%2015%2B%20%7C%20watchOS%209%2B%20%7C%20visionOS%201%2B%20%7C%20Linux-blue)](#installation)
[![SPM](https://img.shields.io/badge/SPM-compatible-brightgreen)](Package.swift)

EventBus is a typed, in-process event bus for Swift. Components publish Swift values and receive events through independent asynchronous subscriptions. Each event carries metadata and context that lets handlers correlate related events.

- Route by concrete Swift type with one configurable buffer per subscriber.
- Inspect delivery attempts, including dropped envelopes and closed subscriptions.
- Optionally reject duplicate envelope IDs and add logging, metrics, tracing, or Instruments signposts.

## Requirements

Swift 6.4 or later. Supported platforms are iOS 15+, macOS 12+, tvOS 15+, watchOS 9+, visionOS 1+, and Linux.

## Installation

Add the package and the `EventBus` product to your SwiftPM manifest.

```swift
dependencies: [
    .package(url: "https://github.com/tixster/swift-event-bus.git", from: "1.0.0"),
],
targets: [
    .target(
        name: "MyTarget",
        dependencies: [.product(name: "EventBus", package: "swift-event-bus")]
    ),
]
```

For a local checkout, use `.package(path: "../eventbus")` and set the product's `package:` argument to the local directory name.

## Quick start

Register a subscription before publishing. After shutdown, the consumer can read the remaining buffered events and exit.

```swift
import EventBus

struct BookmarkChanged: Event {
    static let eventName = "bookmark.changed"
    let bookID: String
    let isBookmarked: Bool
}

let bus = EventBus(configuration: .init(deduplication: .lastEvents(1024)))
let changes = bus.subscribe(to: BookmarkChanged.self)

let consumer = Task {
    for await envelope in changes {
        print(envelope.correlationID, envelope.payload.bookID)
    }
}

let result = bus.publish(
    BookmarkChanged(bookID: "123", isBookmarked: true),
    metadata: ["source": "reader"]
)
print(result)

bus.shutdown()
await consumer.value
```

Each subscription supports one consuming iterator and defaults to `.bufferingNewest(64)`. A publication returns `.accepted(DeliveryReport)`, `.duplicate`, or `.closed`. The report describes enqueue attempts. For example, `.bufferingNewest` can record a drop when it evicts an older event to make room for the new one.

Use `bus.observe` to register immediately and handle events in a separate task, or `bus.consume` to handle events in the current task. Both restore the envelope's task-local context so child events inherit the correlation ID and record the parent event ID.

## Optional integrations

Pass `traits: ["Observability"]` to the package dependency to enable observability APIs, then select instrumentation when creating the bus. All integration traits are disabled by default. SwiftPM combines the traits requested across the dependency graph.

| Trait | Integration |
| --- | --- |
| `Dependencies` | Point-Free Dependencies values for the bus, publisher, and subscriber |
| `SwiftLog` | Swift Log adapter on platforms outside Darwin |
| `Metrics` | Swift Metrics observer and `.metrics` instrumentation |
| `Tracing` | Swift Distributed Tracing adapters and `.tracing` instrumentation |
| `OpenTelemetry` | HTTP trace propagation and application-provided telemetry backend. Includes `Metrics` and `Tracing` |
| `OpenTelemetrySDK` | Official OpenTelemetry Swift tracing and metrics bridges. Includes `OpenTelemetry` |
| `OSSignposts` | Publish and handler intervals in Instruments on Apple platforms |
| `Observability` | `SwiftLog`, `OpenTelemetry`, and `OSSignposts` |
| `Full` | `Dependencies`, `Observability`, and `OpenTelemetrySDK` |

With `Observability` enabled, create a bus with `EventBus(instrumentation: [.logging(), .metrics, .tracing])`. The application configures the metrics and tracing backends.

## Example app

Open [BookmarkEvents.xcodeproj](Examples/BookmarkEvents/BookmarkEvents.xcodeproj) in Xcode 27 or later. Run the `BookmarkEvents` scheme on My Mac or an iOS simulator. The app uses the local package and requires macOS 14+ or iOS 17+.

Toggle a bookmark to see one subscriber update the catalog while another records the event in the journal. The **Handling** menu switches between consumption APIs. To inspect diagnostics, filter Console or Instruments by subsystem `dev.eventbus.BookmarkEvents` and category `EventBus`.

## Documentation

- [API reference and guides on GitHub Pages](https://tixster.github.io/swift-event-bus/documentation/eventbus/)
- [Swift Package Index listing](https://swiftpackageindex.com/tixster/swift-event-bus)
- [Getting started](Sources/EventBus/EventBus.docc/GettingStarted.md), [delivery and context](Sources/EventBus/EventBus.docc/DeliveryAndContext.md), and [observability](Sources/EventBus/EventBus.docc/Observability.md)

To preview in Xcode, open the Swift package and choose **Product > Build Documentation**. The [Documentation workflow](.github/workflows/docs.yml) publishes the API reference with the `Full` trait on pushes to `main` once **Settings > Pages > Source** is set to **GitHub Actions**. The [Swift Package Index manifest](.spi.yml) tells the index to build the `EventBus` target once the package is listed.

## Tests

```sh
swift test
swift test --traits Observability
swift test --traits Full
```
