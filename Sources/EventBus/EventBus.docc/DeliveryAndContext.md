# Delivery and event context

Control buffering and duplicate detection, and correlate related events across handlers.

## Delivery

Each subscription has its own queue and supports one consuming iterator. The bus routes publications by concrete Swift type and uses `eventName` for diagnostics. Publications with no active subscribers are accepted. A subscription starts with an empty buffer unless it requests replay.

The default buffer is `.bufferingNewest(64)`. When a bounded queue fills, `.bufferingNewest(n)` evicts its oldest envelope and `.bufferingOldest(n)` drops the new envelope. With capacity zero, an event reaches only an iterator already waiting for it. Supply nonnegative capacities. The `.unbounded` policy lets the queue grow as needed.

A ``DeliveryReport`` counts the results of enqueue attempts. Its `dropped` count includes attempts that enqueue a new envelope by evicting an older one. The corresponding drop observation identifies the envelope that was discarded. A successful enqueue gives no information about handler completion.

Use `report.overflow?.droppedIncoming` to count subscribers that discarded the published envelope and `report.overflow?.evictedBuffered` to count subscribers that accepted it by evicting an older one. Add `evictedBuffered` to `enqueued` to count all queues that accepted the published envelope. `EventBus` always supplies the breakdown. Report equality compares the aggregate counts. Compare `overflow` separately for the breakdown.

Sequential publications reach each subscriber in publication order, subject to buffering. Concurrent publications can arrive in different orders across subscribers. Each publication takes a snapshot of the subscribers that match its event type and correlation ID, when a subscriber specifies one. A subscriber that finishes before the enqueue attempt can contribute to the `terminated` count.

### Compare buffering policies with progress updates

A progress label can keep the latest value while a diagnostic consumer keeps the earliest unread value. Register both subscriptions and publish three updates before either consumer reads.

```swift
import EventBus

struct DownloadProgress: Event {
    let percent: Int
}

let bus = EventBus()
let label = bus.subscribe(to: DownloadProgress.self, bufferingPolicy: .bufferingNewest(1))
let diagnostic = bus.subscribe(to: DownloadProgress.self, bufferingPolicy: .bufferingOldest(1))

bus.publish(DownloadProgress(percent: 10))
bus.publish(DownloadProgress(percent: 20))
let result = bus.publish(DownloadProgress(percent: 30))
if case let .accepted(report) = result {
    print(report.subscribers, report.dropped)  // 2 2
    if let overflow = report.overflow {
        print(overflow.droppedIncoming, overflow.evictedBuffered)  // 1 1
    }
}

bus.shutdown()
for await envelope in label { print(envelope.payload.percent) }       // 30
for await envelope in diagnostic { print(envelope.payload.percent) }  // 10
```

The last publication records two drops. It evicts `20` from the label queue and discards `30` for the diagnostic queue.

### Replay

Set `replayCapacityPerType` for a bus-wide default or use `withReplayCapacity(_:for:)` to override the capacity for one concrete type. The default capacity is zero. An override of zero disables history for that type even when the bus has a positive default.

`subscribe(to:replay:)` seeds the subscription with the most recent retained envelopes that fit its buffer, in order of acceptance. Pass `correlationID:` before `replay:` to replay only envelopes from that operation. Retention capacity applies to all envelopes of that type. The subscription applies its own replay count and buffer capacity after matching the retained envelopes. New publications can enter that buffer after seeding, subject to the subscription's buffering policy. Replay preserves the envelope IDs and context. It leaves publication reports and deduplication unchanged. Shutdown releases the bus's retained history. Existing subscriptions can still drain their buffers.

For a progress view that opens after a download starts, reuse `DownloadProgress` from the preceding example. The new subscription receives the two retained updates, followed by the live update.

```swift
let bus = EventBus(configuration: .default.withReplayCapacity(2, for: DownloadProgress.self))
for percent in [10, 20, 30] {
    bus.publish(DownloadProgress(percent: percent))
}

let reopened = bus.subscribe(to: DownloadProgress.self, replay: 2)
bus.publish(DownloadProgress(percent: 40))
bus.shutdown()

for await envelope in reopened {
    print(envelope.payload.percent)  // 20, 30, 40 on separate lines
}
```

## Lifetime and duplicates

Cancel a subscription to stop accepting new events, or call `shutdown()` to close the entire bus. Both operations are idempotent. A finished stream can drain its buffered events. Cancel the consuming task to stop reading immediately, and make any in-flight handler cooperate with cancellation. A subscription unregisters when its last reference, including any iterator, is released. After shutdown the bus returns `.closed` from publishes and new subscriptions are already finished.

Duplicate detection is off by default. Set `deduplication: .lastEvents(n)` with a positive capacity to remember the last `n` accepted unique envelope IDs across the bus. Duplicate attempts return `.duplicate` and leave the history unchanged. Accepted publications without subscribers count toward that history.

If a caller can retry an import, create its envelope once and reuse it for each attempt. In this example the retry reports `.duplicate` while the original ID remains in the bus's history.

```swift
import EventBus

struct ImportRequested: Event {
    let filename: String
}

let bus = EventBus(configuration: .init(deduplication: .lastEvents(128)))
let request = EventEnvelope(payload: ImportRequested(filename: "books.csv"))
print(bus.publish(request).isAccepted)  // true
if case .duplicate = bus.publish(request) {
    print("This request was already accepted")
}
bus.shutdown()
```

## Context propagation

Each ``EventEnvelope`` carries its ID, timestamp, correlation ID, optional causation ID, string metadata, typed context, and payload. A root event defaults its correlation ID to its own ID. When a handler publishes another event, the new envelope inherits the correlation ID and uses the parent event's ID as its causation ID.

The `observe`, `consume`, and `subscription.handle` APIs restore the envelope's task-local context while the handler runs. In a manual loop, use `envelope.withContext` when you only need context restoration. Define an ``EventContextKey`` and store a value in ``EventContextValues`` to carry typed values through a chain of events.

### Carry a request source through an upload

The upload handler publishes a completion event. A separate consumer can read the original request source and link the completion to its cause.

```swift
import EventBus

struct UploadRequested: Event { let filename: String }
struct UploadFinished: Event { let filename: String }
enum RequestSource: EventContextKey { typealias Value = String }

let bus = EventBus()
let completions = bus.subscribe(to: UploadFinished.self)
let uploader = bus.observe(UploadRequested.self, limit: 1) { envelope in
    bus.publish(UploadFinished(filename: envelope.payload.filename))
}

var context = EventContextValues()
context[RequestSource.self] = "file picker"
let request = EventEnvelope(context: context, payload: UploadRequested(filename: "cover.jpg"))
bus.publish(request)
await uploader.value
bus.shutdown()

if let completion = try await completions.next() {
    print(completion.correlationID == request.correlationID)  // true
    print(completion.causationID == request.id)               // true
    print(completion.context[RequestSource.self] ?? "unknown")  // file picker
}
```

In <doc:BookEvents>, follow event timestamps, correlation IDs, and causation IDs as a chapter moves through three subscribers.
