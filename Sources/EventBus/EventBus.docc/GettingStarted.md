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
- Use `await bus.consume(EventType.self) { envelope in … }` to handle events in the calling task. Use `subscription.consume` if you need to register the subscription first. Both cancel the subscription when consumption finishes and propagate errors from the handler.
- Use a `for await` loop to control iteration directly. Wrap an individual handler in `subscription.handle(envelope) { … }` to restore event context and use the configured instrumentation.

Create one subscription per consumer. To implement a custom ``EventSubscriber``, use `EventSubscription<EventType>.makeStream()` and send or finish events through the returned continuation.
