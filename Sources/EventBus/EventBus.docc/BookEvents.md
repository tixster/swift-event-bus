# Follow events in Book Events

Compare multiple subscribers and trace a chapter download inside a SwiftUI app.

## Overview

Open `BookEvents.xcodeproj` in Xcode 27 or later and run the `BookEvents` scheme on a Mac or iOS simulator. The app has two tabs. [Book Events source and setup](https://github.com/tixster/swift-event-bus/blob/main/Examples/BookEvents/README.md)

## Observe a bookmark change

In **Bookmarks**, toggle a book's bookmark to publish `bookmark.changed`. The catalog and the event journal subscribe to the same type and each receives its own delivery. The **Handling** menu lets you compare a manual loop with `handle`, `consume`, and `observe`. The latest publication shows the ``DeliveryReport`` counts.

## Follow a chapter download

In **Chapter Download**, choose **Download Chapter**. The local package compiles `ChapterDownloader`, `IllustrationDownloader`, and `ChapterStorage` as separate Swift modules. Each module registers its own typed ``EventSubscription`` values. The modules share event types from `ChapterEvents` and use the same in-process bus.

| Event | What happens next |
| --- | --- |
| `chapter.download.requested` | Both downloaders receive the request. One fetches the text over HTTPS while the other fetches both photos concurrently. |
| `chapter.downloaded` | The storage module receives the text. |
| `chapter.images.downloaded` | The storage module receives the photos. |
| `chapter.saved` | The app displays the chapter and photos. |

Each subscriber uses `consume` to restore the incoming event's context before producing the next event. Under **Event IDs**, both download results have the request's event ID as their causation ID. Storage uses the shared correlation ID to join the results and save them in one SwiftData transaction. It then publishes `chapter.saved` with the event that supplied the final result as its cause. See <doc:DeliveryAndContext>.

**Cancel Download** cancels both branches and discards any data already downloaded during that attempt. The data lives in memory until storage receives both results, and the HTTP client uses an ephemeral session with caching disabled. Once saving begins, SwiftData finishes the transaction. Any previously saved chapter remains available after cancellation and can be read from **Chapter Download** after relaunching the app.

## Read the timestamps

Both tabs show the date and time of each event, including milliseconds, in the device's locale and time zone. These values come from ``EventEnvelope/timestamp``. The app creates the envelope just before publishing it.

EventBus's `.tracing` instrumentation creates an `event.consume` span for each handler. The app matches a resulting event's publish span to its parent handler span and reads the duration from the completed OpenTelemetry span. For example, the `chapter.images.downloaded` row shows when the event was published and how long the image handler ran. Both downloaders share the same input event ID and have distinct handler span IDs. See <doc:Observability>.
