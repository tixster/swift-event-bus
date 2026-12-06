# Swift Event Bus

[![CI](https://github.com/tixster/swift-event-bus/actions/workflows/ci.yml/badge.svg)](https://github.com/tixster/swift-event-bus/actions/workflows/ci.yml)
[![Documentation](https://github.com/tixster/swift-event-bus/actions/workflows/docs.yml/badge.svg)](https://tixster.github.io/swift-event-bus/documentation/eventbus/)
[![Swift 6.4+](https://img.shields.io/badge/Swift-6.4%2B-F05138?logo=swift&logoColor=white)](https://swift.org)
[![Platforms](https://img.shields.io/badge/Platforms-iOS%2015%2B%20%7C%20macOS%2012%2B%20%7C%20tvOS%2015%2B%20%7C%20watchOS%209%2B%20%7C%20visionOS%201%2B%20%7C%20Linux-blue)](#installation)
[![SPM](https://img.shields.io/badge/SPM-compatible-brightgreen)](Package.swift)
[![License: MIT](https://img.shields.io/badge/License-MIT-lightgrey)](LICENSE)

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

Use `subscription.next()` for one envelope, `observe(..., limit:)` for a fixed number of handler calls, and `waitForAny` or `waitForAll` to coordinate multiple subscriptions. Subscriptions support `AsyncSequence` operators such as `filter` and `map`, plus `debounce` and `throttle`. Configure `replayCapacityPerType` to let new subscribers request recent envelopes. In SwiftUI, `.onEvent(_:from:perform:)` ties a subscription to a view task.

Use `subscribe(to:correlationID:)` to receive events for one operation on a shared bus. Set replay capacity for individual types with `withReplayCapacity(_:for:)`. For tests, supply a `Clock` to the timing operators or multi-event waits.

See [Getting started](Sources/EventBus/EventBus.docc/GettingStarted.md) for usage and platform availability.

## Handle one confirmation

Use a limited observer when a feature needs to react to one event and then stop listening. Reuse `BookmarkChanged` from the quick start with a fresh bus.

```swift
let bus = EventBus()
let confirmation = bus.observe(BookmarkChanged.self, limit: 1) { envelope in
    print("Updated bookmark for \(envelope.payload.bookID)")
}

bus.publish(BookmarkChanged(bookID: "123", isBookmarked: true))
await confirmation.value
bus.shutdown()
```

`observe` registers before it returns. The task finishes after the handler runs once. If the feature closes while waiting, cancel the task with `confirmation.cancel()`.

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

## Examples

### Book Events

Open [BookEvents.xcodeproj](Examples/BookEvents/BookEvents.xcodeproj) in Xcode 27 or later. Run the `BookEvents` scheme on My Mac or an iOS simulator. The app uses the local package and requires macOS 14+ or iOS 17+.

In **Bookmarks**, compare how two subscribers handle the same event. In **Chapter Download**, follow timestamped events as separate Swift modules fetch the chapter text and images in parallel. Cancel the download to discard its partial results, or let the storage module save both in one SwiftData transaction. The [Book Events guide](Examples/BookEvents/README.md) describes both flows and the content sources.

### Service Tracing

Run the SwiftUI client on macOS or an iOS Simulator and send an order through the `orders` and `billing` Hummingbird services. Follow the HTTP calls and event handlers in one OpenTelemetry trace, with timings for each step. The [Service Tracing guide](Examples/ServiceTracing/README.md) includes launch commands, service configuration, and the span hierarchy.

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
