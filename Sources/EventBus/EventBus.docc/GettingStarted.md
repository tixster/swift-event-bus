# Getting started

Register a subscriber, publish an event, and shut down the bus when you're done.

## Publish your first event

Add the `EventBus` SwiftPM product to your target and import the module. The example registers the subscription before publishing and shuts down the bus so the consumer can drain its buffer and exit.

```swift
import EventBus

struct BookmarkChanged: Event {
    static let eventName = "bookmark.changed"
    let bookID: String
    let isBookmarked: Bool
}

let bus = EventBus()
let changes = bus.subscribe(to: BookmarkChanged.self)
let consumer = Task {
    for await envelope in changes {
        print(envelope.payload.bookID, envelope.payload.isBookmarked)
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

## Choose how to consume events

- Use `bus.observe(EventType.self) { envelope in … }` to register immediately and handle events in a separate task. Keep the returned task so you can cancel it.
- Use `bus.observe(EventType.self, limit: 3) { envelope in … }` to stop after three handler calls.
- Use `await bus.consume(EventType.self) { envelope in … }` to handle events in the calling task. Use `subscription.consume` if you need to register the subscription first. Both cancel the subscription when consumption finishes and propagate errors from the handler.
- Use a `for await` loop to control iteration directly. Wrap an individual handler in `subscription.handle(envelope) { … }` to restore event context and use the configured instrumentation.

Create one subscription per consumer. To implement a custom ``EventSubscriber``, use `EventSubscription<EventType>.makeStream()` and send or finish events through the returned continuation.

## Wait for events

Call `next()` on a subscription to read one envelope and end the subscription. It returns `nil` if the stream finishes empty and throws `CancellationError` if the task is cancelled. `bus.next(BookmarkChanged.self)` registers and waits in the calling task. Use a separate subscription to register synchronously before you publish from another task.

```swift
let bus = EventBus()
let change = bus.subscribe(to: BookmarkChanged.self, bufferingPolicy: .bufferingOldest(1))
bus.publish(BookmarkChanged(bookID: "123", isBookmarked: true))
let envelope = try await change.next()
bus.shutdown()
```

Use `waitForAny` to take the first completed delivery. It returns an optional tuple in argument order, with only the winning position filled. If multiple subscriptions are ready, any of them may win. `waitForAll` waits for one envelope from every subscription and returns them in argument order.

Both methods end all involved subscriptions when they return or throw. They throw `EventWaitError.timedOut` if the deadline expires and `CancellationError` if the task is cancelled. `waitForAny` returns `nil` if all streams finish empty. `waitForAll` returns `nil` as soon as a stream finishes empty. With an empty list of event types, `waitForAny` returns `nil` and `waitForAll` returns an empty tuple.

```swift
struct BookmarkIndexUpdated: Event {
    let bookID: String
}

struct BookmarkSyncFinished: Event {
    let bookID: String
}

let bus = EventBus()
let bookmarks = bus.subscribe(to: BookmarkChanged.self, bufferingPolicy: .bufferingOldest(1))
let index = bus.subscribe(to: BookmarkIndexUpdated.self, bufferingPolicy: .bufferingOldest(1))
let sync = bus.subscribe(to: BookmarkSyncFinished.self, bufferingPolicy: .bufferingOldest(1))
bus.publish(BookmarkSyncFinished(bookID: "123"))

if let (_, _, finished) = try await bookmarks.waitForAny(with: index, sync, timeout: .seconds(5)) {
    print(finished?.payload.bookID ?? "Another event arrived first")
}
bus.shutdown()
```

### Wait until all parts of an update are ready

Use `waitForAll` when the catalog, search index, and sync state must all be ready before a refresh. Here the events arrive in a different order from the subscriptions, and the result still follows the subscription order.

```swift
let bus = EventBus()
let bookmarks = bus.subscribe(to: BookmarkChanged.self)
let index = bus.subscribe(to: BookmarkIndexUpdated.self)
let sync = bus.subscribe(to: BookmarkSyncFinished.self)

bus.publish(BookmarkIndexUpdated(bookID: "123"))
bus.publish(BookmarkSyncFinished(bookID: "123"))
bus.publish(BookmarkChanged(bookID: "123", isBookmarked: true))

