# Follow events in Book Events

Compare multiple subscribers and trace a chapter download inside a SwiftUI app.

## Overview

Open `BookEvents.xcodeproj` in Xcode 27 or later and run the `BookEvents` scheme on a Mac or iOS simulator. The app has two tabs. [Book Events source and setup](https://github.com/tixster/swift-event-bus/blob/main/Examples/BookEvents/README.md)

## Observe a bookmark change

In **Bookmarks**, toggle a book's bookmark to publish `bookmark.changed`. The catalog and the event journal subscribe to the same type and each receives its own delivery. The **Handling** menu lets you compare a manual loop with `handle`, `consume`, and `observe`. The latest publication shows the ``DeliveryReport`` counts.

Choose **for await** under **Handling**, then bookmark *White Nights*. Expect **Subscribers** and **Enqueued** to show `2`, and **Dropped** and **Terminated** to show `0`. Switch to **bus.observe** and toggle the same bookmark again. The catalog and journal still react to the same event, while the catalog now uses a task that the view can cancel.

## Follow a chapter download

In **Chapter Download**, choose **Download Chapter**. The local package compiles `ChapterDownloader`, `IllustrationDownloader`, and `ChapterStorage` as separate Swift modules. Each download starts with a new request envelope on a shared EventBus. The session registers typed ``EventSubscription`` values with `subscribe(to:correlationID:)` before publishing the request. Each buffer receives only envelopes for that attempt.

| Event | What happens next |
| --- | --- |
| `chapter.download.requested` | Both downloaders receive the request. One fetches the text over HTTPS while the other fetches both photos concurrently. |
| `chapter.downloaded` | The storage module receives the text. |
| `chapter.images.downloaded` | The storage module receives the photos. |
| `chapter.saved` | The app displays the chapter and photos. |

Each subscriber uses `consume` to restore the incoming event's context before producing the next event. Both download results point to the request as their cause. Storage receives both results through the attempt's correlated subscriptions and saves them in one SwiftData transaction. It then publishes `chapter.saved` with the event that supplied the final result as its cause. See <doc:DeliveryAndContext>.

After a successful download, read the trigger on the **Chapter saved** row. When the illustrations arrive last, the row names **Illustrations downloaded** as the save trigger. Expand **Trace details** for the event UUIDs and the correlation ID that ties all four rows to the same attempt.

**Cancel Download** cancels both branches and discards any data already downloaded during that attempt. The data lives in memory until storage receives both results, and the HTTP client uses an ephemeral session with caching disabled. Once saving begins, SwiftData finishes the transaction. Any previously saved chapter remains available after cancellation and can be read from **Chapter Download** after relaunching the app.

## Read the timestamps

Both tabs show the date and time of each event, including milliseconds, in the device's locale and time zone. These values come from ``EventEnvelope/timestamp``. The chapter download request's timestamp is set when the session creates its envelope, before registering subscriptions.

EventBus's `.tracing` instrumentation creates an `event.consume` span for each handler. The app matches a resulting event's publish span to its parent handler span and reads the duration from the completed OpenTelemetry span. For example, the `chapter.images.downloaded` row shows when the event was published and how long the image handler ran. Both downloaders share the same input event ID and have distinct handler span IDs. See <doc:Observability>.
