# Delivery and event context

Control buffering and duplicate detection, and correlate related events across handlers.

## Delivery

Each subscription has its own queue and supports one consuming iterator. The bus routes publications by concrete Swift type and uses `eventName` for diagnostics. Publications with no active subscribers are accepted. New subscriptions start with an empty buffer.

The default buffer is `.bufferingNewest(64)`. When a bounded queue fills, `.bufferingNewest(n)` evicts its oldest envelope and `.bufferingOldest(n)` drops the new envelope. With capacity zero, an event reaches only an iterator already waiting for it. Supply nonnegative capacities. The `.unbounded` policy lets the queue grow as needed.

A ``DeliveryReport`` counts the results of enqueue attempts. Its `dropped` count includes attempts that enqueue a new envelope by evicting an older one. The corresponding drop observation identifies the envelope that was discarded. A successful enqueue gives no information about handler completion.

Sequential publications reach each subscriber in publication order, subject to buffering. Concurrent publications can arrive in different orders across subscribers. Each publication takes a snapshot of the subscribers for its event type. A subscriber that finishes before the enqueue attempt can contribute to the `terminated` count.

## Lifetime and duplicates

Cancel a subscription to stop accepting new events, or call `shutdown()` to close the entire bus. Both operations are idempotent. A finished stream can drain its buffered events. Cancel the consuming task to stop reading immediately, and make any in-flight handler cooperate with cancellation. A subscription unregisters when its last reference, including any iterator, is released. After shutdown the bus returns `.closed` from publishes and new subscriptions are already finished.

Duplicate detection is off by default. Set `deduplication: .lastEvents(n)` with a positive capacity to remember the last `n` accepted unique envelope IDs across the bus. Duplicate attempts return `.duplicate` and leave the history unchanged. Accepted publications without subscribers count toward that history.

## Context propagation

Each ``EventEnvelope`` carries its ID, timestamp, correlation ID, optional causation ID, string metadata, typed context, and payload. A root event defaults its correlation ID to its own ID. When a handler publishes another event, the new envelope inherits the correlation ID and uses the parent event's ID as its causation ID.

The `observe`, `consume`, and `subscription.handle` APIs restore the envelope's task-local context while the handler runs. In a manual loop, use `envelope.withContext` when you only need context restoration. Define an ``EventContextKey`` and store a value in ``EventContextValues`` to carry typed values through a chain of events.

In <doc:BookEvents>, follow event timestamps, correlation IDs, and causation IDs as a chapter moves through three subscribers.