if let (bookmark, indexed, synced) = try await bookmarks.waitForAll(with: index, sync, timeout: .seconds(5)) {
    print("Ready to refresh", bookmark.payload.bookID, indexed.payload.bookID, synced.payload.bookID)
}
bus.shutdown()
```

When several operations share a bus, register subscriptions with the operation's `correlationID` before publishing work. Only envelopes for that operation enter the subscriptions' buffers.

```swift
let bus = EventBus()
let request = EventEnvelope(payload: BookmarkChanged(bookID: "123", isBookmarked: true))
let index = bus.subscribe(to: BookmarkIndexUpdated.self, correlationID: request.correlationID)
let sync = bus.subscribe(to: BookmarkSyncFinished.self, correlationID: request.correlationID)

let worker = bus.observe(BookmarkChanged.self, limit: 1) { change in
    bus.publish(BookmarkIndexUpdated(bookID: change.payload.bookID))
    bus.publish(BookmarkSyncFinished(bookID: change.payload.bookID))
}

bus.publish(request)
let updates = try await index.waitForAll(with: sync, timeout: .seconds(5))
await worker.value
bus.shutdown()
```

You can also pass event types directly to `bus.waitForAny` or `bus.waitForAll`. Those methods register subscriptions when the async call starts. Register the subscriptions independently when the producer must see them before it starts.

## Transform and replay events

An `EventSubscription` is an `AsyncSequence`, so use `filter` and `map` to work with its envelopes or payloads. Enable replay per bus and ask for recent envelopes when registering a subscription.

```swift
let bus = EventBus(configuration: .init(replayCapacityPerType: 20))
let changes = bus.subscribe(to: BookmarkChanged.self, replay: 5)
let activeBookIDs = changes.filter { $0.payload.isBookmarked }.map(\.payload.bookID)
```

### Wait for typing to pause before searching

`debounce` emits the latest query after 300 milliseconds of silence. This example queues a small burst and reads the first settled query. Use a single consumer for the source subscription.

```swift
import EventBus

struct SearchQueryChanged: Event {
    let text: String
}

let bus = EventBus()
let changes = bus.subscribe(to: SearchQueryChanged.self)
bus.publish(SearchQueryChanged(text: "a"))
bus.publish(SearchQueryChanged(text: "ali"))
bus.publish(SearchQueryChanged(text: "alice"))

let settledQueries = changes.debounce(for: .milliseconds(300)).map(\.payload.text)
for await query in settledQueries.prefix(1) {
    print("Search for \(query)")  // Search for alice
}
bus.shutdown()
```

### Limit download progress redraws

Use `throttle` to show the first progress update immediately and then limit redraws to one every 200 milliseconds. `latest: true` delivers the most recent pending value when the interval expires. The bus can close after the producer finishes, and the throttled stream still has time to emit that final value.

```swift
import EventBus

struct DownloadProgress: Event {
    let percent: Int
}

let bus = EventBus()
let progress = bus.subscribe(to: DownloadProgress.self)
for percent in [10, 35, 70, 100] {
    bus.publish(DownloadProgress(percent: percent))
}
bus.shutdown()

for await envelope in progress.throttle(for: .milliseconds(200), latest: true) {
    print("Progress \(envelope.payload.percent)%")
}
```

Both timing operators return an `AsyncStream` with its own configurable buffer. Cancel the consuming task when its screen or feature closes to cancel the source subscription.

The timing operators and multi-event waits use `ContinuousClock` by default. Pass `clock:` to use a different Swift `Clock` that measures `Duration`, such as a clock you advance manually in tests.

The multi-event waits and timing operators are available on Linux, iOS 16+, macOS 13+, tvOS 16+, watchOS 9+, and visionOS 1+.

## Observe events in SwiftUI

Pass the bus to the view modifier. The async handler runs on the main actor with the envelope's event context. SwiftUI cancels the subscription when it cancels the view's task. Changing the bus restarts the subscription.

```swift
import EventBus
import SwiftUI

struct BookmarkStatus: View {
    let bus: EventBus
    @State private var status = "Waiting for changes"

    var body: some View {
        Text(status)
            .onEvent(BookmarkChanged.self, from: bus) { envelope in
                status = envelope.payload.isBookmarked ? "Bookmarked" : "Bookmark removed"
            }
    }
}

struct BookmarkScreen: View {
    @State private var bus = EventBus()

    var body: some View {
        VStack {
            BookmarkStatus(bus: bus)
            Button("Add bookmark") {
                bus.publish(BookmarkChanged(bookID: "123", isBookmarked: true))
            }
        }
    }
}
```

The screen keeps one bus in `@State`, so the button and the status view share it across body updates.
